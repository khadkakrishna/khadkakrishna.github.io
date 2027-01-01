# GitLab's Database Incident (PostgreSQL)

> **TLDR:** On January 31, 2017, GitLab lost production data when an engineer accidentally deleted a database directory, only to discover that all five backup mechanisms had independently failed -- making it the industry's most cited cautionary tale about backup verification.

## Description

- The GitLab database incident of January 31, 2017, is arguably the most important case study in modern data management.
- It is not a story about a particularly unusual technical failure -- accidental data deletion happens frequently. What makes it extraordinary is the compounding of failures: every single backup mechanism had independently failed, discovered only when they were desperately needed.
- GitLab handled the incident with radical transparency, live-streaming the recovery process and publishing one of the most detailed postmortems in the industry.
- The incident began with a routine maintenance problem. An engineer was working late at night to fix PostgreSQL replication lag.
- In a moment of fatigue-induced confusion -- multiple terminal windows open to different servers -- the engineer ran `rm -rf` on the production database directory instead of the staging one, deleting 300 GB of production data.
- The team turned to their backup systems, and each one failed. LVM snapshots had not been configured properly. Regular pg_dump backups had been silently failing for months. Continuous WAL archiving was not enabled. Azure disk snapshots had not been configured. S3 backups were also failing silently.
- Five independent backup mechanisms, all broken, all simultaneously.
- The only recovery option was a staging database snapshot approximately 6 hours old. Six hours of production data -- issues, merge requests, comments, CI/CD jobs, user data -- was permanently lost.
- GitLab's response set a new standard for transparency: live-streaming recovery on YouTube, maintaining a real-time Google Doc, tweeting updates, and publishing a detailed postmortem including the embarrassing details of each backup failure.
- The universal lessons: replication is not a backup (it faithfully replicated the deletion instantly); backup systems must be tested regularly; silent failures are the most dangerous failures; and human error under pressure is inevitable, so systems must be designed to survive it.

## When to Use / When to Avoid

- **Use this as a case study** to justify investment in backup verification, automated restore testing, and defense-in-depth data protection strategies.
- **Use the lessons learned** to design backup monitoring that alerts on failure rather than only on success.
- **Use this incident** to advocate for regular disaster recovery drills (game days) in your organization.
- **Reference this incident** when arguing against manual database operations in production without safeguards.
- **Use the transparency model** as inspiration for your organization's incident communication practices.

## Key Concepts

- **Human error under pressure**: The deletion happened during manual intervention to fix replication lag at 11 PM; fatigue and context switching contributed to running `rm -rf` on the wrong directory (production instead of staging). This is not an indictment of the engineer -- it is an indictment of the system that allowed a single command in a single terminal window to destroy production data. Systems must be designed to prevent, detect, and recover from human error, because it is inevitable.

- **Backup failures compounded**: Five different backup mechanisms (LVM snapshots, regular pg_dump, continuous archiving, Azure disk snapshots, S3 backups) had all independently failed or were misconfigured, leaving only a 6-hour-old staging snapshot as the last recovery option. The probability of all five failing simultaneously seems astronomically low -- but each failure was a configuration or process issue, not a random event, and nobody was checking that any of them worked.

- **Backup verification is essential**: The incident demonstrated that untested backups are not backups. GitLab's backup jobs had been silently failing for months without alerting anyone. The fix is automated restore testing -- regularly restoring backups to a staging environment, verifying data integrity, and alerting immediately when a restore test fails. This is not optional; it is the only way to know your backups work.

- **Transparent incident response**: GitLab live-streamed the recovery process on YouTube, shared a real-time Google Doc with the public, and published a detailed postmortem -- setting a standard for incident transparency. This transparency built more trust than a successful recovery would have. Users could see the team working hard to recover data, understood exactly what was lost, and gained confidence that GitLab would prevent recurrence.

- **Replication is not a backup**: PostgreSQL streaming replication propagated the deletion to the replica instantly; replication protects against hardware failure but not against logical errors or accidental deletions. This distinction is critical and commonly misunderstood. Replication copies every write -- including destructive ones. Backups provide a historical state that is independent of current writes, enabling recovery from logical corruption.

- **Defense in depth for data**: The postmortem led GitLab to implement multiple independent, verified backup strategies with regular restore drills and alerting on backup job failures. The defense-in-depth principle applies to data protection just as it does to security: multiple independent layers of protection, each with its own monitoring and verification, so that no single failure (or even multiple failures) results in data loss.

## Diagram

The deletion on the primary replicated instantly to the replica, and every backup path was already broken, leaving only a stale staging copy.

