# An Object Store / S3

> **TLDR:** An object store exposes a flat bucket/key namespace over a simple HTTP API and is built from two very different tiers, a strongly consistent, range-partitioned metadata service and an erasure-coded, checksummed data tier, whose combination delivers extreme durability, read-after-write consistency and effectively unlimited scale.

## What an object store is (and is not)

Object storage holds immutable blobs (images, videos, backups, logs, data lake files, ML datasets) addressed by `bucket` + `key`. Amazon S3, launched in 2006, set the model that most others copy:

- **Simple API**: `PUT`, `GET` (with byte ranges), `HEAD`, `DELETE`, `LIST` by prefix, multipart upload.
- **Whole-object writes**: you replace an object, you do not edit bytes in the middle. That single rule is what makes the system tractable: no partial-write locking, simple caching, easy replication.
- **Flat namespace**: `photos/2026/cat.jpg` is one key; "folders" are just a prefix and a delimiter used in `LIST`.

It is not a file system (no rename of a directory as an atomic operation, no appends, no POSIX locks) and not a database (no secondary indexes or transactions across objects). For that boundary, see [Object Storage vs Database](../07-storage-engines/13-object-storage-vs-database.md).

**Commonly asked at:** Amazon, Dropbox, Microsoft

## Requirements

| Requirement | Why it is hard |
| --- | --- |
| Durability (S3 is designed for eleven 9s) | Disks, nodes, racks and whole facilities fail constantly at this scale |
| Availability | Reads and writes must keep working through those failures |
| Read-after-write consistency | Data and metadata live on different machines, often in different zones |
| Scale | Trillions of objects, from a few bytes to terabytes each |
| Throughput | Single objects must stream at high bandwidth; many objects must be served in parallel |
| Cost | Raw storage overhead per byte is the dominant cost driver |

**What eleven 9s means.** A designed annual durability of 99.999999999% means an expected annual loss probability of about 10^-11 per object. AWS's own framing: store 10 million objects and you would expect to lose one object about once every 10,000 years. It is a design target derived from failure models, not a guarantee against operator error; that is why versioning and backups still matter.

## Architecture: separating metadata from data

```mermaid
flowchart LR
    C["Client"] --> FE["API frontends (auth, routing)"]
    FE --> MD["Metadata service (range-partitioned)"]
    FE --> DS["Data tier: storage nodes"]
    DS --> AZ1["Fragments in zone 1"]
    DS --> AZ2["Fragments in zone 2"]
    DS --> AZ3["Fragments in zone 3"]
    SC["Background scrubbers and repair"] --> DS
    GC["Garbage collector"] --> DS
    GC --> MD
```

The two tiers have opposite profiles, which is the main reason to separate them:

| | Metadata tier | Data tier |
| --- | --- | --- |
| Item size | Hundreds of bytes per object | Bytes to terabytes |
| Access | Point lookups, ordered prefix scans, conditional updates | Large sequential reads and writes |
| Needs | Strong consistency, low latency, ordering | Bandwidth, cheap capacity, durability |
| Scaling unit | Key-range partitions that split when hot | Storage nodes and disks added to placement pools |

### Metadata service

Each object version has a record like:

```text
(bucket, key, version_id) -> size, content_type, etag, checksum, created_at,
                             storage_class, [stripe_id -> fragment locations]
```

Design decisions:

