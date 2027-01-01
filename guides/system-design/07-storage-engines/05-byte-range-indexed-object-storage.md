# Byte-Range Indexed Object Storage

> **TLDR:** Byte-range indexed object storage pairs large immutable data files with secondary indexes mapping keys to byte offsets, enabling efficient random reads from cloud object stores by fetching only the relevant byte range instead of the entire file.

## Description

- Byte-range indexed object storage is a pattern that combines large immutable data files with a secondary index mapping logical keys to byte offsets within those files.
- Instead of downloading an entire multi-gigabyte file from S3 or GCS to find a single record, a query engine can consult the index, determine the exact byte range, and issue an HTTP Range GET request to fetch only the relevant slice.
- This pattern is the foundation of modern data lake architectures and analytics engines.
- Cloud object storage services like S3, GCS, and Azure Blob all support HTTP Range headers, which allow clients to request a specific byte range of an object. A request like `Range: bytes=1048576-1052672` fetches only those 4 KB from an otherwise large file.
- This capability transforms object storage from a bulk-download-only medium into something that supports efficient random reads -- provided you know where the data lives within the file.
- The offset index is what provides that knowledge. It can be stored as a separate metadata file (as in Delta Lake and Iceberg manifest files), as a footer appended to the data file itself (as in Parquet and ORC), or in a dedicated metadata database.
- The footer pattern is particularly elegant: a reader first fetches the last few kilobytes of the file to read the footer, which contains the schema, column offsets, and statistics, then uses that metadata to fetch only the relevant column chunks.
- Predicate pushdown takes this further. Column-level statistics (min/max values, null counts) and bloom filters stored in the index metadata allow query engines to skip entire row groups or column chunks that cannot contain matching data.
- For a query like `WHERE year = 2024`, the engine can check the min/max statistics for the `year` column in each row group and skip any row group where the year range does not include 2024, avoiding the byte-range fetch entirely.
- This pattern is widely used in data lake table formats (Delta Lake, Apache Iceberg, Apache Hudi), query engines (Presto/Trino, Spark, DuckDB), and purpose-built analytics databases.
- It enables these systems to achieve interactive query performance over petabyte-scale datasets stored in cheap object storage, bridging the gap between the cost efficiency of object storage and the query performance of traditional databases.

## Types / Categories

- **Footer-indexed formats**: The index is embedded as a footer at the end of the data file. Parquet and ORC use this approach, storing column offsets, schema, and statistics in a compact footer that is read first.
- **Sidecar index files**: The index is stored as a separate file alongside the data file. Delta Lake transaction logs and Iceberg manifest files point to byte ranges within Parquet data files.
- **Metadata-database indexed**: A dedicated database (often a metastore like Hive Metastore or AWS Glue Catalog) stores the mapping from logical partitions to physical data files and their internal offsets.
- **Multi-level indexes**: Combine partition-level pruning (skip entire files) with row-group-level pruning (skip chunks within a file) and column-level pruning (skip irrelevant columns), creating a hierarchy of byte-range optimizations.

## Key Concepts

- **Byte-range requests**: HTTP Range headers (supported by S3, GCS, and Azure Blob) allow fetching a specific slice of an object, avoiding full-object downloads for point lookups. This is the fundamental capability that makes the pattern possible. A single Range GET is typically as fast as fetching a small independent object.

- **Offset index**: A lightweight metadata structure (stored separately or as a file footer) maps each key or row group to its start offset and length within the data file. The index is small enough to cache in memory or fetch with a single small read, making lookups efficient.

- **Footer metadata pattern**: Formats like Parquet and ORC store schema, column offsets, and statistics in a footer at the end of the file. A reader first fetches the last 4-8 KB to read the footer, then uses that metadata to issue targeted byte-range requests for only the needed column chunks.

- **Predicate pushdown**: Index statistics (min/max values, bloom filters per column chunk) let query engines skip irrelevant byte ranges entirely. This can eliminate over 99% of I/O for selective queries on well-partitioned data.

- **Immutable files**: Data files are written once and never modified, simplifying caching, replication, and consistency in distributed storage systems. Updates produce new files rather than modifying existing ones, and old files are garbage collected after compaction.

- **Cost optimization**: Fetching small byte ranges from cloud object storage reduces data transfer costs and latency compared to scanning full objects. At scale, this optimization can reduce query costs by orders of magnitude.

## Diagram

A reader fetches only the file footer, prunes row groups using statistics, and then issues Range GETs for just the needed column chunks.

