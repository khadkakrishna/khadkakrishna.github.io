# Week 2 — SQL Mastery & Database Internals

> **Theme:** Master advanced SQL techniques and understand how databases work under the hood  
> **Schedule:** 8 hours/day, Monday–Friday | Weekend project sessions  
> **Tools needed:** PostgreSQL 15+, pgAdmin or DBeaver, sample datasets (TPC-H, Pagila, dvdrental)

---

## Day 6 (Mon) — Advanced SQL: Window Functions & CTEs

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** Window functions overview — OVER() clause, PARTITION BY, ORDER BY, frame specification (ROWS BETWEEN, RANGE BETWEEN). Difference between window functions and GROUP BY aggregations. How window functions are evaluated in SQL query execution order. |
| **Hour 2** | 60 min | **Theory:** Ranking functions — ROW_NUMBER(), RANK(), DENSE_RANK(), NTILE(). PERCENT_RANK() and CUME_DIST() for statistical ranking. Use cases: deduplication, top-N per group, percentile calculations, pagination. |
| **Hour 3** | 60 min | **Theory:** Analytic functions — LAG(), LEAD(), FIRST_VALUE(), LAST_VALUE(), NTH_VALUE(). Frame specifications deep dive: ROWS vs. RANGE vs. GROUPS. Running totals, moving averages, year-over-year calculations. Named windows with WINDOW clause. |
| **Hour 4** | 60 min | **Theory:** Common Table Expressions (CTEs) — syntax, readability benefits, execution semantics. Recursive CTEs: base case + recursive case. Applications: hierarchical data (org charts, categories), graph traversal, date series generation. CTE materialization hints (MATERIALIZED / NOT MATERIALIZED in PostgreSQL). |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Window function exercises on the Pagila sample database. Write queries for: (1) Running total of payments per customer, (2) Rank customers by total spending per month, (3) Calculate 7-day moving average of daily revenue, (4) Find the time gap between consecutive rentals per customer using LAG(). |
| **Hour 6** | 60 min | **Hands-on:** Advanced window exercises: (1) Sessionize user activity (new session if gap > 30 min using LAG), (2) Compute month-over-month growth rate, (3) Find top 3 films per category by revenue using ROW_NUMBER, (4) Calculate cumulative distribution of rental durations. |
| **Hour 7** | 60 min | **Hands-on:** Recursive CTE exercises: (1) Build an org chart hierarchy from an employees table — show each employee's full management chain, (2) Generate a calendar table for 2024–2026 using recursive CTE, (3) Find all paths in a graph (flight routes between cities), (4) Bill of materials explosion (product → components → sub-components). |
| **Hour 8** | 60 min | **Practice & Review:** Solve 10 LeetCode SQL problems (Medium) focused on window functions. Time yourself: aim for 5–8 minutes per problem. Review any mistakes. Create a cheat sheet for window function syntax. |

