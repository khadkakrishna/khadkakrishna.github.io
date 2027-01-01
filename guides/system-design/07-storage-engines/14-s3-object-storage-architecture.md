# S3 Object Storage Architecture (S3)

> **TLDR:** Amazon S3 is the reference architecture for large-scale object storage, achieving 11 nines of durability through multi-AZ replication, automatic key-prefix partitioning for high throughput, and strong read-after-write consistency across all operations.

## Description

- Amazon S3 (Simple Storage Service) is the foundational object storage service of the cloud era, designed for 99.999999999% (11 nines) durability and virtually unlimited scalability.
- Launched in 2006, S3 has become the de facto standard for storing unstructured data in the cloud, holding trillions of objects and handling millions of requests per second. Its architecture has influenced every other cloud object storage system.
- S3's data model is deceptively simple: objects live in buckets, and each object is identified by a unique key (a string). There are no directories -- the namespace is flat.
- The familiar "folder" structure visible in the S3 console is an illusion created by using key prefixes with "/" delimiters. This flat namespace design simplifies the underlying storage and indexing infrastructure enormously compared to a hierarchical file system.
- Under the hood, S3 partitions both object metadata and object data across a massive fleet of storage servers. The partitioning is based on key prefixes, and S3 automatically splits and rebalances partitions as traffic grows.
- S3 recommends using random or hash-based key prefixes for workloads that need extremely high request rates, as this helps distribute load across partitions.
- Durability is achieved through synchronous multi-AZ replication. When a PUT request is received, S3 replicates the object data across at least three Availability Zones within the region before returning a success response.
- Each AZ is a physically separate data center with independent power, cooling, and networking. S3 also performs continuous background integrity checking (scrubbing) and automatic repair of any detected corruption or replica loss.
- Since December 2020, S3 provides strong read-after-write consistency for all operations -- GET, PUT, LIST, and DELETE. This eliminated the eventual consistency caveats that had plagued S3 users for years.
- The consistency guarantee is provided without any performance penalty, through careful coordination in the metadata layer.

## Types / Categories

- **S3 Standard**: General-purpose storage for frequently accessed data. High throughput, low latency, 11 nines durability, 99.99% availability.
- **S3 Intelligent-Tiering**: Automatically moves objects between access tiers based on changing access patterns. No retrieval charges; a small monthly monitoring fee per object.
- **S3 Standard-IA (Infrequent Access)**: Lower per-GB cost than Standard but with a per-GB retrieval charge. For data accessed less than once a month.
- **S3 Glacier / Glacier Deep Archive**: Archival storage at extremely low per-GB cost ($0.004/GB or $0.00099/GB). Retrieval takes minutes to hours. For compliance archives, backups, and rarely accessed data.
- **S3 Express One Zone**: Single-AZ, high-performance storage class with single-digit millisecond latency. Designed for latency-sensitive workloads like ML training data and analytics.

## Key Concepts

- **Flat namespace with prefix emulation**: S3 stores objects in a flat key-value space within buckets. Directory-like hierarchies are simulated using key prefixes and delimiter-based listing. This simplification enables the metadata layer to scale to trillions of objects without the complexity of maintaining a hierarchical namespace.

- **Partitioning by key prefix**: S3 automatically partitions object metadata and data across many servers based on key prefixes, enabling thousands of requests per second per prefix. S3 monitors traffic patterns and proactively splits hot partitions to maintain performance. Using random or hashed key prefixes helps distribute load evenly.

- **Multi-AZ replication**: Objects are synchronously replicated across at least three Availability Zones within a region before a PUT is acknowledged, achieving 11 nines of durability. This synchronous replication means data survives the total loss of any single AZ without data loss.

- **Strong read-after-write consistency**: Since December 2020, S3 provides strong consistency for all GET, PUT, and LIST operations. A read immediately after a write is guaranteed to return the latest data. This was achieved through a new consistency subsystem in the metadata layer without sacrificing performance.

- **Storage classes and lifecycle**: S3 offers tiered storage classes (Standard, Intelligent-Tiering, Glacier, Deep Archive) with lifecycle policies that automatically transition objects to cheaper tiers based on access patterns. This enables cost optimization without application changes.

- **Multipart upload**: Large objects are uploaded in parallel chunks (up to 10,000 parts of up to 5 GB each), improving throughput and enabling resumable uploads. If any part fails, only that part needs to be retried. Multipart upload is required for objects larger than 5 GB and recommended for objects larger than 100 MB.

## Diagram

A PUT is routed to a key-prefix partition, the metadata index is updated, and the bytes are stored across multiple availability zones before the client gets a success response.

