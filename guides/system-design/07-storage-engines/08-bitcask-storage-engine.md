# Bitcask Storage Engine

> **TLDR:** Bitcask is a log-structured storage engine that combines an append-only on-disk log with an in-memory hash table (the "keydir") for every key, delivering single-seek reads and sequential-append writes with predictable low latency.

## Description

- Bitcask is a log-structured storage engine originally developed by Basho Technologies for the Riak distributed database.
- Its design is remarkably simple: all writes append a record to an on-disk log file, and an in-memory hash table called the "keydir" maps every key to the file ID, byte offset, and value size of its most recent entry.
- Every read requires exactly one disk seek (look up the offset in the keydir, seek to it, read the value), and every write is a single sequential append.
- The simplicity of Bitcask is its greatest strength. There are no B-tree page splits, no multi-level compaction hierarchies, no complex concurrency control mechanisms.
- The write path is: append a record (CRC, timestamp, key size, value size, key, value) to the active data file, then update the keydir hash entry. The read path is: look up the key in the keydir, open the file, seek to the offset, and read the value. Both operations are O(1) and touch disk exactly once.
- Bitcask manages multiple data files through a rotation mechanism. When the active data file reaches a size threshold, it is closed (becomes immutable), and a new active data file is created.
- Old data files are never modified -- they are only read. This immutability simplifies the system considerably: there are no locking concerns for old files, and they can be safely backed up or replicated while in use.
- Over time, old data files accumulate stale entries (superseded values and tombstones). A background merge process reads through old data files, keeps only the latest value for each key, and writes them into new merged files.
- Alongside the merged data files, Bitcask writes "hint files" -- compact index files containing just the key, file ID, offset, and value size for each entry. On startup, the keydir can be rebuilt quickly from hint files rather than scanning all data files, dramatically reducing recovery time.
- The fundamental limitation of Bitcask is that all keys must fit in memory. The keydir stores an entry for every key in the dataset, so the total key space is bounded by available RAM.
- For workloads where the key count is manageable (millions to low billions of short keys), Bitcask provides unbeatable simplicity and performance predictability.

## When to Use / When to Avoid

- **Use when** your key space fits in memory and you need predictable, low-latency reads and writes.
- **Use when** your workload is dominated by point lookups (GET by key) rather than range queries or scans.
- **Use when** you want the simplest possible storage engine with minimal operational surprises.
- **Use when** you need high write throughput with guaranteed sequential I/O patterns.
- **Avoid when** your dataset has more unique keys than can fit in RAM -- the keydir is the binding constraint.
- **Avoid when** you need range queries, sorted iteration, or prefix scans -- the hash-based keydir does not support ordering.
- **Avoid when** you need to store very large values where the single-seek read assumption breaks down.

## Key Concepts

- **Keydir (in-memory hash index)**: A hash table in RAM maps each key to the file ID, byte offset, and value size of its most recent entry, enabling single-seek reads. The keydir is the entire index for the engine -- there are no on-disk index structures to maintain.

- **Append-only data files**: Writes append a record (CRC, timestamp, key size, value size, key, value) to the active data file. Old files are immutable. The record format is a simple custom binary format with fixed-size headers and variable-length key/value payloads.

- **Merge and compaction**: A background merge process combines older data files, discarding obsolete entries, and produces new merged files alongside hint files. Merging can be triggered by file count, total size, or a scheduled interval. The keydir is updated atomically to reflect the new file locations.

- **Hint files**: Compact index files written during compaction that store key-to-offset mappings (key, file ID, offset, value size, timestamp). On startup, the keydir is reconstructed from hint files rather than scanning all data files, reducing recovery time from minutes to seconds.

- **Predictable latency**: Every read requires exactly one disk seek (given a warm keydir), and every write is a single sequential append, yielding consistent response times. There are no background operations that unpredictably spike latency -- even merging is designed to have minimal impact on foreground operations.

- **Memory constraint**: All keys must fit in RAM since the keydir is entirely in-memory. For example, with 100-byte keys and 64 bytes of keydir overhead per entry, one billion keys would require roughly 164 GB of RAM. This limits Bitcask to datasets where the key space is bounded.

## Diagram

The keydir maps each key to a file ID, offset, and size, so a read is one lookup plus one seek, and a write is one append plus one keydir update.

```mermaid
flowchart TD
    subgraph RAM["Memory"]
        KD["Keydir: key to file_id, offset, size, timestamp"]
    end
    subgraph DISK["Disk"]
        Act["Active file (append only)"]
        O1["Older file 1 (immutable)"]
        O2["Older file 2 (immutable)"]
        Hint["Hint files (key, file, offset)"]
    end
    Put["PUT"] --> Act
    Put --> KD
    Get["GET"] --> KD
    KD -->|"one seek"| Act
    KD -->|"one seek"| O1
    O1 --> Merge["Merge: keep latest values"]
    O2 --> Merge
    Merge --> Hint
    Hint -->|"fast startup"| KD
```

