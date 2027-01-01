# Postgres SKIP LOCKED Work Queue (PostgreSQL)

> **TLDR:** PostgreSQL's `SELECT ... FOR UPDATE SKIP LOCKED` enables building a simple, reliable work queue directly in the database -- multiple workers can concurrently claim tasks by locking different rows while skipping already-locked ones, eliminating the need for a separate message broker for moderate-throughput workloads.

## Description

- PostgreSQL's `SELECT ... FOR UPDATE SKIP LOCKED` clause provides a simple, reliable way to implement a work queue directly in the database without requiring a separate message broker.
- Multiple workers can concurrently claim tasks from a queue table, each locking a different row while automatically skipping rows already locked by other workers. This eliminates the operational complexity of deploying a dedicated queue system for moderate-throughput workloads.
- A worker begins a transaction, runs a SELECT with FOR UPDATE SKIP LOCKED to atomically find the first unclaimed pending task and lock it, then processes the task, updates its status to completed, and commits.
- If the worker crashes before committing, PostgreSQL automatically rolls back the transaction and releases the row lock, making the task available to other workers.
- This automatic rollback on failure is a powerful guarantee that is surprisingly difficult to replicate with dedicated queue systems. With SQS or RabbitMQ, a crashed consumer causes the message to become invisible for a visibility timeout period.
- With PostgreSQL SKIP LOCKED, the release is immediate upon transaction abort -- there is no visibility timeout to configure or worry about. The database's ACID guarantees provide exactly the semantics you want.
- The queue table design is straightforward: columns for task ID, status, payload (JSONB), created_at, and optionally claimed_at and worker_id. An index on `(status, created_at)` ensures efficient retrieval.
- Some implementations add a priority column and index on `(status, priority, created_at)` for priority-based scheduling.
- The main limitation is throughput. PostgreSQL's row-level locking, WAL writes, and connection handling limit this pattern to roughly hundreds of workers and thousands of tasks per second.
- A separate reaper process that resets tasks stuck in 'processing' status beyond a timeout handles the edge case of long-running tasks where the connection drops before the transaction completes.

## When to Use / When to Avoid

- **Use when** your workload requires moderate throughput (up to thousands of tasks per second) and you already have PostgreSQL in your stack.
- **Use when** you want strong transactional guarantees between the queue operation and other database writes (e.g., claim a task and update a related record atomically).
- **Use when** operational simplicity is a priority and adding a dedicated queue system would be unnecessary infrastructure complexity.
- **Use when** you need exactly-once processing guarantees (the task processing and status update are in the same transaction).
- **Avoid when** you need very high throughput (tens of thousands of tasks per second or more) -- dedicated queues are more efficient at scale.
- **Avoid when** you need features like delay queues, priority queues with many levels, topic-based routing, or dead-letter queues built in.

## Key Concepts

- **SKIP LOCKED clause**: `SELECT ... FOR UPDATE SKIP LOCKED` atomically locks one or more unclaimed rows and skips any rows already locked by other transactions, providing non-blocking task claim. This is the key PostgreSQL feature that makes the pattern work -- without SKIP LOCKED, workers would block waiting for locked rows.

- **Queue table design**: A table with columns for task ID, status, payload, created_at, and claimed_at. An index on `(status, created_at)` supports efficient ordering of pending tasks. The payload column is typically JSONB to allow flexible, schema-less task data.

- **Worker pattern**: Each worker runs a transaction: SELECT a batch of pending rows with SKIP LOCKED, process them, UPDATE their status to completed, and COMMIT. Failed transactions automatically release locks. This pattern naturally provides at-least-once delivery with strong ordering guarantees.

- **At-least-once delivery**: If a worker crashes mid-transaction, PostgreSQL automatically rolls back and releases the row locks, making the tasks available to other workers. This is simpler and more reliable than visibility timeout mechanisms in dedicated queues.

- **Visibility timeout**: For long-running tasks, a separate reaper process can reset tasks that have been claimed for too long (based on claimed_at timestamp), handling worker failures that do not cause a transaction rollback (e.g., network disconnection, OOM kill). The reaper runs periodically and sets status back to 'pending' for stale tasks.

- **Scaling limits**: This pattern works well up to hundreds of workers and thousands of tasks per second. Beyond that, dedicated queue systems (SQS, RabbitMQ, Kafka) offer better throughput, partitioning, and operational features. The crossover point depends on task complexity and database capacity.

## Diagram

Two workers claim different rows concurrently because `SKIP LOCKED` passes over rows that another transaction already holds, and a crash releases the lock automatically.

