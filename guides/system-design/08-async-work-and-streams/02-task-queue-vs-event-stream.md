# Task Queue vs Event Stream

> **TLDR:** Task queues deliver each message to exactly one consumer for processing (point-to-point), while event streams broadcast events to all subscribers and retain an ordered log for replay -- choosing the right primitive shapes the entire async architecture.

## Description

- Task queues and event streams are two fundamental primitives for asynchronous communication, and they have fundamentally different semantics.
- A task queue distributes work items to exactly one consumer (point-to-point / competing consumers pattern), while an event stream broadcasts events to all interested subscriber groups (publish-subscribe) and retains an ordered, replayable log.
- A task queue (SQS, RabbitMQ, Celery, Sidekiq) is designed for job processing. A producer places a work item on the queue, and exactly one consumer picks it up, processes it, and acknowledges completion. The message is then deleted from the queue.
- If the consumer fails before acknowledging, the message becomes visible again. This model is ideal for work that needs to be done exactly once (or at-least-once with idempotency): sending an email, resizing an image, processing a payment.
- An event stream (Kafka, Kinesis, Pulsar) is designed for event broadcasting and log retention. A producer publishes an event to a topic, and the event is retained in an ordered, durable log for a configurable period.
- Multiple independent consumer groups can each read the same event at their own pace. A single "order placed" event might be consumed by the inventory service, the analytics pipeline, the search indexer, and the notification service, each independently. New consumers can replay all historical events.
- The retention model is the most significant difference. Task queues delete messages after acknowledgment -- once a job is done, it is gone. Event streams retain messages regardless of consumption, creating a durable log of record that can be replayed.
- This makes event streams essential for event sourcing, change data capture (CDC), audit logging, and any scenario where you need to reconstruct state from history.
- Ordering guarantees also differ significantly. Event streams preserve ordering within a partition, which is critical for maintaining consistency in downstream materialized views.
- Task queues generally do not guarantee ordering, especially with multiple consumers and retries. Some queues (SQS FIFO, RabbitMQ with single consumers) offer ordering, but often at the cost of throughput.

## Types / Categories

- **Simple task queue**: Single-consumer-per-message, no retention after acknowledgment. Examples: SQS Standard, RabbitMQ work queues, Redis BRPOP.
- **Priority task queue**: Messages have priorities, and higher-priority messages are delivered first. Examples: RabbitMQ priority queues, custom implementations with sorted sets.
- **FIFO task queue**: Strictly ordered, exactly-once-processing queues. Examples: SQS FIFO, Azure Service Bus sessions.
- **Partitioned event stream**: Ordered within partitions, retained for replay, multiple consumer groups. Examples: Kafka, Kinesis, Pulsar, Redpanda.
- **Log-compacted stream**: Like a partitioned event stream but retains only the latest value per key (like a snapshot). Examples: Kafka with log compaction, used for CDC and state synchronization.

## Key Concepts

- **Delivery semantics**: Task queues deliver each message to exactly one consumer (competing consumers pattern). Event streams deliver each message to all consumer groups (fan-out). This is the fundamental semantic difference. A task queue says "someone needs to do this work"; an event stream says "this thing happened."

- **Retention**: Task queues delete messages after acknowledgment. Event streams (Kafka, Kinesis) retain messages for a configurable period, enabling replay and late-joining consumers. Retention makes event streams suitable as a system of record, not just a communication channel.

- **Ordering guarantees**: Event streams preserve ordering within a partition. Task queues may deliver messages out of order, especially with retries and multiple consumers. If ordering matters (e.g., processing user events in sequence), event streams with per-user partition keys are the right choice.

- **Consumer independence**: Event stream consumers maintain their own offsets and can reprocess the entire log independently. If a new service needs historical data, it can read from the start. Task queue consumers share a single processing state -- once a message is consumed and acknowledged, it is gone.

- **Use case fit**: Task queues are ideal for job processing (image resize, PDF generation, email sending) where work should be done exactly once. Event streams are ideal for event-driven architectures, CDC, analytics pipelines, and any scenario requiring replay or multiple consumers.

- **Backpressure behavior**: Task queues provide natural backpressure (work piles up and queue depth grows if consumers are slow). Event streams rely on consumer lag monitoring and partition-level scaling. In both cases, monitoring (queue depth or consumer lag) is essential for operational health.

## Diagram

A task queue hands each message to exactly one competing consumer and deletes it, while an event stream keeps an ordered log that every consumer group reads independently by offset.

