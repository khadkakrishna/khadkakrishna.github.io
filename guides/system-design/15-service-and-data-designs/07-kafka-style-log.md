# A Kafka-Style Log (Kafka)

> **TLDR:** A Kafka-style log is an append-only, partitioned, replicated commit log stored as segment files on disk, where per-partition ordering, ISR-based replication with a high watermark, consumer-group offsets and log compaction combine to give high-throughput, replayable, fault-tolerant event streaming.

## Why a log

The distributed commit log, popularized by Apache Kafka at LinkedIn, replaces a mesh of point-to-point integrations with one shared, durable, ordered stream. Its power comes from a few deliberate restrictions:

- **Append-only**: records are never modified in place, so writes are sequential disk I/O, replication is "tail the leader's file", and caching is trivial.
- **Consumers own their position**: the broker does not track per-message acknowledgements; each consumer group stores an offset. Reading is cheap, many independent groups can read the same data, and any group can rewind and replay.
- **Ordering only within a partition**: giving up global order is what lets the log scale horizontally.

These make a log different from a traditional queue, where messages are deleted once acknowledged and replay is impossible. For when to use which, see [Task Queue vs Event Stream](../08-async-work-and-streams/02-task-queue-vs-event-stream.md).

**Commonly asked at:** LinkedIn, Confluent, Uber

## Topics, partitions and keys

A **topic** is a named stream (orders, clicks, CDC events). It is split into **partitions**, each an ordered sequence of records identified by a monotonically increasing **offset**. Partitions are the unit of parallelism, placement and ordering:

- **Write scaling**: partitions spread across brokers, so total write throughput grows with brokers.
- **Read scaling**: within one consumer group, each partition is read by exactly one consumer, so the partition count caps a group's parallelism.
- **Ordering**: the producer's partitioner hashes the record key (the Java client's default uses murmur2) to choose the partition, so all records for one key are ordered relative to each other. Records without keys are spread across partitions for balance, with no ordering guarantee.

### Choosing the partition count and key

- Pick the key as the entity whose events must stay ordered: `order_id`, `account_id`, `device_id`. A low-cardinality or skewed key (country, a single big tenant) creates hot partitions.
- Partition count can be increased but not decreased, and increasing it changes `hash(key) % partitions` for most keys, so a key's new records land on a different partition than its old ones. Ordering per key is broken across the change. Over-provision moderately up front instead of planning to grow.
- Very high partition counts are not free: each partition has files, replication work and leadership to manage, and recovery after a broker failure takes longer.

## Storage internals

Each partition replica is a directory of **segment files**. The active segment receives appends; when it reaches a size or age limit it is closed and a new one starts. Each segment has a sparse **offset index** (offset to byte position) and a **time index** (timestamp to offset), both memory-mapped.

Why this is fast:

- **Sequential I/O and the page cache**: appends go to the end of a file and reads usually hit recently written data, which the OS page cache already holds. Kafka relies on the page cache rather than its own heap cache.
- **Batching and compression**: producers batch records per partition and compress whole batches; brokers store batches as-is, so the same compressed bytes go to disk, to followers and to consumers.
- **Zero-copy reads**: for plaintext connections, brokers can send file bytes to the socket with `sendfile`, avoiding copies through user space. TLS prevents this optimization because bytes must be encrypted in user space.
- **Cheap retention**: time- or size-based retention deletes whole closed segments, a file unlink, not a row-by-row delete.

See [Log-Structured Storage](../07-storage-engines/07-log-structured-storage.md) and [Append-Only Stream Layer](../07-storage-engines/18-append-only-stream-layer.md).

### Worked example: a minimal segmented log

A toy single-partition log with segment rolling, lookup by offset and segment-based retention. It keeps a dense in-memory index for brevity; Kafka keeps a sparse on-disk index and scans forward from the nearest entry.

