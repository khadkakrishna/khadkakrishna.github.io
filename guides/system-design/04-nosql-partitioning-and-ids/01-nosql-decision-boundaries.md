# NoSQL Decision Boundaries

> **TLDR:** NoSQL databases trade relational guarantees for schema flexibility, horizontal scalability, and query-pattern-optimized data models -- choosing the right one depends on your access patterns, consistency needs, and scale requirements.

## Description

- NoSQL databases emerged as a response to the limitations of traditional relational databases when dealing with internet-scale applications. The term "NoSQL" means "Not Only SQL," acknowledging that different data problems benefit from different storage paradigms.
- Relational databases, while excellent for structured data with complex relationships and ACID transactions, impose constraints around rigid schemas, vertical scaling limits, and join-heavy query patterns that become bottlenecks at massive scale.
- The decision to adopt a NoSQL database should be driven by concrete technical requirements, not hype: key-based lookups over ad-hoc queries, frequently changing data models, horizontal write scaling, or sub-millisecond latency for simple reads.
- These questions form the "decision boundary" -- the line separating use cases where NoSQL provides genuine advantages from those where a relational database remains the better choice.
- Understanding decision boundaries also means understanding the trade-offs encoded in the CAP theorem and its practical extension, the PACELC theorem. You must choose between consistency and availability during network partitions, and trade off between latency and consistency during normal operations.
- DynamoDB offers eventual consistency by default for lower latency but provides strongly consistent reads at a higher cost. Cassandra lets you tune consistency per query. These directly impact how your application behaves under failure conditions.
- A common anti-pattern is choosing NoSQL to avoid data modeling. In reality, NoSQL requires more upfront data modeling because you must design your schema around your query patterns rather than the data's inherent structure.
- Denormalization, data duplication, and pre-computed aggregates are the norm, not the exception. If you model NoSQL data the way you would model a relational schema, you will end up with poor performance and an unmanageable system.
- Many modern architectures adopt polyglot persistence -- using multiple database technologies where each serves the access patterns it handles best.
- The decision boundary is not a one-time, all-or-nothing choice but rather a per-use-case evaluation within a larger architecture.

## Types / Categories

- **Key-Value Stores (Redis, DynamoDB, Riak):** Simplest model -- data is stored and retrieved by a unique key. Best for caching, session management, and any workload dominated by primary-key lookups with minimal query flexibility.
- **Document Stores (MongoDB, Couchbase, Firestore):** Store semi-structured data as JSON/BSON documents. Support secondary indexes and rich queries within documents. Best when your data is naturally hierarchical and schemas vary across records.
- **Wide-Column Stores (Cassandra, HBase, Bigtable):** Organize data into rows and dynamic column families. Optimized for write-heavy, time-series, and analytics workloads. Excel at sequential range scans over massive datasets.
- **Graph Databases (Neo4j, Neptune, JanusGraph):** Model data as nodes and edges with properties. Best when relationships between entities are the primary query target -- social networks, fraud detection, knowledge graphs.
- **Search Engines (Elasticsearch, Solr):** Inverted-index-based stores optimized for full-text search, filtering, and aggregation. Often used alongside a primary database as a secondary index.
- **Time-Series Databases (InfluxDB, TimescaleDB, QuestDB):** Specialized for append-heavy, timestamp-indexed data with built-in downsampling and retention policies. Ideal for metrics, IoT, and monitoring.

## Key Concepts

- **Schema flexibility:** NoSQL databases generally do not enforce a fixed schema at the storage layer, allowing different records to have different fields. This is powerful for rapidly evolving applications where the data model changes frequently, but it shifts the burden of schema enforcement to the application layer, which can lead to data quality issues if not carefully managed.

- **Query pattern alignment:** Unlike relational databases where you model data first and query it however you need, NoSQL databases require you to design your data model around your known query patterns. This means you must understand your access patterns upfront -- if you need to query data in a way your model does not support, you may need to maintain a separate materialized view or duplicate the data in a different structure.

- **Consistency trade-offs:** Most distributed NoSQL databases offer tunable consistency, ranging from strong consistency (every read sees the latest write) to eventual consistency (reads may return stale data temporarily). Choosing the right consistency level is critical -- financial transactions typically need strong consistency, while social media feeds can tolerate eventual consistency in exchange for lower latency and higher availability.

- **Horizontal scalability:** NoSQL databases are designed to scale out by adding more nodes to a cluster rather than scaling up a single machine. Data is automatically partitioned (sharded) across nodes, and the system handles replication and failover. This architecture enables handling millions of operations per second, but it introduces complexity around partition management, rebalancing, and cross-partition queries.

- **Denormalization as a norm:** In relational databases, normalization eliminates data redundancy through foreign keys and joins. NoSQL databases typically lack efficient join operations, so data is intentionally duplicated across documents, rows, or tables to serve different query patterns. This trades storage cost and write complexity (updating duplicated data) for dramatically faster reads.

- **Transaction boundaries:** While some NoSQL databases now support multi-document or multi-row transactions (MongoDB 4.0+, DynamoDB transactions, Cassandra LWT), these are typically more limited and expensive than relational transactions. Designing around single-document or single-partition atomicity is a fundamental NoSQL skill -- it forces you to think carefully about what constitutes an atomic unit of work in your domain.

- **Operational maturity and ecosystem:** Choosing a NoSQL database also means evaluating its operational tooling, monitoring capabilities, backup and restore procedures, community support, and managed service availability. A database that is technically ideal but operationally painful to run can quickly become a liability.

## Diagram

This decision flow maps access-pattern requirements to the NoSQL family (or a relational database) that best fits them.

