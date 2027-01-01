# Schema Evolution

> **TLDR:** Schema evolution is the process of safely changing database schemas over time as requirements evolve, using techniques like migration tools, backward-compatible changes, and the expand-and-contract pattern to avoid downtime and data loss.

## Description

- Every production database schema changes over time -- new features require new columns and tables, performance optimization demands new indexes, and bug fixes necessitate type changes and constraint modifications
- Schema evolution is the discipline of making these changes safely, without downtime, data loss, or breaking running applications
- Poor schema evolution practices are one of the most common causes of production incidents
- The foundation of schema evolution is version-controlled migration scripts using tools like Flyway, Liquibase, Alembic, and golang-migrate
- Each migration script contains SQL to move the schema from version N to N+1, and the tool maintains a metadata table ensuring each migration runs exactly once
- The critical constraint in modern deployments is zero-downtime compatibility: during a rolling deployment, both old and new application versions run simultaneously against the same database
- Adding a nullable column is safe (old code ignores it, new code uses it); removing or renaming a column is not safe (old code still references it)
- The expand-and-contract pattern handles non-backward-compatible changes in phases: expand (add new structure alongside old), migrate (backfill existing data), and contract (remove old structure after all instances are updated)
- This phased approach ensures there is never a moment when the schema is incompatible with any running application instance
- Data migration (backfilling) is often the riskiest part -- updating millions or billions of rows in a single transaction can lock the table, exhaust memory, and overwhelm the database
- Best practices include batching updates (e.g., 10,000 rows at a time), throttling the batch rate, running during off-peak hours, and monitoring the migration's impact on database performance

## Types / Categories

- **Additive changes** (add column, add table, add index) are backward-compatible and safe to apply without application coordination.
- **Destructive changes** (drop column, drop table, change type) require the expand-and-contract pattern to avoid breaking running applications.
- **Rename operations** (rename column, rename table) are equivalent to drop + add and require the expand-and-contract pattern.
- **Data migrations** (backfilling, transforming existing data) are schema-adjacent operations that must be done carefully to avoid performance degradation.
- **Online DDL** operations (ALTER TABLE ... ADD COLUMN with default in PostgreSQL 11+, CREATE INDEX CONCURRENTLY) minimize lock duration.
- **Schema registry evolution** (for event schemas in Kafka/Avro) applies similar backward/forward compatibility rules to event contracts.

## Key Concepts

- **Migration tools** (Flyway, Liquibase, Alembic, golang-migrate) version-control schema changes as ordered scripts that are applied automatically during deployment. Each migration has an "up" direction (apply the change) and optionally a "down" direction (reverse the change). The tool tracks which migrations have been applied and ensures idempotent, ordered application across all environments.

- **Backward-compatible changes** (adding nullable columns, creating new tables) are safe to apply without coordinating with application deployments. These changes are the "safe list" for schema evolution. The old application version simply does not use the new columns or tables, and the new version starts using them after deployment.

- **Expand-and-contract pattern** rolls out schema changes in phases: first expand (add new column), then migrate data, then contract (drop old column), avoiding breaking changes. This pattern may require three separate deployments: one to add the new structure, one to deploy application code that uses the new structure, and one to remove the old structure. The overhead is significant but is the price of zero-downtime evolution.

- **Online DDL** in PostgreSQL handles many ALTER TABLE operations without exclusive locks, but some operations require special care. PostgreSQL 11+ can add a column with a non-null default value without rewriting the table (it stores the default in the catalog and applies it lazily). Older versions rewrote the entire table, requiring an exclusive lock for the duration. Knowing which DDL operations are online is essential for safe production migrations.

- **Zero-downtime migrations** require that the old and new application versions can both work with the current schema during rolling deployments. This constraint means that every migration must be tested against both application versions. A common testing pattern is to run the migration against a database, then run the old application's test suite against the migrated schema to verify compatibility.

- **Data migration** (backfilling) must be done in batches with throttling to avoid overwhelming the database during large-scale schema changes. A typical batched backfill selects 10,000 rows, updates them in a single transaction, then sleeps for a short interval before the next batch. The batch size and sleep interval are tuned based on monitoring of database metrics (CPU, I/O, replication lag).

## Diagram

The expand-and-contract pattern renames a column across three phases so that old and new application versions are compatible with the schema at every moment.