```python
import bisect
import os
import struct

HEADER = struct.Struct(">QI")          # (offset: u64, payload length: u32)

class SegmentedLog:
    """Append-only log split into segment files named by their base offset."""

    def __init__(self, directory: str, segment_bytes: int = 1024) -> None:
        self.dir, self.segment_bytes = directory, segment_bytes
        os.makedirs(directory, exist_ok=True)
        self.base_offsets: list[int] = []       # sorted base offset of each segment
        self.positions: dict[int, list[tuple[int, int]]] = {}  # base -> [(offset, byte pos)]
        self.next_offset = 0
        self._roll()

    def _path(self, base: int) -> str:
        return os.path.join(self.dir, f"{base:020d}.log")   # Kafka-style zero-padded name

    def _roll(self) -> None:
        self.base_offsets.append(self.next_offset)
        self.positions[self.next_offset] = []
        open(self._path(self.next_offset), "ab").close()

    def append(self, payload: bytes) -> int:
        base = self.base_offsets[-1]
        path = self._path(base)
        if os.path.getsize(path) + HEADER.size + len(payload) > self.segment_bytes:
            self._roll()
            base, path = self.base_offsets[-1], self._path(self.base_offsets[-1])
        with open(path, "ab") as f:
            pos = f.tell()
            f.write(HEADER.pack(self.next_offset, len(payload)) + payload)
        self.positions[base].append((self.next_offset, pos))
        self.next_offset += 1
        return self.next_offset - 1

    def read(self, offset: int, max_records: int = 10) -> list[tuple[int, bytes]]:
        i = bisect.bisect_right(self.base_offsets, offset) - 1   # segment holding offset
        out = []
        for base in self.base_offsets[max(i, 0):]:
            entries = self.positions[base]
            j = bisect.bisect_left(entries, (offset, -1))
            if j == len(entries):
                continue
            with open(self._path(base), "rb") as f:
                f.seek(entries[j][1])
                while len(out) < max_records and (header := f.read(HEADER.size)):
                    off, length = HEADER.unpack(header)
                    out.append((off, f.read(length)))
            if len(out) >= max_records:
                break
        return out

    def delete_segments_before(self, offset: int) -> None:
        """Retention: drop whole segments whose records are all older than `offset`."""
        while len(self.base_offsets) > 1 and self.base_offsets[1] <= offset:
            base = self.base_offsets.pop(0)
            os.remove(self._path(base))
            del self.positions[base]

log = SegmentedLog("/tmp/minilog", segment_bytes=64)
for i in range(8):
    log.append(f"event-{i}".encode())
print(sorted(os.listdir("/tmp/minilog")))
print(log.read(3, max_records=3))
log.delete_segments_before(4)
print(sorted(os.listdir("/tmp/minilog")), log.read(0, max_records=2))
```

```text
['00000000000000000000.log', '00000000000000000003.log', '00000000000000000006.log']
[(3, b'event-3'), (4, b'event-4'), (5, b'event-5')]
['00000000000000000003.log', '00000000000000000006.log'] [(3, b'event-3'), (4, b'event-4')]
```

Retention to offset 4 removed only the first segment (offsets 0-2): the segment holding offsets 3-5 survives because it still contains offset 4 and later. That is exactly how Kafka behaves, which is why retention is approximate at segment granularity, and why a consumer asking for an offset that was deleted gets reset according to `auto.offset.reset`.

## Replication, ISR and the high watermark

Each partition has one **leader** replica and several **followers** on other brokers. Producers write to the leader; followers continuously fetch from it, like consumers.

- The **in-sync replica set (ISR)** is the leader plus followers that have caught up recently (a follower that falls behind for longer than `replica.lag.time.max.ms` is removed).
- The **high watermark** is the highest offset replicated to all ISR members. Consumers only see records below it, so a consumer never reads a record that could disappear after a leader failover.
- With **`acks=all`**, the leader acknowledges a write only once all current ISR members have it. **`min.insync.replicas`** sets the minimum ISR size for such writes; if the ISR shrinks below it, the producer gets an error instead of a falsely durable acknowledgment.
- If the leader fails, the controller picks a new leader from the ISR. With **`unclean.leader.election.enable=false`** (the default), an out-of-sync replica is never promoted, trading availability for no data loss.
- Leader epochs let a returning former leader truncate any records it had that the new leader never committed, so replicas converge.

| Producer setting | Durability | Latency | Typical use |
| --- | --- | --- | --- |
| `acks=0` | Lost if the leader never receives it | Lowest | Metrics where loss is fine |
| `acks=1` | Lost if the leader dies before followers copy it | Low | Legacy default for logs |
| `acks=all` + `min.insync.replicas=2`, RF=3 | Survives one broker loss without data loss | Higher | Business events (orders, payments) |