```mermaid
flowchart LR
    subgraph TQ["Task queue: competing consumers"]
        P1["Producer"] --> Q1["Queue"]
        Q1 -->|"msg 1"| W1["Worker A"]
        Q1 -->|"msg 2"| W2["Worker B"]
        Q1 -.->|"deleted after ack"| X1["Gone"]
    end
    subgraph ES["Event stream: retained log"]
        P2["Producer"] --> L["Partition log: e0 e1 e2 e3"]
        L -->|"offset 3"| G1["Group: inventory"]
        L -->|"offset 1"| G2["Group: analytics"]
        L -->|"offset 0, replay"| G3["Group: new service"]
    end
```

## Sample Code

A small in-memory simulation contrasting the two models: the queue pops each message once, while the log lets every consumer group track its own offset and replay from zero.

```python
from collections import deque

class TaskQueue:
    def __init__(self):
        self.items = deque()
    def publish(self, msg):
        self.items.append(msg)
    def consume(self):
        # competing consumers: whoever calls first gets it, and it is removed
        return self.items.popleft() if self.items else None

class EventLog:
    def __init__(self):
        self.log = []                    # retained, append-only
        self.offsets = {}                # consumer group -> next offset to read
    def publish(self, event):
        self.log.append(event)
    def poll(self, group, max_records=10):
        start = self.offsets.get(group, 0)
        batch = self.log[start:start + max_records]
        self.offsets[group] = start + len(batch)   # commit offset
        return batch
    def seek_to_beginning(self, group):
        self.offsets[group] = 0                    # replay history

queue, stream = TaskQueue(), EventLog()
for i in range(3):
    queue.publish(f"resize-image-{i}")
    stream.publish({"type": "order.placed", "order_id": i})

print(queue.consume(), queue.consume())            # worker A and B get different jobs
print(stream.poll("inventory"))                    # all 3 events
print(stream.poll("analytics", max_records=1))     # same events, own pace
print(stream.poll("inventory"))                    # [] -> caught up
stream.seek_to_beginning("inventory")
print(len(stream.poll("inventory")))               # 3 -> replay works, queue cannot do this
```

## Replay facts for a new consumer

Two workers divide tasks, while billing and analytics each need every completed sale. An offset per consumer lets one application replay old facts without disturbing the other.

```python
events = ["a", "b", "c", "d"]
print(events[::2], events[1::2])
for offset in (1, 3):
    print(events[offset:])
```

```text
['a', 'c'] ['b', 'd']
['b', 'c', 'd']
['d']
```

## Common Interview Questions

- What is the fundamental difference between a task queue and an event stream?
- When would you choose Kafka over SQS, and vice versa?
- How do ordering guarantees differ between task queues and event streams?
- Explain consumer groups in Kafka. How do they differ from competing consumers on a task queue?
- Can you use Kafka as a task queue? What are the tradeoffs?

## Real-World Examples

- **Shopify (SQS + Kafka)**: Shopify uses SQS for job processing (sending order confirmation emails, generating invoices) and Kafka for event streaming (broadcasting product updates to search indexers, analytics pipelines, and partner integrations). The two systems serve complementary roles.
- **LinkedIn (Kafka)**: LinkedIn built Kafka originally for their activity stream and operational metrics pipeline. Every user action (profile view, connection request, post interaction) is published as an event to Kafka topics, consumed by dozens of downstream services including recommendations, analytics, and notifications.
- **GitHub (Redis + Kafka)**: GitHub uses Redis-backed queues (Resque/Sidekiq) for background job processing (sending notifications, running CI triggers) and Kafka for event streaming (webhook delivery, audit logging, analytics).

## Review questions

**1. Which reader is farther behind?**

The consumer at offset one has three remaining events. The one at three has one.

**2. What limits replay?**

The required history must still be retained and the consumer must understand historical schemas.

## Useful Links

- [Kafka vs. RabbitMQ -- Confluent (Jay Kreps)](https://www.confluent.io/blog/kafka-fastest-messaging-system/)
- [Designing Data-Intensive Applications -- Message Brokers vs. Event Logs (Martin Kleppmann)](https://dataintensive.net/)
- [Amazon SQS vs. Amazon Kinesis -- AWS Documentation](https://aws.amazon.com/sqs/faqs/)
- [RabbitMQ Tutorials -- Work Queues and Publish/Subscribe](https://www.rabbitmq.com/tutorials)
- [The Log: What Every Software Engineer Should Know (Jay Kreps)](https://engineering.linkedin.com/distributed-systems/log-what-every-software-engineer-should-know-about-real-time-datas-unifying)
