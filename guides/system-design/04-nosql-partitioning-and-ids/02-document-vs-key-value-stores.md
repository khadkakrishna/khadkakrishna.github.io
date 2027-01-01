# Document vs Key-Value Stores (MongoDB, Redis)

> **TLDR:** Key-value stores provide the fastest possible lookups by treating values as opaque blobs, while document stores add queryable structure within each value -- the choice depends on whether you need to query inside the data or just retrieve it by key.

## Description

- A key-value store is the simplest data model: you store a value under a unique key and retrieve it using that key, with the store treating the value as opaque. Redis, Memcached, DynamoDB, and Riak are canonical examples.
- Document stores extend the key-value model by making the value a structured document (JSON/BSON/XML) and allowing the database to understand, index, and query internal fields. MongoDB, Couchbase, and Firestore are leading examples.
- Key-value stores achieve their speed by doing less: no parsing, no indexing of internal fields, no query planning. Reads and writes are O(1) operations against a hash table or B-tree keyed by the primary key.
- Document stores trade some raw speed for query flexibility -- secondary indexes add write amplification, and query planning adds latency. Where this matters most is at extreme scale or for latency-critical paths like caching, rate limiting, or session management.
- In a key-value store, the application is entirely responsible for value format -- the database does not care if you change serialization. Document stores provide a middle ground: no enforced schema by default, but awareness of field names and types, with optional schema validation (e.g., MongoDB's schema validation).
- In practice, many systems use both types together. A common architecture uses MongoDB as the primary data store for rich querying and Redis as a caching layer for frequently accessed data.
- The decision is not "MongoDB vs Redis" but rather "which access patterns in my system need which type of store."

## Types / Categories

- **Pure Key-Value Stores (Redis, Memcached):** Data is stored in memory (or optionally persisted to disk) with access exclusively by key. Best for caching, session stores, rate limiting, and any workload where you always know the key you need.
- **Rich Key-Value Stores (DynamoDB, Riak):** Extend the key-value model with features like secondary indexes, conditional writes, and transactions, blurring the line with document stores. DynamoDB, for example, supports querying by sort key ranges within a partition.
- **JSON Document Stores (MongoDB, Couchbase):** Store documents as first-class objects with full support for secondary indexes, aggregation pipelines, text search, and geospatial queries. Best for general-purpose application data that is naturally hierarchical.
- **Cloud-Native Document Stores (Firestore, Cosmos DB):** Managed document databases that integrate tightly with cloud ecosystems, offering features like real-time listeners, automatic scaling, and multi-region replication with minimal operational overhead.

## Key Concepts

- **Data model granularity:** Key-value stores treat the value as an atomic, opaque unit -- you read or write the entire value at once. Document stores understand the internal structure of values, allowing you to read, write, and index individual fields within a document. This granularity difference is the fundamental distinction between the two models and drives most of the other differences in capability and performance.

- **Query capability:** Key-value stores support only primary-key lookups (GET by key) and, in some implementations, range scans over sorted keys. Document stores support rich queries using secondary indexes, compound indexes, text indexes, and aggregation pipelines. If your application needs to find documents matching complex criteria (e.g., "all users in a city who signed up last month"), a document store is the right choice; if it only needs to fetch a known entity by ID, a key-value store suffices.

- **Performance profile:** Key-value stores, especially in-memory ones like Redis, deliver the lowest possible latency (typically under 1 millisecond) and the highest throughput because each operation is a simple hash lookup with no query parsing overhead. Document stores add latency for query planning, index lookups, and document parsing, but modern document databases like MongoDB still deliver single-digit millisecond reads for indexed queries, which is fast enough for the vast majority of application workloads.

- **Schema evolution:** Key-value stores offload all schema management to the application -- you can change value formats at any time, but you must handle backward compatibility in your application code. Document stores provide a middle ground: they do not enforce a schema by default (allowing different documents in the same collection to have different fields), but they offer optional schema validation rules and are aware of field types for indexing and querying purposes. This awareness makes migrations easier to manage.

- **Use-case fit:** Key-value stores excel in scenarios requiring extreme speed and simplicity -- caching, session management, leaderboards, rate limiting, feature flags, and pub/sub messaging. Document stores excel when you need to store, query, and evolve complex application data -- user profiles, product catalogs, content management systems, and any domain where entities have nested or variable structures.

- **Replication and durability:** Redis traditionally prioritized speed over durability (asynchronous replication, optional persistence), though Redis with AOF persistence and Redis Cluster have improved this. MongoDB provides tunable write concern (from fire-and-forget to majority-acknowledged writes) and replica sets with automatic failover. Understanding these durability guarantees is critical for deciding which data belongs in which store.

## Diagram

The same user profile is fetched as an opaque blob from a key-value store but can be queried by inner field in a document store.

```mermaid
sequenceDiagram
    participant App as Application
    participant KV as Key-value store - Redis
    participant Doc as Document store - MongoDB
    App->>KV: GET user:42
    KV-->>App: opaque blob
    Note over App: App must deserialize and filter itself
    App->>Doc: find({"address.city": "Pune"})
    Doc->>Doc: use secondary index on address.city
    Doc-->>App: matching documents
    App->>Doc: update $set profile.plan = "pro"
    Doc-->>App: partial update acknowledged
```

## Sample Code

This Python snippet contrasts a key-value blob lookup in Redis with a field-level query and partial update in MongoDB.

```python
import json
import redis
from pymongo import MongoClient, ASCENDING

r = redis.Redis()
db = MongoClient()["shop"]

user = {"_id": 42, "name": "Asha", "address": {"city": "Pune"}, "plan": "free"}

# Key-value: value is an opaque blob, only retrievable by exact key
r.set("user:42", json.dumps(user), ex=3600)          # TTL 1 hour
cached = json.loads(r.get("user:42"))

# Document store: structure is visible to the database
db.users.insert_one(user)
db.users.create_index([("address.city", ASCENDING)])   # index inside the document

# Query by nested field without knowing the key
pune_users = list(db.users.find({"address.city": "Pune"}))

# Partial update: no read-modify-write of the whole document
db.users.update_one({"_id": 42}, {"$set": {"plan": "pro"}})
```

## Estimate the cost of embedding

A profile contains a growing event history. If the API replaces the entire document for each append, the amount transferred grows with every write. Compare with individually keyed events of equal size.

```python
event_bytes = 100
for count in (10, 100):
    print(sum(range(1, count + 1)) * event_bytes, count * event_bytes)
```

```text
5500 1000
505000 10000
```

## Common Interview Questions

- **When would you choose Redis over MongoDB, and vice versa?** Choose Redis when you need sub-millisecond latency for simple key-based lookups (caching, sessions, counters). Choose MongoDB when you need to query data by various fields, perform aggregations, or store complex documents that evolve over time. Many systems use both together.

- **Can Redis be used as a primary database?** While Redis supports persistence (RDB snapshots and AOF logs) and replication, using it as a primary database introduces risks: data set must fit in memory, durability guarantees are weaker than disk-first databases, and query capabilities are limited. Redis is best suited as a cache, queue, or secondary store rather than a system of record.

- **How does MongoDB handle schema changes compared to a relational database?** MongoDB does not require schema migrations -- you can add new fields to documents without altering existing ones. Old documents simply lack the new field. However, your application code must handle both old and new document formats, and you may need to backfill data or add schema validation rules as your model stabilizes.

- **What are the trade-offs of embedding vs referencing in MongoDB?** Embedding (nesting related data within a document) optimizes for read performance by avoiding joins but increases document size and complicates updates to shared data. Referencing (storing IDs) keeps documents smaller and avoids duplication but requires additional queries to resolve references. The choice depends on the read-to-write ratio and whether the related data is queried independently.

- **How does Redis Cluster handle data distribution?** Redis Cluster uses hash slots (16,384 total) to partition data across nodes. Each key is mapped to a hash slot using CRC16, and each node owns a subset of slots. The cluster supports automatic resharding and failover but does not support multi-key operations across different hash slots.

## Real-World Examples

- **Twitter uses Redis** extensively for its timeline caching. When a user opens Twitter, their home timeline is served from a precomputed Redis cache rather than being assembled in real time from the database. Redis's in-memory performance makes it possible to serve millions of timeline requests per second with consistent sub-millisecond latency, even during high-traffic events.

- **eBay uses MongoDB** for its product catalog and search suggestion features. Product listings have highly variable schemas -- a laptop listing has different attributes than a dress listing -- making MongoDB's flexible document model a natural fit. Secondary indexes on category, price, and seller enable rich query support for browsing and filtering.

- **Slack combines both approaches** using MySQL as the system of record for messages, Redis for caching active channel data and presence information, and a search index for message search. The caching layer in Redis handles the high read volume of active conversations, while the persistent store handles the lower-volume but durability-critical write path.

## Review questions

**1. Does every document store rewrite the entire document?**

No. This estimate assumes whole-document replacement. Measure partial updates separately.

**2. What does splitting the events cost?**

Reading a profile and history needs additional lookups and an explicit consistency policy.

## Useful Links

- [MongoDB Documentation](https://www.mongodb.com/docs/manual/)
- [Redis Documentation](https://redis.io/docs/)
- [AWS: Types of NoSQL Databases](https://aws.amazon.com/nosql/)
- [Wikipedia: Document-oriented database](https://en.wikipedia.org/wiki/Document-oriented_database)
- [Martin Fowler: NoSQL Distilled — Polyglot Persistence](https://martinfowler.com/books/nosql.html)
