# Backups and Restore

> **TLDR:** Backups and restore form the last line of defense against data loss, but a backup strategy is only as good as its regularly tested restore process -- untested backups are not backups.

## Description

- Backups and restore are foundational to data protection, yet they are among the most commonly neglected operational practices.
- Every organization stores data that would be catastrophic to lose -- customer records, financial transactions, configuration state, intellectual property. Backups provide the safety net, but the restore process is what actually matters. A backup that cannot be restored within the required time window is worthless.
- The two key metrics that define a backup strategy are RPO (Recovery Point Objective) and RTO (Recovery Time Objective). RPO answers "how much data can we afford to lose?" and RTO answers "how long can the system be down during a restore?"
- These metrics drive every design decision, from backup frequency to storage technology to restore automation.
- Backup strategies range from simple full backups (copy everything periodically) to sophisticated continuous archiving (stream every write-ahead log entry to durable storage for point-in-time recovery). The right approach depends on data volume, change rate, RPO/RTO requirements, and cost constraints.
- Most production systems use a combination: periodic full backups supplemented by incremental or differential backups, with continuous WAL archiving for the most critical databases.
- The most dangerous failure mode is silent backup corruption. Backups can fail silently for months -- the job runs but produces empty files, the storage account permissions change, or the backup format becomes incompatible with the current software version.
- Only regular restore testing catches these problems. The industry standard is to periodically restore backups to a staging environment, run consistency checks, and verify that the restored data is usable.
- GitLab's famous 2017 database incident is the canonical cautionary tale: five backup mechanisms had all independently failed, discovered only when a real disaster occurred.

## Types / Categories

- **Full Backup**: Copies all data; simple to restore but time-consuming and storage-intensive to create.
- **Incremental Backup**: Copies only changes since the last backup of any type; fast to create but requires the full chain of increments to restore.
- **Differential Backup**: Copies changes since the last full backup; larger than incremental but simpler to restore (only need the last full plus the last differential).
- **Continuous Archiving (WAL/Binlog)**: Streams database transaction logs to durable storage in near real time, enabling point-in-time recovery to any moment.
- **Snapshot-based Backup**: Uses filesystem or storage-layer snapshots (LVM, EBS, ZFS) for near-instant, consistent backups of entire volumes.

## Key Concepts

- **RPO and RTO**: Recovery Point Objective is the maximum acceptable data loss (in time); Recovery Time Objective is the maximum acceptable downtime during a restore. These are business decisions, not purely technical ones -- a financial trading system might have an RPO of zero seconds (synchronous replication) while a marketing analytics database might tolerate an RPO of 24 hours.

- **Full, incremental, and differential backups**: Full backups copy everything; incremental backups copy only changes since the last backup; differential copies changes since the last full backup. Each trades storage cost against restore speed. A common strategy is weekly full backups with daily differentials and hourly incrementals, providing a balance of storage efficiency and restore simplicity.

- **Write-ahead log (WAL) archiving**: Continuously shipping database transaction logs to durable storage enables point-in-time recovery to any moment, not just the last snapshot. For PostgreSQL, this means archiving WAL segments to S3 or similar storage, allowing recovery to any transaction between the last base backup and the most recent archived WAL segment.

- **Backup verification**: Periodically restoring backups to a staging environment and running consistency checks to confirm they are usable. Verification should be automated and scheduled -- not a manual process that depends on someone remembering to do it. Automated restore tests should check data integrity (checksums), schema compatibility, and application functionality against the restored database.

- **Offsite and cross-region storage**: Storing backups in a different geographic region or cloud account to protect against regional outages or account-level compromises. The principle is that backups should survive any single failure that could destroy the primary data -- including account deletion, regional disasters, and ransomware attacks that compromise the primary cloud account.

- **Retention policies**: Defining how long backups are kept, balancing storage costs against compliance requirements and the likelihood of late-discovered corruption. A common retention scheme is daily backups retained for 30 days, weekly for 90 days, and monthly for a year. Legal and regulatory requirements (HIPAA, SOX, GDPR) may mandate specific retention periods for certain data types.

## Diagram

Periodic base backups plus continuous WAL archiving to a separate region enable point-in-time recovery, and an automated restore test proves the backups are usable.

