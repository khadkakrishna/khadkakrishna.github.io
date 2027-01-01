# Queue Lag

> **TLDR:** Queue lag (consumer lag) is the difference between the production rate and consumption rate of messages, measured as unprocessed message count or time delay -- it is the single most important health metric for any asynchronous processing system.

## Description

- Queue lag (also called consumer lag) is the difference between the rate at which messages are produced and the rate at which they are consumed, typically measured as the number of unprocessed messages or the time delay between the latest produced message and the last consumed message.
- It is the most important operational health metric for any asynchronous processing system, because growing lag means consumers cannot keep up, leading to stale data, SLA violations, increased memory/disk usage, and eventually cascading failures.
- In Kafka, consumer lag is precisely defined as the offset difference between the log-end offset and the consumer group's committed offset. In SQS, lag is approximated by the "ApproximateNumberOfMessagesVisible" CloudWatch metric.
- Per-partition lag can be aggregated across all partitions to get the total consumer group lag.
- The most common causes of lag are: slow consumer processing, insufficient consumer parallelism, producer traffic spikes, downstream dependency failures, and consumer rebalancing pauses (in Kafka, processing pauses during rebalancing).
- Each cause requires a different remediation strategy, so diagnosing the root cause is the first step.
- The response to lag depends on whether it is transient or persistent. Transient lag from a traffic spike will resolve on its own once the spike passes, as long as the consumer can process faster than the average production rate.
- Persistent lag (lag that grows over time) indicates a fundamental capacity problem that requires scaling consumers, optimizing consumer processing, or throttling producers. Auto-scaling policies that react to lag thresholds are the standard approach.
- Lag and latency are related but distinct metrics. Lag measures how far behind the consumer is (in messages or time); latency measures how long an individual message waits before being processed.
- A system can have high lag but low latency for new messages if the consumer is catching up on a backlog but processing current messages quickly. Both metrics should be monitored.

## When to Use / When to Avoid

- **Monitor lag** in every system that uses asynchronous processing -- task queues, event streams, CDC pipelines, notification systems.
- **Alert on lag** with both absolute thresholds (e.g., >100K messages) and growth rate thresholds (e.g., lag increasing for >5 minutes continuously).
- **Auto-scale on lag** for elastic systems where consumer capacity can be adjusted dynamically.
- **Avoid overreacting** to transient lag spikes from predictable traffic patterns (e.g., daily peak hours); set alert thresholds above normal operating lag.
- **Avoid ignoring lag** in critical pipelines -- even small persistent lag in a CDC pipeline means downstream systems are serving stale data.

## Key Concepts

- **Lag measurement**: In Kafka, lag is the offset difference between the latest produced message and the consumer's committed offset per partition. In SQS, it is the approximate number of visible messages. Precise measurement is critical because lag is the basis for scaling decisions and SLA monitoring.

- **Causes of lag**: Slow consumer processing, insufficient consumer parallelism, producer traffic spikes, downstream dependency failures, and rebalancing pauses all contribute to lag growth. Each cause requires a different remediation strategy, so diagnosing the root cause is the first step.

- **Scaling consumers**: Adding more consumer instances (up to the number of partitions in Kafka) increases throughput. Beyond that, adding partitions is necessary. Auto-scaling policies can react to lag thresholds automatically, scaling up when lag grows and scaling down when it shrinks.

- **Backpressure strategies**: When lag grows beyond acceptable limits, options include scaling consumers (preferred), throttling producers (when consumers cannot scale further), shedding low-priority messages (if priorities exist), or temporarily increasing batch sizes (trading latency for throughput).

- **Lag alerting**: Alerts should fire on both absolute lag (e.g., >100K messages indicating a large backlog) and lag growth rate (e.g., lag increasing for >5 minutes indicating a capacity problem). Each indicates a different failure mode and requires a different response.

- **Lag vs. latency**: Lag measures how far behind the consumer is. End-to-end latency measures how long an individual message waits before processing. Both matter for SLA compliance. A system can have low lag (consumer is nearly caught up) but high latency for individual messages if each one takes a long time to process.

## Diagram

Lag per partition is the log-end offset minus the committed offset, and a monitor turns its size and growth rate into alerts and consumer scale-out decisions.

