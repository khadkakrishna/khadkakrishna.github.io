# Non-Functional Requirements

> **TLDR:** Non-functional requirements (NFRs) describe how a system should behave -- covering performance, reliability, security, and maintainability -- and they drive the most consequential architectural decisions.

## Description

- Non-functional requirements define the quality attributes of a system rather than its features -- while functional requirements answer "what does the system do?", NFRs answer "how well does it do it?"
- They include performance targets, availability guarantees, security policies, scalability expectations, and maintainability standards
- In practice, NFRs are the primary drivers of architectural decisions because they determine whether a simple monolith or a complex distributed system is needed
- The challenge with NFRs is that they are easy to state vaguely ("the system should be fast") and hard to define precisely
- Effective NFRs are quantified with measurable targets: "p99 latency under 200ms for the search endpoint" is actionable, while "low latency" is not
- The distinction between SLIs (service level indicators), SLOs (service level objectives), and SLAs (service level agreements) provides a structured way to think about and communicate NFRs
- NFRs frequently conflict with each other -- maximizing availability often increases cost, improving security can degrade performance, and achieving strong consistency limits scalability
- Recognizing these tensions and making explicit tradeoffs is a core architectural skill
- Different parts of a system often have different NFRs -- a payment processing pipeline demands strong consistency and high durability, while a notification system can tolerate eventual consistency and occasional message loss
- Applying the same NFRs uniformly across all components leads to over-engineering in some areas and under-engineering in others
- Observability is a meta-NFR that enables all others -- without logging, metrics, tracing, and alerting, you cannot know whether you are meeting your targets
- Building observability into the system from the start is far cheaper than retrofitting it after production incidents reveal gaps

## Types / Categories

- **Performance** specifies throughput (requests per second) and latency (p50, p95, p99) targets the system must meet under defined load conditions.
- **Scalability** defines how the system grows to handle increasing load, including whether it scales vertically, horizontally, or both.
- **Reliability and availability** set uptime targets (e.g., 99.9%), acceptable failure modes, and recovery time objectives (RTO/RPO).
- **Security** covers authentication, authorization, encryption at rest and in transit, and compliance requirements such as SOC 2, HIPAA, or GDPR.
- **Maintainability** addresses how easy the system is to change, deploy, monitor, and debug, including considerations like deployment frequency and change failure rate.
- **Observability** requires structured logging, metrics collection, distributed tracing, and alerting so operators can understand and diagnose system behavior.

## Key Concepts

- **Performance** specifies throughput (requests/sec) and latency (p50, p95, p99) targets the system must meet. These must be defined for specific operations under specific load conditions. A search endpoint and a write endpoint will have very different performance profiles, and both need explicit targets.

- **Scalability** defines how the system grows to handle increasing load without degradation. It encompasses both the technical strategies (horizontal vs. vertical scaling, sharding, caching) and the organizational question of how many engineers are needed to maintain the system at scale.

- **Reliability and availability** set uptime targets (e.g., 99.9%) and acceptable failure modes. The difference between 99.9% and 99.99% availability is not just 0.09% -- it is the difference between 8.7 hours and 52 minutes of downtime per year, and the architectural complexity required to achieve it increases dramatically.

- **Security** covers authentication, authorization, encryption, and compliance requirements. In system design, security is not an afterthought but a constraint that affects data flow (where sensitive data can travel), storage (encryption at rest), and communication (mTLS between services).

- **Maintainability** addresses how easy the system is to change, deploy, monitor, and debug. A system that is difficult to maintain will accumulate technical debt and slow feature delivery. Key metrics include deployment frequency, lead time for changes, and mean time to recovery (MTTR).

- **Observability** requires logging, metrics, tracing, and alerting so operators can understand system behavior. The three pillars of observability -- logs, metrics, and traces -- work together to answer the question "why is the system behaving this way?" rather than just "is it up?"

## Diagram

Non-functional requirements become enforceable when a measured SLI is compared to an SLO target, with the SLA as the external promise behind it.

