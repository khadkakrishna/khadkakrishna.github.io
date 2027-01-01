# MVCC (PostgreSQL)

> **TLDR:** Multi-Version Concurrency Control (MVCC) allows PostgreSQL to handle concurrent reads and writes without blocking by maintaining multiple versions of each row, so readers see consistent snapshots while writers modify data independently.

## Description

- MVCC (Multi-Version Concurrency Control) is the foundational concurrency mechanism in PostgreSQL, allowing multiple transactions to read and write data concurrently without blocking each other
- Instead of using locks to prevent readers from seeing in-progress writes, MVCC creates multiple physical versions of each row
- Readers see a consistent snapshot of the data as it existed at a specific point in time, while writers create new row versions without disturbing existing ones
- The core mechanism works through transaction IDs (XIDs) and visibility rules -- each transaction gets a monotonically increasing XID stamped in the row's `xmin` field on insert and `xmax` field on delete or update
- A transaction can see a row version only if the `xmin` transaction has committed and the `xmax` transaction has not committed (from the reading transaction's snapshot perspective)
- Reads never block writes, and writes never block reads -- a long-running analytical query can scan a large table while concurrent transactions modify rows, seeing a perfectly consistent snapshot
- This is why PostgreSQL can serve mixed OLTP/OLAP workloads better than many databases: analytical queries do not interfere with transactional operations
- The cost of MVCC is dead tuples -- every update creates a new row version and makes the old one invisible, and every delete makes a row invisible
- These dead row versions still occupy physical space in the table and its indexes, causing bloat that degrades query performance and wastes disk space
- VACUUM is the process that reclaims this space by removing dead tuples no longer visible to any active transaction
- Transaction ID wraparound is a critical operational concern: PostgreSQL uses 32-bit XIDs (approximately 4 billion possible values), and when the counter approaches its maximum, old committed transactions would appear to be in the future
- To prevent this, PostgreSQL requires periodic anti-wraparound VACUUM operations that freeze old row versions; if these fall far enough behind, PostgreSQL will shut down to prevent data corruption

## Types / Categories

- **Snapshot isolation** gives each transaction a consistent view of the database as of the transaction's start time; the default behavior in PostgreSQL's Repeatable Read mode.
- **Statement-level snapshots** (Read Committed) give each SQL statement within a transaction a fresh snapshot, allowing it to see data committed since the transaction began.
- **Serializable snapshot isolation (SSI)** extends snapshot isolation with predicate lock tracking to detect and prevent serialization anomalies.
- **Optimistic concurrency control** is conceptually related to MVCC; transactions proceed without locking and are validated at commit time, with conflicts causing aborts.
- **Pessimistic locking** is the alternative to MVCC, where readers acquire locks that block writers; used by some databases (SQL Server's default mode) but not PostgreSQL's default behavior.

## Key Concepts

- **Transaction IDs (XIDs)** are assigned to each transaction and stamped on row versions via `xmin` (creating transaction) and `xmax` (deleting transaction) fields. Every row in every table carries these hidden system columns. The XID system is the clock by which PostgreSQL determines temporal ordering of transactions.

- **Snapshot isolation** gives each transaction a view of the database as it existed at a specific point in time, ignoring changes made by concurrent transactions. The snapshot records which transactions were in-progress at snapshot creation time. Any rows created or modified by those in-progress transactions are invisible, even if they commit before the reading transaction completes.

- **Tuple versioning** means that UPDATE creates a new physical row version rather than modifying in place, and DELETE marks the old version as invisible to future transactions. An UPDATE of a single column in a row with 20 columns creates an entirely new copy of the row. This is why PostgreSQL tables with frequent updates can grow faster than expected -- HOT (Heap-Only Tuple) updates mitigate this when the update does not modify indexed columns.

- **Visibility rules** determine which row version a transaction can see based on its snapshot and the xmin/xmax of each tuple. The rules are: a row is visible if its xmin transaction committed before the snapshot AND (its xmax is not set OR its xmax transaction has not committed from the snapshot's perspective). These rules are evaluated for every row access, making them performance-critical.

- **VACUUM** reclaims storage occupied by dead tuples (row versions no longer visible to any transaction), preventing table and index bloat. Autovacuum runs VACUUM automatically based on table modification thresholds, but busy tables may need more aggressive autovacuum settings. Monitoring dead tuple counts and autovacuum activity is essential for production PostgreSQL operations.

- **Transaction ID wraparound** is a critical maintenance concern: PostgreSQL's 32-bit XID space requires periodic VACUUM to prevent data loss. When a table's oldest unfrozen XID approaches the 2-billion transaction threshold, PostgreSQL forces increasingly aggressive anti-wraparound vacuums. If the situation is not resolved, PostgreSQL will refuse new transactions to prevent wraparound corruption. Monitoring `age(datfrozenxid)` at the database level is a critical health check.

## Diagram

An UPDATE creates a new row version while a concurrent reader keeps seeing the old version from its snapshot, and VACUUM later reclaims the dead tuple.

```mermaid
sequenceDiagram
    participant R as Reader txn 100
    participant H as Heap page
    participant W as Writer txn 101
    participant V as VACUUM
    R->>H: BEGIN REPEATABLE READ, snapshot at xid 100
    W->>H: UPDATE row, old version gets xmax 101
    W->>H: insert new version with xmin 101
    W->>H: COMMIT
    R->>H: SELECT row
    H-->>R: old version, xmin 101 is not visible to snapshot
    R->>H: COMMIT
    V->>H: old version invisible to all transactions
    H-->>V: dead tuple space reclaimed
```

## Sample Code

This two-session SQL walkthrough exposes the hidden xmin and xmax columns and shows snapshot isolation and dead tuples in action.

```sql
CREATE TABLE acct (id int PRIMARY KEY, balance int);
INSERT INTO acct VALUES (1, 100);

-- Session A: take a snapshot and read
BEGIN ISOLATION LEVEL REPEATABLE READ;
SELECT xmin, xmax, balance FROM acct WHERE id = 1;   -- e.g. xmin=800, xmax=0, 100

-- Session B: update and commit while A is still open
UPDATE acct SET balance = 50 WHERE id = 1;           -- writes a NEW tuple version, no blocking

-- Session A: still sees the old version from its snapshot
SELECT xmin, xmax, balance FROM acct WHERE id = 1;   -- same row as before, balance 100
COMMIT;
SELECT xmin, xmax, balance FROM acct WHERE id = 1;   -- now sees xmin=801, balance 50

-- The old version is a dead tuple until VACUUM reclaims it
SELECT n_live_tup, n_dead_tup, last_autovacuum
FROM pg_stat_user_tables WHERE relname = 'acct';
VACUUM (VERBOSE) acct;

-- Health check: how close is each database to XID wraparound (limit is ~2 billion)?
SELECT datname, age(datfrozenxid) AS xid_age
FROM pg_database
ORDER BY xid_age DESC;

-- Long-running transactions hold back VACUUM, so find them
SELECT pid, now() - xact_start AS duration, state, query
FROM pg_stat_activity
WHERE xact_start IS NOT NULL
ORDER BY duration DESC LIMIT 5;
```

## Keep a snapshot alive

Represent each committed version by an inclusive start and exclusive end. An older reader can still see a value that has already been replaced for new readers. This model omits in-progress transactions.

```python
versions = [(2, 6, "old"), (6, float("inf"), "new")]
for snap in (4, 6, 9):
    print([v for start, end, v in versions if start <= snap < end])
```

```text
['old']
['new']
['new']
```

## Common Interview Questions

- How does MVCC allow reads and writes to occur concurrently without blocking?
- What are dead tuples, and why does VACUUM need to clean them up?
- Explain the visibility rules that determine which row version a transaction sees.
- What is transaction ID wraparound, and why is it dangerous in PostgreSQL?
- How does PostgreSQL's MVCC implementation differ from Oracle's or MySQL's?

## Real-World Examples

- **Instagram's VACUUM challenges:** Instagram's massive PostgreSQL deployment requires carefully tuned autovacuum settings because their high-write tables generate millions of dead tuples per hour. They monitor dead tuple ratios and vacuum lag as key operational metrics.
- **Crunchy Data's MVCC monitoring:** Crunchy Data (a PostgreSQL managed service provider) provides tools and dashboards that visualize MVCC health metrics: dead tuple counts, vacuum progress, XID age, and table bloat. These metrics are the foundation of proactive PostgreSQL operations.
- **GitLab's XID wraparound incident:** GitLab publicly documented a near-miss with XID wraparound where a long-running transaction prevented VACUUM from reclaiming old XIDs. The incident led to improved monitoring and operational procedures that they shared with the community.

## Review questions

**1. Why retain the old row after commit six?**

Snapshot four still needs it. Reclaiming it early changes an existing reader’s view.

**2. Does snapshot visibility prevent write skew?**

No. Two transactions can update different rows based on a shared predicate. Protect the invariant separately.

## Useful Links

- [PostgreSQL Documentation — Concurrency Control (MVCC)](https://www.postgresql.org/docs/current/mvcc.html)
- [PostgreSQL Documentation — Routine Vacuuming](https://www.postgresql.org/docs/current/routine-vacuuming.html)
- [Wikipedia — Multiversion Concurrency Control](https://en.wikipedia.org/wiki/Multiversion_concurrency_control)
- [Crunchy Data — PostgreSQL MVCC Explained](https://www.crunchydata.com/blog/postgres-mvcc-explained)
- [PostgreSQL Wiki — MVCC Internals](https://wiki.postgresql.org/wiki/MVCC)
