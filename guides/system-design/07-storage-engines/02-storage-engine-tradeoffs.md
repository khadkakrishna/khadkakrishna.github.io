# Storage Engine Tradeoffs

> **TLDR:** Every storage engine must choose between optimizing for read performance, write performance, and space efficiency -- the RUM conjecture states you can optimize for at most two of these three.

## Description

- Every storage engine makes fundamental tradeoffs between read performance, write performance, and space efficiency. These are not soft preferences but hard constraints rooted in information theory and physics.
- Optimizing for one dimension necessarily comes at the cost of at least one other. The RUM conjecture (Read, Update, Memory) formalizes this insight and provides a framework for evaluating and comparing storage engine designs.
- B-tree engines (used in PostgreSQL, MySQL InnoDB, SQL Server) perform in-place updates on sorted pages, providing excellent read performance through predictable page layouts and efficient binary search.
- However, maintaining sorted order on every write requires random I/O for page updates and occasional page splits, creating write amplification.
- LSM-tree engines (used in RocksDB, Cassandra, LevelDB, HBase) take the opposite approach: all writes are sequential appends to an in-memory buffer that is periodically flushed to sorted files on disk. This maximizes write throughput but means reads must check multiple files, creating read amplification.
- Space amplification is the third dimension. LSM-trees may temporarily store multiple versions of the same key across different levels, consuming extra space until compaction merges them.
- B-trees may leave pages partially filled after splits and deletions, wasting space within each page. Columnar formats like Parquet achieve excellent compression but are write-unfriendly since updating a single row requires rewriting an entire column chunk.
- Understanding these tradeoffs is essential for matching a storage engine to a workload. OLTP point lookups favor B-trees; write-heavy ingestion and time-series workloads favor LSM-trees; analytical scan queries favor columnar layouts.
- There is no universal best engine -- only the best engine for a given access pattern.
- Tuning knobs like compaction strategy, bloom filter sizing, page size, cache policy, and compression codec allow engineers to shift where the engine sits on the tradeoff spectrum without changing the fundamental architecture.

## Types / Categories

- **Read-optimized (B-tree family)**: Sorted, in-place updates with O(log n) point lookups and efficient range scans. Pays the cost in write amplification from page splits and random writes.
- **Write-optimized (LSM-tree family)**: Sequential, append-only writes with deferred sorting through compaction. Pays the cost in read amplification from searching multiple levels.
- **Space-optimized (columnar/compressed)**: Aggressive compression and encoding minimize storage footprint. Pays the cost in both read latency (decompression) and write latency (rewriting column chunks).
- **Memory-optimized (in-memory engines)**: Keep all data in RAM for microsecond-level access. Pays the cost in hardware expense and limited dataset size.
- **Hybrid engines**: Combine approaches (e.g., B-tree with write-ahead log, LSM with bloom filters) to soften the tradeoffs at the cost of implementation complexity.

## Key Concepts

- **RUM conjecture**: A storage engine design can optimize for two of Read overhead, Update overhead, and Memory (space) overhead, but not all three simultaneously. This is a fundamental bound analogous to the CAP theorem but for storage engine design.

- **Read-optimized (B-tree family)**: Sorted, in-place updates provide fast point lookups and range scans at the cost of write amplification from page splits and random writes. B-trees are the default choice for general-purpose databases where reads dominate.

- **Write-optimized (LSM-tree family)**: Sequential, append-only writes maximize write throughput but require background compaction and incur read amplification from checking multiple levels. LSM-trees shine in write-heavy and time-series workloads.

- **Space amplification**: LSM-trees may temporarily store multiple versions of the same key across levels until compaction. B-trees may leave pages partially filled after splits and deletions. Understanding the steady-state space amplification ratio is critical for capacity planning.

- **Workload fit**: OLTP point lookups favor B-trees; write-heavy ingestion and time-series workloads favor LSM-trees; analytical scans favor columnar layouts. Choosing the wrong engine for a workload can result in orders-of-magnitude performance differences.

- **Tuning knobs**: Compaction strategy, bloom filter sizing, page size, cache policy, and compression all shift where the engine sits on the tradeoff spectrum. These parameters allow fine-tuning within an architecture but cannot eliminate the fundamental tradeoffs.

## Diagram

The RUM triangle shows that each engine family sits near two of the three overheads (read, update, memory) and pays in the third.