```mermaid
sequenceDiagram
    participant P as Producer
    participant DB as PostgreSQL tasks table
    participant W1 as Worker 1
    participant W2 as Worker 2
    participant R as Reaper
    P->>DB: INSERT task A, B, C as pending
    W1->>DB: BEGIN, SELECT FOR UPDATE SKIP LOCKED LIMIT 1
    DB-->>W1: task A locked
    W2->>DB: BEGIN, SELECT FOR UPDATE SKIP LOCKED LIMIT 1
    DB-->>W2: skips A, returns task B
    W1->>DB: UPDATE A to done, COMMIT
    Note over W2: process B then crash
    W2--xDB: connection lost, rollback
    Note over DB: lock on B released, B is pending again
    R->>DB: reset rows stuck in processing past timeout
    W1->>DB: claim next row, gets B
```

## Sample Code

Queue table DDL with a partial index, plus a single-statement claim query and a reaper for rows whose worker vanished without a rollback.

```sql
CREATE TABLE tasks (
    id          BIGSERIAL PRIMARY KEY,
    status      TEXT        NOT NULL DEFAULT 'pending'
                CHECK (status IN ('pending', 'processing', 'done', 'failed')),
    payload     JSONB       NOT NULL,
    attempts    INT         NOT NULL DEFAULT 0,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    claimed_at  TIMESTAMPTZ,
    worker_id   TEXT
);

-- Partial index keeps the hot set tiny: only unclaimed rows are indexed.
CREATE INDEX tasks_pending_idx ON tasks (created_at) WHERE status = 'pending';

-- Worker claim: atomically pick and mark up to 10 rows that nobody else holds.
WITH next_tasks AS (
    SELECT id
    FROM tasks
    WHERE status = 'pending'
    ORDER BY created_at
    FOR UPDATE SKIP LOCKED     -- skip rows locked by other workers instead of waiting
    LIMIT 10
)
UPDATE tasks t
SET status = 'processing', claimed_at = now(), worker_id = 'worker-17',
    attempts = attempts + 1
FROM next_tasks
WHERE t.id = next_tasks.id
RETURNING t.id, t.payload;

-- After processing succeeds:
UPDATE tasks SET status = 'done' WHERE id = 42;

-- Reaper (run every minute): recover tasks whose worker died without rolling back.
UPDATE tasks
SET status = CASE WHEN attempts >= 5 THEN 'failed' ELSE 'pending' END,
    worker_id = NULL
WHERE status = 'processing' AND claimed_at < now() - interval '10 minutes';
```

## See how skipping a lock changes order

Model the candidate scan of a [PostgreSQL locking query](https://www.postgresql.org/docs/current/sql-select.html). A worker can claim later rows while the first is locked. The list simulates selection only. The actual claim must be transactional.

```python
ordered = [1, 2, 3, 4]
locked = {1, 3}
print([job for job in ordered if job not in locked][:2])
```

```text
[2, 4]
```

## Common Interview Questions

- How does `SELECT FOR UPDATE SKIP LOCKED` work, and why is it useful for building a work queue?
- What happens if a worker crashes while processing a task in this pattern?
- Compare a PostgreSQL-based work queue with SQS or RabbitMQ. What are the tradeoffs?
- How would you handle long-running tasks that exceed the transaction timeout?
- What are the scaling limits of this pattern, and when should you switch to a dedicated queue?

## Real-World Examples

- **Graphile Worker**: An open-source, high-performance Node.js job queue built entirely on PostgreSQL using SKIP LOCKED. It demonstrates that this pattern is production-ready for moderate-scale workloads, with features like cron scheduling, job priorities, and batch processing.
- **Oban (Elixir)**: A popular Elixir job processing library that uses PostgreSQL as its backing store with SKIP LOCKED for job claiming. Oban powers many production Elixir applications and proves the pattern works well in a concurrent, functional programming environment.
- **Rails Solid Queue**: Ruby on Rails introduced Solid Queue, a database-backed job queue that uses SKIP LOCKED, as a built-in alternative to Redis-backed Sidekiq. This reflects the growing recognition that PostgreSQL-based queues are sufficient for many production workloads.

## Review questions

**1. Why can a worker see no rows while work remains?**

Other workers may hold locks on every eligible row. An empty result is temporary.

**2. How can the oldest job starve?**

Repeated long claims can keep it invisible. Monitor age and recover abandoned leases rather than relying on ID ordering.

## Useful Links

- [PostgreSQL Documentation -- FOR UPDATE SKIP LOCKED](https://www.postgresql.org/docs/current/sql-select.html#SQL-FOR-UPDATE-SHARE)
- [Postgres as a Job Queue -- 2ndQuadrant (now EDB)](https://www.2ndquadrant.com/en/blog/what-is-select-skip-locked-for-in-postgresql-9-5/)
- [Simple PostgreSQL Task Queue with SKIP LOCKED (Crunchy Data)](https://www.crunchydata.com/blog/message-queuing-using-native-postgresql)
- [Hacker News Discussion -- Using Postgres as a Task Queue](https://news.ycombinator.com/item?id=34794937)
- [Graphile Worker -- Postgres-backed Job Queue for Node.js](https://github.com/graphile/worker)
