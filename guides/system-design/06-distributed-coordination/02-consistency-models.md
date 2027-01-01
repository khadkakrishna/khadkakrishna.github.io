# Consistency Models

> **TLDR:** Consistency models define the rules governing when and how updates to shared data become visible to readers, forming a spectrum from strict linearizability to relaxed eventual consistency.

## Description

- Consistency models are contracts between a distributed data store and its clients that specify the ordering and visibility guarantees of read and write operations.
- When data is replicated across multiple nodes, the system must decide how to handle the inherent delays in propagating updates, and the consistency model formalizes what a client can expect to observe when reading recently written data.
- Choosing the right consistency model is one of the most consequential design decisions in distributed systems, directly affecting correctness, performance, and user experience.
- At one end of the spectrum, linearizability (strong consistency) makes a distributed system behave as if there is only a single copy of the data with all operations atomic, but requires coordination between nodes on every operation, increasing latency and reducing availability during partitions.
- Systems like Google Spanner and etcd provide linearizable guarantees using sophisticated techniques (TrueTime, Raft consensus) to mitigate the performance overhead.
- At the other end, eventual consistency only guarantees that if no new updates are made, all replicas will eventually converge to the same value, allowing low-latency reads and writes from any node without coordination.
- Systems like Amazon DynamoDB and Apache Cassandra use eventual consistency as their default, offering higher availability and throughput at the cost of potentially returning stale data.
- Between these extremes, causal consistency ensures causally related operations are seen in the correct order; sequential consistency guarantees a total order consistent with per-node program order; and session guarantees like read-your-writes and monotonic reads prevent the most confusing anomalies.
- Many modern databases offer tunable consistency, allowing different operations or tables to use different consistency levels -- for example, Cassandra allows per-query consistency levels (ONE, QUORUM, ALL) and DynamoDB offers both eventually consistent and strongly consistent reads.
- This flexibility allows engineers to use strong consistency where correctness is critical and relaxed consistency where performance matters more.

## Types / Categories

- **Linearizable (Strong) Consistency**: The strictest model -- operations appear to occur atomically at a single point in real time. Any read that begins after a write completes is guaranteed to see that write. Used by systems like etcd, ZooKeeper, and Google Spanner.
- **Sequential Consistency**: All operations appear to execute in some sequential order that is consistent with the program order at each node. Unlike linearizability, this order does not need to respect real-time ordering of operations across different nodes.
- **Causal Consistency**: Operations that have a cause-and-effect relationship are seen in the same order by all nodes. Concurrent operations (those with no causal relationship) may be observed in different orders on different nodes. This model captures many practical correctness requirements while being cheaper to implement than linearizability.
- **Eventual Consistency**: The weakest useful guarantee -- given enough time without new updates, all replicas will converge to the same value. There are no ordering guarantees during the convergence period, meaning clients may see stale or out-of-order data.
- **Read-Your-Writes Consistency**: A session guarantee ensuring that a client always sees the effects of its own previous writes. This prevents the confusing scenario where a user updates their profile but then sees the old version on the next page load.
- **Monotonic Read Consistency**: Once a client reads a particular version of the data, subsequent reads will never return an older version. This prevents the anomaly of "going back in time" when a client's requests are routed to different replicas.

## Key Concepts

- **Strong (linearizable) consistency**: Linearizability provides the illusion that there is only a single copy of the data and that every operation takes effect atomically at some point between its invocation and completion. This is the "gold standard" of consistency and is the easiest model for application developers to reason about, but it requires coordination (typically consensus) on every operation. The cost is increased latency, reduced throughput, and lower availability during network partitions.

- **Sequential consistency**: Under sequential consistency, all operations appear to execute in some total sequential order, and the operations of each individual process appear in the order specified by its program. The key difference from linearizability is that this total order does not need to respect the real-time ordering of operations -- two operations that happen concurrently at different nodes can appear in either order. This model was originally defined by Lamport in the context of shared-memory multiprocessors.

- **Causal consistency**: Causal consistency tracks the "happens-before" relationship between operations and ensures that causally related operations are seen in the same order by all processes. For example, if user A posts a message and user B replies to it, all other users will see A's message before B's reply. However, two unrelated posts made at roughly the same time might appear in different orders to different users. Causal consistency can be implemented using vector clocks or similar mechanisms to track causal dependencies.

- **Eventual consistency**: Eventual consistency guarantees that if no new writes are made to a data item, all replicas will eventually return the same value. This is the weakest practical consistency guarantee and allows maximum flexibility in how replicas handle concurrent updates. It is widely used in DNS, content delivery networks, and NoSQL databases. The main challenge is that "eventually" is unbounded, and applications must be designed to tolerate temporary inconsistencies.

- **Read-your-writes consistency**: This session guarantee ensures that any read operation following a write by the same client will reflect that write (or a more recent one). Without this guarantee, a user might update their email address and then immediately see the old address, leading to confusion and frustration. It can be implemented by routing all of a client's requests to the same replica, or by tracking write timestamps and ensuring reads are served from sufficiently up-to-date replicas.

- **Tunable consistency**: Many modern distributed databases allow the consistency level to be configured on a per-operation basis. In Cassandra, for example, a write with consistency level QUORUM requires acknowledgment from a majority of replicas, while a write with consistency level ONE only requires acknowledgment from a single replica. This allows engineers to choose the appropriate trade-off between consistency, latency, and availability for each use case within the same system.