```mermaid
flowchart LR
    DB[("Primary PostgreSQL")] -->|"nightly base backup"| S3A["Backup bucket, region A"]
    DB -->|"continuous WAL archive"| S3A
    S3A -->|"cross-region replication"| S3B["Backup bucket, region B, separate account"]
    S3B --> RT["Scheduled restore test"]
    RT --> ST[("Scratch instance")]
    ST --> CHK{"Checksums and row counts OK?"}
    CHK -->|"yes"| OK["Record RTO and RPO achieved"]
    CHK -->|"no"| AL["Page: backup is broken"]
    S3B -.->|"disaster: restore to target time"| NEW[("New primary")]
```

## Sample Code

This bash script restores the latest base backup plus archived WAL to a scratch directory at a target time and runs sanity checks, which is the automated restore test.

```bash
#!/usr/bin/env bash
# Primary postgresql.conf (for reference):
#   archive_mode = on
#   archive_command = 'aws s3 cp %p s3://acme-pg-backups/wal/%f'
set -euo pipefail

BUCKET=s3://acme-pg-backups
TARGET_TIME="${1:?usage: restore-test.sh '2026-03-01 03:00:00+00'}"
PGDATA=$(mktemp -d /var/tmp/restore-XXXX)
START=$(date +%s)

# 1. Fetch the newest base backup (pg_basebackup -Ft output)
LATEST=$(aws s3 ls "$BUCKET/base/" | sort | tail -n1 | awk '{print $4}')
aws s3 cp "$BUCKET/base/$LATEST" - | tar -xzf - -C "$PGDATA"
chmod 700 "$PGDATA"

# 2. Configure point-in-time recovery from the WAL archive
cat >> "$PGDATA/postgresql.auto.conf" <<EOF
restore_command = 'aws s3 cp $BUCKET/wal/%f %p'
recovery_target_time = '$TARGET_TIME'
recovery_target_action = 'promote'
EOF
touch "$PGDATA/recovery.signal"

# 3. Start on a scratch port and wait for recovery to finish
pg_ctl -D "$PGDATA" -o "-p 5499" -w start
until psql -p 5499 -Atc "SELECT NOT pg_is_in_recovery()" | grep -q t; do sleep 2; done

# 4. Verify the data is usable, not just that the files exist
psql -p 5499 -v ON_ERROR_STOP=1 -Atc "SELECT count(*) FROM orders" | awk '$1 > 0 {ok=1} END {exit !ok}'
pg_dumpall -p 5499 --schema-only > /dev/null

pg_ctl -D "$PGDATA" stop && rm -rf "$PGDATA"
echo "restore OK; measured RTO: $(( $(date +%s) - START ))s"
```

## Find the last contiguous recovery point

A full snapshot covers sequence 100. Archived changes continue through 105 but record 103 is missing. Applying later records could yield a state the source never reached. Stop at the first gap.

```python
available = {101, 102, 104, 105}
last = 100
while last + 1 in available:
    last += 1
print(last)
```

```text
102
```

## Common Interview Questions

- How would you design a backup strategy for a database that processes 100,000 transactions per second with an RPO of 1 minute?
- What is the difference between replication and backups? Why is replication alone insufficient?
- How do you test that backups are actually restorable without impacting production?
- Describe a scenario where incremental backups would fail to restore correctly. How do you mitigate this?
- How would you protect backups against ransomware attacks that encrypt both primary data and backup storage?

## Real-World Examples

- **GitLab (2017 incident)**: Discovered during a production database loss that all five backup mechanisms had independently failed. This became the industry's most cited example of why backup verification is essential.
- **AWS**: Provides AWS Backup as a centralized service that automates backup scheduling, retention, and cross-region copying for dozens of AWS service types, with built-in restore testing capabilities.
- **Netflix**: Uses extensive backup and restore automation as part of their chaos engineering practice, regularly testing database restore procedures to ensure they work when needed.

## Review questions

**1. Why is the newest archived timestamp misleading?**

It describes the last received file. Recoverability also requires its predecessors and a compatible baseline.

**2. What should a restore drill prove?**

Restore in isolation, start the application, run integrity checks and time the full path to usable service.

## Useful Links

- [PostgreSQL Documentation -- Backup and Restore](https://www.postgresql.org/docs/current/backup.html)
- [AWS Backup Documentation](https://docs.aws.amazon.com/aws-backup/latest/devguide/whatisbackup.html)
- [Google SRE Book -- Chapter 26: Data Integrity](https://sre.google/sre-book/data-integrity/)
- [Wikipedia -- Backup](https://en.wikipedia.org/wiki/Backup)
