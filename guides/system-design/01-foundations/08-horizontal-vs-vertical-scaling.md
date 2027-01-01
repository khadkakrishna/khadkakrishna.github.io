# Horizontal vs Vertical Scaling

> **TLDR:** Horizontal scaling adds more machines to distribute load, while vertical scaling adds more resources to a single machine; most large-scale systems use both, and understanding the tradeoffs is essential for cost-effective infrastructure decisions.

## Description

- Scaling is the ability of a system to handle increasing load by adding resources -- there are two fundamental approaches: vertical (scaling up) and horizontal (scaling out)
- The choice between them, and the point at which you transition from one to the other, is one of the most consequential infrastructure decisions an engineer makes
- Vertical scaling is the simpler path: move to a machine with more RAM and faster CPUs, with no distributed systems complexity, no data partitioning, and no coordination protocols
- Applications written for a single machine continue to work without modification, but vertical scaling has hard upper limits -- even the largest cloud instances top out at a few terabytes of RAM
- Horizontal scaling enables near-linear capacity growth by adding commodity machines -- a stateless web server fleet can double capacity by doubling instances behind a load balancer
- However, horizontal scaling introduces significant complexity: data must be partitioned, requests must be routed correctly, consistency must be maintained, and node failures must be handled gracefully
- The distinction between stateless and stateful services is critical for scaling strategy
- Stateless services (web servers, API gateways) are trivial to scale horizontally; stateful services (databases, caches) are much harder because data must be distributed and kept consistent
- A common architecture scales stateless services horizontally while scaling stateful services vertically as far as possible before introducing sharding
- Cost curves differ significantly: vertical scaling often exhibits super-linear pricing (a machine with 2x the CPU rarely costs exactly 2x)
- Horizontal scaling can leverage commodity hardware, and cloud auto-scaling enables elasticity -- automatically scaling out during traffic spikes and scaling in during lulls

## When to Use / When to Avoid

- **Use vertical scaling** when the system is simple, the team is small, and the load fits comfortably within a single machine's capacity -- it avoids distributed systems complexity entirely.
- **Use horizontal scaling** when load exceeds what a single machine can handle, when you need fault tolerance (surviving individual machine failures), or when elasticity for variable traffic is needed.
- **Avoid premature horizontal scaling** -- introducing distributed systems complexity before you need it adds operational burden without proportional benefit.
- **Avoid vertical scaling as a long-term strategy** for rapidly growing systems, since hardware limits will eventually force a costly re-architecture.
- **Use both together** when different tiers have different needs: horizontally scale stateless API servers while vertically scaling the database, at least initially.

## Key Concepts

- **Vertical scaling** is simpler (no distributed systems complexity) but has hard upper limits imposed by hardware. It is the right first move for most systems because it buys capacity without introducing coordination overhead. Many successful companies (Basecamp, Stack Overflow) run on a surprisingly small number of powerful machines.

- **Horizontal scaling** enables near-linear capacity growth but introduces challenges like data partitioning, coordination, and network overhead. The complexity is not just technical -- it also requires more sophisticated deployment, monitoring, and incident response processes. The decision to go horizontal should be driven by concrete evidence, not speculation.

- **Stateless services** are easy to scale horizontally because any instance can handle any request. Designing services to be stateless (storing session data in Redis or a database rather than in local memory) is a prerequisite for horizontal scalability. This is why "stateless" is a core microservices principle.

- **Stateful services** (databases, caches) require careful partitioning, replication, and consistency strategies to scale out. Sharding a database means choosing a shard key, handling cross-shard queries, and managing data rebalancing when shards are added. This is where most of the hard problems in scaling live.

- **Cost curves** differ: vertical scaling often has diminishing returns (2x the CPU rarely costs 2x the price), while horizontal scaling can leverage commodity hardware. Cloud reserved instances and spot instances further change the economics. A thorough cost analysis should compare the total cost of ownership, including operational overhead.

- **Elasticity** describes the ability to automatically scale out during traffic spikes and scale in during lulls to optimize cost. Auto-scaling groups in AWS, horizontal pod autoscalers in Kubernetes, and serverless platforms like Lambda all provide elasticity. This is one of the most compelling advantages of horizontal scaling in cloud environments.

