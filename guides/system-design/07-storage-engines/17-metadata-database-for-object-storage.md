# Metadata Database for Object Storage

> **TLDR:** The metadata database is the most critical component of an object storage system -- it maps object keys to physical storage locations, handles millions of requests per second, and must provide strong consistency for reads after writes, making it often the hardest part to design and scale.

## Description

- In an object storage system, the metadata database maps object keys to their physical storage locations, tracks object versions, and stores system metadata such as ACLs, content types, checksums, and lifecycle state.
- While the data plane can be scaled relatively straightforwardly by adding disks and servers, the metadata layer must handle extremely high request rates, provide strong consistency, and scale to trillions of objects. Its design is often the hardest and most consequential part of building a reliable object storage system.
- Every object storage operation flows through the metadata layer. A PUT creates or updates a metadata entry with the object key, physical location(s), content checksum, timestamps, and user-defined metadata. A GET looks up the metadata to find data locations. A LIST scans the metadata for objects matching a prefix and delimiter. A DELETE marks the object as deleted and may schedule background garbage collection.
- The scalability requirements are staggering. At S3's scale, the metadata layer must index trillions of objects and handle millions of requests per second with low latency.
- This requires aggressive partitioning of the metadata across many servers. The partitioning scheme must support efficient prefix-based listing, which means the metadata must preserve lexicographic ordering within each partition -- pure hash partitioning would scatter adjacent keys across different partitions.
- Strong consistency is non-negotiable for the metadata layer. When a PUT is acknowledged, the subsequent GET must return the new data, and a LIST must include the new object.
- S3 achieved strong read-after-write consistency in December 2020 by introducing a new consistency subsystem that serializes metadata operations while maintaining high throughput.
- Object versioning dramatically increases the metadata volume and complexity. With versioning enabled, the metadata database must store an entry for every version of every object, plus delete markers for soft-deleted versions.
- The metadata must support efficient lookup of the latest version (the common case) as well as lookup by specific version ID. This can multiply the metadata volume by 10-100x for actively updated objects.

## Types / Categories

- **Distributed key-value store**: The metadata is stored in a distributed KV store (like DynamoDB or a custom Bigtable-like system) with the object key as the primary key. Supports high throughput and horizontal scaling. Used by S3 internally.
- **Relational database**: Metadata is stored in a relational database with tables for buckets, objects, versions, and ACLs. Provides SQL query flexibility but harder to scale to trillions of objects. Used by MinIO (with embedded KV) and some private cloud deployments.
- **Hierarchical metadata (partition + stream layers)**: Windows Azure Storage uses a two-layer approach: a partition layer for metadata and namespace management, built on top of a stream layer for durable storage. The partition layer handles object-to-extent mapping.
- **Log-structured metadata**: Metadata changes are written as a log, with periodic checkpointing. This provides high write throughput and simple replication. Used in some modern object storage designs.

## Key Concepts

- **Key-to-location mapping**: The metadata database maps each object key (bucket + key name) to the physical location(s) of its data chunks across the storage fleet. This mapping must be updated atomically with the data write to prevent dangling references or orphaned data.

- **Scalability requirements**: At S3's scale, the metadata layer must handle millions of requests per second and index trillions of objects, requiring aggressive partitioning and caching. The metadata layer is typically the scalability bottleneck, not the data plane.

- **Consistency guarantees**: Strong read-after-write consistency for object operations requires the metadata database to be the source of truth, with synchronous updates before acknowledging writes. This is what ensures that a GET after a PUT returns the new data, and a LIST after a PUT includes the new object.

- **Prefix-based listing**: Supporting efficient LIST operations with prefix and delimiter parameters requires the metadata to be organized in a way that supports range scans on the key space. This is why pure hash partitioning is insufficient -- the metadata must preserve lexicographic ordering within each partition.

- **Versioning and delete markers**: Object versioning stores metadata for every version of every object, with delete markers for soft deletes. This significantly increases the metadata volume and requires efficient indexing for both latest-version and version-specific lookups.

- **Separation of concerns**: The metadata database handles indexing, namespace management, and coordination while the data plane handles bulk storage and replication. This separation allows each layer to be optimized independently -- the metadata layer for low-latency lookups and the data plane for high-throughput streaming.

## Diagram

The metadata schema maps each bucket and key to versions, and each version to the physical chunks that hold its bytes.

```mermaid
erDiagram
    BUCKET ||--o{ OBJECT : contains
    OBJECT ||--o{ OBJECT_VERSION : has
    OBJECT_VERSION ||--o{ CHUNK : "stored as"
    CHUNK }o--|| STORAGE_NODE : "placed on"
    BUCKET {
        string bucket_id PK
        string owner
        bool versioning_enabled
    }
    OBJECT {
        string bucket_id FK
        string object_key PK
        string latest_version_id
    }
    OBJECT_VERSION {
        string version_id PK
        bool is_delete_marker
        bigint size_bytes
        string etag
    }
    CHUNK {
        string chunk_id PK
        int sequence
        string node_id FK
    }
```

