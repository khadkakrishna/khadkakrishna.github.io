# Batching

> **TLDR:** Batching groups multiple individual operations into a single aggregate operation to amortize fixed costs (connection setup, round-trip latency, serialization overhead), making it one of the simplest and most effective performance optimizations in distributed systems.

## Description

- Batching is a fundamental performance optimization that groups multiple individual operations into a single aggregate operation, amortizing fixed costs like connection setup, serialization, round-trip latency, and protocol overhead across many items.
- The result is often dramatic throughput improvement with relatively simple implementation.
- The performance benefit comes from the observation that many operations have a large fixed cost and a small per-item cost.
- For example, a database network call takes roughly 1ms round-trip regardless of whether it inserts 1 row or 100 rows, so inserting 100 rows individually takes ~100ms while batching them takes ~2ms -- a 50x improvement.
- Request batching at the API level combines multiple client requests into a single network call.
- GraphQL naturally supports this, and Facebook's DataLoader pattern batches and deduplicates data-fetching requests within a single request lifecycle, resolving them in a single batched database query.
- Write batching is especially impactful for databases -- applications can use bulk insert operations, COPY commands (PostgreSQL), or batched write APIs (DynamoDB BatchWriteItem) instead of individual INSERT statements.
- Kafka producers batch messages by default, collecting records over a configurable time window or size threshold before sending them in a single network request.
- The tradeoff of batching is latency -- micro-batching introduces a delay as the system waits for the batch to fill before processing.
- A batch window of 50ms means each individual item waits up to 50ms before processing begins.
- The batch size requires tuning: too small and the benefit is negligible; too large and memory pressure, latency, and failure blast radius increase.

## Types / Categories

