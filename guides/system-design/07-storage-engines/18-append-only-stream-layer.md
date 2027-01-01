# Append-Only Stream Layer

> **TLDR:** An append-only stream layer is a distributed storage abstraction providing a durable, ordered, append-only log of data blocks -- it serves as the write-optimized foundation in systems like Windows Azure Storage and HDFS, decoupling sequential writes from random reads.

## Description

- An append-only stream layer is a distributed storage abstraction that provides a durable, ordered, append-only log of data blocks. It is the lowest-level persistence primitive in layered storage architectures.
- Its only job is to accept appends reliably and make the data durable and readable. Higher layers (partition layers, table layers, metadata services) build indexing, caching, and transactional semantics on top of this foundation.
- The core abstraction is the stream -- a sequence of extents, where each extent is a sequence of blocks. Data is appended to the current (open) extent of a stream.
- When an extent reaches a size threshold (e.g., 1 GB), it is sealed (made permanently immutable) and a new extent is opened. Immutable extents can be safely replicated asynchronously, erasure coded, cached aggressively, and garbage collected when no longer referenced.
- Durability is achieved through synchronous distributed replication. When data is appended to a stream, the append is replicated to multiple storage nodes (typically three) across independent fault domains before being acknowledged.
- Some systems use chain replication (the primary forwards to secondaries in order) for simplicity and strong consistency, while others use parallel writes with a quorum acknowledgment.
- The stream layer deliberately provides minimal semantics -- just append and read. There is no key-value lookup, no indexing, no querying. This separation of concerns allows the stream layer to be optimized purely for sequential write throughput and durability.
- For example, Windows Azure Storage builds a partition layer (providing key-value, table, and queue semantics) on top of the stream layer, and each layer can be scaled and tuned independently.
- The append-only nature also simplifies crash recovery. Since data is never modified in place, there is no risk of partial overwrites or torn pages.
- If a crash occurs during an append, the incomplete append is simply truncated (or detected via checksums), and the stream continues from the last complete block.

## Types / Categories

- **Extent-based stream (Azure Storage)**: Streams are composed of extents (large immutable blobs). The stream layer manages extent allocation, replication, and sealing. Higher layers reference data by (extent ID, offset, length).
- **Block-based (HDFS)**: Files are divided into large blocks (128 MB default) replicated across DataNodes. The NameNode tracks block-to-node mappings. Appends are supported within the last block; once written, blocks are immutable.
- **Segment-based log (Apache BookKeeper)**: Streams (ledgers) are composed of segments (ledger fragments) distributed across bookies. Designed for low-latency append operations and used by Apache Pulsar for message storage.
- **WAL-based (distributed log)**: Systems like DistributedLog and Apache Kafka provide append-only log semantics with partition-level ordering. Kafka's log segments are append-only and become immutable after rotation.

## Key Concepts

- **Append-only semantics**: Data can only be appended to the end of a stream (extent). Existing data is never modified in place, simplifying replication, caching, and crash recovery. This is the fundamental invariant that enables the simplicity and reliability of the stream layer.

- **Extents and blocks**: A stream is a sequence of extents, each containing a series of blocks. Extents are sealed (made immutable) once they reach a size threshold or on failure. This two-level hierarchy (stream -> extent -> block) provides flexibility in managing replication and garbage collection.

- **Distributed replication**: Each extent is replicated across multiple storage nodes (typically 3 replicas across fault domains). Appends are acknowledged only after all replicas confirm the write, ensuring durability. The replication factor and acknowledgment policy determine the durability guarantee.

- **Chain replication**: Some systems use chain replication, where writes flow through a primary to secondaries in order. The primary sends to the first secondary, which sends to the second secondary, and the last node in the chain sends the acknowledgment. This provides strong consistency with good throughput and simplifies failure detection.

- **Sealing and garbage collection**: Once an extent is sealed, it becomes immutable and eligible for erasure coding (to reduce storage overhead from 3x to approximately 1.5x) or garbage collection when no longer referenced. Sealing is a transition from the "hot" append path to the "cold" archive path.

- **Use in layered architectures**: The stream layer provides a low-level persistence primitive. Higher layers (partition layer, table layer, metadata layer) build indexing, caching, and transaction semantics on top. This separation of concerns allows each layer to be optimized and scaled independently.

## Diagram

A stream is a list of extents, where only the last extent accepts appends, which are replicated down a chain of nodes before the client is acknowledged.

```mermaid
flowchart LR
    C["Client append"] --> SM["Stream manager"]
    SM -->|"active extent E3"| Head["Replica 1 (head)"]
    Head --> Mid["Replica 2"]
    Mid --> Tail["Replica 3 (tail)"]
    Tail -->|"ack"| C
    subgraph STREAM["Stream: ordered extents"]
        E1["Extent E1 (sealed)"] --> E2["Extent E2 (sealed)"] --> E3["Extent E3 (active)"]
    end
    E3 -->|"full: seal and create E4"| E4["Extent E4 (new active)"]
    E1 -. "retention: garbage collect" .-> GC["Deleted"]
```

