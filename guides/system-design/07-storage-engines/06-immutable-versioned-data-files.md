# Immutable Versioned Data Files

> **TLDR:** Immutable versioned data files are a storage pattern where data is written once and never modified in place -- updates produce new file versions while old versions are retained, enabling time travel, snapshot isolation, and safe concurrent access without locks.

## Description

- Immutable versioned data files are a storage pattern where data files are created, sealed, and never modified in place. Any update, insert, or delete produces new files rather than editing existing ones.
- A version manifest or transaction log tracks which files belong to each version (snapshot) of the dataset, enabling readers to see a consistent point-in-time view. This pattern underpins modern data lake table formats like Delta Lake, Apache Iceberg, and Apache Hudi.
- The immutability guarantee simplifies almost every aspect of distributed storage. Since files never change after creation, they can be freely cached, replicated, and served from CDNs without invalidation concerns.
- There are no partial-write corruption risks because a file is either fully written and committed, or it does not exist. Concurrent readers never block writers and vice versa, because they operate on independent snapshots.
- Time travel is a powerful capability enabled by this pattern. By retaining old file versions and their manifests, the system can reconstruct the exact state of the dataset at any prior point in time.
- This is valuable for auditing, debugging, reproducing analytical results, and recovering from accidental deletions or corruptions.
- The main cost of immutability is storage overhead. Since updates create new files rather than modifying existing ones, the system temporarily stores multiple versions of the same data.
- Garbage collection (also called vacuum or expire snapshots) is essential: a configurable retention policy determines how long old snapshots are kept before their files are deleted. Without garbage collection, storage costs grow without bound.
- The two main strategies for handling updates are copy-on-write and merge-on-read. Copy-on-write rewrites entire data files when any row within them changes, producing new files that are immediately optimal for reads but expensive to write.
- Merge-on-read writes small delta files alongside the base data files, deferring the merge to query time. This makes writes fast but reads slower. Periodic compaction converts merge-on-read deltas into copy-on-write base files, providing a tunable balance.

## Types / Categories

- **Copy-on-write (COW)**: Updates rewrite entire data files containing modified rows. Reads are fast since each file is self-contained, but writes are expensive for large files with small updates. Used by Delta Lake and Iceberg by default.
- **Merge-on-read (MOR)**: Updates write small delta/log files alongside base data files. Writes are fast, but reads must merge base and delta files at query time. Used by Apache Hudi's MOR tables and Iceberg's positional deletes.
- **Transaction-log based**: A sequential transaction log records every change (add file, remove file) as an entry. The current dataset state is reconstructed by replaying the log. Delta Lake uses this approach with JSON/Parquet checkpoint files.
- **Manifest-based**: A tree of manifest files points to data files with per-file statistics. Each snapshot has its own manifest list. Apache Iceberg uses this approach for efficient partition pruning and file skipping.

## Key Concepts

- **Write-once semantics**: Data files are created and then sealed; modifications result in new files rather than in-place edits, eliminating partial-write corruption risks. This is the single most important property of the pattern, as it cascades into simplifications across caching, replication, and concurrency.

- **Version manifests**: A manifest or transaction log tracks which files belong to each version (snapshot), enabling readers to see a consistent point-in-time view of the data. The manifest itself is typically small and can be read quickly to determine the full file set for any snapshot.

- **Time travel queries**: By retaining old file versions and their manifests, the system supports querying historical states of the dataset at any prior snapshot. This is critical for auditing, debugging, and reproducibility in data pipelines.

- **Snapshot isolation**: Concurrent readers and writers operate on independent snapshots. Writers produce new versions atomically while readers continue seeing a stable, consistent view. This provides serializable isolation without locks.

- **Garbage collection**: Old file versions must eventually be cleaned up to reclaim storage. A configurable retention policy determines how long historical snapshots are preserved. Running garbage collection too aggressively breaks time travel; running it too infrequently wastes storage.

- **Copy-on-write vs. merge-on-read**: Updates either rewrite entire files (copy-on-write) for fast reads or write delta files (merge-on-read) for fast writes, with periodic compaction merging deltas into base files. The choice depends on the read/write ratio of the workload.

## Diagram

Each commit adds a new snapshot manifest that references immutable data files, so old snapshots stay readable until garbage collection removes unreferenced files.

