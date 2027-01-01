# Online Indexing (PostgreSQL)

> **TLDR:** Online indexing creates or rebuilds database indexes without blocking concurrent reads and writes, using PostgreSQL's CREATE INDEX CONCURRENTLY to avoid the exclusive locks that standard index creation requires, making it essential for operating production databases.

## Description

- In a production database, standard `CREATE INDEX` acquires an exclusive lock on the table, blocking all reads and writes until the index is fully built
- For large tables with millions or billions of rows, this can take minutes to hours, causing extended outages
- Online indexing solves this by building the index in the background while the table remains fully operational
- PostgreSQL's `CREATE INDEX CONCURRENTLY` works by scanning the table twice: the first scan reads all existing rows and builds the index structure while concurrent transactions continue normally
- The second scan captures any changes made during the first scan and adds them to the index; during both scans, only lightweight locks (ShareUpdateExclusiveLock) are held
- The tradeoff is significant: concurrent index builds take approximately twice as long as standard builds, consume more CPU and I/O, and can fail under certain conditions
- If the build fails (e.g., due to a unique constraint violation or deadlock), the index is left in an "invalid" state that must be explicitly dropped before retrying -- there is no automatic cleanup
- `REINDEX CONCURRENTLY` (PostgreSQL 12+) addresses rebuilding existing indexes without blocking, solving the problem of indexes that accumulate bloat from MVCC dead tuples and page splits
- It builds a new version of the index alongside the old one, then swaps them atomically, which is essential for maintaining index performance in long-running production databases
- Operational best practices include monitoring progress via `pg_stat_progress_create_index`, checking for invalid indexes via `pg_index.indisvalid`, scheduling builds during low-traffic periods, and testing on staging first

## When to Use / When to Avoid

- **Use** CREATE INDEX CONCURRENTLY whenever creating an index on a production table that serves live traffic.
- **Use** REINDEX CONCURRENTLY to rebuild bloated indexes in production without downtime.
- **Avoid** concurrent indexing when speed is more important than availability (e.g., during a maintenance window with the application offline).
- **Avoid** concurrent indexing for initial data loads on empty tables, where standard CREATE INDEX is faster and simpler.
- **Be cautious** with unique indexes built concurrently, as pre-existing duplicate values can cause the build to fail and leave an invalid index.

## Key Concepts

- **CREATE INDEX CONCURRENTLY** scans the table twice (once to build the initial index, once to capture changes made during the first scan) without holding an exclusive lock. The first scan builds the index from the current table state. The second scan processes all tuples that were inserted, updated, or deleted during the first scan. Both scans use a ShareUpdateExclusiveLock, which is compatible with normal DML operations.

- **Trade-offs** include longer build times, higher resource consumption, and the possibility of a failed build leaving an invalid index that must be dropped and retried. A concurrent build typically takes 2-3x longer than a standard build. It also generates more WAL (because the index is built while the table is being modified) and uses more temporary disk space.

- **REINDEX CONCURRENTLY** (PostgreSQL 12+) rebuilds an existing index without blocking, useful for eliminating index bloat in production. It creates a new index with a temporary name, builds it concurrently, then swaps it with the old index in a brief metadata-only lock. The old index is dropped automatically after the swap.

- **Invalid indexes** can result from a failed concurrent build; they must be detected via `pg_index.indisvalid` and manually dropped. The query `SELECT indexrelid::regclass, indisvalid FROM pg_index WHERE NOT indisvalid` finds all invalid indexes. Invalid indexes are not used for queries but are still maintained during writes, wasting resources. They should be dropped promptly and the build retried.

- **Lock monitoring** during online index builds is important because the process still takes brief ShareUpdateExclusiveLock locks that can conflict with other DDL operations. If another session tries to run ALTER TABLE or another CREATE INDEX CONCURRENTLY on the same table, it will block. Monitoring `pg_locks` during index builds helps identify these conflicts.

- **Operational best practices** include building indexes during low-traffic periods, monitoring `pg_stat_progress_create_index` for progress, and testing on staging first. The progress view shows the build phase (initializing, building index, validating), the number of tuples processed, and the total number of tuples. For large tables, this information is essential for estimating completion time and detecting stalls.

## Diagram

A concurrent index build moves through scan phases while writes continue, and a failure leaves an invalid index that must be dropped before retrying.

