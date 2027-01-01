# Range Partitioning vs Consistent Hashing for Storage

> **TLDR:** Range partitioning assigns contiguous key ranges to nodes (preserving sort order for efficient range scans but risking hotspots), while consistent hashing distributes keys uniformly via a hash function (providing even load but sacrificing range queries) -- the choice shapes query capabilities, hotspot behavior, and operational complexity.

## Description

- When a storage system grows beyond what a single node can handle, data must be partitioned (sharded) across multiple servers. The two fundamental partitioning strategies are range partitioning and consistent hashing.
- The choice between them has deep implications for the system's query capabilities, load distribution, hotspot behavior, rebalancing complexity, and operational characteristics.
- Range partitioning divides the key space into contiguous ranges and assigns each range to a partition. The critical advantage is that sort order is preserved: a range query like "all users with names starting with J-K" only needs to contact a single partition.
- This makes range partitioning the natural choice for systems that need efficient range scans, ordered iteration, or prefix-based queries. However, it is vulnerable to hotspots if the workload is heavily skewed toward a particular key range.
- Consistent hashing applies a hash function to each key and maps the result to a position on a conceptual ring. Each node owns a segment of the ring, and a key is stored on the node whose segment contains the key's hash value.
- Because the hash function distributes keys uniformly, load is naturally balanced across nodes. When a node is added or removed, only approximately K/N keys need to be moved. However, because hashing destroys key ordering, range queries require contacting all nodes (a scatter-gather operation).
- Virtual nodes (vnodes) are an important refinement to consistent hashing. Instead of assigning each physical node a single position on the ring, each node is assigned multiple virtual positions, smoothing out load imbalances and simplifying rebalancing.
- Many modern systems use hybrid approaches. CockroachDB and TiKV use range partitioning for query efficiency but add automatic range splitting and rebalancing to mitigate hotspots.
- This combines the query advantages of range partitioning with the operational flexibility traditionally associated with consistent hashing.

## Types / Categories

- **Static range partitioning**: Key ranges are defined manually or at table creation time and do not change automatically. Simple but requires manual intervention for hotspots. Used in some traditional RDBMS sharding schemes.
- **Dynamic range partitioning**: Key ranges are automatically split when they become too large or too hot, and merged when they become too small. Requires a partition manager. Used by CockroachDB, TiKV, HBase, Bigtable.
- **Basic consistent hashing**: Each node owns one segment of the hash ring. Simple but can lead to uneven load distribution with small cluster sizes.
- **Consistent hashing with virtual nodes**: Each physical node owns multiple virtual positions on the ring, improving load balance and simplifying rebalancing. Used by Dynamo, Cassandra, Riak.
- **Hybrid (range + hash)**: Some systems hash the partition key for distribution but preserve sort order within each partition for range queries on a clustering key. Cassandra uses this approach (partition key is hashed, clustering columns are sorted within the partition).

## Key Concepts

- **Range partitioning**: Keys are divided into contiguous ranges assigned to partitions. This preserves key order, enabling efficient range queries and sequential scans, but can create hotspots on popular ranges. Managing range boundaries (splits and merges) adds operational complexity.

- **Consistent hashing**: Keys are hashed to positions on a ring, and each node owns a segment of the ring. This provides uniform distribution and requires only K/N keys to move when a node is added or removed, making rebalancing efficient. However, it completely destroys key ordering, making range queries expensive.

- **Virtual nodes (vnodes)**: Consistent hashing uses multiple virtual positions per physical node to improve load balance and reduce variance from uneven ring segments. With enough vnodes (typically 256 per node), the load deviation across nodes drops to a few percent.

- **Range splits and merges**: Range-partitioned systems must split hot partitions and merge cold ones dynamically, requiring a partition manager to track boundaries and assignments. The split/merge process must be atomic and transparent to clients.

- **Hotspot mitigation**: Range partitioning is vulnerable to hot key ranges (e.g., sequential IDs, time-based keys). Strategies include adding random prefixes to scatter writes, using composite keys, or relying on automatic splitting. Consistent hashing avoids this naturally but sacrifices range query support.

- **Hybrid approaches**: Some systems (e.g., CockroachDB, TiKV) use range partitioning for query efficiency but add automatic splitting and rebalancing to handle hotspots. Cassandra hashes the partition key for distribution but sorts clustering columns within each partition, offering a different kind of hybrid.

## Diagram

Range partitioning keeps adjacent keys together on one node, while consistent hashing scatters keys around a ring so neighbors land on different nodes.

