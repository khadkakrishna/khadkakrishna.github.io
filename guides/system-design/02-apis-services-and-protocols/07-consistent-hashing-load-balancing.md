# Consistent-Hashing Load Balancing

> **TLDR:** Consistent hashing minimizes key redistribution when servers are added or removed by mapping both servers and keys onto a hash ring, making it essential for distributed caches, databases, and CDNs.

## Description

- Consistent hashing solves a fundamental problem in distributed systems: how to distribute data or requests across servers such that adding or removing a server causes minimal disruption.
- With simple modular hashing (key % N), changing N reshuffles nearly all keys -- catastrophic for caches, databases, and any system where key-to-server mapping stability matters.
- Consistent hashing reduces redistribution to approximately K/N keys (where K is total keys and N is servers).
- The core idea maps both servers and keys onto a circular hash space (a "ring") using a hash function.
- To find which server owns a key, you start at the key's position on the ring and walk clockwise until you hit a server.
- When a server is added or removed, only a fraction of keys are affected -- the keys between the new/removed server's position and the previous server's position.
- The basic algorithm has a distribution problem with a small number of servers, since server positions may cluster together on the ring.
- Virtual nodes solve this by assigning each physical server multiple positions on the ring, making load distribution much more uniform.
- The tradeoff is higher memory usage for ring metadata and slightly more complex lookup.
- Bounded-load consistent hashing, proposed by Google, addresses hot keys by adding a constraint that no server handles more than a configurable factor above the average load.
- When a server reaches its limit, new requests route to the next server on the ring, providing more predictable load distribution.
- Rendezvous hashing (highest random weight) is an alternative that computes a score for every server per key, assigning the key to the highest-scoring server.
- Rendezvous hashing does not require virtual nodes and handles heterogeneous server capacities naturally, but its lookup time is O(N) rather than O(log N).

## Types / Categories

- **Basic consistent hashing** maps servers and keys to a hash ring; simple but can produce uneven distribution with few servers.
- **Virtual node consistent hashing** assigns multiple ring positions per server, improving uniformity at the cost of more metadata.
- **Bounded-load consistent hashing** adds a maximum load constraint per server to prevent hot spots, used by Google and Vimeo.
- **Rendezvous hashing** (highest random weight) computes a score per server for each key; simpler, no virtual nodes needed, but O(N) lookup.
- **Jump consistent hashing** uses a fast, minimal-memory algorithm that produces balanced buckets; works only for sequential server IDs and does not support arbitrary removal.

## Key Concepts

- **Hash ring** maps both servers and keys onto a circular hash space; each key is assigned to the nearest server clockwise on the ring. The hash function must produce a uniform distribution across the ring. Common choices include MD5, SHA-1 (truncated), or Murmur3. The circular structure ensures that every point on the ring has a responsible server.

- **Minimal disruption** ensures that when a server is added or removed, only K/N keys (on average) need to move, where K is the total number of keys and N is the number of servers. Compare this with modular hashing, where changing N reshuffles almost all keys. This property is why consistent hashing is used in caches and databases where redistribution is expensive.

- **Virtual nodes** assign multiple points on the ring to each physical server to improve load distribution and prevent hotspots. Without virtual nodes, a 3-server ring might have one server handling 50% of keys and another handling 15%. With 100-200 virtual nodes per server, the standard deviation of load across servers drops to a few percent.

- **Bounded loads** is a variation that ensures no server handles more than a configurable factor above the average load. When a server reaches its bound, keys overflow to the next server on the ring. This guarantees a worst-case load imbalance of (1 + epsilon) times the average, at the cost of slightly more key movement during topology changes.

- **Applications** include Memcached, Amazon DynamoDB, Apache Cassandra, and CDN edge routing. DynamoDB uses consistent hashing to partition data across storage nodes. Cassandra uses it to assign token ranges to nodes. CDNs use it to route cache requests to the appropriate edge server, minimizing cache misses when edge servers are added or removed.

- **Rendezvous hashing** (highest random weight) is an alternative that achieves similar properties with a different algorithm. For each key, it computes a weighted hash for every server and assigns the key to the server with the highest value. This approach naturally handles weighted servers and does not require a ring data structure, but lookup is O(N) rather than O(log N).

## Diagram

