# Query Planning (PostgreSQL)

> **TLDR:** PostgreSQL's query planner evaluates multiple execution strategies for each SQL query and selects the plan with the lowest estimated cost, and understanding how it works enables engineers to write performant queries and diagnose slow ones.

## Description

- The query planner (also called the query optimizer) is the brain of PostgreSQL's query execution engine
- When a SQL query is submitted, the planner evaluates many possible execution strategies -- which indexes to use, which join algorithm to apply, in what order to process tables -- and selects the plan with the lowest estimated cost
- This cost-based optimization allows developers to write declarative SQL ("what I want") and trust the database to figure out the most efficient retrieval method ("how to get it")
- Understanding the query planner is essential for performance tuning; when a query is slow, the first step is always to examine its execution plan using EXPLAIN or EXPLAIN ANALYZE
- EXPLAIN shows the estimated plan without executing the query, while EXPLAIN ANALYZE executes it and shows actual execution times, row counts, and loop iterations
- Comparing estimated vs. actual values reveals when the planner's statistics are stale or misleading, which is often the root cause of poor query performance
- The planner's decisions are based on a cost model that considers sequential disk reads, random disk reads, CPU processing per tuple, and tuple counts at each stage
- These estimates rely on statistics in `pg_statistic`, gathered by ANALYZE (run automatically by autovacuum), including histograms, most-common values, null fractions, and physical-logical row correlation
- When statistics are inaccurate the planner makes suboptimal choices
- PostgreSQL supports three join algorithms: nested loop (good for small tables or indexed lookups), hash join (good for large unsorted tables), and merge join (good for large pre-sorted tables)
- For queries joining many tables, possible join orders grow factorially; PostgreSQL uses dynamic programming (up to ~12 tables) and the Genetic Query Optimizer (GEQO) for larger join counts
- The planner decides whether to use an index based on query predicates, column coverage, and estimated selectivity
- If a query is expected to return a large fraction of the table, the planner may choose a sequential scan over an index scan because sequential I/O is faster than random I/O -- this is why adding an index does not always speed up a query

## Types / Categories

- **Sequential Scan (Seq Scan)** reads every row in the table; fastest when a large fraction of rows match or the table is small.
- **Index Scan** uses a B-tree (or other) index to find matching rows, then fetches each row from the heap; best for highly selective queries.
- **Index-Only Scan** reads data directly from the index without touching the table heap; requires a covering index and sufficiently recent VACUUM.
- **Bitmap Heap Scan** combines multiple index results into a bitmap, then reads matching pages from the heap; efficient for medium-selectivity queries.
- **Hash Join** builds a hash table from the smaller input and probes it with the larger input; optimal for equi-joins on large unsorted datasets.
- **Merge Join** merges two pre-sorted inputs; efficient when both inputs are already sorted or can be cheaply sorted via index.

## Key Concepts

- **EXPLAIN and EXPLAIN ANALYZE** are the primary tools for inspecting query plans: EXPLAIN shows the estimated plan, while EXPLAIN ANALYZE executes the query and shows actual timings and row counts. The gap between "Rows (estimated)" and "Rows (actual)" is the most important signal in EXPLAIN ANALYZE output. Large discrepancies indicate stale statistics or correlation issues that cause the planner to choose the wrong plan.

- **Cost model** estimates the total work for each plan based on disk I/O, CPU processing, and tuple counts, using statistics gathered by ANALYZE. The cost is expressed in arbitrary units (typically based on sequential page reads = 1.0, random page reads = 4.0). While the absolute numbers are not directly meaningful, comparing costs between alternative plans reveals which is expected to be cheapest.

- **Statistics and pg_statistic** store column-level histograms, most-common values, and null fractions that the planner uses to estimate selectivity and row counts. If a column has 100 distinct values and the query filters on one of them, the planner estimates 1% selectivity. More accurate statistics (increased via `ALTER TABLE SET STATISTICS`) improve planner decisions for columns with skewed distributions.

- **Join strategies** (nested loop, hash join, merge join) are chosen based on table sizes, available indexes, and sort order; each excels in different scenarios. Nested loop is best for small inner tables or indexed lookups. Hash join is the default for large equi-joins. Merge join works well when inputs are pre-sorted. The planner also considers join order, as different orderings can produce dramatically different costs.

- **Index selection** depends on query predicates, column statistics, and the correlation between physical row order and index order. If the physical table order closely matches the index order (high correlation), index scans are cheap because they read pages sequentially. Low correlation means random I/O, which may be slower than a sequential scan for low-selectivity queries.

