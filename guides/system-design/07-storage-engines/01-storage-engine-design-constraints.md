# Storage Engine Design Constraints

> **TLDR:** Storage engines translate logical reads and writes into physical I/O, and their design is fundamentally shaped by hardware constraints like disk latency, memory hierarchy, write amplification, and durability requirements.

## Description

- Storage engines sit at the heart of every database and data system, translating logical reads and writes into physical I/O operations on disk or flash.
- Every decision a storage engine makes -- from data layout to indexing to concurrency control -- is ultimately constrained by the physical properties of the hardware it runs on.
- Understanding these constraints is the prerequisite for making any informed tradeoff in data-intensive system design.
- The most dominant constraint is the I/O gap between sequential and random access. A spinning disk can deliver hundreds of megabytes per second sequentially but only 100-200 random IOPS, meaning a random read is roughly 1,000x slower than a sequential one.
- SSDs narrow this gap significantly (offering tens of thousands of random IOPS) but sequential access still outperforms random access by a meaningful factor.
- This single fact explains why log-structured storage, B-trees with large page sizes, and columnar layouts exist -- they are all strategies for converting random I/O into sequential I/O.
- The entire memory hierarchy (CPU cache, DRAM, SSD, HDD) spans five orders of magnitude in latency and cost per byte. L1 cache access takes about 1 nanosecond; DRAM about 100 nanoseconds; SSD random read about 100 microseconds; and a spinning disk seek about 10 milliseconds.
- This hierarchy forces tiered data placement: hot data lives in memory, warm data on SSD, and cold data on spinning disk or object storage.
- The "five-minute rule" by Jim Gray formalizes this: if a page is accessed more often than every T seconds, it is cheaper to keep it in RAM than to re-read it from disk.
- Write durability introduces another hard constraint. Calling `fsync` after every write guarantees that data reaches stable storage, but it dramatically reduces throughput because the application blocks until the disk confirms the write.
- Group commit (batching multiple writes into a single fsync) and write-ahead logging (WAL) are the standard techniques for bridging the gap between durability and performance.
- Flash storage adds yet another wrinkle: SSDs write in pages but erase in blocks, leading to a write amplification problem at the device level that compounds with any application-level write amplification from compaction or journaling.
- Concurrency control is the final major constraint axis. Supporting concurrent readers and writers requires mechanisms like locking (pessimistic), MVCC (optimistic reads), or copy-on-write.
- Locks are simple but can create contention; MVCC avoids read-write conflicts but needs garbage collection for old versions; copy-on-write eliminates in-place modification but increases space usage.
- The choice of concurrency model is deeply intertwined with the storage layout and must be considered from the start.

## Types / Categories

- **Disk-oriented engines**: Designed around the assumption that data lives primarily on disk, with a buffer pool managing pages in memory (e.g., PostgreSQL, MySQL InnoDB).
- **In-memory engines**: Keep the entire dataset in DRAM and use disk only for durability logging (e.g., Redis, VoltDB, MemSQL/SingleStore).
- **Log-structured engines**: Convert all writes to sequential appends, optimizing for write throughput at the cost of read amplification (e.g., RocksDB, Cassandra, LevelDB).
- **Page-oriented engines**: Organize data in fixed-size pages with in-place updates, optimizing for read-heavy workloads (e.g., B-tree based engines like InnoDB, SQL Server).
- **Columnar engines**: Store data column-by-column rather than row-by-row, optimizing for analytical scan queries over large datasets (e.g., ClickHouse, Apache Parquet, Redshift).

## Key Concepts

- **Disk I/O bottleneck**: Spinning disks offer roughly 100-200 random IOPS versus millions of sequential bytes per second, making access patterns the single most important design factor. This asymmetry is why virtually every storage engine tries to make writes sequential and batches reads into large chunks.

- **Memory hierarchy**: CPU cache, DRAM, SSD, and HDD each differ by orders of magnitude in latency and cost per byte. Effective storage engines exploit this by using tiered placement strategies -- keeping hot data in faster tiers and gracefully degrading to slower, cheaper tiers for cold data.

- **Write amplification**: A single logical write can result in multiple physical writes due to compaction, journaling, page splits, or device-level garbage collection. Write amplification consumes I/O bandwidth, increases tail latency, and accelerates flash wear. Minimizing it is a central goal of engine design.

- **Durability vs. performance**: Calling `fsync` after every write guarantees persistence but dramatically reduces throughput. Techniques like group commit (batching multiple logical writes into a single fsync), WAL, and asynchronous replication help bridge this gap at varying levels of risk.

