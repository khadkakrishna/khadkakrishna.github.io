# Relational Database Scaling

> **TLDR:** Scaling relational databases beyond a single server is one of the hardest problems in system design, with strategies ranging from read replicas and connection pooling to horizontal sharding and distributed SQL databases, each adding complexity to preserve SQL semantics.

## Description

- Relational database scaling addresses the challenge of growing a SQL database beyond a single server's capacity while preserving transactional guarantees and query capabilities
- This is one of the most difficult problems in system design because the relational model's strengths -- joins, transactions, referential integrity, and ad-hoc queries -- are inherently difficult to distribute across multiple machines
- The first and most important principle is to exhaust vertical scaling before introducing distributed complexity
- A modern cloud database instance can handle surprisingly large workloads: millions of rows, thousands of queries per second, and hundreds of concurrent connections
- Upgrading to a larger instance is dramatically simpler than introducing replication or sharding; many successful applications (Stack Overflow, Basecamp) run on a single database server or a small cluster
- Read replicas are typically the first horizontal scaling step, using PostgreSQL's streaming replication to send WAL records to standby servers that maintain near-real-time copies
- The tradeoff is replication lag: reads from replicas may return slightly stale data, which is acceptable for most applications but requires directing read-your-own-writes queries to the primary
- Connection pooling is often the most impactful scaling intervention -- PostgreSQL creates a new process per connection consuming about 10MB of RAM
- PgBouncer and PgPool multiplex thousands of application connections over a small number of database connections, dramatically reducing resource usage
- Many applications that think they need to scale the database actually need to scale their connection management
- Horizontal sharding is the most complex strategy, partitioning data across multiple database instances by a shard key (e.g., user ID, tenant ID)
- The benefits are massive (linear scalability of storage and write throughput), but the costs are equally massive: cross-shard queries require scatter-gather, cross-shard joins are impractical, multi-shard transactions need distributed coordination, and shard rebalancing is operationally complex

## Types / Categories

- **Vertical scaling** adds more CPU, RAM, and faster storage to the existing database server; simplest approach with no distributed systems complexity.
- **Read replicas** offload read traffic to standby servers using streaming replication; introduces slight replication lag.
- **Connection pooling** (PgBouncer, PgPool) multiplexes many application connections over fewer database connections; reduces per-connection resource overhead.
- **Table partitioning** splits large tables within a single database instance by range, list, or hash; improves query performance and maintenance without distributed complexity.
- **Horizontal sharding** distributes data across multiple database instances by shard key; provides linear scalability but sacrifices cross-shard query and transaction capabilities.
- **Distributed SQL** databases (CockroachDB, YugabyteDB, Citus) automate sharding and replication while attempting to preserve SQL semantics and ACID transactions.

## Key Concepts

- **Vertical scaling** (bigger hardware) is the simplest first step and should be exhausted before introducing distributed complexity. A PostgreSQL instance on a machine with 64 CPU cores, 512GB RAM, and fast NVMe drives can handle workloads that many engineers assume require sharding. The threshold for needing horizontal scaling is higher than most teams expect.

- **Read replicas** offload read traffic from the primary by streaming WAL to standby servers, at the cost of slight replication lag. Application-level routing (sending reads to replicas and writes to the primary) is required. Some ORMs and database proxies (ProxySQL, PgPool) can automate this routing. The primary must still handle all write traffic, so replicas do not help with write-bound workloads.

- **Connection pooling** (PgBouncer, PgPool) multiplexes thousands of application connections over a smaller number of database connections, reducing overhead. PgBouncer in transaction mode is the most common configuration: an application connection gets a database connection only for the duration of a transaction, then the database connection returns to the pool. This can reduce the number of database connections needed by 10-100x.

- **Horizontal sharding** partitions data across multiple database instances by a shard key, but requires careful key selection and complicates cross-shard queries and joins. The shard key must distribute data evenly and should align with the most common access patterns. If the application primarily queries by user ID, sharding by user ID keeps most queries within a single shard. Cross-shard queries (e.g., "find all orders over $100 across all users") become scatter-gather operations that are much slower.

- **Distributed SQL** databases (CockroachDB, YugabyteDB, Citus) automate sharding and replication while preserving SQL semantics and ACID transactions. Citus extends PostgreSQL with transparent sharding, allowing existing PostgreSQL applications to scale out with minimal code changes. CockroachDB and YugabyteDB provide PostgreSQL-compatible interfaces with built-in distributed transactions. The tradeoff is operational complexity, higher latency for cross-shard operations, and vendor-specific limitations.