```mermaid
flowchart TD
    A["Start: analyze access patterns"] --> B{"Need multi-row ACID<br/>transactions and ad-hoc joins?"}
    B -->|Yes| R["Relational DB (PostgreSQL, MySQL)"]
    B -->|No| C{"Relationships are the<br/>primary query?"}
    C -->|Yes| G["Graph DB (Neo4j)"]
    C -->|No| D{"Analytical scans over<br/>few columns?"}
    D -->|Yes| CO["Columnar store (ClickHouse, Redshift)"]
    D -->|No| E{"Massive write throughput,<br/>known partition key?"}
    E -->|Yes| W["Wide-column (Cassandra, DynamoDB)"]
    E -->|No| F{"Query inside<br/>nested values?"}
    F -->|Yes| DOC["Document store (MongoDB)"]
    F -->|No| KV["Key-value store (Redis)"]
```

## Sample Code

This small Python helper encodes the decision boundary as an explicit, testable rule set over workload requirements.

```python
from dataclasses import dataclass

@dataclass
class Workload:
    needs_multi_row_acid: bool = False
    needs_adhoc_joins: bool = False
    relationship_traversal: bool = False   # friends-of-friends, shortest path
    analytical_scans: bool = False         # aggregate few columns over many rows
    writes_per_sec: int = 0
    known_partition_key: bool = True
    queries_inside_values: bool = False

def recommend(w: Workload) -> str:
    # Relational guarantees win first: NoSQL rarely gives cheap joins/ACID
    if w.needs_multi_row_acid or w.needs_adhoc_joins:
        return "relational (PostgreSQL)"
    if w.relationship_traversal:
        return "graph (Neo4j)"
    if w.analytical_scans:
        return "columnar (ClickHouse / Redshift)"
    # Wide-column needs a well-known partition key and shines at high write rates
    if w.writes_per_sec > 50_000 and w.known_partition_key:
        return "wide-column (Cassandra / DynamoDB)"
    if w.queries_inside_values:
        return "document (MongoDB)"
    return "key-value (Redis / DynamoDB)"

if __name__ == "__main__":
    print(recommend(Workload(writes_per_sec=200_000)))          # wide-column
    print(recommend(Workload(queries_inside_values=True)))      # document
    print(recommend(Workload(needs_multi_row_acid=True)))       # relational
```

## Count cross-record invariants

A key-value store can update one account atomically. A transfer changes two accounts, and interruption after one update violates conservation. Choose a transaction boundary before estimating lookup throughput.

```python
balance = {"A": 80, "B": 20}
before = sum(balance.values())
balance["A"] -= 30
print(sum(balance.values()) == before)
balance["B"] += 30
print(sum(balance.values()) == before)
```

```text
False
True
```

## Common Interview Questions

- **When would you choose a NoSQL database over a relational one?** Focus on access patterns (key-based lookups, hierarchical data), scale requirements (horizontal write scaling), schema flexibility needs, and latency requirements. Emphasize that it is not about NoSQL being "better" but about matching the tool to the problem.

- **How does the CAP theorem influence your database choice?** Explain that in a distributed system, during a network partition you must choose between consistency and availability. Discuss how different NoSQL databases make different default choices (CP vs AP) and how some allow per-query tuning.

- **What are the downsides of using NoSQL?** Discuss loss of ad-hoc query flexibility, complexity of managing denormalized data, weaker transaction support, the need for upfront query-pattern modeling, and potential for data inconsistency in eventually consistent systems.

- **How do you handle relationships in a NoSQL database?** Explain embedding (nesting related data within a document), referencing (storing IDs and resolving them in application code), and denormalization (duplicating data). Discuss the trade-offs of each approach in terms of read performance, write complexity, and data consistency.

- **What is polyglot persistence and when would you use it?** Describe using multiple database technologies within a single system, each optimized for specific access patterns. Give examples like using Redis for caching, PostgreSQL for transactions, and Elasticsearch for search within the same application.

## Real-World Examples

- **Netflix uses Cassandra** for its streaming metadata, viewing history, and bookmarking systems. Cassandra's ability to handle massive write throughput across globally distributed data centers, with tunable consistency per query, makes it ideal for Netflix's scale (tens of millions of concurrent users) where availability and partition tolerance are prioritized over strong consistency.

- **Airbnb adopted a polyglot persistence architecture** using MySQL for core booking transactions (where ACID guarantees are essential), Elasticsearch for search and discovery (where full-text search and faceted filtering are needed), and Redis for session caching and real-time pricing (where sub-millisecond latency is critical). Each database serves the access pattern it handles best.

- **Uber migrated from PostgreSQL to a custom datastore built on top of MySQL** (called Schemaless, and later Docstore) because their relational model could not keep up with the write volume and schema change frequency demanded by their rapidly growing ride-matching and trip-tracking systems. The migration was driven by concrete scalability and operational pain points, not by abstract preference.

## Review questions

**1. What capability would simplify this transfer?**

A transaction covering both balances and a unique transfer receipt.

**2. When would a single-key store fit?**

Independent preferences read and replaced as a unit need no cross-account coordination.

## Useful Links

- [MongoDB: NoSQL vs SQL Databases](https://www.mongodb.com/nosql-explained/nosql-vs-sql)
- [AWS: What Is NoSQL?](https://aws.amazon.com/nosql/)
- [Martin Kleppmann — Designing Data-Intensive Applications (Chapter 2)](https://dataintensive.net/)
- [Google Cloud: Choosing a Database](https://cloud.google.com/blog/topics/developers-practitioners/your-google-cloud-database-options-explained)
- [Wikipedia: NoSQL](https://en.wikipedia.org/wiki/NoSQL)
