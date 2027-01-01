# Database Migration Safety

> **TLDR:** Database migration safety is the discipline of changing schemas, moving data between stores, or upgrading database engines without downtime or data loss, using techniques like expand-and-contract schemas and dual-write patterns.

## Description

- Database migrations are among the riskiest operations in software engineering because databases are stateful and often the hardest component to roll back.
- Unlike application code, which can be redeployed in minutes, a botched database migration can corrupt data, cause extended downtime, or create inconsistencies that take days to untangle.
- The core philosophy of database migration safety is to make every change reversible and to validate each step before proceeding to the next.
- The expand-and-contract pattern embodies this: first, add new columns or tables alongside the old ones (expand), then migrate code to write to both old and new structures, next backfill historical data to the new structures, and finally remove the old structures (contract). At every stage, the system can safely revert to the previous step.
- Online schema change tools like gh-ost and pt-online-schema-change solve the specific problem of altering large tables without locking them. These tools create a shadow copy of the table, apply the schema change to the copy, replay ongoing writes using triggers or binlog parsing, and atomically swap the tables when the copy catches up.
- This allows schema changes on tables with billions of rows without any downtime or query interruption.
- For cross-database migrations (e.g., moving from MySQL to PostgreSQL, or from a monolith database to a sharded setup), dual writes and shadow reads provide the safety net. During the transition, the application writes to both the old and new databases, and shadow reads compare the results from both stores to detect discrepancies.
- Only after extensive verification -- row counts, checksums, sample comparisons, and shadow traffic analysis -- does the team cut over reads and then writes to the new store.
- Backfill safety is a critical but often underestimated concern. Copying billions of rows to a new store can overwhelm the source database, trigger replication lag, or exhaust disk space. Throttling the backfill, running it during off-peak hours, and monitoring replication lag throughout are essential practices.

## Types / Categories

- **Schema Migrations**: Changing table structures (add/drop columns, add indexes, alter types) on an existing database without downtime.
- **Engine Migrations**: Moving from one database technology to another (e.g., MySQL to PostgreSQL, MongoDB to DynamoDB).
- **Sharding Migrations**: Splitting a single database into multiple shards, typically by a key like tenant or user ID.
- **Version Upgrades**: Upgrading the database engine version (e.g., PostgreSQL 14 to 16) with potential data format or behavior changes.
- **Cloud Migrations**: Moving databases between cloud providers or from on-premises to cloud infrastructure.

## Key Concepts

- **Expand-and-contract pattern**: Adding new columns or tables first (expand), migrating data and code, then removing the old structures (contract) -- never breaking compatibility mid-migration. This pattern ensures that at every point during the migration, the application can operate correctly against the current database state, and rollback simply means reverting the application code without touching the database.

- **Online schema changes**: Tools like gh-ost or pt-online-schema-change that alter large tables without locking them, by copying rows to a shadow table in the background. These tools are essential for production databases where a multi-hour ALTER TABLE would block all writes. They typically use binlog replication or triggers to keep the shadow table in sync during the copy.

- **Dual writes and shadow reads**: Writing to both old and new stores during migration, comparing results to verify correctness before cutting over. Dual writes must handle the case where one write succeeds and the other fails -- typically by treating the old store as authoritative and logging divergences for investigation. Shadow reads run against both stores but only return results from the trusted source.

- **Backfill safety**: Throttling bulk data copies to avoid overwhelming the source database or triggering replication lag. Effective backfills use configurable batch sizes, sleep intervals between batches, and monitoring of source database metrics (replication lag, query latency, disk I/O) to dynamically adjust the copy rate.

- **Rollback planning**: Every migration step should have a documented reversal path; irreversible steps (like dropping a column) are deferred until the migration is fully validated. A migration runbook should specify the rollback procedure for each phase, the criteria for deciding to roll back, and the maximum time window during which rollback remains safe.

- **Data verification**: Running checksums, row counts, and sample comparisons between old and new stores to confirm completeness and consistency. Automated verification should run continuously during the migration, not just as a one-time check. Discrepancy alerts should trigger investigation and potential migration pause before the cutover proceeds.

## Diagram

Expand-and-contract moves through reversible phases, with dual writes and verification before reads cut over and the old structure is finally dropped.

