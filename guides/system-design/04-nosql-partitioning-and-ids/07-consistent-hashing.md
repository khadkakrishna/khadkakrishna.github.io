# Consistent Hashing (with Code)

> **TLDR:** Consistent hashing maps both data keys and server nodes onto a circular hash ring so that adding or removing a node only redistributes a minimal fraction of keys, making it the foundation of nearly every modern distributed storage and caching system.

## Description

- Consistent hashing solves a fundamental problem in distributed systems: how to distribute data across a variable number of servers with minimal disruption when servers are added or removed.
- Naive modular hashing (`server = hash(key) % num_servers`) is catastrophic when the server count changes -- going from 10 to 11 servers remaps roughly 90% of keys. Consistent hashing reduces disruption to approximately K/N keys (where K is total keys and N is number of servers).
- The core idea is elegant: both keys and servers are hashed onto the same circular space (the "hash ring"). Each key is assigned to the first server encountered when walking clockwise from the key's position.
- When a server is added, it takes over a portion of the ring from its clockwise neighbor, and only those keys need to move. When removed, its keys are reassigned to the next clockwise server.
- Virtual nodes (vnodes) are a critical improvement over basic consistent hashing. With few physical servers, hash functions do not guarantee uniform distribution, leading to load imbalance. Virtual nodes place each server at multiple positions on the ring (e.g., 100-200 positions), smoothing out the distribution and simplifying rebalancing.
- Google's "Consistent Hashing with Bounded Loads" (2017) further improves the algorithm by adding a capacity constraint: no server can be assigned more than (1 + epsilon) times the average load. This provides both uniform distribution and explicit load guarantees, addressing the tail-load problem.
- Consistent hashing is not limited to data partitioning. It is used in CDNs (Akamai), distributed caches (memcached, Redis Cluster), distributed databases (Cassandra, DynamoDB, Riak), load balancers, and distributed hash tables (Chord, Pastry).
- Understanding consistent hashing is essential for system design because it appears as a building block in nearly every distributed system that needs to scale dynamically.

## Types / Categories

- **Basic Consistent Hashing (Karger et al., 1997):** The original algorithm with server positions on a hash ring and clockwise key assignment. Simple but suffers from uneven load distribution with small numbers of servers.
- **Virtual Node Consistent Hashing:** Each physical node is represented by multiple virtual nodes on the ring, improving distribution uniformity. Used by Cassandra (default 256 vnodes per node), Riak, and most production implementations.
- **Bounded-Load Consistent Hashing (Google, 2017):** Adds a capacity constraint that prevents any node from exceeding (1 + epsilon) times the average load. Provides formal load-balancing guarantees at the cost of slightly more key reassignment during capacity changes.
- **Jump Consistent Hashing (Google, 2014):** A faster, memory-efficient algorithm that uses no ring structure. It produces perfectly balanced output with zero memory overhead but only works when servers are numbered 0 to N-1 and does not support arbitrary server removal. Best for fixed-size or append-only server sets.
- **Rendezvous Hashing (Highest Random Weight):** An alternative to ring-based hashing where each key computes a weight for every server, and the server with the highest weight wins. Provides optimal minimal disruption and uniform distribution but requires evaluating all servers for each key, making it O(N) per lookup rather than O(log N).

## Key Concepts

- **Hash ring:** The hash ring is a conceptual circular space (typically [0, 2^32)) where both keys and servers are placed using a hash function (SHA-1, MD5, xxHash, or similar). The circular nature means the space wraps around -- the position after the maximum value is position 0. Key assignment follows a simple rule: a key belongs to the first server encountered when moving clockwise from the key's position. This structure enables the minimal-disruption property because adding or removing a server only affects the keys in its immediate neighborhood on the ring.

- **Minimal disruption:** When a server is added or removed, only the keys that fall between the new/removed server and its counterclockwise neighbor need to be reassigned. Mathematically, adding a server to a ring with N existing servers requires remapping approximately K/N keys (where K is the total number of keys). This is optimal -- you cannot redistribute fewer keys and still maintain balance. By contrast, modular hashing (`hash % N`) requires remapping approximately (N-1)/N of all keys, which is nearly all of them.

- **Virtual nodes (vnodes):** Physical servers are mapped to multiple positions on the ring, each position called a virtual node. If a physical server has 200 vnodes, it occupies 200 evenly-but-randomly distributed points. This solves two problems: load imbalance (with few physical nodes, the arcs are uneven; vnodes smooth this out) and heterogeneous hardware (a more powerful server can be assigned more vnodes to handle a proportionally larger share of keys). The trade-off is increased metadata -- the ring must track all vnode-to-server mappings, and key lookups require searching among more points.

