# CAP and PACELC

> **TLDR:** The CAP theorem states that a distributed system can provide at most two of three guarantees (Consistency, Availability, Partition tolerance) during a network partition, while PACELC extends this by also considering the latency-consistency trade-off when the system is operating normally.

## Description

- The CAP theorem, formulated by Eric Brewer in 2000 and formally proved by Gilbert and Lynch in 2002, states that a distributed data store can simultaneously provide at most two of three guarantees: Consistency, Availability, and Partition tolerance.
- Since network partitions are an inevitable reality in any distributed system, the practical choice is between consistency and availability when a partition occurs.
- The CAP theorem is frequently misunderstood -- the trade-off only applies during a network partition; when the network is healthy, a well-designed system can provide both strong consistency and high availability.
- "Consistency" in CAP specifically means linearizability, and "availability" means every non-failing node must respond to every request; the binary "CP vs AP" framing is an oversimplification that masks significant nuances.
- PACELC, proposed by Daniel Abadi in 2012, extends CAP by addressing normal operation: if there is a Partition, choose between Availability and Consistency; Else (when operating normally), choose between Latency and Consistency.
- This additional dimension captures the reality that even without partitions, achieving strong consistency requires coordination between nodes, which adds latency.
- PACELC provides a more complete vocabulary for classifying systems: DynamoDB is PA/EL (prioritizes availability and low latency), Spanner is PC/EC (prioritizes consistency always), and Cassandra with tunable consistency can be configured anywhere on the spectrum.
- Understanding CAP and PACELC is essential not for memorizing classifications but for developing intuition about the fundamental trade-offs: every decision between synchronous and asynchronous replication, between quorum and single-node reads, or between a cache and a consistent read-through navigates this terrain.
- The goal is not to "beat" CAP but to make the system's positioning on the consistency-availability-latency spectrum an intentional design choice.

## When to Use / When to Avoid

- **Use CAP/PACELC analysis when**: Designing a new distributed data store or choosing between existing databases. Understanding where a system falls in the CAP/PACELC spectrum helps set appropriate expectations for its behavior during failures and normal operation.
- **Use CP systems when**: Data correctness is paramount and you can tolerate brief periods of unavailability during partitions. Examples include financial transaction systems, distributed locks, and configuration management (etcd, ZooKeeper).
- **Use AP systems when**: The system must remain available at all times, and the application can tolerate or resolve stale/conflicting data. Examples include shopping carts, DNS, and social media timelines.
- **Avoid binary CP/AP thinking**: Real systems rarely fall cleanly into one category. Many systems offer tunable consistency or behave differently for different operations. Use PACELC for a more nuanced analysis.
- **Avoid applying CAP to single-node systems**: The CAP theorem specifically applies to distributed (replicated) data stores. A single-node database does not need to worry about partition tolerance and can trivially provide both consistency and availability.

## Key Concepts

- **CAP theorem (Brewer, 2000)**: Eric Brewer conjectured (and Gilbert and Lynch later proved) that no distributed system can simultaneously guarantee consistency (linearizability), availability (every non-failing node responds), and partition tolerance (correct operation despite network partitions). This result formalized a trade-off that practitioners had long observed intuitively. The theorem applies to the worst case during a partition -- it does not say that a system cannot provide both consistency and availability during normal operation.

- **Partitions are inevitable**: In any real distributed system running on commodity hardware and networks, network partitions will eventually occur -- cables get cut, switches fail, cloud availability zones lose connectivity. Since partition tolerance cannot be sacrificed (a system that cannot handle partitions is not truly distributed), the practical choice during a partition is between consistency (reject requests that cannot be guaranteed to be consistent) and availability (serve requests with potentially stale data). This is why CAP is often described as a choice between C and A, with P being non-negotiable.