```mermaid
flowchart LR
    S0["Phase 0: old schema only"] --> S1["Expand: add new column or table"]
    S1 --> S2["Dual write: app writes old and new"]
    S2 --> S3["Backfill: throttled batches of history"]
    S3 --> S4["Verify: counts, checksums, shadow reads"]
    S4 --> S5["Cut over reads to new"]
    S5 --> S6["Stop writing old"]
    S6 --> S7["Contract: drop old column"]
    S4 -->|"mismatch"| S2
    S5 -->|"regression"| S4
```

## Sample Code

This PostgreSQL migration splits a `users.name` column into first and last names using expand, throttled backfill, verification, and a deferred contract step.

```sql
-- Phase 1 (expand): additive and backward compatible; old code keeps working
ALTER TABLE users ADD COLUMN first_name text, ADD COLUMN last_name text;

-- Phase 2: the app now dual-writes name, first_name, last_name (deployed separately)

-- Phase 3 (backfill): small batches, run repeatedly with a sleep between runs
-- to limit lock time and replication lag.
WITH batch AS (
    SELECT id FROM users
    WHERE first_name IS NULL
    ORDER BY id
    LIMIT 5000
    FOR UPDATE SKIP LOCKED
)
UPDATE users u
SET first_name = split_part(u.name, ' ', 1),
    last_name  = NULLIF(substr(u.name, length(split_part(u.name, ' ', 1)) + 2), '')
FROM batch
WHERE u.id = batch.id;

-- Phase 4 (verify): must return 0 rows before cutting reads over
SELECT id FROM users
WHERE first_name IS DISTINCT FROM split_part(name, ' ', 1)
LIMIT 10;

-- Build the index without blocking writes
CREATE INDEX CONCURRENTLY idx_users_last_name ON users (last_name);

-- Phase 5-6: switch reads to new columns, stop writing `name` (app deploys)

-- Phase 7 (contract): irreversible, so only after a long validation period
-- ALTER TABLE users DROP COLUMN name;
```

## Backfill without overwriting live changes

A migration reads version three and computes a new column. The application updates the row before backfill commits. Guard the write with the observed source version and requeue a mismatch.

```python
row = {"version": 3, "value": "old"}
seen = row.copy()
row.update(version=4, value="new")
if row["version"] == seen["version"]:
    row["derived"] = seen["value"].upper()
print(row)
```

```text
{'version': 4, 'value': 'new'}
```

## Common Interview Questions

- Walk through how you would migrate a billion-row table from MySQL to PostgreSQL with zero downtime.
- What is the expand-and-contract pattern, and why is it preferred over a single-step ALTER TABLE in production?
- How do you handle the case where a dual write succeeds on the old database but fails on the new one?
- What metrics would you monitor during a large-scale data backfill to ensure it does not degrade production performance?
- How would you verify data consistency between old and new databases before cutting over reads?

## Real-World Examples

- **Stripe**: Published their approach to online migrations at scale, using a four-phase process (dual-write, backfill, shadow-read, cutover) that has become the industry-standard migration playbook.
- **GitHub**: Created gh-ost, an online schema migration tool for MySQL that uses binlog streaming instead of triggers, avoiding the performance impact that trigger-based tools create on production tables.
- **Shopify**: Regularly performs large-scale MySQL upgrades and shard migrations across their massive e-commerce platform, sharing detailed engineering blog posts about their migration strategies and tooling.

## Review questions

**1. Where must the version comparison occur?**

In the same database operation as the write. Separate client reads permit another race.

**2. How do you know when to switch readers?**

Reconcile values at a common cutoff, drain changes and verify that new writes maintain the target field.

## Useful Links

- [Stripe Engineering -- Online Migrations at Scale](https://stripe.com/blog/online-migrations)
- [GitHub Engineering -- gh-ost: Online Schema Migrations](https://github.blog/engineering/infrastructure/gh-ost-github-s-online-schema-migration-tool-for-mysql/)
- [Martin Fowler -- Evolutionary Database Design](https://martinfowler.com/articles/evodb.html)
- [Percona -- pt-online-schema-change Documentation](https://docs.percona.com/percona-toolkit/pt-online-schema-change.html)
- [PostgreSQL Wiki -- Alter Table and Long Running Queries](https://wiki.postgresql.org/wiki/Lock_Monitoring)
