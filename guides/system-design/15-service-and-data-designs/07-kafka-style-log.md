# A Kafka-Style Log (Kafka)

> **TLDR:** A Kafka-style distributed log is an append-only, partitioned, replicated commit log that decouples producers from consumers and enables high-throughput, fault-tolerant event streaming for modern data architectures.

## Description

- The distributed commit log is one of the most influential abstractions in modern data infrastructure. Pioneered by Apache Kafka at LinkedIn, it provides a unified platform for event streaming, message queuing, data integration, and event sourcing.
- At its core, a Kafka-style log is deceptively simple: an append-only sequence of records, partitioned for parallelism and replicated for durability. This simplicity is its strength -- it enables a single system to replace multiple point-to-point integrations between data producers and consumers.
- A topic represents a logical stream of events (user clicks, orders, sensor readings). Each topic is divided into partitions, where each partition is an ordered, immutable sequence of records stored on disk.
- Producers append records to partitions (choosing the partition by key hash or round-robin), and consumers read records sequentially by offset. Because partitions are independent, they can be distributed across different servers, enabling horizontal scaling of both write throughput and read parallelism.
- Replication provides fault tolerance. Each partition has a leader (which handles all reads and writes) and one or more follower replicas on different brokers.
- The in-sync replica set (ISR) tracks which followers are caught up with the leader. If the leader fails, one of the ISR members is elected as the new leader. The ISR mechanism provides a configurable tradeoff between durability (requiring more replicas to acknowledge writes) and latency (waiting for fewer acknowledgments).
- Consumer groups enable parallel processing of a topic. Consumers in the same group divide the partitions among themselves -- each partition is consumed by exactly one member of the group.
- When a consumer joins or leaves, Kafka rebalances partition assignments. This model makes it easy to scale processing: adding more consumers (up to the number of partitions) increases throughput linearly. Offset management -- tracking each consumer's position in each partition -- enables at-least-once delivery semantics, while idempotent producers and transactional writes provide exactly-once guarantees.
- Log compaction is a powerful alternative retention policy that transforms the log from a time-bounded event stream into a changelog. Instead of deleting old records after a time window, compaction keeps the latest value for each key.
- This makes the log suitable for materializing current-state views -- a consumer reading from the beginning of a compacted log will reconstruct the latest state of every key.

**Commonly asked at:** LinkedIn, Confluent, Uber

## Key Concepts

- **Topic and partitions**: A topic is a logical stream divided into partitions; each partition is an ordered, immutable sequence of records that can be consumed independently for parallelism. The number of partitions determines the maximum parallelism of consumers -- a topic with 12 partitions can have at most 12 consumers in a group processing simultaneously. Partition count is set at topic creation and difficult to change later.

- **Append-only log**: Producers append records to the end of a partition; records are identified by a monotonically increasing offset. Immutability simplifies replication and caching. Because records are never modified in place, followers can replicate by simply tailing the leader's log. The append-only pattern also enables efficient sequential disk I/O, which is why Kafka achieves high throughput on commodity hardware.

- **Replication and ISR**: Each partition has a leader and multiple follower replicas; the in-sync replica set (ISR) determines which followers are caught up and eligible for leader election on failure. A producer can configure the acknowledgment level: acks=0 (fire and forget), acks=1 (leader acknowledges), or acks=all (all ISR members acknowledge). Higher ack levels trade latency for stronger durability guarantees.

- **Consumer groups**: Consumers in the same group split partitions among themselves for parallel processing; Kafka rebalances partition assignments when consumers join or leave. The consumer group abstraction enables both pub/sub (different groups each get all messages) and queue semantics (consumers in the same group share the workload). This dual model eliminates the need for separate message queue and pub/sub systems.

- **Offset management**: Consumers track their position (offset) per partition; committing offsets enables at-least-once delivery, while exactly-once requires idempotent producers and transactional writes. Offsets are stored in a special internal topic (__consumer_offsets). Consumers can reset their offset to replay historical data, a unique capability that traditional message queues do not offer.

