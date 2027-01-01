# Amazon Dynamo, the Paper

> **TLDR:** The 2007 Amazon Dynamo paper introduced the design for a highly available key-value store that prioritizes write availability over strong consistency, introducing techniques -- consistent hashing, vector clocks, sloppy quorums, and anti-entropy -- that became the foundation for an entire generation of distributed databases.

## Description

- The Amazon Dynamo paper, published at SOSP 2007, is one of the most influential publications in the history of distributed systems.
- It described the internal key-value store that powered Amazon's shopping cart and other services requiring "always-writable" behavior. Its ideas directly inspired Cassandra, Riak, Voldemort, and DynamoDB, and its vocabulary became standard industry terminology.
- Dynamo was designed to solve a specific business problem: Amazon's shopping cart must always accept additions, even during partial infrastructure failures.
- This "always-writable" requirement led to a fundamental architectural choice: conflicts are resolved at read time, not write time. The system accepts every write, even conflicting ones, and resolves them later.
- Consistent hashing distributes data across nodes in a hash ring, with each node responsible for a range of keys. Virtual nodes (multiple positions per physical node) ensure even load distribution.
- When a node joins or leaves, only the keys in the affected range need to be rebalanced, a significant advantage over simple hash-based partitioning.
- Vector clocks track the causal history of each data value. Comparing vector clocks reveals whether one version causally precedes another or they are concurrent (a genuine conflict).
- Concurrent versions are presented to the application for resolution -- Amazon's shopping cart resolves conflicts by merging (taking the union of items).
- Sloppy quorums and hinted handoff ensure availability during node failures. Writes are temporarily stored on healthy nodes and forwarded when the target recovers, allowing Dynamo to continue accepting writes even when several nodes are down.
- Anti-entropy with Merkle trees provides background repair. Nodes compare hash trees over their key ranges to detect divergence, and only the divergent ranges need to be synchronized.

## When to Use / When to Avoid

- **Use** when write availability is the highest priority and the application can tolerate (and resolve) temporary inconsistency.
- **Use** for key-value workloads where the access pattern is simple get/put by key with no complex queries.
- **Use** when the system must continue operating through partial failures without human intervention.
- **Avoid** when strong consistency is required for every operation (financial transactions, inventory counting).
- **Avoid** when the application cannot handle conflict resolution (not all applications can meaningfully merge conflicting values).
- **Avoid** when the workload requires range queries, joins, or complex queries beyond simple key lookups.

## Key Concepts

- **Consistent hashing with virtual nodes**: Data is distributed across nodes using a hash ring; virtual nodes ensure even load distribution and smooth rebalancing when nodes join or leave. Each physical node owns multiple virtual nodes spread around the ring. When a node fails, its virtual nodes' key ranges are absorbed by adjacent nodes, distributing the load increase evenly rather than concentrating it on a single successor.

- **Vector clocks for versioning**: Each write carries a vector clock that tracks the causal history of the value, enabling the system to detect conflicting concurrent writes and present them to the application for resolution. Vector clocks grow with the number of nodes that have written a value, which can become unwieldy. Dynamo truncates vector clocks when they exceed a size limit, trading detection accuracy for space efficiency.

- **Sloppy quorum and hinted handoff**: When the preferred replica nodes are unavailable, writes are temporarily stored on other nodes (hinted handoff) to maintain availability, and forwarded when the target recovers. The "sloppy" part means the quorum does not require the specific designated replicas -- any available nodes can participate. This provides stronger availability guarantees than strict quorums at the cost of weaker consistency during failures.

- **Anti-entropy with Merkle trees**: Background processes compare Merkle tree hashes of key ranges between replicas to detect and repair divergence, ensuring eventual consistency. Merkle trees enable efficient comparison -- if the root hashes match, the entire key range is in sync. If they differ, the algorithm recursively compares subtrees to narrow down the specific divergent keys, minimizing the data that needs to be transferred.

- **Tunable consistency (W, R, N)**: Applications choose the number of replicas that must acknowledge writes (W) and reads (R) out of N total replicas, trading consistency for latency and availability. When W + R > N, the read and write quorums overlap, guaranteeing that a read sees the latest write (strong consistency). When W + R <= N, reads may return stale data (eventual consistency), but operations complete faster and tolerate more failures.

- **Always-writable design**: Dynamo prioritizes write availability above all else -- conflicts are resolved at read time, not write time -- reflecting Amazon's requirement that the shopping cart must always accept additions. This is a business-driven architectural decision: the cost of a failed write (lost sale) is higher than the cost of a conflicting read (showing a merged cart). Not all systems share this priority, which is why Dynamo's design is not universally applicable.

## Diagram

A Dynamo put goes to the coordinator for the key's ring position, replicates to N nodes with a hinted handoff when one is down, and succeeds once W nodes acknowledge.

