# Soft Delete

> **TLDR:** Soft delete marks records as deleted (via a timestamp or flag column) rather than physically removing them, preserving data for audit trails, undo functionality, and compliance while adding query complexity and storage overhead.

## Description

- Soft delete is a data management pattern where records are never physically removed from the database -- instead, they are marked as deleted by setting a `deleted_at` timestamp or `is_deleted` boolean flag
- Application queries filter out soft-deleted records by default, making them invisible to normal operations while preserving the data for audit trails, undo functionality, regulatory compliance, and debugging
- Accidental deletion is surprisingly common: a user deletes their account, then contacts support to restore it; with hard delete the data is gone, but with soft delete restoration is a simple column update
- Regulatory and compliance requirements (SOX, HIPAA, GDPR) often mandate data retention for specific periods, and soft delete keeps data accessible for compliance while hiding it from the application
- Audit trails and analytics often need historical data, including records of what was deleted and when
- The implementation requires discipline across the entire application -- every query that fetches active records must include a `WHERE deleted_at IS NULL` filter
- Most ORMs provide scoping mechanisms to apply this filter automatically (Rails has `default_scope`, Django has custom managers, SQLAlchemy has hybrid attributes), and PostgreSQL row-level security policies can enforce it at the database level
- Unique constraints require special handling: a partial unique index like `CREATE UNIQUE INDEX idx_users_email_active ON users (email) WHERE deleted_at IS NULL` enforces uniqueness only among active records, allowing the same email to exist in soft-deleted rows
- The tradeoffs are clear: increased query complexity, increased storage usage, and potential performance degradation as indexes grow larger and queries scan more rows
- A data retention and purging strategy is essential -- soft-deleted records should be hard-deleted after a defined retention period to keep the database from growing unboundedly

## When to Use / When to Avoid

- **Use** when regulatory compliance requires retaining records for a specific period after deletion.
- **Use** when undo/restore functionality is a product requirement (e.g., a user can recover a deleted project within 30 days).
- **Use** when audit trails need to track what was deleted and when, and by whom.
- **Avoid** for high-volume data where storage growth is a concern and there is no compliance or undo requirement.
- **Avoid** when the complexity of maintaining soft delete filters across all queries is disproportionate to the benefit.
- **Avoid** for tables with complex cascading relationships where soft-deleting a parent does not automatically soft-delete children.

## Key Concepts

- **Deletion marker** is typically a `deleted_at` timestamp column (NULL means active, non-NULL means deleted) or a boolean `is_deleted` flag. The timestamp approach is generally preferred because it records when the deletion occurred, which is useful for audit trails, retention policies, and debugging. A timestamp also enables queries like "show me everything deleted in the last 7 days."

- **Default query scoping** requires all application queries to include a `WHERE deleted_at IS NULL` filter, often enforced through ORM scopes, views, or row-level security. Forgetting this filter in even one query can expose deleted data to users, which is both a data integrity and a privacy issue. Database views (`CREATE VIEW active_users AS SELECT * FROM users WHERE deleted_at IS NULL`) provide a safety net by making the filtered view the default access point.

- **Partial indexes** on `WHERE deleted_at IS NULL` ensure that queries against active records remain fast and are not slowed by the volume of soft-deleted rows. Without a partial index, the database must scan both active and deleted rows in the index. With a partial index, the index contains only active rows, making it smaller and faster. This is one of PostgreSQL's most powerful features for soft delete performance.

- **Cascading soft deletes** must be handled in application logic since foreign key ON DELETE CASCADE only triggers on hard deletes. When a project is soft-deleted, its tasks, comments, and attachments should also be soft-deleted. This cascade must be implemented in application code or database triggers, as the database's built-in cascade mechanism does not fire for UPDATE operations (which is what a soft delete is).

- **Data retention and purging** schedules hard-delete soft-deleted records after a retention period, keeping the database from growing unboundedly. A common pattern is a nightly job that runs `DELETE FROM users WHERE deleted_at < NOW() - INTERVAL '90 days'`. The retention period is set by compliance requirements or business policy. Purging in batches prevents long-running transactions that could bloat the WAL.

- **Unique constraints** require special handling: a unique index on `(email) WHERE deleted_at IS NULL` allows the same email to be reused after soft deletion. Without this, soft delete creates a permanent reservation on unique values. The partial unique index is the standard PostgreSQL solution, but it requires awareness during schema design and migration planning.

## Diagram