### Resources
- 📖 *SQL Performance Explained* — Markus Winand (Ch. on window functions)
- 🎥 [Advanced SQL Window Functions](https://www.youtube.com/results?search_query=advanced+sql+window+functions+tutorial) — YouTube
- 🔗 [PostgreSQL Window Functions Docs](https://www.postgresql.org/docs/current/tutorial-window.html)
- 🔗 [Use The Index, Luke — Window Functions](https://use-the-index-luke.com/sql/partial-results/window-functions)
- 📝 [LeetCode SQL Problems](https://leetcode.com/problemset/database/) — Filter by Medium difficulty
- 📝 [Window Functions Cheat Sheet](https://learnsql.com/blog/sql-window-functions-cheat-sheet/)

---

## Day 7 (Tue) — Advanced SQL: Performance & Query Optimization

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** Query execution pipeline — parsing → planning → optimizing → executing. Cost-based optimizer: statistics, cardinality estimation, selectivity. Read "SQL Performance Explained" chapters on execution plans. |
| **Hour 2** | 60 min | **Theory:** EXPLAIN and EXPLAIN ANALYZE in PostgreSQL. Reading execution plans: Seq Scan, Index Scan, Index Only Scan, Bitmap Scan. Join strategies: Nested Loop, Hash Join, Merge Join — when each is chosen. Understanding cost estimates (startup cost, total cost, rows, width). |
| **Hour 3** | 60 min | **Theory:** Index types deep dive — B-tree (default, range queries, equality), Hash (equality only), GIN (full-text search, JSONB, arrays), GiST (geometric, range types), BRIN (large sequential data). Partial indexes, expression indexes, covering indexes (INCLUDE). Multi-column index ordering and the leftmost prefix rule. |
| **Hour 4** | 60 min | **Theory:** Table partitioning — declarative partitioning in PostgreSQL: RANGE, LIST, HASH. Partition pruning and constraint exclusion. Sub-partitioning. When to partition: table size thresholds, query patterns. Partitioning vs. indexing decision framework. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Generate a large dataset (10M+ rows) using generate_series or Python/Faker. Create a sales transactions table without indexes. Run analytical queries and capture baseline EXPLAIN ANALYZE output (note: Seq Scan, execution time). |
| **Hour 6** | 60 min | **Hands-on:** Optimize the queries from Hour 5. Add appropriate indexes (B-tree for equality/range, multi-column for composite filters). Re-run EXPLAIN ANALYZE and document improvements. Practice creating partial indexes for filtered queries (WHERE status = 'active'). |
| **Hour 7** | 60 min | **Hands-on:** Implement table partitioning. Partition the sales table by date (monthly RANGE partitions). Compare query performance before/after partitioning for date-range queries. Test partition pruning with EXPLAIN. Add indexes on individual partitions. |
| **Hour 8** | 60 min | **Practice & Review:** Optimize 5 intentionally slow queries (provided below). For each: (1) Read the EXPLAIN plan, (2) Identify the bottleneck, (3) Fix with indexes/rewrites, (4) Document before/after metrics. Write a query optimization checklist. |

### Slow Query Exercises
```sql
-- Q1: Correlated subquery → rewrite as JOIN
-- Q2: Missing index on WHERE clause column
-- Q3: SELECT * with unnecessary columns → projection pushdown
-- Q4: OR conditions preventing index use → UNION ALL
-- Q5: Function on indexed column (WHERE YEAR(date_col) = 2024) → sargable rewrite
```

### Resources
- 📖 *SQL Performance Explained* — Markus Winand ⭐ Essential
- 📖 *PostgreSQL 14 Internals* — Egor Rogov (free PDF)
- 🔗 [Use The Index, Luke](https://use-the-index-luke.com/) — Full online book on indexing
- 🔗 [PostgreSQL EXPLAIN Visualizer](https://explain.dalibo.com/)
- 🔗 [pgMustard](https://www.pgmustard.com/) — EXPLAIN plan analysis tool
- 🎥 [Query Optimization Deep Dive](https://www.youtube.com/results?search_query=postgresql+query+optimization+explain+analyze) — YouTube

---

## Day 8 (Wed) — Database Internals

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** Storage engines overview — row-oriented (PostgreSQL, MySQL) vs. column-oriented (Redshift, ClickHouse, Parquet). How data is stored on disk: pages, tuples, heap files. TOAST (The Oversized-Attribute Storage Technique) in PostgreSQL. |
| **Hour 2** | 60 min | **Theory:** Write-Ahead Logging (WAL) — why WAL exists (durability guarantee), how it works (write log before data), WAL segments, checkpointing, recovery process. LSM trees vs. B-trees for write-heavy vs. read-heavy workloads. |
| **Hour 3** | 60 min | **Theory:** MVCC (Multi-Version Concurrency Control) — how PostgreSQL implements MVCC with xmin/xmax transaction IDs. Snapshot isolation. Visibility rules. VACUUM process: why it's needed, autovacuum tuning. Dead tuples and table bloat. |
| **Hour 4** | 60 min | **Theory:** Transaction isolation levels — Read Uncommitted, Read Committed (PostgreSQL default), Repeatable Read, Serializable. Phenomena: dirty reads, non-repeatable reads, phantom reads, write skew. How each level prevents specific phenomena. Two-Phase Locking vs. MVCC approaches. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Demonstrate MVCC in PostgreSQL. Open two psql sessions. Show how concurrent transactions see different versions of the same row. Observe xmin/xmax using `SELECT xmin, xmax, * FROM table`. Demonstrate dead tuples with `SELECT * FROM pg_stat_user_tables`. |
| **Hour 6** | 60 min | **Hands-on:** Experiment with isolation levels. Set up scenarios to demonstrate: (1) Non-repeatable read under Read Committed, (2) Phantom read under Repeatable Read (PostgreSQL prevents this), (3) Serialization failure under Serializable level. Document each experiment. |
| **Hour 7** | 60 min | **Hands-on:** WAL and VACUUM experiments. Monitor WAL generation with `pg_stat_wal`. Perform bulk updates and observe table bloat with `pgstattuple` extension. Run manual VACUUM VERBOSE and VACUUM FULL. Tune autovacuum parameters for a high-write table. |
| **Hour 8** | 60 min | **Practice & Review:** Read "Designing Data-Intensive Applications" Ch. 3 (Storage and Retrieval). Create a comparison table: B-tree vs. LSM-tree vs. Column store — include write throughput, read latency, space amplification, compaction strategy. |

### Resources
- 📖 *Designing Data-Intensive Applications* — Ch. 3: Storage and Retrieval ⭐ Essential
- 📖 *PostgreSQL 14 Internals* — Egor Rogov (Chapters on MVCC, WAL, Vacuum)
- 🎥 [CMU Database Course — Andy Pavlo](https://www.youtube.com/playlist?list=PLSE8ODhjZXjbj8BMuIrRcacnQh20hmY9g) — Lectures 3–6
- 🔗 [PostgreSQL MVCC Explained](https://www.interdb.jp/pg/pgsql05.html)
- 🔗 [The Internals of PostgreSQL](https://www.interdb.jp/pg/) — Free online book
- 📝 Practice: Explain to a rubber duck how a SELECT query goes from SQL text to result set

---

## Day 9 (Thu) — PostgreSQL Deep Dive: Advanced Features

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** JSONB in PostgreSQL — storage format, operators (@>, ->, ->>, #>), indexing JSONB (GIN indexes, jsonb_path_ops). JSONB functions: jsonb_build_object, jsonb_agg, jsonb_each, jsonb_to_record. When to use JSONB vs. normalized columns. |
| **Hour 2** | 60 min | **Theory:** Advanced data types — Arrays (array operators, ANY/ALL, array_agg), Range types (int4range, tsrange, daterange, containment, overlap), Generated columns (STORED), Domain types, Composite types, Enum types. |
| **Hour 3** | 60 min | **Theory:** Materialized views — creation, refresh (full vs. concurrent refresh with unique index). Strategies for keeping materialized views fresh: trigger-based, scheduled refresh, pg_cron. Comparison with regular views and CTEs. Use cases in data warehousing. |
| **Hour 4** | 60 min | **Theory:** PostgreSQL extensions ecosystem — pg_stat_statements (query performance), pg_trgm (fuzzy text search), PostGIS (geospatial), pgvector (vector similarity search), TimescaleDB (time-series), Citus (distributed PostgreSQL). Foreign Data Wrappers (FDW) for federated queries. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Build a multi-tenant SaaS schema. Implement tenant isolation using: (1) Schema-per-tenant approach, (2) Row-level security (RLS) with tenant_id. Set up RLS policies. Test that tenant A cannot see tenant B's data. |
| **Hour 6** | 60 min | **Hands-on:** JSONB modeling exercise. Design an event tracking system with a flexible JSONB payload. Create GIN indexes on JSONB columns. Write queries: filter by nested JSONB values, aggregate JSONB fields, update specific JSONB keys. Compare query plans with and without GIN indexes. |
| **Hour 7** | 60 min | **Hands-on:** Materialized views for analytics. Create materialized views for: daily revenue summary, customer lifetime value, product performance metrics. Implement concurrent refresh with pg_cron scheduling. Benchmark query performance: base tables vs. materialized views. |
| **Hour 8** | 60 min | **Practice & Review:** Set up pg_stat_statements. Run a workload of mixed queries. Identify the top 10 slowest queries by mean_exec_time. Analyze and optimize the top 3. Document findings. Review all PostgreSQL features learned — create a "PostgreSQL Power User" cheat sheet. |

### Resources
- 📖 *PostgreSQL: Up and Running* — Regina Obe & Leo Hsu (O'Reilly)
- 📖 *Mastering PostgreSQL 15* — Hans-Jürgen Schönig
- 🔗 [PostgreSQL Official Docs — JSON Functions](https://www.postgresql.org/docs/current/functions-json.html)
- 🔗 [PostgreSQL RLS Documentation](https://www.postgresql.org/docs/current/ddl-rowsecurity.html)
- 🔗 [pg_stat_statements Guide](https://www.postgresql.org/docs/current/pgstatstatements.html)
- 🎥 [PostgreSQL Advanced Features](https://www.youtube.com/results?search_query=postgresql+advanced+features+jsonb+rls) — YouTube
- 📝 [PostgreSQL Exercises](https://pgexercises.com/) — Free interactive exercises

---

## Day 10 (Fri) — NoSQL Databases: Concepts, Trade-offs & DynamoDB

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** CAP theorem — Consistency, Availability, Partition Tolerance. Why you can only guarantee two of three. PACELC theorem extension: during Partition (A or C), Else (Latency or Consistency). Consistency models: strong, eventual, causal, read-your-writes. |
| **Hour 2** | 60 min | **Theory:** NoSQL database categories: (1) **Document stores** (MongoDB) — flexible schemas, nested documents, good for content management. (2) **Key-value stores** (Redis, DynamoDB) — fastest lookups, caching, session management. (3) **Wide-column stores** (Cassandra, HBase) — time-series, IoT, write-heavy workloads. (4) **Graph databases** (Neo4j, Neptune) — relationships, social networks, fraud detection. |
| **Hour 3** | 60 min | **Theory:** DynamoDB deep dive — partition keys, sort keys, composite primary keys. Request units: RCU and WCU (provisioned vs. on-demand). DynamoDB Streams for change data capture. Global tables for multi-region replication. |
| **Hour 4** | 60 min | **Theory:** DynamoDB data modeling — single-table design philosophy. Access pattern driven design. Global Secondary Indexes (GSI) and Local Secondary Indexes (LSI). Sparse indexes. Overloaded indexes (GSI with generic PK/SK). Item collections and adjacency list pattern. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Install MongoDB locally (Docker). Model a blog platform: posts with embedded comments (document model) vs. referenced comments (normalized). Write CRUD operations, aggregation pipelines. Compare query patterns with the relational equivalent. |
| **Hour 6** | 60 min | **Hands-on:** DynamoDB single-table design. Model an e-commerce application in one DynamoDB table. Entities: Customer, Order, OrderItem, Product. Design the PK/SK pattern. Define access patterns: get customer, get customer orders, get order items, get product. Use NoSQL Workbench for visualization. |
| **Hour 7** | 60 min | **Hands-on:** Redis data structures. Install Redis (Docker). Practice with: Strings (caching), Hashes (user profiles), Lists (queues), Sets (unique visitors), Sorted Sets (leaderboards), Streams (event log). Implement a session store and a rate limiter. |
| **Hour 8** | 60 min | **Practice & Review:** Create a decision framework document: "When to use SQL vs. NoSQL." Cover 8 scenarios with recommended database type and justification. Review the entire week. Update your flashcards and cheat sheets. |

### Resources
- 📖 *Designing Data-Intensive Applications* — Ch. 2: Data Models and Query Languages ⭐
- 📖 *The DynamoDB Book* — Alex DeBrie ⭐ Essential for DynamoDB
- 🎥 [AWS re:Invent — DynamoDB Advanced Design Patterns](https://www.youtube.com/results?search_query=aws+reinvent+dynamodb+advanced+design+patterns+rick+houlihan) — Rick Houlihan
- 🔗 [NoSQL Workbench for DynamoDB](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/workbench.html)
- 🔗 [Redis University](https://university.redis.com/) — Free courses
- 🔗 [MongoDB University](https://university.mongodb.com/) — Free courses
- 📝 Practice: [Redis CLI Tutorial](https://try.redis.io/)

---

## Weekend — Review & Capstone Mini-Project

### Saturday (4–6 hours) — Build

**Project: Database for a Social Media Analytics Platform**

| Time Block | Activity |
|------------|----------|
| **Hours 1–2** | Design the OLTP schema in PostgreSQL (3NF). Tables: users, posts, comments, likes, follows, hashtags, post_hashtags, media. Include proper indexes, constraints, and RLS for multi-tenant access. Load 100K+ rows of sample data with a Python script. |
| **Hours 3–4** | Build analytics materialized views: engagement_metrics (likes, comments, shares per post), user_growth (daily new users, DAU, MAU using window functions), hashtag_trends (trending hashtags with exponential decay scoring), influencer_score (follower count, engagement rate, posting frequency). |
| **Hours 5–6** | Add a Redis cache layer. Cache: user profiles (Hash), trending hashtags (Sorted Set), user timelines (List), recent post IDs (Sorted Set by timestamp). Write a Python script that reads from Redis (cache hit) or PostgreSQL (cache miss) with TTL-based expiration. |

### Sunday (3–4 hours) — Document & Review

| Time Block | Activity |
|------------|----------|
| **Hours 1–2** | Write a technical design document for the social media analytics platform. Include: ER diagram, index strategy justification, materialized view refresh strategy, caching strategy with TTL reasoning, estimated data volumes and growth projections. |
| **Hours 3–4** | Week 2 retrospective. Self-assessment quiz: Can you explain MVCC? Write a recursive CTE from memory? Read an EXPLAIN plan? Design a DynamoDB single-table? Identify gaps and plan extra study time. Prepare for Week 3 (sign up for Snowflake trial, Databricks Community Edition). |

---

## Week 2 Checklist

- [ ] Can write window functions (ROW_NUMBER, RANK, LAG, LEAD, running totals, moving averages)
- [ ] Can write recursive CTEs for hierarchical data
- [ ] Can read and interpret EXPLAIN ANALYZE output
- [ ] Understand B-tree, GIN, GiST, BRIN index types and when to use each
- [ ] Can implement table partitioning in PostgreSQL
- [ ] Understand MVCC, WAL, VACUUM, and transaction isolation levels
- [ ] Can use JSONB, arrays, range types, and materialized views in PostgreSQL
- [ ] Can design a DynamoDB single-table model from access patterns
- [ ] Completed the social media analytics platform project
- [ ] Created SQL optimization and PostgreSQL cheat sheets

---

## Make a running total deterministic

Two transactions share a timestamp. Use a unique tie breaker for an event-by-event statement. A peer group total can be useful for an end-of-timestamp balance but obscures the state between those transactions.

```python
import sqlite3
db = sqlite3.connect(":memory:")
sql = """
WITH tx(t, id, amount) AS (VALUES (1,2,7),(1,1,5),(2,3,-2))
SELECT id, SUM(amount) OVER (
  ORDER BY t, id ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
) FROM tx ORDER BY t, id
"""
print(db.execute(sql).fetchall())
```

```text
[(1, 5), (2, 12), (3, 10)]
```

## Scenario-Based Interview Questions — Week 2

### Q1. A production query that used to run in 2 seconds is now taking 45 seconds. Nothing in the query or data model has changed. What are the most likely causes and how do you diagnose?

**Answer:** Systematic diagnosis approach:

1. **Check the execution plan** — run `EXPLAIN ANALYZE` and compare with a cached/saved plan from when it was fast.

2. **Most likely causes:**
   - **Statistics are stale:** The optimizer uses table statistics (row count, value distribution) to choose plans. After bulk loads, statistics may be outdated → `ANALYZE table_name;` to refresh. If the optimizer thinks a table has 1,000 rows but it now has 10M, it might choose a nested loop join instead of a hash join.
   - **Table bloat (PostgreSQL):** Dead tuples from updates/deletes cause table bloat. The planner may overestimate scan cost. Run `SELECT n_dead_tup, n_live_tup FROM pg_stat_user_tables WHERE relname = 'tablename'`. Fix: `VACUUM FULL tablename;`
   - **Index not being used:** A new data distribution may make the optimizer choose a sequential scan over an index scan (e.g., if a column now has low selectivity). Check with `EXPLAIN` — is the expected index scan happening?
   - **Lock contention:** Another process holds a lock. Check `pg_stat_activity` for blocking queries: `SELECT * FROM pg_stat_activity WHERE wait_event_type = 'Lock';`
   - **Resource pressure:** Server under high load — check CPU, memory, I/O. Is the buffer pool thrashing? Check `pg_stat_bgwriter` for buffer allocation stats.
   - **Plan cache issue:** In some databases, a bad plan is cached. Force a replan or use plan hints.

3. **Quick diagnostic queries:**

   ```sql
   -- Check for bloat
   SELECT schemaname, relname, n_dead_tup, n_live_tup, last_autovacuum FROM pg_stat_user_tables;
   -- Check for missing indexes
   SELECT * FROM pg_stat_user_tables WHERE seq_scan > idx_scan AND n_live_tup > 10000;
   -- Check for long-running/blocking queries
   SELECT pid, state, wait_event, query, now() - query_start AS duration FROM pg_stat_activity WHERE state != 'idle';
   ```

---

### Q2. You have a query that joins a 100M-row orders table with a 500-row stores table. The query is doing a hash join. Would you change anything?

**Answer:** Yes — a **hash join** is suboptimal here. The 500-row stores table is small enough for a **Nested Loop with Index Lookup** or even a simple scan.

**Better approach:**
1. The optimizer should ideally choose a **Nested Loop Join** with stores as the outer (driving) table: for each of the 500 stores, look up matching orders using an index on `orders.store_id`.
2. If there's **no index on `orders.store_id`**, the optimizer might default to a hash join (hash all 100M orders, then probe with 500 stores). Fix: `CREATE INDEX idx_orders_store_id ON orders(store_id);`
3. After adding the index, the plan should switch to a nested loop + index scan, which is much faster for this cardinality ratio.

**When hash join IS correct:** If you're doing a full analytical scan of all orders grouped by store (no WHERE filter on store), the hash join might actually be fine — the entire orders table must be scanned anyway, and hashing 500 stores is negligible.

**Key principle:** Join strategy depends on the query, not just table sizes. For selective queries (one store), nested loop + index wins. For full scans, hash join is fine.

---

### Q3. A developer writes: `SELECT * FROM orders WHERE YEAR(order_date) = 2024 AND MONTH(order_date) = 6;` This query is slow despite an index on `order_date`. Why, and how do you fix it?

**Answer:** The query is **non-sargable** — applying functions to the indexed column prevents the optimizer from using the index.

**Why:** The index is built on raw `order_date` values. When you wrap it in `YEAR()` and `MONTH()`, PostgreSQL must evaluate the function on every row before comparing — effectively a full table scan.

**Fix — make it sargable (use range predicates):**
```sql
SELECT * FROM orders 
WHERE order_date >= '2024-06-01' AND order_date < '2024-07-01';
```
Now the optimizer can do an **Index Range Scan** — jump directly to June 1 in the B-tree and scan until July 1.

**Other common non-sargable patterns to avoid:**
- `WHERE LOWER(email) = 'john@example.com'` → Fix: create a functional index `CREATE INDEX ON users(LOWER(email))` or use `citext` type.
- `WHERE amount + tax > 100` → Fix: `WHERE amount > 100 - tax` (if tax is a constant) or store computed column.
- `WHERE CAST(varchar_col AS INT) = 42` → Fix: fix the data type in the schema.

---

### Q4. You're running PostgreSQL and notice that `autovacuum` is constantly running on one table but the dead tuple count keeps growing. What's happening and how do you fix it?

**Answer:** This is a classic **long-running transaction blocking VACUUM** scenario.

**What's happening:** VACUUM can only remove dead tuples that are no longer visible to any active transaction. If a transaction has been open for hours (a forgotten `BEGIN` without `COMMIT`, a long analytical query, an idle-in-transaction connection), VACUUM cannot clean up any tuples created after that transaction started.

**Diagnosis:**
```sql
-- Find long-running transactions
SELECT pid, state, xact_start, now() - xact_start AS duration, query
FROM pg_stat_activity 
WHERE state IN ('idle in transaction', 'active') 
ORDER BY xact_start;

-- Check the oldest transaction horizon
SELECT datname, xact_start, state, query FROM pg_stat_activity 
WHERE backend_xid IS NOT NULL ORDER BY xact_start LIMIT 5;
```

**Fixes:**
1. **Kill the long-running transaction:** `SELECT pg_terminate_backend(pid);`
2. **Set `idle_in_transaction_session_timeout`** to auto-kill idle transactions: `SET idle_in_transaction_session_timeout = '10min';`
3. **Set `statement_timeout`** for analytical queries to prevent unbounded execution.
4. **Tune autovacuum for the hot table:**

   ```sql
   ALTER TABLE hot_table SET (autovacuum_vacuum_scale_factor = 0.01, -- vacuum at 1% dead tuples instead of 20%
                              autovacuum_vacuum_cost_delay = 2);    -- be more aggressive
   ```
5. **Long-term:** Move analytical queries to a read replica so they don't block VACUUM on the primary.

---

### Q5. You need to paginate through 50M rows. The application currently uses `OFFSET 10000 LIMIT 100`. Why is this problematic and what's the alternative?

**Answer:** `OFFSET` performance degrades linearly — `OFFSET 10000` means PostgreSQL must scan and discard 10,000 rows before returning the next 100. At `OFFSET 49999900`, it scans nearly the entire table.

**Why it's slow:** The database still reads and sorts all rows up to the offset. `OFFSET 1000000 LIMIT 100` reads 1,000,100 rows and discards 1,000,000.

**Better alternative — Keyset pagination (seek method):**
```sql
-- Instead of: SELECT * FROM orders ORDER BY id LIMIT 100 OFFSET 10000;
-- Use:
SELECT * FROM orders WHERE id > :last_seen_id ORDER BY id LIMIT 100;
```

**Advantages:**
- Constant performance regardless of page depth — always an index range scan of exactly 100 rows.
- Uses the B-tree index on `id` to jump directly to the right position.
- No skipped/duplicate rows if data is inserted between page requests.

**Trade-offs:**
- Can't jump to "page 500" directly (must traverse sequentially). Fine for infinite scroll; bad for traditional page numbers.
- Requires a stable, unique, sortable column (usually `id` or `created_at + id`).
- For multi-column sorting: `WHERE (created_at, id) > (:last_date, :last_id) ORDER BY created_at, id LIMIT 100` — supported efficiently with a composite index.

---

### Q6. Your team debates between using a GIN index and a B-tree index on a `tags` array column in PostgreSQL. When would you use each?

**Answer:**

**Use GIN index for the `tags` array column.** B-tree cannot index array containment queries.

**GIN (Generalized Inverted Index):**
- Built for multi-valued data: arrays, JSONB, full-text search.
- Supports operators: `@>` (contains), `<@` (contained by), `&&` (overlap), `?` (key exists for JSONB).
- Creates an entry for each element in the array, pointing to all rows containing that element.
- **Query:** `SELECT * FROM posts WHERE tags @> ARRAY['python', 'data']` — "find posts tagged with both python and data" → GIN index scan, very fast.
- **Trade-off:** Slower writes (must update index for each array element), larger index size.

**B-tree on arrays:**
- Only supports equality (`=`) and ordering (`<`, `>`) on the entire array as a single value.
- `WHERE tags = ARRAY['python', 'data']` — exact match only (order matters!).
- Useless for "does the array contain X?" queries.

**Other index situations:**
- **GiST:** Range types (`WHERE daterange @> '2024-01-15'`), geometric types, nearest-neighbor searches.
- **BRIN:** Very large tables with naturally ordered data (e.g., time-series with append-only inserts). Tiny index size but only effective when data is physically ordered.
- **Hash:** Pure equality checks, smaller than B-tree, but no range queries. Rarely used in practice — B-tree handles equality efficiently enough.

---

### Q7. A table has 200M rows, and you need to add a NOT NULL column with a default value. In PostgreSQL 10 this would lock the table for hours. How does PostgreSQL 11+ handle this differently?

**Answer:** Starting in **PostgreSQL 11**, `ALTER TABLE ADD COLUMN ... DEFAULT ... NOT NULL` is **instant** (metadata-only change) — no table rewrite required.

**How it works internally:**
- PostgreSQL 11+ stores the default value in the catalog (`pg_attribute.atthasmissing` + `pg_attribute.attmissingval`).
- Existing rows don't physically have the new column — when read, PostgreSQL injects the default value on the fly.
- New/updated rows physically store the column value.
- Eventually, a `VACUUM FULL` or table rewrite will backfill the column into all rows, but it's not necessary for correctness.

**Pre-PostgreSQL 11 approach (or if the default is a volatile function):**
1. Add the column as nullable (instant, metadata-only): `ALTER TABLE t ADD COLUMN new_col INT;`
2. Backfill in batches to avoid long locks:

   ```sql
   UPDATE t SET new_col = 42 WHERE id BETWEEN 1 AND 100000;
   UPDATE t SET new_col = 42 WHERE id BETWEEN 100001 AND 200000;
   -- ... repeat in batches of 100K, with short pauses
   ```
3. Add the NOT NULL constraint: `ALTER TABLE t ALTER COLUMN new_col SET NOT NULL;` (requires a full table scan to verify, but no rewrite).

**Key principle:** On large production tables, always understand the lock level of DDL operations. `ALTER TABLE ... ADD COLUMN` with defaults is instant in modern PostgreSQL, but renaming columns, changing types, or adding constraints may still require full scans or rewrites.

---

### Q8. You observe that a query using `SELECT DISTINCT customer_id FROM orders` is slow on a 100M-row table, even with an index on `customer_id`. There are only 50,000 unique customers. How do you optimize?

**Answer:** `SELECT DISTINCT` on a column with low cardinality (50K distinct out of 100M rows) is slow because PostgreSQL typically does an **Index Scan + Sort/Hash Aggregate**, reading all 100M index entries.

**Optimization — Recursive CTE "loose index scan" (skip scan):**
```sql
WITH RECURSIVE distinct_customers AS (
  -- Get the smallest customer_id
  (SELECT customer_id FROM orders ORDER BY customer_id LIMIT 1)
  UNION ALL
  -- Jump to the next distinct value
  SELECT (SELECT customer_id FROM orders WHERE customer_id > dc.customer_id ORDER BY customer_id LIMIT 1)
  FROM distinct_customers dc
  WHERE dc.customer_id IS NOT NULL
)
SELECT customer_id FROM distinct_customers WHERE customer_id IS NOT NULL;
```

**How it works:** Instead of scanning all 100M index entries, it "skips" through the B-tree index, jumping from one unique value to the next. With 50,000 unique values, this performs 50,000 index lookups instead of scanning 100M entries.

**Performance:** Drops from ~30 seconds (full index scan) to ~0.5 seconds (50K point lookups).

**PostgreSQL 15+ alternative:** Use `SELECT DISTINCT ON` with `Index Skip Scan` (partially supported). In other databases (Oracle, MySQL 8.0.13+), skip scan is a built-in optimizer strategy.

**Other options:** Maintain a materialized view `CREATE MATERIALIZED VIEW distinct_customers AS SELECT DISTINCT customer_id FROM orders` and refresh periodically.

---

### Q9. Your PostgreSQL database has a table with JSONB column `properties`. A query filters on `properties->>'status'`. Should you create a GIN index on the entire JSONB column or an expression index on the specific path?

**Answer:** It depends on the query patterns:

**Option A — Expression index (specific path):**
```sql
CREATE INDEX idx_properties_status ON events ((properties->>'status'));
```
- **Best for:** Repeated queries on the same path (`WHERE properties->>'status' = 'active'`).
- **Smaller index** — only indexes one extracted value per row.
- **Supports:** equality (`=`), range (`<`, `>`), `LIKE`, `IN`.
- **Limitation:** Only helps queries on that specific path.

**Option B — GIN index (full JSONB):**
```sql
CREATE INDEX idx_properties_gin ON events USING GIN (properties);
-- or with jsonb_path_ops (smaller, faster for containment):
CREATE INDEX idx_properties_gin ON events USING GIN (properties jsonb_path_ops);
```
- **Best for:** Varied query patterns on different JSONB paths.
- **Supports:** `@>` containment (`WHERE properties @> '{"status": "active"}'`), `?` key existence, `?&` all keys exist, `?|` any key exists.
- **Limitation:** Does NOT support `->>`text comparison or range queries. Query must use containment operators.
- `jsonb_path_ops` is 2-3x smaller than default `jsonb_ops` but only supports `@>`.

**My recommendation:** If the team queries 2-3 specific JSONB paths repeatedly, use expression indexes on those paths. If the JSONB is used flexibly with many different paths, use a GIN index with `jsonb_path_ops` and rewrite queries to use `@>`:
```sql
-- Instead of: WHERE properties->>'status' = 'active'
-- Use:        WHERE properties @> '{"status": "active"}'
```

---

### Q10. You're designing a DynamoDB table for a multi-player game. Access patterns: (1) Get player profile by player_id, (2) Get all players in a game session, (3) Get a player's match history sorted by date, (4) Get leaderboard (top 100 players by score). Design the table.

**Answer:** **Single-table design:**

| PK | SK | Attributes |
|---|---|---|
| `PLAYER#p123` | `PROFILE` | name, email, score, rank, ... |
| `PLAYER#p123` | `MATCH#2024-03-15T10:00:00#m456` | game_id, result, score, duration |
| `PLAYER#p123` | `MATCH#2024-03-14T15:00:00#m455` | game_id, result, score, duration |
| `GAME#g789` | `PLAYER#p123` | join_time, status, team |
| `GAME#g789` | `PLAYER#p456` | join_time, status, team |

**Access pattern solutions:**

1. **Get player profile:** `Query PK='PLAYER#p123', SK='PROFILE'` → single item get, O(1).

2. **Get all players in a game session:** `Query PK='GAME#g789', SK begins_with 'PLAYER#'` → returns all players in that game.

3. **Get player's match history sorted by date:** `Query PK='PLAYER#p123', SK begins_with 'MATCH#', ScanIndexForward=false` → returns matches in reverse chronological order (newest first). Date is in the SK so it's automatically sorted.

4. **Leaderboard (top 100 by score):** This requires a **GSI**:
   - GSI1: PK = `LEADERBOARD`, SK = `SCORE#000099999` (zero-padded inverted score for descending order).
   - Or: GSI1 PK = `LEADERBOARD#global`, SK = score (numeric), then Query with `ScanIndexForward=false, Limit=100`.
   - Sparse index: only player profile items have the GSI attributes, so only those project into the GSI.

**Key design decisions:**
- Sort key for match history includes timestamp so items are automatically sorted.
- Game-to-player relationship is modeled with `GAME#` as PK — supports the "all players in a game" query.
- Player-to-game relationship is through the match items under the player PK.
- Leaderboard GSI uses a generic partition key to collect all players — watch for hot partition if write-heavy (can shard: `LEADERBOARD#0` through `LEADERBOARD#9`).

---

### Q11. You have a PostgreSQL table with 500M rows. A query with `WHERE created_at > '2024-01-01' AND status = 'active'` is slow. The table has separate indexes on `created_at` and `status`. How do you improve it?

**Answer:** Two separate single-column indexes are suboptimal for a compound filter. PostgreSQL might:
- Use a **Bitmap Index Scan** on both indexes, then AND the bitmaps. This is okay but not ideal.
- Use only one index and filter the rest sequentially.

**Better solution — Composite index:**
```sql
CREATE INDEX idx_status_created ON orders (status, created_at);
```

**Column order matters:**
- `(status, created_at)` — equality on `status` first (narrows to ~20% if 5 statuses), then range scan on `created_at` within that subset. **This is the correct order** because equality predicates should come before range predicates in composite indexes.
- `(created_at, status)` — range scan on `created_at` first, then must check `status` for each row. Less efficient because the range scan can't be narrowed by the second column.

**Even better — Partial index (if 'active' is the most queried status):**
```sql
CREATE INDEX idx_active_orders ON orders (created_at) WHERE status = 'active';
```
This index is much smaller (only 'active' rows), faster to scan, and cheaper to maintain. It perfectly serves this specific query pattern.

**Covering index (if you also need a few columns):**
```sql
CREATE INDEX idx_status_created_covering ON orders (status, created_at) INCLUDE (order_total, customer_id);
```
This allows an **Index Only Scan** — all needed data comes from the index, no table heap lookup needed.

---

### Q12. A developer accidentally ran `UPDATE orders SET status = 'cancelled'` (without a WHERE clause), affecting all 10M rows in production. You have 5 minutes before customers start noticing. What do you do?

**Answer:** **Immediate response (PostgreSQL):**

**Option 1 — Transaction rollback (if still in a transaction):**
If the UPDATE was inside a `BEGIN` block and hasn't been committed: `ROLLBACK;` — instant fix.

**Option 2 — Point-in-time recovery (if committed):**
If it's been committed, use PostgreSQL **PITR (Point-in-Time Recovery)**:
1. Stop the application from making more writes (set to maintenance mode).
2. Restore from the most recent base backup to a recovery target before the bad UPDATE.
3. This restores the entire database — takes time depending on backup size.

**Option 3 — pg_dirtyread or WAL analysis (PostgreSQL-specific):**
With the `pg_dirtyread` extension, you can read dead tuples that VACUUM hasn't cleaned yet (which it hasn't, since this just happened). Reconstruct the original values.

**Option 4 — Time Travel (if on Snowflake/cloud warehouse):**
```sql
CREATE TABLE orders_restored AS SELECT * FROM orders AT(OFFSET => -300); -- 5 minutes ago
-- or
CREATE TABLE orders_restored AS SELECT * FROM orders BEFORE(TIMESTAMP => '2024-03-15 14:25:00');
```

**Prevention for the future:**
1. **Require WHERE clause:** Use `sql_safe_updates` mode in MySQL, or a pre-commit hook.
2. **Wrap destructive operations in transactions:** Always `BEGIN; UPDATE ...; SELECT count ... ; -- verify --; COMMIT;`
3. **Restrict production access:** No direct UPDATE on production tables. All changes through reviewed migration scripts.
4. **Delayed replication:** Maintain a replica with 1-hour delay — provides a recovery source for human errors.

---

### Q13. Your application uses PostgreSQL Read Committed isolation (the default). Two users simultaneously try to book the last available seat on a flight. How can both bookings succeed, and how do you prevent it?

**Answer:** Under **Read Committed**, both transactions can succeed because of a **race condition:**

1. Transaction A reads: `SELECT available_seats FROM flights WHERE id = 1;` → returns 1.
2. Transaction B reads: `SELECT available_seats FROM flights WHERE id = 1;` → also returns 1 (A hasn't committed).
3. Transaction A: `UPDATE flights SET available_seats = 0 WHERE id = 1; INSERT INTO bookings...;` → commits.
4. Transaction B: `UPDATE flights SET available_seats = 0 WHERE id = 1; INSERT INTO bookings...;` → also commits. **Both succeed — double booking!**

**Prevention strategies:**

**Option 1 — SELECT FOR UPDATE (pessimistic locking):**
```sql
BEGIN;
SELECT available_seats FROM flights WHERE id = 1 FOR UPDATE; -- locks the row
-- If available_seats > 0, proceed
UPDATE flights SET available_seats = available_seats - 1 WHERE id = 1;
INSERT INTO bookings (...) VALUES (...);
COMMIT;
```
Transaction B's `SELECT FOR UPDATE` blocks until A commits, then sees `available_seats = 0` and knows the seat is taken.

**Option 2 — Atomic conditional update:**
```sql
UPDATE flights SET available_seats = available_seats - 1 
WHERE id = 1 AND available_seats > 0
RETURNING available_seats;
```
If this returns 0 rows affected, the seat was already taken. This is simpler and avoids explicit locking.

**Option 3 — Serializable isolation:**
```sql
SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
```
PostgreSQL would detect the conflict and abort one of the transactions with a serialization error. The application must retry.

**Best practice:** Option 2 (atomic conditional update) is simplest and most performant. Use `FOR UPDATE` for more complex multi-step logic.

---

### Q14. You're querying a table with `WHERE email LIKE '%@gmail.com'`. This is slow despite an index on `email`. Why, and what are your options?

**Answer:** B-tree indexes support **prefix matching** (`LIKE 'john%'`) but NOT **suffix/infix matching** (`LIKE '%gmail.com'`). A leading wildcard prevents the optimizer from using the index tree structure — it must scan every entry.

**Options:**

1. **Reverse index (for suffix matching):**

   ```sql
   CREATE INDEX idx_email_reverse ON users (REVERSE(email));
   -- Query:
   SELECT * FROM users WHERE REVERSE(email) LIKE REVERSE('%@gmail.com');
   -- Becomes: WHERE REVERSE(email) LIKE 'moc.liamg@%' → prefix match!
   ```

2. **Trigram index (pg_trgm extension — best for general pattern matching):**

   ```sql
   CREATE EXTENSION pg_trgm;
   CREATE INDEX idx_email_trgm ON users USING GIN (email gin_trgm_ops);
   -- Now LIKE '%gmail%' uses the GIN index!
   ```
   Supports: `LIKE '%pattern%'`, `ILIKE`, similarity search, fuzzy matching.

3. **Computed column for the domain:**

   ```sql
   ALTER TABLE users ADD COLUMN email_domain VARCHAR GENERATED ALWAYS AS (SPLIT_PART(email, '@', 2)) STORED;
   CREATE INDEX idx_email_domain ON users (email_domain);
   -- Query: WHERE email_domain = 'gmail.com' → exact match, B-tree index used.
   ```

4. **Full-text search (if doing general text search):**

   ```sql
   CREATE INDEX idx_email_fts ON users USING GIN (to_tsvector('simple', email));
   ```

**Recommendation:** Option 3 (computed column) is best for this specific use case — it's the most performant and semantically clear. Use `pg_trgm` for general pattern matching needs.

---

### Q15. Your company is choosing between PostgreSQL and MongoDB for a new microservice that handles product catalog data. Products have varying attributes (a laptop has RAM/CPU specs, a shirt has size/color). How do you decide?

**Answer:** This is the classic **schema flexibility** decision. Both can work — here's my analysis:

**PostgreSQL with JSONB (my recommendation for most cases):**
```sql
products (
  product_id UUID PK, 
  name VARCHAR, 
  category VARCHAR, 
  price DECIMAL,
  base_attributes JSONB,  -- {"brand": "Apple", "weight_kg": 1.2}
  category_attributes JSONB  -- {"ram_gb": 16, "cpu": "M3"} or {"size": "L", "color": "blue"}
)
CREATE INDEX idx_cat_attrs ON products USING GIN (category_attributes);
```
- **Benefits:** ACID transactions, complex joins (products ↔ orders ↔ customers), JSONB indexing (GIN), SQL + JSON in one database, strong ecosystem.
- **When:** You need transactions across products and orders, or products relate to many other entities.

**MongoDB:**
```json
{ "_id": "p123", "name": "MacBook Pro", "category": "laptops",
  "price": 2499, "specs": {"ram_gb": 16, "cpu": "M3", "storage_gb": 512} }
```
- **Benefits:** Native document model (no JSONB workaround), flexible schema by default, horizontal scaling (sharding), rich aggregation pipeline.
- **When:** Truly independent product documents, no cross-collection transactions needed, very high write throughput, or the team has strong MongoDB expertise.

**Decision criteria:**
- Need joins with orders/inventory? → **PostgreSQL** (MongoDB cross-collection joins are limited).
- Need ACID transactions across entities? → **PostgreSQL**.
- Schema changes hourly/daily? → **MongoDB** (though JSONB handles this too).
- Need horizontal scaling beyond single-node? → **MongoDB** (though Citus/PostgreSQL can shard too).
- Team already on PostgreSQL? → **Stay on PostgreSQL with JSONB** — one less database to operate.

---

### Q16. You need to implement a full-text search feature for a product catalog (1M products). Should you use PostgreSQL's built-in full-text search or Elasticsearch?

**Answer:**

**PostgreSQL Full-Text Search (tsvector/tsquery):**
```sql
ALTER TABLE products ADD COLUMN search_vector tsvector 
  GENERATED ALWAYS AS (to_tsvector('english', name || ' ' || description)) STORED;
CREATE INDEX idx_search ON products USING GIN (search_vector);

SELECT name, ts_rank(search_vector, query) AS rank
FROM products, to_tsquery('english', 'wireless & bluetooth & headphones') query
WHERE search_vector @@ query
ORDER BY rank DESC LIMIT 20;
```

**When PostgreSQL FTS is enough:**
- Product catalog <5M rows
- Basic search: keyword matching, stemming, ranking
- Already on PostgreSQL — no additional infrastructure
- Search is a secondary feature, not the core product

**When to use Elasticsearch:**
- Search is a core feature with demanding requirements
- Need: fuzzy matching, autocomplete/suggest, faceted search (filter by category + price range + brand), synonyms, multi-language, "did you mean?", geo-search
- Very high search QPS (thousands of queries/second)
- Need real-time indexing of rapidly changing data

**My recommendation for 1M products:** Start with PostgreSQL FTS. It handles 1M rows easily, supports stemming, ranking, and phrase matching. Add `pg_trgm` for fuzzy matching. If you outgrow it (need autocomplete, facets, synonyms), add Elasticsearch as a read-optimized search layer — PostgreSQL remains the source of truth, and a sync process (Debezium → Kafka → Elasticsearch connector) keeps the search index updated.

---

### Q17. Your PostgreSQL database is running out of disk space. The largest table is 500GB but only has 200GB of actual data. What's happening?

**Answer:** The table has **bloat** — 300GB of dead tuples that VACUUM hasn't been able to reclaim, or has reclaimed but the space hasn't been returned to the OS.

**Diagnosis:**
```sql
-- Install pgstattuple extension
CREATE EXTENSION pgstattuple;
SELECT * FROM pgstattuple('large_table');
-- Shows: dead_tuple_count, dead_tuple_percent, free_space, free_percent

-- Or estimate using pg_stat_user_tables
SELECT relname, pg_size_pretty(pg_total_relation_size(relname::regclass)) AS total_size,
       n_dead_tup, n_live_tup, last_autovacuum, last_vacuum
FROM pg_stat_user_tables WHERE relname = 'large_table';
```

**Understanding the problem:**
- `VACUUM` (regular) marks dead tuple space as reusable by future inserts — but does NOT shrink the file on disk. The table stays 500GB.
- `VACUUM FULL` rewrites the entire table, reclaiming space to the OS. The table shrinks to ~200GB. **BUT** it takes an **exclusive lock** for the entire duration — the table is completely unavailable.

**Solutions:**

1. **For immediate space recovery (with downtime):**

   ```sql
   VACUUM FULL large_table;  -- Exclusive lock, rewrites table, returns space to OS
   ```

2. **For zero-downtime space recovery:**
   - Use `pg_repack` extension — rewrites the table online without exclusive lock:

     ```sql
     pg_repack --table large_table --no-superuser-check
     ```

3. **Prevention:**
   - Tune autovacuum to be more aggressive on this table:

     ```sql
     ALTER TABLE large_table SET (autovacuum_vacuum_scale_factor = 0.05,
                                   autovacuum_vacuum_cost_delay = 2);
     ```
   - Investigate why so many dead tuples: heavy UPDATE workload? Consider using `HOT` updates (Heap Only Tuples) if updates don't change indexed columns.
   - Partition the table — individual partitions are smaller and faster to vacuum/repack.

---

### Q18. A reporting query needs to read from a table that's being heavily updated by the application. In PostgreSQL, does the report see inconsistent data? What about in MySQL?

**Answer:**

**PostgreSQL (MVCC — Multi-Version Concurrency Control):**
- The report sees a **consistent snapshot** — readers never block writers and writers never block readers.
- Under **Read Committed** (default): each SQL statement sees data committed before the statement started. If the report is a single `SELECT`, it sees a consistent view. If it's multiple statements, each may see different committed states.
- Under **Repeatable Read**: the entire transaction sees data committed before the transaction started — even across multiple statements. Best for multi-query reports.
- Updates happening concurrently create new row versions (via xmin/xmax). The report's snapshot reads old versions — no blocking, no inconsistency.

**MySQL (InnoDB):**
- Also uses MVCC, similar behavior with consistent read snapshots.
- Default isolation is **Repeatable Read** (stricter than PostgreSQL's default).
- InnoDB keeps undo logs for old row versions. Long-running reports can cause undo log growth.

**Potential issues:**
1. **Long report transactions prevent VACUUM** (PostgreSQL) or undo log purge (MySQL) — dead tuples accumulate.
2. **Solution:** Run reports on a **read replica** — the primary handles writes without VACUUM interference, and the replica serves reads with slight lag.
3. **Timeouts:** Set `statement_timeout` for reports to prevent unbounded queries holding snapshots.

---

### Q19. You're designing a rate limiter for an API. You need to track: "each user can make 100 requests per minute." Which data structure in Redis would you use and why?

**Answer:** **Sliding window approach using Redis Sorted Set:**

```python
import redis, time
r = redis.Redis()

def is_rate_limited(user_id, limit=100, window_seconds=60):
    key = f"rate_limit:{user_id}"
    now = time.time()
    window_start = now - window_seconds
    
    pipe = r.pipeline()
    # Remove entries outside the window
    pipe.zremrangebyscore(key, 0, window_start)
    # Count entries in the window
    pipe.zcard(key)
    # Add current request
    pipe.zadd(key, {f"{now}:{uuid4()}": now})
    # Set expiry on the key
    pipe.expire(key, window_seconds)
    results = pipe.execute()
    
    request_count = results[1]  # zcard result
    return request_count >= limit
```

**Why Sorted Set:**
- Members are request timestamps (score = timestamp, member = unique ID).
- `ZREMRANGEBYSCORE` removes entries outside the sliding window — O(log N + M).
- `ZCARD` counts entries in the window — O(1).
- True sliding window: no boundary issues that fixed-window counters have.

**Alternatives:**
- **Simple counter (`INCR` + `EXPIRE`):** Fixed window (resets every minute). Problem: user can make 100 requests at 0:59 and 100 more at 1:01 — 200 in 2 seconds. The sliding window prevents this.
- **Token bucket (Redis string + Lua script):** Good for bursty traffic — allows bursts up to bucket capacity, then rate-limits. More complex but more flexible.
- **Leaky bucket:** Fixed output rate regardless of input burstiness. Good for smoothing traffic.

---

### Q20. A data pipeline writes 1M rows to PostgreSQL every hour. After 6 months, INSERT performance has degraded significantly. The table has 5 indexes. What's happening?

**Answer:** Multiple factors compound over time:

**1. Index maintenance overhead:**
- Every INSERT must update all 5 indexes. With 1M rows/hour × 5 indexes = 5M index operations/hour.
- As indexes grow larger, B-tree insertions require more page splits and tree rebalancing.
- Index size after 6 months: ~4.3B rows × 5 indexes. Each index may be 50–200GB depending on column types.

**2. Buffer pool pressure:**
- With massive indexes, the PostgreSQL buffer pool (`shared_buffers`) can no longer keep hot pages in memory. Inserts cause disk I/O for every index update.

**3. Checkpoint pressure:**
- More dirty pages = longer, more frequent checkpoints. During checkpoints, write performance degrades.

**Solutions:**

1. **Partition the table** by date (monthly range partitions). Each partition has its own indexes — much smaller, fit in memory. Old partitions can be detached and archived:

   ```sql
   CREATE TABLE events (id BIGINT, data JSONB, created_at TIMESTAMP) PARTITION BY RANGE (created_at);
   CREATE TABLE events_2024_01 PARTITION OF events FOR VALUES FROM ('2024-01-01') TO ('2024-02-01');
   ```

2. **Review the 5 indexes** — are all necessary? Use `pg_stat_user_indexes` to find unused indexes:

   ```sql
   SELECT indexrelname, idx_scan FROM pg_stat_user_indexes WHERE idx_scan = 0 AND schemaname = 'public';
   ```
   Drop unused indexes. Each dropped index saves ~20% of insert overhead (1/5).

3. **Use COPY instead of INSERT** for batch loading. COPY is significantly faster — it bypasses the SQL parser, uses bulk loading, and batches WAL writes.

4. **Disable indexes during load, then rebuild:**

   ```sql
   ALTER INDEX idx_name SET (disabled);  -- Not standard; instead:
   DROP INDEX idx_name;
   COPY events FROM '/data/file.csv';
   CREATE INDEX CONCURRENTLY idx_name ON events(column);
   ```

5. **Tune checkpoint and WAL settings:** `max_wal_size`, `checkpoint_completion_target`, `wal_buffers`.

---

### Q21. You're asked to implement a global counter that tracks total website visits across multiple application servers. How would you implement this with Redis?

**Answer:**

**Simple approach — Redis INCR (atomic increment):**
```python
import redis
r = redis.Redis()

# On each page view:
r.incr("total_visits")  # Atomic, thread-safe, O(1)

# Read the counter:
total = r.get("total_visits")  # "1523847"
```

**Why this works:**
- `INCR` is atomic — even with 100 app servers incrementing concurrently, no race conditions.
- O(1) operation, handles millions of increments per second.
- Single key, ~8 bytes of storage.

**For more granular analytics (visits per page per hour):**
```python
from datetime import datetime

page = "/products/shoes"
hour = datetime.utcnow().strftime("%Y-%m-%d-%H")

# Increment per-page counter
r.hincrby(f"visits:{hour}", page, 1)

# Get all page counts for an hour
r.hgetall(f"visits:{hour}")  # {"/products/shoes": "1523", "/home": "4521", ...}

# Set expiration (24 hours retention)
r.expire(f"visits:{hour}", 86400)
```

**Scaling concern — HyperLogLog for unique visitors:**
```python
# Count unique visitors (not total visits)
r.pfadd("unique_visitors:2024-03-15", user_id)

# Get approximate unique count (error < 1%, 12KB memory regardless of cardinality)
unique_count = r.pfcount("unique_visitors:2024-03-15")
```

**Architecture note:** For a production analytics system, don't call Redis on every page view. Instead: batch page views in the application (in-memory counter, flush every 5 seconds) → Kafka → aggregation → Redis/database. This reduces Redis operations from millions/sec to thousands/sec.

---

### Q22. Your team is migrating from MySQL to PostgreSQL. What are the key differences a developer should know about, specifically around data types and query behavior?

**Answer:**

**Critical differences:**

| Feature | MySQL | PostgreSQL |
|---------|-------|------------|
| Default isolation | Repeatable Read | Read Committed |
| Case sensitivity | Depends on collation (CI by default) | Case-sensitive by default |
| `UPSERT` | `INSERT ... ON DUPLICATE KEY UPDATE` | `INSERT ... ON CONFLICT DO UPDATE` |
| `LIMIT` | `LIMIT 10, 20` (offset, count) | `LIMIT 20 OFFSET 10` |
| Auto-increment | `AUTO_INCREMENT` | `SERIAL`, `BIGSERIAL`, or `GENERATED ALWAYS AS IDENTITY` |
| Boolean | `TINYINT(1)` | Native `BOOLEAN` |
| JSON | `JSON` (stored as text in 5.7) | `JSONB` (binary, indexable, much faster) |
| `GROUP BY` | Allows non-aggregated columns (pre-5.7) | Strict — all non-aggregated columns must be in GROUP BY |
| `0000-00-00` dates | Allowed in strict mode off | Not allowed — use NULL |
| `ENUM` | Column constraint | Separate type (`CREATE TYPE status AS ENUM(...)`) |
| `IF(cond, a, b)` | Supported | Use `CASE WHEN cond THEN a ELSE b END` |

**Migration gotchas:**
1. **Double-quoted identifiers:** MySQL uses backticks (`` `column` ``), PostgreSQL uses double quotes (`"column"`). Avoid reserved words as identifiers.
2. **String concatenation:** MySQL uses `CONCAT()`, PostgreSQL also supports `||` operator.
3. **Date functions:** `NOW()` in MySQL returns `DATETIME`, PostgreSQL returns `TIMESTAMP WITH TIME ZONE`. Use `CURRENT_TIMESTAMP`.
4. **Stored procedures:** PL/pgSQL syntax is very different from MySQL procedures. Expect a full rewrite.
5. **Auto-vacuum vs. OPTIMIZE TABLE:** PostgreSQL manages dead tuples with autovacuum (automatic). MySQL InnoDB doesn't have dead tuples in the same way.

---

### Q23. You have a table `events` with 1 billion rows partitioned by month. A query that should use partition pruning is scanning all partitions. What could be wrong?

**Answer:**

**Common reasons partition pruning fails:**

1. **Type mismatch in the WHERE clause:**

   ```sql
   -- Partition key is DATE, but filter uses a string without explicit cast
   WHERE event_date = '2024-03-15'  -- Works (implicit cast)
   WHERE event_date = '2024-03-15'::timestamp  -- Might not prune if partition is DATE
   ```
   Ensure the filter type exactly matches the partition key type.

2. **Function on the partition key:**

   ```sql
   WHERE DATE_TRUNC('month', event_date) = '2024-03-01'  -- Function prevents pruning
   WHERE event_date >= '2024-03-01' AND event_date < '2024-04-01'  -- Pruning works
   ```

3. **Using a subquery or variable:**

   ```sql
   WHERE event_date = (SELECT MAX(event_date) FROM events)  -- Runtime value, no static pruning
   ```
   PostgreSQL can do runtime pruning (Postgres 11+), but some cases still fail.

4. **Constraint exclusion not enabled:**

   ```sql
   SET constraint_exclusion = 'partition';  -- Should be 'partition' (default) or 'on'
   ```

5. **Join pushing partition filter down:**

   ```sql
   SELECT * FROM events e JOIN dim_date d ON e.event_date = d.date WHERE d.year = 2024;
   ```
   The optimizer may not push the date filter down to the events table for pruning. Fix: add explicit filter on `events`: `AND e.event_date >= '2024-01-01' AND e.event_date < '2025-01-01'`.

**Diagnosis:** `EXPLAIN` output shows `Append` with all partitions listed = no pruning. With pruning, only relevant partitions appear. Look for `Subplans Removed: N` indicating N partitions were pruned.

---

### Q24. A user reports that a SELECT query returns different results when run at different times, even though no data is being inserted or updated. What could cause this?

**Answer:** Several possible causes:

1. **Non-deterministic ORDER:** If the query lacks an `ORDER BY` clause (or has an ambiguous one), the database returns rows in whatever order it reads them — which can change based on parallel query plans, index usage changes, or buffer cache state.

   ```sql
   SELECT * FROM users LIMIT 10;  -- No ORDER BY: results can vary!
   SELECT * FROM users ORDER BY id LIMIT 10;  -- Deterministic
   ```

2. **Concurrent DELETE/UPDATE by another process:** Even though the user isn't modifying data, a background job or another user might be. Check `pg_stat_activity` for concurrent sessions.

3. **Materialized view staleness:** If the query hits a materialized view, results depend on when it was last refreshed.

4. **Non-deterministic functions:** `RANDOM()`, `NOW()`, `CURRENT_TIMESTAMP` in WHERE clauses produce different results each execution.

5. **Floating-point comparison issues:**

   ```sql
   WHERE amount = 19.99  -- Floating-point: might match sometimes, not others
   WHERE amount = 19.99::numeric  -- NUMERIC is exact
   ```

6. **READ COMMITTED isolation with concurrent changes:** If another transaction commits between two executions of the same query, Read Committed shows the newly committed data.

7. **Row-level security policies** that depend on session variables or time-based conditions.

**Debugging:** Run the query inside an explicit `REPEATABLE READ` transaction — if results are consistent within the transaction, the data is being modified by another process between runs.

---

### Q25. You need to store time-series data (IoT sensor readings: 100,000 sensors, one reading per second). PostgreSQL or a specialized time-series database? Justify your choice.

**Answer:**

**Scale calculation:** 100K sensors × 1 reading/sec × 86,400 sec/day = **8.64 billion rows/day**. At ~100 bytes/row = ~864 GB/day raw.

**At this scale: use a specialized time-series database — TimescaleDB (PostgreSQL extension) or ClickHouse.**

**TimescaleDB (my recommendation):**
- **It IS PostgreSQL** — you keep the full PostgreSQL ecosystem (joins, transactions, extensions, tools).
- **Hypertables:** Automatic time-based partitioning (chunks). Each chunk is a separate table optimized for the time range.
- **Compression:** 10–20x compression with columnar encoding for old chunks. 864 GB/day → ~50–80 GB/day compressed.
- **Continuous aggregates:** Materialized views that auto-update — precompute hourly/daily averages.
- **Retention policies:** Automatically drop chunks older than N days.
- **Architecture:**

  ```sql
  CREATE TABLE sensor_readings (
    time TIMESTAMPTZ NOT NULL,
    sensor_id INT,
    value DOUBLE PRECISION,
    quality SMALLINT
  );
  SELECT create_hypertable('sensor_readings', 'time', chunk_time_interval => INTERVAL '1 day');
  SELECT add_compression_policy('sensor_readings', INTERVAL '7 days');
  SELECT add_retention_policy('sensor_readings', INTERVAL '365 days');
  ```

**When plain PostgreSQL is enough:** <1,000 sensors, or readings at lower frequency (per minute, not per second). Partition by time, use BRIN indexes (tiny, perfect for append-only time-series data).

**When to use ClickHouse instead:** If the primary workload is analytical aggregation queries over billions of rows (not transactional), and you don't need PostgreSQL compatibility.

---

### Q26. Your database has a table with a `VARCHAR(255)` email column. Someone suggests changing it to `TEXT`. Does this affect storage or performance in PostgreSQL?

**Answer:** In PostgreSQL, **there is zero storage or performance difference** between `VARCHAR(255)` and `TEXT`.

**Why:**
- PostgreSQL stores both `VARCHAR(n)`, `VARCHAR`, and `TEXT` identically — as a variable-length `varlena` structure.
- The only difference is that `VARCHAR(255)` adds a length check constraint (rejects strings > 255 chars). `TEXT` has no length limit.
- There's a tiny CPU cost for the length check on INSERT/UPDATE — but it's negligible.

**This is PostgreSQL-specific!** In MySQL, `VARCHAR(255)` vs `TEXT` has real implications:
- MySQL `TEXT` is stored off-page (pointer in the row, data in overflow pages) — slower for row access.
- MySQL `VARCHAR(255)` is stored inline. And the max length affects index key size limits.

**Recommendation for PostgreSQL:**
- Use `TEXT` for most string columns — it's simpler and the length limit of `VARCHAR(255)` is arbitrary (why 255? Why not 260?).
- Add a `CHECK (length(email) <= 320)` constraint if you need a length limit — it's more explicit and the limit can be meaningful (320 is the RFC max for email).
- Use domain types for semantic types: `CREATE DOMAIN email AS TEXT CHECK (VALUE ~ '^[^@]+@[^@]+$');`

---

### Q27. Your PostgreSQL has 100 connections, and the application team is asking for 500. What's the problem with just setting `max_connections = 500`?

**Answer:** **Each PostgreSQL connection is a dedicated OS process.** 500 connections = 500 processes, each consuming:
- ~10MB of memory (work_mem, temp_buffers, etc.) → 5GB just for connection overhead.
- Context switching overhead — the OS scheduler struggles with 500+ active processes.
- Shared buffer contention — lock contention on shared data structures increases non-linearly.

**The real problem:** Most connections are idle most of the time. If 500 connections each send one query per second, you have 500 QPS — most databases can handle this. But 500 processes consuming memory and causing contention is the bottleneck.

**Solution: Connection pooler (PgBouncer or PgCat):**
```
Application (500 connections) → PgBouncer (pool of 50 connections) → PostgreSQL (50 connections)
```

**PgBouncer modes:**
- **Session pooling:** Connection assigned for the session duration (least aggressive).
- **Transaction pooling:** Connection assigned only during a transaction, returned to pool between transactions (most common, best efficiency).
- **Statement pooling:** Connection assigned per statement (most aggressive, but breaks multi-statement transactions).

**Configuration:**
```ini
[pgbouncer]
pool_mode = transaction
max_client_conn = 500       # Accept up to 500 app connections
default_pool_size = 50      # Only 50 real PostgreSQL connections
reserve_pool_size = 10      # Extra connections for bursts
```

**Result:** Application sees 500 connections, PostgreSQL manages only 50-60 — dramatically lower memory usage, less contention, better throughput.

---

### Q28. You need to implement a soft-delete pattern (records are marked as deleted but not physically removed). What are the trade-offs, and how do you implement it properly in PostgreSQL?

**Answer:**

**Implementation:**
```sql
ALTER TABLE orders ADD COLUMN deleted_at TIMESTAMP DEFAULT NULL;
CREATE INDEX idx_orders_active ON orders (id) WHERE deleted_at IS NULL;  -- Partial index

-- "Delete"
UPDATE orders SET deleted_at = NOW() WHERE id = 123;

-- Query (always exclude soft-deleted)
SELECT * FROM orders WHERE deleted_at IS NULL;

-- Create a view for convenience
CREATE VIEW active_orders AS SELECT * FROM orders WHERE deleted_at IS NULL;
```

**Trade-offs:**

| Pro | Con |
|-----|-----|
| Easy undo/recovery | Every query needs `WHERE deleted_at IS NULL` — easy to forget |
| Audit trail preserved | Table grows forever — soft-deleted rows accumulate |
| Referential integrity maintained | Index bloat — indexes include deleted rows unless using partial indexes |
| Historical queries possible | Complicates UNIQUE constraints (deleted + active can conflict) |

**Handling UNIQUE constraints with soft delete:**
```sql
-- Problem: Two rows with same email (one deleted, one active) violate UNIQUE
-- Solution: Partial unique index
CREATE UNIQUE INDEX idx_unique_email_active ON users (email) WHERE deleted_at IS NULL;
-- Only enforces uniqueness among non-deleted rows
```

**Best practices:**
1. **Use a view** (`active_orders`) so developers don't forget the filter.
2. **Partial indexes** on `WHERE deleted_at IS NULL` — keeps indexes small and fast.
3. **Archival process:** Periodically move soft-deleted rows older than N days to an archive table, then physically delete from the main table.
4. **Row-Level Security alternative:** Instead of views, use RLS to automatically hide deleted rows.
5. **Consider the query ratio:** If 99% of queries need active records only, soft-delete + partial indexes is efficient. If you frequently query deleted records, the overhead is lower.

---

### Q29. You're tasked with building a text-based audit log for a PostgreSQL database — every INSERT, UPDATE, DELETE on critical tables must be logged with before/after values. How do you implement this?

**Answer:**

**Implementation using trigger-based audit logging:**

```sql
-- Audit log table
CREATE TABLE audit_log (
  audit_id BIGSERIAL PRIMARY KEY,
  table_name VARCHAR NOT NULL,
  operation VARCHAR(10) NOT NULL, -- INSERT, UPDATE, DELETE
  row_id TEXT,
  old_values JSONB,
  new_values JSONB,
  changed_by VARCHAR DEFAULT current_user,
  changed_at TIMESTAMPTZ DEFAULT NOW(),
  application_context JSONB  -- optional: request_id, IP, etc.
);

-- Generic audit trigger function
CREATE OR REPLACE FUNCTION audit_trigger_fn() RETURNS TRIGGER AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    INSERT INTO audit_log (table_name, operation, row_id, new_values)
    VALUES (TG_TABLE_NAME, 'INSERT', NEW.id::text, to_jsonb(NEW));
    RETURN NEW;
  ELSIF TG_OP = 'UPDATE' THEN
    INSERT INTO audit_log (table_name, operation, row_id, old_values, new_values)
    VALUES (TG_TABLE_NAME, 'UPDATE', NEW.id::text, to_jsonb(OLD), to_jsonb(NEW));
    RETURN NEW;
  ELSIF TG_OP = 'DELETE' THEN
    INSERT INTO audit_log (table_name, operation, row_id, old_values)
    VALUES (TG_TABLE_NAME, 'DELETE', OLD.id::text, to_jsonb(OLD));
    RETURN OLD;
  END IF;
END;
$$ LANGUAGE plpgsql;

-- Attach to critical tables
CREATE TRIGGER audit_orders AFTER INSERT OR UPDATE OR DELETE ON orders
FOR EACH ROW EXECUTE FUNCTION audit_trigger_fn();
```

**Performance considerations:**
- Every DML operation now writes two rows (data table + audit table) — ~50% write overhead.
- Partition the audit table by month — keep it manageable, archive old partitions.
- Use `AFTER` trigger (not `BEFORE`) — audit happens after the data change succeeds.
- For high-throughput tables, consider **asynchronous audit**: write to a queue (pg_notify → listener → audit table) or use logical replication to capture changes externally.

**Alternative: pgAudit extension** — provides statement-level and object-level audit logging via PostgreSQL's logging infrastructure. Better for compliance (logs to PostgreSQL log files), but doesn't capture before/after row values as easily.

---

### Q30. You're designing a caching strategy using Redis for a PostgreSQL-backed application. How do you handle cache invalidation — specifically, how do you prevent stale data?

**Answer:**

**Cache invalidation strategies (in order of complexity):**

**1. Cache-Aside (Lazy Loading) with TTL:**
```python
def get_user(user_id):
    # Try cache first
    cached = redis.get(f"user:{user_id}")
    if cached:
        return json.loads(cached)
    # Cache miss — read from DB
    user = db.query("SELECT * FROM users WHERE id = %s", user_id)
    # Populate cache with TTL
    redis.setex(f"user:{user_id}", 300, json.dumps(user))  # 5 min TTL
    return user
```
- **Staleness window:** Up to TTL duration (5 minutes). Acceptable for most read-heavy cases.
- **Cache miss storm:** If TTL expires and 100 requests hit simultaneously, all go to DB. Fix: use a lock (Redis `SETNX`) so only one request fetches from DB.

**2. Write-Through (Immediate Invalidation):**
```python
def update_user(user_id, data):
    db.execute("UPDATE users SET ... WHERE id = %s", user_id)
    redis.delete(f"user:{user_id}")  # Invalidate on write
    # OR: redis.setex(f"user:{user_id}", 300, json.dumps(data))  # Update cache
```
- **Delete vs. update cache:** Prefer delete — the next read will fetch fresh data. Updating the cache risks inconsistency if the DB write fails after the cache update.

**3. CDC-Based Invalidation (Best for consistency):**
```
PostgreSQL → Debezium (CDC) → Kafka → Consumer → Redis delete/update
```
- Any change to PostgreSQL (from any source — application, migration, manual fix) automatically invalidates the cache.
- Slight delay (milliseconds to seconds) but covers all mutation paths.
- No application code changes needed for invalidation.

**4. Pub/Sub Invalidation (Multi-instance):**
```python
# On update:
redis.publish("cache_invalidation", json.dumps({"key": f"user:{user_id}"}))
# All app instances subscribe and delete their local caches
```

**My recommendation:** Cache-Aside with TTL for most cases (simple, predictable). Add Write-Through invalidation for frequently updated, consistency-sensitive data. Use CDC for critical data where stale cache is unacceptable.

## Review questions

**1. What does the outer ordering do?**

The window defines calculation order. The final ORDER BY specifies presentation order.

**2. Why specify ROWS?**

It advances one row at a time. A range ending at the current value can include all peers if the ordering is tied.

**3. What if balances belong to separate accounts?**

Partition the window by account and order events within each partition.