- **Bounded-load consistent hashing:** Google's 2017 extension addresses the problem that even with virtual nodes, transient load spikes can overload individual servers. The algorithm enforces a capacity bound: if assigning a key to its natural ring position would push that server above (1 + epsilon) times the average load, the key is forwarded to the next server with available capacity. This provides worst-case load guarantees at the cost of slightly higher key redistribution when servers are added or removed. It is used in Google's internal load balancers and has been adopted by several open-source projects including HAProxy.

- **Real-world usage:** Consistent hashing is ubiquitous in distributed systems. Amazon's Dynamo paper (2007) describes using consistent hashing with virtual nodes for DynamoDB's partition management. Apache Cassandra uses it as the foundation of its token ring, where each node owns a set of token ranges. Akamai's CDN uses consistent hashing to route requests to edge servers. Memcached clients use consistent hashing to distribute cache keys across servers. Discord uses consistent hashing for routing WebSocket connections to gateway servers. Understanding this algorithm is essentially a prerequisite for distributed systems work.

- **Implementation considerations:** Production implementations must consider: the choice of hash function (must be fast and produce uniform output -- xxHash and MurmurHash are popular choices over the slower SHA-1), the data structure for the ring (a sorted array with binary search gives O(log V) lookup where V is the number of vnodes), handling server failures (the ring must be updated quickly when a health check detects a failure), and replication (keys are often replicated to the next K servers on the ring, not just the first one, to provide fault tolerance).

## Diagram

Keys walk clockwise on the hash ring to the first node, so adding Node D only takes over the arc between Node C and itself.

```mermaid
flowchart TD
    subgraph RING["Hash ring (clockwise)"]
        direction LR
        NA["Node A @ 0"] --> NB["Node B @ 90"]
        NB --> ND["Node D @ 150 (new)"]
        ND --> NC["Node C @ 200"]
        NC --> NA
    end
    K1["key1 @ 40"] -->|"next clockwise"| NB
    K2["key2 @ 120"] -->|"was Node C, now moves"| ND
    K3["key3 @ 180"] -->|"unchanged"| NC
    K4["key4 @ 250"] -->|"wraps around"| NA
```

## Sample Code

This Python implementation of a hash ring uses virtual nodes and a sorted list with binary search for lookups.

```python
import bisect
import hashlib

class HashRing:
    def __init__(self, nodes=(), vnodes=100):
        self.vnodes = vnodes
        self._ring: list[int] = []          # sorted hash positions
        self._owner: dict[int, str] = {}    # position -> node
        for n in nodes:
            self.add(n)

    @staticmethod
    def _hash(s: str) -> int:
        return int(hashlib.md5(s.encode()).hexdigest(), 16)

    def add(self, node: str) -> None:
        for i in range(self.vnodes):        # virtual nodes smooth out the distribution
            pos = self._hash(f"{node}#{i}")
            bisect.insort(self._ring, pos)
            self._owner[pos] = node

    def remove(self, node: str) -> None:
        for i in range(self.vnodes):
            pos = self._hash(f"{node}#{i}")
            self._ring.remove(pos)
            del self._owner[pos]

    def get(self, key: str) -> str:
        idx = bisect.bisect(self._ring, self._hash(key)) % len(self._ring)  # wrap around
        return self._owner[self._ring[idx]]

if __name__ == "__main__":
    ring = HashRing(["A", "B", "C"])
    keys = [f"key{i}" for i in range(10_000)]
    before = {k: ring.get(k) for k in keys}
    ring.add("D")
    moved = sum(before[k] != ring.get(k) for k in keys)
    print(f"moved {moved / len(keys):.1%} of keys")  # ~25%, vs ~75% with hash % N
```

## Measure movement under modulo growth

Compare ownership of twelve uniformly spaced hash values before and after changing the divisor. Modulo remaps many keys between existing nodes even though only one node joined.

```python
moves = [(k, k % 3, k % 4) for k in range(12) if k % 3 != k % 4]
print(len(moves), sum(new == 3 for _, old, new in moves))
```

```text
9 3
```

## Common Interview Questions

