# Compaction and Amplification

> **TLDR:** Compaction is the background merge process in LSM-tree engines that consolidates SSTables across levels, and the compaction strategy directly determines the three amplification factors -- write, read, and space -- that define the engine's performance profile.

## Description

- Compaction is the background process in LSM-tree storage engines that merges and sorts SSTables across levels, removing obsolete entries (overwritten values and tombstones) and reclaiming space.
- Without compaction, the number of SSTables would grow without bound, read amplification would become unacceptable, and disk space would be wasted on stale data. The compaction strategy is one of the most consequential decisions in LSM-tree design.
- Write amplification is the ratio of total bytes physically written to disk versus the bytes of application data written. In leveled compaction (the default in RocksDB), data may be rewritten 10-30 times as it is compacted through successive levels.
- This happens because merging an SSTable from level L into level L+1 requires reading all overlapping SSTables in L+1, merge-sorting them, and writing the result back. The level size multiplier (typically 10x) means the write amplification is roughly proportional to this multiplier times the number of levels.
- Read amplification is the number of disk reads required to serve a point lookup. In the worst case (without Bloom filters), a lookup might need to check every SSTable at every level.
- Leveled compaction minimizes read amplification because each level (L1 and deeper) has non-overlapping key ranges, so at most one SSTable per level needs to be checked. Tiered compaction has higher read amplification because multiple SSTables at the same level can have overlapping ranges.
- Space amplification is the ratio of actual disk usage to the logical dataset size. During compaction, the system temporarily needs space for both the input SSTables and the output SSTables.
- Leveled compaction keeps steady-state space amplification low (around 1.1x) because each level maintains non-overlapping files. Tiered compaction can have space amplification approaching 2x because it allows overlapping files to coexist until they are merged.
- These three amplification factors form a tradeoff triangle. Leveled compaction offers low read and space amplification but high write amplification. Tiered compaction offers lower write amplification but higher read and space amplification.
- FIFO compaction has zero write amplification (it simply deletes old files) but only works for TTL-based data. The Dostoevsky paper (SIGMOD 2018) formalized these tradeoffs and proposed lazy leveling as an optimal strategy for certain workloads.

## Types / Categories

- **Leveled compaction**: Each level is size-bounded. When a level exceeds its limit, selected SSTables are merged into the next level, maintaining sorted, non-overlapping files per level. Minimizes read and space amplification at the cost of high write amplification.
- **Tiered (universal/size-tiered) compaction**: Similarly-sized SSTables are grouped into tiers and merged together. Favors write throughput at the cost of higher read and space amplification. Default in Cassandra (SizeTieredCompactionStrategy).
- **FIFO compaction**: The simplest strategy -- deletes the oldest SSTables when total size exceeds a threshold. Zero write amplification but only suitable for TTL-based time-series data where old data can be dropped.
- **Lazy leveling (Dostoevsky)**: A hybrid that applies tiered compaction at the largest level and leveled compaction at smaller levels, optimizing for mixed read-write workloads.
- **Time-window compaction**: Groups SSTables by time window and compacts within each window. Ideal for time-series data where queries are typically time-bounded.

## Key Concepts

- **Write amplification**: The ratio of total bytes written to disk versus bytes written by the application. Leveled compaction in RocksDB can produce 10-30x write amplification due to repeated merging across levels. This is the primary cost of maintaining sorted, non-overlapping files and is the reason LSM-trees wear out SSDs faster than B-trees for some workloads.

- **Read amplification**: The number of disk reads required to serve a point lookup. Without Bloom filters, worst-case read amplification equals the number of levels times the number of L0 files. Leveled compaction minimizes this because each level has non-overlapping key ranges. Bloom filters reduce the practical read amplification to 1-2 disk reads for most lookups.

- **Space amplification**: The ratio of actual disk usage to the logical dataset size. Tiered (universal) compaction can temporarily use up to 2x disk space during merges, while leveled compaction keeps it near 1.1x in steady state. Space amplification matters for capacity planning and cost -- doubling disk usage means doubling storage costs.

- **Leveled compaction**: Each level is size-bounded; when a level exceeds its limit, selected SSTables are merged into the next level, maintaining sorted, non-overlapping files per level. This is the best choice for read-heavy workloads because it minimizes the number of files that could contain any given key.

- **Tiered (universal) compaction**: Similarly-sized SSTables are grouped into tiers and merged together, favoring write throughput at the cost of higher read and space amplification. This is the best choice for write-heavy or bulk-loading workloads.

- **FIFO compaction**: The simplest strategy, which simply deletes the oldest SSTables when total size exceeds a threshold. It is suitable only for TTL-based time-series data where old data can be discarded without compaction.

## Diagram

