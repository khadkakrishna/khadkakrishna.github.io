# Memtable, WAL, and SSTable

> **TLDR:** The memtable, write-ahead log (WAL), and sorted string table (SSTable) are the three core components of an LSM-tree -- the WAL ensures durability, the memtable provides fast sorted in-memory access, and SSTables store data permanently on disk.

## Description

- The memtable, write-ahead log (WAL), and sorted string table (SSTable) are the three fundamental data structures that work together to form an LSM-tree storage engine.
- Understanding how they interact is essential for grasping how systems like RocksDB, LevelDB, Cassandra, and HBase operate under the hood.
- The write-ahead log (WAL) is the durability backbone. Before any write is applied to the memtable, it is first appended to the WAL -- a sequential file on disk.
- This guarantees that if the process crashes after acknowledging a write but before the memtable is flushed to an SSTable, the write can be recovered by replaying the WAL on restart. Each WAL entry typically contains a sequence number, the operation type, the key, the value, and a checksum for corruption detection.
- The memtable is the in-memory write buffer, typically implemented as a skip list or red-black tree, providing O(log n) inserts and lookups while maintaining sorted order.
- Because the memtable is sorted, it supports both point lookups and range scans over recently written data. When it reaches a configurable size threshold (typically 64-256 MB), it is frozen and a new active memtable and WAL file are created for subsequent writes.
- The SSTable (Sorted String Table) is the on-disk storage format. When a frozen memtable is flushed to disk, it is written as an immutable file containing key-value pairs sorted by key.
- The SSTable is organized internally into data blocks, an index block, optional metadata blocks (bloom filters, compression dictionaries), and a footer that points to the index and metadata. Because the memtable was already sorted, the flush operation is a simple sequential write.
- The lifecycle is a continuous cycle: writes go to the WAL and memtable, the memtable fills and is flushed to an SSTable, and the WAL file is deleted once its corresponding SSTable is durable.
- Multiple SSTables accumulate over time and are organized into levels, with background compaction merging them to maintain sorted order and reclaim space. This cycle is the heartbeat of every LSM-tree engine.

## Types / Categories

- **WAL variants**: Single WAL per memtable (LevelDB/RocksDB default), shared WAL across column families, or WAL-less modes where durability is provided by replication instead (e.g., MyRocks with binlog).
- **Memtable implementations**: Skip list (default in RocksDB -- concurrent, sorted), hash skip list (optimized for prefix lookups), hash linked list, or vector memtable (for bulk loading).
- **SSTable formats**: LevelDB/RocksDB table format (data blocks, index block, filter block, footer), Cassandra SSTable (with partition index, summary, and bloom filter), HBase HFile format.
- **Block-based SSTables**: Data is divided into fixed-size compressed blocks, each independently addressable. This is the standard approach in RocksDB and LevelDB.
- **Plain table format**: A flat, uncompressed SSTable format optimized for very fast point lookups on in-memory datasets, trading away compression and range scan efficiency.

## Key Concepts

- **Write-ahead log (WAL)**: Every write is first appended to a sequential log file on disk. If the process crashes, the WAL is replayed on restart to recover the memtable state. The WAL provides durability at minimal performance cost because writes are sequential. Each entry includes a checksum to detect corruption from incomplete writes.

- **Memtable**: An in-memory sorted data structure (typically a skip list or red-black tree) that accumulates recent writes and supports fast point lookups and ordered iteration. The memtable is the fastest read path -- any key written recently will be found here without touching disk. Multiple concurrent readers can access the memtable safely through lock-free or fine-grained locking designs.

- **SSTable (Sorted String Table)**: An immutable on-disk file containing key-value pairs sorted by key, with an index block and optional bloom filter for efficient lookups. Because SSTables are immutable, they can be read by multiple threads without synchronization and are simple to reason about for caching and replication.

- **Flush process**: When the memtable reaches a size threshold, it is frozen (becomes an immutable memtable), a new active memtable and WAL are created, and the frozen memtable is written to disk as an SSTable. The flush is a sequential write of already-sorted data, making it fast and efficient.

- **SSTable structure**: Typically contains data blocks (sorted key-value pairs in fixed-size compressed blocks), an index block mapping key ranges to data block offsets, optional metadata blocks (bloom filters, compression dictionaries, properties), and a footer with pointers to the index and metadata.

- **WAL lifecycle**: Once the corresponding memtable has been successfully flushed to a durable SSTable, the WAL file can be safely deleted or recycled. This ensures WAL files do not accumulate indefinitely. If multiple memtables are in flight (one being flushed, one active), their WAL files are deleted in order.

## Diagram

The lifecycle shows a write landing in the WAL and memtable, the memtable flushing to an SSTable, and the WAL being deleted once the SSTable is durable.