- **PACELC extension**: Daniel Abadi's PACELC framework adds the crucial observation that the consistency trade-off exists even when there is no partition. During normal operation (the "Else" case), achieving strong consistency requires coordination between replicas (consensus rounds, synchronous replication), which adds latency. A system that prioritizes low latency during normal operation will typically serve reads from local replicas without waiting for consistency, while a system that prioritizes consistency will wait for coordination, increasing response time. This else-case trade-off often matters more than the partition-case trade-off, since partitions are relatively rare.

- **PACELC classification**: Systems can be classified along two axes: their behavior during partitions (PA or PC) and their behavior during normal operation (EL or EC). DynamoDB and Cassandra (default settings) are PA/EL -- they prioritize availability and low latency. Spanner and etcd are PC/EC -- they prioritize consistency in both cases. Some systems like MongoDB are PC/EL -- they prioritize consistency during partitions but low latency during normal operation (by reading from the nearest secondary by default). This classification is more informative than the binary CP/AP label.

- **Practical implications**: CAP and PACELC provide a framework for reasoning about trade-offs, not a recipe for system design. In practice, engineers must make nuanced decisions that go beyond "pick CP or AP." A single system might use different consistency levels for different operations, accept unavailability for writes but not reads during a partition, or use techniques like read-your-writes consistency to provide a practical middle ground. The key takeaway is that consistency, availability, and latency exist in tension, and the designer must consciously decide how to balance them for each use case.

## Diagram

PACELC is a decision tree: first ask whether a partition exists, then pick availability or consistency, and otherwise pick latency or consistency.

```mermaid
flowchart TD
    Q{"Network partition?"}
    Q -->|"Yes (P)"| PA{"Choose"}
    Q -->|"No (E)"| EL{"Choose"}
    PA -->|"Availability"| PA1["PA: serve possibly stale data"]
    PA -->|"Consistency"| PC1["PC: reject or block minority side"]
    EL -->|"Latency"| EL1["EL: answer from nearest replica"]
    EL -->|"Consistency"| EC1["EC: wait for quorum or leader"]
    PA1 --> X1["Dynamo, Cassandra: PA/EL"]
    PC1 --> X2["Spanner, HBase: PC/EC"]
    EL1 --> X1
    EC1 --> X2
```

## Sample Code

A quorum-based register where the read and write quorum sizes (R, W) over N replicas decide whether a partitioned client gets consistency or availability.

```python
class Replica:
    def __init__(self, name):
        self.name, self.up, self.value, self.version = name, True, None, 0

class QuorumStore:
    def __init__(self, replicas, w, r):
        self.replicas, self.w, self.r = replicas, w, r
        self.version = 0

    def write(self, value):
        self.version += 1
        acks = 0
        for rep in self.replicas:
            if rep.up:                       # unreachable replicas simply miss the write
                rep.value, rep.version = value, self.version
                acks += 1
        if acks < self.w:
            raise RuntimeError("CP behaviour: write rejected, no write quorum")
        return acks

    def read(self):
        live = [rep for rep in self.replicas if rep.up]
        if len(live) < self.r:
            raise RuntimeError("CP behaviour: read rejected, no read quorum")
        return max(live, key=lambda rep: rep.version).value   # newest version wins

nodes = [Replica(n) for n in "abc"]
strict = QuorumStore(nodes, w=2, r=2)        # R + W > N: overlap guarantees fresh reads
strict.write("v1")
nodes[1].up = nodes[2].up = False            # partition: only node a reachable
try:
    strict.write("v2")
except RuntimeError as e:
    print(e)                                 # consistency chosen over availability

available = QuorumStore(nodes, w=1, r=1)     # AP behaviour: always answers, may be stale
available.version = 1
print(available.write("v2"), available.read())
```

## Locate the cost of coordination

A write needs two acknowledgments from three fixed replicas. Use the second fastest response as the earliest completion time. A partition that isolates the caller from two replicas prevents completion under this rule.