A soft-deleted record moves through an active, deleted, and purged lifecycle, and it can be restored any time before the retention period ends.

```mermaid
stateDiagram-v2
    [*] --> Active: INSERT
    Active --> SoftDeleted: UPDATE sets deleted_at
    SoftDeleted --> Active: restore sets deleted_at to NULL
    SoftDeleted --> Purged: retention job after 90 days
    Purged --> [*]
    note right of Active
        Visible through the active_users view
        Covered by the partial unique index
    end note
    note right of SoftDeleted
        Hidden from normal queries
        Kept for audit and undo
    end note
```

## Sample Code

This SQL implements soft delete with a partial unique index, a filtering view, a restore, and a batched purge job.

```sql
CREATE TABLE users (
    id         bigserial PRIMARY KEY,
    email      text NOT NULL,
    name       text NOT NULL,
    deleted_at timestamptz                        -- NULL = active
);

-- Uniqueness applies only to active rows, so an email can be reused after deletion
CREATE UNIQUE INDEX idx_users_email_active ON users (email) WHERE deleted_at IS NULL;

-- Partial index keeps hot queries fast no matter how many deleted rows pile up
CREATE INDEX idx_users_name_active ON users (name) WHERE deleted_at IS NULL;

-- Safety net: application code reads from the view, so the filter is never forgotten
CREATE VIEW active_users AS
SELECT * FROM users WHERE deleted_at IS NULL;

-- Soft delete and restore are plain UPDATEs
UPDATE users SET deleted_at = now() WHERE id = 42 AND deleted_at IS NULL;
UPDATE users SET deleted_at = NULL  WHERE id = 42 AND deleted_at > now() - interval '30 days';

-- ON DELETE CASCADE does not fire for UPDATEs, so cascade soft deletes explicitly
UPDATE projects SET deleted_at = now() WHERE owner_id = 42 AND deleted_at IS NULL;

-- Retention purge: hard-delete in small batches to avoid long transactions and WAL spikes
DELETE FROM users
WHERE id IN (
    SELECT id FROM users
    WHERE deleted_at < now() - interval '90 days'
    ORDER BY id
    LIMIT 5000
);
```

## Enforce uniqueness for active rows

Reserve a handle only while an account is active. SQLite can enforce that rule with a partial index. A restore becomes a new uniqueness decision if another account claimed the handle.

```python
import sqlite3
db = sqlite3.connect(":memory:")
db.execute("CREATE TABLE users(id INT, handle TEXT, deleted INT)")
db.execute("CREATE UNIQUE INDEX live ON users(handle) WHERE deleted IS NULL")
db.executemany("INSERT INTO users VALUES (?, ?, ?)", [(1, "jo", 9), (2, "jo", None)])
print(db.execute("SELECT id FROM users WHERE deleted IS NULL").fetchall())
```

```text
[(2,)]
```

## Common Interview Questions

- What are the tradeoffs of soft delete versus hard delete?
- How would you handle unique constraints in a table that uses soft delete?
- How do you prevent soft-deleted records from leaking into application queries?
- Design a data retention strategy for a system that soft-deletes user accounts.
- When would you recommend against using soft delete?

## Real-World Examples

- **GitHub's repository deletion:** When a user deletes a GitHub repository, it is soft-deleted with a recovery period (repositories can be restored within 90 days). After the retention period expires, the repository and its data are permanently purged.
- **Slack's message deletion:** Slack soft-deletes messages so they can be recovered by workspace administrators for compliance and e-discovery purposes. The retention period is configurable per workspace based on the enterprise plan.
- **Discourse (forum software):** Discourse uses soft delete for posts and topics, allowing moderators to "undelete" content and maintaining a full audit trail of moderation actions. Deleted posts are hidden from regular users but visible to moderators and administrators.

## Review questions

**1. Can account one be restored unchanged?**

The live index would reject the collision. Resolve the handle conflict first.

**2. Why use immutable user IDs in foreign keys?**

Reusing a handle must never redirect historical records to its new owner.

## Useful Links

- [PostgreSQL Documentation — Partial Indexes](https://www.postgresql.org/docs/current/indexes-partial.html)
- [PostgreSQL Documentation — Row Security Policies](https://www.postgresql.org/docs/current/ddl-rowsecurity.html)
- [Martin Fowler — Soft Delete](https://martinfowler.com/bliki/SoftDelete.html)
- [Brandur Leach — Soft Deletion Probably Isn't Worth It](https://brandur.org/soft-deletion)