## Sample Code

This DDL models an object metadata store with versioning, delete markers, and a prefix-listing query that relies on key ordering.

```sql
CREATE TABLE object_version (
    bucket_id        BIGINT      NOT NULL,
    object_key       TEXT        NOT NULL COLLATE "C",   -- byte order enables prefix scans
    version_id       UUID        NOT NULL,
    is_latest        BOOLEAN     NOT NULL DEFAULT TRUE,
    is_delete_marker BOOLEAN     NOT NULL DEFAULT FALSE,
    size_bytes       BIGINT      NOT NULL,
    etag             TEXT        NOT NULL,
    created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (bucket_id, object_key, version_id)
);

CREATE TABLE chunk_location (
    version_id UUID   NOT NULL,
    seq        INT    NOT NULL,
    node_id    TEXT   NOT NULL,
    offset_    BIGINT NOT NULL,
    length_    BIGINT NOT NULL,
    PRIMARY KEY (version_id, seq)
);

-- Fast "current version" lookups without scanning old versions.
CREATE UNIQUE INDEX one_latest ON object_version (bucket_id, object_key) WHERE is_latest;

-- PUT of a new version: flip latest atomically in one transaction.
BEGIN;
UPDATE object_version SET is_latest = FALSE
 WHERE bucket_id = 7 AND object_key = 'logs/2024/a.txt' AND is_latest;
INSERT INTO object_version (bucket_id, object_key, version_id, size_bytes, etag)
VALUES (7, 'logs/2024/a.txt', gen_random_uuid(), 2048, 'abc123');
COMMIT;

-- LIST with prefix and delimiter emulation (a range scan on the key index).
SELECT object_key FROM object_version
WHERE bucket_id = 7 AND is_latest AND NOT is_delete_marker
  AND object_key >= 'logs/2024/' AND object_key < 'logs/2024/~'
ORDER BY object_key LIMIT 1000;
```

## Guard a manifest pointer

Two writers upload immutable blobs based on generation four. Publish through a conditional metadata update. Only one writer can advance that generation. The losing blob remains unreferenced until cleanup.

```python
generation, pointer = 4, "old"
for expected, blob in [(4, "a"), (4, "b")]:
    if expected == generation:
        generation += 1
        pointer = blob
print(generation, pointer)
```

```text
5 a
```

## Common Interview Questions

- Why is the metadata layer typically the hardest part of building an object storage system?
- How would you partition the metadata for an object storage system that needs to support both key lookups and prefix-based listings?
- Explain how strong read-after-write consistency is achieved in the metadata layer.
- What challenges does object versioning introduce for the metadata database?
- How would you design the metadata layer for an S3-compatible object storage system?

## Real-World Examples

- **Amazon S3**: Uses a custom distributed metadata store that partitions by key prefix, provides strong read-after-write consistency (since December 2020), and scales to trillions of objects. The metadata layer was redesigned to add the consistency subsystem without sacrificing performance.
- **Windows Azure Storage (WAS)**: Uses a two-layer architecture with a Partition Layer and a Stream Layer. The Partition Layer manages the object namespace, maps objects to extents, and handles transactions. The Stream Layer provides durable, append-only storage of data. This separation allows each layer to be optimized independently.
- **MinIO**: An open-source S3-compatible object storage that uses an embedded metadata store based on an internal key-value engine. MinIO's metadata design is simpler than S3's but demonstrates the same principles: metadata is partitioned across nodes, and object lookups go through the metadata layer before touching data.

## Review questions

**1. Why upload first?**

Publishing a pointer before the bytes are durable exposes an unreadable version.

**2. Can the loser simply replace the pointer?**

It must reread and apply the intended conflict policy. A blind retry loses the winner’s change.

## Useful Links

- [Amazon S3 -- Strong Consistency Deep Dive (Werner Vogels)](https://www.allthingsdistributed.com/2021/04/s3-strong-consistency.html)
- [Windows Azure Storage (WAS) -- Stream and Partition Layers (SOSP 2011)](https://sigops.org/s/conferences/sosp/2011/current/2011-Cascais/printable/11-calder.pdf)
- [Facebook f4: Warm BLOB Storage System (OSDI 2014)](https://www.usenix.org/conference/osdi14/technical-sessions/presentation/muralidhar)
- [MinIO -- Architecture and Metadata Handling](https://min.io/docs/minio/linux/operations/concepts.html)
- [Bigtable: A Distributed Storage System for Structured Data (Chang et al.)](https://static.googleusercontent.com/media/research.google.com/en//archive/bigtable-osdi06.pdf)