- **Log compaction**: An alternative retention policy that keeps the latest value for each key, turning the log into a changelog suitable for materializing state. Compaction is essential for use cases like maintaining a cache of the latest user profile or the current state of an order. It enables "table-log duality" -- a table can be expressed as a compacted log, and a log can materialize a table.

## Diagram

Producers append keyed records to partition leaders, followers replicate them, and each partition is read by exactly one consumer in a group.

```mermaid
flowchart LR
    P1["Producer 1"] -->|"key hash"| L0["Partition 0 leader (broker 1)"]
    P2["Producer 2"] -->|"key hash"| L1["Partition 1 leader (broker 2)"]
    L0 -.->|"replicate"| F0["Partition 0 follower (broker 2)"]
    L1 -.->|"replicate"| F1["Partition 1 follower (broker 3)"]
    L0 --> C1["Consumer A (group billing)"]
    L1 --> C2["Consumer B (group billing)"]
    L0 --> C3["Consumer C (group analytics)"]
    L1 --> C3
    C1 -.->|"commit offset"| O[("__consumer_offsets")]
    C2 -.->|"commit offset"| O
```

## Sample Code

Creating a replicated topic, producing durably with keys, and consuming with manual offset commits for at-least-once processing.

```python
from confluent_kafka import Consumer, Producer
from confluent_kafka.admin import AdminClient, NewTopic

BOOTSTRAP = "localhost:9092"

# 6 partitions allow up to 6 parallel consumers in one group.
AdminClient({"bootstrap.servers": BOOTSTRAP}).create_topics([
    NewTopic("orders", num_partitions=6, replication_factor=3,
             config={"min.insync.replicas": "2"})   # with acks=all, survives one broker loss
])

producer = Producer({
    "bootstrap.servers": BOOTSTRAP,
    "acks": "all",                 # wait for every in-sync replica
    "enable.idempotence": True,    # broker de-duplicates producer retries
})
# The same key always hashes to the same partition, so per-order ordering is preserved.
producer.produce("orders", key="order-42", value=b'{"status": "PAID"}')
producer.flush()

consumer = Consumer({
    "bootstrap.servers": BOOTSTRAP,
    "group.id": "billing",         # partitions are split among members of this group
    "enable.auto.commit": False,   # commit only after processing succeeds
    "auto.offset.reset": "earliest",
})
consumer.subscribe(["orders"])
try:
    while True:
        msg = consumer.poll(1.0)
        if msg is None:
            continue
        if msg.error():
            raise RuntimeError(msg.error())
        print(msg.partition(), msg.offset(), msg.value())   # process the record here
        consumer.commit(message=msg, asynchronous=False)    # crash before this means redelivery
finally:
    consumer.close()
```

## Common Interview Questions

- Design a distributed commit log system. How do you handle partitioning, replication, and consumer coordination?
- Explain the ISR mechanism. What happens when a follower falls behind? How does leader election work?
- What is the difference between at-least-once and exactly-once delivery? How does Kafka achieve exactly-once?
- How would you design a consumer group rebalancing protocol that minimizes processing downtime during rebalances?
- Explain log compaction. How is it different from time-based retention, and what use cases does it enable?

## Real-World Examples

- **LinkedIn**: Created Kafka to unify their data pipeline, using it to stream user activity events, metrics, and database change logs across hundreds of services processing trillions of messages per day.
- **Uber**: Uses Kafka as the backbone of their real-time data platform, processing millions of trip events per second for pricing, dispatch, analytics, and machine learning pipelines.
- **Netflix**: Uses Kafka for real-time event processing, powering their recommendation systems, A/B testing infrastructure, and operational analytics across their global streaming platform.

## Useful Links

- [Apache Kafka Documentation](https://kafka.apache.org/documentation/)
- [Jay Kreps -- The Log: What Every Software Engineer Should Know](https://engineering.linkedin.com/distributed-systems/log-what-every-software-engineer-should-know-about-real-time-datas-unifying)
- [Confluent -- Kafka Internals](https://developer.confluent.io/courses/architecture/get-started/)
- [Martin Kleppmann -- Designing Data-Intensive Applications, Chapter 11](https://dataintensive.net/)
- [Wikipedia -- Apache Kafka](https://en.wikipedia.org/wiki/Apache_Kafka)
