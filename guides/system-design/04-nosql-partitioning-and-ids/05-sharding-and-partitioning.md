# Sharding and Partitioning

> **TLDR:** Sharding distributes data across multiple database nodes to achieve horizontal scalability -- choosing the right partition key and strategy is the single most important decision for performance, as it determines data distribution, query efficiency, and the difficulty of future rebalancing.

## Description

- Sharding (horizontal partitioning) splits a dataset across multiple independent database instances, where each shard holds a subset of the data. This is distinct from replication, which copies the same data across multiple nodes for redundancy.
- Sharding is the primary mechanism for scaling databases beyond the capacity of a single machine -- when a single server cannot handle the storage volume, write throughput, or read load.
- The most critical decision in any sharding architecture is the partition key choice. A good partition key distributes data evenly, aligns with common query patterns (so queries route to a single shard), and has high cardinality.
- A poor partition key leads to hot partitions, cross-shard queries, or uneven data distribution.
- Two primary strategies exist: range-based partitioning (efficient range queries but can lead to hot spots from skewed access patterns) and hash-based partitioning (uniform distribution but destroys key ordering, making range queries impossible without scanning all shards).
- Cross-shard queries are the Achilles' heel of sharded architectures. When a query cannot be routed to a single shard, the system must execute on every shard and merge results (scatter-gather pattern), adding latency and negating much of the scaling benefit.
- Common strategies to minimize cross-shard queries include denormalization, co-locating related data on the same shard, and maintaining secondary lookup tables.
- Rebalancing -- redistributing data when shards are added or removed -- is one of the hardest operational challenges. Consistent hashing minimizes key movement, and managed databases like DynamoDB and CockroachDB handle it automatically.

## Types / Categories

- **Range-Based Partitioning:** Assigns contiguous key ranges to each shard. Efficient for range queries and sequential scans within a range. Prone to hot spots if key distribution is skewed. Used by HBase, Bigtable, and CockroachDB.
- **Hash-Based Partitioning:** Applies a hash function to the partition key to determine the shard. Distributes data uniformly but destroys key ordering. Used by Cassandra, DynamoDB, and Redis Cluster.
- **Directory-Based Partitioning:** Maintains a lookup table that maps each key (or key range) to a shard. Maximum flexibility -- any key can be on any shard -- but the directory is a single point of failure and a potential bottleneck. Used in some custom sharding implementations.
- **Geographic Partitioning:** Assigns data to shards based on geographic region (e.g., EU data on EU shards, US data on US shards). Reduces latency for region-local queries and helps with data residency compliance. Used by CockroachDB, Cosmos DB, and Spanner.
- **Application-Level (Logical) Sharding:** The application decides which shard to query based on business logic (e.g., tenant ID modulo number of shards). Gives full control but requires the application to handle routing, failover, and rebalancing. Common in SaaS multi-tenant architectures.

## Key Concepts

- **Horizontal vs vertical partitioning:** Horizontal partitioning (sharding) splits rows across multiple databases -- each shard has all columns but only a subset of rows. Vertical partitioning splits columns across tables -- one table holds frequently accessed columns and another holds rarely accessed columns. They are complementary strategies: you might vertically partition a wide table to separate hot and cold columns, then horizontally shard the hot table across nodes for write scalability.

- **Partition key selection:** The partition key is the single most important decision in a sharding architecture. It must balance three competing goals: even data distribution (high cardinality, no skew), query efficiency (most queries should target a single shard), and growth stability (the key space should accommodate future data without requiring resharding). Common partition keys include tenant ID (for multi-tenant SaaS), user ID (for user-centric applications), and geographic region (for location-based services).

- **Range-based vs hash-based partitioning:** Range-based partitioning preserves key ordering, enabling efficient range scans (e.g., "all orders from January to March"), but can create hot spots if certain ranges are accessed more frequently. Hash-based partitioning eliminates hot spots by distributing keys uniformly but sacrifices range query efficiency -- a range query must be sent to all shards. Some systems (like DynamoDB) use hash-based partitioning for the partition key and range-based ordering within each partition via a sort key, combining the benefits of both.

