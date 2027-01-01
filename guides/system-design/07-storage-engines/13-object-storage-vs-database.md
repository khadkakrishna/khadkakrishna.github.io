# Object Storage vs Database

> **TLDR:** Object storage provides cheap, durable, massively scalable blob storage with a simple GET/PUT API, while databases provide structured data management with indexing, querying, and transactions -- modern architectures typically use both together, with the database for metadata and object storage for data.

## Description

- Object storage and databases serve fundamentally different purposes and are designed for fundamentally different access patterns.
- Object storage (S3, GCS, Azure Blob) provides cheap, durable, virtually unlimited blob storage with a flat namespace and a simple HTTP-based GET/PUT/DELETE API. Databases (PostgreSQL, MySQL, DynamoDB, Cassandra) provide structured data management with indexing, querying, filtering, joins, and transactional guarantees.
- The cost difference is staggering and drives most architectural decisions. Amazon S3 Standard charges roughly $0.023 per GB per month; Amazon RDS (PostgreSQL) charges roughly $0.115 per GB per month for storage alone, plus significant compute costs.
- At petabyte scale, this difference is enormous. This is why the dominant pattern in modern data architectures is to store bulk data in object storage (Parquet files on S3) and use a database only for metadata, indexes, and transactional operations.
- Data lake table formats like Delta Lake and Iceberg exist precisely to bring database-like capabilities (ACID transactions, schema enforcement, time travel) to data living in object storage.
- Access patterns are the other key differentiator. Object storage is optimized for large sequential reads and writes of complete objects (or byte ranges within objects).
- Databases excel at fine-grained random access: looking up a single user by ID, updating a single field in a row, scanning a range of records ordered by a specific column. Using object storage for fine-grained random access is expensive and slow; using a database for petabyte-scale blob storage is prohibitively expensive.
- Consistency models have historically differed, though this gap has narrowed. Databases provide strong consistency and ACID transactions. Object storage traditionally offered eventual consistency, but Amazon S3 achieved strong read-after-write consistency in December 2020.
- Query capabilities remain the biggest gap: databases support complex SQL queries natively, while querying object storage requires external compute engines (Athena, Spark, Presto/Trino) and columnar file formats (Parquet, ORC) that enable predicate pushdown.
- The most effective modern architectures use both together. A metadata database stores lightweight index entries, pointers, schema information, and transactional state, while object storage holds the actual data blobs. This separation allows each layer to be optimized and scaled independently.

## Types / Categories

- **Object storage**: S3, GCS, Azure Blob, MinIO. Flat namespace, HTTP API, virtually unlimited scale, extremely cheap per-GB. Best for large blobs, archival data, and data lake storage.
- **Relational databases (RDBMS)**: PostgreSQL, MySQL, SQL Server. Rich SQL query language, ACID transactions, strong consistency. Best for transactional workloads with complex queries and referential integrity.
- **Key-value databases**: DynamoDB, Redis, Cassandra. Simple get/put API with horizontal scalability. Bridge the gap between object storage (scale) and RDBMS (low latency).
- **Document databases**: MongoDB, CouchDB. Semi-structured data with flexible schemas. Useful for application data that does not fit neatly into relational tables.
- **Analytical databases**: Redshift, BigQuery, Snowflake, ClickHouse. Optimized for large-scale aggregation queries over structured data. Often backed by object storage internally.

## Key Concepts

- **Access patterns**: Object storage excels at large sequential reads/writes of complete objects. Databases excel at fine-grained random access, range queries, and point lookups on structured data. Using the wrong tool for the wrong access pattern results in poor performance and high costs.

- **Cost profile**: Object storage (e.g., S3 at roughly $0.023/GB/month) is 10-100x cheaper per GB than database storage, making it the default choice for large-scale data at rest. At petabyte scale, this cost difference is the single most important architectural driver.

