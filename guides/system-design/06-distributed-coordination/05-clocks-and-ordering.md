# Clocks and Ordering

> **TLDR:** Distributed systems cannot rely on physical clocks for ordering events due to clock drift and synchronization limits, so they use logical clocks (Lamport, vector, hybrid) to establish causal and total ordering of events across nodes.

## Description

- Ordering events correctly is one of the most fundamental challenges in distributed systems -- in a single-machine program events are sequential, but in a distributed system multiple nodes execute concurrently with no shared global clock.
- Even with NTP synchronization, physical clocks are inherently imprecise, drifting due to temperature variations, oscillator imperfections, and variable network delays, making timestamps from different nodes unreliable for determining event order.
- If two nodes use local timestamps to order conflicting writes, clock skew can cause the system to silently discard the more recent write in favor of an older one -- the fundamental problem with last-writer-wins based on wall-clock timestamps.
- NTP synchronization is typically accurate only to within tens of milliseconds over the internet or single-digit milliseconds on a well-configured LAN, insufficient for correctness-critical ordering.
- Leslie Lamport's 1978 paper introduced logical clocks, which order events based on causal relationships rather than physical time: if event A causally precedes B, A's timestamp is strictly less than B's, though the converse is not true.
- Vector clocks extend Lamport clocks to fully capture the happens-before relationship by maintaining a vector of counters (one per node), enabling systems to determine whether two events are causally related or truly concurrent -- essential for conflict detection in replication.
- The downside of vector clocks is that the vector size grows linearly with the number of nodes, which can be impractical in large systems.
- Hybrid Logical Clocks (HLCs) combine the advantages of physical and logical clocks, providing causality tracking while keeping timestamps close to real time, useful for snapshot reads and time-travel queries.
- Google took a different approach with TrueTime in Spanner, using GPS receivers and atomic clocks to bound physical clock uncertainty to a few milliseconds, then waiting out this uncertainty interval before committing transactions to achieve externally consistent ordering.

## Types / Categories

- **Physical clocks**: Wall clocks synchronized via NTP, PTP, or specialized hardware (GPS, atomic clocks). They provide human-readable timestamps and approximate real-time ordering but suffer from drift and synchronization uncertainty. Suitable for approximate ordering and human-facing timestamps, but unsafe for correctness-critical ordering decisions.
- **Lamport clocks (logical)**: A single monotonically increasing counter per node that captures the happens-before partial order. Simple and lightweight but cannot distinguish between causally related and concurrent events. Useful for establishing a total order (with tie-breaking) in algorithms that need one, such as total-order broadcast.
- **Vector clocks (logical)**: A vector of counters (one per node) that fully captures the happens-before relationship. Can determine whether two events are causally related or concurrent, enabling precise conflict detection. The trade-off is size -- the vector grows with the number of nodes in the system.
- **Hybrid Logical Clocks (HLC)**: Combine a physical time component with a logical counter to provide causality tracking while keeping timestamps close to wall-clock time. They offer the best of both worlds for many practical use cases and are used in systems like CockroachDB.
- **TrueTime (bounded physical clocks)**: Google's approach using GPS and atomic clocks to provide a clock API that returns a time interval guaranteed to contain the true time. Enables linearizable ordering based on physical time by waiting out the uncertainty interval. Requires specialized hardware infrastructure.

## Key Concepts

- **Physical clocks and drift**: Every computer has a quartz oscillator that drives its local clock, but these oscillators are imperfect -- they drift at rates of roughly 10-100 parts per million (which translates to 0.86-8.6 seconds per day). NTP synchronization corrects this drift periodically, but synchronization itself is limited by variable network latency. The result is that at any given moment, two nodes' clocks may disagree by milliseconds to tens of milliseconds. This uncertainty makes it fundamentally unsafe to compare timestamps from different nodes to determine event ordering, unless the clock uncertainty is explicitly bounded and accounted for (as in Google TrueTime).

