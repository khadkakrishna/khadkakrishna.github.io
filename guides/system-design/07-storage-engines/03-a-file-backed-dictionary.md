# A File-Backed Dictionary

> **TLDR:** A file-backed dictionary is the simplest persistent key-value store -- an append-only log on disk with an in-memory hash map for O(1) lookups -- and it is the foundational building block for understanding engines like Bitcask and LSM-trees.

## Description

- A file-backed dictionary is the most basic form of a persistent key-value store: every write appends a key-value record to the end of a file on disk, and an in-memory hash map stores each key mapped to the byte offset of its most recent value.
- This design is deceptively simple, yet it demonstrates nearly all the foundational concepts of storage engine design -- sequential writes, offset-based indexing, compaction, crash recovery, and tombstone-based deletion.
- On the write path, when a client issues a PUT(key, value), the engine appends a record containing the key, value, and some metadata (timestamps, CRC) to the end of the active data file, then updates the in-memory hash map to point that key to the byte offset where the record was just written.
- Because all writes are appends, they are always sequential, which maximizes disk throughput. There are no page splits, no balancing operations, and no random seeks on the write path.
- On the read path, when a client issues a GET(key), the engine looks up the key in the in-memory hash map to find the byte offset, then seeks to that position in the data file and reads the record.
- Every read requires exactly one disk seek (assuming the hash map is in memory), providing predictable, low-latency access. Deletes are handled by appending a special "tombstone" marker for the key.
- Over time, the data file accumulates stale entries -- old values that have been overwritten and tombstones for deleted keys. Without cleanup, the file grows without bound.
- Compaction (also called merging) solves this: a background process reads through the data file, keeps only the latest value for each key, and writes a new, compacted file. The hash map is updated to reflect the new offsets.
- The main limitation is that all keys must fit in memory, since the hash map is entirely in-memory. Range queries are also inefficient because the hash map has no ordering.
- These limitations are what motivate the progression to sorted structures like SSTables and LSM-trees.
- Nevertheless, the file-backed dictionary is a real production pattern -- Bitcask, used in Riak, is essentially this design with added features like hint files and segment rotation.

## When to Use / When to Avoid

- **Use when** your key space fits comfortably in memory and your workload is dominated by point lookups and writes.
- **Use when** you need predictable, low-latency reads (single disk seek) and maximum write throughput (sequential appends).
- **Use when** simplicity and ease of implementation are priorities over feature richness.
- **Avoid when** your dataset has more keys than can fit in RAM -- the in-memory hash map is the binding constraint.
- **Avoid when** you need efficient range queries or sorted iteration, since hash maps do not preserve key ordering.
- **Avoid when** you need to support very large values or complex query patterns that go beyond simple GET/PUT.

## Key Concepts

- **Append-only log**: Every write appends a key-value record to the end of a file, turning random writes into sequential ones for maximum disk throughput. This is the simplest possible write path and forms the basis for more complex log-structured storage engines.

- **In-memory hash index**: A hash map in RAM stores each key mapped to the byte offset of its most recent value in the log file, enabling O(1) lookups. The hash map must be rebuilt on startup by scanning the log, or restored from a snapshot.

- **Compaction and merging**: Over time the log accumulates obsolete entries. A background process creates a new compacted file retaining only the latest value per key. Multiple segment files can be merged simultaneously, and the hash map is updated atomically to point to the new file.

- **Crash recovery**: On restart, the hash index must be rebuilt by scanning the entire log from beginning to end, replaying each entry to reconstruct the latest offset for every key. This can be slow for large logs, which is why production systems like Bitcask write periodic "hint files" -- compact index snapshots that speed up recovery.

- **Deletion via tombstones**: Deletes append a special tombstone marker rather than removing data in place. The compaction process uses these tombstones to identify keys that should be excluded from the merged output. After compaction, the tombstone itself can be discarded.

- **Limitations**: All keys must fit in memory, range queries are not efficient since hash maps have no ordering, and the hash index does not support ordered iteration. These limitations are what drive the evolution toward sorted data structures.

## Diagram

Every PUT appends to the log and updates the in-memory offset map, while every GET does one hash lookup and one seek.

