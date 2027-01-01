# Columnar vs Wide-Column Stores

> **TLDR:** Columnar stores organize data by column for analytical query efficiency, while wide-column stores organize data by row key with dynamic columns for high-throughput distributed writes -- they solve fundamentally different problems despite superficially similar names.

## Description

- The terms "columnar" and "wide-column" are frequently confused because both involve columns, but they represent fundamentally different storage paradigms. Columnar databases (ClickHouse, Redshift, BigQuery) store data by column rather than by row, meaning all values for a single column are stored contiguously on disk.
- This layout is optimal for analytical queries that scan large numbers of rows but only need a few columns, because the database reads only the relevant columns from disk, skipping all others entirely.
- Wide-column stores (Cassandra, HBase, Bigtable) are distributed, row-oriented databases where each row is identified by a row key and can have a dynamic set of columns organized into column families. Unlike relational tables, each row can have a different set of columns, added on the fly without schema changes.
- This model was popularized by Google's Bigtable paper (2006) and is optimized for high-throughput writes and sequential key-range scans at massive scale.
- Performance diverges sharply by workload type. Columnar stores shine in read-heavy analytical workloads (OLAP): they enable vectorized execution, SIMD processing, and achieve exceptional compression ratios because similar values within a column compress well together.
- Wide-column stores are optimized for write-heavy operational workloads. Cassandra's LSM-tree storage engine achieves extremely high write throughput by appending data sequentially and deferring compaction. Reads are fast for single-row or range queries within a partition but poor for full-table analytical scans.
- Data modeling also differs considerably. In a columnar store, you model data as wide, flat tables with a fixed schema and run complex SQL aggregations. In a wide-column store, you model data as sparse, dynamic rows where column names themselves can carry meaning.
- Understanding the boundary between these two categories is crucial for system design. Columnar stores are the right choice for ingesting billions of events and running aggregate queries (metrics dashboards, BI). Wide-column stores are more appropriate for writing and reading individual records at massive scale with low latency (IoT sensor data, messaging, user activity tracking).

## Types / Categories

- **Pure Columnar / OLAP Databases (ClickHouse, Redshift, BigQuery):** Designed for analytical workloads with SQL interfaces, batch loading, and aggregate-heavy queries. Store data in compressed columnar format for maximum scan efficiency. Typically not suitable for high-frequency point lookups or transactional writes.
- **Columnar File Formats (Parquet, ORC):** Not databases per se, but columnar storage formats used by data processing frameworks like Spark, Hive, and Presto. They bring columnar benefits (compression, column pruning) to data lake architectures.
- **Bigtable-Derived Wide-Column Stores (HBase, Bigtable):** Follow the original Bigtable model closely with row keys, column families, timestamps, and single-row atomicity. Optimized for sequential scans and write-heavy workloads. Often run on HDFS or GCS.
- **Dynamo-Inspired Wide-Column Stores (Cassandra, ScyllaDB):** Combine wide-column modeling with Dynamo-style consistent hashing, tunable consistency, and masterless architecture. Offer more operational simplicity than HBase while maintaining high write throughput.

## Key Concepts

- **Storage layout:** Columnar stores write all values of a single column contiguously on disk, enabling efficient sequential I/O for analytical queries that read few columns across many rows. Wide-column stores write all columns of a single row together (within a column family), enabling efficient single-row reads and writes. This fundamental layout difference determines which query patterns each system optimizes for.

- **Query patterns:** Columnar stores are built for OLAP queries -- aggregations, groupings, window functions, and full-table scans over specific columns. They support standard SQL and are designed to process massive volumes of data in batch. Wide-column stores are built for OLTP-like patterns -- point lookups by row key, range scans within a partition, and high-throughput sequential writes. They typically use specialized query languages (CQL for Cassandra, scan/get APIs for HBase).

- **Write patterns:** Wide-column stores use LSM-tree-based storage engines that buffer writes in memory (memtable) and flush them sequentially to disk (SSTables), achieving extremely high write throughput with minimal disk I/O per write. Columnar stores are typically optimized for bulk loading -- they perform best when data is loaded in large batches rather than individual inserts, because columnar organization requires sorting and compressing data by column during ingestion.

- **Data modeling:** In columnar stores, schemas are predefined and relatively rigid -- every row in a table has the same columns. Denormalization into wide, flat tables is common for query performance. In wide-column stores, each row can have a different set of columns, and the column name itself can be a data point (e.g., a timestamp, a tag name). This sparse, dynamic model is powerful for time-series data, graph adjacency lists, and any domain where entities have highly variable attributes.

- **Compression:** Columnar stores achieve exceptional compression ratios (often 10:1 or higher) because values within a single column tend to have low cardinality or follow predictable patterns -- dictionary encoding, run-length encoding, and delta encoding are highly effective. Wide-column stores also compress data (Cassandra supports LZ4, zstd, Snappy), but the compression is row-oriented and less effective because adjacent bytes come from different columns with different data types.

- **Examples and ecosystem:** Columnar store examples include ClickHouse (open source, fastest for analytics), Amazon Redshift (managed, SQL-first), Google BigQuery (serverless, petabyte-scale), and Apache Druid (real-time analytics). Wide-column store examples include Apache Cassandra (masterless, tunable consistency), Google Bigtable (managed, GCP-native), Apache HBase (Hadoop ecosystem), and ScyllaDB (C++ rewrite of Cassandra for lower latency).

- **Compaction and maintenance:** Wide-column stores require background compaction processes that merge and clean up SSTables, which can impact performance if not tuned properly. Columnar stores require partition management and vacuuming for optimal query performance. Understanding these maintenance operations is important for production deployments.

