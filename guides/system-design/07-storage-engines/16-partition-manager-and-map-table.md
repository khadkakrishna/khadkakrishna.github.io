# Partition Manager and Map Table

> **TLDR:** The partition manager is the control-plane component that tracks which data partitions live on which nodes via a map table, orchestrating splits, merges, and rebalancing to enable elastic scaling and automatic failure recovery in distributed storage systems.

## Description

- A partition manager is the control-plane component in a distributed storage system responsible for tracking which data partitions reside on which nodes, managing partition splits and merges, and orchestrating rebalancing when the cluster topology changes.
- It maintains a map table (also called a routing table or partition map) that maps each partition identifier to the set of nodes holding its replicas. This component is the brain of the storage cluster.
- The map table is the central data structure. In a range-partitioned system, each entry maps a key range to a list of replica nodes. In a hash-partitioned system, each entry maps a hash slot to its owning nodes.
- Clients and routing proxies use the map table to direct requests to the correct node without broadcasting to the entire cluster. The map table must be consistent and is typically stored in a consensus system (etcd, ZooKeeper, Raft group) or managed by a centralized controller with epoch-based versioning.
- Partition splitting and merging are core responsibilities of the partition manager. When a partition becomes too large or too hot, the manager triggers a split, dividing the partition into two at a chosen split point.
- Conversely, when adjacent partitions are too small or underutilized, they can be merged. Both operations must be coordinated carefully: the split/merge must appear atomic to clients, and in-flight requests must be handled gracefully.
- Rebalancing occurs when nodes are added or removed from the cluster. The partition manager must redistribute partitions to maintain balanced load while minimizing data movement.
- Good rebalancing algorithms consider both the number of partitions per node and actual load metrics (bytes stored, request rate, CPU usage), and avoid moving partitions unnecessarily.
- Lease-based ownership is a common mechanism for ensuring that only one node serves as the leader for a given partition at any time. Each node holds a time-limited lease on its partitions and must periodically renew it.
- If a node fails, its leases expire, and the partition manager reassigns those partitions to healthy nodes. This prevents split-brain scenarios where two nodes believe they own the same partition.

## Types / Categories

- **Centralized controller**: A single leader node (or small Raft group) makes all partition assignment decisions. Simpler to implement and reason about, but the controller is a potential bottleneck and single point of failure. Used by Kafka (controller broker), HBase (HMaster), Bigtable (master).
- **Consensus-backed metadata store**: Partition metadata is stored in an external consensus system (etcd, ZooKeeper, Consul). The partition manager reads and writes to this store. Used by Kubernetes (etcd), TiKV (Placement Driver + etcd).
- **Gossip-based (decentralized)**: Partition maps are propagated through gossip protocols without a centralized controller. More fault-tolerant but harder to coordinate splits and rebalancing. Used by Cassandra, Riak, Amazon Dynamo.
- **Embedded Raft groups**: Each partition is its own Raft group, and the metadata about partition assignments is managed by a special meta-range or root partition. Used by CockroachDB, TiKV.

## Key Concepts

- **Map table (partition map)**: A data structure mapping each partition identifier (key range or hash slot) to the set of nodes holding its replicas. This is the routing table that clients and proxies use to direct requests. It must be kept consistent across all participants and versioned for stale-cache detection.

- **Split and merge operations**: When a partition becomes too large or hot, the manager splits it into two at a chosen split point. When adjacent partitions are too small, they can be merged to reduce overhead. Both operations must be atomic from the client's perspective and coordinated with the consensus layer.

- **Rebalancing**: When nodes are added or removed, the partition manager reassigns partitions to maintain balanced load, minimizing data movement during the transition. Advanced rebalancing algorithms consider not just partition count but also actual load metrics (bytes, QPS, CPU).

- **Lease-based ownership**: Nodes hold time-limited leases on their partitions. If a node fails to renew its lease (due to crash, network partition, or overload), the partition manager reassigns ownership to a healthy node. This prevents split-brain scenarios and ensures exactly-once leadership.

- **Metadata consistency**: The partition map itself must be consistent across all participants. Systems use consensus protocols (Raft, ZooKeeper, etcd) or a centralized controller with epoch-based versioning to ensure agreement. A stale partition map causes misrouted requests, not data corruption, because nodes reject requests for partitions they do not own.

- **Client routing**: Clients cache the partition map locally and route requests directly to the owning node. Stale caches are detected via version numbers (epochs) and refreshed on mismatch. Some systems use a routing proxy layer instead of direct client routing, simplifying the client but adding a network hop.

## Diagram

Clients resolve a key through a cached map table, and the partition manager updates that table when it splits a hot partition and reassigns ownership.