- **Consistency model**: Databases provide strong consistency and ACID transactions. Object storage now provides strong read-after-write consistency (since S3's December 2020 update), but does not support multi-object transactions or conditional writes beyond basic ETags.

- **Metadata vs. data separation**: A common and powerful pattern uses a database to store metadata (index, schema, pointers, access control) and object storage for the actual data blobs. This combines the query power and transactional guarantees of a database with the scale and cost efficiency of object storage.

- **Query capabilities**: Databases support complex queries, joins, and indexes natively. Querying object storage requires external compute engines (Athena, Spark, Presto/Trino) and specialized columnar formats (Parquet, ORC). This is why data lake table formats (Delta Lake, Iceberg) exist -- to bring database-like query capabilities to object storage.

- **Scalability**: Object storage scales to exabytes with no provisioning or capacity planning. Databases require careful capacity planning, sharding, or managed autoscaling (e.g., Aurora Serverless, DynamoDB on-demand) for large datasets. This operational simplicity is a major advantage of object storage.

## Diagram

A typical architecture stores queryable metadata in a database and the large blob bytes in object storage, linked by an object key.

```mermaid
sequenceDiagram
    participant C as Client
    participant A as App server
    participant D as Database
    participant O as Object storage
    C->>A: Upload photo
    A->>O: PUT photos/9f2c.jpg
    O-->>A: 200 OK, ETag
    A->>D: INSERT metadata (owner, size, object_key)
    D-->>A: committed
    A-->>C: 201 Created
    C->>A: Search photos by owner
    A->>D: SELECT object_key WHERE owner = 42
    D-->>A: keys
    A-->>C: signed URLs for object storage
```

## Sample Code

This schema keeps queryable metadata in a relational table that points at blobs held in object storage.

```sql
-- Metadata lives in the database: small rows, indexed, transactional.
CREATE TABLE media_object (
    id            BIGSERIAL PRIMARY KEY,
    owner_id      BIGINT       NOT NULL,
    bucket        TEXT         NOT NULL,
    object_key    TEXT         NOT NULL,          -- pointer to the blob in S3
    size_bytes    BIGINT       NOT NULL,
    content_type  TEXT         NOT NULL,
    sha256        CHAR(64)     NOT NULL,          -- lets us verify the blob on read
    created_at    TIMESTAMPTZ  NOT NULL DEFAULT now(),
    deleted_at    TIMESTAMPTZ,                    -- soft delete; blob GC runs later
    UNIQUE (bucket, object_key)
);

-- Secondary indexes: the capability object storage does not offer.
CREATE INDEX idx_media_owner_created ON media_object (owner_id, created_at DESC);
CREATE INDEX idx_media_type ON media_object (content_type) WHERE deleted_at IS NULL;

-- A query object storage cannot answer without scanning every key:
SELECT object_key, size_bytes
FROM media_object
WHERE owner_id = 42
  AND content_type = 'image/jpeg'
  AND created_at > now() - interval '7 days'
  AND deleted_at IS NULL
ORDER BY created_at DESC
LIMIT 50;

-- Orphan cleanup: blobs whose rows were soft-deleted over 30 days ago.
SELECT bucket, object_key FROM media_object
WHERE deleted_at < now() - interval '30 days';
```

## Price a small edit in a large object

A report contains 1,024 equal blocks. Replacing the whole object for a one-block change multiplies bytes transferred. Splitting data into chunks trades those bytes for more metadata and consistency work.

```python
block = 64 * 1024
print(1024 * block, block)
print(1024 * block // 128)
```

```text
67108864 65536
524288
```

## Common Interview Questions

- When would you choose object storage over a database, and vice versa?
- How would you design a system that stores petabytes of data but also needs fast lookups by key?
- Explain the metadata-plus-data-in-object-storage pattern. What are its advantages?
- What changed when S3 achieved strong read-after-write consistency?
- How do data lake table formats like Delta Lake and Iceberg bridge the gap between object storage and databases?

## Real-World Examples

- **Netflix (Iceberg + S3)**: Netflix stores petabytes of analytical data as Parquet files on S3, managed by Apache Iceberg for transactional semantics and schema evolution. A metadata catalog (backed by a database) tracks table versions and file manifests, while S3 holds the actual data.
- **Airbnb (Hive Metastore + S3)**: Airbnb's data platform stores raw and processed data on S3 in Parquet format, with the Hive Metastore (backed by MySQL) providing schema and partition metadata. Query engines like Spark and Presto read from S3 using the metastore to locate relevant files.
- **Slack (S3 + DynamoDB)**: Slack uses S3 for storing file uploads and message attachments, with DynamoDB providing the metadata layer (file ownership, permissions, references). This separation allows the file storage to scale independently from the metadata access pattern.

## Review questions

**1. What does the last number compare?**

A whole-object replacement transfers 524,288 times a 128-byte edit in this model.

**2. When should the mutable fields move to a database?**

Frequent conditional edits and indexed lookups favor separate transactional metadata pointing to the bulk object.

## Useful Links

- [Amazon S3 -- What Is Object Storage?](https://aws.amazon.com/s3/faqs/)
- [Lakehouse: A New Generation of Open Platforms (CIDR 2021)](http://cidrdb.org/cidr2021/papers/cidr2021_paper17.pdf)
- [Object Storage -- Wikipedia](https://en.wikipedia.org/wiki/Object_storage)
- [When to Use a Database vs. Object Storage (Google Cloud Architecture)](https://cloud.google.com/architecture/framework/system-design)
- [Delta Lake -- Bringing ACID to Object Storage](https://delta.io/)
