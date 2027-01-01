# A Key-Value Store on SQL (PostgreSQL)

> **TLDR:** Building a key-value store on PostgreSQL leverages relational ACID guarantees for NoSQL-like access patterns, using JSONB for flexible values and UPSERT for atomic writes, often eliminating the need for a dedicated key-value database.

## Description

- One of the most practical patterns in modern system design is building a key-value store on top of a relational database like PostgreSQL, using a simple two-column table (key, value) with JSONB for the value
- This approach eliminates the need for a separate database system (Redis, DynamoDB) while providing a durable, transactional key-value store with SQL query capabilities that purpose-built KV stores often lack
- The simplest implementation uses a primary key column (TEXT or UUID) and a JSONB value column, with PostgreSQL's `INSERT ... ON CONFLICT` (UPSERT) providing atomic put-or-update semantics
- UPSERT replaces the race-condition-prone read-then-write pattern in application code and, combined with ACID guarantees, provides consistency that eventually-consistent KV stores cannot match
- JSONB is the key enabler -- unlike plain JSON, it parses into a binary format supporting efficient indexing, containment queries, and partial updates
- A GIN index on a JSONB column enables fast queries into the value structure (e.g., "find all entries where `status` equals `active`"), going far beyond what most key-value stores offer where the value is an opaque blob
- TTL (time-to-live) functionality can be added with an expiration timestamp column and a background cleanup process using pg_cron or an application-level scheduler
- A partial index on non-expired rows ensures queries only scan active entries for more immediate expiration semantics
- The tradeoff compared to dedicated KV stores is performance -- Redis serves simple get/set operations in microseconds, while PostgreSQL typically responds in low milliseconds
- For most applications this latency difference is insignificant; for sub-millisecond access to millions of keys per second, a dedicated KV store is appropriate

## When to Use / When to Avoid

- **Use** when you already have PostgreSQL and the key-value workload does not require sub-millisecond latency or millions of operations per second.
- **Use** when you need ACID transactions across key-value operations and relational data in the same database.
- **Use** when you need to query into the values (e.g., find all keys where the value matches a condition), which most dedicated KV stores cannot do.
- **Avoid** when you need in-memory speed (sub-millisecond latency) for millions of operations per second -- Redis or Memcached is the right tool.
- **Avoid** when the dataset exceeds what a single PostgreSQL instance can handle and you need the auto-sharding capabilities of DynamoDB or Cassandra.

## Key Concepts

- **JSONB storage** allows storing arbitrary structured data as the value, with support for indexing, partial updates, and querying into the document. Unlike TEXT or bytea columns that store opaque blobs, JSONB values can be queried with operators like `->` (get field), `@>` (containment), and `?` (key existence), enabling rich ad-hoc queries over the value space.

- **UPSERT (INSERT ... ON CONFLICT)** provides atomic put-if-absent or put-and-replace semantics essential for key-value operations. A single `INSERT INTO kv (key, value) VALUES ($1, $2) ON CONFLICT (key) DO UPDATE SET value = $2` replaces the error-prone check-then-insert pattern. This is atomic and concurrent-safe without application-level locking.

- **GIN indexes on JSONB** enable efficient queries into the value column without scanning every row. A GIN index with the `jsonb_path_ops` operator class supports fast containment queries. For example, finding all entries where the value contains `{"status": "active"}` can use the GIN index for a fast lookup rather than a full table scan.

- **TTL (time-to-live)** can be implemented with an expiration timestamp column and periodic cleanup via a background job or pg_cron. The pattern is to add an `expires_at TIMESTAMPTZ` column, create a partial index `WHERE expires_at IS NULL OR expires_at > NOW()`, and run a periodic `DELETE FROM kv WHERE expires_at < NOW()` job. This provides Redis-like key expiration within PostgreSQL.

- **Partitioning** by key prefix or hash distributes the table across multiple physical segments for better performance at scale. PostgreSQL's native hash partitioning can split a large KV table across partitions based on the hash of the key, enabling parallel scans and more efficient vacuuming. This is especially useful when the table grows to hundreds of millions of rows.

- **Comparison with dedicated KV stores** (Redis, DynamoDB) highlights tradeoffs: PostgreSQL offers transactions and SQL queries but may have higher per-operation latency than in-memory stores. Redis offers sub-millisecond access but provides weaker durability guarantees (depending on persistence configuration) and no ability to query value contents. DynamoDB offers auto-scaling but with higher per-request cost and no SQL query flexibility.

## Diagram

A PUT is a single atomic UPSERT, a GET filters out expired rows via a partial index, and a background job purges expired keys.