- **Explain how consistent hashing works and why it is better than modular hashing.** Consistent hashing maps keys and servers onto a circular hash space and assigns each key to the nearest clockwise server. When a server is added or removed, only the keys in its arc of the ring need to move -- approximately 1/N of all keys. Modular hashing (`hash(key) % N`) remaps nearly all keys when N changes because the modulus changes for every hash value. This makes consistent hashing essential for systems where servers are added or removed dynamically.

- **What is the purpose of virtual nodes, and how many should you use?** Virtual nodes solve the load imbalance problem that arises when a small number of physical servers are placed on a large ring -- some servers end up with much larger arcs than others. Each physical server is assigned multiple (50-200) virtual node positions, distributing its load more evenly. More vnodes means better balance but more memory for the ring structure and slightly slower lookups. Cassandra defaults to 256 vnodes per node. The optimal number depends on the cluster size and acceptable load variance.

- **How does consistent hashing handle server failures?** When a server fails, its position(s) on the ring are removed, and the keys that were assigned to it are automatically reassigned to the next clockwise server. If replication is implemented (keys copied to the next K servers on the ring), the replicas already have the data, so no data migration is needed -- only the routing logic changes. Health checks detect failures quickly, and the ring is updated accordingly.

- **How would you implement replication with consistent hashing?** Instead of assigning each key to just one server, assign it to the first K distinct physical servers found when walking clockwise from the key's position on the ring. "Distinct physical" is important -- if virtual nodes are used, you skip vnodes belonging to the same physical server. This ensures K-way replication where each replica is on a different machine. Cassandra implements exactly this approach with a configurable replication factor.

- **What is the difference between consistent hashing and rendezvous hashing?** Both achieve minimal disruption when servers change, but they work differently. Consistent hashing uses a ring structure with O(log N) lookup time. Rendezvous hashing computes a weight for each server per key and picks the highest weight, requiring O(N) time per lookup but no ring metadata. Rendezvous hashing provides perfectly uniform distribution without virtual nodes and is simpler to implement but slower for large server sets. It is used in some CDNs and distributed caches where the server count is moderate.

## Real-World Examples

- **Amazon DynamoDB** uses consistent hashing with virtual nodes as the foundation of its partition management, as described in the original Dynamo paper (2007). Each DynamoDB storage node is assigned multiple positions on the hash ring. When a partition becomes too hot or too large, DynamoDB splits it by assigning new positions on the ring and migrating the relevant key range. The consistent hashing structure ensures that splits and merges affect only the minimal necessary set of keys, enabling DynamoDB to scale transparently without application-level changes.

- **Apache Cassandra** uses consistent hashing as its core data distribution mechanism. Each node in a Cassandra cluster owns a set of token ranges on the ring (determined by its vnodes). When a new node joins, it takes ownership of token ranges from existing nodes, and only the data in those ranges is streamed to the new node. The Murmur3 hash function maps partition keys to tokens. Replication is implemented by copying each partition to the next N-1 distinct nodes on the ring (where N is the replication factor), ensuring fault tolerance without a centralized coordinator.

- **Akamai's CDN** was one of the earliest and largest-scale deployments of consistent hashing. Akamai co-founded the consistent hashing concept (Tom Leighton, co-founder of Akamai, was a co-author of the original paper). In Akamai's network, consistent hashing determines which edge server caches a given piece of content. When edge servers are added to or removed from a point of presence, consistent hashing ensures that only the minimal set of cached content is redistributed, maintaining high cache hit rates and avoiding the "thundering herd" of cache misses that modular hashing would cause.

## Review questions

**1. How many moves go between old owners?**

Six of nine. Only three moves populate the fourth node.

**2. How would a ring change the pattern?**

Inserting one point transfers its predecessor interval to the new owner while unaffected intervals retain their owners.

## Useful Links

- [Karger et al. — Consistent Hashing and Random Trees (1997 Paper)](https://dl.acm.org/doi/10.1145/258533.258660)
- [Wikipedia: Consistent hashing](https://en.wikipedia.org/wiki/Consistent_hashing)
- [Amazon DynamoDB Paper (Dynamo: Amazon's Highly Available Key-value Store)](https://www.allthingsdistributed.com/files/amazon-dynamo-sosp2007.pdf)
- [Google: Consistent Hashing with Bounded Loads](https://ai.googleblog.com/2017/04/consistent-hashing-with-bounded-loads.html)
- [Apache Cassandra: Consistent Hashing](https://cassandra.apache.org/doc/latest/cassandra/architecture/dynamo.html)
