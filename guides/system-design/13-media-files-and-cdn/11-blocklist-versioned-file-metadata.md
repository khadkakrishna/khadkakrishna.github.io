# Blocklist Versioned File Metadata

> **TLDR:** A blocklist is an ordered list of content-addressed block hashes that represents a file at a specific version, and versioned file metadata stores the history of these blocklists to enable point-in-time restore, efficient diffs, and conflict detection in file sync systems.

## Description

- In any file synchronization system that uses block-level storage, the question of "what is this file right now?" is answered by a blocklist -- an ordered array of block hashes that, when the corresponding blocks are fetched and concatenated, perfectly reconstruct the file.
- Each version of a file has its own blocklist, and the metadata service maintains a version chain that links each version to its predecessor. This is the data structure at the heart of systems like Dropbox, where every file save creates a new version entry with a new blocklist.
- The metadata schema for a versioned file typically includes a file identifier, a version number or vector clock, a reference to the parent version, the ordered blocklist, the total file size, a modification timestamp, and a checksum of the entire file.
- This metadata is stored in a database (relational or key-value) that must support high write throughput (millions of users saving files concurrently) and strong consistency (clients must never see a half-written version). In practice, systems shard this database by user or namespace and use optimistic concurrency control to handle concurrent writes.
- Versioned blocklists make diff computation between file versions remarkably efficient. To determine what changed between version N and version N+1, the system compares the two blocklists element by element.
- Blocks present in the new version but absent in the old are "added" -- they need to be uploaded. Blocks present in the old version but absent in the new are "removed" -- they can be garbage collected if no other version references them. Blocks that appear at different positions indicate content rearrangement. This block-level diffing enables the sync client to transfer only the changed blocks, which is the fundamental optimization that makes syncing large files practical.
- Conflict detection relies directly on versioned metadata. When a client submits a new version, it specifies the parent version it was based on. If the server's current head version matches that parent, the update is accepted atomically. If not, it means another client has already advanced the version chain, creating a fork.
- The server then applies a conflict resolution policy: last-writer-wins (simple but lossy), creating a conflict copy (Dropbox's approach for binary files), or attempting an automatic merge if the file format supports it.
- The version chain also enables point-in-time restore and undo functionality. A user can browse the version history of any file, view what changed in each version (via blocklist diffs), and restore an older version by simply making its blocklist the new head version.
- Retention policies determine how long old versions are kept -- typically 30-180 days for consumer products and indefinitely for enterprise tiers. Garbage collection runs periodically to reclaim blocks that are no longer referenced by any retained version, using reference counting or mark-and-sweep algorithms.

## Types / Categories

- **Linear Version Chain** -- Each version points to exactly one parent, forming a simple linked list. Easy to implement and reason about, but does not naturally represent concurrent edits from multiple devices.
- **Branching Version DAG** -- Versions form a directed acyclic graph where forks represent concurrent edits. This model explicitly represents conflicts and is used by version control systems like Git. File sync systems that detect conflicts are implicitly working with a DAG.
- **Vector Clock Versioning** -- Each device maintains its own counter, and a version is identified by the vector of all device counters at the time of the edit. This allows precise detection of concurrent edits without a central coordinator.
- **Snapshot-Based Versioning** -- Instead of tracking per-file versions, the system periodically snapshots the entire file tree. This simplifies point-in-time restore for the whole tree but is less efficient for fine-grained per-file history.
- **Operational Versioning** -- Instead of storing blocklists, the system stores the operations (edits) that transformed one version into the next. Used in collaborative editing systems (Google Docs) where operations can be merged semantically.

## Key Concepts

- **Blocklist** -- An ordered array of block hashes representing a file's contents at a specific version. The file is reconstructed by fetching and concatenating the blocks in order. The blocklist acts as a "recipe" for building the file: the actual block data lives in the block store, while the blocklist lives in the metadata service. This separation allows the same block to be referenced by multiple files and multiple versions without duplication.

- **Version chain** -- Each file entry has a version number (or vector clock) that increments on every save, linking back to its parent version for history traversal. The version chain enables undo, audit logging, and point-in-time restore. In a system with multiple devices, the version chain can fork when devices edit the same file concurrently, requiring conflict resolution to reunify the chain.

- **Metadata schema** -- A record like `(file_id, version, parent_version, blocklist[], size, modified_at, checksum)` stored in a relational or key-value database. Additional fields may include the device ID that created the version, the user agent, and a human-readable description of the change. The schema must support efficient queries by file_id (to get the latest version), by file_id and version (to get a specific version), and by parent_version (to detect forks).

- **Diff between versions** -- Comparing two blocklists element by element reveals which blocks are added, removed, or moved. Only changed blocks need to be transferred during sync. This comparison runs in O(n) time where n is the number of blocks, and the result is a compact "delta" that can be sent to other clients as a sync instruction. For very large files (e.g., database dumps), this block-level diff can reduce transfer sizes by orders of magnitude.

- **Conflict detection** -- If two clients submit new versions with the same parent version, the server detects a fork. The fork can be resolved by last-writer-wins (discard one edit), conflict copy (keep both and let the user choose), or semantic merge (if the file format supports it, like text files or structured documents). The conflict resolution policy is a critical product and UX decision.

- **Garbage collection** -- Blocks that are no longer referenced by any current or retained version can be deleted to reclaim storage. Reference counting tracks how many versions point to each block; when the count drops to zero and the retention period has passed, the block is eligible for deletion. Mark-and-sweep GC is an alternative that periodically scans all version metadata and marks reachable blocks. GC must be careful not to delete blocks that are still being referenced by in-flight uploads or sync operations.

- **Compaction and retention policies** -- To limit metadata growth, systems apply retention policies that remove old versions after a configurable period (e.g., 30 days for free users, 180 days for paid users). Compaction can further reduce metadata size by merging intermediate versions that are unlikely to be needed individually, retaining only the blocklist snapshots at meaningful intervals.

## Diagram

Files own a chain of versions, each version holds an ordered blocklist, and blocks are shared and reference-counted across versions.

```mermaid
erDiagram
    FILE ||--o{ FILE_VERSION : "has history"
    FILE_VERSION ||--o{ VERSION_BLOCK : "blocklist"
    BLOCK ||--o{ VERSION_BLOCK : "referenced by"
    FILE_VERSION |o--o| FILE_VERSION : "parent"
    FILE {
        uuid file_id PK
        text path
        int head_version
    }
    FILE_VERSION {
        uuid file_id FK
        int version PK
        int parent_version
        bigint size
        timestamp modified_at
        text device_id
    }
    VERSION_BLOCK {
        uuid file_id FK
        int version FK
        int position
        char64 block_hash FK
    }
    BLOCK {
        char64 block_hash PK
        int ref_count
    }
```

## Sample Code

This SQL (PostgreSQL) DDL and queries cover versioned blocklists, a conflict-safe commit, and a block-level diff between two versions.

```sql
CREATE TABLE file_version (
    file_id        uuid        NOT NULL,
    version        int         NOT NULL,
    parent_version int,
    size           bigint      NOT NULL,
    modified_at    timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (file_id, version)
);

CREATE TABLE version_block (
    file_id    uuid     NOT NULL,
    version    int      NOT NULL,
    position   int      NOT NULL,          -- order within the blocklist
    block_hash char(64) NOT NULL,
    PRIMARY KEY (file_id, version, position),
    FOREIGN KEY (file_id, version) REFERENCES file_version
);

-- Commit only if the client's parent is still the head (otherwise a fork/conflict).
-- Run inside a transaction; the primary key rejects a concurrent duplicate version.
INSERT INTO file_version (file_id, version, parent_version, size)
SELECT :file_id, :parent + 1, :parent, :size
WHERE :parent = (SELECT max(version) FROM file_version WHERE file_id = :file_id);

-- Blocks that must be transferred to go from version 3 to version 5
SELECT b.position, b.block_hash
FROM version_block b
LEFT JOIN version_block a
  ON a.file_id = b.file_id AND a.version = 3 AND a.block_hash = b.block_hash
WHERE b.file_id = :file_id AND b.version = 5 AND a.block_hash IS NULL;

-- Garbage collection candidates: blocks no retained version references
SELECT DISTINCT old.block_hash
FROM version_block old
WHERE old.version < :retention_cutoff
  AND NOT EXISTS (SELECT 1 FROM version_block cur
                  WHERE cur.block_hash = old.block_hash
                    AND cur.version >= :retention_cutoff);
```

## Keep shared blocks alive across versions

Two file revisions share blocks and one revision repeats a block. Count references across every retained manifest before reclaiming any bytes. The block list itself still preserves order and repetition.

```python
from collections import Counter
old, new = ["a", "b", "a"], ["a", "c"]
refs = Counter(old + new)
refs.subtract(old)
print(sorted(k for k, n in refs.items() if n == 0))
```

```text
['b']
```

## Common Interview Questions

- How would you design the metadata schema for a file sync system that supports versioning and efficient diff computation?
- Walk me through what happens when a user saves a file on one device and another device needs to sync the change.
- How does the system detect that two devices have edited the same file concurrently? What conflict resolution strategies would you use?
- How would you implement point-in-time file restore using versioned blocklists?
- Describe the garbage collection process for unreferenced blocks. What are the edge cases you need to handle?

## Real-World Examples

- **Dropbox** -- Maintains versioned blocklists in a sharded metadata database. Each file save creates a new version entry with an updated blocklist. Dropbox keeps version history for 30 days (free) or 180 days (paid) and uses reference counting for garbage collection of orphaned blocks. Their conflict resolution creates a "conflicted copy" file when two devices edit the same file offline.
- **Git** -- Stores file content as blob objects identified by SHA-1 hashes, with tree objects representing directory listings (analogous to blocklists). Each commit points to a tree and a parent commit, forming a version DAG. Git's garbage collection (`git gc`) repacks loose objects and removes unreachable objects from the object store.
- **Perforce Helix Core** -- A version control system used in game development that stores versioned file metadata with depot-level deduplication. Each file revision is tracked with full metadata including the changelist number, file type, and the actual content (or a pointer to shared storage for identical revisions).

## Review questions

**1. Why is a still retained?**

Deleting the old manifest removes two references but one remains in the new version.

**2. What must happen before physical reclamation?**

Protect concurrent readers and publishers, then verify that no retained or in-flight manifest still references the candidate.

## Useful Links

- [Dropbox Tech Blog — Sync Engine Internals](https://dropbox.tech/)
- [Git Internals — Tree Objects and Blob References](https://git-scm.com/book/en/v2/Git-Internals-Git-Objects)
- [Wikipedia — Version Control](https://en.wikipedia.org/wiki/Version_control)
- [Martin Kleppmann — Designing Data-Intensive Applications (Chapter 5 — Replication and Versioning)](https://dataintensive.net/)
