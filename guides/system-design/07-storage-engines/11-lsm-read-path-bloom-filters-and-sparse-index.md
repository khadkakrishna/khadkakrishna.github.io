# LSM Read Path: Bloom Filters and Sparse Index (RocksDB)

> **TLDR:** Bloom filters and sparse (block) indexes are the two critical optimizations that make LSM-tree reads practical -- Bloom filters skip SSTables that definitely do not contain a key, while sparse indexes locate the correct data block within an SSTable with a single binary search.

## Description

- The LSM-tree read path must search through multiple levels of SSTables to find a key's latest value. Without optimization, a point lookup might need to check every SSTable at every level, creating severe read amplification.
- Bloom filters and sparse (block) indexes are the two essential optimizations that make this practical, reducing point-lookup I/O from potentially dozens of disk reads to just one or two.
- Bloom filters are probabilistic data structures that answer set membership questions. Each SSTable has an associated Bloom filter that can definitively say "this key is NOT in this SSTable" or "this key MIGHT be in this SSTable."
- There are no false negatives -- if the Bloom filter says the key is absent, it is guaranteed to be absent. The false positive rate is configurable and typically set to around 1%. RocksDB defaults to 10 bits per key, and each additional bit per key approximately halves the false positive probability.
- The sparse index (also called a block index) is the second optimization. Rather than indexing every key in an SSTable, the index stores one entry per data block -- typically the last key in each block.
- When looking up a key, the engine performs a binary search on the sparse index to find the data block that could contain the key, then reads only that single block from disk. This reduces the search space by orders of magnitude.
- The full read path in RocksDB works as follows: check the active memtable, then any immutable memtables, then L0 SSTables (all checked, using Bloom filters to skip most), then for levels L1 and deeper, binary search on level metadata identifies at most one candidate SSTable per level.
- The Bloom filter for that SSTable is checked first; if it passes, the block index is consulted to locate the data block, and the block is read from the block cache (or disk if not cached).
- The block cache is the final piece of the read path. RocksDB maintains an LRU cache in memory that stores recently accessed data blocks and index blocks.
- For hot keys, the block cache eliminates disk reads entirely. The block cache is shared across all SSTables and levels, so it naturally prioritizes the most frequently accessed data regardless of which level it lives in.

## Types / Categories

- **Full Bloom filter**: A single Bloom filter per SSTable covering all keys in the file. Simple and effective for point lookups. This is the most common type.
- **Partitioned Bloom filter**: The Bloom filter is split into partitions, each covering a range of keys. Only the relevant partition is loaded into memory, reducing memory footprint for very large SSTables.
- **Prefix Bloom filter**: Filters on key prefixes rather than full keys, useful for prefix-based scan queries. Allows the engine to skip SSTables that do not contain any keys with a given prefix.
- **Block-level Bloom filter**: A separate small Bloom filter per data block rather than per SSTable. More granular but higher total overhead.
- **Ribbon filter**: A newer space-efficient alternative to Bloom filters that provides the same false positive rate with fewer bits per key. Supported in newer RocksDB versions.

## Key Concepts

- **Bloom filters**: A probabilistic data structure attached to each SSTable that can definitively say "key is NOT here" or "key MIGHT be here," allowing the engine to skip most SSTables without reading their data blocks. The key insight is that Bloom filters have no false negatives -- if the filter says absent, the key is guaranteed absent.

- **False positive rate**: Bloom filters trade memory for accuracy. RocksDB defaults to roughly 10 bits per key for a 1% false positive rate, and each additional bit approximately halves the false positive probability. At 20 bits per key, the false positive rate drops to about 0.01%, but memory usage doubles.

- **Sparse (block) index**: Rather than indexing every key, the SSTable index stores one entry per data block (the last key in each block), enabling a binary search to locate the block that may contain the target key. This turns a linear scan of the SSTable into a single binary search plus a single block read.

- **Two-level index**: For very large SSTables, RocksDB supports a partitioned index where a top-level index points to index partitions, each covering a range of data blocks. This improves cache efficiency because only the relevant index partition needs to be loaded into memory.

- **Read path sequence**: Memtable -> immutable memtables -> L0 SSTables (all checked, using Bloom filters) -> L1+ SSTables (binary search on level metadata, then Bloom filter, then block index, then data block). Each step narrows the search space, so most lookups touch only one or two disk blocks.

- **Block cache**: Recently accessed data blocks and index blocks are cached in an LRU block cache in memory, amortizing disk reads for hot keys. The block cache is often the single largest consumer of memory in an RocksDB deployment, and its sizing has a dramatic impact on read performance.

## Diagram

A point lookup checks the memtable, then for each SSTable consults the Bloom filter, the sparse index, and finally a single data block.

