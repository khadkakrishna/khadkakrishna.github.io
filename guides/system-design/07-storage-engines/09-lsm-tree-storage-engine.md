# LSM-Tree Storage Engine (RocksDB)

> **TLDR:** The LSM-tree is a write-optimized storage engine that buffers writes in memory and flushes them to sorted, immutable on-disk files organized in levels -- RocksDB is its most widely deployed implementation, powering systems like CockroachDB, TiKV, and Cassandra.

## Description

- The Log-Structured Merge-tree (LSM-tree) is a storage engine architecture designed to maximize write throughput by converting random writes into sequential I/O.
- Instead of updating data in place (as B-trees do), the LSM-tree buffers all writes in an in-memory sorted data structure (the memtable), then periodically flushes it to an immutable, sorted on-disk file called an SSTable (Sorted String Table). These SSTables are organized into levels of increasing size, and a background compaction process merges SSTables from one level into the next.
- The original LSM-tree was described by O'Neil et al. in 1996, but gained widespread adoption through Google's Bigtable paper (2006) and its open-source implementation LevelDB.
- Facebook (now Meta) built RocksDB as an enhanced fork of LevelDB, adding features like column families, configurable compaction strategies, rate limiting, and extensive tuning parameters. RocksDB has become the most widely deployed LSM-tree implementation.
- The write path is elegant: a write first goes to a write-ahead log (WAL) for durability, then to the in-memory memtable (typically a skip list). When the memtable reaches a size threshold, it is frozen and flushed to disk as an L0 SSTable.
- Writes never touch the data files directly -- they only append to the WAL and insert into the memtable, both of which are sequential operations. This is why LSM-trees achieve such high write throughput.
- The read path is more complex. A point lookup must check the memtable first, then each L0 SSTable (which may have overlapping key ranges), then deeper levels (where key ranges are non-overlapping within each level).
- Bloom filters eliminate most unnecessary checks by quickly answering "this SSTable definitely does not contain the key." Sparse block indexes within each SSTable narrow the search to the correct data block. Together, these optimizations reduce most point lookups to one or two disk reads.
- The cost of the LSM-tree architecture is compaction. As data accumulates across levels, background threads must merge SSTables, re-sort data, remove duplicates and tombstones, and write the results to the next level.
- This compaction I/O is the write amplification of the system -- each byte of application data may be written to disk multiple times as it moves through the levels. The compaction strategy (leveled, tiered/universal, FIFO) determines the balance between write amplification, read amplification, and space amplification.

## Types / Categories

- **Leveled compaction**: Each level has a size limit. When exceeded, selected SSTables are merged into the next level. Provides low read amplification and space amplification, but high write amplification (10-30x). Default in RocksDB and LevelDB.
- **Tiered/Universal compaction**: Similarly-sized SSTables are grouped and merged together. Provides lower write amplification but higher read and space amplification. Good for write-heavy workloads. Called "Universal" in RocksDB, "SizeTiered" in Cassandra.
- **FIFO compaction**: Simply deletes the oldest SSTables when total size exceeds a threshold. Only suitable for TTL-based data (time-series, logs) where old data can be discarded.
- **Hybrid approaches**: Some systems (e.g., ScyllaDB) combine tiered compaction at lower levels with leveled compaction at higher levels to get the benefits of both.

## Key Concepts

- **Leveled architecture**: Data is organized into levels (L0, L1, ... Ln) of increasing size. Each level contains sorted, non-overlapping SSTable files (except L0, which may have overlaps from concurrent flushes). The size ratio between levels is typically 10x, meaning L1 is 10x larger than L0, L2 is 10x larger than L1, and so on.

- **Write path**: Writes go to an in-memory memtable (backed by a WAL for durability). When the memtable is full, it is flushed to L0 as a sorted SSTable file. The entire write path is sequential I/O -- WAL append and memtable flush -- which is why LSM-trees achieve high write throughput.

- **Compaction**: Background threads merge SSTables from one level into the next, removing duplicates and tombstones, keeping data sorted and controlling space amplification. Compaction is the most resource-intensive operation in an LSM-tree and must be carefully tuned to avoid starving foreground operations.

- **Read path**: Point lookups check the memtable, then L0 SSTables, then successively deeper levels. Bloom filters and index blocks reduce unnecessary disk reads. In the worst case, a lookup may touch one file per level, but Bloom filters typically eliminate all but the final file.

- **Write amplification factor**: Each byte of data may be rewritten multiple times as it is compacted through levels. RocksDB's leveled compaction has a write amplification proportional to the level multiplier (typically 10x), meaning a single byte of application data might be written to disk 10-30 times over its lifetime.

- **Tuning parameters**: Block size, bloom filter bits per key, level size multiplier, compaction style (leveled, tiered/universal, FIFO), and compression codec all influence the read/write/space tradeoff. RocksDB exposes hundreds of tuning parameters, making it highly adaptable but also complex to operate.