## Sample Code

This Bitcask-style engine keeps a keydir, writes CRC-protected records, rotates files, and rebuilds the keydir from the files on startup.

```python
import os, struct, time, zlib

HDR = struct.Struct("<IdII")  # crc, timestamp, key_size, value_size

class Bitcask:
    def __init__(self, directory, max_file_size=1024):
        os.makedirs(directory, exist_ok=True)
        self.dir, self.max = directory, max_file_size
        self.keydir = {}      # key -> (file_id, value_offset, value_size)
        self.file_id = 0
        self._recover()
        self.active = open(self._path(self.file_id), "ab")

    def _path(self, fid):
        return os.path.join(self.dir, f"{fid:05d}.data")

    def put(self, key: bytes, value: bytes):
        if self.active.tell() >= self.max:     # rotate: old file becomes immutable
            self.active.close()
            self.file_id += 1
            self.active = open(self._path(self.file_id), "ab")
        body = struct.pack("<dII", time.time(), len(key), len(value)) + key + value
        pos = self.active.tell()
        self.active.write(struct.pack("<I", zlib.crc32(body)) + body)
        self.active.flush()
        self.keydir[key] = (self.file_id, pos + HDR.size + len(key), len(value))

    def get(self, key: bytes):
        fid, off, size = self.keydir[key]
        with open(self._path(fid), "rb") as f:
            f.seek(off)                         # the single disk seek
            return f.read(size)

    def _recover(self):
        for name in sorted(os.listdir(self.dir)):
            fid = int(name.split(".")[0])
            self.file_id = max(self.file_id, fid)
            with open(self._path(fid), "rb") as f:
                pos = 0
                while len(h := f.read(HDR.size)) == HDR.size:
                    _, _, ks, vs = HDR.unpack(h)
                    key = f.read(ks)
                    f.seek(vs, 1)
                    self.keydir[key] = (fid, pos + HDR.size + ks, vs)
                    pos += HDR.size + ks + vs

db = Bitcask("/tmp/bitcask-demo")
db.put(b"k", b"v1"); db.put(b"k", b"v2")
print(db.get(b"k"))  # b'v2'
```

## Rebuild the key directory

A Bitcask-style index keeps file number and byte offset for the newest value. During a chronological rebuild a tombstone removes the in-memory location. Replaying segments out of order could revive deleted data.

```python
directory = {}
records = [(1, 0, "a", 8), (1, 8, "b", 6), (2, 0, "a", None)]
for file, pos, key, size in records:
    if size is None:
        directory.pop(key, None)
    else:
        directory[key] = (file, pos, size)
print(directory)
```

```text
{'b': (1, 8, 6)}
```

## Common Interview Questions

- How does Bitcask achieve O(1) read latency for point lookups?
- What happens when a Bitcask instance crashes and restarts? How is the keydir rebuilt?
- Explain the merge/compaction process and the role of hint files.
- What are the main limitations of Bitcask compared to an LSM-tree or B-tree engine?
- How would you estimate the memory requirements for a Bitcask deployment with N keys?

## Real-World Examples

- **Riak KV (Basho)**: Bitcask was the default storage backend for Riak KV, a distributed key-value database. Riak's use of Bitcask demonstrated the pattern's effectiveness for operational workloads with bounded key spaces, like user session storage and configuration management.
- **Riak TS**: The time-series variant of Riak also used Bitcask for certain workloads, leveraging its predictable latency for time-series data with known key structures.
- **Teaching and prototypes**: Bitcask is widely used as a teaching example in database courses and textbooks (including Designing Data-Intensive Applications) because its simplicity makes the core concepts of log-structured storage accessible without the complexity of LSM-trees.

## Review questions

**1. Why retain a deletion record on disk?**

Older segments may still contain the value during a later rebuild.

**2. What limits the number of keys?**

The in-memory directory grows with distinct live keys, including their metadata, even when values remain on disk.

## Useful Links

- [Bitcask: A Log-Structured Hash Table for Fast Key/Value Data (Basho whitepaper)](https://riak.com/assets/bitcask-intro.pdf)
- [Designing Data-Intensive Applications -- Hash Indexes (Martin Kleppmann)](https://dataintensive.net/)
- [Riak KV Bitcask Backend Documentation](https://docs.riak.com/riak/kv/latest/setup/planning/backend/bitcask/index.html)
- [Bitcask -- Wikipedia](https://en.wikipedia.org/wiki/Bitcask)
- [Database Internals (Alex Petrov, O'Reilly)](https://www.databass.dev/)
