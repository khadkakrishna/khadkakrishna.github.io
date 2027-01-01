# Replication

> **TLDR:** Replication involves maintaining copies of data across multiple nodes to improve fault tolerance, read scalability, and geographic locality, with each replication topology offering different trade-offs in consistency, complexity, and write throughput.

## Description

- Replication is the process of storing the same data on multiple machines connected via a network, serving three primary purposes: high availability, reduced latency through geographic proximity, and read scalability through parallel query serving.
- Nearly every production database provides built-in replication capabilities, making it one of the most fundamental techniques in distributed systems.
- The core challenge is keeping data consistent across all replicas when changes occur -- if data never changes, replication is trivial, but in practice data is constantly being updated.
- The three main approaches are single-leader (all writes go to one node), multi-leader (multiple nodes accept writes independently), and leaderless replication (any replica can accept reads and writes).
- Single-leader is the simplest to reason about and is used by most traditional relational databases; multi-leader and leaderless offer higher availability and write throughput but introduce concurrent writes and conflict resolution challenges.
- Synchronous replication guarantees data is durable on multiple nodes before reporting success but increases write latency and reduces availability if a synchronous follower is down.
- Asynchronous replication provides lower latency and higher availability but risks data loss if a follower crashes after a leader failure; most practical systems use semi-synchronous replication as a hybrid.
- Replication lag -- the delay between a write committed on the leader and its visibility on a follower -- leads to observable anomalies like stale reads and non-monotonic reads, requiring application-level awareness and mitigation.
- Conflict resolution becomes necessary in multi-leader and leaderless replication, with strategies including last-writer-wins (simple but can lose data), custom application-level merge logic, and conflict-free replicated data types (CRDTs) that mathematically guarantee convergence.

## Types / Categories

- **Single-leader replication**: All writes go through a single designated leader node, which replicates changes to one or more follower replicas. Followers serve read-only queries. This is the simplest model, providing clear consistency semantics, but the leader is a potential bottleneck and single point of failure (mitigated by leader election on failure).
- **Multi-leader replication**: Multiple nodes can accept writes independently, and each leader replicates its changes to all other leaders. This improves write availability and reduces write latency in multi-datacenter setups, but introduces the complexity of conflict detection and resolution when concurrent writes occur at different leaders.
- **Leaderless replication**: Any replica can accept both reads and writes. Clients typically send writes to multiple replicas in parallel and use quorum-based approaches (e.g., requiring W out of N replicas to acknowledge a write) to ensure consistency. This model, used by systems like Cassandra and DynamoDB, provides high availability but requires careful handling of concurrent writes and read repair.
- **Chain replication**: Replicas are arranged in a chain, with writes entering at the head and propagating sequentially to the tail. Reads are served from the tail, ensuring strong consistency. This model provides good throughput and strong consistency but has higher write latency and requires careful reconfiguration when nodes fail.

## Key Concepts

- **Single-leader replication**: In this topology, one node is designated as the leader (also called primary or master), and all writes are directed to it. The leader sends a replication stream (typically a write-ahead log or logical change log) to follower replicas, which apply the changes in the same order. This ensures that all replicas eventually have the same data and that there are no write conflicts. The main limitation is that the leader is a single point of failure for writes, though automatic failover (leader election) can mitigate downtime.

- **Multi-leader replication**: Multiple nodes act as leaders, each accepting writes and replicating changes to all other leaders. This is particularly useful for multi-datacenter deployments, where each datacenter has its own leader to serve local writes with low latency. The fundamental challenge is that concurrent writes to different leaders can conflict -- for example, two users might update the same record at different datacenters simultaneously. Conflict detection and resolution mechanisms (last-writer-wins, merge functions, or CRDTs) are essential.

