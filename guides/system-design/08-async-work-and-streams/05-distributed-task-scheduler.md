# Distributed Task Scheduler

> **TLDR:** A distributed task scheduler coordinates job execution across multiple worker nodes, handling scheduling (cron or event-triggered), assignment, retries, and observability -- unlike a simple task queue, it manages the full job lifecycle including dependencies, priorities, and concurrency limits.

## Description

- A distributed task scheduler coordinates the execution of jobs across multiple worker nodes, handling scheduling (cron-like or event-triggered), work assignment, retries, concurrency control, and observability.
- While a simple task queue just buffers and delivers work items, a scheduler manages the full job lifecycle: when to run, where to run, what to do if it fails, how many can run simultaneously, and what depends on what.
- The scheduling component determines when jobs should run. Jobs can be triggered by time (cron expressions), by events (a file arriving in S3, a message on a queue), or by explicit API calls.
- The scheduler maintains a time-ordered priority queue of pending executions and fires them at their scheduled times. In a distributed deployment, multiple scheduler instances must agree on which instance triggers each job to prevent duplicate executions.
- Leader election is the standard solution to this coordination challenge. Using ZooKeeper, etcd, database advisory locks, or Raft consensus, exactly one scheduler instance triggers jobs.
- Some systems (like Temporal) avoid a single leader by partitioning the scheduling responsibility across multiple nodes, where each node is responsible for a subset of workflow histories.
- Work distribution assigns triggered jobs to available worker nodes. The scheduler must consider worker capacity (CPU, memory, queue depth), task affinity (some tasks need specific resources like GPUs), and resource requirements.
- Load balancing across workers prevents hotspots and ensures efficient utilization of the fleet.
- Exactly-once execution is extremely difficult to achieve in practice. Network partitions, worker crashes, and clock skew can all cause a job to be triggered twice or not at all.
- The practical approach is to design jobs to be idempotent and use distributed locking or fencing tokens. Temporal achieves durable execution by persisting complete execution state and replaying deterministically on failure.

## Types / Categories

- **Cron-based schedulers**: Schedule jobs based on cron expressions. Simple but limited to time-based triggers. Examples: Linux cron, Kubernetes CronJobs, AWS EventBridge Scheduler.
- **Workflow orchestrators**: Manage complex multi-step workflows with dependencies, branching, and state management. Examples: Apache Airflow, Prefect, Dagster, AWS Step Functions.
- **Durable execution platforms**: Persist execution state and replay on failure, providing exactly-once semantics for long-running workflows. Examples: Temporal, Azure Durable Functions.
- **Job queue systems**: Combine scheduling with a task queue for distributed execution. Examples: Sidekiq (Ruby), Celery (Python), Bull (Node.js), Quartz (Java).
- **Cloud-managed schedulers**: Fully managed scheduling services integrated with cloud ecosystems. Examples: AWS EventBridge Scheduler, Google Cloud Scheduler, Azure Logic Apps.

## Key Concepts

- **Job scheduling**: Jobs can be triggered by time (cron expressions), events, or API calls. The scheduler maintains a time-ordered priority queue and fires jobs at their scheduled times. The scheduling component must handle timezone awareness, daylight saving transitions, and missed triggers (e.g., if the scheduler was down when a job should have fired).

- **Leader election and coordination**: In a distributed deployment, exactly one scheduler instance must trigger each job. Leader election (via ZooKeeper, etcd, or database locks) prevents duplicate execution. The leader election mechanism must handle leader failures gracefully, with fast failover to a standby.

- **Work distribution**: The scheduler assigns ready jobs to available worker nodes based on capacity, affinity, and resource requirements, balancing load across the fleet. Smart assignment considers not just availability but also data locality, resource fit, and priority.

- **Retry and failure handling**: Failed jobs are retried with configurable backoff, maximum attempt limits, and dead-letter handling. The scheduler tracks execution state and history for every job, enabling debugging and audit. Exponential backoff with jitter prevents thundering herd problems on transient failures.

- **Concurrency control**: Rate limits and concurrency caps prevent a burst of scheduled jobs from overwhelming downstream systems or workers. For example, a scheduler might limit a particular job type to 10 concurrent executions to avoid overloading a shared database.

- **Exactly-once execution**: Ensuring each scheduled job runs exactly once despite node failures requires idempotent jobs plus distributed locking or fencing tokens. In practice, at-least-once execution with idempotent jobs is more achievable than true exactly-once semantics.

## Diagram

Several scheduler instances compete for a leader lease, the leader fires due jobs from a time-ordered store to a queue, and workers execute them with retries and fencing.