```mermaid
flowchart LR
    subgraph RP["Range partitioning"]
        K1["Keys a-f"] --> N1["Node 1"]
        K2["Keys g-m"] --> N2["Node 2"]
        K3["Keys n-z"] --> N3["Node 3"]
    end
    subgraph CH["Consistent hashing ring"]
        Ring["hash(key) mod 2^32"] --> V1["Node A vnodes"]
        Ring --> V2["Node B vnodes"]
        Ring --> V3["Node C vnodes"]
    end
    Scan["Range scan a-c"] -->|"one node"| N1
    Scan2["Range scan a-c"] -->|"all nodes"| Ring
    Hot["Hot sequential keys"] -->|"hotspot on one range"| N3
```

## Sample Code

This script compares how each scheme places sequential keys and how many keys move when a node is added.

```python
import bisect, hashlib
from collections import Counter

def h(s): return int(hashlib.md5(s.encode()).hexdigest(), 16)

class RangePartitioner:
    def __init__(self, boundaries, nodes):    # boundaries sorted, len = len(nodes)-1
        self.b, self.nodes = boundaries, nodes
    def node_for(self, key):
        return self.nodes[bisect.bisect_right(self.b, key)]

class HashRing:
    def __init__(self, nodes, vnodes=100):
        self.ring = sorted((h(f"{n}#{i}"), n) for n in nodes for i in range(vnodes))
        self.points = [p for p, _ in self.ring]
    def node_for(self, key):
        i = bisect.bisect(self.points, h(key)) % len(self.ring)  # wrap around
        return self.ring[i][1]

keys = [f"user:{i:05d}" for i in range(10000)]       # sequential keys
rp = RangePartitioner(["user:03333", "user:06666"], ["n1", "n2", "n3"])
hr = HashRing(["n1", "n2", "n3"])

recent = keys[-1000:]                                # newest writes
print("range  hot-load:", Counter(rp.node_for(k) for k in recent))   # all on one node
print("hash   hot-load:", Counter(hr.node_for(k) for k in recent))   # spread evenly

before = {k: hr.node_for(k) for k in keys}
hr4 = HashRing(["n1", "n2", "n3", "n4"])
moved = sum(before[k] != hr4.node_for(k) for k in keys)
print(f"adding a node moved {moved / len(keys):.0%} of keys (ideal 25%)")
```

## Count shards touched by a prefix read

Keys 20 through 27 are neighbors in sorted order. Compare their placement under ten-key ranges and a four-way modulo scheme used here as a simple scattering example.

```python
keys = range(20, 28)
print(sorted({k // 10 for k in keys}))
print(sorted({k % 4 for k in keys}))
```

```text
[2]
[0, 1, 2, 3]
```

## Common Interview Questions

- Compare range partitioning and consistent hashing. What are the tradeoffs?
- How do virtual nodes improve consistent hashing?
- What causes hotspots in a range-partitioned system, and how can they be mitigated?
- How does adding or removing a node work in each partitioning scheme?
- Describe a hybrid partitioning approach and when you would use it.

## Real-World Examples

- **CockroachDB**: Uses dynamic range partitioning with automatic splitting and rebalancing. Each "range" (64 MB by default) is a contiguous portion of the key space replicated via Raft. When a range becomes too large or too hot, CockroachDB automatically splits it and moves replicas to balance load across nodes.
- **Amazon DynamoDB/Cassandra**: Use consistent hashing with virtual nodes. The partition key is hashed to determine the owning node. Range queries within a partition (on the sort/clustering key) are efficient, but cross-partition range queries require scatter-gather.
- **Google Bigtable/HBase**: Use dynamic range partitioning with tablets (Bigtable) or regions (HBase). The system automatically splits tablets when they grow too large and merges them when they shrink. A master server tracks tablet-to-server assignments.

## Review questions

**1. Why can range partitioning hurt writes?**

Increasing IDs concentrate appends in the newest range.

**2. Does hashing eliminate all hotspots?**

Repeated reads of one key still reach its owner. Hashing spreads distinct keys.

## Useful Links

- [Designing Data-Intensive Applications -- Partitioning (Martin Kleppmann)](https://dataintensive.net/)
- [Consistent Hashing and Random Trees (Karger et al., 1997)](https://www.cs.princeton.edu/courses/archive/fall09/cos518/papers/chash.pdf)
- [Amazon Dynamo Paper (DeCandia et al., SOSP 2007)](https://www.allthingsdistributed.com/files/amazon-dynamo-sosp2007.pdf)
- [CockroachDB -- Range Partitioning and Automatic Rebalancing](https://www.cockroachlabs.com/docs/stable/architecture/distribution-layer)
- [Consistent Hashing -- Wikipedia](https://en.wikipedia.org/wiki/Consistent_hashing)