Leveled compaction picks an SSTable from one level, merges it with the overlapping files in the next level, and replaces them with new sorted files.

```mermaid
flowchart LR
    subgraph L1["Level 1"]
        A["SST a: keys 10-40"]
    end
    subgraph L2["Level 2"]
        B["SST b: keys 5-25"]
        C["SST c: keys 26-60"]
        D["SST d: keys 61-90"]
    end
    A --> Merge["Merge sort, drop stale versions and tombstones"]
    B --> Merge
    C --> Merge
    Merge --> E["New SST e: keys 5-30"]
    Merge --> F["New SST f: keys 31-60"]
    D --> Keep["SST d untouched (no overlap)"]
    Merge -. "delete inputs a, b, c" .-> Old["Obsolete files"]
```

## Sample Code

This script computes approximate write, read, and space amplification for leveled and tiered compaction so the strategies can be compared.

```python
from dataclasses import dataclass

@dataclass
class Strategy:
    name: str
    write_amp: float
    read_amp: float    # SSTables consulted per point lookup, worst case
    space_amp: float

def leveled(levels: int, ratio: int) -> Strategy:
    # Each byte is merged into the next level ~ratio/2 times per level on average
    return Strategy("leveled", levels * ratio / 2, levels + 1, 1 + 1 / ratio)

def tiered(levels: int, ratio: int) -> Strategy:
    # Each byte is rewritten once per level; up to `ratio` runs live in each level
    return Strategy("tiered", levels, levels * ratio, 1 + ratio / 2)

def ingest_cost(s: Strategy, user_mb_per_s: float):
    disk = user_mb_per_s * s.write_amp
    return f"{s.name:<8} user={user_mb_per_s:.0f} MB/s -> disk writes={disk:.0f} MB/s"

user_data_gb = 1000
for s in (leveled(5, 10), tiered(5, 10)):
    print(f"{s.name:<8} WA={s.write_amp:>5.1f}  RA={s.read_amp:>3.0f}  "
          f"SA={s.space_amp:.2f}  disk needed={user_data_gb * s.space_amp:.0f} GB")
    print("  ", ingest_cost(s, 50))
# Leveled: low RA/SA but high WA. Tiered: low WA but higher RA/SA.
```

## Separate write and space amplification

A 100 MB ingest triggers a rewrite of 400 MB of existing storage into a 450 MB compacted file. Until the new file is committed, both inputs and output must coexist. Ignore the WAL here.

```python
incoming, old, output = 100, 400, 450
print((incoming + output) / incoming)
print(old + incoming + output)
```

```text
5.5
950
```

## Common Interview Questions

- Explain the three amplification factors (read, write, space) and how they relate to each other.
- Compare leveled and tiered compaction strategies. When would you choose each?
- What is write amplification, and why does it matter for SSD-based deployments?
- How does compaction affect foreground read/write latency?
- Describe a scenario where FIFO compaction is the best choice and explain why.

## Real-World Examples

- **RocksDB (Meta/Facebook)**: Supports leveled (default), universal (tiered), and FIFO compaction. Meta monitors write amplification as a key metric and tunes the compaction strategy per workload. For their social graph storage, leveled compaction keeps read latencies low; for their logging pipelines, universal compaction maximizes write throughput.
- **ScyllaDB**: Implements both size-tiered and leveled compaction strategies with an incremental compaction approach that breaks large compaction tasks into smaller steps to reduce latency spikes. ScyllaDB's approach demonstrates how compaction scheduling can be as important as the strategy itself.
- **Apache Cassandra**: Offers SizeTieredCompactionStrategy (default, write-optimized), LeveledCompactionStrategy (read-optimized), and TimeWindowCompactionStrategy (time-series optimized). The choice of compaction strategy is one of the most impactful tuning decisions for Cassandra operators.

## Review questions

**1. Why count 550 MB of writes?**

The initial flush and the compacted output both write bytes. Existing input reads are a separate cost.

**2. How much free space is needed after flush?**

Another 450 MB for the output under this all-at-once replacement plan.

## Useful Links

- [RocksDB Compaction Documentation](https://github.com/facebook/rocksdb/wiki/Compaction)
- [Scylla's Compaction Strategies Explained](https://opensource.docs.scylladb.com/stable/architecture/compaction/compaction-strategies.html)
- [The Log-Structured Merge-Tree (O'Neil et al., 1996)](https://www.cs.umb.edu/~poneil/lsmtree.pdf)
- [Dostoevsky: Better Space-Time Trade-Offs for LSM-Tree (SIGMOD 2018)](https://scholar.harvard.edu/files/stratos/files/dostoevskykv.pdf)
- [Mark Callaghan -- Read, Write, and Space Amplification](http://smalldatum.blogspot.com/2015/11/read-write-space-amplification-b-tree.html)
