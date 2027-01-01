# System Design Tradeoffs

> **TLDR:** Every architectural decision involves tradeoffs between competing qualities, and the best engineers make these tradeoffs explicit, document them, and revisit them as requirements evolve.

## Description

- System design is fundamentally an exercise in tradeoff analysis -- there is no architecture that maximizes every desirable quality simultaneously
- Improving consistency often hurts availability; reducing latency may increase cost; adding flexibility introduces complexity
- The CAP theorem is the most famous formalization of this idea: in the presence of network partitions, a distributed system must choose between consistency and availability
- The PACELC theorem extends CAP by noting that even when there are no partitions, there is a tradeoff between latency and consistency
- These theoretical frameworks give engineers a vocabulary for reasoning about the fundamental limits of distributed systems
- Practical tradeoffs pervade every layer of system design: relational vs. document store trades query flexibility for write performance, synchronous vs. asynchronous communication trades immediate consistency for resilience
- Choosing between a monolith and microservices trades operational simplicity for independent deployability
- The concept of reversibility is a powerful lens for evaluating tradeoffs -- Jeff Bezos distinguishes "one-way doors" (expensive or impossible to reverse) from "two-way doors" (easily changed)
- One-way door decisions like choosing a primary database deserve careful analysis, while two-way door decisions like selecting a logging library should be made quickly to avoid analysis paralysis
- Documenting tradeoffs is as important as making them -- Architecture Decision Records (ADRs) capture context, options considered, the decision made, and the rationale behind it
- When requirements change or new information emerges, documented tradeoffs allow the team to revisit decisions with full context rather than relitigating from scratch

## Types / Categories

- **Consistency vs. availability** is the fundamental tension in distributed systems, formalized by the CAP theorem and extended by PACELC.
- **Latency vs. throughput** is a universal tension: batching improves throughput but increases latency, while processing items individually reduces latency at the cost of throughput.
- **Simplicity vs. flexibility** means every abstraction or plugin point adds complexity; the best architectures are as simple as possible but no simpler.
- **Read vs. write optimization** requires choosing data structures and storage patterns that favor one access pattern, since optimizing for both simultaneously is rarely possible.
- **Cost vs. performance** forces decisions about when "good enough" is the right engineering answer, because the last 10% of performance often costs 10x the budget.
- **Reversibility** distinguishes one-way doors (hard to undo, requiring careful analysis) from two-way doors (easy to change, requiring quick decisions).

## Key Concepts

- **CAP theorem** states that a distributed system can provide at most two of consistency, availability, and partition tolerance simultaneously. In practice, since network partitions are unavoidable, the real choice is between consistency and availability during a partition. Most modern systems choose availability and settle for eventual consistency.

- **Latency vs. throughput** is a fundamental tension that appears everywhere from network protocols to database queries. Batching writes improves throughput but adds latency. Caching reduces read latency but introduces consistency lag. Understanding which end of this spectrum matters more for a given use case is critical.

- **Complexity vs. simplicity** means every new component or abstraction adds cognitive and operational overhead. A system with 50 microservices has more failure modes, requires more monitoring, and demands more expertise than one with 5 well-designed services. The best architects resist unnecessary complexity.

- **Read vs. write optimization** requires choosing data structures and patterns that favor one access pattern over another. A normalized schema optimizes for write consistency but makes reads expensive. A denormalized schema does the opposite. Event sourcing optimizes for write audit trails at the cost of read complexity.

- **Cost vs. performance** forces decisions about when "good enough" is the right engineering answer. Cutting p99 latency from 500ms to 100ms might require 4x the infrastructure cost. Whether that investment is worthwhile depends on the business context, not just the engineering elegance.

- **Reversibility** considers whether a decision is a one-way door (hard to undo) or a two-way door (easy to change later). One-way doors like choosing a primary database or a serialization format deserve extensive analysis. Two-way doors like choosing a logging framework should be decided quickly to maintain velocity.

## Diagram

A decision flow that applies the reversibility lens and records the tradeoff in an ADR.