## Sample Code

This interface sketch and in-memory simulation show extents that seal at a size limit and a stream that only supports append and read.

```go
package stream

import "errors"

var ErrSealed = errors.New("extent is sealed")

type Extent struct {
	ID     int
	Blocks [][]byte
	Size   int
	Sealed bool
}

// Stream is an ordered list of extents; only the last one is writable.
type Stream struct {
	Extents   []*Extent
	MaxExtent int // seal threshold in bytes
}

func NewStream(maxExtent int) *Stream {
	return &Stream{Extents: []*Extent{{ID: 0}}, MaxExtent: maxExtent}
}

// Append returns (extentID, blockIndex) as the address of the new block.
func (s *Stream) Append(block []byte) (int, int) {
	active := s.Extents[len(s.Extents)-1]
	if active.Size+len(block) > s.MaxExtent && active.Size > 0 {
		active.Sealed = true // sealed extents are immutable and can be erasure coded
		active = &Extent{ID: active.ID + 1}
		s.Extents = append(s.Extents, active)
	}
	active.Blocks = append(active.Blocks, block) // in production: chain-replicate first
	active.Size += len(block)
	return active.ID, len(active.Blocks) - 1
}

// Read is random access by (extent, block), which is why the layer pairs with an index.
func (s *Stream) Read(extentID, idx int) ([]byte, error) {
	if extentID >= len(s.Extents) || idx >= len(s.Extents[extentID].Blocks) {
		return nil, errors.New("not found")
	}
	return s.Extents[extentID].Blocks[idx], nil
}

// Truncate drops whole sealed extents from the head (garbage collection).
func (s *Stream) Truncate(beforeExtent int) {
	for len(s.Extents) > 1 && s.Extents[0].ID < beforeExtent && s.Extents[0].Sealed {
		s.Extents = s.Extents[1:]
	}
}
```

## Roll segments without splitting records

Append each complete record to the active segment until the next record would exceed ten bytes. Seal the segment and begin a new one. Offsets are local to each segment.

```python
segment, pos = 0, 0
for size in [6, 4, 1, 8]:
    assert 0 < size <= 10
    if pos + size > 10:
        segment, pos = segment + 1, 0
    print(segment, pos)
    pos += size
```

```text
0 0
0 6
1 0
1 1
```

## Common Interview Questions

- What is an append-only stream layer, and why is it useful as a foundation for storage systems?
- How does the stream layer achieve durability through replication?
- Explain the concept of sealing an extent and why it matters.
- How does chain replication work, and what are its advantages and disadvantages?
- How does the Windows Azure Storage architecture use the stream layer?

## Real-World Examples

- **Windows Azure Storage (WAS)**: The stream layer is the foundation of Azure's storage architecture. It provides append-only storage of extents replicated across three fault domains. The partition layer builds on top of it to provide table, blob, and queue storage semantics. The WAS paper (SOSP 2011) is the definitive reference for this architecture.
- **Apache BookKeeper / Apache Pulsar**: BookKeeper provides a distributed log service (append-only ledgers) used by Pulsar for message storage. Each ledger is composed of entries distributed across bookies (storage nodes). BookKeeper's append-only design enables strong ordering guarantees and fast recovery.
- **HDFS (Hadoop Distributed File System)**: While not strictly a stream layer, HDFS's block-based architecture follows similar principles. Files are split into 128 MB blocks replicated across DataNodes. Blocks are written once and become immutable, with the NameNode tracking block locations.

## Review questions

**1. Why does the four-byte record stay?**

Its final byte still fits. Rolling on equality wastes the remaining space.

**2. How can a reader locate a record after a roll?**

Store segment identity, offset and length in an index that references immutable sealed segments.

## Useful Links

- [Windows Azure Storage: A Highly Available Cloud Storage Service (SOSP 2011)](https://sigops.org/s/conferences/sosp/2011/current/2011-Cascais/printable/11-calder.pdf)
- [Chain Replication for Supporting High Throughput and Availability (van Renesse & Schneider, OSDI 2004)](https://www.cs.cornell.edu/home/rvr/papers/OSDI04.pdf)
- [HDFS Architecture Guide -- Apache Hadoop](https://hadoop.apache.org/docs/stable/hadoop-project-dist/hadoop-hdfs/HdfsDesign.html)
- [The Log: What Every Software Engineer Should Know (Jay Kreps)](https://engineering.linkedin.com/distributed-systems/log-what-every-software-engineer-should-know-about-real-time-datas-unifying)
- [Apache BookKeeper -- A Distributed Log Service](https://bookkeeper.apache.org/docs/overview)