Recent Kafka producers default to `acks=all` with idempotence enabled. See [Replication](../06-distributed-coordination/03-replication.md).

### Cluster metadata: KRaft

Partition leadership, ISR membership and topic configuration are cluster metadata. Older Kafka stored it in ZooKeeper; modern Kafka uses KRaft, a Raft-based controller quorum that stores metadata as its own replicated log, and Kafka 4.0 removed ZooKeeper support entirely. Using a log to manage the log keeps failover fast and metadata ordered. See [Consensus](../06-distributed-coordination/06-consensus.md) and [Leader Election](../06-distributed-coordination/07-leader-election.md).

## Consumer groups

Consumers that share a `group.id` split a topic's partitions among themselves (queue semantics); different groups each receive every record (pub/sub semantics). One group coordinator broker tracks membership and committed offsets in the internal `__consumer_offsets` topic, itself a compacted log.

**Rebalancing** happens when members join, leave, crash or the subscription changes. The classic protocol paused consumption across the whole group during a rebalance. Ways to reduce the impact:

- The **cooperative sticky assignor** moves only the partitions that need to move, so other members keep consuming.
- **Static membership** (`group.instance.id`) lets a consumer restart within a timeout without triggering a rebalance, which helps rolling deploys.
- The newer broker-driven consumer group protocol (KIP-848) moves assignment logic to the broker and makes rebalances incremental by design.

**Consumer lag** (latest offset minus committed offset, per partition) is the key health metric. Growing lag means consumers cannot keep up; adding consumers only helps up to the partition count. See [Queue Lag](../08-async-work-and-streams/04-queue-lag.md).

```bash
# Create a topic, then inspect a group's per-partition lag.
kafka-topics.sh --bootstrap-server localhost:9092 --create --topic orders \
  --partitions 6 --replication-factor 3 --config min.insync.replicas=2

kafka-consumer-groups.sh --bootstrap-server localhost:9092 --describe --group billing
# Output columns include TOPIC, PARTITION, CURRENT-OFFSET, LOG-END-OFFSET, LAG and CONSUMER-ID.
```

## Delivery semantics

| Semantics | How | Failure behaviour |
| --- | --- | --- |
| At-most-once | Commit the offset before processing | A crash after commit skips the record |
| At-least-once | Process, then commit | A crash before commit redelivers the record; make processing idempotent |
| Exactly-once (within Kafka) | Idempotent producer + transactions + `read_committed` consumers | Output records and input offsets commit atomically |

How the pieces work:

- **Idempotent producer**: the broker assigns a producer id and tracks a sequence number per partition, so a retried batch that already landed is discarded instead of duplicated.
- **Transactions**: a producer with a `transactional.id` writes to several partitions and commits the consumed offsets in the same transaction. Consumers with `isolation.level=read_committed` skip records from aborted transactions.
- **The boundary**: exactly-once covers Kafka-to-Kafka pipelines. Writing to an external database or calling an API is still at-least-once unless the sink is idempotent (upsert by key, de-duplicate by event id) or participates in the same commit.

## Log compaction

With `cleanup.policy=compact`, Kafka retains at least the latest record for every key instead of deleting by age. The background cleaner rewrites old segments, dropping records superseded by a newer value for the same key. Properties to know:

- Order and offsets are preserved; compaction leaves gaps in offsets, it never renumbers.
- A record with a key and a null value is a **tombstone**: it deletes the key, and is itself removed after `delete.retention.ms`, giving consumers time to see the delete.
- The active segment is never compacted, so the latest few duplicates of a key are always present; consumers must treat the topic as "latest value wins".
- Use cases: database changelogs (CDC), the latest profile or configuration per key, Kafka Streams state store changelogs and `__consumer_offsets` itself. Replaying a compacted topic from the start rebuilds the current table, the stream-table duality.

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

```mermaid
sequenceDiagram
    participant P as Producer
    participant L as "Leader (broker 1)"
    participant F as "Follower (broker 2)"
    participant C as Consumer
    P->>L: produce batch (acks=all)
    L->>L: append to active segment
    F->>L: fetch from offset N
    L-->>F: batch
    F->>F: append, then next fetch reports progress
    L->>L: advance high watermark
    L-->>P: ack
    C->>L: fetch
    L-->>C: records below high watermark only
```