```mermaid
flowchart TD
    A["Design decision needed"] --> B{"Reversible cheaply?"}
    B -- "Yes: two-way door" --> C["Decide quickly, revisit later"]
    B -- "No: one-way door" --> D["List options and competing qualities"]
    D --> E["Weigh: consistency vs availability"]
    D --> F["Weigh: latency vs throughput"]
    D --> G["Weigh: cost vs performance"]
    E --> H["Choose and state what is sacrificed"]
    F --> H
    G --> H
    C --> I["Write ADR"]
    H --> I
    I --> J{"Requirements changed?"}
    J -- "Yes" --> A
    J -- "No" --> K["Keep decision"]
```

## Sample Code

A small simulation of the latency versus throughput tradeoff: larger batches amortize a fixed per-flush cost but make the first item in each batch wait longer.

```python
FLUSH_COST_MS = 5.0       # fixed cost per write (network round-trip, fsync)
PER_ITEM_COST_MS = 0.05   # marginal cost per item in a batch
ARRIVAL_GAP_MS = 0.5      # one item arrives every 0.5 ms (2,000 items/s)

def simulate(batch_size: int) -> tuple[float, float]:
    """Return (throughput items/s, worst-case latency ms) for a batch size."""
    flush_time = FLUSH_COST_MS + PER_ITEM_COST_MS * batch_size
    fill_time = ARRIVAL_GAP_MS * (batch_size - 1)       # first item waits for the batch to fill
    worst_latency = fill_time + flush_time
    # Service capacity if we flush back-to-back; arrivals cap the real rate
    capacity = batch_size / flush_time * 1000
    offered = 1000 / ARRIVAL_GAP_MS
    return min(capacity, offered), worst_latency

print(f"{'batch':>6} {'throughput/s':>13} {'worst latency ms':>17}")
for size in (1, 4, 16, 64, 256):
    tput, lat = simulate(size)
    print(f"{size:>6} {tput:>13,.0f} {lat:>17.1f}")
# batch=1 is capacity-limited (~200/s); big batches reach the offered load but add latency
```

## Price a staleness allowance

A product page can tolerate a stale description but checkout needs current inventory. Split the two paths before estimating how much work a cache removes.

```python
reads, checkouts = 10000, 500
for hit_rate in (0.8, 0.95):
    print(reads - int(reads * hit_rate) + checkouts)
```

```text
2500
1000
```

## Common Interview Questions

- Explain the CAP theorem and give an example of a system that prioritizes availability over consistency.
- How would you decide between a SQL and NoSQL database for a given use case? What tradeoffs are involved?
- Describe a situation where you would choose higher latency to gain better throughput.
- What is an Architecture Decision Record, and why is documenting tradeoffs important?
- How does the concept of reversibility affect how much time you spend on a design decision?

## Real-World Examples

- **Amazon DynamoDB:** DynamoDB was explicitly designed to prioritize availability and partition tolerance over strong consistency, reflecting Amazon's business requirement that the shopping cart must always be writable, even during network partitions.
- **Google Spanner:** Spanner takes the opposite approach, using TrueTime (GPS and atomic clocks) to provide globally consistent reads, accepting higher latency as the tradeoff for strong consistency across data centers.
- **Slack's migration from PHP to service-oriented architecture:** Slack documented their tradeoff between operational simplicity (monolith) and deployment independence (services), choosing to migrate incrementally only when specific scaling bottlenecks justified the added complexity.

## Review questions

**1. Why does origin traffic never reach zero?**

Every checkout still validates inventory at the authority.

**2. What happens during invalidation?**

Simultaneous misses can erase most savings briefly. Coalesce refreshes per key and test cold starts.

## Useful Links

- [Wikipedia — CAP Theorem](https://en.wikipedia.org/wiki/CAP_theorem)
- [Werner Vogels — Eventually Consistent (Amazon CTO)](https://www.allthingsdistributed.com/2008/12/eventually_consistent.html)
- [Martin Fowler — Trade-Offs in Distributed Systems](https://martinfowler.com/articles/patterns-of-distributed-systems/)
- [Jeff Bezos — One-Way and Two-Way Door Decisions](https://www.sec.gov/Archives/edgar/data/1018724/000119312516530910/d168744dex991.htm)
- [Google SRE Book — Simplicity (Chapter 9)](https://sre.google/sre-book/simplicity/)
