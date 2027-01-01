# B-Tree (PostgreSQL)

> **TLDR:** The B-tree is the most widely used index data structure in relational databases, maintaining sorted data in a balanced tree that allows searches, insertions, and range scans in O(log N) time, making it the default index type in PostgreSQL.

## Description

- The B-tree (balanced tree) is the foundational data structure behind database indexing and the default index type in PostgreSQL
- B-trees efficiently support the most common query operations -- equality lookups, range scans, sorting, and min/max queries -- all in O(log N) time
- Understanding B-tree internals helps engineers predict index performance, diagnose slow queries, choose fill factors, and decide when specialized index types are more appropriate
- A B-tree is a self-balancing tree where every leaf node is at the same depth, guaranteeing consistent lookup time regardless of data distribution
- Whether a table has 1,000 rows or 1 billion, the difference is only the number of tree levels (typically 3-5 for even very large tables)
- In PostgreSQL's implementation, each B-tree node corresponds to an 8KB page on disk; internal nodes contain keys and pointers to child pages, while leaf nodes contain keys and tuple identifiers (TIDs) pointing to actual rows
- Leaf nodes are linked in a doubly-linked list, enabling efficient range scans by following leaf-to-leaf pointers without revisiting the tree structure
- As data is inserted, B-tree nodes fill up and must be split -- a full page divides into two and a new key propagates to the parent node
- The fill factor setting controls how full each page is left during initial index creation (default 90%), reserving space for future inserts to reduce split frequency
- For sequential keys (auto-increment IDs, timestamps) the default fill factor works well; for random inserts (UUIDs) a lower fill factor reduces splits at the cost of larger index size
- PostgreSQL's MVCC system creates a unique challenge: when a row is updated, the B-tree must store pointers to both old and new versions, causing index bloat over time as dead tuple pointers accumulate
- VACUUM removes dead entries, but if it falls behind, indexes can grow significantly larger than necessary; `REINDEX CONCURRENTLY` can rebuild a bloated index without blocking writes

## Types / Categories

- **B-tree** (the standard, as used in PostgreSQL) stores keys in sorted order across balanced nodes; supports equality, range queries, sorting, and min/max.
- **B+tree** is a variant where all data pointers are in leaf nodes and internal nodes contain only keys; PostgreSQL's B-tree implementation is technically a B+tree.
- **B*tree** is a variant with a higher minimum fill factor and sibling redistribution before splitting, reducing wasted space.
- **LSM-tree (Log-Structured Merge Tree)** is an alternative to B-trees optimized for write-heavy workloads; used by RocksDB, LevelDB, and Cassandra. Writes go to an in-memory buffer that is periodically flushed and merged.
- **Fractal tree** combines B-tree structure with message buffers at each node to batch writes; used by TokuDB.

## Key Concepts

- **Balanced tree structure** ensures that all leaf nodes are at the same depth, guaranteeing consistent O(log N) lookup time regardless of data distribution. A B-tree with 1 billion entries and a branching factor of 500 has only 4 levels, meaning any lookup requires at most 4 page reads. This predictability is why B-trees dominate database indexing.

- **Node pages** in PostgreSQL's B-tree implementation correspond to 8KB disk pages, with internal nodes holding keys and child pointers, and leaf nodes holding keys and tuple pointers. The branching factor (number of children per internal node) depends on the key size: smaller keys mean more children per page, fewer levels, and faster lookups. This is one reason why compact key types (integers) create more efficient indexes than large keys (long strings).

- **Range scans** are efficient because leaf nodes are linked in a doubly-linked list, allowing sequential traversal without re-navigating from the root. A query like `WHERE created_at BETWEEN '2024-01-01' AND '2024-12-31'` finds the starting leaf via root-to-leaf traversal, then follows leaf pointers to read all matching entries sequentially. This sequential access pattern is extremely I/O efficient.

- **Split and merge operations** maintain balance as data is inserted or deleted, occasionally causing page splits that can degrade performance if the fill factor is not tuned. A page split requires allocating a new page, moving half the entries, and updating the parent node. For random-insert workloads (UUIDs), splits are frequent. For sequential-insert workloads (auto-increment), splits only occur at the rightmost leaf.

- **Fill factor** controls how full each page is left during initial index creation, reserving space for future inserts to reduce page splits. The default of 90% leaves 10% free space per page. For append-only tables where new data always has the largest key, a fill factor of 100% is appropriate. For tables with random inserts or updates, a lower fill factor (70-80%) can reduce split frequency.

- **VACUUM and index bloat** are PostgreSQL-specific concerns: dead tuples from MVCC can bloat indexes, requiring regular maintenance. An index that is 2-3x larger than expected for its row count likely has bloat. The `pgstattuple` extension provides exact bloat measurements. `REINDEX CONCURRENTLY` rebuilds the index without locking the table, and should be scheduled when bloat exceeds acceptable thresholds.

## Diagram

