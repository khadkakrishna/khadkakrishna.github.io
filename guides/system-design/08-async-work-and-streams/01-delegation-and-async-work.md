# Delegation and Async Work

> **TLDR:** Delegation and async work move time-consuming or unreliable operations out of the synchronous request path, allowing user-facing services to respond immediately while background workers handle the heavy lifting -- this is fundamental to building responsive, scalable systems.

## Description

- Delegation and async work are patterns for moving time-consuming, unreliable, or resource-intensive operations out of the synchronous request-response path.
- Instead of making a user wait while the system sends an email, generates a PDF, resizes an image, or processes a payment, the API server immediately acknowledges the request, enqueues the work, and returns a task ID or status URL. Background workers then process the work at their own pace.
- The synchronous request path should do the minimum work necessary to accept the request and return a response -- validate input, persist the intent, and respond. Everything else is delegation.
- This separation provides three key benefits: lower user-perceived latency, better resource utilization (workers can be scaled independently of the API servers), and improved reliability (transient failures in downstream services do not cause user-facing errors).
- The implementation typically involves a durable message queue (SQS, RabbitMQ, Redis, Kafka) sitting between the API server and the workers. Workers pull items from the queue, process them, and acknowledge completion.
- If a worker crashes mid-processing, the message becomes visible again after a visibility timeout and is picked up by another worker. This provides at-least-once delivery, which is why tasks must be designed to be idempotent.
- Status tracking is essential for async work. Clients need to know whether their request is pending, in progress, completed, or failed.
- Common approaches include polling a status endpoint, webhook callbacks, or WebSocket/SSE push notifications. For long-running tasks, a polling endpoint with exponential backoff is the simplest and most reliable approach.
- Failure handling requires careful attention. Failed tasks should be retried with exponential backoff. After a maximum number of retries, permanently failed tasks should be moved to a dead-letter queue (DLQ) for manual inspection and alerting.
- Without a DLQ, failed tasks either block the queue (if retried indefinitely) or are silently dropped. Both outcomes are unacceptable in production systems.

## Types / Categories

- **Fire-and-forget**: The producer enqueues work and does not track its completion. Simplest pattern, used for non-critical side effects like analytics events or non-essential notifications.
- **Request-reply (async)**: The producer enqueues work and provides a mechanism for the client to check the result later (task ID + polling endpoint, or callback URL). Used for user-initiated tasks like report generation.
- **Workflow orchestration**: Multiple async steps are chained together with dependencies, retries, and branching logic. Used for complex business processes like order fulfillment.
- **Scheduled/deferred work**: Tasks are enqueued with a delay or scheduled for a specific time. Used for reminder emails, subscription renewals, and time-based triggers.
- **Batch processing**: Large volumes of work items are enqueued and processed in bulk by a worker fleet. Used for data migrations, bulk email campaigns, and nightly ETL jobs.

## Key Concepts

- **Synchronous vs. asynchronous boundaries**: The API server immediately acknowledges the request and returns a task ID or status URL. Actual processing happens later in a separate worker process. Drawing the async boundary in the right place is a key design decision -- too early and you lose transactional safety; too late and you hurt responsiveness.

- **Task queues**: Work items are placed on a durable queue (e.g., SQS, RabbitMQ, Redis) that workers pull from, providing buffering, retry, and load leveling between producers and consumers. The queue decouples the producer's rate from the consumer's rate, absorbing traffic spikes gracefully.

- **Idempotency**: Async workers must handle duplicate deliveries gracefully. Designing tasks to be idempotent (same result if executed multiple times) is essential for reliability because at-least-once delivery means the same task may be processed more than once due to retries, visibility timeout expirations, or network issues.

- **Status tracking and callbacks**: The system provides a way for clients to check task status (polling an endpoint or receiving a webhook callback) once the async work completes. Without status tracking, clients have no way to know if their request succeeded, failed, or is still in progress.

- **Backpressure**: When workers cannot keep up with incoming work, the queue grows. Backpressure mechanisms (rate limiting producers, rejecting new tasks with a 429 response, auto-scaling workers, shedding low-priority work) prevent unbounded queue growth that can exhaust resources and cascade into failures.

- **Failure handling**: Failed tasks need dead-letter queues, exponential backoff retries, and alerting to ensure no work is silently lost. The dead-letter queue is the safety net -- it captures tasks that have failed all retries so they can be inspected, fixed, and replayed manually.

## Diagram

The API persists intent and returns a task ID immediately, while workers pull from the queue, retry on failure, and park poison messages in a dead-letter queue.

