# A Database Migration

> **TLDR:** This design covers the end-to-end process of migrating a production database from one technology or schema to another with zero or near-zero downtime, using a phased approach of dual writes, backfill, shadow reads, and safe cutover.

## Description

- Database migration is one of the most consequential operations an engineering team can undertake. The database holds the most valuable and irreplaceable asset -- production data.
- A failed migration can mean hours of downtime, data corruption, or permanent data loss. This design tests a candidate's ability to plan a phased, reversible migration with verification at every step.
- The canonical approach is a four-phase migration: (1) dual write to both old and new databases, (2) backfill historical data, (3) shadow read to compare results and build confidence, and (4) cutover reads and writes to the new database.
- Phase 1 ensures the new database starts accumulating fresh data immediately. Phase 2 copies historical data in the background with throttling. Phase 3 compares read results from both databases on a percentage of requests, logging discrepancies.
- Each phase must be independently reversible. The dual-write phase can be stopped by removing the write to the new database. The backfill can be paused or restarted. Shadow reads can be disabled. The cutover can be reversed by switching reads back to the old database.
- The most dangerous moment is the final step: stopping writes to the old database. After that point, any data written only to the new database would be lost if rollback were needed.
- Feature flags are the control mechanism that makes each phase controllable without code deployments, enabling instant rollback by flipping a flag rather than deploying code.
- Data verification is the quality gate between phases. Row counts, checksums, sample comparisons, and application-level validation tests must all pass before advancing.
- Verification should be automated and continuous -- not a one-time manual check. Any discrepancy must be investigated and resolved before proceeding.

**Commonly asked at:** Stripe, GitLab, Shopify

## Key Concepts

- **Four-phase migration**: (1) Dual-write to both old and new databases, (2) backfill historical data to the new store, (3) shadow-read from the new store and compare results, (4) cut over reads and then writes, and finally decommission the old store. Each phase has specific entry criteria, validation checks, and rollback procedures. The entire migration may take weeks or months for a large system.

- **Dual writes**: Writing every mutation to both the old and new databases during the transition period, ensuring they stay in sync; requires careful error handling when one write fails. The old database is the source of truth during dual writes -- if the write to the new database fails, it is logged and retried, but the application does not return an error to the user. If the write to the old database fails, the new database write must also be rolled back or compensated.

- **Backfill with throttling**: Copying existing data to the new store in batches, rate-limited to avoid overloading the source database or causing replication lag. The backfill must be idempotent (safe to restart) and incremental (able to resume from where it stopped). Monitoring source database metrics (replication lag, query latency, disk I/O) during the backfill and automatically pausing when thresholds are exceeded prevents production impact.

- **Shadow reads and verification**: Reading from both old and new stores on a percentage of requests, comparing results, and logging discrepancies to build confidence before cutover. Shadow reads should start at a low percentage (1%) and increase as discrepancies are resolved. The comparison must handle acceptable differences (e.g., timestamp precision, field ordering) while catching substantive ones (missing rows, wrong values).

- **Reversibility at every step**: Designing each phase so it can be paused or reversed; the hardest part is ensuring the old store stays usable as a fallback until the migration is fully validated. Reversibility requires maintaining the old database in a writable, consistent state throughout the migration. Decommissioning the old database is the last step and should happen only after the new database has served 100% of traffic for a bake period (typically 1-2 weeks).

- **Feature flag for cutover**: Using a feature flag to control which store serves reads and writes, enabling instant rollback by flipping the flag without a code deployment. The feature flag should support gradual rollout (e.g., 10% of reads from the new store, then 50%, then 100%) and per-user or per-tenant targeting for staged cutover. This granularity allows the team to detect issues early with minimal blast radius.

## Diagram

The migration advances through four phases, each gated by verification and reversible back to the previous phase via a feature flag.

```mermaid
stateDiagram-v2
    [*] --> OldOnly
    OldOnly --> DualWrite: enable dual write flag
    DualWrite --> Backfill: new store receiving fresh writes
    Backfill --> ShadowRead: row counts and checksums match
    ShadowRead --> NewReads: mismatch rate near zero
    NewReads --> NewOnly: bake period passed
    NewOnly --> [*]: decommission old store
    DualWrite --> OldOnly: rollback
    Backfill --> DualWrite: pause or restart
    ShadowRead --> Backfill: discrepancies found
    NewReads --> ShadowRead: rollback, flip reads to old
```