```mermaid
flowchart TD
    P["Producers"] -->|"append"| LOG["Partition log-end offset"]
    LOG --> CG["Consumer group"]
    CG -->|"commit"| CO["Committed offset"]
    LOG --> M["Lag monitor"]
    CO --> M
    M -->|"lag = log-end minus committed"| E{"Lag evaluation"}
    E -->|"below threshold"| OK["Healthy, do nothing"]
    E -->|"above 100K or growing 5 min"| A["Alert on-call"]
    E -->|"growing and consumers fewer than partitions"| S["Scale out consumers"]
    E -->|"consumers equal partitions"| T["Add partitions or throttle producers"]
    S --> CG
```

## Sample Code

A Python script that computes per-partition and total consumer lag from Kafka offsets and estimates the time to drain the backlog, then makes a scaling decision.

```python
from confluent_kafka import Consumer, TopicPartition

TOPIC, GROUP = "orders", "billing-service"

c = Consumer({"bootstrap.servers": "kafka:9092", "group.id": GROUP,
              "enable.auto.commit": False})

def group_lag() -> dict[int, int]:
    partitions = c.list_topics(TOPIC).topics[TOPIC].partitions
    tps = [TopicPartition(TOPIC, p) for p in partitions]
    committed = c.committed(tps)                  # consumer group's position
    lag = {}
    for tp in committed:
        low, high = c.get_watermark_offsets(tp)   # high = log-end offset
        current = tp.offset if tp.offset >= 0 else low  # -1001 means nothing committed yet
        lag[tp.partition] = high - current
    return lag

def decide(total_lag: int, prev_lag: int, produce_rate: float,
           consume_rate: float, consumers: int, partitions: int) -> str:
    drain_seconds = total_lag / max(consume_rate - produce_rate, 1e-9)
    growing = total_lag > prev_lag
    if total_lag > 100_000 or (growing and drain_seconds > 300):
        if consumers < partitions:
            return "scale_out_consumers"
        return "add_partitions_or_throttle_producers"  # consumers already == partitions
    return "ok"

lag = group_lag()
total = sum(lag.values())
print(f"per-partition lag: {lag}, total: {total}")
print(decide(total, prev_lag=total - 5_000, produce_rate=1200.0,
             consume_rate=900.0, consumers=3, partitions=6))
```

## Compare offset distance and event age

One quiet partition has a single very old record. Another holds hundreds of fresh events. Subtract the next unread offset from the end offset and inspect age separately. Assume consecutive offsets.

```python
now = 1000
for end, cursor, oldest in [(101, 100, 100), (900, 300, 999)]:
    print(end - cursor, now - oldest)
```

```text
1 900
600 1
```

## Common Interview Questions

- What is consumer lag, and why is it the most important metric for async systems?
- How would you diagnose the root cause of growing consumer lag in a Kafka-based system?
- What are the strategies for handling a sudden spike in consumer lag?
- How do you decide when to add more consumer instances versus adding more partitions?
- Explain the difference between consumer lag and end-to-end message latency.

## Real-World Examples

- **LinkedIn (Burrow)**: LinkedIn built Burrow, an open-source Kafka consumer lag monitoring tool, because consumer lag was their most critical operational metric. Burrow evaluates lag behavior over a sliding window rather than at a single point in time, distinguishing between transient spikes and persistent lag growth.
- **Uber**: Monitors Kafka consumer lag across thousands of topic-consumer pairs. Auto-scaling rules adjust consumer fleet size based on lag thresholds. When lag spikes during peak ride request hours, additional consumer instances are spun up automatically.
- **Datadog**: Provides built-in Kafka consumer lag monitoring as a first-class feature, reflecting its importance as a universal operational metric. Their monitoring dashboards show lag per partition, consumer group, and topic.

## Review questions

**1. Which partition misses a one-minute objective?**

The first is 900 seconds behind even though only one event remains.

**2. When can offset distance miscount actual records?**

Compaction or skipped offsets can leave holes. Inspect readable records and event times.

## Useful Links

- [Apache Kafka -- Monitoring Consumer Lag](https://kafka.apache.org/documentation/#monitoring)
- [Burrow -- Kafka Consumer Lag Checking (LinkedIn)](https://github.com/linkedin/Burrow)
- [Amazon SQS -- Monitoring Queue Metrics with CloudWatch](https://docs.aws.amazon.com/AWSSimpleQueueService/latest/SQSDeveloperGuide/sqs-monitoring-using-cloudwatch.html)
- [Confluent -- Kafka Consumer Lag Monitoring](https://docs.confluent.io/platform/current/kafka/monitoring.html)
- [Datadog -- Monitoring Kafka Consumer Lag](https://www.datadoghq.com/blog/monitoring-kafka-performance-metrics/)