```mermaid
sequenceDiagram
    participant C as Client
    participant Co as Coordinator
    participant A as Replica A
    participant B as Replica B
    participant D as Replica C down
    participant E as Node E
    C->>Co: put(cart:42, value, vector clock)
    Co->>A: write v2
    Co->>B: write v2
    Co-xD: write v2 (unreachable)
    Co->>E: write v2 with hint for C
    A-->>Co: ack
    B-->>Co: ack
    Co-->>C: success (W=2 reached)
    Note over E,D: C recovers
    E->>D: hinted handoff delivers v2
```

## Sample Code

This small Python sketch combines a consistent-hash ring with virtual nodes and vector clock comparison, the two mechanisms that decide where data lives and which versions conflict.

```python
import bisect, hashlib

def h(s: str) -> int:
    return int(hashlib.md5(s.encode()).hexdigest(), 16)

class Ring:
    def __init__(self, nodes, vnodes=64):
        # Each physical node owns many points on the ring for even load.
        self.points = sorted((h(f"{n}#{i}"), n) for n in nodes for i in range(vnodes))
        self.keys = [p for p, _ in self.points]

    def preference_list(self, key, n=3):
        """Walk clockwise, collecting N distinct physical nodes."""
        i, out = bisect.bisect(self.keys, h(key)) % len(self.points), []
        while len(out) < n:
            node = self.points[i % len(self.points)][1]
            if node not in out:
                out.append(node)
            i += 1
        return out

def compare(a: dict, b: dict) -> str:
    """Vector clocks as {node: counter}."""
    nodes = a.keys() | b.keys()
    a_ge = all(a.get(n, 0) >= b.get(n, 0) for n in nodes)
    b_ge = all(b.get(n, 0) >= a.get(n, 0) for n in nodes)
    if a_ge and b_ge: return "equal"
    if a_ge: return "a supersedes b"
    if b_ge: return "b supersedes a"
    return "concurrent"  # genuine conflict, so the app must merge (e.g. union of cart items)

ring = Ring(["node1", "node2", "node3", "node4"])
print(ring.preference_list("cart:42"))
print(compare({"A": 2, "B": 1}, {"A": 1, "C": 1}))  # concurrent
```

## Reconcile divergent shopping carts

In this exercise inspired by the [Dynamo paper](https://www.allthingsdistributed.com/files/amazon-dynamo-sosp2007.pdf), a shopper removes tea on one replica and adds milk on another. A union preserves additions but can resurrect removed items. Compare it with a merge that also knows the common base.

```python
base = {"tea", "bread"}
left, right = {"bread"}, {"tea", "bread", "milk"}
combined = left.union(right)
removed = base - left
print(sorted(combined), sorted(combined - removed))
```

```text
['bread', 'milk', 'tea'] ['bread', 'milk']
```

## Common Interview Questions

- Explain the CAP theorem and how Dynamo's design reflects Amazon's priorities among consistency, availability, and partition tolerance.
- How do vector clocks work in Dynamo? Walk through a scenario with concurrent writes to the same key.
- What is the difference between a sloppy quorum and a strict quorum? Why does Dynamo use sloppy quorums?
- How does Merkle tree-based anti-entropy detect and repair inconsistencies between replicas?
- Compare Dynamo's approach to consistency with that of a system like Google Spanner. When would you choose each?

## Real-World Examples

- **Amazon (Dynamo)**: The system described in the paper, used internally at Amazon for the shopping cart and other services requiring always-writable key-value storage.
- **Apache Cassandra**: Directly inspired by Dynamo's partitioning and replication model (consistent hashing, tunable consistency) combined with Google Bigtable's data model (column families, sorted strings).
- **Riak**: An open-source implementation that closely follows the Dynamo paper's design, including vector clocks, sloppy quorums, and Merkle tree anti-entropy, used by companies like Bet365 and NHS.

## Review questions

**1. Why can a version vector fail to resolve the final contents?**

It identifies concurrent histories. It cannot decide whether a removal should defeat another action.

**2. What if tea was deliberately added again on the right?**

A set of final values cannot distinguish a new addition from an untouched item. Preserve operation identities and define concurrent add and remove semantics.

## Useful Links

- [Amazon -- Dynamo: Amazon's Highly Available Key-value Store (Paper)](https://www.allthingsdistributed.com/files/amazon-dynamo-sosp2007.pdf)
- [Werner Vogels -- Eventually Consistent](https://www.allthingsdistributed.com/2008/12/eventually_consistent.html)
- [Martin Kleppmann -- Designing Data-Intensive Applications, Chapter 5](https://dataintensive.net/)
- [Wikipedia -- Dynamo (storage system)](https://en.wikipedia.org/wiki/Dynamo_(storage_system))
- [The Morning Paper -- Dynamo Review](https://blog.acolyer.org/2007/10/10/dynamo-amazons-highly-available-key-value-store/)