## Diagram

The same table is laid out by column in a columnar store for scans and by partition key with clustered rows in a wide-column store for fast keyed writes.

```mermaid
flowchart LR
    subgraph COL["Columnar store (analytics)"]
        direction TB
        C1["file: user_id<br/>1, 2, 3, 4"]
        C2["file: country<br/>IN, IN, US, US"]
        C3["file: amount<br/>10, 20, 30, 40"]
    end
    subgraph WIDE["Wide-column store (Cassandra)"]
        direction TB
        P1["partition key: user_1<br/>t1:login, t2:buy, t3:logout"]
        P2["partition key: user_2<br/>t1:login, t2:view"]
    end
    Q1["SUM(amount) GROUP BY country"] --> C2
    Q1 --> C3
    Q2["Write event for user_1"] --> P1
```

## Sample Code

This CQL and SQL pair shows a wide-column table modelled for a keyed time series next to a columnar-style analytical query.

```sql
-- Wide-column (Cassandra CQL): partition key groups a user's events together,
-- clustering column keeps them sorted on disk by time (newest first).
CREATE TABLE events_by_user (
    user_id    uuid,
    event_time timestamp,
    event_type text,
    amount     decimal,
    PRIMARY KEY ((user_id), event_time)
) WITH CLUSTERING ORDER BY (event_time DESC);

-- Fast: single-partition read, contiguous on disk
SELECT * FROM events_by_user
WHERE user_id = 7c1f2f0e-0b6e-4a39-9d2e-1f5d6b1c9a11
  AND event_time > '2025-01-01'
LIMIT 20;

-- Columnar (ClickHouse): only the referenced columns are read from disk
CREATE TABLE events (
    user_id    UUID,
    event_time DateTime,
    country    LowCardinality(String),   -- dictionary-encoded, compresses well
    amount     Decimal(12, 2)
) ENGINE = MergeTree
ORDER BY (country, event_time);

SELECT country, sum(amount) AS revenue    -- scans just 2 of 4 columns
FROM events
WHERE event_time >= today() - 30
GROUP BY country;
```

## Compare two physical access paths

A telemetry report sums one eight-byte field over one million records. A device screen fetches the most recent 60 complete records for one key. Compare idealized bytes before compression and indexing.

```python
width, fields = 8, 20
print(1_000_000 * width, 1_000_000 * fields * width)
print(60 * fields * width)
```

```text
8000000 160000000
9600
```

## Common Interview Questions

- **What is the difference between a columnar database and a wide-column store?** A columnar database stores data by column for analytical query efficiency (scan few columns across many rows). A wide-column store stores data by row with dynamic columns for operational workloads (read/write individual rows at scale). Despite the similar names, they serve different workloads: OLAP vs OLTP.

- **When would you use Cassandra vs ClickHouse?** Use Cassandra when you need high write throughput for operational data (logging, IoT, messaging) with low-latency point reads and the ability to scale writes linearly by adding nodes. Use ClickHouse when you need to run fast analytical queries over large volumes of data (metrics dashboards, business intelligence) and your write pattern is batch-oriented.

- **How does Cassandra's partition key affect query performance?** Cassandra uses the partition key to determine which node stores a row and organizes data within a partition by clustering columns. Queries that specify the full partition key are fast (single-node lookup). Queries that scan across partitions are slow and should be avoided. This is why data modeling in Cassandra starts with query patterns -- you design partition keys to support your most common queries.

- **Why do columnar stores compress data so much better than row stores?** In a columnar store, adjacent values on disk belong to the same column and thus have the same data type and often similar values (e.g., a "country" column might have millions of rows with only 200 distinct values). This homogeneity enables highly effective compression algorithms like dictionary encoding and run-length encoding. In a row store, adjacent bytes come from different columns with different types, limiting compression effectiveness.

## Real-World Examples

- **Discord uses Cassandra** to store billions of messages. Each message is written once and read many times, and the access pattern is primarily "fetch recent messages for a channel" -- a perfect fit for Cassandra's partition-key-based model where channel_id is the partition key and message timestamp is the clustering column. Cassandra's write throughput handles Discord's massive message volume, and its range scan within a partition efficiently serves the "load more messages" scroll pattern.

- **Cloudflare uses ClickHouse** for its analytics platform, which processes trillions of events per day. ClickHouse's columnar storage enables Cloudflare to run sub-second analytical queries over petabytes of HTTP request logs, DNS queries, and security events. The compression ratio (often exceeding 10:1) keeps storage costs manageable at this scale, and ClickHouse's vectorized query engine processes billions of rows per second on commodity hardware.

- **Spotify uses Google Bigtable** to store and serve personalized recommendations and listening history. Bigtable's wide-column model allows Spotify to store variable-length feature vectors alongside user data in a single row, with column qualifiers representing different feature types. The low-latency single-row reads enable real-time recommendation serving for hundreds of millions of users.

## Review questions

**1. Why favor columnar storage for the report?**

The scan can skip nineteen unneeded fields and aggregate the selected vector.

**2. How would a wide-column layout serve the screen?**

Partition by device and bounded time bucket, then order by event time for a short range read.

## Useful Links

- [Apache Cassandra Documentation](https://cassandra.apache.org/doc/latest/)
- [Google Bigtable Paper (2006)](https://research.google/pubs/pub27898/)
- [ClickHouse Documentation](https://clickhouse.com/docs/)
- [Wikipedia: Wide-column store](https://en.wikipedia.org/wiki/Wide-column_store)
- [Apache HBase Reference Guide](https://hbase.apache.org/book.html)