```mermaid
flowchart TD
    C["Client"] --> FE["Front-end fleet (auth, routing)"]
    FE --> PM["Partition map by key prefix"]
    PM --> MD["Metadata / index partition"]
    FE --> Store["Storage layer"]
    Store --> AZ1["AZ 1: shard copy"]
    Store --> AZ2["AZ 2: shard copy"]
    Store --> AZ3["AZ 3: shard copy"]
    AZ1 --> Ack["Quorum durable"]
    AZ2 --> Ack
    AZ3 --> Ack
    Ack --> MD
    MD --> Resp["200 OK (strong read-after-write)"]
    Resp --> C
```

## Sample Code

This boto3 example uploads a large file with multipart upload, spreads keys across prefixes, and adds a lifecycle rule for storage-class transitions.

```python
import boto3, hashlib

s3 = boto3.client("s3")
BUCKET = "media-prod"

def multipart_upload(path, key, part_size=64 * 1024 * 1024):
    up = s3.create_multipart_upload(Bucket=BUCKET, Key=key,
                                    StorageClass="STANDARD",
                                    ChecksumAlgorithm="SHA256")
    parts = []
    with open(path, "rb") as f:
        n = 1
        while chunk := f.read(part_size):
            r = s3.upload_part(Bucket=BUCKET, Key=key, UploadId=up["UploadId"],
                               PartNumber=n, Body=chunk, ChecksumAlgorithm="SHA256")
            parts.append({"PartNumber": n, "ETag": r["ETag"],
                          "ChecksumSHA256": r["ChecksumSHA256"]})
            n += 1
    # Parts upload in parallel in real code; the object appears atomically on complete.
    s3.complete_multipart_upload(Bucket=BUCKET, Key=key, UploadId=up["UploadId"],
                                 MultipartUpload={"Parts": parts})

def spread_key(user_id, name):
    # A short hash prefix spreads load across index partitions
    return f"{hashlib.md5(str(user_id).encode()).hexdigest()[:4]}/{user_id}/{name}"

multipart_upload("video.mp4", spread_key(42, "video.mp4"))

s3.put_bucket_lifecycle_configuration(Bucket=BUCKET, LifecycleConfiguration={"Rules": [{
    "ID": "cool-down", "Status": "Enabled", "Filter": {"Prefix": ""},
    "Transitions": [{"Days": 30, "StorageClass": "STANDARD_IA"},
                    {"Days": 180, "StorageClass": "GLACIER"}],
    "AbortIncompleteMultipartUpload": {"DaysAfterInitiation": 7}}]})
```

## Publish parts as a single object

A multipart upload has durable parts before it has a complete logical object. Validate the expected part set and assemble references in part order. Completion order can differ from byte order.

```python
parts = {2: b"cd", 1: b"ab"}
expected = [1, 2, 3]
print(set(expected) - parts.keys())
parts[3] = b"ef"
print(b"".join(parts[n] for n in expected))
```

```text
{3}
b'abcdef'
```

## Common Interview Questions

- How does S3 achieve 11 nines of durability?
- Explain S3's consistency model and how it changed in December 2020.
- How does S3 partition data internally, and what are the implications for key design?
- What are S3 storage classes, and when would you use each?
- How would you design an object storage system similar to S3? What are the key components?

## Real-World Examples

- **Netflix**: Stores petabytes of video content, analytics data, and machine learning training data on S3. Uses S3's lifecycle policies to transition infrequently accessed content to cheaper storage classes while keeping popular content in S3 Standard for low-latency streaming.
- **Snowflake**: Uses S3 (and equivalent cloud object stores) as its primary storage layer. All table data is stored as immutable micro-partitions on S3, with Snowflake's metadata layer managing file locations, statistics, and access control.
- **Databricks/Delta Lake**: Stores all lakehouse data on S3 as Parquet files managed by Delta Lake's transaction log. Leverages S3's strong consistency, multipart upload, and byte-range reads to provide ACID transactions and time travel over object storage.

## Review questions

**1. Why check part identity as well as count?**

A retry could replace a part or supply an unexpected number. Validate the selected version and checksum.

**2. How should abandoned uploads be handled?**

Use a defined cleanup window and distinguish active uploads from expired ones before reclaiming parts.

## Useful Links

- [Amazon S3 Official Documentation](https://docs.aws.amazon.com/AmazonS3/latest/userguide/Welcome.html)
- [Diving Deep on S3 Consistency -- AWS News Blog](https://www.allthingsdistributed.com/2021/04/s3-strong-consistency.html)
- [Amazon S3 Best Practices -- Request Rate and Performance](https://docs.aws.amazon.com/AmazonS3/latest/userguide/optimizing-performance.html)
- [Windows Azure Storage: A Highly Available Cloud Storage Service (SOSP 2011)](https://sigops.org/s/conferences/sosp/2011/current/2011-Cascais/printable/11-calder.pdf)
- [Andy Warfield -- Rethinking Storage at AWS re:Invent (ShardStore talk)](https://www.youtube.com/watch?v=sc3J4McebHE)