## Sample Code

This Python sketch shows the application-side dual write, flag-controlled shadow read, and an idempotent throttled backfill.

```python
import random, time, logging

log = logging.getLogger("migration")

class UserRepo:
    def __init__(self, old, new, flags):
        self.old, self.new, self.flags = old, new, flags

    def save(self, user):
        self.old.upsert(user)                    # old store stays the source of truth
        if self.flags.enabled("dual_write"):
            try:
                self.new.upsert(user)
            except Exception:
                log.exception("new-store write failed, queued for retry")
                self.flags.retry_queue.put(user["id"])  # never fail the user request

    def get(self, user_id):
        primary = self.new if self.flags.enabled("read_from_new") else self.old
        result = primary.get(user_id)
        if random.random() < self.flags.percent("shadow_read"):
            other = self.old if primary is self.new else self.new
            if normalize(other.get(user_id)) != normalize(result):
                log.warning("shadow mismatch id=%s", user_id)
        return result

def normalize(row):  # ignore harmless differences such as timestamp precision
    return {**row, "updated_at": row["updated_at"].replace(microsecond=0)} if row else row

def backfill(old, new, cursor=0, batch=1000, max_lag=5.0):
    while rows := old.scan(after_id=cursor, limit=batch):
        new.bulk_upsert(rows)                    # upsert makes restarts idempotent
        cursor = rows[-1]["id"]                  # persist this to resume later
        while old.replication_lag() > max_lag:   # back off when the source is stressed
            time.sleep(1)
```

## Verify a cutover at a common checkpoint

Equal source and target row counts conceal changed values and swapped keys. Compare snapshots at the same replication position. Classify missing, extra and different rows before deciding whether to switch traffic.

```python
source = {1: "a", 2: "b", 3: "c"}
target = {1: "a", 2: "B", 4: "d"}
print(sorted(source.keys() - target.keys()), sorted(target.keys() - source.keys()))
print([k for k in source if k in target and source[k] != target[k]])
```

```text
[3] [4]
[2]
```

## Common Interview Questions

- Walk through how you would migrate a production MySQL database to PostgreSQL with zero downtime.
- What is the four-phase migration approach? What are the entry and exit criteria for each phase?
- How do you handle the case where a dual write succeeds on one database but fails on the other?
- Describe how you would verify data consistency between old and new databases at scale (billions of rows).
- What are the risks of the final cutover step, and how do you mitigate them?

## Real-World Examples

- **Stripe**: Published the definitive guide to online migrations at scale, describing their four-phase approach (dual-write, backfill, shadow-read, cutover) that has been adopted by countless engineering teams across the industry.
- **GitLab**: Conducted several large-scale database migrations, including their experience (and famous 2017 incident) that reinforced the importance of backup verification and rollback planning during migration operations.
- **Shopify**: Regularly performs MySQL upgrades and shard migrations across their massive e-commerce platform, sharing detailed post-migration write-ups about their tooling and processes.

## Review questions

**1. Why align the checkpoints?**

A comparison during replication lag mixes real corruption with updates still in transit.

**2. When is routing back insufficient?**

Once the new store accepts writes absent from the old store, rollback requires a safe way to synchronize those changes.

## Useful Links

- [Stripe Engineering -- Online Migrations at Scale](https://stripe.com/blog/online-migrations)
- [GitLab -- Post-Incident Review: Database Incident](https://about.gitlab.com/blog/2017/02/10/postmortem-of-database-outage-of-january-31/)
- [Shopify Engineering -- Upgrading MySQL at Shopify](https://shopify.engineering/)
- [Martin Fowler -- Evolutionary Database Design](https://martinfowler.com/articles/evodb.html)
- [GitHub Engineering -- gh-ost: Online Schema Migrations](https://github.blog/engineering/infrastructure/gh-ost-github-s-online-schema-migration-tool-for-mysql/)