```mermaid
sequenceDiagram
    participant C as Client
    participant H as Hash map in RAM
    participant F as Log file on disk
    C->>F: PUT k1=v1 (append record)
    F-->>H: offset 0
    C->>F: PUT k1=v2 (append record)
    F-->>H: offset 24, k1 now points here
    C->>H: GET k1
    H-->>C: offset 24
    C->>F: seek(24) and read
    F-->>C: v2
    C->>F: DELETE k1 (append tombstone)
    Note over H,F: Compaction later drops stale v1, v2 and the tombstone
```

## Sample Code

This is a minimal runnable file-backed dictionary with an append-only log, an in-memory index, tombstones, and compaction.

```python
import os

class FileDict:
    TOMBSTONE = "__tombstone__"

    def __init__(self, path):
        self.path, self.index = path, {}
        open(path, "ab").close()
        self._rebuild_index()

    def _rebuild_index(self):
        # Crash recovery: replay the log, last write wins.
        with open(self.path, "rb") as f:
            offset = 0
            for line in f:
                key, _, val = line.decode().rstrip("\n").partition(",")
                if val == self.TOMBSTONE:
                    self.index.pop(key, None)
                else:
                    self.index[key] = offset
                offset += len(line)

    def put(self, key, value):
        with open(self.path, "ab") as f:
            offset = f.tell()  # append mode: position is end of file
            f.write(f"{key},{value}\n".encode())
        self.index[key] = offset

    def get(self, key):
        if key not in self.index:
            return None
        with open(self.path, "rb") as f:
            f.seek(self.index[key])  # one seek per read
            return f.readline().decode().rstrip("\n").partition(",")[2]

    def delete(self, key):
        self.put(key, self.TOMBSTONE)
        self.index.pop(key, None)

    def compact(self):
        live = {k: self.get(k) for k in self.index}
        os.remove(self.path)
        self.index = {}
        for k, v in live.items():
            self.put(k, v)

db = FileDict("/tmp/filedict.log")
db.put("a", "1"); db.put("a", "2"); db.put("b", "9"); db.delete("b")
print(db.get("a"), db.get("b"))  # 2 None
db.compact()
```

## Recover a dictionary from a partial tail

A newline terminates each complete record in this toy format. A crash truncates the final append. Rebuild from complete records while retaining the last known value for each key.

```python
data = b"a=1\nb=2\na=3\na="
state = {}
for record in data.split(b"\n")[:-1]:
    key, value = record.split(b"=", 1)
    state[key] = value
print(state)
```

```text
{b'a': b'3', b'b': b'2'}
```

## Common Interview Questions

- How does an append-only log handle updates to existing keys?
- Why must all keys fit in memory in this design, and what happens if they do not?
- Explain the compaction process and why it is necessary.
- How does crash recovery work, and what are hint files?
- What are the limitations of a hash-indexed storage engine compared to a B-tree or LSM-tree?

## Real-World Examples

- **Bitcask (Riak)**: The storage backend for Riak KV is essentially a production-grade file-backed dictionary with segment rotation, hint files for fast crash recovery, and background merge processes. It was designed for workloads where keys fit in memory and low-latency access is paramount.
- **Redis AOF (Append-Only File)**: Redis uses an append-only file for persistence, where every write command is appended to a log. Redis periodically rewrites the AOF to compact it, following the same compaction principle as a file-backed dictionary.
- **Kafka Log Segments**: While not a key-value store, Kafka's log segments follow the same append-only pattern with offset-based indexing, demonstrating how the file-backed dictionary concept generalizes to event streaming.

## Review questions

**1. Why ignore the last fragment?**

It lacks the commit delimiter. Treating it as an empty value would overwrite a valid record.

**2. What if values contain newlines?**

Use explicit lengths or an escaping scheme. Add integrity checks for damaged complete records.

## Useful Links

- [Designing Data-Intensive Applications -- Hash Indexes (Martin Kleppmann)](https://dataintensive.net/)
- [Bitcask: A Log-Structured Hash Table for Fast Key/Value Data (Basho)](https://riak.com/assets/bitcask-intro.pdf)
- [Log-Structured File Systems -- Wikipedia](https://en.wikipedia.org/wiki/Log-structured_file_system)
- [Build Your Own Database From Scratch (James Smith)](https://build-your-own.org/database/)
- [Let's Build a Simple Database (cstack)](https://cstack.github.io/db_tutorial/)