```mermaid
flowchart LR
    S1["Snapshot v1"] --> A["data-a.parquet"]
    S1 --> B["data-b.parquet"]
    S2["Snapshot v2 (update rewrites b)"] --> A
    S2 --> B2["data-b2.parquet"]
    S3["Snapshot v3 (insert)"] --> A
    S3 --> B2
    S3 --> C["data-c.parquet"]
    R1["Reader at v1"] -.-> S1
    R3["Reader at v3 (current)"] -.-> S3
    GC["Vacuum (retention expired)"] -. "deletes unreferenced data-b.parquet" .-> B
```

## Sample Code

This is a tiny copy-on-write table with snapshot manifests, time travel, and vacuum.

```python
import itertools

class VersionedTable:
    def __init__(self):
        self.files = {}               # file name -> immutable tuple of rows
        self.snapshots = {0: []}      # version -> list of file names
        self.current = 0
        self._ids = itertools.count()

    def _commit(self, file_names):
        self.current += 1
        self.snapshots[self.current] = file_names  # atomic pointer flip

    def insert(self, rows):
        name = f"data-{next(self._ids)}"
        self.files[name] = tuple(rows)            # write-once: never mutated
        self._commit(self.snapshots[self.current] + [name])

    def update(self, predicate, fn):
        # Copy-on-write: rewrite every file containing a matching row.
        new_names = []
        for name in self.snapshots[self.current]:
            rows = self.files[name]
            if any(predicate(r) for r in rows):
                new = f"data-{next(self._ids)}"
                self.files[new] = tuple(fn(r) if predicate(r) else r for r in rows)
                new_names.append(new)
            else:
                new_names.append(name)            # untouched files are shared
        self._commit(new_names)

    def read(self, version=None):                 # time travel when version is set
        v = self.current if version is None else version
        return [r for n in self.snapshots[v] for r in self.files[n]]

    def vacuum(self, keep_last=1):
        keep = range(self.current - keep_last + 1, self.current + 1)
        live = {n for v in keep for n in self.snapshots[v]}
        for n in list(self.files):
            if n not in live:
                del self.files[n]

t = VersionedTable()
t.insert([{"id": 1, "v": "a"}]); t.insert([{"id": 2, "v": "b"}])
t.update(lambda r: r["id"] == 2, lambda r: {**r, "v": "B"})
print(t.read(version=2), t.read())  # old and new views coexist
```

## Pin a manifest for a reader

A writer replaces one part during a long scan. Capture the file list once so the reader never combines files selected from different generations. Immutable file names allow the old reader to finish.

```python
manifests = {1: ("a1", "b1"), 2: ("a2", "b1")}
current = 1
reader = manifests[current]
current = 2
print(reader, manifests[current])
```

```text
('a1', 'b1') ('a2', 'b1')
```

## Common Interview Questions

- How does immutability simplify concurrency control in a distributed storage system?
- Explain the difference between copy-on-write and merge-on-read update strategies.
- What is time travel in the context of data lake table formats, and how is it implemented?
- How does garbage collection work for immutable versioned files, and what happens if you skip it?
- How do Delta Lake and Apache Iceberg achieve ACID transactions over object storage?

## Real-World Examples

- **Delta Lake (Databricks)**: Uses a transaction log (`_delta_log/`) that records every file-level change as a JSON entry, with periodic Parquet checkpoint files for fast log replay. Supports time travel, ACID transactions, and schema enforcement over Parquet files on S3/ADLS/GCS.
- **Apache Iceberg (Netflix, Apple)**: Uses a manifest-based approach with a metadata tree (metadata file -> manifest list -> manifest files -> data files). Supports hidden partitioning, partition evolution, and row-level deletes via positional and equality delete files.
- **Git**: While not a data lake format, Git is the most familiar example of immutable versioned storage. Commits are immutable snapshots of the file tree, the commit log is an append-only chain, and branches are just pointers to commits. Old versions are retained until garbage collected.

## Review questions

**1. Can the collector remove a1 immediately?**

No. A pinned reader or retained snapshot may still reference it.

**2. Why publish the manifest last?**

Readers following it must be able to fetch every named part as soon as it becomes visible.

## Useful Links

- [Delta Lake Documentation -- Time Travel and Versioning](https://docs.delta.io/latest/delta-batch.html#query-an-older-snapshot-of-a-table-time-travel)
- [Apache Iceberg Table Spec -- Snapshots and Manifests](https://iceberg.apache.org/spec/)
- [Apache Hudi -- Timeline and Versioning](https://hudi.apache.org/docs/concepts/)
- [Lakehouse: A New Generation of Open Platforms (CIDR 2021)](http://cidrdb.org/cidr2021/papers/cidr2021_paper17.pdf)
- [Immutability Changes Everything -- Pat Helland (ACM Queue)](https://queue.acm.org/detail.cfm?id=2884038)