```mermaid
sequenceDiagram
    participant C as Client
    participant A as App
    participant P as PostgreSQL
    participant J as pg_cron job
    C->>A: PUT session:42 with TTL 1h
    A->>P: INSERT ... ON CONFLICT DO UPDATE
    P-->>A: row written atomically
    A-->>C: 200 OK
    C->>A: GET session:42
    A->>P: SELECT value WHERE key matches and not expired
    P-->>A: JSONB value via primary key index
    A-->>C: 200 value
    J->>P: DELETE rows where expires_at is in the past
    P-->>J: rows purged
```

## Sample Code

This schema and these statements implement put, get, containment query, and TTL cleanup for a JSONB key-value table.

```sql
CREATE TABLE kv (
    key        text PRIMARY KEY,
    value      jsonb NOT NULL,
    expires_at timestamptz                  -- NULL means the key never expires
);

-- GIN with jsonb_path_ops makes @> containment queries fast
CREATE INDEX kv_value_gin ON kv USING gin (value jsonb_path_ops);

-- Partial index keeps scans over live keys small
CREATE INDEX kv_expiry ON kv (expires_at) WHERE expires_at IS NOT NULL;

-- PUT: atomic insert-or-replace, no read-then-write race
INSERT INTO kv (key, value, expires_at)
VALUES ('session:42', '{"user_id": 42, "status": "active"}', now() + interval '1 hour')
ON CONFLICT (key) DO UPDATE
SET value = EXCLUDED.value, expires_at = EXCLUDED.expires_at;

-- GET: ignore keys that have expired but have not been purged yet
SELECT value FROM kv
WHERE key = 'session:42' AND (expires_at IS NULL OR expires_at > now());

-- Query INTO values, which most KV stores cannot do
SELECT key FROM kv WHERE value @> '{"status": "active"}';

-- Partial update of a single field without rewriting the application-side document
UPDATE kv SET value = jsonb_set(value, '{status}', '"revoked"') WHERE key = 'session:42';

-- TTL cleanup, scheduled every minute with pg_cron
SELECT cron.schedule('kv-purge', '* * * * *',
    $$DELETE FROM kv WHERE expires_at < now()$$);
```

## Reject an outdated write

Two writers read revision seven. A conditional update compares the revision and increments it in the same statement. Inspect the affected row count before reporting success.

```python
import sqlite3
db = sqlite3.connect(":memory:")
db.execute("CREATE TABLE kv(k TEXT PRIMARY KEY, v TEXT, rev INT)")
db.execute("INSERT INTO kv VALUES ('x', 'old', 7)")
for value in ["red", "blue"]:
    sql = "UPDATE kv SET v=?, rev=rev+1 WHERE k='x' AND rev=7"
    print(db.execute(sql, (value,)).rowcount)
```

```text
1
0
```

## Common Interview Questions

- When would you use PostgreSQL as a key-value store instead of Redis or DynamoDB?
- How does UPSERT work in PostgreSQL, and why is it important for key-value operations?
- How would you implement TTL for a key-value store built on PostgreSQL?
- What are the performance tradeoffs between an in-memory KV store and a PostgreSQL-based KV store?
- How would you scale a PostgreSQL-based key-value store to handle billions of keys?

## Real-World Examples

- **Stripe's use of PostgreSQL:** Stripe uses PostgreSQL extensively, including for key-value-like access patterns where ACID transactions are needed alongside KV operations (e.g., storing idempotency key results in the same database as payment records).
- **Feature flag stores:** Many companies store feature flag configurations in a PostgreSQL JSONB key-value table, leveraging the ability to query flag values and join with user/account data for targeted rollouts.
- **Session storage:** Web applications commonly store sessions in PostgreSQL KV tables rather than Redis when they need session data to be durable, queryable (e.g., "find all active sessions for a user"), and part of the same transactional context as user data.

## Review questions

**1. What does zero mean?**

No row matched both conditions. The key may have disappeared or advanced.

**2. Why avoid blindly retrying with a fresh revision?**

The newer value may need merging. Reload and reapply the original intent.

## Useful Links

- [PostgreSQL Documentation — JSON Types](https://www.postgresql.org/docs/current/datatype-json.html)
- [PostgreSQL Documentation — INSERT ON CONFLICT (UPSERT)](https://www.postgresql.org/docs/current/sql-insert.html)
- [PostgreSQL Documentation — GIN Indexes](https://www.postgresql.org/docs/current/gin-intro.html)
- [Crunchy Data — Using PostgreSQL as a Key-Value Store](https://www.crunchydata.com/blog)