## Worked example: confluent-kafka client

Creating a replicated topic, producing durably with keys, and consuming with manual offset commits for at-least-once processing.

```python
from confluent_kafka import Consumer, KafkaException, Producer
from confluent_kafka.admin import AdminClient, NewTopic

BOOTSTRAP = "localhost:9092"

# 6 partitions allow up to 6 parallel consumers in one group.
admin = AdminClient({"bootstrap.servers": BOOTSTRAP})
futures = admin.create_topics([
    NewTopic("orders", num_partitions=6, replication_factor=3,
             config={"min.insync.replicas": "2"})   # with acks=all, survives one broker loss
])
for topic, fut in futures.items():
    try:
        fut.result()                                 # create_topics is asynchronous
    except KafkaException as e:
        print(f"{topic}: {e}")                       # e.g. topic already exists

def on_delivery(err, msg):
    if err is not None:
        print("delivery failed:", err)               # alert or retry at the application level

producer = Producer({
    "bootstrap.servers": BOOTSTRAP,
    "acks": "all",                 # wait for every in-sync replica
    "enable.idempotence": True,    # broker de-duplicates producer retries
    "linger.ms": 5,                # small delay to build larger batches
    "compression.type": "zstd",
})
# The same key always hashes to the same partition, so per-order ordering is preserved.
producer.produce("orders", key="order-42", value=b'{"status": "PAID"}', on_delivery=on_delivery)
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
            raise KafkaException(msg.error())
        print(msg.partition(), msg.offset(), msg.key(), msg.value())   # process the record here
        consumer.commit(message=msg, asynchronous=False)    # crash before this means redelivery
finally:
    consumer.close()
```

Committing synchronously after every message is the simplest correct pattern but limits throughput; production consumers usually process a batch and commit once per batch, accepting that a crash redelivers that batch.

### Exactly-once consume-transform-produce

```python
from confluent_kafka import Consumer, Producer

consumer = Consumer({
    "bootstrap.servers": "localhost:9092",
    "group.id": "enricher",
    "enable.auto.commit": False,
    "isolation.level": "read_committed",          # never see aborted records
})
producer = Producer({
    "bootstrap.servers": "localhost:9092",
    "transactional.id": "enricher-1",             # stable per instance; fences zombies
})
producer.init_transactions()
consumer.subscribe(["orders"])

while True:
    msgs = consumer.consume(num_messages=500, timeout=1.0)
    if not msgs:
        continue
    producer.begin_transaction()
    try:
        for m in msgs:
            if m.error():
                continue
            producer.produce("orders-enriched", key=m.key(), value=m.value().upper())
        # Commit the input offsets inside the same transaction as the outputs.
        producer.send_offsets_to_transaction(
            consumer.position(consumer.assignment()),
            consumer.consumer_group_metadata(),
        )
        producer.commit_transaction()
    except Exception:
        producer.abort_transaction()
        raise    # simplest recovery: restart and resume from the last committed offsets
```

If the process crashes mid-batch, the transaction aborts: neither the enriched records nor the offset advance become visible, and the batch is reprocessed. A restarted instance with the same `transactional.id` fences off the old one, so a "zombie" cannot commit stale work.

## Designing it from scratch: interview outline

If asked to design a distributed log rather than use Kafka, cover these in order:

1. **API**: `append(topic, key, value) -> (partition, offset)`, `read(topic, partition, offset, max_bytes)`, `commit(group, partition, offset)`.
2. **Partitioning**: hash of key to partition; partition-to-broker assignment kept in a metadata store.
3. **Storage**: segment files plus sparse offset/time indexes; retention by segment deletion; optional compaction.
4. **Replication**: leader per partition, followers pull, ISR plus high watermark for visibility, configurable acks.
5. **Metadata and failover**: a consensus-backed controller that owns leadership and ISR changes, with epochs to fence old leaders.
6. **Consumers**: group coordinator, partition assignment, offsets stored in a compacted internal topic.
7. **Operations**: lag monitoring, partition reassignment for rebalancing brokers, quotas per client, tiered storage for old segments.

## Real-World Examples