- **Page size and alignment**: Storage devices read and write in fixed-size blocks (typically 4 KB for SSDs, 512 bytes or 4 KB for HDDs). Misaligned or partial writes waste bandwidth and can cause read-modify-write cycles at the device level. Choosing page sizes that align with device blocks is essential for efficiency.

- **Concurrency control overhead**: Supporting concurrent readers and writers adds complexity through locking, MVCC, or copy-on-write schemes. Each approach has distinct tradeoffs in throughput, latency, space overhead, and implementation complexity. The concurrency model must be co-designed with the storage layout.

## Diagram

The memory hierarchy spans five orders of magnitude in latency, which forces writes through a WAL and fsync before they reach slower tiers.

```mermaid
flowchart TD
    App["Application write"] --> Buf["Buffer pool / page cache (DRAM, ~100 ns)"]
    Buf --> WAL["WAL append (sequential)"]
    WAL --> Fsync{"fsync called?"}
    Fsync -->|"yes"| SSD["SSD (~100 us random read)"]
    Fsync -->|"no, risk of loss"| Cache["OS cache only"]
    SSD --> HDD["HDD / object storage (~10 ms seek)"]
    Buf --> L1["CPU cache (~1 ns)"]
    GC["Group commit"] -.->|"batches many writes per fsync"| Fsync
```

## Sample Code

This script measures how much per-write fsync costs compared with group commit (one fsync per batch).

```python
import os, time, tempfile

def write_records(path, n, batch):
    """Append n 100-byte records, calling fsync once every `batch` writes."""
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_APPEND)
    payload = b"x" * 100
    start = time.perf_counter()
    for i in range(1, n + 1):
        os.write(fd, payload)
        if i % batch == 0:
            os.fsync(fd)  # blocks until the device confirms durability
    os.fsync(fd)  # flush any trailing partial batch
    os.close(fd)
    return time.perf_counter() - start

if __name__ == "__main__":
    n = 2000
    with tempfile.TemporaryDirectory() as d:
        for batch in (1, 10, 100):
            elapsed = write_records(os.path.join(d, f"wal-{batch}.log"), n, batch)
            print(f"batch={batch:>3}  {n / elapsed:>10.0f} writes/s  "
                  f"({elapsed / (n / batch) * 1e3:.3f} ms per fsync)")
    # Expect throughput to rise sharply as batch grows: group commit
    # amortizes the fixed fsync latency across many logical writes.
```

## Translate latency into an I/O budget

A 12 ms lookup budget spends 3 ms on CPU and queueing. Each serial uncached read takes 2 ms in this simplified model. Use integer division because a partial read returns no usable page.

```python
budget, other, per_read = 12, 3, 2
print((budget - other) // per_read)
```

```text
4
```

## Common Interview Questions

- What is the difference between sequential and random I/O, and why does it matter so much for storage engine design?
- Explain write amplification. What causes it, and how can it be minimized?
- How does the memory hierarchy influence where data should be stored and cached?
- What is the tradeoff between calling fsync on every write versus batching writes?
- How do B-tree engines and LSM-tree engines differ in their approach to these hardware constraints?

## Real-World Examples

- **RocksDB (Meta/Facebook)**: A log-structured engine designed to minimize random writes on SSDs. Its leveled compaction strategy carefully manages write amplification while providing high write throughput for workloads like social media feeds and messaging.
- **PostgreSQL**: A page-oriented engine with an 8 KB page size aligned to OS and disk block sizes. It uses MVCC for concurrency and a WAL with configurable fsync behavior to balance durability and performance.
- **SQLite**: Designed for embedded use with a single-writer model, SQLite demonstrates how simplifying concurrency constraints (no concurrent writers) dramatically simplifies the engine while still providing ACID guarantees through journaling.

## Review questions

**1. Why do five reads miss the objective?**

They consume ten milliseconds plus three in other work.

**2. What could invalidate the estimate?**

Correlated queueing and cache misses change service times. Measure complete requests under the intended concurrency.

## Useful Links

- [Designing Data-Intensive Applications -- Storage and Retrieval (Martin Kleppmann)](https://dataintensive.net/)
- [The Five-Minute Rule for Trading Memory for Disc Accesses (Jim Gray & Gianfranco Putzolu)](https://www.hpl.hp.com/techreports/tandem/TR-86.1.pdf)
- [Database Internals -- Storage Engine Design (Alex Petrov, O'Reilly)](https://www.databass.dev/)
- [Understanding Disk I/O -- When Should You Be Worried? (Brendan Gregg)](https://www.brendangregg.com/blog/2009-06-12/understanding-disk-io.html)
- [CMU Database Systems Course -- Storage (Andy Pavlo)](https://15445.courses.cs.cmu.edu/)
