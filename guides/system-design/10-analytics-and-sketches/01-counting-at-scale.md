# Counting at Scale

> **TLDR:** Counting events at massive throughput requires distributing writes across shards, buffering increments, and often accepting approximate results -- techniques that trade perfect accuracy for the ability to handle millions of events per second.

## Description

- Counting events like page views, clicks, purchases, and likes seems trivial at low volume, but at millions of events per second a single counter row becomes a serialization bottleneck where every concurrent writer contends for the same lock.
- This is the fundamental challenge of counting at scale: a single counter is a single point of contention.
- Sharded counters split one logical counter into N physical shards so that writes are distributed across partitions rather than concentrating on a single row.
- Write-behind buffering accumulates increments locally in memory or a local log and flushes them in periodic batches, converting many small writes into fewer large ones.
- Stream processors like Apache Flink or Kafka Streams can pre-aggregate events at the edge before they ever touch the central store.
- Reliability is another dimension: networks drop packets, clients retry, and exactly-once delivery is expensive. Idempotency keys attached to each event allow the system to deduplicate retries without losing real events.
- The system must also tolerate clock skew, out-of-order arrivals, and node failures while keeping the displayed count reasonably fresh.
- When even sharded exact counters cannot keep up, probabilistic data structures enter the picture. HyperLogLog estimates distinct counts using kilobytes of memory, and Count-Min Sketch approximates frequencies.
- These sketches sacrifice a small, bounded amount of accuracy for dramatic savings in memory and throughput, and they are mergeable -- partial results from different nodes or time windows can be combined without touching the raw data.
- Most production systems use a layered approach: a fast, approximate counter for real-time display (backed by Redis or in-memory accumulators), and a slow, exact counter produced by a batch pipeline that reconciles the final numbers hours or days later.
- This two-phase architecture gives users instant feedback while preserving auditability.

## Types / Categories

- **Sharded counters** -- Split one logical counter across N physical shards (e.g., N Redis keys or N database rows), reducing write contention proportionally; readers sum all shards.
- **Write-behind / batched counters** -- Buffer increments in memory or a local write-ahead log and flush to the backing store periodically, amortizing I/O overhead.
- **Stream-aggregated counters** -- Use a streaming framework (Flink, Kafka Streams, Spark Streaming) to pre-aggregate events before writing, reducing the fanout to the central store.
- **Probabilistic counters** -- Use sketches like HyperLogLog (distinct count) or Count-Min Sketch (frequency estimate) when a bounded error rate is acceptable.
- **Cell-based / CRDTs** -- Use conflict-free replicated data types (e.g., G-Counter, PN-Counter) that converge across replicas without coordination, suitable for multi-region setups.

## Key Concepts

- **Sharded counters** -- Split a single counter across N shards to reduce write contention; readers sum the shards to get the total. The number of shards is typically tuned based on observed write throughput -- too few shards still bottleneck, while too many add read amplification. Some systems dynamically adjust the shard count based on load.

- **Write-behind buffering** -- Accumulate increments in memory or a local log and flush to the data store in batches. This converts many small writes into fewer large writes, dramatically improving throughput. The trade-off is that a crash before a flush can lose buffered counts, so the buffer is often backed by a durable local log.

- **Idempotency** -- Use unique event IDs to avoid double-counting on retries. Every event carries a globally unique identifier; the system checks whether it has already processed that ID before incrementing. In high-throughput systems, maintaining a full set of seen IDs is expensive, so bloom filters or time-windowed dedup stores are used instead.

- **Eventual consistency** -- Accept that the displayed count may lag behind the true count by a bounded window. Users rarely need the count to be exact to the millisecond; a few seconds of staleness is usually acceptable. This relaxation is what makes sharding and buffering viable.

- **Probabilistic counting** -- Trade exact values for approximate ones using sketches (HyperLogLog, Count-Min) when the error budget allows. These data structures use orders of magnitude less memory than exact sets and support merge operations, making them ideal for distributed systems.

- **Pre-aggregation** -- Compute partial counts at the edge or in stream processors to reduce the load on the central store. For example, each application server might maintain a local counter and flush it every 5 seconds, reducing the write rate to the database by a factor of thousands.

## Diagram

Writers spread increments across counter shards and buffer them locally, while readers sum the shards to get the total.