- **Plan node types** include Seq Scan, Index Scan, Bitmap Heap Scan, Hash Join, Merge Join, Sort, Aggregate, and many others that combine to form the execution tree. Understanding these node types is essential for reading EXPLAIN output. Each node has its own cost, timing, and row count, and the tree structure shows how data flows from table reads to the final result.

## Diagram

The planner generates candidate plans, prices each one using table statistics, and hands only the cheapest plan to the executor.

```mermaid
flowchart LR
    Q["SQL text"] --> P["Parser"]
    P --> RW["Rewriter"]
    RW --> PL["Planner"]
    ST[("pg_statistic from ANALYZE")] --> PL
    PL --> C1["Plan A: Seq Scan, cost 1450"]
    PL --> C2["Plan B: Index Scan, cost 8.4"]
    PL --> C3["Plan C: Bitmap Scan, cost 120"]
    C1 --> PICK{"Lowest estimated cost"}
    C2 --> PICK
    C3 --> PICK
    PICK --> EX["Executor"]
    EX --> OUT["Result rows"]
```

## Sample Code

This session shows how to inspect a plan, compare estimated and actual row counts, and fix bad estimates with better statistics.

```sql
-- Refresh statistics so the cost model sees current data
ANALYZE orders;

-- Run the query and compare "rows=" (estimate) with "actual ... rows=" per node
EXPLAIN (ANALYZE, BUFFERS)
SELECT o.id, c.name
FROM orders o
JOIN customers c ON c.id = o.customer_id
WHERE o.status = 'pending' AND o.created_at > now() - interval '7 days';

-- Inspect what the planner knows about a column
SELECT attname, n_distinct, most_common_vals, correlation
FROM pg_stats
WHERE tablename = 'orders' AND attname = 'status';

-- Skewed column: collect a bigger histogram and MCV list
ALTER TABLE orders ALTER COLUMN status SET STATISTICS 1000;

-- Correlated columns: tell the planner they are not independent
CREATE STATISTICS orders_country_city (dependencies)
    ON country, city FROM orders;
ANALYZE orders;

-- Diagnostic only: discourage seq scans to see the cost of the alternative plan
SET enable_seqscan = off;
EXPLAIN SELECT * FROM orders WHERE status = 'pending';
RESET enable_seqscan;

-- Log plans of slow queries automatically (postgresql.conf or session)
LOAD 'auto_explain';
SET auto_explain.log_min_duration = '500ms';
```

## Spot a cardinality estimation error

A planner treats two filters as independent. In a shop where all premium orders use express delivery, multiplying their marginal frequencies underestimates the joint result. That error can multiply across joins.

```python
orders = 100000
premium, express = 0.1, 0.2
print(round(orders * premium * express), round(orders * premium))
```

```text
2000 10000
```

## Common Interview Questions

- How would you diagnose a slow query in PostgreSQL using EXPLAIN ANALYZE?
- When would the query planner choose a sequential scan over an index scan, even when an index exists?
- What causes the planner's row count estimates to be wrong, and how would you fix it?
- Compare nested loop join, hash join, and merge join. When is each one preferred?
- How do stale statistics affect query performance, and how does autovacuum help?

## Real-World Examples

- **pgMustard:** pgMustard is a tool that analyzes PostgreSQL EXPLAIN output and highlights performance issues, such as incorrect row estimates, missing indexes, and inefficient join strategies. It is used by database teams to systematically optimize slow queries.
- **Auto Explain at scale:** Companies like Datadog and PlanetScale use PostgreSQL's `auto_explain` module to automatically log execution plans for slow queries, enabling performance analysis without manually running EXPLAIN on individual queries.
- **Citus distributed query planning:** Citus (distributed PostgreSQL) extends the query planner to handle distributed queries across shards. It must decide whether to push a query to individual shards, merge results from multiple shards, or pull data to the coordinator for processing.

## Review questions

**1. How large is the error?**

The estimate is 2,000 rows for 10,000 actual matches. Repeated index probes may cost five times the estimate.

**2. Where should investigation start?**

Compare estimated and observed rows from the leaves upward and inspect the first large discrepancy.

## Useful Links

- [PostgreSQL Documentation — Using EXPLAIN](https://www.postgresql.org/docs/current/using-explain.html)
- [PostgreSQL Documentation — Planner/Optimizer](https://www.postgresql.org/docs/current/planner-optimizer.html)
- [Use The Index, Luke — Execution Plans](https://use-the-index-luke.com/sql/explain-plan)
- [pgMustard — Understanding PostgreSQL EXPLAIN Output](https://www.pgmustard.com/)
- [Dalibo — PostgreSQL EXPLAIN Visualizer (PEV)](https://explain.dalibo.com/)