- **Range partitioning, not hashing.** `LIST bucket?prefix=logs/2026/` must return keys in lexicographic order. Hash partitioning would scatter one prefix across every partition and turn each LIST into a scatter-gather. Range partitioning keeps a prefix contiguous; the cost is that sequential key patterns (timestamps at the start of keys) concentrate load on one partition. Systems handle this by splitting hot ranges automatically. AWS documents that S3 supports at least 3,500 write and 5,500 read requests per second per partitioned prefix and scales by adding prefixes. See [Range Partitioning vs Consistent Hashing for Storage](../07-storage-engines/15-range-partitioning-vs-consistent-hashing-for-storage.md).
- **Replicated, consensus-based storage.** Each partition is replicated with a consensus protocol (or built on a strongly consistent database), so a committed metadata write survives node loss and every reader sees it. See [Metadata Database for Object Storage](../07-storage-engines/17-metadata-database-for-object-storage.md) and [Consensus](../06-distributed-coordination/06-consensus.md).
- **The metadata commit is the visibility point.** Data fragments are written first; the object becomes visible only when its metadata record commits. A crash before the commit leaves orphaned fragments (cleaned up by garbage collection), never a half-visible object.

### Data tier and placement

The frontend splits the incoming stream into chunks, computes checksums, erasure-codes each chunk into fragments and writes the fragments to storage nodes chosen by a placement policy that spreads them across disks, racks and availability zones. Very small objects are packed together into large append-only volume files, because one file per tiny object wastes inodes and seeks (Facebook's Haystack paper is the classic description of this problem). See [S3 Object Storage Architecture](../07-storage-engines/14-s3-object-storage-architecture.md) and [Append-Only Stream Layer](../07-storage-engines/18-append-only-stream-layer.md).

## Durability engineering

### Replication vs erasure coding

Replication stores full copies. Erasure coding (for example Reed-Solomon RS(k, m)) splits data into k data fragments and computes m parity fragments; any k of the k+m fragments reconstruct the data.

| Scheme | Storage overhead | Failures tolerated per stripe | Read cost | Repair cost |
| --- | --- | --- | --- | --- |
| 3x replication | 3.0x | 2 | Read one copy | Copy one replica |
| RS(6,3) | 1.5x | 3 | Read 6 fragments (or 1 fragment for an aligned range) | Read 6 fragments to rebuild one |
| RS(10,4) | 1.4x | 4 | Read 10 fragments | Read 10 fragments to rebuild one |

Erasure coding delivers equal or better fault tolerance at half the storage or less, which is why it dominates for large and cold data. Its costs are CPU for encoding, more network traffic on repair, and higher tail latency because a read touches many nodes. Hot, small objects are often replicated instead, or replicated first and erasure-coded later.

### Worked example: rough durability math

A deliberately simplified model: a stripe is lost if more fragments than it tolerates fail within one repair window, with independent failures.

```python
from math import comb

def p_stripe_loss(n: int, tolerate: int, p: float) -> float:
    """P(more than `tolerate` of n fragments fail before repair), fragments independent."""
    return sum(comb(n, i) * p**i * (1 - p)**(n - i) for i in range(tolerate + 1, n + 1))

afr = 0.02                       # assumed 2% annual disk failure rate
repair_hours = 24                # assumed time to detect and re-create a lost fragment
p = afr * repair_hours / 8760    # chance a given fragment's disk dies within one window
windows = 8760 / repair_hours    # repair windows per year

for name, n, tol, overhead in [("3x replication", 3, 2, 3.0), ("RS(6,3)", 9, 3, 1.5), ("RS(10,4)", 14, 4, 1.4)]:
    annual = p_stripe_loss(n, tol, p) * windows
    print(f"{name:<15} storage {overhead:.1f}x  tolerates {tol}  annual loss/stripe ~ {annual:.1e}")
```

```text
3x replication  storage 3.0x  tolerates 2  annual loss/stripe ~ 6.0e-11
RS(6,3)         storage 1.5x  tolerates 3  annual loss/stripe ~ 4.1e-13
RS(10,4)        storage 1.4x  tolerates 4  annual loss/stripe ~ 3.6e-16
```

What the model teaches, more than the exact numbers:

- **Repair speed is a durability lever.** Loss probability scales roughly with the repair window raised to the power of (tolerated failures + 1), so halving repair time helps enormously. Fast repair needs parallelism: rebuild a failed disk's fragments from many disks at once, not onto one replacement disk.
- **Correlated failures dominate in reality.** A zone outage, a bad firmware batch or a software bug that corrupts data across nodes breaks the independence assumption. Placement across failure domains, staggered deployments and diverse hardware matter more than squeezing the formula.

### Checksums and scrubbing

Disks and networks occasionally return wrong bytes without reporting an error. Defences, end to end:

1. The client sends a checksum (`Content-MD5` or one of the newer `x-amz-checksum-*` algorithms); the frontend verifies it before accepting the upload.
2. Every chunk and fragment stores its own checksum, verified on every read; a mismatch triggers a read from another fragment and a repair.
3. Background scrubbers continuously re-read data that is rarely accessed, so latent corruption is found while redundancy still exists.

See [End-to-End Checksums](../07-storage-engines/20-end-to-end-checksums.md) and [Durability and Replication](../07-storage-engines/19-durability-and-replication.md).

## Consistency

Since December 2020 S3 provides strong read-after-write consistency for PUTs and DELETEs of objects, and for LIST after writes, at no extra cost. Before that, overwrites and deletes were eventually consistent, so a GET right after an overwrite could return the old object, which forced data-lake tools to add their own consistency layers.

The hard part is not the durable metadata store; it is the caches in front of it. Frontends cache metadata heavily for latency, and a stale cache entry is exactly what produces a stale read. AWS has described solving this by adding a mechanism in the metadata path that lets frontends cheaply check whether their cached view is still current, rather than abandoning caching.

Things still not provided by the basic API: atomic multi-object writes, and atomic rename. Table formats such as Delta Lake and Iceberg add a transaction log on top for exactly this reason. Conditional requests (for example create-only-if-absent with `If-None-Match`) give single-object compare-and-set semantics.

## Write path, read path and deletes

### PUT

1. Authenticate, authorize (bucket policy, IAM) and pick a metadata partition by key.
2. Stream the body; chunk, checksum and erasure-code it; write fragments to nodes in several zones.
3. Wait until enough fragments are durably written to meet the durability target.
4. Commit the metadata record for the new version. Only now does a GET see it.

### GET

Look up metadata (often cached, validated as above), then read the needed fragments in parallel. Range GETs read only the chunks covering the range, which is what lets analytics engines read just the footer and selected column chunks of a Parquet file. See [Byte-Range Indexed Object Storage](../07-storage-engines/05-byte-range-indexed-object-storage.md).

### Overwrite and DELETE

An overwrite writes the new data and swaps the metadata pointer; a delete writes a tombstone (or, with versioning, a delete marker). Physical space is reclaimed later by a garbage collector that finds fragments no live metadata references. Deferring reclamation keeps the request path fast and means a delete never races with an in-flight read of the old version.

## Multipart upload

Large uploads are split into parts uploaded independently and assembled by a final `CompleteMultipartUpload`:

- **Parallelism**: parts upload concurrently from one or many machines, so throughput is not limited by one TCP stream.
- **Resumability**: a failed part is retried alone; a resumed upload can call `ListParts` to see what already landed.
- **Atomic publish**: nothing is visible until completion, when the metadata service verifies the part list and commits the object in one step.
- **Limits in S3**: parts are 5 MiB to 5 GiB (the last part may be smaller), up to 10,000 parts, maximum object size 5 TiB.
- **ETag caveat**: the ETag of a multipart object is not the MD5 of its content, so do not use it as a content hash; use the checksum features instead.
- **Cost trap**: uploaded parts of an abandoned upload are stored (and billed) until aborted. Add a lifecycle rule with `AbortIncompleteMultipartUpload`.

```mermaid
sequenceDiagram
    participant C as Client
    participant G as "API frontend"
    participant M as "Metadata service"
    participant D as "Data nodes (erasure coded)"
    C->>G: CreateMultipartUpload(bucket, key)
    G->>M: register upload id
    M-->>C: upload id
    par each part in parallel
        C->>G: UploadPart(n, bytes, checksum)
        G->>D: write chunks to disks in several AZs
        D-->>G: chunk locations
        G->>M: record part n and checksum
    end
    C->>G: CompleteMultipartUpload(part list)
    G->>M: verify parts and commit object atomically
    M-->>C: 200 OK with ETag
    Note over C,M: Strongly consistent, so the next GET sees the new object
```

### Worked example: parallel multipart upload with boto3

```python
import os
from concurrent.futures import ThreadPoolExecutor

import boto3

s3 = boto3.client("s3")            # boto3 clients are safe to share across threads
PART_SIZE = 16 * 1024 * 1024       # parts must be at least 5 MiB, except the last

def _upload_part(bucket: str, key: str, upload_id: str, path: str, number: int) -> dict:
    with open(path, "rb") as f:
        f.seek((number - 1) * PART_SIZE)
        body = f.read(PART_SIZE)
    resp = s3.upload_part(
        Bucket=bucket, Key=key, UploadId=upload_id, PartNumber=number, Body=body,
        ChecksumAlgorithm="SHA256",          # SDK computes it, S3 verifies it
    )                                        # SDK retries transient errors per part
    return {"PartNumber": number, "ETag": resp["ETag"], "ChecksumSHA256": resp["ChecksumSHA256"]}

def upload_large_file(path: str, bucket: str, key: str, workers: int = 8) -> str:
    mpu = s3.create_multipart_upload(Bucket=bucket, Key=key, ChecksumAlgorithm="SHA256")
    upload_id = mpu["UploadId"]
    n_parts = max(1, -(-os.path.getsize(path) // PART_SIZE))   # ceiling division
    try:
        with ThreadPoolExecutor(max_workers=workers) as pool:
            parts = list(pool.map(
                lambda n: _upload_part(bucket, key, upload_id, path, n),
                range(1, n_parts + 1),
            ))
        done = s3.complete_multipart_upload(
            Bucket=bucket, Key=key, UploadId=upload_id,
            MultipartUpload={"Parts": parts},              # must be in ascending order
        )
        return done["ETag"]
    except Exception:
        s3.abort_multipart_upload(Bucket=bucket, Key=key, UploadId=upload_id)
        raise
```

In application code you would normally use `s3.upload_file(path, bucket, key, Config=boto3.s3.transfer.TransferConfig(...))`, which performs the same multipart logic; the explicit version is what an interviewer wants you to be able to explain. For browser and mobile uploads, issue presigned URLs per part so bytes go directly to the object store, not through your servers (see [Direct-to-Object-Storage Upload](../13-media-files-and-cdn/01-direct-to-object-storage-upload-s3.md)).

### Range reads

```python
resp = s3.get_object(Bucket="logs", Key="2026/12/31/app.log", Range="bytes=0-1023")
first_kb = resp["Body"].read()             # only the first 1,024 bytes are transferred
print(resp["ContentRange"])               # e.g. "bytes 0-1023/7340032"
```

## Common pitfalls

- Hashing the metadata key space and then discovering LIST by prefix is a fan-out to every partition.
- Making data visible before the metadata commit, or committing metadata before fragments are durable.
- Reclaiming storage synchronously on delete instead of with deferred garbage collection.
- Treating the multipart ETag as an MD5 of the content.
- Forgetting lifecycle rules for incomplete multipart uploads.
- Assuming eleven 9s protects against your own `DELETE` calls; it does not. Use versioning, Object Lock or backups.

## Real-World Examples

- **Amazon S3**: Defined the API most object stores now implement; designed for eleven 9s of durability and strongly consistent since December 2020.
- **Google Cloud Storage**: Offers regional, dual-region and multi-region buckets and several storage classes behind one API, and is strongly consistent for object operations.
- **Facebook/Meta (Haystack and f4)**: Haystack packs many small photos into large volume files to cut metadata overhead for hot reads; f4 stores warm BLOBs with erasure coding to cut storage cost.

## Review questions

**1. Why separate the metadata tier from the data tier?**
They have opposite requirements. Metadata is tiny, needs strong consistency, ordering for LIST and conditional updates; data is huge, needs bandwidth and cheap durable capacity. Separating them lets each scale and be optimized independently, and makes the metadata commit a clean, atomic visibility point for each object.

**2. Why is the metadata service range-partitioned rather than hash-partitioned?**
LIST by prefix must return keys in lexicographic order; range partitioning keeps a prefix contiguous so a LIST reads one or a few partitions. Hashing would scatter every prefix across all partitions. The trade-off is hot spots for sequential key patterns, handled by automatically splitting busy ranges.

**3. Compare 3x replication with RS(6,3) erasure coding.**
Replication costs 3x storage, tolerates 2 lost copies and gives cheap reads and repairs. RS(6,3) costs 1.5x, tolerates any 3 lost fragments, but reads and repairs touch 6 nodes, adding CPU, network traffic and tail latency. Erasure coding wins for large and cold data; replication is common for small, hot objects.

**4. What does eleven 9s of durability mean, and what does it not cover?**
An expected annual loss probability of about 10^-11 per object; with 10 million objects you would expect one loss roughly every 10,000 years. It is a design target from hardware failure models and does not cover accidental deletes, application bugs or account compromise; versioning, Object Lock and backups address those.

**5. Why does repair speed matter so much for durability?**
Data is lost only if enough fragments of one stripe fail before the first failure is repaired. Shorter repair windows shrink that overlap probability steeply, roughly to the power of the number of failures needed. Parallel rebuild from many disks keeps the window small even as disks grow larger.

**6. How do you avoid serving stale reads after S3-style strong consistency is introduced?**
The durable metadata store is already consistent; staleness comes from caches in the frontends. You need a way for a cache to verify its entry is current, for example a cheap version check against the authoritative partition, or invalidation tied to the commit, so caching can stay while reads reflect the latest committed write.

**7. Walk through what makes a PUT atomic.**
Fragments are written and made durable first, then the metadata record is committed in one consensus-replicated write. Readers only find objects through metadata, so they see either the old version or the new one, never a partial object. Fragments orphaned by a crash before commit are reclaimed by garbage collection.

**8. Why does multipart upload exist, and what operational trap does it carry?**
It allows parallel transfer, per-part retries, resumability and uploads of objects far larger than a single request comfortably carries, with atomic publication on completion. The trap is that parts of abandoned uploads are kept and billed until aborted, so set a lifecycle rule to abort incomplete uploads.

**9. Why are tiny objects a problem, and how is it solved?**
Per-object overhead (metadata records, file system inodes, seeks, request costs) dominates when objects are a few KB. Storage systems pack many small objects into large append-only volume files with an index of offsets, as in Haystack; clients can also batch small records into larger files, which is what data lake writers do.

## Useful Links

- [Amazon S3 Documentation](https://docs.aws.amazon.com/s3/index.html)
- [Amazon S3 -- Best practices design patterns: optimizing performance](https://docs.aws.amazon.com/AmazonS3/latest/userguide/optimizing-performance.html)
- [Amazon S3 -- Uploading and copying objects using multipart upload](https://docs.aws.amazon.com/AmazonS3/latest/userguide/mpuoverview.html)
- [AWS News Blog -- Amazon S3 Update: Strong Read-After-Write Consistency](https://aws.amazon.com/blogs/aws/amazon-s3-update-strong-read-after-write-consistency/)
- [Facebook Research -- f4: Facebook's Warm BLOB Storage System](https://research.facebook.com/publications/f4-facebooks-warm-blob-storage-system/)
- [Google Research -- The Google File System (Paper)](https://research.google/pubs/pub51/)
- [Wikipedia -- Object storage](https://en.wikipedia.org/wiki/Object_storage)