- **Consistency versus consensus**: Consistency and consensus are related but distinct concepts. Consistency models describe the guarantees that a data store provides to its clients, while consensus protocols (like Paxos or Raft) are mechanisms used to implement certain consistency models. Linearizable consistency typically requires a consensus protocol, but weaker consistency models may not. Understanding this distinction prevents confusion when discussing distributed systems architecture.

## Diagram

The consistency spectrum runs from strongest guarantees and highest latency down to weakest guarantees and lowest latency.

```mermaid
flowchart TD
    A["Linearizability: real-time order, single copy illusion"]
    B["Sequential consistency: one global order, per-process program order"]
    C["Causal consistency: cause precedes effect everywhere"]
    D["Session guarantees: read-your-writes, monotonic reads"]
    E["Eventual consistency: replicas converge if writes stop"]
    A -->|"weaker, faster"| B
    B -->|"weaker, faster"| C
    C -->|"weaker, faster"| D
    D -->|"weaker, faster"| E
    A -.-> F["Cost: coordination on every op, unavailable under partition"]
    E -.-> G["Cost: stale reads, conflicts need resolution"]
```

## Sample Code

A small simulation shows how reading from a lagging replica violates read-your-writes, and how pinning a session to the version it last wrote fixes it.

```python
import random

class Replica:
    def __init__(self):
        self.data = {}          # key -> (version, value)

    def apply(self, key, version, value):
        if version > self.data.get(key, (0, None))[0]:
            self.data[key] = (version, value)

class Cluster:
    def __init__(self, n=3):
        self.replicas = [Replica() for _ in range(n)]
        self.version = 0
        self.pending = []       # async replication backlog

    def write(self, key, value):
        self.version += 1
        self.replicas[0].apply(key, self.version, value)   # leader acks immediately
        for r in self.replicas[1:]:
            self.pending.append((r, key, self.version, value))
        return self.version

    def replicate_some(self):
        random.shuffle(self.pending)
        for _ in range(len(self.pending) // 2):            # only half catch up
            r, k, v, val = self.pending.pop()
            r.apply(k, v, val)

    def read(self, key, min_version=0):
        # session guarantee: only accept replicas at least as new as our last write
        candidates = [r for r in self.replicas
                      if r.data.get(key, (0, None))[0] >= min_version]
        return random.choice(candidates).data.get(key, (0, None))

c = Cluster()
v = c.write("profile", "new-avatar")
c.replicate_some()
print("eventual read:", c.read("profile"))                 # may return stale (0, None)
print("read-your-writes:", c.read("profile", min_version=v))  # always sees our write
```

## Distinguish monotonic reads from read-your-writes

A client writes version seven and then moves between replicas. One history never moves backward yet starts below the client’s own write. Test the two guarantees independently on one ordered key.

```python
for history in [[5, 6, 7], [8, 7], [7, 8]]:
    print(history == sorted(history), min(history) >= 7)
```

```text
True False
False True
True True
```

## Common Interview Questions

- **Explain the difference between linearizability and eventual consistency. When would you choose each?** Discuss the trade-offs between correctness and performance/availability, and give concrete examples of use cases suited to each model.

- **What is causal consistency and how does it differ from sequential consistency?** The interviewer expects you to explain the "happens-before" relationship and demonstrate understanding of the subtle distinction between respecting causal ordering versus program ordering.

- **A user updates their profile but sometimes sees the old version on refresh. What consistency model might explain this, and how would you fix it?** This tests practical understanding -- discuss eventual consistency causing stale reads and solutions like read-your-writes consistency, sticky sessions, or read-after-write guarantees.

- **How does Cassandra implement tunable consistency? What are the trade-offs of different consistency levels?** Discuss quorum reads/writes, the relationship between read consistency level (R), write consistency level (W), and the number of replicas (N), and the rule that R + W > N guarantees strong consistency.

- **Can a system be both highly available and strongly consistent? Why or why not?** This leads to a discussion of the CAP theorem and the fundamental tension between consistency and availability during network partitions.

## Real-World Examples

- **Google Spanner**: Provides externally consistent (linearizable) reads and writes across globally distributed data centers using TrueTime (GPS and atomic clocks) to bound clock uncertainty. Spanner demonstrates that strong consistency is achievable at global scale, but requires specialized hardware infrastructure and careful protocol design.

- **Amazon DynamoDB**: Offers both eventually consistent reads (default, lower latency, lower cost) and strongly consistent reads (higher latency, higher cost) on the same data. This allows applications to choose the appropriate consistency level per query, using strong consistency for critical operations and eventual consistency for read-heavy, latency-sensitive workloads.

- **Apache Cassandra with a social media application**: A social media platform might use Cassandra with QUORUM consistency for posting messages (ensuring most replicas have the data before acknowledging) but ONE consistency for reading timelines (accepting slightly stale data for lower latency). This demonstrates how tunable consistency allows a single system to serve different requirements within the same application.

## Review questions

**1. Which history meets only read-your-writes?**

Eight followed by seven still includes the write at seven but regresses for this reader.

**2. How can a session enforce both?**

Carry the greatest observed or written version as a floor and wait or reroute if a replica trails it.

## Useful Links

- [Jepsen: Consistency Models](https://jepsen.io/consistency)
- [Martin Kleppmann -- Designing Data-Intensive Applications (Chapter 9)](https://dataintensive.net/)
- [Wikipedia: Consistency model](https://en.wikipedia.org/wiki/Consistency_model)
- [Werner Vogels: Eventually Consistent (ACM Queue)](https://queue.acm.org/detail.cfm?id=1466448)
- [Kyle Kingsbury: Strong Consistency Models](https://aphyr.com/posts/313-strong-consistency-models)