A lookup walks from the root to a single leaf, and a range scan then follows the sibling pointers between leaves without revisiting the upper levels.

```mermaid
flowchart TD
    R["Root: 40, 80"] --> I1["Internal: 10, 25"]
    R --> I2["Internal: 55, 65"]
    R --> I3["Internal: 90, 120"]
    I1 --> L1["Leaf: 1 to 9"]
    I1 --> L2["Leaf: 10 to 24"]
    I1 --> L3["Leaf: 25 to 39"]
    I2 --> L4["Leaf: 40 to 54"]
    I2 --> L5["Leaf: 55 to 64"]
    I2 --> L6["Leaf: 65 to 79"]
    L1 -->|next| L2
    L2 -->|next| L3
    L3 -->|next| L4
    L4 -->|next| L5
    L5 -->|next| L6
```

## Sample Code

This Python sketch estimates tree height from page size and key size, then performs a B+tree style lookup and range scan over linked leaves.

```python
import bisect
import math

PAGE_BYTES = 8192            # PostgreSQL page size

def tree_height(rows: int, key_bytes: int, fill: float = 0.9) -> int:
    # ~8 bytes of pointer overhead per entry, plus the key itself
    fanout = int(PAGE_BYTES * fill // (key_bytes + 8))
    return max(1, math.ceil(math.log(rows, fanout)))

print(tree_height(1_000_000_000, key_bytes=8))    # bigint keys: about 4 levels
print(tree_height(1_000_000_000, key_bytes=64))   # long strings: more levels

class Leaf:
    def __init__(self, keys, vals):
        self.keys, self.vals, self.next = keys, vals, None   # next = sibling pointer

class Internal:
    def __init__(self, seps, children):
        self.seps, self.children = seps, children            # len(children) == len(seps) + 1

def find_leaf(node, key):
    while isinstance(node, Internal):
        node = node.children[bisect.bisect_right(node.seps, key)]
    return node

def range_scan(root, lo, hi):
    leaf = find_leaf(root, lo)                 # one root-to-leaf descent
    while leaf:
        for k, v in zip(leaf.keys, leaf.vals):
            if k > hi:
                return
            if k >= lo:
                yield k, v
        leaf = leaf.next                       # follow the leaf chain, no re-descent

l1, l2, l3 = Leaf([1, 5], "ab"), Leaf([10, 20], "cd"), Leaf([30, 40], "ef")
l1.next, l2.next = l2, l3
root = Internal([10, 30], [l1, l2, l3])
print(list(range_scan(root, 5, 30)))           # [(5, 'b'), (10, 'c'), (20, 'd'), (30, 'e')]
```

## Estimate tree height from page occupancy

Assume 100 records per leaf and 80 child pointers per internal page. Round each level up because a partially occupied node still consumes a page.

```python
from math import ceil
pages = ceil(1_000_000 / 100)
while pages > 1:
    print(pages)
    pages = ceil(pages / 80)
print(pages)
```

```text
10000
125
2
1
```

## Common Interview Questions

- How does a B-tree index enable O(log N) lookups, and what determines the number of levels?
- Why are range scans efficient on B-tree indexes, and how does the leaf node linking work?
- What is the fill factor in a B-tree index, and how would you tune it for different workload patterns?
- How does index bloat occur in PostgreSQL, and what tools would you use to detect and fix it?
- Compare B-trees and LSM-trees: when would you prefer one over the other?

## Real-World Examples

- **PostgreSQL's default indexing:** Every PRIMARY KEY and UNIQUE constraint in PostgreSQL automatically creates a B-tree index. Most of the world's PostgreSQL indexes are B-trees, handling the vast majority of query patterns efficiently.
- **MySQL's InnoDB engine:** InnoDB uses a clustered B+tree as its primary storage structure, where the table data itself is stored in the leaf nodes of the primary key B-tree. This makes primary key lookups extremely fast but means secondary index lookups require a second traversal.
- **RocksDB (LSM-tree comparison):** Facebook's RocksDB uses LSM-trees instead of B-trees, optimizing for write-heavy workloads. This design choice illustrates the tradeoff: LSM-trees provide better write throughput but slower reads compared to B-trees, which is why PostgreSQL (optimized for balanced read/write workloads) uses B-trees as the default.

## Review questions

**1. How many pages does one root-to-leaf traversal visit?**

Four in this model. Cached upper levels may leave only the leaf to fetch.

**2. Why can wider keys increase latency?**

Fewer separators fit per page, which lowers fan-out and can add another level.

## Useful Links

- [PostgreSQL Documentation — B-Tree Indexes](https://www.postgresql.org/docs/current/btree.html)
- [Wikipedia — B-Tree](https://en.wikipedia.org/wiki/B-tree)
- [Use The Index, Luke — Anatomy of an Index](https://use-the-index-luke.com/sql/anatomy)
- [CMU Database Group — B+Tree (Lecture)](https://15445.courses.cs.cmu.edu/fall2022/notes/07-trees1.pdf)
