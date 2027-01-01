# Database Locking and Isolation (PostgreSQL)

> **TLDR:** Database locking and isolation levels control how concurrent transactions interact, preventing data corruption while balancing consistency guarantees against concurrency throughput -- choosing the right isolation level is a critical design tradeoff.

## Description

- Concurrent access is the central challenge of database systems -- when multiple transactions read and write the same data simultaneously, the database must prevent corruption while allowing as much concurrency as possible
- Locking and isolation levels are the mechanisms PostgreSQL uses to achieve this balance, built on top of its MVCC (Multi-Version Concurrency Control) system
- Isolation levels define the visibility rules between concurrent transactions; PostgreSQL implements three of the four SQL standard levels (treating Read Uncommitted as Read Committed)
- Read Committed (the default) ensures each statement sees only data committed before that statement began; Repeatable Read ensures all statements see a consistent snapshot from the transaction's start; Serializable provides the strongest guarantee where transactions behave as if executed one at a time
- Each isolation level prevents progressively more concurrency anomalies but at increasing performance cost
- Read Committed allows non-repeatable reads and phantom reads; Repeatable Read prevents these but can still produce serialization anomalies in rare cases; Serializable prevents all anomalies but uses predicate locking that can cause more transaction aborts
- Row-level locks are the workhorse of concurrency control: `SELECT ... FOR UPDATE` acquires an exclusive lock on selected rows, and `SELECT ... FOR SHARE` acquires a shared lock that allows other readers but blocks writers
- These locks are essential for patterns like "read a balance, then update it" where the application needs to prevent concurrent modifications between the read and write
- Table-level locks range from ACCESS SHARE (acquired by SELECT) to ACCESS EXCLUSIVE (acquired by DDL like ALTER TABLE); understanding the lock compatibility matrix is critical for safe schema migrations
- In PostgreSQL 11+, adding a column with a default value is nearly instant and does not block, whereas older versions required an ACCESS EXCLUSIVE lock blocking all reads and writes
- Advisory locks provide application-defined locking on arbitrary integer keys, useful for coordinating distributed workflows, preventing duplicate processing of queue items, and implementing rate limiting within the database

## Types / Categories

- **Read Committed** (default) ensures each statement sees only data committed before that statement; allows non-repeatable reads and phantom reads.
- **Repeatable Read** ensures all statements in a transaction see a snapshot from the transaction start; prevents non-repeatable reads but not write skew.
- **Serializable** guarantees transactions behave as if executed serially; prevents all anomalies but may abort transactions that cannot be serialized.
- **Row-level locks** (FOR UPDATE, FOR SHARE, FOR NO KEY UPDATE, FOR KEY SHARE) control concurrent access to individual rows.
- **Table-level locks** (ACCESS SHARE through ACCESS EXCLUSIVE) control broad operations like DDL, VACUUM, and bulk operations.
- **Advisory locks** are application-defined locks managed by PostgreSQL but not tied to specific data; useful for coordination patterns.

## Key Concepts

- **Isolation levels** in PostgreSQL are Read Committed (default), Repeatable Read, and Serializable, each providing progressively stronger consistency guarantees. The choice depends on the application's tolerance for anomalies. Most OLTP applications work correctly with Read Committed. Financial systems and inventory management often need Repeatable Read or Serializable to prevent double-spending or over-allocation.

- **Row-level locks** (FOR UPDATE, FOR SHARE) prevent concurrent modifications to specific rows without blocking reads, thanks to MVCC. `FOR UPDATE` is used when the application intends to modify the selected rows. `FOR SHARE` is used when the application wants to prevent modifications but does not intend to modify the rows itself. `FOR UPDATE SKIP LOCKED` is a powerful pattern for implementing work queues.

- **Table-level locks** (ACCESS SHARE through ACCESS EXCLUSIVE) control broader operations like DDL changes, schema migrations, and VACUUM. Understanding lock conflicts is essential for zero-downtime operations. A `CREATE INDEX CONCURRENTLY` holds a weaker lock than `CREATE INDEX`, allowing concurrent reads and writes during index creation.

- **Deadlocks** occur when two transactions each hold a lock the other needs; PostgreSQL detects deadlocks automatically and aborts one transaction. Deadlock detection runs periodically (configurable via `deadlock_timeout`, default 1 second). The aborted transaction receives an error and must be retried. Consistent lock ordering (always locking resources in the same order) is the primary prevention strategy.

- **Advisory locks** are application-defined locks that PostgreSQL manages but does not enforce automatically, useful for coordinating distributed workflows. `pg_advisory_lock(key)` blocks until the lock is acquired. `pg_try_advisory_lock(key)` returns immediately with a boolean. Session-level advisory locks are held until explicitly released or the session ends. Transaction-level advisory locks are released at transaction end.

- **Lock monitoring** via `pg_locks`, `pg_stat_activity`, and `pg_blocking_pids()` helps diagnose contention and deadlock issues in production. A common monitoring query joins `pg_locks` with `pg_stat_activity` to show which queries are waiting for locks and which queries are holding them. This visibility is essential for diagnosing performance degradation caused by lock contention.