```mermaid
flowchart LR
    S0["Start: column name"] --> E["Expand: add column full_name, nullable"]
    E --> D1["Deploy app v2: dual-write both columns"]
    D1 --> M["Migrate: batched backfill of old rows"]
    M --> D2["Deploy app v3: read only full_name"]
    D2 --> C["Contract: drop column name"]
    C --> S1["End: column full_name"]
    E -.->|"old app v1 still works"| D1
    D2 -.->|"safe to roll back until contract"| C
```

## Sample Code

This Python script performs the migrate phase, backfilling a new column in small throttled batches, with the expand and contract SQL shown in comments.

```python
import time
import psycopg

# Phase 1 (expand), a fast metadata-only change:
#   ALTER TABLE users ADD COLUMN full_name text;
# Phase 3 (contract), only after every app instance reads full_name:
#   ALTER TABLE users DROP COLUMN first_name, DROP COLUMN last_name;

BATCH_SIZE = 10_000
PAUSE_SECONDS = 0.2          # throttle so replicas and I/O can keep up

BACKFILL_SQL = """
WITH batch AS (
    SELECT id FROM users
    WHERE full_name IS NULL
    ORDER BY id
    LIMIT %s
    FOR UPDATE SKIP LOCKED   -- do not fight with live traffic
)
UPDATE users u
SET full_name = COALESCE(u.first_name, '') || ' ' || COALESCE(u.last_name, '')
FROM batch
WHERE u.id = batch.id
"""

def backfill(dsn: str) -> int:
    total = 0
    with psycopg.connect(dsn, autocommit=True) as conn:   # each batch is its own short transaction
        while True:
            updated = conn.execute(BACKFILL_SQL, (BATCH_SIZE,)).rowcount
            if updated == 0:
                break                                      # nothing left with NULL full_name
            total += updated
            print(f"backfilled {total} rows")
            time.sleep(PAUSE_SECONDS)
    return total

if __name__ == "__main__":
    backfill("postgresql://app@localhost/appdb")
```

## Read through a column migration

During a rename, old rows lack the new field and newer rows may explicitly clear it. Fall back only on absence. If both fields exist, a deliberate null must survive.

```python
rows = [{"old": "A"}, {"old": "B", "new": None}, {"new": "C"}]
print([r.get("new", r.get("old")) for r in rows])
```

```text
['A', None, 'C']
```

## Common Interview Questions

- How would you add a NOT NULL column to a large production table without downtime?
- Explain the expand-and-contract pattern with a concrete example.
- What makes a schema change backward-compatible, and why does it matter for rolling deployments?
- How would you backfill a new column for a table with 500 million rows without degrading performance?
- What tools and practices would you use to manage schema migrations in a microservices architecture?

## Real-World Examples

- **Stripe's online migrations:** Stripe documented their approach to large-scale online migrations, including migrating payment data across different database schemas without downtime. Their approach uses dual-writing, batched backfill, and verification steps.
- **GitHub's gh-ost:** GitHub developed gh-ost (GitHub Online Schema Transformer) for MySQL, which creates a shadow table, copies data row by row while capturing binlog changes, and swaps the tables atomically. This approach avoids the table locks that MySQL's standard ALTER TABLE requires.
- **GitLab's migration guidelines:** GitLab publicly documents their PostgreSQL migration best practices, including rules for safe DDL operations, batched data migrations, and a CI pipeline that validates migration safety before merge.

## Review questions

**1. Why avoid a truthy fallback?**

It would restore B after the user explicitly cleared it.

**2. When can the old field disappear?**

Confirm all writers and readers migrated, verify backfill coverage and let the rollback window expire.

## Useful Links

- [Martin Fowler — Evolutionary Database Design](https://martinfowler.com/articles/evodb.html)
- [PostgreSQL Documentation — ALTER TABLE](https://www.postgresql.org/docs/current/sql-altertable.html)
- [Flyway — Database Migrations Made Easy](https://flywaydb.org/)
- [Stripe — Online Migrations at Scale](https://stripe.com/blog/online-migrations)
- [GitHub Engineering — gh-ost: Online Schema Migration for MySQL](https://github.blog/engineering/infrastructure/gh-ost-github-s-online-migration-tool-for-mysql/)
