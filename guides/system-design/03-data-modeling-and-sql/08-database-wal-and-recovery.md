# Database WAL and Recovery (PostgreSQL, with Code)

> **TLDR:** Write-Ahead Logging (WAL) ensures data durability and crash recovery by writing every change to a sequential log before applying it to data files, and it also serves as the foundation for replication, point-in-time recovery, and logical decoding in PostgreSQL.

## Description

- Write-Ahead Logging (WAL) is the mechanism that makes PostgreSQL durable -- before any change is applied to actual data files (tables, indexes), a record of that change is first written to a sequential log
- If the database crashes, the log can be replayed from the last checkpoint to bring data files back to a consistent state, guaranteeing no committed transaction's data is ever lost
- PostgreSQL enforces the write-ahead rule: a data page modification must not be flushed to disk before the corresponding WAL record is flushed
- WAL records are written to 16MB segment files in `pg_wal/` using sequential I/O (the fastest pattern for both spinning disks and SSDs), while data files use a slower random I/O pattern
- Checkpoints are periodic operations where PostgreSQL flushes all dirty data pages from shared buffers to disk and records the current WAL position
- After a checkpoint, WAL records before that position are no longer needed for crash recovery, reducing recovery time; the tradeoff is that checkpoints generate a burst of I/O that can impact performance
- The `checkpoint_timeout` and `max_wal_size` parameters control checkpoint frequency
- WAL is the foundation for PostgreSQL's replication capabilities -- streaming replication sends WAL records from a primary to standby servers in real time
- Synchronous replication ensures the primary does not acknowledge a commit until at least one standby has confirmed receipt, providing strong cross-server durability
- Point-in-time recovery (PITR) uses a base backup plus archived WAL segments to restore a database to any moment in time, essential for recovering from accidental data deletion or corruption
- Logical decoding extracts logical change events (inserts, updates, deletes on individual rows) from the WAL stream, producing row-level changes consumable by external systems like CDC pipelines, audit logs, and search index updates
- Tools like Debezium use logical decoding to stream PostgreSQL changes to Kafka

## Types / Categories

- **Physical WAL replication** replays page-level changes on standby servers, creating exact byte-for-byte copies of the primary; used for high-availability failover.
- **Logical WAL decoding** extracts row-level change events from the WAL stream for consumption by external systems; used for CDC, audit, and cross-database replication.
- **Synchronous replication** ensures the primary waits for at least one standby to confirm WAL receipt before acknowledging commits; strongest durability but adds latency.
- **Asynchronous replication** sends WAL without waiting for standby confirmation; lower latency but allows small data loss if the primary fails before the standby catches up.
- **Continuous archiving (PITR)** archives WAL segments to external storage, enabling restoration to any point in time from a base backup plus WAL.
- **WAL-based incremental backup** (pg_basebackup, Barman, pgBackRest) uses WAL to create incremental backups that capture only changes since the last backup.

## Key Concepts

- **Write-ahead rule** guarantees that WAL records are flushed to disk before the corresponding data page changes, ensuring no committed data is lost on crash. This rule is the fundamental durability guarantee. The `synchronous_commit` parameter controls how strictly this rule is enforced: `on` (default) waits for local WAL flush, `remote_apply` waits for standby replay, `off` allows the commit to return before WAL flush (risking data loss for better performance).

- **WAL segments** are 16MB files (by default) stored in `pg_wal/`, written sequentially for high throughput and archived for backup purposes. A busy PostgreSQL instance may generate hundreds of WAL segments per hour. WAL archiving copies completed segments to external storage (S3, NFS) for PITR. The `wal_level` parameter controls how much information is included: `replica` (default) supports physical replication, `logical` supports logical decoding.

- **Checkpoints** periodically flush all dirty data pages to disk and record a WAL position, reducing the amount of WAL that must be replayed during recovery. A checkpoint involves writing all modified pages from shared buffers to the heap files. The `checkpoint_completion_target` parameter (default 0.9) spreads the I/O over the checkpoint interval to avoid a sudden burst that degrades performance.

- **Point-in-time recovery (PITR)** restores a database to any moment by replaying WAL from a base backup up to the desired timestamp. This is the primary defense against accidental data destruction (a developer running `DELETE FROM users` without a WHERE clause). PITR requires continuous WAL archiving and periodic base backups. The recovery target can be specified as a timestamp, transaction ID, or named restore point.

- **Streaming replication** sends WAL records from a primary to standby servers in real time, enabling hot standbys and high availability. Standby servers can serve read-only queries while replaying WAL, distributing read load. Replication lag (the delay between the primary's WAL position and the standby's replay position) is a key metric: high lag means the standby's data is stale, and failover would lose recent transactions.

- **pg_wal configuration** (`wal_level`, `max_wal_size`, `checkpoint_timeout`, `synchronous_commit`) tunes the tradeoff between durability, write performance, and recovery time. Increasing `max_wal_size` allows more WAL to accumulate before a checkpoint, improving write performance but increasing recovery time. Decreasing `checkpoint_timeout` forces more frequent checkpoints, reducing recovery time but increasing I/O overhead.