```mermaid
flowchart TD
    G["GET key"] --> M{"In memtable?"}
    M -->|"yes"| Hit["Return value"]
    M -->|"no"| Next["Next SSTable, newest first"]
    Next --> BF{"Bloom filter: might contain key?"}
    BF -->|"definitely not"| Skip["Skip file, no I/O"]
    Skip --> Next
    BF -->|"maybe"| SI["Sparse index: binary search for block"]
    SI --> BC{"Block in cache?"}
    BC -->|"yes"| Scan["Scan block for key"]
    BC -->|"no"| Disk["Read one data block from disk"]
    Disk --> Scan
    Scan -->|"found"| Hit
    Scan -->|"false positive"| Next
```

## Sample Code

This module implements a Bloom filter and a sparse block index and uses them to answer lookups over a sorted SSTable.

```python
import hashlib, math
from bisect import bisect_right

class Bloom:
    def __init__(self, n_keys, fp_rate=0.01):
        self.m = math.ceil(-n_keys * math.log(fp_rate) / (math.log(2) ** 2))
        self.k = max(1, round(self.m / n_keys * math.log(2)))
        self.bits = bytearray(self.m // 8 + 1)

    def _positions(self, key):
        h = hashlib.sha256(key.encode()).digest()
        h1, h2 = int.from_bytes(h[:8], "big"), int.from_bytes(h[8:16], "big")
        return [(h1 + i * h2) % self.m for i in range(self.k)]  # double hashing

    def add(self, key):
        for p in self._positions(key):
            self.bits[p // 8] |= 1 << (p % 8)

    def might_contain(self, key):
        return all(self.bits[p // 8] & (1 << (p % 8)) for p in self._positions(key))

class SSTable:
    BLOCK = 4  # entries per block; real engines use ~4-16 KiB blocks
    def __init__(self, items):
        self.entries = sorted(items.items())
        self.bloom = Bloom(len(self.entries))
        for k, _ in self.entries:
            self.bloom.add(k)
        # Sparse index: only the first key of each block, not every key
        self.index = [self.entries[i][0] for i in range(0, len(self.entries), self.BLOCK)]

    def get(self, key):
        if not self.bloom.might_contain(key):
            return None                              # skipped with zero disk I/O
        b = bisect_right(self.index, key) - 1        # locate the one candidate block
        if b < 0:
            return None
        block = self.entries[b * self.BLOCK:(b + 1) * self.BLOCK]
        return dict(block).get(key)

t = SSTable({f"user:{i:03d}": i for i in range(100)})
print(t.get("user:042"), t.get("user:999"), f"bloom k={t.bloom.k}, bits={t.bloom.m}")
```

## Narrow a lookup to one block

After a membership filter says “possibly present,” search the sparse index for the greatest block start at or below the key. The final equality test handles false positives.

```python
from bisect import bisect_right
starts = [10, 20, 40]
blocks = [{10, 13}, {20, 35}, {40, 50}]
for key in (5, 20, 33):
    i = bisect_right(starts, key) - 1
    print(key, i >= 0 and key in blocks[i])
```

```text
5 False
20 True
33 False
```

## Common Interview Questions

- How do Bloom filters help reduce read amplification in an LSM-tree?
- What is the false positive rate of a Bloom filter, and how does it relate to bits per key?
- Walk through the complete read path for a point lookup in RocksDB.
- What is the difference between a full Bloom filter and a partitioned Bloom filter?
- How does the block cache interact with the read path, and how should it be sized?

## Real-World Examples

- **RocksDB (Meta/Facebook)**: Uses full or partitioned Bloom filters with configurable bits per key, block-based SSTables with sparse indexes, and an LRU block cache. Meta tunes Bloom filter bits per key differently for each workload -- higher bits for read-heavy services, lower for write-heavy ones where Bloom filter memory competes with memtable memory.
- **Apache Cassandra**: Each SSTable includes a Bloom filter (configurable false positive rate per table) and a partition index with a summary (sparse) index. The summary index maps token ranges to positions in the partition index, which in turn maps to data file offsets.
- **Google Bigtable**: The original system that paired Bloom filters with SSTables. Bigtable's use of per-SSTable Bloom filters was one of the key innovations that made range-partitioned distributed storage practical at Google's scale.

## Review questions

**1. Why guard a negative index?**

Python would otherwise select the final block for a key below the smallest start.

**2. Why use the right insertion point?**

An exact boundary belongs to the block starting at that key.

## Useful Links

- [RocksDB Bloom Filter Documentation](https://github.com/facebook/rocksdb/wiki/RocksDB-Bloom-Filter)
- [Bloom Filter -- Wikipedia](https://en.wikipedia.org/wiki/Bloom_filter)
- [LevelDB Table Format -- Index Block](https://github.com/google/leveldb/blob/main/doc/table_format.md)
- [RocksDB Partitioned Index Filters](https://rocksdb.org/blog/2017/05/12/partitioned-index-filter.html)
- [Designing Data-Intensive Applications -- Making an LSM-tree Performant (Martin Kleppmann)](https://dataintensive.net/)