## Diagram

Two transactions contend for the same row, and SELECT FOR UPDATE makes the second one wait instead of reading a stale balance.

```mermaid
sequenceDiagram
    participant T1 as Transaction 1
    participant DB as PostgreSQL row lock
    participant T2 as Transaction 2
    T1->>DB: BEGIN, SELECT balance FOR UPDATE
    DB-->>T1: balance 100, row locked
    T2->>DB: BEGIN, SELECT balance FOR UPDATE
    Note over T2,DB: T2 blocks until T1 finishes
    T1->>DB: UPDATE balance to 70
    T1->>DB: COMMIT
    DB-->>T2: lock released, balance 70
    T2->>DB: UPDATE balance to 40
    T2->>DB: COMMIT
```

## Sample Code

This Python code uses explicit row locks with consistent ordering, retries on deadlock or serialization failure, and claims queue jobs with SKIP LOCKED.

```python
import psycopg
from psycopg import errors

RETRYABLE = (errors.DeadlockDetected, errors.SerializationFailure)

def transfer(dsn, src, dst, amount, retries=3):
    for attempt in range(retries):
        try:
            with psycopg.connect(dsn) as conn:
                with conn.transaction():
                    # Lock both rows in id order: consistent ordering prevents deadlocks
                    conn.execute(
                        "SELECT id FROM accounts WHERE id = ANY(%s) ORDER BY id FOR UPDATE",
                        ([src, dst],),
                    )
                    cur = conn.execute(
                        "UPDATE accounts SET balance = balance - %s "
                        "WHERE id = %s AND balance >= %s",
                        (amount, src, amount),
                    )
                    if cur.rowcount == 0:
                        raise ValueError("insufficient funds")
                    conn.execute(
                        "UPDATE accounts SET balance = balance + %s WHERE id = %s",
                        (amount, dst),
                    )
            return
        except RETRYABLE:
            if attempt == retries - 1:
                raise                      # aborted transactions must be retried by the caller

def claim_job(conn):
    # Each worker locks a different pending job; locked rows are skipped, not waited on
    with conn.transaction():
        return conn.execute(
            """SELECT id, payload FROM jobs
               WHERE status = 'pending'
               ORDER BY id
               LIMIT 1
               FOR UPDATE SKIP LOCKED"""
        ).fetchone()

# Diagnose who is blocking whom:
#   SELECT pid, pg_blocking_pids(pid), query FROM pg_stat_activity
#   WHERE cardinality(pg_blocking_pids(pid)) > 0;
```

## Reproduce a lost update

Two workers read the same balance and independently compute replacement values. The second assignment erases the first withdrawal. Compare that history with serialized arithmetic on the current balance.

```python
balance = 100
first, second = balance - 30, balance - 20
balance = first
balance = second
print(balance, 100 - 30 - 20)
```

```text
80 50
```

## Common Interview Questions

- Explain the difference between Read Committed and Repeatable Read isolation levels with a concrete example.
- What is a deadlock, and how does PostgreSQL detect and handle them?
- When would you use SELECT FOR UPDATE, and what problems does it solve?
- How do advisory locks work, and when would you use them instead of row-level locks?
- What lock conflicts can occur during a schema migration, and how do you minimize downtime?

## Real-World Examples

- **Stripe's payment processing:** Stripe uses serializable isolation for critical payment operations to prevent double-charging and ensure that account balances are always consistent, accepting the performance cost of potential transaction aborts.
- **Sidekiq/queue processing with SKIP LOCKED:** Many job queue systems built on PostgreSQL use `SELECT ... FOR UPDATE SKIP LOCKED` to implement a high-performance work queue. Each worker selects and locks the next available job, skipping jobs already claimed by other workers.
- **GitHub's zero-downtime migrations:** GitHub uses careful lock management during schema migrations, avoiding long-held ACCESS EXCLUSIVE locks that would block all reads. They use tools like `gh-ost` (for MySQL) and PostgreSQL's concurrent DDL features to minimize lock duration.

## Review questions

**1. How can one statement prevent overdrawing?**

Subtract from the stored balance with a sufficient-funds predicate in the update. Check the affected count.

**2. Why can a transfer still deadlock?**

Transactions may lock two accounts in opposite orders. Acquire locks consistently and handle transaction retries.

## Useful Links

- [PostgreSQL Documentation — Transaction Isolation](https://www.postgresql.org/docs/current/transaction-iso.html)
- [PostgreSQL Documentation — Explicit Locking](https://www.postgresql.org/docs/current/explicit-locking.html)
- [PostgreSQL Wiki — Lock Monitoring](https://wiki.postgresql.org/wiki/Lock_Monitoring)
- [Jepsen — PostgreSQL Consistency](https://jepsen.io/analyses/postgresql-12.3)
- [Use The Index, Luke — Concurrency and Locking](https://use-the-index-luke.com/sql/concurrency)