## Diagram

A commit is acknowledged as soon as its WAL record is flushed, data pages are written lazily at checkpoints, and crash recovery replays the WAL from the last checkpoint.

```mermaid
sequenceDiagram
    participant C as Client
    participant B as Backend
    participant SB as Shared buffers
    participant W as WAL file
    participant D as Data files
    C->>B: UPDATE then COMMIT
    B->>SB: modify page in memory, page is dirty
    B->>W: append WAL record
    B->>W: fsync WAL
    B-->>C: commit acknowledged
    Note over SB,D: dirty page flushed later by checkpoint
    SB->>D: checkpoint writes dirty pages
    Note over W,D: crash before checkpoint, recovery replays WAL onto data files
```

## Sample Code

This small Python key-value store follows the write-ahead rule, with fsync before acknowledging, replay on startup, and checkpoints that truncate the log.

```python
import json
import os

class WalKV:
    def __init__(self, path):
        self.wal_path, self.snap_path = path + ".wal", path + ".snap"
        self.data = {}
        self._recover()
        self.wal = open(self.wal_path, "ab", buffering=0)

    def _recover(self):
        if os.path.exists(self.snap_path):              # start from the last checkpoint
            with open(self.snap_path) as f:
                self.data = json.load(f)
        if os.path.exists(self.wal_path):               # then replay newer WAL records
            with open(self.wal_path, "rb") as f:
                for line in f:
                    try:
                        self._apply(json.loads(line))
                    except json.JSONDecodeError:
                        break                           # torn write from a crash: stop here

    def _apply(self, rec):
        if rec["op"] == "set":
            self.data[rec["k"]] = rec["v"]
        else:
            self.data.pop(rec["k"], None)               # replay is idempotent

    def _write(self, rec):
        self.wal.write((json.dumps(rec) + "\n").encode())
        os.fsync(self.wal.fileno())                     # durable BEFORE we touch memory or ack
        self._apply(rec)

    def set(self, k, v): self._write({"op": "set", "k": k, "v": v})
    def delete(self, k): self._write({"op": "del", "k": k})

    def checkpoint(self):
        tmp = self.snap_path + ".tmp"
        with open(tmp, "w") as f:
            json.dump(self.data, f)
            f.flush(); os.fsync(f.fileno())
        os.replace(tmp, self.snap_path)                 # atomic swap of the snapshot
        self.wal.truncate(0)                            # old WAL no longer needed for recovery
```

## Replay a page twice

A page stores the highest log sequence number it reflects. Redo compares this marker with each record before applying its delta. The toy log contains only committed changes to one page.

```python
page_lsn, value = 5, 20
log = [(5, 3), (6, 2), (7, -1)]
for lsn, delta in log * 2:
    if lsn > page_lsn:
        value += delta
        page_lsn = lsn
print(page_lsn, value)
```

```text
7 21
```

## Common Interview Questions

- Explain the write-ahead logging principle and why it is essential for database durability.
- How does point-in-time recovery work, and what would you need to set up to enable it?
- What is the difference between synchronous and asynchronous replication, and when would you choose each?
- How do checkpoints affect both performance and recovery time in PostgreSQL?
- What is logical decoding, and how is it used for change data capture?

## Real-World Examples

- **Crunchy Data's pgBackRest:** pgBackRest is one of the most popular backup tools for PostgreSQL, built entirely around WAL archiving and PITR. It supports incremental backups, parallel backup/restore, and encryption, and is used by organizations running some of the largest PostgreSQL deployments.
- **Debezium CDC:** Debezium uses PostgreSQL's logical decoding to stream row-level changes to Kafka topics. Companies like Zalando and Wepay use this pattern to keep search indexes, caches, and analytical databases in sync with their PostgreSQL source of truth.
- **Amazon RDS for PostgreSQL:** AWS RDS automates WAL management, including continuous archiving to S3, point-in-time recovery with 5-minute granularity, and automated failover using streaming replication, abstracting away the operational complexity of WAL management.

## Review questions

**1. Why must the log be durable before its page?**

Recovery needs a durable account of any changes that reach storage, including those requiring rollback.

**2. What is missing for uncommitted changes?**

Recovery must track transaction outcomes and apply undo or visibility rules appropriate to the engine.

## Useful Links

- [PostgreSQL Documentation — Write-Ahead Logging (WAL)](https://www.postgresql.org/docs/current/wal.html)
- [PostgreSQL Documentation — Continuous Archiving and PITR](https://www.postgresql.org/docs/current/continuous-archiving.html)
- [PostgreSQL Documentation — WAL Configuration](https://www.postgresql.org/docs/current/wal-configuration.html)
- [Wikipedia — Write-Ahead Logging](https://en.wikipedia.org/wiki/Write-ahead_logging)
- [Crunchy Data — PostgreSQL WAL Deep Dive](https://www.crunchydata.com/blog)
