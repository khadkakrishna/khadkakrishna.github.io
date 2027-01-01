# Database Indexing (PostgreSQL)

> **TLDR:** Database indexes are auxiliary data structures that dramatically speed up data retrieval at the cost of additional storage and write overhead, and PostgreSQL's rich set of index types (B-tree, GIN, GiST, BRIN) can be matched to specific query patterns for optimal performance.

## Description

- Database indexing is one of the most impactful tools for improving query performance
- Without indexes, every query must scan the entire table (a sequential scan); with the right index, the database can jump directly to relevant rows in logarithmic time, turning seconds-long queries into milliseconds
- An index is conceptually similar to the index at the back of a textbook -- it maps column values to the physical locations of the rows containing those values
- The most common index type, B-tree, maintains these mappings in a balanced tree structure that supports both equality lookups and range queries in O(log N) time
- Composite indexes (multi-column indexes) are essential for queries that filter on multiple columns, and the column order matters due to the "leftmost prefix" rule
- An index on (country, city) efficiently supports queries filtering by country alone or by both country and city, but not by city alone
- Understanding this rule prevents redundant indexes and helps engineers design indexes that serve multiple query patterns efficiently
- Covering indexes (using the INCLUDE clause) include all columns needed to satisfy a query, allowing the database to return results directly from the index without accessing the table heap (an "index-only scan")
- This eliminates the random I/O of fetching rows from the heap, which can be the dominant cost for queries on large tables
- Every INSERT, UPDATE, and DELETE must maintain all indexes on the table, which slows write operations and each index consumes disk space
- Unused indexes waste both write performance and storage; regular monitoring via `pg_stat_user_indexes` and dropping unused indexes is an important maintenance practice
- The art of indexing is building the minimum set of indexes that satisfies the query workload without over-burdening writes

## Types / Categories

- **B-tree indexes** are the default, supporting equality and range queries on ordered data; suitable for most workloads.
- **Hash indexes** support only equality lookups but can be faster than B-tree for exact-match queries; less commonly used.
- **GIN (Generalized Inverted Index)** indexes support queries on composite types like JSONB, arrays, and full-text search vectors.
- **GiST (Generalized Search Tree)** indexes support geometric data, range types, and full-text search with ranking.
- **SP-GiST (Space-Partitioned GiST)** indexes support non-balanced data structures for hierarchical or space-partitioned data.
- **BRIN (Block Range Index)** indexes are extremely compact, storing summary information per block range; ideal for naturally ordered data like timestamps in append-only tables.

## Key Concepts

- **B-tree indexes** are the default in PostgreSQL and support equality and range queries efficiently on ordered data. They are the right choice for the vast majority of indexing needs: filtering by ID, querying date ranges, sorting by any column, and enforcing unique constraints. B-tree indexes also support the `IS NULL` predicate and `ORDER BY` elimination.

- **Composite indexes** cover multiple columns and are useful when queries filter or sort on several columns together; column order matters. An index on (a, b, c) can serve queries filtering on (a), (a, b), or (a, b, c), but not (b) or (c) alone. Choosing the right column order requires analyzing the most common query patterns and placing the highest-selectivity columns first.

- **Covering indexes** (INCLUDE clause) store additional columns in the index to enable index-only scans without hitting the table heap. For a query like `SELECT name, email FROM users WHERE id = $1`, an index on `id` INCLUDE (name, email) allows the entire query to be answered from the index, eliminating the heap lookup entirely.

- **Partial indexes** index only rows that match a WHERE condition, reducing index size and improving performance for selective queries. An index on `orders WHERE status = 'pending'` is much smaller than an index on all orders and is only maintained for pending rows. This is especially powerful when combined with soft delete patterns (indexing only `WHERE deleted_at IS NULL`).

- **Expression indexes** index the result of a function or expression (e.g., `lower(email)`), enabling efficient lookups on computed values. Without an expression index, a query like `WHERE lower(email) = 'user@example.com'` cannot use a regular index on the `email` column because the function prevents index matching.

- **Index overhead** includes slower writes (every INSERT/UPDATE/DELETE must maintain the index) and additional storage, so unused indexes should be dropped. The `pg_stat_user_indexes` view shows index usage statistics. An index with zero scans over a monitoring period is a candidate for removal. The write overhead of maintaining unnecessary indexes compounds across all write operations.

## Diagram