- **Leaderless replication**: In a leaderless system (sometimes called Dynamo-style replication after Amazon's Dynamo paper), clients send writes to multiple replicas and consider the write successful when a quorum (W out of N replicas) acknowledges it. Similarly, reads query multiple replicas and use the most recent value from R responses. When R + W > N, the read and write quorums overlap, guaranteeing that at least one node in the read quorum has the latest write. This approach eliminates the single point of failure inherent in leader-based replication.

- **Synchronous vs asynchronous replication**: Synchronous replication guarantees that a write is durable on multiple nodes before it is acknowledged to the client, providing stronger durability but at the cost of higher latency and reduced availability if a synchronous replica is unreachable. Asynchronous replication acknowledges writes immediately after the leader persists them locally, offering better performance but risking data loss if the leader fails before replicating to followers. Most production systems use semi-synchronous replication as a pragmatic middle ground.

- **Replication lag**: The time delay between a write being committed on the leader and that write becoming visible on a follower replica. Under normal conditions, lag is typically sub-second, but it can spike during peak load, network congestion, or follower recovery. Replication lag causes observable anomalies in application behavior -- stale reads, non-monotonic reads, and causality violations. Monitoring replication lag is critical for operational health, and applications may need to implement read-your-writes consistency or route reads to the leader for sensitive operations.

- **Conflict resolution**: When concurrent writes occur in multi-leader or leaderless systems, conflicts must be detected and resolved. Last-writer-wins (LWW) is the simplest strategy, using timestamps to discard one of the conflicting writes, but it can silently lose data. Application-level resolution allows custom merge logic (e.g., concatenating edits to a document), but adds complexity. CRDTs (Conflict-free Replicated Data Types) are data structures designed to automatically merge concurrent updates in a mathematically sound way, but they are limited to certain data types (counters, sets, registers).

- **Read repair and anti-entropy**: Mechanisms to ensure that replicas converge even when some nodes miss updates. Read repair detects stale values during read operations (when a quorum read returns divergent values, the client sends the newest value back to the stale replicas). Anti-entropy processes run in the background, comparing replicas and copying missing data between them. Both mechanisms are essential in leaderless replication systems to prevent replicas from drifting permanently apart.

## Diagram

In leader-follower replication the leader appends to its log, ships it to followers, and acknowledges the client once the configured durability condition is met.

```mermaid
sequenceDiagram
    participant C as Client
    participant L as Leader
    participant F1 as Follower 1 (sync)
    participant F2 as Follower 2 (async)
    C->>L: write x=5
    L->>L: append to WAL
    L->>F1: replicate log entry 42
    L->>F2: replicate log entry 42
    F1-->>L: ack 42
    L-->>C: success (semi-sync)
    F2-->>L: ack 42 (later)
    C->>F2: read x
    Note over C,F2: may be stale until entry 42 applies
```

## Sample Code

PostgreSQL streaming replication with one synchronous standby and one asynchronous standby, expressed as primary configuration plus monitoring SQL.

```sql
-- postgresql.conf on the primary
-- wal_level = replica
-- max_wal_senders = 10
-- ANY 1 of the named standbys must confirm before COMMIT returns (quorum commit)
-- synchronous_standby_names = 'ANY 1 (standby_a, standby_b)'
-- synchronous_commit = on

-- Create a replication role for followers
CREATE ROLE replicator WITH REPLICATION LOGIN PASSWORD 'change-me';

-- Inspect each follower: state, sync mode, and how far behind it is in bytes
SELECT application_name,
       state,
       sync_state,                                   -- sync | quorum | async
       pg_wal_lsn_diff(pg_current_wal_lsn(), replay_lsn) AS replay_lag_bytes,
       replay_lag                                    -- time-based lag
FROM pg_stat_replication
ORDER BY replay_lag_bytes DESC;

-- On a follower: how stale is the data I am reading?
SELECT now() - pg_last_xact_replay_timestamp() AS staleness;

-- Per-transaction trade-off: skip the wait for low-value writes
SET LOCAL synchronous_commit = off;
```

## Calculate replica convergence time

A replica starts 900 entries behind. During recovery the leader keeps appending. Only replay throughput above the incoming rate reduces lag. Assume entries have equal processing cost.

```python
lag = 900
for applied in (200, 300, 450):
    lag = max(0, lag + 250 - applied)
    print(lag)
```

```text
950
900
700
```

## Common Interview Questions

- **Explain the differences between single-leader, multi-leader, and leaderless replication. What are the trade-offs?** This tests your understanding of the fundamental replication topologies and your ability to articulate when each is appropriate.

- **What happens when a leader fails in a single-leader replication setup? How does failover work?** Discuss leader election, the risk of data loss with asynchronous replication, split-brain scenarios, and fencing mechanisms to prevent two leaders from operating simultaneously.

- **How do quorum reads and writes work in leaderless replication? What does R + W > N guarantee?** Explain the quorum formula, why overlapping quorums ensure reading the latest write, and the edge cases where quorum consistency can still produce stale reads (sloppy quorums, concurrent writes).

- **How would you handle conflict resolution in a multi-leader replication setup for a collaborative document editor?** This tests your ability to apply theory to practice -- discuss operational transforms, CRDTs, and the trade-offs of different resolution strategies.

- **What is replication lag, and how can an application mitigate its effects?** Discuss read-your-writes consistency, monotonic reads, routing reads to the leader for critical queries, and monitoring lag as an operational metric.

## Real-World Examples

- **PostgreSQL Streaming Replication**: PostgreSQL uses single-leader replication where the primary server streams WAL (Write-Ahead Log) records to standby servers. Standbys can serve read-only queries while the primary handles all writes. Failover can be automated using tools like Patroni or pg_auto_failover, which use consensus-based leader election (backed by etcd or ZooKeeper) to promote a standby when the primary fails.

- **Apache Cassandra**: Cassandra uses leaderless (Dynamo-style) replication with tunable consistency levels. Data is partitioned across the cluster using consistent hashing, and each partition is replicated to N nodes. Clients can specify the consistency level for each read and write operation, choosing between ONE (low latency), QUORUM (balance of consistency and availability), and ALL (strongest consistency). Cassandra employs read repair and anti-entropy (Merkle tree-based) to keep replicas in sync.

- **CockroachDB Multi-Region**: CockroachDB uses Raft-based consensus for replication within a partition (range), providing strong consistency. In multi-region deployments, it offers configurable replication zones and lease preferences, allowing frequently-read data to be served from the closest region while maintaining linearizability. This demonstrates how modern databases combine replication with consensus to provide both strong consistency and geographic distribution.

## Review questions

**1. Why did lag initially grow?**

The first interval applied 50 fewer records than arrived.

**2. Why also measure elapsed time?**

A small number of large transactions can represent substantial replay work or a long period of stale data.

## Useful Links

- [Martin Kleppmann -- Designing Data-Intensive Applications (Chapter 5)](https://dataintensive.net/)
- [PostgreSQL: Streaming Replication](https://www.postgresql.org/docs/current/warm-standby.html)
- [MongoDB: Replica Set Members](https://www.mongodb.com/docs/manual/core/replica-set-members/)
- [Wikipedia: Replication (computing)](https://en.wikipedia.org/wiki/Replication_(computing))
- [Cassandra: Data Replication](https://cassandra.apache.org/doc/latest/cassandra/architecture/dynamo.html#replication-strategy)