```mermaid
flowchart TD
    P[("db1 primary")] -->|"streaming replication"| R[("db2 replica")]
    ENG["Engineer: rm -rf on wrong host"] -->|"deletes data directory"| P
    P -.->|"deletion replicated"| R
    P --> B1["LVM snapshot: not configured"]
    P --> B2["pg_dump: silently failing"]
    P --> B3["WAL archiving: not enabled"]
    P --> B4["Azure disk snapshot: not configured"]
    P --> B5["S3 backup: empty"]
    B1 --> X["No usable backup"]
    B2 --> X
    B3 --> X
    B4 --> X
    B5 --> X
    X --> S["Staging snapshot, about 6 hours old"]
    S --> REC["Restore with 6 hours of data lost"]
```

## Sample Code

This script is a restore-verification job that fails loudly when the latest backup is stale, will not restore, or restores to implausible data.

```python
import subprocess, sys, time, glob, os
import psycopg2

BACKUP_GLOB = "/backups/pg_dump_*.dump"
MAX_AGE_S = 26 * 3600     # daily backup plus slack
MIN_BYTES = 100 * 1024**2 # a 300 GB database should never dump to a few KB
SCRATCH_DB = "restore_check"

def alert(msg):  # replace with PagerDuty/Slack; the point is that failure is loud
    print(f"ALERT: {msg}", file=sys.stderr); sys.exit(1)

def main():
    files = sorted(glob.glob(BACKUP_GLOB), key=os.path.getmtime)
    if not files:
        alert("no backups found")
    latest = files[-1]
    if time.time() - os.path.getmtime(latest) > MAX_AGE_S:
        alert(f"latest backup is stale: {latest}")
    if os.path.getsize(latest) < MIN_BYTES:
        alert(f"backup suspiciously small: {os.path.getsize(latest)} bytes")

    subprocess.run(["dropdb", "--if-exists", SCRATCH_DB], check=True)
    subprocess.run(["createdb", SCRATCH_DB], check=True)
    r = subprocess.run(["pg_restore", "--exit-on-error", "-d", SCRATCH_DB, latest])
    if r.returncode != 0:
        alert("pg_restore failed")

    with psycopg2.connect(dbname=SCRATCH_DB) as conn, conn.cursor() as cur:
        cur.execute("SELECT count(*) FROM projects")  # sanity check on a core table
        if cur.fetchone()[0] == 0:
            alert("restored database has no projects")
    print("restore verified:", latest)

if __name__ == "__main__":
    main()
```

## Rank backups by demonstrated recoverability

The [GitLab incident report](https://about.gitlab.com/blog/postmortem-of-database-outage-of-january-31/) motivates a restore exercise. In this fictional drill, snapshots are labeled by hour and whether they passed verification. At hour 24, a recent filename alone understates possible data loss.

```python
snapshots = [(12, True), (18, True), (22, False), (23, False)]
usable = [hour for hour, verified in snapshots if verified]
print(24 - max(usable) if usable else "no verified restore")
```

```text
6
```

## Common Interview Questions

- What went wrong in the GitLab database incident? Identify the root cause and the contributing factors.
- Why is replication not a substitute for backups? Give specific scenarios where replication fails to protect data.
- How would you design a backup verification system that detects silent backup failures?
- What organizational and process changes would you recommend to prevent a similar incident at your company?
- Discuss GitLab's decision to handle the incident transparently. What are the risks and benefits of this approach?

## Real-World Examples

- **GitLab (2017)**: The primary case study -- lost 6 hours of production data when an accidental deletion combined with five failed backup systems, leading to the most cited backup verification cautionary tale in the industry.
- **Toy Story 2 (1998)**: Pixar nearly lost the entire Toy Story 2 movie when someone accidentally ran `rm -rf *` on the main file server. The regular backup system had been silently failing. The film was saved only because a technical director had a personal copy on her home machine for remote work.
- **MySpace (2019)**: Lost 12 years of user-uploaded music, photos, and videos during a server migration, reportedly due to corrupted backups that were not verified before the old servers were decommissioned.

## Review questions

**1. Why does the drill show a six-hour gap?**

Hour eighteen is the latest tested usable snapshot. Two newer candidates failed verification.

**2. What would improve confidence in recovery time?**

Run an isolated restore through application checks, record elapsed time and confirm the necessary operators and dependencies are available.

## Useful Links

- [GitLab -- Postmortem of Database Outage of January 31, 2017](https://about.gitlab.com/blog/2017/02/10/postmortem-of-database-outage-of-january-31/)
- [GitLab -- Database Incident Live Doc (Google Docs)](https://docs.google.com/document/d/1GCK53YDcBWQveod9kfzW-VCxIABGiryG7_z_6jHdVik/)
- [PostgreSQL Documentation -- Continuous Archiving and PITR](https://www.postgresql.org/docs/current/continuous-archiving.html)
- [Google SRE Book -- Chapter 26: Data Integrity](https://sre.google/sre-book/data-integrity/)
- [Wikipedia -- GitLab (History section)](https://en.wikipedia.org/wiki/GitLab)