```mermaid
stateDiagram-v2
    [*] --> FirstScan
    FirstScan: Scan 1 builds index from a snapshot
    FirstScan --> WaitOlder: scan done
    WaitOlder: Wait for older transactions
    WaitOlder --> SecondScan: no old snapshots left
    SecondScan: Scan 2 adds rows changed during scan 1
    SecondScan --> Valid: validation passes
    FirstScan --> Invalid: error or cancel
    SecondScan --> Invalid: unique violation or deadlock
    Invalid: indisvalid is false
    Invalid --> Dropped: DROP INDEX
    Dropped --> FirstScan: retry build
    Valid --> [*]
```

## Sample Code

These statements build an index without blocking writes, watch progress, clean up invalid leftovers, and rebuild a bloated index online.

```sql
-- Build without blocking reads or writes (cannot run inside a transaction block)
CREATE INDEX CONCURRENTLY idx_orders_customer_created
    ON orders (customer_id, created_at);

-- In another session: watch progress (phases: building index, validating, waiting)
SELECT phase, blocks_done, blocks_total, tuples_done, tuples_total
FROM pg_stat_progress_create_index;

-- A failed build leaves an INVALID index that still slows writes
SELECT indexrelid::regclass AS index_name, indisvalid
FROM pg_index
WHERE NOT indisvalid;

DROP INDEX CONCURRENTLY IF EXISTS idx_orders_customer_created;   -- then retry the CREATE

-- Unique indexes fail if duplicates already exist, so check first
SELECT email, count(*) FROM users GROUP BY email HAVING count(*) > 1;
CREATE UNIQUE INDEX CONCURRENTLY idx_users_email ON users (email);

-- Rebuild a bloated index online (PostgreSQL 12+): builds a new copy, swaps, drops the old
REINDEX INDEX CONCURRENTLY idx_orders_customer_created;

-- Fail fast instead of queueing behind a long transaction and blocking others
SET lock_timeout = '5s';
```

## Can the index build catch up

During a backfill, concurrent writes accumulate changes for the new index. Measure the rate of applying changes after the scan. Readers should switch only once the index is consistent with the required snapshot.

```python
from math import ceil
backlog = 120 * 400
for apply_rate in [350, 600]:
    spare = apply_rate - 400
    print(ceil(backlog / spare) if spare > 0 else "falling behind")
```

```text
falling behind
240
```

## Common Interview Questions

- Why is CREATE INDEX CONCURRENTLY necessary in production, and how does it differ from standard CREATE INDEX?
- What happens if a concurrent index build fails, and how do you recover?
- How does REINDEX CONCURRENTLY help with index bloat, and when would you use it?
- What monitoring would you put in place when building a large index concurrently on a production database?
- Describe the lock compatibility of CREATE INDEX CONCURRENTLY. What operations can and cannot run simultaneously?

## Real-World Examples

- **GitLab's migration practices:** GitLab documents their database migration guidelines, which mandate CREATE INDEX CONCURRENTLY for all index additions on production tables. Their CI pipeline checks for non-concurrent index creation and blocks the migration if detected.
- **Heroku PostgreSQL:** Heroku's managed PostgreSQL documentation recommends CREATE INDEX CONCURRENTLY as the default for all production index operations and provides guidance on handling invalid indexes from failed builds.
- **Crunchy Data's maintenance automation:** Crunchy Data's PostgreSQL operator includes automated REINDEX CONCURRENTLY jobs that detect and rebuild bloated indexes based on configurable bloat thresholds, reducing the operational burden of index maintenance.

## Review questions

**1. Why can a finished scan still leave an unusable index?**

Writes made during the scan can be missing from the new structure.

**2. What helps if the gap keeps growing?**

Schedule during lower write volume or increase replay throughput within the database’s I/O budget.

## Useful Links

- [PostgreSQL Documentation — CREATE INDEX (CONCURRENTLY)](https://www.postgresql.org/docs/current/sql-createindex.html#SQL-CREATEINDEX-CONCURRENTLY)
- [PostgreSQL Documentation — REINDEX (CONCURRENTLY)](https://www.postgresql.org/docs/current/sql-reindex.html)
- [PostgreSQL Documentation — Progress Reporting](https://www.postgresql.org/docs/current/progress-reporting.html#CREATE-INDEX-PROGRESS-REPORTING)
- [Crunchy Data — Online Index Operations in PostgreSQL](https://www.crunchydata.com/blog)