```mermaid
sequenceDiagram
    participant C as Client
    participant A as API Server
    participant S as Status Store
    participant Q as Task Queue
    participant W as Worker
    participant D as Dead-Letter Queue
    C->>A: POST /reports
    A->>S: save task as PENDING
    A->>Q: enqueue task_id
    A-->>C: 202 Accepted with task_id
    W->>Q: receive message
    W->>S: set RUNNING
    alt success
        W->>S: set DONE
        W->>Q: ack and delete
    else max retries exceeded
        Q->>D: move message
        W->>S: set FAILED
    end
    C->>A: GET /reports/task_id
    A-->>C: status
```

## Sample Code

A minimal FastAPI endpoint that accepts work, returns a task ID, and an idempotent SQS worker that updates status and acknowledges only after success.

```python
import json, uuid
import boto3
from fastapi import FastAPI

app = FastAPI()
sqs = boto3.client("sqs")
QUEUE_URL = "https://sqs.us-east-1.amazonaws.com/123456789012/reports"
tasks: dict[str, str] = {}  # stand-in for a durable status table (Postgres/DynamoDB)

@app.post("/reports", status_code=202)
def create_report(params: dict):
    task_id = str(uuid.uuid4())
    tasks[task_id] = "PENDING"                     # persist intent before enqueueing
    sqs.send_message(QueueUrl=QUEUE_URL,
                     MessageBody=json.dumps({"task_id": task_id, "params": params}))
    return {"task_id": task_id, "status_url": f"/reports/{task_id}"}

@app.get("/reports/{task_id}")
def get_status(task_id: str):
    return {"task_id": task_id, "status": tasks.get(task_id, "UNKNOWN")}

def generate_report(params: dict) -> None: ...     # the slow work lives here

def worker_loop():
    while True:
        resp = sqs.receive_message(QueueUrl=QUEUE_URL, WaitTimeSeconds=20,
                                   MaxNumberOfMessages=1, VisibilityTimeout=120)
        for msg in resp.get("Messages", []):
            body = json.loads(msg["Body"])
            if tasks.get(body["task_id"]) == "DONE":   # idempotency: duplicate delivery
                sqs.delete_message(QueueUrl=QUEUE_URL, ReceiptHandle=msg["ReceiptHandle"])
                continue
            try:
                tasks[body["task_id"]] = "RUNNING"
                generate_report(body["params"])
                tasks[body["task_id"]] = "DONE"
                sqs.delete_message(QueueUrl=QUEUE_URL, ReceiptHandle=msg["ReceiptHandle"])
            except Exception:
                # no delete: message reappears after the visibility timeout,
                # and the queue's redrive policy sends it to the DLQ after N receives
                tasks[body["task_id"]] = "RETRYING"
```

## Model the handoff to a worker

A client loses its acknowledgment and resubmits the same export. Give both calls the same durable job identity so the client can poll an existing job even after it finishes.

```python
jobs = {}
for request in ["r7", "r7", "r8"]:
    job = jobs.setdefault(request, len(jobs) + 1)
    print(request, job)
```

```text
r7 1
r7 1
r8 2
```

## Common Interview Questions

- When should you move work from the synchronous request path to an async background worker?
- How do you ensure that async tasks are not lost if a worker crashes mid-processing?
- Explain idempotency and why it is important for async task processing.
- How would you implement status tracking for a long-running async operation?
- What is a dead-letter queue, and why is it necessary?

## Real-World Examples

- **Stripe payment processing**: When a payment is initiated, Stripe returns immediately with a payment intent ID. The actual payment processing (communicating with card networks, fraud checks, settlement) happens asynchronously. Clients poll the payment intent status or receive a webhook when the payment succeeds or fails.
- **GitHub Actions**: When a push triggers a CI/CD workflow, GitHub immediately acknowledges the push and enqueues the workflow run. Worker machines pick up jobs from the queue and execute them asynchronously. Users can check the status via the UI or API.
- **Slack file uploads**: When a user uploads a file, Slack returns immediately and shows a placeholder. The file processing (virus scanning, thumbnail generation, text extraction for search) happens asynchronously. The file becomes fully available once all background processing completes.

## Review questions

**1. When can the API acknowledge acceptance?**

Once the job and input reference are durable and the dispatch mechanism can recover after a crash.

**2. What prevents duplicate output on worker retry?**

Publish to a stable destination with a conditional write or a persisted completion receipt.

## Useful Links

- [Designing Data-Intensive Applications -- Message Brokers (Martin Kleppmann)](https://dataintensive.net/)
- [Enterprise Integration Patterns -- Message Channel and Messaging Patterns](https://www.enterpriseintegrationpatterns.com/)
- [AWS Well-Architected -- Asynchronous Integration](https://docs.aws.amazon.com/wellarchitected/latest/framework/perf-design.html)
- [Microsoft -- Asynchronous Request-Reply Pattern](https://learn.microsoft.com/en-us/azure/architecture/patterns/async-request-reply)
- [Celery -- Distributed Task Queue for Python](https://docs.celeryq.dev/en/stable/getting-started/introduction.html)