```mermaid
flowchart TD
    subgraph SCH["Scheduler instances"]
        S1["Scheduler 1 (leader)"]
        S2["Scheduler 2 (standby)"]
        S3["Scheduler 3 (standby)"]
    end
    LE[("Lease store: etcd or Postgres advisory lock")]
    JS[("Job store ordered by next_run_at")]
    Q["Work queue"]
    W1["Worker 1"]
    W2["Worker 2"]
    DLQ["Dead-letter queue"]
    S1 <-->|"holds lease, fencing token"| LE
    S2 -.->|"retry acquire"| LE
    S3 -.->|"retry acquire"| LE
    S1 -->|"1. select due jobs"| JS
    S1 -->|"2. enqueue with token"| Q
    Q --> W1
    Q --> W2
    W1 -->|"fails after max attempts"| DLQ
```

## Sample Code

A Postgres-backed scheduler tick that elects a leader with an advisory lock, claims due jobs, enqueues them, and advances the next run time with a cron library.

```python
import json, time
import psycopg2
from croniter import croniter
from datetime import datetime, timezone

LEADER_LOCK_ID = 7001          # arbitrary app-wide advisory lock key
conn = psycopg2.connect("dbname=scheduler")
conn.autocommit = True

def is_leader(cur) -> bool:
    # non-blocking: only one session in the cluster gets true; released if the session dies
    cur.execute("SELECT pg_try_advisory_lock(%s)", (LEADER_LOCK_ID,))
    return cur.fetchone()[0]

def tick(cur, enqueue):
    now = datetime.now(timezone.utc)
    cur.execute("BEGIN")
    cur.execute("""
        SELECT id, name, cron_expr, max_concurrency
        FROM jobs
        WHERE next_run_at <= %s AND enabled
        ORDER BY next_run_at
        FOR UPDATE SKIP LOCKED
        LIMIT 100""", (now,))
    for job_id, name, cron_expr, _limit in cur.fetchall():
        # a deterministic run key makes a duplicate trigger a no-op downstream
        run_key = f"{job_id}:{now.replace(second=0, microsecond=0).isoformat()}"
        enqueue(json.dumps({"job": name, "run_key": run_key}))
        next_run = croniter(cron_expr, now).get_next(datetime)
        cur.execute("UPDATE jobs SET next_run_at = %s WHERE id = %s", (next_run, job_id))
    cur.execute("COMMIT")

def main(enqueue):
    cur = conn.cursor()
    while True:
        if is_leader(cur):
            tick(cur, enqueue)
        time.sleep(1)          # standbys keep polling so failover takes about one second
```

## Deduplicate scheduled occurrences

Two scheduler replicas wake up after a pause. Both discover the same missed run and the next valid run. Identify each occurrence by job and intended fire time so a recovery attempt does not collapse distinct runs.

```python
claims = set()
for job, slot in [("daily", 10), ("daily", 10), ("daily", 11)]:
    if (job, slot) not in claims:
        claims.add((job, slot))
print(sorted(claims))
```

```text
[('daily', 10), ('daily', 11)]
```

## Common Interview Questions

- How would you design a distributed task scheduler that ensures each job runs exactly once?
- What is the role of leader election in a distributed scheduler?
- Compare Airflow, Temporal, and a simple cron-based scheduler. When would you use each?
- How do you handle a scheduler that was down when a job was supposed to run?
- What concurrency control mechanisms are important for a distributed task scheduler?

## Real-World Examples

- **Uber (Cadence/Temporal)**: Uber built Cadence (later open-sourced as Temporal) for durable workflow execution. It schedules and executes millions of workflows per day, from trip management to driver onboarding, with strong guarantees about execution completion even through service failures.
- **Apache Airflow (Airbnb)**: Originally built by Airbnb for scheduling data pipelines, Airflow has become the de facto standard for DAG-based workflow orchestration. It schedules thousands of DAGs daily, managing dependencies, retries, and backfills for ETL and ML pipelines.
- **Stripe (async job scheduling)**: Stripe uses a distributed task scheduler for payment processing workflows, subscription billing, and webhook delivery. Each scheduled task (charge a card, send a reminder, retry a failed webhook) must execute reliably with exactly-once semantics.

## Review questions

**1. Why avoid using actual start time?**

Replicas can start milliseconds apart while handling the same scheduled occurrence.

**2. What if the winner dies after claiming?**

Use an expiring claim and recover unfinished work with the original occurrence key.

## Useful Links

- [Designing a Distributed Task Scheduler -- System Design Interview](https://www.educative.io/courses/grokking-modern-system-design-interview-for-engineers-managers/system-design-distributed-task-scheduler)
- [Uber Cherami -- Distributed Task Queue (Uber Engineering)](https://www.uber.com/blog/cherami-message-queue-system/)
- [Temporal -- Durable Execution Platform](https://temporal.io/)
- [Apache Airflow Documentation -- Scheduler](https://airflow.apache.org/docs/apache-airflow/stable/administration-and-deployment/scheduler.html)
- [Quartz Scheduler -- Enterprise Job Scheduling](http://www.quartz-scheduler.org/)
