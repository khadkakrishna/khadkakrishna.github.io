# Distributed Hash Tables

> **TLDR:** Distributed hash tables (DHTs) provide a decentralized key-value lookup service where responsibility for keys is partitioned across participating nodes, enabling efficient O(log N) lookups without any centralized directory.

## Description

- A Distributed Hash Table (DHT) is a decentralized system that provides a hash table-like lookup interface distributed across multiple nodes in a network. Unlike a centralized hash table, a DHT partitions the key space across all participating nodes so that each node is responsible for a subset of keys.
- The defining characteristic of a DHT is that any node can efficiently route a lookup for any key to the responsible node, typically in O(log N) hops, without requiring a global directory or centralized coordinator.

- The fundamental challenge in DHT design is the key-to-node mapping: given a key, how do you determine which node stores it and how do you route a request to that node from any starting point?
- Most DHTs solve this by mapping both keys and nodes into the same identifier space (typically a large integer ring). A key is stored on the node whose identifier is closest to the key's hash.
- Different DHT algorithms (Chord, Kademlia, Pastry, CAN) differ primarily in how they define "closest," how they construct routing tables, and how they handle node joins and departures.

- Chord, one of the earliest and most influential DHTs, organizes nodes on a circular identifier space. Each node maintains a "finger table" with O(log N) entries, where the i-th entry points to the first node at least 2^i positions ahead on the ring.
- This logarithmic structure ensures that each routing step covers at least half the remaining distance to the target, guaranteeing O(log N) hops for any lookup. Chord also uses successor lists (each node knows its next k successors) to provide fault tolerance.

- Kademlia, used in BitTorrent and Ethereum, uses the XOR metric to define distance between identifiers. The XOR distance is symmetric (A to B equals B to A), so each lookup step provides useful routing information to both participants.
- Each node maintains k-buckets: for each bit position i, a bucket of up to k nodes that are between 2^i and 2^(i+1) XOR distance away. Lookups proceed by iteratively querying the closest known nodes, which is naturally parallelizable.
- Kademlia's XOR metric simplifies the protocol because a single routing table structure supports both lookups and node discovery.

- In practice, pure DHTs face several challenges that limit their applicability. The O(log N) hops for each lookup add latency compared to a centralized directory, churn forces continuous routing table maintenance, achieving strong consistency is difficult, and DHTs provide only exact-match lookups, not range queries.
- Modern distributed databases often draw inspiration from DHT concepts (consistent hashing, ring-based topology) without implementing a full DHT overlay. Amazon's Dynamo, for example, uses DHT-inspired consistent hashing for partitioning but augments it with preference lists, vector clocks, and anti-entropy mechanisms to address practical challenges that pure DHTs leave unsolved.

## Types / Categories

- **Chord**: Uses a circular identifier space with finger tables for O(log N) routing. Each node's finger table has log N entries pointing to nodes at exponentially increasing distances around the ring. Chord is clean and well-analyzed theoretically, making it a common teaching example, but its rigid structure can make maintenance during churn expensive.

- **Kademlia**: Uses the XOR metric for distance and k-buckets for routing. Its symmetric distance metric means that nodes encountered during lookups naturally provide information for maintaining routing tables. Kademlia is widely deployed in real-world systems (BitTorrent DHT, Ethereum Kademlia) because its iterative parallel lookups are efficient and its protocol is naturally self-maintaining.

- **Pastry/Tapestry**: Prefix-based routing DHTs that route messages by progressively resolving the destination identifier one digit at a time. Pastry incorporates locality awareness, preferring physically nearby nodes in its routing table to reduce latency. This makes Pastry particularly suitable for applications where network proximity matters, such as content delivery.

- **Content Addressable Network (CAN)**: Maps the key space onto a d-dimensional Cartesian coordinate space, with each node owning a zone (hyperrectangle) in this space. Routing proceeds by forwarding to the neighbor whose zone is closest to the destination coordinate. CAN offers O(d * N^(1/d)) routing hops, which provides different scaling trade-offs compared to tree-based DHTs.

- **DHT-inspired systems (Dynamo, Cassandra)**: Production systems that adopt DHT concepts (consistent hashing, ring-based partitioning) but operate differently from academic DHTs. They typically use gossip for membership rather than structured routing, clients can contact any node as a coordinator (no multi-hop routing), and they add replication, conflict resolution, and anti-entropy as practical necessities. These systems demonstrate the influence of DHT research on production infrastructure.

## Key Concepts

- **Key-to-node mapping**: Both keys and nodes are hashed into the same identifier space (typically a large integer ring). A key is assigned to the node whose identifier is closest to the key's hash according to the DHT's distance metric. In Chord, "closest" means the next node clockwise on the ring (the successor). In Kademlia, "closest" means the smallest XOR distance. This deterministic mapping allows any node to independently compute which node should store a given key, without consulting a central directory.