The planner picks a seq scan, a plain index scan, or an index-only scan depending on whether a usable index exists and whether it covers every column the query needs.

```mermaid
flowchart TD
    Q["Query with WHERE on country and city"] --> H{"Usable index?"}
    H -->|"No matching index"| S["Seq Scan: read every heap page"]
    H -->|"Yes"| L{"Leftmost prefix matched?"}
    L -->|"Only city, skips country"| S
    L -->|"country or country+city"| V{"Index covers all selected columns?"}
    V -->|"No"| I["Index Scan: B-tree lookup then heap fetch"]
    V -->|"Yes, via INCLUDE"| O["Index-Only Scan: no heap access"]
    S --> R["Result rows"]
    I --> R
    O --> R
```

## Sample Code

These statements show each PostgreSQL index flavor from the lesson, plus a query to find indexes that are never used.

```sql
-- Composite index: serves (country) and (country, city) but NOT (city) alone
CREATE INDEX idx_users_country_city ON users (country, city);

-- Covering index: SELECT name, email WHERE id = $1 becomes an index-only scan
CREATE INDEX idx_users_id_cover ON users (id) INCLUDE (name, email);

-- Partial index: only pending orders are indexed, so it stays small
CREATE INDEX idx_orders_pending ON orders (created_at) WHERE status = 'pending';

-- Expression index: makes WHERE lower(email) = ... indexable
CREATE UNIQUE INDEX idx_users_email_lower ON users (lower(email));

-- BRIN: tiny index for append-only, time-ordered data
CREATE INDEX idx_events_ts_brin ON events USING brin (created_at);

-- GIN: containment queries on JSONB
CREATE INDEX idx_docs_data_gin ON docs USING gin (data jsonb_path_ops);

-- Verify the plan: look for "Index Only Scan" and "Heap Fetches: 0"
EXPLAIN (ANALYZE, BUFFERS)
SELECT name, email FROM users WHERE id = 42;

-- Find indexes that cost write throughput but are never read
SELECT schemaname, relname, indexrelname, idx_scan,
       pg_size_pretty(pg_relation_size(indexrelid)) AS size
FROM pg_stat_user_indexes
WHERE idx_scan = 0
ORDER BY pg_relation_size(indexrelid) DESC;
```

## Count candidates in a composite index

Sort entries by tenant and creation time. Equal tenant values form one contiguous run, so two lower-bound searches isolate a half-open interval without scanning other tenants.

```python
from bisect import bisect_left
keys = [(1, 3), (1, 5), (1, 9), (2, 5)]
lo, hi = [bisect_left(keys, (1, t)) for t in (4, 9)]
print(keys[lo:hi])
```

```text
[(1, 5)]
```

## Common Interview Questions

- How would you decide which columns to index in a table with millions of rows?
- Explain the leftmost prefix rule for composite indexes with an example.
- What is an index-only scan, and how do covering indexes enable it?
- When would you use a partial index instead of a full index?
- How do you identify and remove unused indexes in a PostgreSQL database?

## Real-World Examples

- **Instagram's indexing strategy:** Instagram uses partial indexes extensively on their PostgreSQL deployment, indexing only active (non-deleted) rows to keep index sizes manageable as their tables grow to billions of rows.
- **Discourse (forum software):** Discourse uses composite indexes with careful column ordering to serve the complex query patterns needed for topic lists, user profiles, and search, all backed by PostgreSQL.
- **GitLab's database optimization:** GitLab publicly documents their indexing strategy, including how they use EXPLAIN ANALYZE to identify missing indexes and how they use partial indexes to handle their multi-tenant data model efficiently.

## Review questions

**1. Why is nine absent?**

The upper bound is the position immediately before the first entry at nine.

**2. Can this layout serve all tenants by time efficiently?**

Matching times occupy multiple tenant runs. A time-leading index may better fit that workload, with extra write cost.

## Useful Links

- [PostgreSQL Documentation — Indexes](https://www.postgresql.org/docs/current/indexes.html)
- [Use The Index, Luke — A Guide to Database Performance](https://use-the-index-luke.com/)
- [PostgreSQL Documentation — Index Types](https://www.postgresql.org/docs/current/indexes-types.html)
- [Citus Data — PostgreSQL Index Types and When to Use Them](https://www.citusdata.com/blog/2017/10/17/tour-of-postgres-index-types/)
- [pgMustard — PostgreSQL EXPLAIN Explained](https://www.pgmustard.com/)