- **LinkedIn**: Built Kafka to unify activity tracking, metrics and database change streams across many services, and open-sourced it through the Apache Software Foundation.
- **Uber**: Has written about running very large Kafka deployments as the backbone of real-time pipelines for trips, pricing and analytics.
- **Netflix**: Uses Kafka as part of its data pipeline infrastructure for routing events to stream processing and analytics systems.

## Review questions

**1. Why does Kafka guarantee ordering only within a partition?**
Global ordering would require a single sequencer for all writes, which caps throughput at one machine. Ordering per partition lets partitions be written and read in parallel on different brokers. Applications get the ordering they usually need by keying records so that related events share a partition.

**2. What goes wrong when you increase a topic's partition count?**
The partitioner maps keys with `hash(key) % partitions`, so most keys move to a different partition. New records for a key land on a new partition while older records sit on the old one, and consumers may process them out of order. Partition count cannot be decreased, so choose it with headroom.

**3. What is the high watermark and why can't consumers read past it?**
It is the highest offset replicated to every in-sync replica. Records above it exist only on some replicas and could be truncated if the leader fails and a follower without them takes over. Hiding them prevents consumers from acting on records that later vanish.

**4. With RF=3, `acks=all` and `min.insync.replicas=2`, what happens when two brokers fail?**
The ISR shrinks to one replica, below the minimum, so producers using `acks=all` receive errors (not enough replicas) and writes stop, while committed data remains readable from the surviving replica. The cluster chooses consistency over availability; with one broker down, writes continue normally.

**5. How does the idempotent producer prevent duplicates?**
The broker assigns the producer an id and tracks the last sequence number per partition. Each batch carries its sequence number; if a retry arrives with a sequence number already written, the broker acknowledges it without appending again. This removes duplicates caused by producer retries, not duplicates created by application logic.

**6. Why is "exactly-once" in Kafka limited, and how do you extend it to a database sink?**
Transactions atomically commit output records and consumed offsets inside Kafka, so Kafka-to-Kafka pipelines are exactly-once. External side effects are outside the transaction; a crash can repeat them. Make the sink idempotent (upsert by key, unique event id) or store the consumed offset in the same database transaction as the output and resume from it.

**7. What does log compaction guarantee, and what does it not?**
It guarantees that at least the latest value for every key is retained, offsets and order are preserved, and tombstones eventually delete keys. It does not guarantee only one record per key at any moment (the active segment is not compacted, and cleaning runs in the background), so consumers must apply "latest value wins".

**8. Why is Kafka fast on ordinary disks?**
Appends and most reads are sequential and served from the OS page cache; producers batch and compress records, and brokers store and forward batches without re-encoding; plaintext reads can use zero-copy `sendfile`; and retention deletes whole segment files. The design avoids random I/O and per-message bookkeeping.

**9. Consumer lag keeps growing. What do you check and what can you do?**
Check whether lag is spread across all partitions (consumers too slow overall) or concentrated in a few (hot keys or a stuck consumer). Optimize processing, batch commits, scale consumers up to the partition count, increase partitions for future data if needed, and fix skewed keys. Also check for frequent rebalances, which stall consumption.

**10. Why does a consumer group rebalance hurt, and how do you reduce it?**
With the classic eager protocol, all members stop and give up partitions until a new assignment is agreed, so consumption pauses group-wide. Use the cooperative sticky assignor, static membership for restarts, sensible session and poll timeouts, or the newer broker-driven protocol, which all limit how many partitions move and how long processing stops.

## Useful Links

- [Apache Kafka Documentation](https://kafka.apache.org/documentation/)
- [Jay Kreps -- The Log: What Every Software Engineer Should Know About Real-Time Data's Unifying Abstraction](https://engineering.linkedin.com/distributed-systems/log-what-every-software-engineer-should-know-about-real-time-datas-unifying)
- [Confluent Developer -- Kafka Internals](https://developer.confluent.io/courses/architecture/get-started/)
- [confluent-kafka Python client documentation](https://docs.confluent.io/platform/current/clients/confluent-kafka-python/html/index.html)
- [Martin Kleppmann -- Designing Data-Intensive Applications](https://dataintensive.net/)
- [Wikipedia -- Apache Kafka](https://en.wikipedia.org/wiki/Apache_Kafka)
