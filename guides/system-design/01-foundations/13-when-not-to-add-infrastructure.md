# When Not to Add Infrastructure

> **TLDR:** Every new infrastructure component adds operational overhead and failure modes, so before reaching for a new tool, engineers should exhaust simpler alternatives like query optimization, algorithm improvements, and code restructuring.

## Description

- In system design, there is a strong bias toward adding infrastructure to solve problems: a cache for slow reads, a queue for async processing, a new database for a different access pattern
- While these solutions are sometimes necessary, each new component introduces operational overhead, failure modes, and cognitive load that persist long after the initial problem is solved
- Knowing when not to add infrastructure is as important as knowing what to add
- Every piece of infrastructure needs monitoring, alerting, patching, backup, capacity planning, and on-call coverage
- A Redis cache is not just a cache -- it can run out of memory, lose data on restart, experience network partitions, and require version upgrades; a Kafka cluster needs broker management, partition rebalancing, and storage management
- The marginal cost of adding the Nth component is not just the infrastructure itself but the increased surface area for failures and increased cognitive load on the team
- The "boring technology" philosophy advocates using a small number of well-understood tools rather than adopting new technologies for marginal gains
- Each team has a finite "innovation budget," and spending it on infrastructure means less budget for product innovation
- A PostgreSQL database the team knows deeply is often a better choice than a purpose-built database no one has operated before, even if theoretically more efficient
- Before adding infrastructure, engineers should systematically consider alternatives: slow queries may be fixed with indexing, high memory usage might be a leak rather than a caching need, and processing bottlenecks may yield to algorithm improvements
- These solutions are less glamorous but often more effective and far cheaper to maintain
- The concept of a "complexity budget" treats architectural complexity as a finite resource -- each new component must justify its ongoing maintenance cost
- YAGNI (You Aren't Gonna Need It) captures this idea: build for today's demonstrated requirements, not speculative future needs

## When to Use / When to Avoid

- **Add infrastructure** when you have exhausted simpler alternatives and have concrete evidence (metrics, load tests, incident postmortems) that the current system cannot meet its requirements.
- **Add infrastructure** when the operational maturity of the team can absorb the new component -- monitoring, alerting, runbooks, and on-call coverage are in place.
- **Avoid adding infrastructure** to solve problems that can be addressed by optimizing existing code, queries, or configurations.
- **Avoid adding infrastructure** based on speculative future requirements; solve today's problems and revisit when the need is concrete.
- **Avoid adding infrastructure** when the team does not have experience operating the new technology; the learning curve is a hidden cost.

## Key Concepts

- **Operational overhead** means every new piece of infrastructure needs monitoring, alerting, patching, backup, and on-call coverage. A team that adds a Redis cluster must now understand Redis failover, memory management, persistence configurations, and version upgrade procedures. This overhead is permanent and compounds with each new component.

- **Premature optimization** adds complexity to solve problems that may never materialize at current or projected scale. Adding a cache before profiling the database, adding a queue before measuring throughput, or adding a CDN before testing with real traffic are all examples. Premature optimization wastes engineering time and adds maintenance burden for no proven benefit.

- **Boring technology** philosophy advocates using a small number of well-understood tools rather than adopting new ones for marginal gains. The team's collective expertise with a technology determines how quickly they can debug issues, tune performance, and handle incidents. A well-operated PostgreSQL instance often outperforms a poorly operated specialized database.

- **YAGNI (You Aren't Gonna Need It)** reminds engineers to build for today's requirements, not speculative future needs. Adding a message queue "because we might need it for async processing later" creates immediate operational overhead for hypothetical future benefit. When the need becomes concrete, the queue can be added with full understanding of the requirements.

- **Complexity budget** treats architectural complexity as a finite resource that should be spent only where it delivers clear value. Every technology choice has an ongoing maintenance cost. A system with PostgreSQL, Redis, Kafka, Elasticsearch, and MongoDB requires expertise in five different data systems. Each one must justify its presence against the alternative of doing more with fewer tools.

- **Blast radius** grows with each new component: more things that can fail, more things that need to be understood during incidents. When a system has 20 components, an outage investigation must consider interactions between all of them. Reducing the component count reduces the investigation space and makes incidents faster to resolve.

## Diagram

A decision tree that forces simpler fixes to be exhausted, with evidence, before a new component is introduced.

```mermaid
flowchart TD
    P["Problem: slow reads or backlog"] --> M{"Measured with metrics or profiling?"}
    M -- "No" --> MEAS["Measure first"]
    MEAS --> M
    M -- "Yes" --> Q1{"Fixable with an index or query rewrite?"}
    Q1 -- "Yes" --> FIX1["Optimize the query"]
    Q1 -- "No" --> Q2{"Fixable in code or algorithm?"}
    Q2 -- "Yes" --> FIX2["Refactor the code"]
    Q2 -- "No" --> Q3{"Existing tool can do it?"}
    Q3 -- "Yes" --> FIX3["Reuse existing database or process"]
    Q3 -- "No" --> Q4{"Team can operate the new component?"}
    Q4 -- "No" --> FIX4["Build operational skills first"]
    Q4 -- "Yes" --> NEW["Add infrastructure and record the cost in the complexity budget"]
```

## Sample Code

PostgreSQL examples of doing more with the database you already run: fix a slow query with an index, and use the database itself as a job queue instead of adding a broker.

```sql
-- 1. Before adding a cache: look at the plan.
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM orders WHERE customer_id = 42 ORDER BY created_at DESC LIMIT 20;
-- "Seq Scan on orders ... 480 ms" means a missing index, not a missing cache

CREATE INDEX CONCURRENTLY idx_orders_customer_created
    ON orders (customer_id, created_at DESC);   -- same query now an index scan, ~1 ms

-- 2. Before adding a message broker: a jobs table covers moderate volumes.
CREATE TABLE jobs (
    id         BIGSERIAL PRIMARY KEY,
    payload    JSONB NOT NULL,
    status     TEXT NOT NULL DEFAULT 'queued',
    run_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    attempts   INT NOT NULL DEFAULT 0
);
CREATE INDEX idx_jobs_ready ON jobs (run_at) WHERE status = 'queued';

-- Workers claim jobs safely; SKIP LOCKED lets many workers pull without blocking each other
WITH next_job AS (
    SELECT id FROM jobs
    WHERE status = 'queued' AND run_at <= now()
    ORDER BY run_at
    LIMIT 1
    FOR UPDATE SKIP LOCKED
)
UPDATE jobs SET status = 'running', attempts = attempts + 1
FROM next_job WHERE jobs.id = next_job.id
RETURNING jobs.id, jobs.payload;
-- Revisit when measured throughput or fan-out outgrows this, not before
```

## Check whether an index is enough

The team proposes a cache for a slow lookup. Compare peak demand against measured sustainable throughput before and after indexing. Reserve 30% of total capacity for variation.

```python
demand = 600
for capacity in (650, 1000):
    print(demand <= 0.7 * capacity)
```

```text
False
True
```

## Common Interview Questions

- How do you decide whether to add a caching layer or optimize the existing database queries?
- What does the "boring technology" principle mean, and how does it apply to system design decisions?
- Describe a situation where adding infrastructure made a system less reliable rather than more reliable.
- How do you evaluate the total cost of ownership of a new infrastructure component?
- What is the complexity budget concept, and how does it influence architectural decisions?

## Real-World Examples

- **Stack Overflow's minimalist architecture:** Stack Overflow serves millions of requests per day with a remarkably simple architecture: a few SQL Server instances, Redis for caching, and Elasticsearch for search. Their team explicitly resists adding new infrastructure components, preferring to optimize what they have.
- **Basecamp (37signals):** Basecamp built a multi-million-user product on a single Rails monolith with PostgreSQL, deliberately avoiding microservices and complex infrastructure. They attribute their small team's productivity to this simplicity.
- **Segment's return to simplicity:** After decomposing into microservices and adding numerous infrastructure components, Segment found the operational burden unsustainable and consolidated back to a simpler architecture, improving both reliability and development velocity.

## Review questions

**1. Why does the first system fail this test?**

It can serve the peak but misses the required reserve. The indexed version has room for 700 under the policy.

**2. When should caching return to the discussion?**

When measured repeat reads dominate origin load and the product can tolerate a defined freshness window.

## Useful Links

- [Dan McKinley — Choose Boring Technology](https://mcfunley.com/choose-boring-technology)
- [Martin Fowler — YAGNI](https://martinfowler.com/bliki/Yagni.html)
- [Google SRE Book — Simplicity (Chapter 9)](https://sre.google/sre-book/simplicity/)
- [Charity Majors — Observability and the Glorious Future](https://charity.wtf/2020/03/03/observability-is-a-many-splendored-thing/)
- [Sandy Metz — The Wrong Abstraction](https://sandimetz.com/blog/2016/1/20/the-wrong-abstraction)