## Diagram

Writes go to the WAL and memtable, full memtables flush to L0, and background compaction pushes data down through levels that grow roughly tenfold each step.

```mermaid
flowchart TD
    W["Write"] --> WAL["WAL (sequential append)"]
    W --> Mem["Memtable (skip list)"]
    Mem -->|"full: freeze"| Imm["Immutable memtable"]
    Imm -->|"flush"| L0["L0 SSTables (may overlap)"]
    L0 -->|"compact"| L1["L1 (non-overlapping, 10x)"]
    L1 -->|"compact"| L2["L2 (non-overlapping, 100x)"]
    R["Read"] --> Mem
    R --> L0
    R --> L1
    R --> L2
    BF["Bloom filter per SSTable"] -.-> R
```

## Sample Code

This RocksDB OPTIONS file excerpt shows the main LSM tuning knobs for memtable size, level ratio, compaction style, and Bloom filters.

```ini
# RocksDB OPTIONS file excerpt (leveled compaction)
[DBOptions]
  max_background_jobs=4                  # threads for flush + compaction
  max_total_wal_size=1073741824          # force flush when WALs exceed 1 GiB
  bytes_per_sync=1048576                 # smooth out sequential I/O

[CFOptions "default"]
  write_buffer_size=67108864             # 64 MiB memtable
  max_write_buffer_number=3              # active + 2 immutable memtables
  min_write_buffer_number_to_merge=1
  compaction_style=kCompactionStyleLevel # use kCompactionStyleUniversal for tiered
  level0_file_num_compaction_trigger=4   # start L0 to L1 compaction at 4 files
  level0_slowdown_writes_trigger=20      # throttle writers if L0 piles up
  level0_stop_writes_trigger=36          # hard stall
  max_bytes_for_level_base=268435456     # L1 target size: 256 MiB
  max_bytes_for_level_multiplier=10      # each level is 10x the previous
  target_file_size_base=67108864         # 64 MiB SSTables
  compression=kSnappyCompression
  bottommost_compression=kZSTD           # cold data compresses harder

[TableOptions/BlockBasedTable "default"]
  block_size=16384                       # 16 KiB data blocks
  filter_policy=bloomfilter:10:false     # 10 bits per key, about 1% false positives
  cache_index_and_filter_blocks=true
```

## Stop at the newest visible version

Three immutable runs contain updates to one key. A snapshot must ignore writes from its future and stop at the first visible version, including a tombstone. Here the runs are strictly newest first.

```python
runs = [(9, "blue"), (7, None), (4, "red")]
for snapshot in (6, 8, 10):
    print(next(v for seq, v in runs if seq <= snapshot))
```

```text
red
None
blue
```

## Common Interview Questions

- Walk through the write path and read path of an LSM-tree storage engine.
- What is compaction, and why is it necessary? What are the different compaction strategies?
- How do Bloom filters help with LSM-tree read performance?
- Explain write amplification in an LSM-tree. How does it compare to a B-tree?
- When would you choose an LSM-tree engine over a B-tree engine for a production system?

## Real-World Examples

- **RocksDB (Meta/Facebook)**: The most widely deployed LSM-tree engine, used as the embedded storage backend for CockroachDB, TiKV, YugabyteDB, and Meta's social graph, messaging, and AI training infrastructure. Meta tunes different RocksDB instances with different compaction strategies depending on the workload.
- **Apache Cassandra**: Uses an LSM-tree storage engine with configurable compaction strategies. SizeTieredCompactionStrategy is the default (write-optimized), LeveledCompactionStrategy is used for read-heavy workloads, and TimeWindowCompactionStrategy is designed for time-series data.
- **Google Bigtable/LevelDB**: The Bigtable paper introduced the SSTable and memtable concepts that form the basis of modern LSM-trees. Google's LevelDB was the first widely available open-source implementation and directly inspired RocksDB.

## Review questions

**1. Why stop at the tombstone?**

Continuing to red would expose a value deleted as of snapshot eight.

**2. What if runs overlap in sequence number?**

Merge candidates by sequence and apply the snapshot cutoff before choosing a winner.

## Useful Links

- [RocksDB Official Documentation and Wiki](https://rocksdb.org/)
- [The Log-Structured Merge-Tree (O'Neil et al., 1996)](https://www.cs.umb.edu/~poneil/lsmtree.pdf)
- [Designing Data-Intensive Applications -- SSTables and LSM-Trees (Martin Kleppmann)](https://dataintensive.net/)
- [RocksDB Tuning Guide -- Facebook Engineering](https://github.com/facebook/rocksdb/wiki/RocksDB-Tuning-Guide)
- [LevelDB Implementation Notes -- Google](https://github.com/google/leveldb/blob/main/doc/impl.md)
