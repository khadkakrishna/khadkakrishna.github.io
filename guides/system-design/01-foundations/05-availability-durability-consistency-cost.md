# Availability, Durability, Consistency, Cost

> **TLDR:** These four pillars -- availability, durability, consistency, and cost -- form the core quality attributes of any distributed system, and balancing them is the central challenge of system design.

## Description

- Every distributed system must make deliberate choices about availability (can users reach the system?), durability (is stored data safe from loss?), consistency (do reads reflect the latest writes?), and cost (can the organization afford the infrastructure?)
- These four attributes are deeply interrelated, and improving one often comes at the expense of another
- Availability is typically expressed as "nines" -- 99.9% (three nines) allows about 8.7 hours of downtime per year, while 99.99% (four nines) allows only about 52 minutes
- Each additional nine requires exponentially more engineering effort: redundant infrastructure, automated failover, multi-region deployment, and sophisticated health checking
- The decision of how many nines to target should be driven by business impact analysis, not engineering pride
- Durability guarantees that once data is acknowledged as written, it will not be lost -- achieved through replication, write-ahead logging, and regular backups
- Durability failures are among the most catastrophic events in production systems because lost data often cannot be reconstructed
- Cloud storage services like S3 offer "eleven nines" of durability (99.999999999%), meaning the expected loss of one object per 10 million years
- Consistency models range from strong (linearizable, where every read sees the most recent write) to eventual (where reads may return stale data for a bounded period)
- Strong consistency simplifies application logic but limits performance and availability, especially across geographic regions
- Eventual consistency enables higher performance and availability but pushes complexity into the application layer, which must handle stale reads, conflicts, and convergence
- Cost is the often-overlooked fourth pillar -- every improvement in availability, durability, or consistency costs money in compute, storage, network bandwidth, and engineering time
- A well-designed system achieves the right level of each attribute for the business need rather than maximizing all of them
- FinOps practices -- tagging resources, setting budgets, monitoring spend -- make cost a visible and actionable design constraint

## Types / Categories

- **Strong consistency** ensures every read returns the most recent write; used in banking, inventory management, and any system where stale reads cause correctness issues.
- **Eventual consistency** allows reads to return stale data temporarily, converging over time; used in social media feeds, DNS, and caching systems.
- **Causal consistency** guarantees that causally related operations are seen in order, while concurrent operations may be seen in any order; a middle ground between strong and eventual.
- **Read-your-writes consistency** ensures that a user always sees their own writes immediately, even if other users see stale data.
- **Session consistency** guarantees consistency within a single user session, allowing stale reads across different sessions.

## Key Concepts

- **Availability** is typically expressed as "nines" (e.g., 99.99% = 52 minutes of downtime per year) and is improved through redundancy and failover. Achieving high availability requires eliminating single points of failure, which means redundant servers, load balancers, databases, and even network paths. The cost and complexity grow super-linearly with each additional nine.

- **Durability** guarantees that once data is acknowledged as written, it will not be lost, even in the event of hardware failures. Durability is achieved through replication across independent failure domains (different racks, zones, or regions), write-ahead logging, and regular backups. Testing durability by simulating failures is just as important as the mechanisms themselves.

- **Consistency models** range from strong (linearizable) to eventual, each with different latency and complexity tradeoffs. Strong consistency requires coordination between replicas (often via consensus protocols like Raft or Paxos), which adds latency. Eventual consistency avoids this coordination cost but requires the application to handle temporary inconsistencies.

- **Cost modeling** accounts for compute, storage, network, and operational overhead to keep the system within budget. Cross-region replication for availability, multi-copy storage for durability, and synchronous replication for consistency all add to the bill. Engineers must understand the cost implications of their architectural choices.

- **Replication** improves availability and durability but introduces consistency challenges and increases cost. Synchronous replication provides strong consistency but adds latency and creates availability risk (if a replica is slow, writes block). Asynchronous replication preserves performance but allows temporary inconsistency.

- **SLA vs. SLO vs. SLI** distinguishes between the contractual promise (SLA), the internal target (SLO), and the measured indicator (SLI). SLIs are the raw metrics (e.g., request success rate). SLOs are the targets for those metrics (e.g., 99.95% success rate). SLAs are the business agreements with consequences for missing them (e.g., service credits if uptime drops below 99.9%).