```mermaid
flowchart LR
    W1["Writer 1"] --> B1["Local buffer (batch increments)"]
    W2["Writer 2"] --> B2["Local buffer (batch increments)"]
    W3["Writer 3"] --> B3["Local buffer (batch increments)"]
    B1 -->|"random shard"| S0["Shard 0"]
    B2 -->|"random shard"| S1["Shard 1"]
    B3 -->|"random shard"| S2["Shard 2"]
    B1 -->|"random shard"| S2
    B2 -->|"random shard"| S0
    S0 --> R["Reader: SUM of shards"]
    S1 --> R
    S2 --> R
    R --> C["Cached total (refresh every 1-5s)"]
```

## Sample Code

A sharded counter with write buffering: increments are batched locally, flushed to a random shard, and reads sum all shards.

```python
import random
import threading
from collections import defaultdict


class ShardedCounter:
    def __init__(self, num_shards: int = 16, flush_threshold: int = 100):
        self.shards = [0] * num_shards
        self.locks = [threading.Lock() for _ in range(num_shards)]  # one lock per shard
        self.flush_threshold = flush_threshold
        self.buffer = defaultdict(int)  # key -> pending local increments
        self.buf_lock = threading.Lock()

    def incr(self, key: str, n: int = 1) -> None:
        with self.buf_lock:
            self.buffer[key] += n
            if self.buffer[key] < self.flush_threshold:
                return  # keep buffering, no shared write yet
            pending, self.buffer[key] = self.buffer[key], 0
        self._flush(pending)

    def _flush(self, pending: int) -> None:
        # Random shard choice spreads contention across num_shards locks
        i = random.randrange(len(self.shards))
        with self.locks[i]:
            self.shards[i] += pending

    def total(self) -> int:
        # Read path: sum shards (buffered increments are not yet visible)
        return sum(self.shards)


if __name__ == "__main__":
    c = ShardedCounter()
    threads = [
        threading.Thread(target=lambda: [c.incr("page") for _ in range(10_000)])
        for _ in range(8)
    ]
    [t.start() for t in threads]
    [t.join() for t in threads]
    print(c.total(), "of 80000 (remainder still buffered)")
```

## Compare cumulative reports with deltas

Workers periodically publish cumulative counts. Adding every delivery inflates the total when a worker repeats a report. Keep each worker’s greatest cumulative value within one uninterrupted generation.

```python
reports = [("a", 4), ("b", 3), ("a", 7), ("a", 7)]
latest = {}
for worker, n in reports:
    latest[worker] = max(latest.get(worker, 0), n)
print(sum(n for _, n in reports), sum(latest.values()))
```

```text
21 10
```

## Common Interview Questions

- How would you design a counter that handles 1 million increments per second with minimal contention?
- What are the trade-offs between exact counting and approximate counting? When is approximate good enough?
- How do you prevent double-counting when clients retry failed requests?
- How would you implement a "likes" counter for a social media post that is going viral (hot-key problem)?
- Explain how you would reconcile a fast real-time counter with an audited exact count produced by a batch pipeline.

## Real-World Examples

- **Google Cloud Firestore** -- Google's documentation explicitly recommends sharded counters for any document that receives more than one write per second, distributing writes across subcollections and summing on read.
- **Twitter (X) likes/retweets** -- Twitter uses sharded counters backed by a custom in-memory counting service (previously called "Nighthawk") that batches increments and flushes to a durable store, allowing millions of likes per second during major events.
- **Reddit upvotes** -- Reddit employs fuzzy vote counts (deliberately adding small random noise to displayed scores) combined with batched writes to handle the massive write volume on popular posts.

## Review questions

**1. What happens after a worker counter resets?**

The earlier maximum hides new increments. Assign a generation identity and preserve the prior final contribution.

**2. When can deltas be added directly?**

Only when each intended contribution appears exactly once or retries carry durable deduplication identities.

## Useful Links

- [Google Cloud -- Distributed Counters with Cloud Firestore](https://firebase.google.com/docs/firestore/solutions/counters)
- [Redis INCR Command Documentation](https://redis.io/commands/incr/)
- [Meta Engineering -- Scaling Counters at Facebook](https://engineering.fb.com/2015/06/16/core-infra/facebook-s-top-open-data-problems/)
- [Martin Kleppmann -- Designing Data-Intensive Applications (Chapter 12)](https://dataintensive.net/)