- **Routing efficiency**: DHTs achieve O(log N) lookup hops by maintaining routing tables with logarithmically many entries chosen to cover exponentially increasing distances. Each routing step at least halves the remaining distance to the target. This is a remarkable efficiency: even in a network of a million nodes, any key can be found in about 20 hops. The trade-off is that maintaining the routing table requires O(log N) state per node and periodic maintenance to handle churn.

- **Chord**: Chord's key insight is the finger table: for a node with identifier n, the i-th finger points to the first node at or after n + 2^i on the ring. This creates a geometric structure where each finger spans twice the distance of the previous one, enabling binary search-like routing around the ring. Chord also uses a stabilization protocol that runs periodically to repair routing tables as nodes join and leave. The algorithm is provably correct under concurrent joins and leaves as long as successor pointers are maintained.

- **Kademlia**: Kademlia's XOR distance metric is both symmetric and forms an ultrametric (satisfying the triangle inequality), which has useful routing properties. Each node maintains k-buckets of contacts at logarithmically spaced XOR distances. Lookups are iterative and parallelizable: the initiator queries alpha (typically 3) of the closest known nodes simultaneously, then queries closer nodes as responses arrive. This parallel approach hides latency and makes Kademlia faster in practice than sequential hop-by-hop routing.

- **Fault tolerance**: DHTs handle node failures through redundancy in routing tables (each node knows multiple potential next hops) and data replication (each key-value pair is stored on multiple nodes, typically k successors). When a routing table entry becomes stale due to a node failure, the lookup can proceed via an alternative path. When a replica node fails, the surviving replicas detect the failure and create new replicas on other nodes to maintain the replication factor. The decentralized nature of DHTs means there is no single point of failure.

- **Real-world applications**: DHTs power several large-scale systems. BitTorrent uses a Kademlia-based DHT for decentralized peer discovery (finding peers that have a specific file) when trackers are unavailable. IPFS uses a DHT for content routing (finding which nodes store a given content-addressed block). Ethereum uses Kademlia for peer discovery in its P2P network. These deployments validate that DHTs can operate at scale with millions of participants, though they also reveal practical challenges like Sybil attacks, free-riding, and churn management.

- **Consistent hashing and virtual nodes**: Consistent hashing, the foundational technique for DHT key-to-node mapping, can result in uneven load distribution when nodes have different capacities or when the hash function produces an unbalanced distribution. Virtual nodes (vnodes) address this by assigning multiple points on the ring to each physical node. A more powerful node gets more virtual nodes, and the fine-grained distribution smooths out load imbalances. Cassandra and DynamoDB both use virtual nodes to achieve more uniform data distribution.

## Diagram

A Chord-style lookup uses finger tables to jump around the ring, halving the remaining distance to the key on each hop.

```mermaid
flowchart LR
    N8["Node 8"] -->|"finger +4"| N21["Node 21"]
    N21 -->|"finger +8"| N32["Node 32"]
    N32 -->|"finger +16"| N48["Node 48"]
    N48 -->|"successor"| N56["Node 56"]
    N56 -->|"wraps around"| N8
    K["lookup key 54"] -.->|"start at Node 8"| N8
    N48 -.->|"owner of key 54 is Node 56, its successor"| N56
```

## Sample Code

A Chord-like ring with consistent hashing, successor lookup by binary search, and O(log N) finger-table routing.

```python
import bisect
import hashlib

M = 16                                    # identifier space is 2**M

def h(s: str) -> int:
    return int(hashlib.sha1(s.encode()).hexdigest(), 16) % (2 ** M)

class Ring:
    def __init__(self, node_names):
        self.ids = sorted(h(n) for n in node_names)

    def successor(self, key_id: int) -> int:
        i = bisect.bisect_left(self.ids, key_id)
        return self.ids[i % len(self.ids)]            # wrap around the ring

    def fingers(self, node_id: int):
        # finger i points at the successor of node_id + 2**i
        return [self.successor((node_id + 2 ** i) % 2 ** M) for i in range(M)]

    def lookup(self, start: int, key_id: int):
        hops, current = [start], start
        while self.successor(key_id) != current:
            def dist(a, b):                           # clockwise distance
                return (b - a) % 2 ** M
            best = current
            for f in self.fingers(current):
                # take the farthest finger that does not overshoot the key
                if dist(current, f) <= dist(current, key_id) and dist(current, f) > dist(current, best):
                    best = f
            if best == current:                       # no finger helps: key is next
                best = self.successor(key_id)
            current = best
            hops.append(current)
        return hops

ring = Ring([f"node-{i}" for i in range(32)])
key = h("user:alice")
path = ring.lookup(ring.ids[0], key)
print(f"key {key} owned by {ring.successor(key)}, path length {len(path) - 1} hops")
```

## Route through a sparse identifier space

In a 16-slot ring, a key belongs to the first live successor clockwise. Compare clockwise distances even across the wrap boundary. This oracle knows all peers and can check a distributed lookup implementation.

