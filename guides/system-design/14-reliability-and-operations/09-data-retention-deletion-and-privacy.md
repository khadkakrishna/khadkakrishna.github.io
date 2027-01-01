# Data Retention, Deletion, and Privacy

> **TLDR:** Data retention, deletion, and privacy govern how long data is kept, how it is removed when no longer needed, and how user rights under regulations like GDPR and CCPA are honored throughout the data lifecycle.

## Description

- Data lifecycle management sits at the intersection of engineering, legal compliance, and user trust.
- Every piece of data a system stores has a cost -- storage expenses, security risk, compliance burden, and potential liability.
- Organizations that store everything forever not only waste money but also increase their attack surface and their exposure to regulatory penalties.
- A sound data retention strategy defines explicit policies for how long each type of data is kept and how it is removed when that window expires.
- Privacy regulations like GDPR, CCPA, and LGPD have transformed data retention from an operational concern into a legal obligation.
- Under GDPR's "right to be forgotten," users can request that their personal data be erased from all systems within a defined timeframe (typically 30 days).
- Honoring this request is deceptively complex in a distributed system: personal data may exist in primary databases, read replicas, caches, search indexes, log files, analytics pipelines, message queues, backups, and third-party integrations. A deletion request must cascade through all of these stores, and the system must be able to prove it was completed.
- Soft delete versus hard delete is a fundamental architectural decision.
- Soft deletes (marking records as deleted but retaining the data) simplify recovery from accidental deletion and support audit trails, but they do not satisfy privacy regulations that require actual erasure.
- Hard deletes permanently remove data, satisfying compliance but making recovery impossible. Many systems use a hybrid: soft delete initially (with a grace period for recovery), followed by hard delete after the grace period expires.
- Data anonymization and pseudonymization offer a middle path for analytics use cases.
- By replacing or masking personally identifiable information, organizations can retain datasets for statistical analysis without exposing individual identities.
- Anonymization must be done carefully -- research has shown that seemingly anonymized datasets can often be re-identified by combining multiple data points. Differential privacy techniques and k-anonymity provide more rigorous guarantees.
- Audit logging creates an immutable record of who accessed or modified data, supporting compliance audits, forensic investigations, and demonstrating that deletion requests were properly fulfilled.
- The audit log itself must be carefully managed -- it needs to be tamper-proof and retained long enough for compliance purposes, but it must not contain the very personal data that was supposed to be deleted.

## Types / Categories

- **Time-based Retention**: Data is automatically deleted after a fixed period (e.g., logs after 90 days, session data after 24 hours).
- **Event-based Retention**: Data is retained until a triggering event (e.g., account deletion, contract expiration, legal hold release).
- **Legal Hold**: Specific data is preserved indefinitely regardless of normal retention policies, typically in response to litigation or regulatory investigation.
- **Regulatory Retention**: Data is kept for a legally mandated minimum period (e.g., financial records for 7 years, healthcare records for 6 years).
- **User-initiated Deletion**: Data is removed in response to a user request, subject to regulatory timelines and processing procedures.

## Key Concepts

- **Retention policies**: Defining per-dataset rules for how long data is kept (e.g., logs for 90 days, financial records for 7 years) based on business, legal, and compliance requirements. Policies must be documented, regularly reviewed, and technically enforced -- not just written in a policy document that nobody follows. Automated enforcement through TTLs, lifecycle rules, and scheduled deletion jobs is essential.

- **Right to deletion (right to be forgotten)**: Under GDPR and similar regulations, users can request that their personal data be erased; systems must be able to locate and remove or anonymize that data across all stores. Implementing this requires a data inventory that maps where personal data lives across every service, database, cache, backup, and third-party integration. Without this inventory, compliance is impossible to guarantee.

- **Soft delete vs. hard delete**: Soft deletes mark records as deleted (recoverable), while hard deletes permanently remove them; the choice affects audit trails, backup consistency, and compliance. A best practice is to soft-delete first (allowing a grace period for error recovery), then hard-delete after the grace period expires. Systems must track the soft-delete timestamp and have automated processes to perform the hard delete.

- **Data anonymization and pseudonymization**: Replacing or masking personally identifiable information so datasets remain useful for analytics without exposing individual identities. Pseudonymization replaces identifiers with tokens (reversible with a key), while anonymization removes them irreversibly. GDPR treats pseudonymized data as personal data (since it can be re-identified), but anonymized data falls outside GDPR scope.

- **Cascading deletion**: When a user or entity is deleted, all related data across services, caches, backups, and search indexes must also be purged or anonymized. This is challenging in microservices architectures where data is distributed across many services. Event-driven architectures can help by publishing deletion events that each service subscribes to and processes independently.

