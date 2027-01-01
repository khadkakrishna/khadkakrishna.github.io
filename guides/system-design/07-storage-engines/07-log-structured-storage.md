# Log-Structured Storage

> **TLDR:** Log-structured storage treats the entire storage medium as an append-only log, converting all writes into sequential appends to maximize write throughput -- it is the foundation for Bitcask, LSM-trees, and many distributed databases.

## Description

- Log-structured storage is a design philosophy that treats the storage medium as an append-only sequential log. Every mutation -- whether an insert, update, or delete -- is written as a new record appended to the end of the log.
- No existing data is ever modified in place. This approach maximizes write throughput by exploiting the massive bandwidth advantage of sequential I/O over random I/O on both spinning disks and SSDs.
- The idea originated with the Log-Structured File System (LFS) designed by Rosenblum and Ousterhout at Berkeley in 1991. They observed that as memory sizes grew, read traffic was increasingly served from the buffer cache, and disk I/O was becoming dominated by writes.
- By converting all writes to sequential appends, LFS could use nearly the full bandwidth of the disk for writes, achieving 10x or more throughput compared to traditional file systems that scattered writes across the disk.
- The challenge of log-structured storage is reads. Because data for a given key can be spread across multiple segments of the log, a naive read must scan the entire log.
- Every log-structured system maintains some form of index -- a hash map (Bitcask), a sorted tree (LSM-tree), or a sparse index -- that maps keys to their locations in the log, converting the O(n) log scan into an O(1) or O(log n) lookup.
- The other challenge is space reclamation. Since the log only grows, stale data accumulates over time. Garbage collection or compaction is the process of reading through old segments, copying live data into new segments, and discarding the old ones.
- The design of the compaction process -- when it runs, how much I/O it consumes, whether it blocks foreground operations -- is one of the most critical engineering decisions in any log-structured system.
- Log-structured storage has proven to be one of the most successful storage design paradigms, forming the basis for Bitcask, LSM-trees, write-ahead logs in B-tree databases, Kafka's commit log, and HDFS append-only writes.
- The pattern is especially well-suited to SSDs, where sequential writes reduce write amplification at the device level and avoid the garbage collection overhead that random writes trigger in the flash translation layer.

## Types / Categories

- **Hash-indexed log (Bitcask)**: An append-only log with a full in-memory hash map for O(1) point lookups. Simple and fast, but limited by the requirement that all keys fit in memory and no support for range queries.
- **Sorted log (LSM-tree)**: Writes buffer in a sorted in-memory structure (memtable), then flush to sorted on-disk files (SSTables) organized in levels. Supports range queries and scales to datasets larger than memory.
- **Log-structured file system (LFS)**: The original application of the idea to a general-purpose file system. All file system metadata and data are written sequentially. Influenced later designs but is rarely used directly today.
- **Append-only commit log (Kafka)**: A distributed append-only log used for event streaming. Consumers read sequentially from offsets. Retention is time-based or size-based rather than key-based compaction.
- **Write-ahead log (WAL)**: Not a primary data structure but a durability mechanism: a sequential log of all writes that is replayed on crash recovery. Used by B-tree databases, LSM-tree engines, and virtually every durable storage system.

## Key Concepts

- **Append-only writes**: All mutations are appended sequentially, eliminating random write seeks and enabling near-hardware-limit write throughput. This is the defining characteristic of log-structured storage and the source of its performance advantage.

- **Segments and rotation**: The log is divided into fixed-size segments. Once a segment is full, it is sealed (made immutable) and a new one begins. This segmentation facilitates background cleanup since sealed segments can be compacted independently.

- **Garbage collection / compaction**: Since updates and deletes leave stale entries in earlier segments, a background process reclaims space by reading live data from old segments, writing it into new segments, and deleting the old ones. The I/O cost of compaction is the primary tradeoff of log-structured storage.

- **Read amplification**: Looking up a key may require checking multiple segments or levels, as the latest value could be in any of them without an index. This is why log-structured systems always pair the log with an index structure (hash map, sorted tree, bloom filters).

- **Index structures**: An in-memory index (hash map, skip list, or sparse index) maps keys to their segment and offset, accelerating reads over the raw log. The choice of index determines whether the system supports point lookups only (hash map) or also range queries (sorted index).

- **Crash recovery**: A write-ahead log (WAL) or segment checksums ensure that incomplete writes from crashes are detected and skipped during recovery. The combination of append-only writing and checksums makes crash recovery straightforward -- simply scan forward and discard any incomplete trailing record.

## Diagram