## Diagram

A common hybrid topology scales the stateless web tier out behind a load balancer while the stateful database scales up with read replicas.

```mermaid
flowchart TD
    U["Users"] --> LB["Load balancer"]
    LB --> W1["Web instance 1"]
    LB --> W2["Web instance 2"]
    LB --> W3["Web instance N (auto-scaled)"]
    W1 --> S[("Session store: Redis")]
    W2 --> S
    W3 --> S
    W1 --> DB[("Primary DB: scaled up")]
    W2 --> DB
    W3 --> DB
    DB -- "replication" --> RR[("Read replica")]
    HPA["Autoscaler: CPU above 70%"] -. "adds or removes" .-> W3
```

## Sample Code

A Kubernetes HorizontalPodAutoscaler that scales a stateless deployment out on CPU and shrinks it back during lulls.

```yaml
# Stateless web tier: scale OUT. Sessions live in Redis, so any pod can serve any request.
apiVersion: autoscaling/v2
kind: HorizontalPodAutoscaler
metadata:
  name: web
spec:
  scaleTargetRef:
    apiVersion: apps/v1
    kind: Deployment
    name: web
  minReplicas: 3          # keep N+2 for fault tolerance even at low traffic
  maxReplicas: 40         # cost ceiling
  metrics:
    - type: Resource
      resource:
        name: cpu
        target:
          type: Utilization
          averageUtilization: 70
  behavior:
    scaleUp:
      stabilizationWindowSeconds: 0     # react immediately to spikes
      policies:
        - type: Percent
          value: 100                    # at most double every minute
          periodSeconds: 60
    scaleDown:
      stabilizationWindowSeconds: 300   # avoid flapping: wait 5 min before shrinking
      policies:
        - type: Pods
          value: 2
          periodSeconds: 60
# The stateful database is NOT in an HPA: scale it vertically (bigger instance) and add read replicas.
```

## Find a shared scaling limit

Each web instance handles 250 requests per second, but all instances share a database supporting 700 queries per second. Assume one database query per request and no other load.

```python
for nodes in (1, 2, 3, 6):
    print(nodes, min(250 * nodes, 700))
```

```text
1 250
2 500
3 700
6 700
```

## Common Interview Questions

- When would you choose vertical scaling over horizontal scaling, and vice versa?
- How do you scale a stateful service like a database horizontally?
- What is the difference between scaling and elasticity?
- Describe the challenges of migrating from a vertically scaled architecture to a horizontally scaled one.
- How does auto-scaling work, and what metrics would you use to trigger scaling events?

## Real-World Examples

- **Stack Overflow:** Famously runs on a small number of powerful servers (vertical scaling), handling millions of requests per day. Their engineering team deliberately chose vertical scaling to avoid distributed systems complexity, proving that many systems do not need horizontal scaling.
- **Netflix on AWS:** Netflix horizontally scales hundreds of microservices across multiple AWS regions, using auto-scaling to handle the massive evening traffic peak (when North America starts streaming) and scaling back during off-peak hours.
- **Shopify:** Uses a combination of both approaches -- vertically scaling their MySQL databases while horizontally scaling their Ruby on Rails application servers. When vertical database scaling reached its limits, they implemented a pod-based sharding architecture.

## Review questions

**1. What does the fourth server add?**

Spare web capacity for failures. The database already bounds steady throughput.

**2. What if each request needs two queries?**

The database ceiling falls to 350 requests per second before accounting for contention.

## Useful Links

- [Wikipedia — Scalability](https://en.wikipedia.org/wiki/Scalability)
- [AWS Well-Architected Framework — Performance Efficiency Pillar](https://docs.aws.amazon.com/wellarchitected/latest/performance-efficiency-pillar/welcome.html)
- [The System Design Primer — Scalability](https://github.com/donnemartin/system-design-primer#scalability)
- [Martin Fowler — Scaling Horizontally](https://martinfowler.com/articles/patterns-of-distributed-systems/)