- **Audit logging**: Maintaining an immutable record of who accessed or modified data, to support compliance audits and forensic investigation. Audit logs must capture the actor, action, resource, timestamp, and outcome. They must be stored separately from the data they audit and protected against tampering, often using append-only storage or cryptographic chaining.

## Diagram

A deletion request soft-deletes immediately, waits out a recovery grace period, then fans out hard-delete events to every store and records proof in the audit log.

```mermaid
stateDiagram-v2
    [*] --> Requested: user submits erasure request
    Requested --> SoftDeleted: mark deleted_at, revoke access
    SoftDeleted --> Active: user cancels within grace period
    SoftDeleted --> Purging: grace period (e.g. 14 days) expires
    Purging --> Purging: fan out delete events to DB, cache, search, analytics
    Purging --> Verified: every service acks
    Verified --> Audited: write tamper-evident audit entry
    Audited --> [*]: complete within 30 days
    note right of Purging
        Backups age out by retention,
        restores re-apply the deletion list
    end note
```

## Sample Code

This PostgreSQL schema models retention policies, soft deletes, a purge job, and an audit log that stores no personal data.

```sql
-- Per-dataset retention rules, enforced by a scheduled job rather than a wiki page
CREATE TABLE retention_policy (
    dataset        text PRIMARY KEY,           -- e.g. 'app_logs', 'invoices'
    retain_for     interval NOT NULL,
    legal_hold     boolean NOT NULL DEFAULT false
);
INSERT INTO retention_policy VALUES ('app_logs', '90 days', false), ('invoices', '7 years', false);

CREATE TABLE users (
    id          bigint PRIMARY KEY,
    email       text,
    deleted_at  timestamptz                   -- soft delete marker
);

-- Audit rows reference a hashed subject, never the raw email
CREATE TABLE deletion_audit (
    id           bigserial PRIMARY KEY,
    subject_hash bytea NOT NULL,               -- sha256(user_id || pepper)
    store        text NOT NULL,                -- 'postgres', 'search', 'warehouse'
    completed_at timestamptz NOT NULL DEFAULT now()
);

-- User requests erasure: soft delete first, allowing recovery
UPDATE users SET deleted_at = now() WHERE id = 42 AND deleted_at IS NULL;

-- Nightly purge: hard-delete after the 14-day grace period, skip legal holds
WITH purged AS (
    DELETE FROM users u
    WHERE u.deleted_at < now() - interval '14 days'
      AND NOT EXISTS (SELECT 1 FROM legal_hold h WHERE h.user_id = u.id)
    RETURNING u.id
)
INSERT INTO deletion_audit (subject_hash, store)
SELECT digest(id::text || 'pepper', 'sha256'), 'postgres' FROM purged;  -- needs pgcrypto
```

## Follow a deletion through derived data

Removing the source row leaves possible copies in projections. Track each destination separately and mark completion only after its own verification step. This toy inventory uses synthetic IDs.

```python
copies = {"source": {1}, "index": {1, 2}, "cache": {2}}
subject = 2
print(sorted(name for name, ids in copies.items() if subject in ids))
```

```text
['cache', 'index']
```

## Common Interview Questions

- How would you implement the right to be forgotten in a microservices architecture where user data is stored across 20 different services?
- What is the difference between anonymization and pseudonymization? When would you use each?
- How do you handle data deletion in backups? Is it acceptable to have personal data in backups after a deletion request?
- Design a data retention system that supports different retention periods for different data types and automatically enforces them.
- How would you audit and prove that a GDPR deletion request was fully honored across all systems?

## Real-World Examples

- **Google**: Provides detailed transparency reports on deletion requests and has built sophisticated data lifecycle management systems to handle GDPR compliance across their vast data infrastructure.
- **Slack**: Implements workspace-level data retention policies that allow administrators to set different retention periods for messages, files, and other content types, with automated deletion enforcement.
- **Apple**: Uses differential privacy techniques to collect usage data for product improvement while maintaining individual user privacy, setting an industry benchmark for privacy-preserving analytics.

## Review questions

**1. Why can an old backup reintroduce removed data?**

It predates the deletion. Reconcile subsequent deletions before restored records become available again.

**2. What should the completion record hold?**

Use a minimal reference to the request, destination outcomes and verification times under the applicable retention policy.

## Useful Links

- [GDPR Official Text -- Right to Erasure (Article 17)](https://gdpr-info.eu/art-17-gdpr/)
- [Google SRE Book -- Chapter 26: Data Integrity](https://sre.google/sre-book/data-integrity/)
- [AWS Well-Architected Framework -- Data Protection](https://docs.aws.amazon.com/wellarchitected/latest/security-pillar/data-protection.html)
- [Wikipedia -- General Data Protection Regulation](https://en.wikipedia.org/wiki/General_Data_Protection_Regulation)
- [California Consumer Privacy Act (CCPA) -- Official Page](https://oag.ca.gov/privacy/ccpa)