```mermaid
sequenceDiagram
    participant C as Client
    participant PM as Partition manager
    participant N1 as Node 1
    participant N2 as Node 2
    C->>PM: Fetch map table (v7)
    PM-->>C: p1 [a,m) on N1, p2 [m,z] on N1
    C->>N1: GET key "q"
    N1-->>C: value
    N1->>PM: Heartbeat: p2 is hot
    PM->>N2: Assign p2b [t,z] with lease
    PM->>PM: Commit map table v8
    C->>N1: GET key "v" (stale v7)
    N1-->>C: Redirect, map version 8
    C->>PM: Refresh map table
    C->>N2: GET key "v"
```

## Sample Code

This Python sketch shows a versioned partition map with lease-based ownership and a split operation that commits atomically.

```python
import bisect, time
from dataclasses import dataclass

@dataclass
class Partition:
    start: str          # inclusive lower bound
    end: str            # exclusive upper bound
    node: str
    lease_expiry: float # owner must renew before this time

class PartitionManager:
    LEASE_SECONDS = 10

    def __init__(self):
        self.version = 1
        self.parts = [Partition("", chr(0x10FFFF), "node-1", time.time() + self.LEASE_SECONDS)]

    def lookup(self, key):
        starts = [p.start for p in self.parts]
        p = self.parts[bisect.bisect_right(starts, key) - 1]
        return p.node, self.version          # clients cache (node, version)

    def split(self, idx, split_key, new_node):
        old = self.parts[idx]
        left = Partition(old.start, split_key, old.node, old.lease_expiry)
        right = Partition(split_key, old.end, new_node, time.time() + self.LEASE_SECONDS)
        # Replace one entry with two and bump the version in one step,
        # so readers never observe a gap or overlap in the key space.
        self.parts[idx:idx + 1] = [left, right]
        self.version += 1

    def renew(self, idx, node):
        p = self.parts[idx]
        if p.node == node and p.lease_expiry > time.time():
            p.lease_expiry = time.time() + self.LEASE_SECONDS
            return True
        return False                          # lost lease: node must stop serving

pm = PartitionManager()
pm.split(0, "m", "node-2")
print(pm.lookup("q"), pm.lookup("c"))        # ('node-2', 2) ('node-1', 2)
```

## Fence a stale partition map

A range moves from A to B at epoch eight. Clients holding epoch seven may continue to contact A. Compare both owner and epoch against the authoritative assignment during write admission.

```python
owner, epoch = "B", 8
for node, version in [("A", 7), ("B", 7), ("B", 8)]:
    print((node, version) == (owner, epoch))
```

```text
False
False
True
```

## Common Interview Questions

- What is a partition manager, and why is it needed in a distributed storage system?
- How does the map table (routing table) work, and how is it kept consistent?
- Describe the partition split process. What triggers it, and how is it coordinated?
- How does lease-based ownership prevent split-brain scenarios?
- What happens when a new node is added to the cluster? Walk through the rebalancing process.

## Real-World Examples

- **CockroachDB**: Uses a multi-level range metadata system. A special "meta2" range maps key ranges to the nodes hosting them. Ranges are 64 MB by default and automatically split when they grow too large. Rebalancing considers replica count, range size, and QPS. Each range is a Raft group with its own leader.
- **Apache Kafka**: The Kafka controller (a single elected broker, moving to KRaft consensus in recent versions) manages partition-to-broker assignments. When brokers join or leave, the controller triggers partition reassignment. The partition map is stored in ZooKeeper (legacy) or the KRaft metadata log.
- **TiKV (PingCAP)**: Uses a Placement Driver (PD) component that maintains the region (partition) map in etcd. PD monitors region sizes and traffic, automatically splitting hot regions, merging small regions, and rebalancing replicas across TiKV nodes. Each region is a Raft group.

## Review questions

**1. Why check the epoch if the owner matches?**

A partition may move away and back. Earlier requests must not inherit a new grant accidentally.

**2. How should a stale client recover?**

Refresh routing metadata and retry with the original operation identity.

## Useful Links

- [Amazon Dynamo Paper -- Partitioning and Routing (SOSP 2007)](https://www.allthingsdistributed.com/files/amazon-dynamo-sosp2007.pdf)
- [Kafka Partition Assignment and Controller](https://kafka.apache.org/documentation/#design_replicamanagement)
- [CockroachDB -- Meta Ranges and Range Lookup](https://www.cockroachlabs.com/docs/stable/architecture/distribution-layer)
- [Bigtable -- Tablet Assignment (Chang et al., OSDI 2006)](https://static.googleusercontent.com/media/research.google.com/en//archive/bigtable-osdi06.pdf)
- [TiKV -- Placement Driver and Region Scheduling](https://tikv.org/deep-dive/core/region/)