```mermaid
stateDiagram-v2
    [*] --> Active: new memtable + new WAL
    Active --> Active: put appends to WAL then inserts into memtable
    Active --> Frozen: size threshold reached
    Frozen --> Flushing: background flush thread
    Flushing --> Durable: SSTable written and fsynced
    Durable --> [*]: WAL file deleted
    Active --> Recovering: crash
    Recovering --> Active: replay WAL into new memtable
```

## Sample Code

This engine appends to a checksummed WAL, buffers in a sorted memtable, flushes to an SSTable with an index and footer, and replays the WAL after a crash.

```python
import json, os, zlib
from bisect import insort

class MiniLSM:
    def __init__(self, d, memtable_limit=3):
        os.makedirs(d, exist_ok=True)
        self.d, self.limit, self.mem, self.sst_count = d, memtable_limit, {}, 0
        self.wal_path = os.path.join(d, "wal.log")
        self._replay()
        self.wal = open(self.wal_path, "ab")

    def _replay(self):
        if not os.path.exists(self.wal_path):
            return
        for line in open(self.wal_path, "rb"):
            crc, _, payload = line.rstrip(b"\n").partition(b" ")
            if int(crc) != zlib.crc32(payload):
                break                     # torn trailing write: stop replay
            k, v = json.loads(payload)
            self.mem[k] = v

    def put(self, k, v):
        payload = json.dumps([k, v]).encode()
        self.wal.write(b"%d %s\n" % (zlib.crc32(payload), payload))
        self.wal.flush(); os.fsync(self.wal.fileno())   # durable before ack
        self.mem[k] = v
        if len(self.mem) >= self.limit:
            self._flush()

    def _flush(self):
        keys = []
        for k in self.mem:
            insort(keys, k)               # memtable iterates in sorted order
        path = os.path.join(self.d, f"{self.sst_count:04d}.sst")
        with open(path, "w") as f:
            index = {}
            for k in keys:
                index[k] = f.tell()       # offset index for this block of data
                f.write(json.dumps([k, self.mem[k]]) + "\n")
            f.write("#INDEX " + json.dumps(index) + "\n")  # footer
        self.sst_count += 1
        self.mem = {}
        self.wal.close(); open(self.wal_path, "wb").close()  # SSTable durable: drop WAL
        self.wal = open(self.wal_path, "ab")

db = MiniLSM("/tmp/minilsm")
for i in range(5):
    db.put(f"key{i}", i)
```

## Restart across a flush boundary

A durable manifest confirms the sorted table covers log sequence 12. Replay only later complete records into memory. Removing the old log before publishing the manifest could strand acknowledged writes.

```python
table = {"a": 2}
flushed = 12
wal = [(12, "a", 2), (13, "a", 4), (14, "b", 5)]
memory = {k: v for seq, k, v in wal if seq > flushed}
print({**table, **memory})
```

```text
{'a': 4, 'b': 5}
```

## Common Interview Questions

- Walk through a write operation end-to-end: what happens at the WAL, memtable, and SSTable levels?
- Why is the WAL necessary if the memtable already holds the data?
- What happens during a flush, and what triggers it?
- Describe the internal structure of an SSTable file.
- How does crash recovery work using the WAL and SSTables?

## Real-World Examples

- **RocksDB**: Uses a skip list memtable (configurable), per-column-family WAL, and a block-based SSTable format with data blocks, index blocks, filter blocks, and a footer. RocksDB supports pipelining flushes and compaction for maximum throughput.
- **Apache Cassandra**: Each node maintains a commit log (WAL), memtable (implemented as a ConcurrentSkipListMap), and SSTables with an SSTable format that includes a partition index, summary index, bloom filter, compression info, and statistics.
- **Google Bigtable**: The original system that popularized the memtable/SSTable architecture. Bigtable's tablets each have an in-memory memtable backed by a GFS-based commit log, with SSTables stored in GFS/Colossus.

## Review questions

**1. Why does a resolve to four?**

The in-memory version is newer than the table snapshot.

**2. What if the process dies before publication?**

Recover from the previous manifest and retained log. An unreferenced output file alone proves no committed flush.

## Useful Links

- [LevelDB SSTable Format -- Google](https://github.com/google/leveldb/blob/main/doc/table_format.md)
- [RocksDB WAL Documentation](https://github.com/facebook/rocksdb/wiki/Write-Ahead-Log)
- [Designing Data-Intensive Applications -- SSTables and LSM-Trees (Martin Kleppmann)](https://dataintensive.net/)
- [Write-Ahead Logging -- Wikipedia](https://en.wikipedia.org/wiki/Write-ahead_logging)
- [Database Internals -- LSM-Tree Components (Alex Petrov)](https://www.databass.dev/)