Servers and keys hash onto the same ring and each key belongs to the next server clockwise, so removing one server only moves its own keys.

```mermaid
flowchart LR
    subgraph Ring["Hash ring (clockwise order)"]
        direction LR
        A1["A#1 @ 10"] --> K1["key k1 @ 25"]
        K1 --> B1["B#1 @ 40"]
        B1 --> K2["key k2 @ 55"]
        K2 --> C1["C#1 @ 70"]
        C1 --> A2["A#2 @ 85"]
        A2 --> A1
    end
    K1 -.->|"owner: next clockwise"| B1
    K2 -.->|"owner: next clockwise"| C1
    B1 -.->|"if B fails, k1 moves to"| C1
```

## Sample Code

A consistent hash ring with virtual nodes, plus a check that removing one server remaps only about 1/N of the keys.

```python
import bisect
import hashlib

def h(s: str) -> int:
    # Stable 64-bit hash (Python's built-in hash() is salted per process)
    return int.from_bytes(hashlib.md5(s.encode()).digest()[:8], "big")

class HashRing:
    def __init__(self, nodes=(), vnodes=100):
        self.vnodes = vnodes
        self.ring = []                     # sorted list of (position, node)
        for n in nodes:
            self.add(n)

    def add(self, node):
        for i in range(self.vnodes):       # many virtual points smooth the load
            bisect.insort(self.ring, (h(f"{node}#{i}"), node))

    def remove(self, node):
        self.ring = [(p, n) for p, n in self.ring if n != node]

    def get(self, key):
        # First ring position >= hash(key), wrapping around at the end
        i = bisect.bisect(self.ring, (h(key), "")) % len(self.ring)
        return self.ring[i][1]

keys = [f"user:{i}" for i in range(10_000)]
ring = HashRing(["a", "b", "c", "d"])
before = {k: ring.get(k) for k in keys}
ring.remove("d")
moved = sum(before[k] != ring.get(k) for k in keys)
# Only keys owned by "d" move, roughly 25 percent; modulo hashing would move ~75 percent
print(f"moved {moved / len(keys):.1%} of keys")
```

## Measure affinity loss on a ring

Keys travel clockwise to the first node at or after their position. Insert a node at 50 between 20 and 80. Only the keys newly covered by that interval should move.

```python
from bisect import bisect_left
def owner(ring, x):
    return ring[bisect_left(ring, x) % len(ring)]
print([x for x in [10, 20, 21, 50, 51, 95] if owner([20, 80], x) != owner([20, 50, 80], x)])
```

```text
[21, 50]
```

## Common Interview Questions

- Explain how consistent hashing works and why it is better than modular hashing for distributed caches.
- What problem do virtual nodes solve, and what are their tradeoffs?
- How would you handle a "hot key" problem in a consistent hashing scheme?
- Compare consistent hashing with rendezvous hashing -- when would you choose each?
- Describe how consistent hashing is used in the design of a distributed key-value store like DynamoDB.

## Real-World Examples

- **Amazon DynamoDB:** DynamoDB uses consistent hashing to partition data across storage nodes. When the cluster scales up, new nodes take over a portion of the hash ring, and only the affected key ranges are migrated.
- **Akamai CDN:** Akamai, whose co-founder co-authored the original consistent hashing paper, uses the technique to route content requests to the nearest cache server. When a cache server is added or removed, only a small fraction of content needs to be re-fetched from origin.
- **Discord:** Discord uses consistent hashing to route user sessions and guild (server) data to the appropriate backend process, ensuring that all messages for a guild are handled by the same process for ordering guarantees.

## Review questions

**1. Why does 95 stay put?**

Both rings wrap to 20 beyond the last point.

**2. Does minimal movement guarantee balanced traffic?**

A single popular key can dominate one server. Measure request weight as well as key counts.

## Useful Links

- [Wikipedia — Consistent Hashing](https://en.wikipedia.org/wiki/Consistent_hashing)
- [David Karger et al. — Consistent Hashing and Random Trees (Original Paper)](https://www.cs.princeton.edu/courses/archive/fall09/cos518/papers/chash.pdf)
- [Amazon DynamoDB — Partitioning](https://www.allthingsdistributed.com/files/amazon-dynamo-sosp2007.pdf)
- [The System Design Primer — Consistent Hashing](https://github.com/donnemartin/system-design-primer)