- **Lamport clocks**: Introduced by Leslie Lamport in 1978, a Lamport clock is a single integer counter maintained by each node. The rules are simple: (1) before each local event, increment the counter; (2) when sending a message, include the current counter value; (3) when receiving a message, set the counter to max(local counter, received counter) + 1. These rules guarantee that if event A happens before event B (directly or transitively through message passing), then A's timestamp is less than B's. However, the converse does not hold -- a lower timestamp does not imply a causal relationship. Lamport clocks provide a total order (with tie-breaking by node ID) that is consistent with causality.

- **Vector clocks**: A vector clock extends the Lamport clock to a vector of counters, one for each node in the system. Each node increments its own position in the vector for local events and merges vectors (taking the component-wise maximum) when receiving messages. Two events can be compared by examining their vector timestamps: if every component of A's vector is less than or equal to the corresponding component of B's vector, then A causally precedes B. If neither vector dominates the other, the events are concurrent. This ability to detect concurrency is crucial for conflict detection in distributed databases -- it tells the system when two writes may conflict and need resolution.

- **Hybrid Logical Clocks (HLC)**: HLCs address the limitation that purely logical clocks bear no relationship to physical time, which makes them unsuitable for features like time-bounded queries or TTL-based expiration. An HLC timestamp consists of a physical component (bounded by the node's NTP-synchronized clock) and a logical component (used to maintain causal ordering when the physical component alone would be insufficient, such as when multiple events occur within the same physical time granularity). HLCs guarantee that causally related events are correctly ordered while keeping timestamps within a bounded offset of real time.

- **Google TrueTime**: TrueTime is a clock API developed by Google for the Spanner database that returns a time interval [earliest, latest] guaranteed to contain the true current time. The interval width (typically 1-7 milliseconds) represents the clock uncertainty. Spanner uses TrueTime to achieve external consistency (linearizability): before committing a transaction, it waits until the uncertainty interval has passed, ensuring that the commit timestamp is definitively after any previous transaction that the client might have observed. This "commit wait" technique converts bounded clock uncertainty into a latency cost, enabling linearizable ordering using physical time across globally distributed data centers.

- **Happens-before relationship**: Defined by Lamport, the happens-before relation captures causal ordering between events in a distributed system. Event A happens before event B if: (1) A and B occur on the same node and A precedes B in local execution order, (2) A is the sending of a message and B is the receipt of that same message, or (3) there exists an event C such that A happens before C and C happens before B (transitivity). Two events that are not related by happens-before are called concurrent. The happens-before relation is a partial order -- not all pairs of events are comparable, which reflects the inherent ambiguity of a distributed system without a global clock.

## Diagram

Lamport timestamps advance on local events and jump past the sender's timestamp on receive, so causally related events always get increasing numbers.

```mermaid
sequenceDiagram
    participant A as Node A
    participant B as Node B
    participant C as Node C
    Note over A: local event, clock=1
    A->>B: "msg (ts=2)"
    Note over B: "receive: max(0,2)+1 = 3"
    Note over C: local event, clock=1 (concurrent)
    B->>C: "msg (ts=4)"
    Note over C: "receive: max(1,4)+1 = 5"
    C->>A: "msg (ts=6)"
    Note over A: "receive: max(2,6)+1 = 7"
```

## Sample Code

Lamport and vector clocks side by side, showing that vector clocks can detect concurrent events while Lamport timestamps cannot.

```python
class LamportClock:
    def __init__(self):
        self.t = 0
    def tick(self):                       # local event or send
        self.t += 1
        return self.t
    def receive(self, remote_t):          # merge rule: max, then increment
        self.t = max(self.t, remote_t) + 1
        return self.t

class VectorClock:
    def __init__(self, node, nodes):
        self.node = node
        self.v = {n: 0 for n in nodes}
    def tick(self):
        self.v[self.node] += 1
        return dict(self.v)
    def receive(self, remote):
        for n, c in remote.items():
            self.v[n] = max(self.v[n], c)
        self.v[self.node] += 1

def compare(a, b):
    le = all(a[n] <= b[n] for n in a)
    ge = all(a[n] >= b[n] for n in a)
    if le and ge: return "equal"
    if le: return "a happened-before b"
    if ge: return "b happened-before a"
    return "concurrent"                   # neither dominates: true conflict

nodes = ["A", "B"]
a, b = VectorClock("A", nodes), VectorClock("B", nodes)
ea = a.tick()                             # A writes
eb = b.tick()                             # B writes without seeing A's write
print(compare(ea, eb))                    # concurrent
b.receive(ea)
print(compare(ea, dict(b.v)))             # a happened-before b
```

## Identify concurrent revisions

Each coordinate counts observed writes from one origin. Compare vectors component by component. If each revision is ahead somewhere, neither contains all of the other’s history.

```python
def covers(a, b):
    return all(x >= y for x, y in zip(a, b))
a, b = (3, 1), (2, 2)
print(covers(a, b), covers(b, a))
print(tuple(map(max, a, b)))
```

```text
False False
(3, 2)
```

## Common Interview Questions

- **Why can't you use wall-clock timestamps to determine the order of events in a distributed system?** Discuss clock drift, NTP synchronization limits, and how even small clock skew can lead to incorrect ordering. Use the example of last-writer-wins conflict resolution producing wrong results due to clock skew.

- **What is a Lamport clock and what guarantees does it provide? What can it NOT tell you?** A Lamport clock guarantees that causally related events are correctly ordered, but it cannot distinguish between causal ordering and coincidental ordering -- a lower timestamp does not prove causation. It also cannot detect concurrent events.

- **How do vector clocks improve upon Lamport clocks? What is the trade-off?** Vector clocks can detect whether two events are causally related or truly concurrent, enabling conflict detection. The trade-off is that the vector grows with the number of nodes, which limits scalability.

- **Explain how Google TrueTime enables linearizable transactions in Spanner.** Discuss GPS and atomic clocks providing bounded uncertainty, the TrueTime API returning intervals, and the commit-wait technique that ensures transaction ordering corresponds to real-time ordering.

- **If you were building a globally distributed database without access to GPS/atomic clocks, how would you handle event ordering?** This open-ended question tests design thinking -- discuss HLCs for approximate time-respecting ordering, vector clocks for conflict detection, and the trade-offs compared to TrueTime.

## Real-World Examples

- **Google Spanner**: Uses TrueTime with GPS and atomic clocks in every data center to bound clock uncertainty to a few milliseconds. This enables globally distributed linearizable transactions -- a capability no other production database has replicated at the same scale. The commit-wait technique trades bounded latency for the guarantee that transaction ordering matches real-time ordering, making Spanner suitable for financial and other strongly-consistent workloads.

- **Amazon DynamoDB (Dynamo paper)**: The original Dynamo design used vector clocks to track causality and detect conflicting writes to the same key. When a client reads a value and the system detects concurrent versions (divergent vector clocks), both versions are returned to the client, which is responsible for merging them. This approach enabled high availability at the cost of pushing conflict resolution to the application layer. Later versions of DynamoDB simplified this by using last-writer-wins in most cases.

- **CockroachDB**: Uses Hybrid Logical Clocks (HLCs) to order transactions across its distributed nodes. HLCs allow CockroachDB to provide serializable isolation without requiring specialized clock hardware like Google's TrueTime. The trade-off is that CockroachDB must handle clock skew at the application level -- it enforces a maximum allowed clock offset between nodes and uses uncertainty intervals during reads to ensure consistency, which can occasionally require retrying transactions when clock skew is detected.

## Review questions

**1. What does the maximum vector tell us?**

It records knowledge of both histories. Reconciling the actual values still requires a merge rule.

**2. How do you represent a subsequent write?**

After joining the histories, increment the coordinate for the writer performing the new update.

## Useful Links

- [Lamport -- Time, Clocks, and the Ordering of Events in a Distributed System (1978)](https://lamport.azurewebsites.net/pubs/time-clocks.pdf)
- [Wikipedia: Vector clock](https://en.wikipedia.org/wiki/Vector_clock)
- [Google Spanner: TrueTime and External Consistency](https://research.google/pubs/pub39966/)
- [Hybrid Logical Clocks Paper (Kulkarni et al.)](https://cse.buffalo.edu/tech-reports/2014-04.pdf)
- [Martin Kleppmann -- Designing Data-Intensive Applications (Chapter 8)](https://dataintensive.net/)