- **Cross-shard queries:** Any query that cannot be routed to a single shard requires a scatter-gather operation: the query is sent to all (or multiple) shards, each shard executes it locally, and the results are merged by a coordinator. This adds latency (bounded by the slowest shard), increases total system load, and can cause memory pressure on the coordinator during aggregation. Minimizing cross-shard queries through careful data modeling is a primary goal of sharding design.

- **Rebalancing:** When a shard becomes overloaded or when capacity is added, data must be redistributed. Rebalancing strategies include splitting a hot shard into two (range-based systems), migrating hash ranges to new nodes (consistent hashing), and live resharding with background data migration. Rebalancing is disruptive -- it consumes network bandwidth, increases latency during migration, and risks data inconsistency if not handled atomically. Automated rebalancing (as in DynamoDB and CockroachDB) is strongly preferred over manual approaches.

- **Operational overhead:** Sharding transforms a single database into a distributed system, inheriting all the complexity that entails: monitoring multiple nodes, handling node failures and recovery, managing schema changes across shards, ensuring backup consistency, and debugging cross-shard issues. Every operational task that was simple with one database becomes harder with many. This overhead is the reason sharding should be a last resort -- exhaust vertical scaling, read replicas, caching, and query optimization before introducing sharding.

- **Shard-nothing vs shared-disk:** In shared-nothing architectures (Cassandra, CockroachDB), each shard has its own storage and shares nothing with other shards. In shared-disk architectures (Aurora, AlloyDB), all nodes share a distributed storage layer. Shared-nothing scales writes better but makes rebalancing harder; shared-disk simplifies rebalancing but can create storage bottlenecks under extreme write load.

## Diagram

A router applies the partition strategy to the shard key and sends each request to exactly one shard, while a query without the key fans out to all shards.

```mermaid
flowchart TD
    Client["Client"] --> Router["Query router + shard map"]
    Router -->|"user_id = 1001: hash mod 3 = 2"| S2["Shard 2"]
    Router -->|"user_id = 1002: hash mod 3 = 0"| S0["Shard 0"]
    Router -.->|"no shard key: scatter-gather"| S0
    Router -.->|"scatter-gather"| S1["Shard 1"]
    Router -.->|"scatter-gather"| S2
    S0 --> R0["Replica 0"]
    S1 --> R1["Replica 1"]
    S2 --> R2["Replica 2"]
```

## Sample Code

This Python sketch compares hash-based and range-based shard routing and shows how a missing shard key forces scatter-gather.

```python
import bisect
import hashlib

SHARDS = ["shard-0", "shard-1", "shard-2"]

def hash_shard(key: str) -> str:
    # Stable hash (Python's built-in hash() is salted per process)
    h = int(hashlib.md5(key.encode()).hexdigest(), 16)
    return SHARDS[h % len(SHARDS)]            # even spread, but resharding moves most keys

# Range partitioning: upper bounds (exclusive) of each shard's key range
BOUNDS = [1_000_000, 2_000_000]               # shard-0 < 1M <= shard-1 < 2M <= shard-2

def range_shard(user_id: int) -> str:
    return SHARDS[bisect.bisect_right(BOUNDS, user_id)]  # keeps range scans local

def query(sql_filter: dict) -> list[str]:
    """Route to one shard if the shard key is present, otherwise scatter-gather."""
    if "user_id" in sql_filter:
        return [hash_shard(str(sql_filter["user_id"]))]
    return SHARDS                              # every shard must be queried

if __name__ == "__main__":
    print(hash_shard("1001"), range_shard(1_500_000))
    print(query({"user_id": 1001}), query({"email": "a@b.com"}))
```

## Compare partition keys with a tenant query