```mermaid
flowchart LR
    REQ["NFR: 'must be reliable'"] --> SLI["SLI: successful requests / total requests"]
    SLI --> MON["Metrics, logs, traces"]
    MON --> CMP{"SLI meets SLO?"}
    SLO["SLO: 99.95% over 30 days"] --> CMP
    CMP -- "Yes" --> OK["Keep shipping features"]
    CMP -- "No" --> BUDGET["Error budget exhausted"]
    BUDGET --> FREEZE["Freeze releases, fix reliability"]
    SLA["SLA: 99.9% with service credits"] -. "looser than" .-> SLO
```

## Sample Code

A script that turns an availability SLO into an error budget and checks measured SLIs, including a p99 latency target.

```python
import math

def downtime_budget_minutes(slo: float, days: int = 30) -> float:
    """Minutes of allowed unavailability in the window."""
    return (1 - slo) * days * 24 * 60

def percentile(samples: list[float], p: float) -> float:
    ordered = sorted(samples)
    rank = math.ceil(p / 100 * len(ordered)) - 1   # nearest-rank method
    return ordered[max(rank, 0)]

# SLO targets (the internal objective is stricter than the SLA)
AVAILABILITY_SLO = 0.9995
P99_LATENCY_SLO_MS = 200

# Measured SLIs from the last window
total_requests, failed_requests = 4_200_000, 2_900
latencies_ms = [42, 55, 61, 70, 88, 95, 120, 140, 180, 450]

availability = 1 - failed_requests / total_requests
budget = downtime_budget_minutes(AVAILABILITY_SLO)
burned = (1 - availability) / (1 - AVAILABILITY_SLO)   # fraction of error budget used

print(f"availability SLI : {availability:.5%} (SLO {AVAILABILITY_SLO:.2%})")
print(f"30-day budget    : {budget:.1f} min, {burned:.0%} burned")
print(f"p99 latency      : {percentile(latencies_ms, 99)} ms (SLO {P99_LATENCY_SLO_MS} ms)")

if burned >= 1 or percentile(latencies_ms, 99) > P99_LATENCY_SLO_MS:
    print("SLO violated -> freeze risky releases")
```

## Check a monthly availability target

An outage and a partial degradation consume different amounts of a request-based budget. Compute failed requests over both periods before comparing with the target.

```python
periods = [(1000, 50), (99000, 20)]
total = sum(n for n, failures in periods)
bad = sum(failures for n, failures in periods)
print(1 - bad / total)
```

```text
0.9993
```

## Common Interview Questions

- How would you define the non-functional requirements for a chat application with millions of users?
- What is the difference between SLI, SLO, and SLA, and how do they relate to non-functional requirements?
- How do you handle conflicting non-functional requirements, such as wanting both high consistency and high availability?
- Why is it important to quantify non-functional requirements, and what happens when you do not?
- How does the choice of availability target (e.g., 99.9% vs. 99.99%) affect the system architecture?

## Real-World Examples

- **Google's SRE practices:** Google defines explicit SLOs for every service and uses error budgets to balance reliability against feature velocity. When a service exhausts its error budget, feature development pauses until reliability improves.
- **Amazon's latency obsession:** Amazon found that every 100ms of added latency cost 1% in sales, driving their architecture toward aggressive latency NFRs with caching, CDNs, and edge computing.
- **Netflix's chaos engineering:** Netflix uses Chaos Monkey and related tools to test their reliability NFRs by deliberately injecting failures in production, ensuring the system degrades gracefully rather than catastrophically.

## Review questions

**1. Does a 99.9% objective pass?**

Yes. The budget is 100 failures and 70 occurred.

**2. What does this hide?**

The first period lost 5% of traffic. Add a short-window alert for concentrated failures.

## Useful Links

- [Wikipedia — Non-Functional Requirement](https://en.wikipedia.org/wiki/Non-functional_requirement)
- [Google SRE Book — Service Level Objectives (Chapter 4)](https://sre.google/sre-book/service-level-objectives/)
- [ISO 25010 — Software Quality Model](https://iso25000.com/index.php/en/iso-25000-standards/iso-25010)
- [Martin Fowler — Software Architecture Guide](https://martinfowler.com/architecture/)