## Diagram

Synchronous replication buys durability and consistency by delaying the acknowledgment, while asynchronous replication acknowledges first and accepts a window of loss and stale reads.

```mermaid
sequenceDiagram
    participant C as Client
    participant P as Primary
    participant R1 as Replica (zone B)
    participant R2 as Replica (zone C)
    Note over C,R2: Synchronous mode
    C->>P: write(x=1)
    P->>R1: replicate(x=1)
    R1-->>P: ack
    P-->>C: committed (durable in 2 zones)
    Note over C,R2: Asynchronous mode
    C->>P: write(x=2)
    P-->>C: committed (fast, durable on 1 node)
    P--)R2: replicate(x=2) in background
    C->>R2: read(x)
    R2-->>C: stale value x=1
```

## Sample Code

A script that computes availability downtime per nine, the combined availability of serial and redundant components, and the storage cost multiplier of replication.

```python
MIN_PER_YEAR = 365 * 24 * 60

def downtime_minutes(availability: float) -> float:
    return (1 - availability) * MIN_PER_YEAR

def serial(*avail: float) -> float:
    """All components must be up (e.g. LB -> app -> DB)."""
    result = 1.0
    for a in avail:
        result *= a
    return result

def parallel(*avail: float) -> float:
    """Service is up if at least one redundant copy is up."""
    failure = 1.0
    for a in avail:
        failure *= (1 - a)
    return 1 - failure

for nines in (0.99, 0.999, 0.9999, 0.99999):
    print(f"{nines:.3%} -> {downtime_minutes(nines):9.1f} min/year")

# Three 99.9% tiers in series are worse than any single tier
single_az = serial(0.999, 0.999, 0.999)
# Run two independent zones per tier to claw availability back
two_az = serial(*(parallel(0.999, 0.999) for _ in range(3)))
print(f"single AZ: {single_az:.4%}   two AZs: {two_az:.6%}")

# Cost side: replication factor multiplies storage spend
raw_tb, price_per_tb_month = 50, 23.0
for replicas in (1, 3):
    print(f"{replicas} copies -> ${raw_tb * replicas * price_per_tb_month:,.0f}/month")
```

## Trace an acknowledged write through failure

A replica has version five while the leader has acknowledged six. Serving five during failover restores reads but violates read-your-writes for this client. Whether six survives depends on recoverable copies.

```python
versions = {"leader": 6, "replica": 5}
required = 6
print([host for host, v in versions.items() if v >= required])
```

```text
['leader']
```

## Common Interview Questions

- Explain the difference between availability and durability with a concrete example.
- How do you choose between strong consistency and eventual consistency for a given use case?
- What is the relationship between replication and each of the four pillars?
- How would you design a system that needs 99.99% availability? What architectural choices does that require?
- How does cost factor into your design decisions when choosing between consistency models?

## Real-World Examples

- **Amazon S3:** Offers 99.999999999% (eleven nines) durability by replicating objects across multiple facilities, combined with 99.99% availability in the standard storage class. This combination makes S3 the backbone of data storage for millions of applications.
- **Google Spanner:** Achieves strong consistency across global data centers using TrueTime (synchronized clocks), accepting the cost of higher latency and the infrastructure investment in GPS receivers and atomic clocks at every data center.
- **Netflix's approach to availability:** Netflix deploys across multiple AWS regions and uses active-active failover, accepting eventual consistency for user viewing history and recommendations to maintain availability even during regional outages.

## Review questions

**1. Does a stale replica prove data loss?**

No. The leader log might still be recoverable. Verify durable records independently.

**2. What does waiting for replication cost?**

An extra acknowledgment adds latency and can block writes if the required replica is unreachable.

## Useful Links

- [Google SRE Book — Service Level Objectives (Chapter 4)](https://sre.google/sre-book/service-level-objectives/)
- [Wikipedia — PACELC Theorem](https://en.wikipedia.org/wiki/PACELC_theorem)
- [AWS Well-Architected Framework — Reliability Pillar](https://docs.aws.amazon.com/wellarchitected/latest/reliability-pillar/welcome.html)
- [Werner Vogels — Eventually Consistent](https://www.allthingsdistributed.com/2008/12/eventually_consistent.html)
- [Jepsen — Consistency Models](https://jepsen.io/consistency)