A tenant dashboard reads every order for one tenant. Routing by order number spreads writes but forces the dashboard to contact several shards. Compare distinct destinations for one tenant.

```python
orders = [(5, i) for i in range(8)]
print(sorted({tenant % 4 for tenant, order in orders}))
print(sorted({order % 4 for tenant, order in orders}))
```

```text
[1]
[0, 1, 2, 3]
```

## Common Interview Questions

- **How would you shard a social media application's database?** Shard by user_id for user-centric data (profiles, settings, posts authored by a user). This ensures all of a user's data lives on one shard, making profile reads and user feeds efficient. For the home timeline (which aggregates posts from many users), use a fan-out-on-write approach where each user's timeline is a pre-materialized view on their shard, updated asynchronously when followed users post.

- **What happens when a query needs data from multiple shards?** The query coordinator sends the request to all relevant shards (scatter), each shard processes it locally and returns partial results, and the coordinator merges them (gather). This is slower than a single-shard query and should be minimized through data model design. For unavoidable cross-shard queries, strategies include parallel execution, result caching, and pre-computed materialized views.

- **How do you handle database migrations in a sharded environment?** Schema changes must be applied to every shard, ideally using online schema change tools (like pt-online-schema-change for MySQL or gh-ost) that avoid locking. Deploy changes shard by shard with monitoring between each to catch issues early. Maintain backward compatibility during the rollout window when different shards may have different schema versions.

- **What is the difference between sharding and partitioning?** In strict database terminology, partitioning splits data within a single database instance (e.g., PostgreSQL table partitioning), while sharding distributes data across multiple database instances. However, in system design discussions, the terms are often used interchangeably to mean horizontal data distribution. Clarify the distinction when it matters for the specific system being designed.

- **How do you choose between range-based and hash-based sharding?** Choose range-based when your primary access pattern involves range queries (time-series data, alphabetical listings) and you can tolerate potential hot spots. Choose hash-based when you need uniform distribution and your queries primarily use exact-match lookups on the partition key. Many systems combine both: hash the partition key for distribution, then use a sort key for range ordering within each partition.

## Real-World Examples

- **Slack shards its message data by workspace (team) ID.** Each workspace's messages, channels, and metadata live on a single shard, so all operations within a workspace are single-shard queries. As workspaces grow, large workspaces can be migrated to dedicated shards. This tenant-based sharding strategy is natural for multi-tenant SaaS applications and avoids cross-shard joins for the vast majority of operations.

- **Vitess, developed by YouTube, adds sharding to MySQL.** YouTube needed horizontal scalability beyond what a single MySQL instance could provide, but wanted to keep MySQL's relational model and SQL interface. Vitess acts as a proxy that routes queries to the correct shard, handles cross-shard queries via scatter-gather, and manages online resharding. It now powers many large-scale MySQL deployments including those at Slack, GitHub, and Square.

- **Instagram shards its PostgreSQL database by user ID** using a custom sharding scheme that embeds the shard ID in the primary key (a technique inspired by Snowflake IDs). Each photo, like, and comment includes the shard number of the owning user in its ID, enabling the system to route any request to the correct shard without a lookup table. This design decision, documented in their engineering blog, demonstrates how ID generation and sharding strategy are deeply intertwined.

## Review questions

**1. When is tenant routing dangerous?**

One large tenant may exceed the throughput of a single shard.

**2. How could you split just that tenant?**

Record an explicit bucket count and route its orders across those buckets. Merge the bounded set on reads.

## Useful Links

- [MongoDB: Sharding](https://www.mongodb.com/docs/manual/sharding/)
- [Vitess: Scalable MySQL Sharding](https://vitess.io/docs/)
- [Wikipedia: Partition (database)](https://en.wikipedia.org/wiki/Partition_(database))
- [Martin Kleppmann — Designing Data-Intensive Applications (Chapter 6)](https://dataintensive.net/)
- [AWS: Database Sharding](https://aws.amazon.com/what-is/database-sharding/)