- **Partitioning** (PostgreSQL native table partitioning by range, list, or hash) splits a large table within a single instance for better query performance and maintenance. A time-series table partitioned by month allows the planner to scan only relevant partitions for date-range queries and enables dropping entire partitions when data expires. Partitioning is a stepping stone that improves performance without the full complexity of sharding.

## Diagram

Scaling layers stack up: pooling in front, a shard router choosing a shard by key, and read replicas fed by WAL behind each primary.

```mermaid
flowchart TD
    APP["Application servers"] --> POOL["PgBouncer, transaction pooling"]
    POOL --> ROUTER{"Shard router by tenant_id"}
    ROUTER -->|"hash 0"| P0[("Shard 0 primary")]
    ROUTER -->|"hash 1"| P1[("Shard 1 primary")]
    P0 -->|"WAL stream"| R0[("Shard 0 replica")]
    P1 -->|"WAL stream"| R1[("Shard 1 replica")]
    ROUTER -.->|"reads tolerate lag"| R0
    ROUTER -.->|"reads tolerate lag"| R1
```

## Sample Code

This Python router hashes a tenant to a shard, sends writes to the primary and lag-tolerant reads to a replica, and shows a scatter-gather for cross-shard queries.

```python
import hashlib
import random

SHARDS = [
    {"primary": "pg-shard0-primary:5432", "replicas": ["pg-shard0-r1:5432", "pg-shard0-r2:5432"]},
    {"primary": "pg-shard1-primary:5432", "replicas": ["pg-shard1-r1:5432", "pg-shard1-r2:5432"]},
]

def shard_for(tenant_id: str) -> dict:
    # Stable hash (not Python's hash(), which is randomized per process)
    digest = hashlib.sha256(tenant_id.encode()).digest()
    return SHARDS[int.from_bytes(digest[:8], "big") % len(SHARDS)]

def pick_host(tenant_id: str, write: bool, read_your_writes: bool = False) -> str:
    shard = shard_for(tenant_id)
    if write or read_your_writes:
        return shard["primary"]                  # replicas may lag behind the primary
    return random.choice(shard["replicas"])

def scatter_gather(run_query, sql: str):
    # Cross-shard query: ask every shard, then merge results in the application
    rows = []
    for shard in SHARDS:
        rows.extend(run_query(random.choice(shard["replicas"]), sql))
    return rows

print(pick_host("tenant-42", write=True))
print(pick_host("tenant-42", write=False))

# Adding shards later remaps most keys with modulo hashing, so production
# systems use a lookup table or consistent hashing for the tenant-to-shard map.
```

## Check the primary after adding replicas

Replicas take eligible reads. All writes and reads that require the primary still consume its capacity. Estimate those separately before buying more replicas.

```python
reads, writes = 8000, 1200
for eligible in (0.5, 0.9):
    print(writes + reads - int(reads * eligible))
```

```text
5200
2000
```

## Common Interview Questions

- Describe the progression of scaling strategies for a PostgreSQL database, from simplest to most complex.
- When would you choose read replicas versus horizontal sharding?
- How does connection pooling improve database performance, and when is it insufficient?
- What factors would you consider when choosing a shard key for a multi-tenant application?
- Compare native PostgreSQL partitioning with external sharding solutions like Citus.

## Real-World Examples

- **Figma's database scaling:** Figma documented their journey from a single PostgreSQL instance to multiple sharded databases. They horizontally sharded by document ID, keeping all data for a single Figma file on the same shard while distributing load across shards.
- **Shopify's pod architecture:** Shopify shards their MySQL databases by shop, placing each shop's data on a specific "pod" (a set of database replicas). This allows them to scale to millions of shops while keeping per-shop queries within a single shard.
- **Citus at Microsoft:** Citus (now part of Azure) adds transparent distributed query execution to PostgreSQL. Companies like Algolia and Pex use Citus to scale PostgreSQL to petabyte-scale datasets while retaining standard SQL syntax and PostgreSQL features.

## Review questions

**1. What is the floor on primary demand?**

The 1,200 writes remain even if all reads move away. Replication itself also consumes resources.

**2. How can a client observe its own write?**

Read from the primary or wait for a replica to apply the required log position.

## Useful Links

- [PostgreSQL Documentation — Table Partitioning](https://www.postgresql.org/docs/current/ddl-partitioning.html)
- [Citus Data — Distributed PostgreSQL](https://www.citusdata.com/product)
- [PgBouncer — Lightweight Connection Pooler for PostgreSQL](https://www.pgbouncer.org/)
- [Figma Engineering — How Figma Scaled to Multiple Databases](https://www.figma.com/blog/how-figma-scaled-to-multiple-databases/)
- [Stripe — Online Migrations at Scale](https://stripe.com/blog/online-migrations)
