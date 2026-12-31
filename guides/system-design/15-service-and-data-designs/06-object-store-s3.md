# An Object Store / S3

> **TLDR:** An object store provides a flat namespace for storing and retrieving arbitrary blobs via simple HTTP APIs, requiring solutions for massive scale, extreme durability (eleven 9s), strong consistency, and distributed metadata management.

## Description

- Object storage is one of the most fundamental building blocks of cloud computing. Nearly every modern application depends on it for storing images, videos, backups, logs, machine learning datasets, and static website assets.
- Amazon S3, launched in 2006, established the paradigm: a simple HTTP API (PUT/GET/DELETE) operating on a flat namespace of buckets and keys, backed by infrastructure that provides 99.999999999% (eleven 9s) durability. Designing such a system is a classic system design interview topic that tests understanding of distributed storage, data integrity, and scale.
- The architecture splits into two major components: the metadata service and the data service. The metadata service maps each object key to its physical storage location (which disks, which chunks, which replicas). It must be highly available and consistent, since a metadata error can make an object unreachable or point to wrong data.
- The data service handles the actual storage and retrieval of object bytes across thousands of disks. Objects are typically split into chunks, erasure-coded or replicated across multiple disks and availability zones, and verified with checksums on every read and write.
- Durability is the defining requirement of an object store. Eleven 9s of durability means losing less than one object per ten billion per year.
- Achieving this requires multiple layers of redundancy: data is replicated or erasure-coded across multiple disks in different racks in different data centers. Background scrubbing processes continuously verify checksums and repair any bit rot before it compounds into data loss. The storage system must survive simultaneous disk failures, rack failures, and even entire data center outages without losing data.
- Strong read-after-write consistency, which S3 achieved in 2020 after years of eventual consistency, requires careful coordination between the metadata and data tiers.
- When a PUT completes, all subsequent GETs must return the new data -- even if the GET hits a different server or data center. This requires the metadata service to use a consensus protocol or strongly consistent database to ensure that all nodes agree on the latest version of each object before acknowledging the write.
- Multipart upload solves the problem of uploading large objects (gigabytes or terabytes). The client splits the object into parts, uploads them in parallel (each with its own retry and checksum), and then sends a completion request that assembles the parts into the final object.
- This enables resumable uploads, parallel transfer for better throughput, and handling of unreliable network connections.

**Commonly asked at:** Amazon, Dropbox, Microsoft

## Key Concepts

- **Flat namespace with key-value semantics**: Objects are addressed by a bucket name and key (string); there are no real directories, only key prefixes that simulate folder structure. This simplicity is a feature -- it eliminates the complexity of hierarchical metadata and makes the system easier to shard. List operations with prefix filters simulate directory browsing without the performance challenges of maintaining a real directory tree.

- **Metadata service**: A separate, highly available metadata tier (often backed by a distributed database) maps object keys to the physical storage locations of their data chunks. The metadata service is the bottleneck for operations like listing and lookup, so it must be carefully designed for partition tolerance and low latency. It typically uses a key-value store or B-tree index sharded by bucket and key prefix.

- **Data placement and replication**: Splitting objects into chunks, erasure-coding or replicating them across multiple disks and availability zones, and using consistent hashing or placement groups for balanced distribution. Erasure coding (e.g., Reed-Solomon) provides the same durability as three-way replication while using only 1.5x the storage, making it the preferred approach for cost efficiency at scale.

- **Durability and checksums**: Computing checksums on write and verifying on read; background scrubbing detects and repairs bit rot before data loss occurs. Every chunk has a checksum stored in the metadata. On read, the checksum is verified; on failure, the system reads from a different replica or reconstructs from erasure-coded fragments. Background scrubbing periodically verifies all stored data, even chunks that are rarely read.

- **Multipart upload**: For large objects, uploading in parallel parts that are assembled server-side, enabling resumable uploads and better throughput. Each part is independently checksummed and can be retried without re-uploading the entire object. Parts can be uploaded out of order and from different machines. The completion request validates all parts and creates the final object atomically.

- **Consistency model**: Modern object stores (S3 since December 2020) offer strong read-after-write consistency, achieved through careful coordination between the metadata and data tiers. Before strong consistency, S3 offered eventual consistency, which meant a GET after a PUT might return stale data. Achieving strong consistency at S3's scale required significant re-architecture of their metadata path using a consensus-based approach.

## Diagram

A multipart upload sends parts to the data tier in parallel, records chunk locations in the metadata tier, and publishes the object only on completion.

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

## Sample Code

A boto3 multipart upload that checksums every part and aborts the upload on failure so no orphaned parts are billed.

```python
import boto3

s3 = boto3.client("s3")
PART_SIZE = 8 * 1024 * 1024          # parts must be at least 5 MiB, except the last

def upload_large_file(path: str, bucket: str, key: str) -> str:
    mpu = s3.create_multipart_upload(Bucket=bucket, Key=key, ChecksumAlgorithm="SHA256")
    upload_id = mpu["UploadId"]
    parts = []
    try:
        with open(path, "rb") as f:
            part_number = 1
            while chunk := f.read(PART_SIZE):
                resp = s3.upload_part(
                    Bucket=bucket, Key=key, UploadId=upload_id,
                    PartNumber=part_number, Body=chunk,
                    ChecksumAlgorithm="SHA256",   # SDK computes it, S3 verifies it
                )
                parts.append({
                    "PartNumber": part_number,
                    "ETag": resp["ETag"],
                    "ChecksumSHA256": resp["ChecksumSHA256"],
                })
                part_number += 1                  # a failed part can be retried alone
        done = s3.complete_multipart_upload(
            Bucket=bucket, Key=key, UploadId=upload_id,
            MultipartUpload={"Parts": parts},
        )
        return done["ETag"]
    except Exception:
        s3.abort_multipart_upload(Bucket=bucket, Key=key, UploadId=upload_id)
        raise
```

## Common Interview Questions

- How would you design a system that stores objects with eleven 9s of durability? Walk through the math.
- Explain the difference between replication and erasure coding for object storage. What are the tradeoffs?
- How does a metadata service for an object store handle billions of keys with low-latency lookups?
- Design a multipart upload protocol that supports resumable uploads over unreliable networks.
- How would you add strong read-after-write consistency to an eventually consistent object store?

## Real-World Examples

- **Amazon S3**: The industry-defining object store, serving trillions of objects with eleven 9s of durability, supporting billions of requests per second, and providing strong read-after-write consistency since December 2020.
- **Google Cloud Storage**: Uses erasure coding and multi-region replication to provide configurable durability and availability tiers, with a unified API for hot, warm, and cold storage classes.
- **Facebook/Meta (Haystack and f4)**: Built custom object storage systems -- Haystack for hot photo storage (optimizing for small random reads) and f4 for warm blob storage (optimizing for cost with erasure coding).

## Useful Links

- [Amazon S3 Documentation](https://docs.aws.amazon.com/s3/index.html)
- [Amazon -- S3 Strong Consistency Announcement](https://aws.amazon.com/blogs/aws/amazon-s3-update-strong-read-after-write-consistency/)
- [Facebook Engineering -- f4: Warm BLOB Storage System](https://research.facebook.com/publications/f4-facebooks-warm-blob-storage-system/)
- [Google -- GFS: The Google File System (Paper)](https://research.google/pubs/pub51/)
- [Wikipedia -- Object storage](https://en.wikipedia.org/wiki/Object_storage)