```python
for replies in [[2, 40, 55], [2, 55], [2]]:
    print(sorted(replies)[1] if len(replies) >= 2 else "blocked")
```

```text
40
55
blocked
```

## Common Interview Questions

- **Explain the CAP theorem. Can a system be both consistent and available?** The expected answer: yes, during normal operation. During a network partition, the system must choose. Clarify that "consistency" in CAP means linearizability specifically, and "availability" means every non-failing node responds.

- **What is the difference between a CP system and an AP system? Give examples of each.** Discuss systems like etcd/ZooKeeper (CP) that become unavailable to maintain consistency during partitions versus systems like Cassandra/DynamoDB (AP) that remain available but may serve stale data. Emphasize that this is behavior during a partition only.

- **What does PACELC add that CAP does not?** The key insight is the else-case: even without partitions, there is a fundamental trade-off between latency and consistency. A system's normal-mode behavior often matters more than its partition-mode behavior, since partitions are rare relative to total operating time.

- **Is it possible to "beat" the CAP theorem?** No, but the question tests whether you understand the theorem's scope. You can mitigate it: use tunable consistency to make per-operation trade-offs, use techniques like TrueTime to reduce the cost of strong consistency, or design application-level mechanisms to handle inconsistencies gracefully.

- **How would you classify a system that uses Raft for replication? What about one using gossip-based eventual consistency?** Raft-based systems (etcd, CockroachDB) are typically PC/EC -- they sacrifice availability during partitions and accept latency for consistency. Gossip-based systems are typically PA/EL -- they prioritize availability and low latency at the expense of consistency.

## Real-World Examples

- **Amazon DynamoDB (PA/EL)**: DynamoDB defaults to eventually consistent reads, prioritizing availability and low latency. During a network partition between replicas, it continues serving reads and writes from available nodes, potentially returning stale data. When the partition heals, replicas reconcile using last-writer-wins or application-defined conflict resolution. DynamoDB also offers strongly consistent reads as an opt-in feature, demonstrating that PA/EL is a default posture, not an absolute constraint.

- **Google Spanner (PC/EC)**: Spanner uses synchronized clocks (TrueTime) and Paxos-based replication to provide externally consistent (linearizable) reads and writes across globally distributed data centers. During a partition, Paxos groups that lose quorum become unavailable, prioritizing consistency over availability. During normal operation, Spanner accepts the latency cost of consensus rounds for every write and clock-uncertainty wait times for consistent reads. This makes it ideal for use cases like financial systems where correctness is non-negotiable.

- **Apache Cassandra (tunable)**: Cassandra allows per-query consistency levels, making its PACELC classification configurable. With consistency level ONE, it behaves as PA/EL (prioritizing availability and low latency). With consistency level QUORUM or ALL, it moves toward PC/EC (prioritizing consistency). This tunability allows a single Cassandra cluster to serve different consistency requirements for different parts of an application, making it a practical demonstration of the PACELC spectrum.

## Review questions

**1. Where does the ordinary latency tradeoff appear?**

Even with every replica reachable the client waits 40 ms instead of accepting the local reply at 2 ms.

**2. Does a write quorum alone ensure linearizable reads?**

No. Read rules, version ordering and the handling of concurrent writes also matter.

## Useful Links

- [Eric Brewer: CAP Twelve Years Later (2012)](https://www.infoq.com/articles/cap-twelve-years-later-how-the-rules-have-changed/)
- [Wikipedia: CAP theorem](https://en.wikipedia.org/wiki/CAP_theorem)
- [Daniel Abadi: PACELC](http://cs-www.cs.yale.edu/homes/dna/papers/abadi-pacelc.pdf)
- [Martin Kleppmann -- Designing Data-Intensive Applications (Chapter 9)](https://dataintensive.net/)
- [Aphyr: Jepsen -- Call Me Maybe (CAP in Practice)](https://aphyr.com/posts/281-jepsen-carly-rae-jepsen-and-the-perils-of-network-partitions)