- **Request batching** combines multiple client requests into a single API call (e.g., GraphQL, batch REST endpoints), reducing network round-trips.
- **Write batching** groups database writes into single transactions or bulk operations (e.g., PostgreSQL COPY, DynamoDB BatchWriteItem).
- **Read batching** (DataLoader pattern) collects multiple data-fetch requests and resolves them in a single query, eliminating the N+1 query problem.
- **Micro-batching** collects items over a short time window (10-100ms) before processing as a group, balancing latency and throughput.
- **Network-level batching** (Nagle's algorithm) combines small TCP segments into larger ones to reduce header overhead; operates transparently at the OS level.
- **Log batching** buffers log entries and flushes them periodically or when the buffer is full, reducing disk I/O overhead.

## Key Concepts

- **Request batching** combines multiple client requests into a single network call, reducing round-trip overhead (e.g., batch APIs, GraphQL). A REST batch endpoint might accept an array of operations and return an array of results. The key design decision is whether the batch is all-or-nothing (atomic) or partial-success (each item can succeed or fail independently).

- **Write batching** groups multiple writes into a single database transaction or disk flush, dramatically improving write throughput. PostgreSQL's COPY command can insert rows 10-100x faster than individual INSERT statements. Kafka's producer batching reduces network calls by accumulating records in memory before flushing to the broker.

- **Micro-batching** collects items over a short time window (e.g., 10-100ms) before processing them as a group, balancing latency and efficiency. Apache Spark Streaming uses micro-batching to process streaming data in small batches rather than one record at a time. The batch interval determines the latency-throughput tradeoff.

- **Batch size tuning** requires finding the sweet spot: too small loses the batching benefit, too large increases latency and memory pressure. Optimal batch size depends on the operation: database inserts might benefit from batches of 1,000-10,000 rows, while API calls might batch 10-50 requests. Empirical testing with production-like workloads is the most reliable tuning method.

- **Nagle's algorithm** is an example of network-level batching that combines small TCP segments to reduce header overhead at the cost of slight latency. It holds small outgoing packets for up to 200ms waiting for more data. For latency-sensitive applications (gaming, real-time trading), Nagle's algorithm is typically disabled (TCP_NODELAY).

- **Dead letter handling** addresses what happens when one item in a batch fails, requiring decisions about all-or-nothing vs. partial success semantics. In an all-or-nothing batch, a single failure rolls back the entire batch. In a partial-success batch, successful items are committed and failed items are routed to a dead letter queue for retry or manual investigation. The choice depends on the consistency requirements of the application.

## Diagram

Items accumulate in a buffer and are flushed as one batch when either the size limit or the time window is reached.

```mermaid
flowchart TD
    A["Incoming item"] --> B["Append to buffer"]
    B --> C{"Buffer size >= max_size?"}
    C -->|"Yes"| F["Flush batch"]
    C -->|"No"| D{"Oldest item age >= max_wait?"}
    D -->|"Yes"| F
    D -->|"No"| E["Wait for more items"]
    E --> A
    F --> G["One bulk call (single round trip)"]
    G --> H{"All items succeeded?"}
    H -->|"Yes"| I["Ack batch"]
    H -->|"No"| J["Retry failed items or send to dead letter queue"]
```

## Sample Code

An asyncio micro-batcher that flushes on size or time, and resolves each caller's future with its own result.

```python
import asyncio

class MicroBatcher:
    def __init__(self, bulk_fn, max_size=100, max_wait=0.05):
        self.bulk_fn = bulk_fn          # async fn: list[item] -> list[result]
        self.max_size, self.max_wait = max_size, max_wait
        self.pending = []               # list of (item, future)
        self.timer = None

    async def submit(self, item):
        fut = asyncio.get_running_loop().create_future()
        self.pending.append((item, fut))
        if len(self.pending) >= self.max_size:
            await self._flush()                      # size trigger
        elif self.timer is None:                     # time trigger, armed by first item
            self.timer = asyncio.create_task(self._flush_later())
        return await fut

    async def _flush_later(self):
        await asyncio.sleep(self.max_wait)
        await self._flush()

    async def _flush(self):
        batch, self.pending = self.pending, []
        if self.timer and self.timer is not asyncio.current_task():
            self.timer.cancel()
        self.timer = None
        if not batch:
            return
        try:
            results = await self.bulk_fn([item for item, _ in batch])
            for (_, fut), res in zip(batch, results):
                fut.set_result(res)
        except Exception as exc:                     # all-or-nothing failure semantics
            for _, fut in batch:
                fut.set_exception(exc)

async def bulk_lookup(ids):
    print(f"1 round trip for {len(ids)} ids")
    return [f"user-{i}" for i in ids]

async def main():
    b = MicroBatcher(bulk_lookup)
    print(await asyncio.gather(*(b.submit(i) for i in range(5))))

asyncio.run(main())
```

## Find the cost of a half-full batch

A write has a fixed setup cost and a per-item cost. The last partial batch still pays setup. Count it with ceiling division when planning a backfill.

```python
from math import ceil
for size in (1, 10, 100):
    print(size, ceil(101 / size) * 5 + 101)
```

```text
1 606
10 156
100 111
```

## Common Interview Questions

- How does batching improve throughput, and what are the tradeoffs?
- Explain the DataLoader pattern and how it solves the N+1 query problem.
- How would you choose the optimal batch size for a database write operation?
- What is micro-batching, and how does it differ from true stream processing?
- How would you handle partial failures in a batch API that processes 100 items?

## Real-World Examples

- **Facebook's DataLoader:** DataLoader batches and deduplicates data-fetching requests within a single GraphQL request. If a GraphQL resolver requests user profiles for IDs 1, 2, 3, and 1 again, DataLoader issues a single `SELECT * FROM users WHERE id IN (1, 2, 3)` query, eliminating both the N+1 problem and redundant fetches.
- **Kafka producer batching:** Kafka producers batch messages by default using `batch.size` and `linger.ms` configuration. LinkedIn, which created Kafka, processes trillions of messages per day, and producer batching is essential to achieving this throughput.
- **AWS DynamoDB BatchWriteItem:** DynamoDB's batch API allows up to 25 put or delete operations in a single call, reducing the number of round-trips and the cost of network overhead for bulk data loading.

## Review questions

**1. Why might a larger batch hurt a live stream?**

The oldest item waits for later arrivals. Flush on age as well as size.

**2. What if one item fails validation?**

Return per-item outcomes or isolate bad rows so the entire batch need not repeat successful effects.

## Useful Links

- [Facebook — Dataloader (Batching and Caching for GraphQL)](https://github.com/graphql/dataloader)
- [Kafka Documentation — Producer Batching](https://kafka.apache.org/documentation/#producerconfigs_batch.size)
- [PostgreSQL — COPY for Bulk Loading](https://www.postgresql.org/docs/current/sql-copy.html)
- [AWS — Batch Operations Best Practices](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/batch-operation-best-practices.html)