```mermaid
flowchart TD
    RUM["RUM conjecture: pick two of Read, Update, Memory"]
    RUM --> R["Read-optimized"]
    RUM --> U["Update-optimized"]
    RUM --> M["Space-optimized"]
    R --> BT["B-tree: fast reads, random-write amplification"]
    U --> LSM["LSM-tree: sequential writes, read amplification"]
    M --> COL["Columnar / compressed: small footprint, costly updates"]
    BT --> OLTP["Workload: OLTP point lookups"]
    LSM --> ING["Workload: ingestion and time series"]
    COL --> OLAP["Workload: analytical scans"]
```

## Sample Code

This script estimates write and space amplification for a B-tree versus a leveled LSM-tree so the tradeoff can be compared with numbers.

```python
def btree_write_amp(page_size=8192, record_size=100):
    # Each small update rewrites a whole page (plus a WAL record of the change).
    return (page_size + record_size) / record_size

def lsm_leveled_write_amp(levels=5, size_ratio=10):
    # Each byte is rewritten ~size_ratio times per level it moves through.
    return levels * size_ratio / 2  # on average about half the ratio per level

def lsm_space_amp(size_ratio=10):
    # Leveled compaction: last level holds ~90% of data, stale copies ~10%.
    return 1 + 1 / size_ratio

def btree_space_amp(fill_factor=0.69):
    # Pages are ~69% full on average after random inserts and splits.
    return 1 / fill_factor

engines = {
    "B-tree": {"write_amp": btree_write_amp(), "space_amp": btree_space_amp(), "read_ios": 1},
    "LSM (leveled)": {"write_amp": lsm_leveled_write_amp(), "space_amp": lsm_space_amp(), "read_ios": 2},
}
for name, m in engines.items():
    print(f"{name:<14} write_amp={m['write_amp']:>6.1f}  "
          f"space_amp={m['space_amp']:.2f}  point_read_ios~{m['read_ios']}")
# Output makes the RUM tradeoff visible: neither engine wins on all axes.
```

## Compare foreground and deferred work

An in-place engine writes one 4 KiB page per edit. An append engine writes 200 bytes per edit plus background rewrites. Compute the physical byte budget for one thousand unbatched edits.

```python
for rewrites in (2, 24):
    print(1000 * 4096, 1000 * 200 * (1 + rewrites))
```

```text
4096000 600000
4096000 5000000
```

## Common Interview Questions

- Explain the RUM conjecture and how it applies to storage engine design.
- When would you choose a B-tree engine over an LSM-tree engine, and vice versa?
- What is write amplification, and how does it differ between B-trees and LSM-trees?
- How does space amplification manifest in LSM-tree compaction?
- If you were designing a system for time-series data ingestion at high volume, which storage engine architecture would you choose and why?

## Real-World Examples

- **RocksDB (Meta/Facebook)**: An LSM-tree engine used as the storage backend for CockroachDB, TiKV, and Meta's internal services. Meta tunes RocksDB's compaction strategy, bloom filter bits, and compression differently for each workload, demonstrating the importance of matching tuning knobs to access patterns.
- **MySQL InnoDB**: A B-tree engine that is the default for MySQL and powers much of the web. Its clustered index design makes primary key lookups extremely fast but secondary index lookups require a double lookup (index then data page).
- **Apache Cassandra**: Uses an LSM-tree engine internally with configurable compaction strategies (SizeTiered, Leveled, TimeWindow) to handle different workloads -- SizeTiered for write-heavy, Leveled for read-heavy, and TimeWindow for time-series data.

## Review questions

**1. Why does the preferred layout change?**

Repeated compaction can exceed the cost of a full-page write even for small records.

**2. What costs are missing?**

Log writes, page coalescing, cache effects and the read path all influence observed latency.

## Useful Links

- [Designing Data-Intensive Applications -- Comparing B-Trees and LSM-Trees (Martin Kleppmann)](https://dataintensive.net/)
- [The RUM Conjecture (Athanassoulis et al., Harvard DASlab)](http://daslab.seas.harvard.edu/rum-conjecture/)
- [WiscKey: Separating Keys from Values in SSD-Conscious Storage (FAST '16)](https://www.usenix.org/conference/fast16/technical-sessions/presentation/lu)
- [Database Internals -- B-Tree vs. LSM-Tree (Alex Petrov)](https://www.databass.dev/)
- [Mark Callaghan -- Tuning RocksDB for Different Workloads](http://smalldatum.blogspot.com/)