```mermaid
sequenceDiagram
    participant Q as Query engine
    participant S as Object store
    Q->>S: GET Range bytes=-8192 (footer)
    S-->>Q: schema, column offsets, min/max stats
    Note over Q: WHERE year = 2024 prunes row groups 0 and 1
    Q->>S: GET Range bytes=40960000-41984000 (row group 2, column year)
    S-->>Q: 1 MB column chunk
    Q->>S: GET Range bytes=52428800-53477376 (row group 3, column year)
    S-->>Q: 1 MB column chunk
    Q-->>Q: decode chunks and filter rows
```

## Sample Code

This script uses boto3 to read a Parquet-style footer with a suffix Range GET and then fetch only the byte ranges the index says are needed.

```python
import json
import boto3

s3 = boto3.client("s3")
BUCKET, KEY = "analytics-lake", "events/2024/part-0001.dat"

def range_get(start=None, end=None, suffix=None):
    # HTTP Range header: "bytes=start-end" or "bytes=-N" for the last N bytes
    rng = f"bytes=-{suffix}" if suffix else f"bytes={start}-{end}"
    return s3.get_object(Bucket=BUCKET, Key=KEY, Range=rng)["Body"].read()

def read_footer(footer_size=8192):
    raw = range_get(suffix=footer_size)
    # Toy footer: JSON followed by a 4-byte length trailer.
    meta_len = int.from_bytes(raw[-4:], "little")
    return json.loads(raw[-4 - meta_len:-4])

def query_year(year):
    footer = read_footer()
    results = []
    for rg in footer["row_groups"]:
        lo, hi = rg["stats"]["year"]["min"], rg["stats"]["year"]["max"]
        if not (lo <= year <= hi):
            continue  # predicate pushdown: skip without any data read
        col = rg["columns"]["year"]
        # End offset is inclusive in HTTP ranges
        results.append(range_get(col["offset"], col["offset"] + col["length"] - 1))
    return results

chunks = query_year(2024)
print(f"fetched {sum(map(len, chunks))} bytes instead of the whole object")
```

## Translate lengths into inclusive ranges

An index stores a start offset and a byte count. Python slices exclude the upper bound, while an inclusive byte range must subtract one from it. Test adjacent records to expose overlap.

```python
blob = b"ABCdefgHI"
for start, length in [(0, 3), (3, 4), (7, 2)]:
    end = start + length - 1
    print(start, end, blob[start:end + 1])
```

```text
0 2 b'ABC'
3 6 b'defg'
7 8 b'HI'
```

## Common Interview Questions

- How do byte-range requests work in cloud object storage, and why are they important for analytics?
- Explain the Parquet file format footer and how a query engine uses it to optimize reads.
- What is predicate pushdown, and how does it interact with byte-range indexed storage?
- How would you design a data lake query engine that minimizes the amount of data read from S3?
- What are the tradeoffs between storing index metadata in the file footer versus in a separate metadata database?

## Real-World Examples

- **Apache Parquet + Spark/Trino**: Parquet files on S3 with footer metadata enable Spark and Trino to push down predicates and read only relevant column chunks, making it practical to query petabyte-scale data lakes interactively.
- **Delta Lake (Databricks)**: Maintains a transaction log that tracks which Parquet files belong to each table version, along with per-file statistics. The Delta engine uses these statistics to skip files and row groups, reducing I/O by up to 99% for selective queries.
- **DuckDB**: A lightweight analytics database that can directly query Parquet files on S3 using byte-range requests, demonstrating that even a single-process engine can achieve good performance on cloud object storage with the right access patterns.

## Review questions

**1. Why pin the object version?**

A replacement can shift every later offset while the old index still looks valid.

**2. What if a record is empty?**

Return an empty result locally. Constructing an inclusive range would put its end before its start.

## Useful Links

- [Apache Parquet Format -- File Layout and Footer](https://parquet.apache.org/documentation/latest/)
- [Amazon S3 -- Using Range GET Requests](https://docs.aws.amazon.com/AmazonS3/latest/userguide/GettingObjectsUsingAPIs.html)
- [Delta Lake Protocol Specification](https://github.com/delta-io/delta/blob/master/PROTOCOL.md)
- [Apache Iceberg -- Table Spec and Manifests](https://iceberg.apache.org/spec/)
- [HTTP Range Requests -- MDN Web Docs](https://developer.mozilla.org/en-US/docs/Web/HTTP/Range_requests)