```python
nodes = [2, 6, 12]
for key in (6, 7, 15):
    print(key, min(nodes, key=lambda n: (n - key) % 16))
```

```text
6 6
7 12
15 2
```

## Common Interview Questions

- **What is a DHT and how does it differ from a regular hash table?** A regular hash table maps keys to values on a single machine. A DHT distributes this mapping across many nodes, with each node responsible for a portion of the key space. The key difference is that a DHT must solve the routing problem: given a key, how do you find the node responsible for it without a central directory? DHTs solve this with structured overlay networks that enable O(log N) hop lookups, whereas a regular hash table has O(1) lookups since all data is local.

- **Explain how Chord routing works using finger tables.** In Chord, each node has a finger table with log N entries. The i-th entry points to the first node at position n + 2^i or later on the ring. To look up a key, a node finds the finger that is closest to but does not overshoot the key's position, and forwards the request there. Each step covers at least half the remaining distance, so the lookup completes in O(log N) hops. When the request reaches the predecessor of the key's position, it forwards to the successor, which is the responsible node.

- **How does Kademlia's XOR metric improve on Chord's approach?** Kademlia's XOR distance is symmetric (dist(A,B) = dist(B,A)), unlike Chord's clockwise successor distance. This means that a lookup from A to B provides the same routing information as a lookup from B to A, making every lookup an opportunity to refresh routing tables. Kademlia also supports parallel lookups (querying multiple closest nodes simultaneously), which reduces latency compared to Chord's sequential hop-by-hop routing. The XOR metric also makes the protocol simpler because a single distance function governs both routing and bucket assignment.

- **What happens in a DHT when a node joins or leaves?** When a node joins, it hashes its identifier to find its position on the ring, contacts a bootstrap node to discover its neighbors, transfers the relevant portion of keys from its successor, and announces itself to update other nodes' routing tables. When a node leaves gracefully, it transfers its keys to its successor and notifies neighbors. When a node fails, the DHT detects the failure through timeouts, routes around it using alternative routing table entries, and replicates the failed node's data from surviving replicas to maintain the replication factor.

- **Why don't most production databases use a full DHT, and what do they use instead?** Full DHTs add O(log N) hop latency per lookup, which is unnecessary when a gossip-based membership protocol can give every node a complete view of the cluster. Production databases like Cassandra and DynamoDB use consistent hashing (from DHT research) for partitioning but replace multi-hop routing with direct communication: any node can serve as a coordinator and route directly to the responsible replica nodes because every node knows the full ring. This hybrid approach gets the load-balancing benefits of DHT-style hashing without the multi-hop routing overhead.

## Real-World Examples

- **BitTorrent DHT (Mainline DHT)**: BitTorrent uses a Kademlia-based DHT to enable trackerless peer discovery. When a BitTorrent client wants to find peers for a specific torrent, it uses the torrent's info hash as a key and performs a DHT lookup to find the peers that have announced themselves for that hash. The Mainline DHT has hundreds of millions of participants, making it one of the largest deployed DHTs. It demonstrates both the scalability of Kademlia and practical challenges like Sybil attacks and NAT traversal.

- **IPFS (InterPlanetary File System)**: IPFS uses a Kademlia-based DHT for content routing in its content-addressed storage system. When a node wants to retrieve a content block, it uses the block's CID (content identifier, derived from the block's hash) to perform a DHT lookup and find provider records -- information about which nodes have the block. IPFS has refined the base Kademlia protocol with improvements for provider record management, disjoint lookup paths for resilience, and optimized bucket refresh strategies.

- **Amazon DynamoDB (Dynamo design)**: The original Dynamo paper described a DHT-inspired system using consistent hashing with virtual nodes for data partitioning. Each key is replicated on N nodes (a preference list) determined by walking the ring clockwise. While not a pure DHT (every node knows the full ring via gossip), Dynamo's design directly draws from DHT research and demonstrates how DHT concepts translate into production systems. The partition-to-node mapping is managed by a metadata service rather than a DHT overlay.

## Review questions

**1. Why does 15 resolve to two?**

Moving forward three positions wraps through zero and reaches node two first.

**2. How do real nodes avoid a full membership list?**

Keep successor and shortcut entries, forward toward the key and refresh stale routes during churn.

## Useful Links

- [Stoica et al.: Chord: A Scalable Peer-to-peer Lookup Protocol](https://pdos.csail.mit.edu/papers/chord:sigcomm01/chord_sigcomm.pdf)
- [Maymounkov & Mazieres: Kademlia Paper](https://pdos.csail.mit.edu/~petar/papers/maymounkov-kademlia-lncs.pdf)
- [Wikipedia: Distributed hash table](https://en.wikipedia.org/wiki/Distributed_hash_table)
- [IPFS: How IPFS Works (Content Addressing and DHT)](https://docs.ipfs.tech/concepts/how-ipfs-works/)
- [Amazon Dynamo Paper (DHT-inspired design)](https://www.allthingsdistributed.com/files/amazon-dynamo-sosp2007.pdf)