Writes append to the active segment, sealed segments become immutable, and compaction copies only live records into a new segment.

```mermaid
flowchart LR
    W["Write / update / delete"] --> Act["Active segment (append-only)"]
    Act -->|"size threshold reached"| Seal["Sealed segment 1"]
    Seal --> Seal2["Sealed segment 2"]
    Idx["Index: key to segment and offset"] -.-> Act
    Idx -.-> Seal
    Idx -.-> Seal2
    Seal --> Comp["Compaction: keep latest value per key"]
    Seal2 --> Comp
    Comp --> New["Compacted segment"]
    Comp -. "delete old segments" .-> Seal
    R["Read"] --> Idx
```

## Sample Code

This simulation implements a segmented log with rotation, an index, and compaction that reports how much space was reclaimed.

```python
class SegmentedLog:
    def __init__(self, max_segment_records=4):
        self.segments = [[]]                  # list of lists of (key, value)
        self.index = {}                       # key -> (segment_no, position)
        self.max = max_segment_records

    def append(self, key, value):
        if len(self.segments[-1]) >= self.max:
            self.segments.append([])          # seal the old segment, start a new one
        seg = self.segments[-1]
        seg.append((key, value))
        self.index[key] = (len(self.segments) - 1, len(seg) - 1)

    def get(self, key):
        loc = self.index.get(key)
        if loc is None:
            return None
        v = self.segments[loc[0]][loc[1]][1]
        return None if v is None else v       # None value acts as a tombstone

    def compact(self):
        before = sum(len(s) for s in self.segments)
        live = [(k, self.segments[s][p][1]) for k, (s, p) in self.index.items()
                if self.segments[s][p][1] is not None]
        self.segments, self.index = [[]], {}
        for k, v in live:
            self.append(k, v)
        after = sum(len(s) for s in self.segments)
        return before, after

log = SegmentedLog()
for i in range(10):
    log.append(f"user:{i % 3}", f"v{i}")      # many overwrites of 3 keys
log.append("user:2", None)                    # delete
print(log.get("user:0"), log.get("user:2"))
print("records before/after compaction:", log.compact())
```

## Find reclaimable log space

Every append consumes space even when it replaces an existing value. Keep the final offset for each key and sum only the latest record lengths to estimate live bytes.

```python
log = [("a", 40), ("b", 25), ("a", 10)]
last = {k: i for i, (k, n) in enumerate(log)}
print(sum(n for _, n in log), sum(log[i][1] for i in last.values()))
```

```text
75 35
```

## Common Interview Questions

- Why does log-structured storage convert random writes to sequential writes, and why does that matter?
- How does compaction work in a log-structured system, and what are the costs?
- Compare and contrast Bitcask (hash-indexed log) with an LSM-tree (sorted log).
- What is read amplification, and how do log-structured systems mitigate it?
- Why is log-structured storage especially well-suited to SSDs?

## Real-World Examples

- **Apache Kafka**: Uses an append-only commit log as its core data structure. Producers append messages to partition logs; consumers read sequentially from offsets. Kafka's log retention (time-based or size-based) is a form of garbage collection, and log compaction retains only the latest value per key.
- **RocksDB (Meta/Facebook)**: An LSM-tree engine that uses log-structured storage with sorted levels, bloom filters, and configurable compaction. It powers CockroachDB, TiKV, and many Meta internal services.
- **Cassandra (Apache)**: Uses an LSM-tree storage engine internally where writes go to a memtable backed by a commit log, then are flushed to SSTables. Different compaction strategies (SizeTiered, Leveled, TimeWindow) offer different tradeoff points.

## Review questions

**1. Why is the first forty-byte record dead?**

A later complete record supersedes it and this example has no historical snapshots.

**2. Why reserve free space before cleaning?**

Live records need a new durable destination before an old segment can be removed.

## Useful Links

- [The Design and Implementation of a Log-Structured File System (Rosenblum & Ousterhout, SOSP 1991)](https://people.eecs.berkeley.edu/~brewer/cs262/LFS.pdf)
- [Designing Data-Intensive Applications -- Log-Structured Storage (Martin Kleppmann)](https://dataintensive.net/)
- [Log-Structured Merge-Tree -- Wikipedia](https://en.wikipedia.org/wiki/Log-structured_merge-tree)
- [Database Internals -- Log-Structured Storage (Alex Petrov)](https://www.databass.dev/)
- [The Log: What every software engineer should know (Jay Kreps, LinkedIn)](https://engineering.linkedin.com/distributed-systems/log-what-every-software-engineer-should-know-about-real-time-datas-unifying)
