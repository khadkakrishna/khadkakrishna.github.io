# Week 3 — Data Warehousing & Cloud Data Platforms

> **Theme:** Master modern cloud data warehouse/lakehouse platforms and storage architectures  
> **Schedule:** 8 hours/day, Monday–Friday | Weekend project sessions  
> **Tools needed:** Snowflake trial account, Databricks Community Edition, GCP free tier (BigQuery), Apache Spark (local), AWS free tier (optional)

---

## Day 11 (Mon) — Data Warehouse Architecture & Modern Paradigms

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** Traditional data warehouse architecture — source systems → ETL → staging area → ODS → enterprise data warehouse → data marts → BI tools. Understand each layer's purpose. Inmon's Corporate Information Factory vs. Kimball's dimensional bus architecture. |
| **Hour 2** | 60 min | **Theory:** Data lake architecture — schema-on-read vs. schema-on-write. Data lake zones: landing/raw → cleansed → curated → consumption. Challenges: data swamp, governance, ACID limitations on object storage. Hadoop ecosystem history and why it declined. |
| **Hour 3** | 60 min | **Theory:** Data lakehouse architecture — combining the best of data lakes and data warehouses. Key features: ACID transactions on data lakes, schema enforcement, BI support directly on lake data. Technologies: Delta Lake, Apache Iceberg, Apache Hudi. How lakehouses solve the "two-tier" architecture problem. |
| **Hour 4** | 60 min | **Theory:** Lambda vs. Kappa architecture. Lambda: batch layer + speed layer + serving layer — when to use (complex analytics + real-time). Kappa: single streaming layer reprocesses everything — simpler but requires replayable streams. Decision criteria: latency requirements, data volume, team complexity tolerance. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Draw detailed architecture diagrams for all four paradigms (traditional DW, data lake, lakehouse, Lambda/Kappa) using draw.io. For each, specify: data flow, technologies at each layer, latency characteristics, cost model. |
| **Hour 6** | 60 min | **Hands-on:** Design a Lambda architecture for an IoT smart factory. Batch path: sensors → S3 → Spark batch (hourly) → warehouse. Speed path: sensors → Kafka → Spark Streaming → real-time dashboard. Serving layer: merge batch + real-time views. Define the merging strategy. |
| **Hour 7** | 60 min | **Hands-on:** Design a Kappa architecture for the same IoT use case. Single path: sensors → Kafka (with long retention) → Flink → serving layer. Compare: how would you reprocess historical data? What changes if requirements shift? Document trade-offs vs. Lambda. |
| **Hour 8** | 60 min | **Practice & Review:** Read "Fundamentals of Data Engineering" Ch. 4–5 (Choosing Technologies, Data Generation). Create a comparison matrix: Traditional DW vs. Data Lake vs. Lakehouse — evaluate on 10 criteria (ACID, schema flexibility, cost, governance, etc.). |

### Resources
- 📖 *Fundamentals of Data Engineering* — Ch. 4–5 (Reis & Housley)
- 📖 *Designing Data-Intensive Applications* — Ch. 3, 10, 11
- 🎥 [Data Lakehouse Explained — Databricks](https://www.youtube.com/results?search_query=databricks+lakehouse+architecture+explained) — YouTube
- 🔗 [Lambda Architecture — Nathan Marz](http://nathanmarz.com/blog/how-to-beat-the-cap-theorem.html)
- 🔗 [Kappa Architecture — Jay Kreps](https://www.oreilly.com/radar/questioning-the-lambda-architecture/)
- 📝 [Draw.io](https://app.diagrams.net/) — Free diagramming tool

---

## Day 12 (Tue) — Snowflake Deep Dive

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** Snowflake architecture — three layers: (1) Cloud Services (query parsing, optimization, metadata, access control), (2) Query Processing (virtual warehouses — independent compute clusters), (3) Database Storage (micro-partitions in cloud object storage). Separation of storage and compute. Multi-cluster shared data architecture. |
| **Hour 2** | 60 min | **Theory:** Snowflake storage internals — micro-partitions (50–500MB compressed, columnar format). Automatic clustering and clustering keys. Data pruning via min/max metadata. Understanding the query profile in Snowflake UI. |
| **Hour 3** | 60 min | **Theory:** Snowflake advanced features — Time Travel (up to 90 days), Fail-safe (7 days, Snowflake-managed), zero-copy cloning, data sharing (secure shares, data marketplace, data exchange). Snowflake Streams (change tracking/CDC) and Tasks (scheduling). Snowpipe for continuous auto-ingestion from S3/GCS/Azure Blob. |
| **Hour 4** | 60 min | **Theory:** Snowflake cost optimization — warehouse sizing (XS to 6XL), auto-suspend and auto-resume, multi-cluster warehouses (scaling policy: standard vs. economy). Resource monitors and budgets. Query acceleration service. Storage costs: active vs. Time Travel vs. Fail-safe. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Set up a Snowflake 30-day trial account. Create a database and schema. Load the TPC-H dataset (Snowflake sample data: `SNOWFLAKE_SAMPLE_DATA.TPCH_SF1`). Explore the data using Snowsight worksheets. |
| **Hour 6** | 60 min | **Hands-on:** Virtual warehouse experiments. Create warehouses of different sizes (XS, S, M). Run the same complex query on each — compare execution time and credits consumed. Set up auto-suspend (60s) and auto-resume. Create a multi-cluster warehouse with scaling policy. |
| **Hour 7** | 60 min | **Hands-on:** Time Travel and cloning. (1) Create a table, insert data, update rows, then query AS OF a past timestamp. (2) UNDROP a deleted table. (3) Create a zero-copy clone of a database for development. (4) Set up a Stream on a table to capture CDC changes. Create a Task to process stream data every 5 minutes. |
| **Hour 8** | 60 min | **Hands-on:** Data sharing exercise. Create a secure share with sample data. Set up a reader account (or use a second trial). Query shared data from the consumer side. Explore the Snowflake Marketplace — browse and mount a free dataset. Write 5 analytical queries using the query profile to understand execution. |

### Resources
- 📖 *Snowflake: The Definitive Guide* — Joyce Kay Avila (O'Reilly)
- 🔗 [Snowflake Documentation](https://docs.snowflake.com/)
- 🔗 [Snowflake Free Trial](https://signup.snowflake.com/)
- 🎥 [Snowflake Architecture Deep Dive](https://www.youtube.com/results?search_query=snowflake+architecture+deep+dive) — YouTube
- 🔗 [SnowPro Core Study Guide](https://learn.snowflake.com/en/certifications/snowpro-core/)
- 📝 Practice: [Snowflake Hands-on Essentials](https://learn.snowflake.com/en/courses/) — Free on Snowflake University

---

## Day 13 (Wed) — Databricks & Lakehouse Architecture

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** Databricks platform overview — workspace, clusters, notebooks, jobs. Databricks Runtime (DBR) and Photon engine. Databricks SQL (serverless SQL warehouse). Unity Catalog for unified governance. |
| **Hour 2** | 60 min | **Theory:** Delta Lake deep dive — open-source storage layer on top of Parquet. ACID transactions via transaction log (_delta_log). Key features: time travel (versioning), schema enforcement (reject bad writes), schema evolution (mergeSchema), audit history. DML operations: UPDATE, DELETE, MERGE on data lake files. |
| **Hour 3** | 60 min | **Theory:** Delta Lake performance — Z-ordering (multi-dimensional clustering for co-locating related data), data skipping via file-level statistics, OPTIMIZE command (bin-packing small files), vacuum for cleaning old files. Liquid clustering (next-gen clustering replacing Z-ordering + partitioning). Change Data Feed (CDF) for downstream CDC. |
| **Hour 4** | 60 min | **Theory:** Unity Catalog — three-level namespace (catalog.schema.table), data lineage tracking, column-level access control, row-level security with row filters, data masking policies. Comparison with Snowflake's governance model. Delta Sharing: open protocol for secure data sharing across platforms. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Sign up for Databricks Community Edition (free). Create a cluster. Upload a CSV dataset (NYC taxi trips or similar). Create a Delta table from the CSV using PySpark. Explore the Delta table: `DESCRIBE HISTORY`, `DESCRIBE DETAIL`. |
| **Hour 6** | 60 min | **Hands-on:** Delta Lake DML operations. (1) INSERT new records, (2) UPDATE records matching a condition, (3) DELETE records, (4) MERGE (upsert) — new records insert, existing records update. After each operation, check the transaction log and version history. |
| **Hour 7** | 60 min | **Hands-on:** Time travel and optimization. (1) Query a past version: `SELECT * FROM table VERSION AS OF 3`. (2) Restore a table to a previous version. (3) Run OPTIMIZE to compact small files. (4) Apply Z-ORDER on frequently filtered columns. (5) Run VACUUM to clean up old files. Compare query performance before/after Z-ordering. |
| **Hour 8** | 60 min | **Practice & Review:** Build a mini medallion architecture in Databricks: Bronze (raw CSV ingestion) → Silver (cleaned, deduplicated, typed Delta table) → Gold (aggregated business metrics). Write the transformation logic in PySpark. Document the architecture. |

### Resources
- 📖 *Delta Lake: The Definitive Guide* — Denny Lee et al. (O'Reilly, free on Databricks)
- 🔗 [Databricks Community Edition](https://community.cloud.databricks.com/)
- 🔗 [Delta Lake Documentation](https://docs.delta.io/)
- 🎥 [Delta Lake Deep Dive](https://www.youtube.com/results?search_query=delta+lake+deep+dive+databricks) — YouTube
- 🔗 [Databricks Academy](https://www.databricks.com/learn) — Free courses
- 📝 [Delta Lake Quick Start](https://docs.delta.io/latest/quick-start.html)

---

## Day 14 (Thu) — BigQuery & Redshift

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** BigQuery architecture — serverless, separated storage (Capacitor columnar format) and compute (Dremel execution engine). Slots: units of computation. How BigQuery executes queries: query stages, shuffle, workers. Colossus distributed file system. Jupiter network. |
| **Hour 2** | 60 min | **Theory:** BigQuery advanced features — nested and repeated fields (STRUCT, ARRAY), partitioned tables (ingestion-time, column-based: DATE/TIMESTAMP/INTEGER), clustered tables (up to 4 columns). BigQuery ML (train models with SQL). BigQuery BI Engine (in-memory acceleration). Materialized views with smart tuning. Pricing: on-demand vs. flat-rate slots. |
| **Hour 3** | 60 min | **Theory:** Amazon Redshift architecture — massively parallel processing (MPP), leader node + compute nodes. Node types: RA3 (managed storage), DC2 (dense compute). Distribution styles: KEY, EVEN, ALL, AUTO. Sort keys: compound vs. interleaved. Redshift Spectrum: query S3 data directly. Redshift Serverless. |
| **Hour 4** | 60 min | **Theory:** Redshift performance tuning — distribution key selection (large table joins), sort key selection (range-filtered columns), workload management (WLM) queues, concurrency scaling, result caching. VACUUM and ANALYZE commands. Comparison: BigQuery vs. Redshift vs. Snowflake — pricing, performance, ease of use. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Set up GCP free tier. Open BigQuery console. Query public datasets: `bigquery-public-data.new_york_taxi_trips.tlc_yellow_trips_2022`. Write analytical queries. Examine the query execution plan (Execution Details tab). Note bytes processed and slot time. |
| **Hour 6** | 60 min | **Hands-on:** BigQuery optimization. (1) Create a partitioned table by pickup_datetime (DATE). (2) Add clustering by PULocationID. (3) Compare query performance and bytes scanned: unpartitioned vs. partitioned vs. partitioned+clustered. (4) Use nested/repeated fields: model a customer with an ARRAY of order STRUCTs. |
| **Hour 7** | 60 min | **Hands-on:** BigQuery advanced queries. (1) Write queries with UNNEST for nested arrays, (2) Use APPROX_COUNT_DISTINCT for large-scale cardinality, (3) Create a scheduled query that materializes daily summaries, (4) Use BigQuery ML to train a simple linear regression model on taxi fare prediction. |
| **Hour 8** | 60 min | **Practice & Review:** Create a detailed comparison document: Snowflake vs. BigQuery vs. Redshift vs. Databricks. Compare on: architecture, pricing model, performance characteristics, ecosystem, governance, ease of use, best fit scenarios. Include a decision flowchart for choosing between them. |

### Resources
- 📖 *Google BigQuery: The Definitive Guide* — Valliappa Lakshmanan & Jordan Tigani (O'Reilly)
- 🔗 [BigQuery Documentation](https://cloud.google.com/bigquery/docs)
- 🔗 [BigQuery Public Datasets](https://cloud.google.com/bigquery/public-data)
- 🔗 [Redshift Documentation](https://docs.aws.amazon.com/redshift/)
- 🎥 [BigQuery Under the Hood](https://www.youtube.com/results?search_query=bigquery+architecture+under+the+hood) — YouTube
- 🎥 [Redshift Performance Tuning](https://www.youtube.com/results?search_query=amazon+redshift+performance+tuning) — YouTube
- 📝 [GCP Free Tier](https://cloud.google.com/free)

---

## Day 15 (Fri) — Data Lake Design Patterns & Open Table Formats

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** Data lake storage patterns — medallion architecture deep dive. Bronze layer: raw ingestion (append-only, preserve source format, add metadata columns: ingestion_timestamp, source_system, batch_id). Silver layer: cleaned, conformed, deduplicated, typed, business keys resolved. Gold layer: business-level aggregates, feature tables, reporting datasets. |
| **Hour 2** | 60 min | **Theory:** File formats comparison. **Parquet:** columnar, compressed, schema embedded, best for analytics. **ORC:** columnar, optimized for Hive, ACID support. **Avro:** row-based, schema evolution, best for streaming/Kafka. **CSV/JSON:** human-readable but inefficient. Deep dive into Parquet internals: row groups, column chunks, pages, encoding (dictionary, RLE, delta), predicate pushdown, projection pushdown. |
| **Hour 3** | 60 min | **Theory:** Apache Iceberg deep dive — open table format for data lakes. Features: hidden partitioning (no need for partition columns in queries), partition evolution (change partitioning without rewriting data), schema evolution (add/rename/drop columns safely), time travel and rollback. Snapshot isolation and optimistic concurrency. Iceberg metadata: manifest lists → manifests → data files. |
| **Hour 4** | 60 min | **Theory:** Apache Hudi vs. Delta Lake vs. Iceberg — detailed comparison. Hudi: record-level upserts (Copy-on-Write vs. Merge-on-Read), incremental queries. Delta Lake: transaction log, strong Spark integration. Iceberg: engine-agnostic, hidden partitioning. Convergence trends: Delta UniForm, Iceberg REST catalog. Storage layout strategies: Hive-style partitioning, object storage prefix design for avoiding hot spots. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Set up PySpark locally. Create Parquet files from a large CSV dataset. Experiment with compression codecs (snappy, gzip, zstd) — compare file sizes and read speeds. Demonstrate predicate pushdown: read only specific row groups. Use `pyarrow` to inspect Parquet metadata (row groups, statistics). |
| **Hour 6** | 60 min | **Hands-on:** Implement a medallion architecture using Delta Lake on local Spark. Bronze: read raw JSON files, add ingestion metadata, write as Delta. Silver: clean nulls, cast types, deduplicate, add surrogate keys, write as Delta. Gold: aggregate daily revenue, customer metrics, write as Delta. |
| **Hour 7** | 60 min | **Hands-on:** Apache Iceberg hands-on. Set up Spark with Iceberg catalog (local). Create an Iceberg table with hidden partitioning (partition by month from a timestamp column). Perform schema evolution: add a new column, rename a column. Query time travel across snapshots. Demonstrate partition evolution: change from monthly to daily partitioning without data rewrite. |
| **Hour 8** | 60 min | **Practice & Review:** Design a storage layout for a multi-petabyte data lake. Decisions: (1) Partitioning strategy by date + region, (2) File sizing (target 128MB–1GB), (3) Compaction strategy, (4) Retention and lifecycle policies, (5) Catalog choice (Iceberg REST catalog vs. Hive Metastore vs. AWS Glue). Document everything. |

### Resources
- 📖 *Apache Iceberg: The Definitive Guide* — Tomer Shiran et al. (O'Reilly)
- 📖 *Delta Lake: The Definitive Guide* — Denny Lee et al.
- 🎥 [Apache Iceberg — A Table Format for Huge Analytic Datasets](https://www.youtube.com/results?search_query=apache+iceberg+table+format+explained) — YouTube
- 🔗 [Apache Iceberg Documentation](https://iceberg.apache.org/docs/latest/)
- 🔗 [Parquet Format Specification](https://parquet.apache.org/documentation/latest/)
- 🔗 [Delta Lake vs. Iceberg vs. Hudi](https://www.onehouse.ai/blog/apache-hudi-vs-delta-lake-vs-apache-iceberg-lakehouse-feature-comparison)
- 📝 Practice: Convert a CSV data lake (5+ tables) to Iceberg format with proper partitioning

---

## Weekend — Review & Capstone Mini-Project

### Saturday (4–6 hours) — Build

**Project: Design a Data Lakehouse Architecture for a Fintech Company**

| Time Block | Activity |
|------------|----------|
| **Hours 1–2** | Requirements definition: The fintech company processes 10M transactions/day across payments, lending, and investments. Define requirements: real-time fraud scoring (<100ms), daily regulatory reports, ad-hoc analytics, 7-year data retention (regulatory), PII handling. Identify data sources: payment gateway, banking APIs, KYC system, market data feeds. |
| **Hours 3–4** | Architecture design: Draw the complete architecture. Ingestion: Kafka for streaming, batch file drops for partner data. Storage: S3 with Iceberg tables (medallion architecture). Processing: Spark for batch, Flink for streaming. Transformation: dbt on Snowflake/Databricks. Serving: Snowflake for BI, Redis for low-latency serving, Pinot for real-time OLAP. |
| **Hours 5–6** | Implementation (partial): Implement the Bronze → Silver → Gold pipeline using PySpark + Delta Lake. Generate synthetic fintech transaction data (Python/Faker). Bronze: raw transactions. Silver: validated, enriched with currency conversion. Gold: daily P&L, customer lifetime value, fraud metrics. |

### Sunday (3–4 hours) — Document & Review

| Time Block | Activity |
|------------|----------|
| **Hours 1–2** | Documentation: Write an Architecture Decision Record (ADR) for each technology choice. Include: context, decision, consequences, alternatives considered. Create cost estimates for the platform (compute, storage, data transfer). |
| **Hours 3–4** | Week 3 retrospective. Can you explain Snowflake's micro-partition architecture? Delta Lake transaction log? Iceberg hidden partitioning? BigQuery slot-based execution? If not, revisit those topics. Prepare for Week 4: install Docker, Airflow, dbt. |

---

## Week 3 Checklist

- [ ] Can explain traditional DW, data lake, lakehouse, Lambda, and Kappa architectures
- [ ] Set up and used Snowflake: warehouses, Time Travel, Streams, Tasks, data sharing
- [ ] Understand Delta Lake: ACID transactions, Z-ordering, OPTIMIZE, VACUUM
- [ ] Can query BigQuery public datasets efficiently with partitioning and clustering
- [ ] Understand Redshift distribution styles and sort keys
- [ ] Can compare Parquet, ORC, Avro file formats and choose appropriately
- [ ] Understand Apache Iceberg: hidden partitioning, schema evolution, time travel
- [ ] Implemented a medallion architecture (Bronze → Silver → Gold)
- [ ] Completed the fintech lakehouse architecture capstone
- [ ] Created a cloud data platform comparison document

---

## Estimate scan savings from pruning

A warehouse stores daily file groups with minimum and maximum dates. A half-open query for days 4 through 6 can skip groups entirely outside that interval. Boundary groups may contain nonmatching rows and still require reading.

```python
groups = [(1, 3, 80), (4, 5, 60), (6, 9, 100)]
read = [mb for low, high, mb in groups if high >= 4 and low < 7]
print(sum(read), sum(mb for _, _, mb in groups))
```

```text
160 240
```

## Scenario-Based Interview Questions — Week 3

### Q1. Your Snowflake data warehouse has 50 analysts running ad-hoc queries and 3 automated ETL pipelines. The analysts complain that their queries are slow when ETL is running. How do you solve this?

**Answer:** Snowflake's core advantage is **separation of compute** — create separate virtual warehouses for different workloads:

1. **Create dedicated warehouses:**
   - `WH_ETL` (Medium, auto-suspend 60s) — for scheduled pipelines, predictable workload.
   - `WH_ANALYTICS` (Small, multi-cluster scaling 1–3, auto-suspend 300s) — for analysts, bursty workload.
   - `WH_DATA_SCIENCE` (Large, auto-suspend 120s) — for heavy ML/notebook queries.

2. **Assign roles to warehouses:**

   ```sql
   GRANT USAGE ON WAREHOUSE WH_ANALYTICS TO ROLE ANALYST;
   GRANT USAGE ON WAREHOUSE WH_ETL TO ROLE ETL_SERVICE;
   ```

3. **Multi-cluster warehouse** for analysts: set `MIN_CLUSTER_COUNT = 1`, `MAX_CLUSTER_COUNT = 3`, scaling policy = `STANDARD`. Snowflake auto-scales when query queuing is detected.

4. **Resource monitors:** Set credit limits per warehouse to control costs:

   ```sql
   CREATE RESOURCE MONITOR rm_analytics WITH CREDIT_QUOTA = 100
   TRIGGERS ON 80 PERCENT DO NOTIFY ON 100 PERCENT DO SUSPEND;
   ALTER WAREHOUSE WH_ANALYTICS SET RESOURCE_MONITOR = rm_analytics;
   ```

**Key insight:** In Snowflake, compute contention is solved by architecture (separate warehouses), not by tuning parameters. This is fundamentally different from on-prem databases where one server serves all workloads.

---

### Q2. You're loading 500GB of CSV files daily into Snowflake from S3. Currently using a scheduled COPY command that takes 2 hours. The business wants near-real-time data (< 15 minutes latency). What's your approach?

**Answer:** Replace batch COPY with **Snowpipe** for continuous auto-ingestion:

1. **Set up Snowpipe:**

   ```sql
   CREATE PIPE my_pipe AUTO_INGEST = TRUE AS
   COPY INTO raw.events FROM @my_s3_stage
   FILE_FORMAT = (TYPE = 'CSV' SKIP_HEADER = 1 FIELD_OPTIONALLY_ENCLOSED_BY = '"');
   ```

2. **Configure S3 event notifications:** S3 → SQS notification → Snowpipe. When new files land in S3, Snowpipe automatically detects and loads them within 1–2 minutes.

3. **File sizing optimization:** Snowpipe works best with files between 100–250MB. If source files are too small (1MB each), they cause per-file overhead. If too large (10GB), latency increases. Configure the upstream process to batch into optimal file sizes.

4. **Alternative for sub-minute latency:** If 1–2 minutes isn't fast enough:
   - Use **Snowflake Streams + Tasks:** Create a Stream on the raw table to capture changes, and a Task that runs every 1 minute to process new data into the Silver/Gold layers.
   - For true real-time: use **Kafka → Snowflake Kafka Connector** — writes micro-batches to Snowflake every 10–30 seconds.

5. **Cost consideration:** Snowpipe uses serverless compute (billed per-second, separate from warehouses). For 500GB/day, this is typically cheaper than running a dedicated warehouse for 2 hours.

---

### Q3. A business analyst runs a query in BigQuery that scans 5TB of data and costs $25 (at $5/TB). The query only needs data from January 2024. How do you reduce the cost?

**Answer:** The table is not partitioned or the analyst isn't filtering on the partition column. Systematic cost reduction:

1. **Partition the table:**

   ```sql
   CREATE TABLE dataset.events
   PARTITION BY DATE(event_timestamp)
   CLUSTER BY user_id, event_type
   AS SELECT * FROM dataset.events_unpartitioned;
   ```
   Now `WHERE event_timestamp BETWEEN '2024-01-01' AND '2024-01-31'` only scans January partitions. 5TB → ~400GB (1/12th). Cost: $25 → ~$2.

2. **Cluster the table:** Clustering by frequently filtered columns (user_id, event_type) further reduces bytes scanned within each partition.

3. **Use preview features:** Before running expensive queries, estimate cost:

   ```sql
   -- Dry run (no cost): shows bytes that would be scanned
   SELECT * FROM dataset.events WHERE ... -- run with "Dry Run" enabled in UI
   ```

4. **Require partition filters:** Prevent full table scans:

   ```sql
   ALTER TABLE dataset.events SET OPTIONS (require_partition_filter = true);
   ```
   Now queries without a partition filter fail with an error.

5. **Materialized views** for repeated queries:

   ```sql
   CREATE MATERIALIZED VIEW dataset.monthly_summary AS
   SELECT DATE_TRUNC(event_timestamp, MONTH) AS month, COUNT(*) AS events
   FROM dataset.events GROUP BY 1;
   ```
   BigQuery automatically uses the materialized view even if the analyst queries the base table.

6. **Switch to flat-rate pricing** if query volume is high: reserved slots ($2,000/month for 100 slots) instead of on-demand ($5/TB).

---

### Q4. You're designing a data lakehouse. The team debates between Apache Iceberg and Delta Lake. What factors drive your decision?

**Answer:**

| Factor | Delta Lake | Apache Iceberg |
|--------|-----------|----------------|
| **Engine lock-in** | Strongest with Spark/Databricks. Other engines (Trino, Flink) have improving but less mature support. | Engine-agnostic by design. First-class support in Spark, Trino, Flink, Dremio, Snowflake, BigQuery. |
| **Partitioning** | Hive-style explicit partitioning. Users must include partition columns in queries. | **Hidden partitioning** — define partition spec once, queries don't need to know about it. Partition evolution without rewriting data. |
| **Schema evolution** | Schema enforcement + merge. Adding columns is easy. | Full schema evolution: add, rename, drop, reorder columns. More flexible. |
| **Time travel** | Via transaction log versioning. | Via snapshot-based versioning with efficient snapshot expiration. |
| **Ecosystem** | Databricks ecosystem, Unity Catalog, Delta Sharing. Large community. | Open governance (Apache Foundation), no single vendor. Growing rapidly. |
| **Concurrency** | Optimistic concurrency via transaction log in cloud storage. | Optimistic concurrency. Better catalog-level locking with REST catalog. |

**My decision framework:**
- **Using Databricks heavily?** → Delta Lake (native, best integration, Photon engine optimization).
- **Multi-engine environment (Spark + Trino + Flink)?** → Iceberg (engine-agnostic is critical).
- **Need partition evolution?** → Iceberg (unique advantage).
- **Snowflake as consumer?** → Iceberg (native Iceberg table support in Snowflake).

**Convergence trend:** Delta Lake's UniForm feature writes Iceberg metadata alongside Delta metadata, enabling both formats from the same table. The choice is becoming less binary.

---

### Q5. Your company has a 10TB fact table in Redshift. Queries filtering by `customer_id` are fast, but queries filtering by `order_date` are slow. The table uses `customer_id` as the distribution key and has no sort key. What do you change?

**Answer:** The issue is twofold: distribution style and missing sort key.

**Current state:**
- `DISTSTYLE KEY (customer_id)`: Data is distributed across nodes by customer_id. Queries filtering by customer_id can target specific nodes. But `order_date` queries must scan all nodes because dates are spread across all nodes.
- No sort key: Data is unsorted within each node, so even date range queries can't skip blocks.

**Fix:**

1. **Add a sort key on `order_date`:**

   ```sql
   CREATE TABLE fact_orders_new
   DISTSTYLE KEY DISTKEY(customer_id)
   COMPOUND SORTKEY(order_date, customer_id)
   AS SELECT * FROM fact_orders;
   ```
   - Sort key enables **zone map filtering**: Redshift stores min/max metadata per 1MB block. With data sorted by date, blocks have tight date ranges, and date filters skip most blocks.
   - Compound sort key `(order_date, customer_id)` optimizes queries filtering by date (primary) and customer (secondary).

2. **Consider INTERLEAVED sort key** if both columns are filtered equally often:

   ```sql
   INTERLEAVED SORTKEY(order_date, customer_id)
   ```
   But interleaved sort keys are slower to maintain (VACUUM REINDEX needed) and less efficient for single-column range scans.

3. **Alternative — change distribution style if customer_id joins aren't common:**
   If the main access pattern is date-range queries (not customer joins), switch to:

   ```sql
   DISTSTYLE EVEN  -- or DISTSTYLE AUTO
   SORTKEY(order_date)
   ```

4. **After creating the new table:** Run `VACUUM FULL` and `ANALYZE` to ensure sort order and statistics are optimal.

---

### Q6. You implement a medallion architecture (Bronze → Silver → Gold). A data quality issue is found in the Gold layer. How do you trace it back to the source and fix it?

**Answer:** This is a **data lineage and debugging** exercise:

**Step 1 — Identify the issue in Gold:**
The Gold table `fct_daily_revenue` shows negative revenue for a specific date. Examine the data:
```sql
SELECT * FROM gold.fct_daily_revenue WHERE revenue < 0 AND date = '2024-03-15';
```

**Step 2 — Trace to Silver:**
Gold is built from Silver tables. Check the dbt lineage graph or data catalog to find upstream models. Query the Silver table:
```sql
SELECT * FROM silver.orders WHERE order_date = '2024-03-15' AND amount < 0;
```
Found: 500 orders with negative amounts. Are these returns/refunds (valid) or data errors?

**Step 3 — Trace to Bronze:**
Query the Bronze layer (raw, unmodified):
```sql
SELECT * FROM bronze.raw_orders WHERE order_date = '2024-03-15' AND amount < 0;
```
Result: The negative amounts exist in the raw data. This is NOT a transformation bug — it's a source data issue.

**Step 4 — Trace to source:**
Check with the source system team. Discovery: a deployment on March 15 introduced a bug that stored refund amounts as negative transaction amounts in the same table (instead of a separate refunds table).

**Fix:**
1. **Immediate:** Add a Silver-layer transformation that separates refunds from sales:

   ```sql
   CASE WHEN amount < 0 THEN 'refund' ELSE 'sale' END AS transaction_type
   ```
2. **Gold layer:** Adjust `fct_daily_revenue` to handle refunds:

   ```sql
   SUM(CASE WHEN transaction_type = 'sale' THEN amount ELSE 0 END) AS gross_revenue,
   SUM(CASE WHEN transaction_type = 'refund' THEN ABS(amount) ELSE 0 END) AS refunds,
   gross_revenue - refunds AS net_revenue
   ```
3. **Prevention:** Add a data quality check at Bronze→Silver: alert if negative amounts exceed 5% of daily transactions (anomaly detection).

**Key principle:** The Bronze layer is immutable and preserves raw data — you can always trace back. Never modify Bronze data. All fixes happen in Silver/Gold transformations.

---

### Q7. Your data lake on S3 has 50,000 small files (1–5MB each) in a single partition. Spark queries on this partition are very slow. Why, and how do you fix it?

**Answer:** This is the **small file problem** — one of the most common data lake performance issues.

**Why it's slow:**
- Spark creates one task per file. 50,000 files = 50,000 tasks. The overhead of scheduling, launching, and coordinating 50,000 tasks far exceeds the time to process the actual data.
- Each file read requires a separate S3 API call (ListObjects + GetObject). S3 API calls have ~50ms latency each. 50,000 × 50ms = 2,500 seconds just for API calls.
- The Spark driver bottlenecks on task scheduling with this many tasks.

**Fixes:**

1. **Compaction (immediate fix):**

   ```python
   # Read all small files and write as fewer large files
   df = spark.read.parquet("s3://bucket/data/partition=X/")
   df.repartition(10).write.mode("overwrite").parquet("s3://bucket/data_compacted/partition=X/")
   # Target: 128MB–1GB per file
   ```

2. **Delta Lake / Iceberg OPTIMIZE:**

   ```sql
   OPTIMIZE delta.`s3://bucket/data/` WHERE partition = 'X';
   -- Automatically bin-packs small files into ~1GB files
   ```

3. **Prevention — configure upstream writes:**

   ```python
   df.coalesce(10).write.parquet(...)  # Control output file count
   # Or set max records per file:
   spark.conf.set("spark.sql.files.maxRecordsPerFile", 1000000)
   ```

4. **For streaming ingestion (root cause of small files):**
   - Streaming writes produce one file per micro-batch (every 10 seconds = 8,640 files/day per partition).
   - Schedule a compaction job (hourly or daily) that merges small files:

     ```sql
     -- Delta Lake auto-compaction
     ALTER TABLE events SET TBLPROPERTIES ('delta.autoOptimize.optimizeWrite' = 'true');
     ```

5. **Iceberg approach:** Iceberg's `rewrite_data_files` action compacts files while the table remains queryable.

---

### Q8. You're migrating from an on-premise Hadoop data lake to a cloud lakehouse. The Hadoop cluster stores 500TB across HDFS with Hive tables. What's your migration strategy?

**Answer:**

**Phase 1 — Assessment (2 weeks):**
- Inventory all Hive databases, tables, partitions, and storage formats (Parquet, ORC, text, Avro).
- Identify table access patterns: which tables are queried daily vs. never (check Hive query logs). Likely finding: 80% of queries hit 20% of tables.
- Estimate storage costs: 500TB on S3 ≈ $11,500/month (Standard tier). Factor in lifecycle policies (Glacier for archive).
- Map Hive UDFs, custom SerDes, and complex HQL queries that need conversion.

**Phase 2 — Cloud foundation (2 weeks):**
- Set up cloud storage (S3/ADLS) with proper bucket structure following medallion architecture.
- Set up cloud compute: Databricks/EMR for Spark, Glue Data Catalog as Hive Metastore replacement.
- Set up networking: VPN/Direct Connect between on-prem and cloud for data transfer.
- IAM, encryption, VPC configuration.

**Phase 3 — Data migration (4–8 weeks):**
- **Hot tables (frequently accessed, 20%):** Use `distcp` to copy from HDFS to S3: `hadoop distcp hdfs://cluster/data s3a://bucket/bronze/`. Convert to Delta Lake/Iceberg format during migration for ACID capabilities.
- **Cold tables (rarely accessed, 80%):** Copy directly to S3 Glacier or S3 IA. Convert format only if/when accessed.
- **Incremental sync:** During migration, keep copying new data from Hadoop to cloud. Use a tool like AWS DataSync for automated transfers.
- **Validate:** Row count comparison, checksum validation, sample query comparison between Hadoop and cloud.

**Phase 4 — Query migration (4 weeks):**
- Convert Hive SQL to Spark SQL / Databricks SQL. Most is compatible. Differences: Hive UDFs need rewriting, custom SerDes need replacement, MapReduce jobs need conversion to Spark.
- Introduce dbt for the transformation layer (replace Hive scripts with version-controlled models).
- Redirect BI tools from Hive JDBC to Databricks SQL / Athena endpoints.

**Phase 5 — Cutover:**
- Dual-run both systems for 2 weeks comparing outputs.
- Switch all consumers to cloud endpoints.
- Decommission Hadoop cluster (but keep data backup for 30 days).

---

### Q9. Your Snowflake Time Travel shows a table was accidentally truncated 6 hours ago. The table has Time Travel set to 1 day. How do you recover the data?

**Answer:**

**Recovery using Time Travel CLONE:**
```sql
-- Option 1: Clone the table from before the truncation
CREATE TABLE restored_orders CLONE orders AT(OFFSET => -21600);  -- 6 hours ago in seconds

-- Option 2: Clone at a specific timestamp
CREATE TABLE restored_orders CLONE orders AT(TIMESTAMP => '2024-03-15 08:00:00'::timestamp);

-- Option 3: Use BEFORE (just before the truncate statement)
CREATE TABLE restored_orders CLONE orders BEFORE(STATEMENT => '<truncate-query-id>');
```

**Then restore:**
```sql
-- Option A: Swap the tables
ALTER TABLE orders SWAP WITH restored_orders;

-- Option B: Insert from clone (if structure changed)
INSERT INTO orders SELECT * FROM restored_orders;

-- Clean up
DROP TABLE restored_orders;
```

**What if Time Travel has expired (> retention period)?**
- **Fail-safe period** (next 7 days): Snowflake Support can recover data from Fail-safe, but it's a manual process — contact support immediately.
- **If beyond Fail-safe:** Data is gone. This is why backups and Time Travel retention settings matter.

**Prevention:**
1. Set Time Travel to maximum for critical tables: `ALTER TABLE orders SET DATA_RETENTION_TIME_IN_DAYS = 90;` (Enterprise edition).
2. Restrict TRUNCATE/DROP permissions: `REVOKE DELETE, TRUNCATE ON TABLE orders FROM ROLE analyst;`
3. Implement a nightly backup process: `CREATE TABLE orders_backup_20240315 CLONE orders;`

---

### Q10. You need to share data between two different companies using Snowflake. Company A has the data, Company B needs to query it. What are your options and security considerations?

**Answer:**

**Option 1 — Snowflake Secure Data Sharing (best option):**
```sql
-- Company A (Provider):
CREATE SHARE data_share;
GRANT USAGE ON DATABASE analytics TO SHARE data_share;
GRANT USAGE ON SCHEMA analytics.public TO SHARE data_share;
GRANT SELECT ON TABLE analytics.public.shared_metrics TO SHARE data_share;
-- Add consumer account
ALTER SHARE data_share ADD ACCOUNTS = company_b_account;

-- Company B (Consumer):
CREATE DATABASE shared_data FROM SHARE company_a_account.data_share;
SELECT * FROM shared_data.public.shared_metrics;  -- Live query, no data copy!
```

**Benefits:**
- **No data copy:** Consumer queries the provider's data directly. Storage cost only at the provider.
- **Real-time:** Consumer always sees the latest data — no sync delay.
- **Secure:** Data never leaves the provider's Snowflake account. Provider controls what's shared (table-level, view-level, row-level via secure views).
- **Governance:** Provider can revoke access instantly.

**Option 2 — Snowflake Data Exchange (multiple parties):**
For multi-party sharing (data marketplace), create a Data Exchange. Participants can publish and subscribe to datasets.

**Option 3 — Delta Sharing (open protocol, cross-platform):**
If Company B doesn't use Snowflake, use Delta Sharing (open protocol by Databricks). The recipient can be Spark, pandas, or any Delta Sharing client.

**Security considerations:**
1. **Use Secure Views** to filter sensitive data before sharing: `CREATE SECURE VIEW shared_view AS SELECT id, metric, region FROM sensitive_table WHERE region = CURRENT_ACCOUNT();`
2. **Row-level security** via secure views: each consumer sees only their authorized rows.
3. **Never share raw/PII data** — share aggregated or masked views.
4. **Audit access:** Use `SNOWFLAKE.ACCOUNT_USAGE.QUERY_HISTORY` to monitor consumer queries.
5. **Legal:** Ensure a Data Processing Agreement (DPA) is in place between companies.

---

### Q11. Your data lake uses Parquet files. A new data source sends Avro files. Should you convert them to Parquet, or can you keep Avro? What are the trade-offs?

**Answer:**

**Convert to Parquet for the analytical layer.** Keep Avro only at the Bronze/ingestion layer if needed.

| Aspect | Parquet | Avro |
|--------|---------|------|
| **Storage layout** | Columnar (columns stored together) | Row-based (rows stored together) |
| **Analytical queries** | Excellent — only reads queried columns (projection pushdown). A query on 3 of 100 columns reads ~3% of data. | Poor — must read entire rows even for one column. |
| **Write speed** | Slower (columnar encoding, dictionary building) | Faster (simple row-by-row serialization) |
| **Compression** | Superior (similar values in a column compress well). Typically 5–10x compression. | Good but less than columnar (rows mix different data types). |
| **Schema evolution** | Supported but limited (add columns, not rename/delete easily) | Excellent (forward + backward compatibility built-in, schema in every file header) |
| **Streaming/Kafka** | Not suitable (designed for batch) | Ideal (compact, fast serialization, Schema Registry integration) |
| **Predicate pushdown** | Yes (row group level statistics: min/max per column) | No |

**Strategy:**
- **Kafka/streaming ingestion:** Use Avro (with Schema Registry). Fast serialization, schema evolution.
- **Landing/Bronze layer:** Keep in Avro temporarily (or convert to Parquet on landing).
- **Silver/Gold layers:** Always Parquet (or Delta/Iceberg which are Parquet-based). Analytical queries are 10–100x faster on columnar data.
- **Conversion:** A simple Spark job reads Avro, writes Parquet:

  ```python
  spark.read.format("avro").load("s3://bronze/events/").write.parquet("s3://silver/events/")
  ```

---

### Q12. A BI analyst creates a Snowflake query that does a CROSS JOIN between a 10M-row table and a 5M-row table (50 trillion rows). The query runs for hours and consumes massive credits. How do you prevent this?

**Answer:**

**Immediate response:**
```sql
-- Kill the query
SELECT SYSTEM$CANCEL_ALL_QUERIES('analyst_warehouse');
-- Or specific query
CALL SYSTEM$CANCEL_QUERY('<query_id>');
```

**Prevention measures:**

1. **Statement timeout:**

   ```sql
   ALTER WAREHOUSE WH_ANALYTICS SET STATEMENT_TIMEOUT_IN_SECONDS = 3600;  -- 1 hour max
   -- Or at session level for analysts:
   ALTER USER analyst SET STATEMENT_TIMEOUT_IN_SECONDS = 1800;  -- 30 min
   ```

2. **Query execution limits:**

   ```sql
   ALTER WAREHOUSE WH_ANALYTICS SET STATEMENT_QUEUED_TIMEOUT_IN_SECONDS = 300;  -- Queue timeout
   ```

3. **Resource monitors with credit limits:**

   ```sql
   CREATE RESOURCE MONITOR analyst_monitor WITH CREDIT_QUOTA = 50
   TRIGGERS ON 80 PERCENT DO NOTIFY ON 100 PERCENT DO SUSPEND_IMMEDIATE;
   ```

4. **Row limit governance (Snowflake Query Acceleration):**
   Set up alert rules in Snowflake Access History or use Account Usage views to detect expensive queries:

   ```sql
   SELECT query_id, user_name, total_elapsed_time, bytes_scanned
   FROM SNOWFLAKE.ACCOUNT_USAGE.QUERY_HISTORY
   WHERE bytes_scanned > 1e12  -- > 1TB scanned
   ORDER BY start_time DESC;
   ```

5. **Education + query review process:** Require analysts to test queries on sample data (TABLESAMPLE) before running on full tables. Provide a Slack bot that estimates query cost before execution.

6. **Restrict CROSS JOIN:** Create a SQL linting rule in dbt or a pre-execution hook that flags cross joins.

---

### Q13. You're designing a data lakehouse for a company that needs to comply with GDPR's "right to erasure." Users can request deletion of all their data. How do you implement this on immutable data lake files?

**Answer:** This is one of the hardest problems in data lake architecture. Immutable files (Parquet on S3) can't have individual rows deleted.

**Solution using Delta Lake / Iceberg:**

1. **Delta Lake DELETE:**

   ```sql
   DELETE FROM delta_table WHERE user_id = 'user_to_delete';
   ```
   Delta Lake handles this by: (a) identifying affected Parquet files, (b) rewriting them without the deleted user's rows, (c) updating the transaction log. Old file versions are retained for Time Travel but removed by VACUUM.

2. **VACUUM to actually remove data:**

   ```sql
   VACUUM delta_table RETAIN 0 HOURS;  -- Remove all old versions (set retention to 0 for GDPR)
   ```
   After VACUUM, the old Parquet files containing the deleted user's data are physically removed from S3.

3. **Multi-layer deletion pipeline:**

   ```
   Erasure request → Airflow DAG triggers:
   1. DELETE FROM bronze.raw_events WHERE user_id = :id
   2. DELETE FROM silver.cleaned_events WHERE user_id = :id
   3. DELETE FROM gold.customer_metrics WHERE user_id = :id
   4. VACUUM all affected Delta tables
   5. Delete from Redis cache
   6. Delete from Elasticsearch index
   7. Log the erasure in audit table (keep: user_id, erasure_date, tables_affected — but NOT the deleted PII)
   ```

4. **Crypto-shredding alternative:**
   - Encrypt PII columns with a per-user encryption key.
   - Store keys in a key management system (KMS).
   - To "erase" a user: destroy their encryption key. The encrypted data becomes permanently unreadable — faster than rewriting files.

**Iceberg equivalent:** `DELETE FROM iceberg_table WHERE user_id = ?` + expire snapshots to remove old data files.

---

### Q14. Your company processes data from 10 countries. EU data must stay in EU regions (data residency requirement). US data can be in US regions. How do you architect the data lakehouse?

**Answer:**

**Multi-region architecture with data residency controls:**

1. **Storage layer — regional buckets:**
   - `s3://datalake-eu-west-1/` (Ireland) — EU customer data.
   - `s3://datalake-us-east-1/` (Virginia) — US + non-EU data.
   - Each bucket has the same directory structure (medallion layers).

2. **Ingestion routing:**
   - At ingestion time, route data based on customer's country:

     ```python
     if customer_country in EU_COUNTRIES:
         write_to_s3("s3://datalake-eu-west-1/bronze/...")
     else:
         write_to_s3("s3://datalake-us-east-1/bronze/...")
     ```

3. **Compute layer — regional processing:**
   - EU Spark/Databricks cluster in eu-west-1: processes only EU data.
   - US cluster in us-east-1: processes US data.
   - Each cluster's IAM role only has access to its regional bucket.

4. **Warehouse layer:**
   - Snowflake: use a Snowflake account in the EU region (AWS eu-west-1 or Azure West Europe) for EU data. Separate account in US region for US data. Use data sharing between accounts for cross-region aggregated (non-PII) analytics.
   - BigQuery: use multi-region datasets with region-specific storage.

5. **Cross-region analytics (without moving PII):**
   - Pre-aggregate and anonymize data in each region.
   - Share anonymized/aggregated datasets cross-region for global dashboards.
   - Never move raw PII across borders.

6. **Governance enforcement:**
   - Tag all tables with `data_residency = 'EU'` or `'US'` in the data catalog.
   - IAM policies prevent cross-region access.
   - Audit all data access with CloudTrail/audit logs.

---

### Q15. Your Snowflake bill has increased 300% in the last quarter. How do you diagnose and reduce costs?

**Answer:**

**Diagnosis — use Snowflake's Account Usage views:**

```sql
-- 1. Credit consumption by warehouse (top cost drivers)
SELECT warehouse_name, SUM(credits_used) AS total_credits
FROM SNOWFLAKE.ACCOUNT_USAGE.WAREHOUSE_METERING_HISTORY
WHERE start_time > DATEADD(month, -3, CURRENT_TIMESTAMP)
GROUP BY 1 ORDER BY 2 DESC;

-- 2. Most expensive queries
SELECT query_id, user_name, warehouse_name, 
       total_elapsed_time/1000 AS seconds,
       bytes_scanned/1e9 AS gb_scanned
FROM SNOWFLAKE.ACCOUNT_USAGE.QUERY_HISTORY
WHERE start_time > DATEADD(month, -1, CURRENT_TIMESTAMP)
ORDER BY total_elapsed_time DESC LIMIT 20;

-- 3. Warehouse idle time (paying for unused compute)
SELECT warehouse_name, 
       SUM(credits_used) AS total_credits,
       AVG(avg_running) AS avg_queries_running
FROM SNOWFLAKE.ACCOUNT_USAGE.WAREHOUSE_METERING_HISTORY
GROUP BY 1;
```

**Common causes and fixes:**

1. **Warehouses not auto-suspending:** An XL warehouse running 24/7 costs ~$6,000/month. Set `AUTO_SUSPEND = 60` (1 minute) and `AUTO_RESUME = TRUE`.

2. **Oversized warehouses:** An analyst using an XL warehouse for simple queries. Right-size: `ALTER WAREHOUSE wh SET WAREHOUSE_SIZE = 'SMALL';`

3. **Runaway queries:** One query scanning 10TB daily. Optimize: add clustering keys, or pre-aggregate results.

4. **Excessive cloning or Time Travel storage:** Check `TABLE_STORAGE_METRICS` for high Time Travel storage. Reduce retention for non-critical tables.

5. **Snowpipe overhead:** Many tiny files trigger many micro-loads. Batch files to 100-250MB before loading.

**Cost optimization checklist:**
- [ ] All warehouses have auto-suspend ≤ 5 minutes
- [ ] Warehouse sizes match workload needs
- [ ] Resource monitors with credit quotas on all warehouses
- [ ] Statement timeouts prevent runaway queries
- [ ] Clustering keys on large, frequently queried tables
- [ ] Time Travel retention reduced for staging/temp tables (0-1 day)

---

### Q16. You're evaluating whether to use a managed service (Snowflake/BigQuery) vs. self-managed (Spark on Kubernetes + Iceberg on S3) for your data platform. What factors matter most?

**Answer:**

| Factor | Managed (Snowflake/BQ) | Self-managed (Spark + Iceberg) |
|--------|----------------------|-------------------------------|
| **Setup time** | Hours (sign up, start querying) | Weeks (K8s cluster, Spark tuning, Iceberg catalog, monitoring) |
| **Operational burden** | Near-zero (vendor manages) | High (patching, scaling, troubleshooting, on-call) |
| **Team expertise needed** | SQL skills sufficient | Spark, K8s, DevOps, infrastructure skills |
| **Cost at small scale** | Affordable (pay per query/credit) | Expensive (cluster overhead even when idle) |
| **Cost at large scale** | Expensive (credits add up) | Cheaper (amortized infrastructure, no vendor margin) |
| **Flexibility** | Limited to vendor's features/SQL | Full control (custom UDFs, ML integration, any language) |
| **Vendor lock-in** | High (proprietary formats, SQL extensions) | Low (open formats, portable) |
| **Performance tuning** | Limited controls (warehouse size, clustering) | Full control (executor memory, shuffle partitions, etc.) |

**Decision framework:**
- **< 10 engineers, analytics-focused:** → Managed (Snowflake/BigQuery). The team should focus on data modeling and business logic, not infrastructure.
- **> 50 engineers, engineering-heavy:** → Self-managed or hybrid. The team has platform engineering capacity and benefits from cost savings at scale.
- **Streaming-heavy workloads:** → Self-managed (Spark/Flink). Managed warehouses handle streaming poorly.
- **Regulated industry (data residency, air-gapped):** → Self-managed (full control over data location and access).
- **Hybrid recommendation:** Use Snowflake/BigQuery for the serving/analytics layer (BI, ad-hoc queries) and Spark + Iceberg for heavy processing (ETL, ML). This combines the ease of managed analytics with the flexibility of self-managed processing.

---

### Q17. Your data pipeline writes data to a Delta Lake table every hour. After 6 months, the table has 50,000 small files and query performance has degraded. What's happening and how do you fix it?

**Answer:** Same root cause as the small file problem, but specific to Delta Lake:

**What's happening:**
- Each hourly write creates new Parquet files (typically 1 file per partition per write).
- 24 writes/day × 180 days × N partitions = tens of thousands of small files.
- Additionally, Delta Lake keeps old file versions for Time Travel, adding to the file count.
- The transaction log (`_delta_log/`) has thousands of JSON files (one per commit).

**Fixes:**

1. **OPTIMIZE (bin-packing):**

   ```sql
   OPTIMIZE delta.`s3://lake/table/` ZORDER BY (customer_id);
   ```
   Combines small files into larger ones (~1GB target). Z-ordering co-locates related data for faster filtered queries.

2. **VACUUM (remove old versions):**

   ```sql
   VACUUM delta.`s3://lake/table/` RETAIN 168 HOURS;  -- Keep 7 days of history
   ```
   Removes Parquet files no longer referenced by any version within the retention period.

3. **Auto-optimization (prevent future issues):**

   ```sql
   ALTER TABLE delta.`s3://lake/table/` SET TBLPROPERTIES (
     'delta.autoOptimize.optimizeWrite' = 'true',   -- Coalesce small files on write
     'delta.autoOptimize.autoCompact' = 'true'       -- Auto-compact after writes
   );
   ```

4. **Checkpoint the transaction log:**
   Delta Lake checkpoints every 10 commits by default (creates a Parquet summary of the log). With 50,000 commits, ensure checkpointing is working.

5. **Schedule regular maintenance:**

   ```python
   # Airflow DAG — daily maintenance
   spark.sql("OPTIMIZE table ZORDER BY (date, customer_id)")
   spark.sql("VACUUM table RETAIN 168 HOURS")
   ```

---

### Q18. Your company uses BigQuery and wants to load data from a PostgreSQL database. What ingestion methods are available and which do you recommend?

**Answer:**

**Methods in order of preference:**

1. **Datastream (real-time CDC) — Best for real-time:**
   - Google's managed CDC service: reads PostgreSQL WAL, streams changes to BigQuery.
   - Near-real-time latency (seconds to minutes).
   - Handles initial snapshot + ongoing CDC automatically.
   - Cost: per GB processed.

2. **Federated queries (no data movement) — Best for ad-hoc:**

   ```sql
   SELECT * FROM EXTERNAL_QUERY(
     "projects/my-project/locations/us/connections/my-pg-connection",
     "SELECT * FROM orders WHERE created_at > '2024-01-01'"
   );
   ```
   - Queries PostgreSQL directly from BigQuery. No data copied.
   - Slow for large datasets (network transfer on each query).
   - Good for small, infrequent lookups.

3. **Fivetran/Airbyte (managed EL connectors) — Best for simplicity:**
   - Managed connectors that replicate PostgreSQL tables to BigQuery.
   - Configurable frequency: 5 minutes to 24 hours.
   - Handles schema changes, incremental loading automatically.
   - Cost: Fivetran charges per MAR (Monthly Active Row).

4. **Dataflow (Apache Beam) — Best for custom transformations:**
   - Write a Beam pipeline: JDBC source → transformations → BigQuery sink.
   - Full control over transformation logic.
   - Can run as batch or streaming.

5. **`bq load` CLI / BigQuery Data Transfer Service — Best for batch files:**
   - Export PostgreSQL to CSV/Parquet → GCS → `bq load` or scheduled transfer.
   - Simple for daily batch loads.

**My recommendation:** 
- For most cases: **Fivetran/Airbyte** (simple setup, reliable, handles edge cases). 
- If real-time needed: **Datastream** (native Google, low-latency CDC).
- Avoid: custom scripts with `pg_dump` → GCS → BigQuery — brittle and hard to maintain.

---

### Q19. You're designing a multi-tenant data warehouse in Snowflake. Each tenant should only see their own data. What's the best approach?

**Answer:**

**Three approaches, each with trade-offs:**

**Approach 1 — Row-Level Security with Secure Views (Recommended):**
```sql
-- All tenants in one table
CREATE TABLE orders (order_id INT, tenant_id VARCHAR, amount DECIMAL, ...);

-- Mapping table: which Snowflake role sees which tenants
CREATE TABLE tenant_role_mapping (role_name VARCHAR, tenant_id VARCHAR);
INSERT INTO tenant_role_mapping VALUES ('ACME_ROLE', 'acme'), ('BETA_ROLE', 'beta');

-- Secure view with RLS
CREATE SECURE VIEW orders_secure AS
SELECT * FROM orders
WHERE tenant_id IN (
  SELECT tenant_id FROM tenant_role_mapping 
  WHERE role_name = CURRENT_ROLE()
);

-- Grant access
GRANT SELECT ON VIEW orders_secure TO ROLE ACME_ROLE;
```
- **Pros:** Single set of tables, efficient storage, easy maintenance. Secure views hide the filtering logic from users.
- **Cons:** Must remember to always use secure views, not base tables.

**Approach 2 — Schema-per-tenant:**
```sql
CREATE SCHEMA tenant_acme; CREATE SCHEMA tenant_beta;
-- Separate tables per schema, same structure
GRANT USAGE ON SCHEMA tenant_acme TO ROLE ACME_ROLE;
```
- **Pros:** Strong isolation, simple to understand, easy to drop a tenant.
- **Cons:** Schema sprawl with 1000+ tenants, complex ETL (must load each schema separately).

**Approach 3 — Database-per-tenant:**
- Strongest isolation but most overhead. Use only for regulated industries where tenants require physical separation.

**My recommendation:** Approach 1 (RLS with secure views) for most cases. It scales to thousands of tenants, is efficient on storage, and ETL pipelines load a single table. Use Snowflake's Row Access Policies (Enterprise edition) for cleaner implementation:
```sql
CREATE ROW ACCESS POLICY tenant_policy AS (tenant_id VARCHAR) RETURNS BOOLEAN ->
  tenant_id IN (SELECT tenant_id FROM tenant_role_mapping WHERE role_name = CURRENT_ROLE());
ALTER TABLE orders ADD ROW ACCESS POLICY tenant_policy ON (tenant_id);
```

---

### Q20. Your team is building a data lakehouse. A developer asks: "Why can't we just use S3 with Parquet files and skip Delta Lake/Iceberg?" What's your answer?

**Answer:** Plain Parquet on S3 works for simple read-only analytics but breaks down for production data pipelines:

**What you lose without Delta Lake/Iceberg:**

1. **No ACID transactions:** Two Spark jobs writing to the same path concurrently can corrupt data (partial writes, file overwrites). Delta/Iceberg provide atomic commits — either the entire write succeeds or nothing changes.

2. **No schema enforcement:** A bad pipeline can write Parquet files with wrong column types or missing columns. You only discover this when downstream queries fail. Delta/Iceberg reject writes that don't match the schema.

3. **No UPDATE/DELETE/MERGE:** Plain Parquet is append-only. To update one row, you must rewrite the entire partition. With Delta: `UPDATE table SET col = val WHERE id = 123` — handled automatically.

4. **No time travel:** Accidentally overwrite a file? Data is gone. Delta/Iceberg maintain version history — `SELECT * FROM table VERSION AS OF 5` restores any previous state.

5. **No consistent reads:** A query scanning S3 while another job is writing can see partial results (some new files, some old). Delta/Iceberg provide snapshot isolation — readers always see a consistent view.

6. **No GDPR compliance:** Can't delete individual user records from immutable Parquet files. Delta/Iceberg support `DELETE WHERE user_id = X`.

7. **No metadata optimization:** Without a table format, the query engine must list all S3 files (slow for millions of files) and read all file footers. Delta/Iceberg maintain metadata about which files contain which data — enabling partition pruning and data skipping.

**Bottom line:** Parquet is a **file format**. Delta Lake/Iceberg are **table formats** — they add the database guarantees that data pipelines need. The overhead is minimal (a metadata directory), but the benefits are essential for production use.

---

### Q21. You discover that your Snowflake clustering key is on `customer_id`, but 90% of queries filter by `order_date`. Should you change the clustering key? What's the impact?

**Answer:**

**Yes, change the clustering key** to match the dominant query pattern:
```sql
ALTER TABLE orders CLUSTER BY (order_date);
-- Or for common combined filters:
ALTER TABLE orders CLUSTER BY (order_date, customer_id);
```

**Impact of changing:**
- **Immediate:** Snowflake begins **automatic reclustering** in the background. This rewrites micro-partitions to group data by the new key. For a large table (1TB+), this takes hours to days and consumes credits.
- **Reclustering cost:** Snowflake charges serverless compute for reclustering. Monitor with:

  ```sql
  SELECT * FROM SNOWFLAKE.ACCOUNT_USAGE.AUTOMATIC_CLUSTERING_HISTORY;
  ```
- **Query improvement:** After reclustering, date-filtered queries benefit from **partition pruning**. If data has 365 days, a single-day query scans ~1/365th of the data instead of all micro-partitions.

**How clustering works in Snowflake:**
- Snowflake automatically organizes data into 50–500MB compressed micro-partitions.
- Without a clustering key: micro-partitions are in insertion order (random distribution of dates across partitions).
- With clustering key on `order_date`: micro-partitions have tight date ranges, enabling min/max metadata to skip irrelevant partitions.

**Monitoring clustering effectiveness:**
```sql
SELECT SYSTEM$CLUSTERING_INFORMATION('orders', '(order_date)');
-- Returns: average_overlaps, average_depth (lower = better clustered)
```

**When NOT to re-cluster:** If the table is small (<10GB), clustering overhead isn't worth it — full scans are fast enough.

---

### Q22. A Spark job reading from your data lake fails with "S3 503 Slow Down" errors. What's happening and how do you fix it?

**Answer:** **S3 request throttling** — your Spark job is exceeding S3's per-prefix request rate limits.

**S3 limits:** 5,500 GET/HEAD requests per second and 3,500 PUT/COPY/POST/DELETE per second **per prefix** (prefix ≈ the first part of the object key path).

**Why it happens:** A Spark job with 1000 tasks all reading from the same S3 prefix simultaneously. Each task does a GetObject call → 1000+ concurrent requests to the same prefix.

**Fixes:**

1. **Distribute files across prefixes:**

   ```
   -- Bad (hot prefix):
   s3://bucket/data/events/2024-03-15/file_*.parquet
   
   -- Good (distributed prefixes using hash-based naming):
   s3://bucket/data/a1/events/2024-03-15/file_*.parquet
   s3://bucket/data/b2/events/2024-03-15/file_*.parquet
   ```
   S3 internally partitions by prefix, so spreading files across prefixes increases aggregate throughput.

2. **Reduce parallelism:**

   ```python
   spark.conf.set("spark.sql.files.maxPartitionBytes", "256m")  # Fewer, larger partitions
   df = spark.read.parquet("s3://...").coalesce(100)  # Reduce task count
   ```

3. **Enable S3 request retry with backoff:**

   ```python
   spark.conf.set("spark.hadoop.fs.s3a.retry.limit", "10")
   spark.conf.set("spark.hadoop.fs.s3a.retry.interval", "500ms")
   ```

4. **Use S3 Express One Zone** for hot data (10x higher request throughput).

5. **Cache metadata:** Enable Delta Lake / Iceberg metadata caching to avoid repeated LIST operations.

6. **Pre-fetch and compact:** Instead of reading 50,000 small files, compact them first into fewer large files.

---

### Q23. Your BigQuery dataset uses on-demand pricing. The finance team says costs are unpredictable — $5,000 one month, $25,000 the next. How do you bring predictability?

**Answer:**

**Short-term — cost controls:**
1. **Custom quotas:** Set per-project daily query byte limits:

   ```
   BigQuery → Admin → Quotas → Custom quota: 50TB/day per project
   ```

2. **Maximum bytes billed per query:**

   ```sql
   -- In BigQuery UI settings or API:
   SELECT * FROM table OPTIONS(maximum_bytes_billed=1000000000000); -- 1TB max
   ```
   Queries exceeding the limit fail instead of running.

3. **Cost alerts:** Set up Cloud Billing budgets with alerts at 50%, 80%, 100% of target.

**Medium-term — optimization:**
1. Partition and cluster all large tables (reduces bytes scanned per query).
2. Use materialized views for repeated dashboard queries.
3. Educate analysts: preview query cost before running (dry run), avoid `SELECT *`.

**Long-term — pricing model change:**
1. **Flat-rate pricing (BigQuery Editions):** Purchase committed slots:
   - Standard: ~$0.04/slot/hour (100 slots = $2,920/month fixed).
   - Enterprise: ~$0.06/slot/hour with more features.
   - Slots are shared across all queries — total cost is fixed regardless of data scanned.

2. **Decision:** If monthly costs consistently exceed $10K on-demand, flat-rate is likely cheaper and completely predictable.

3. **Autoscaling editions:** BigQuery Enterprise edition allows autoscaling slots — baseline committed slots + burst capacity. Provides predictability with elasticity.

---

### Q24. You need to query data across Snowflake (structured analytics data) and S3 (unstructured log files in Parquet). How do you set this up without duplicating data?

**Answer:**

**Snowflake External Tables — query S3 data directly:**

```sql
-- 1. Create an external stage pointing to S3
CREATE STAGE s3_logs_stage
  URL = 's3://my-bucket/logs/'
  STORAGE_INTEGRATION = my_s3_integration;  -- IAM role-based access

-- 2. Create an external table (metadata only, no data copy)
CREATE EXTERNAL TABLE ext_server_logs (
  timestamp TIMESTAMP AS (VALUE:c1::TIMESTAMP),
  level VARCHAR AS (VALUE:c2::VARCHAR),
  message VARCHAR AS (VALUE:c3::VARCHAR),
  server_id VARCHAR AS (VALUE:c4::VARCHAR)
)
WITH LOCATION = @s3_logs_stage
FILE_FORMAT = (TYPE = PARQUET);

-- 3. Join external data with Snowflake tables
SELECT o.order_id, o.amount, l.message
FROM orders o
JOIN ext_server_logs l ON o.server_id = l.server_id
  AND l.timestamp BETWEEN o.created_at AND DATEADD(minute, 5, o.created_at);
```

**Performance considerations:**
- External tables are **slower** than native Snowflake tables (no micro-partitioning, no pruning optimization).
- For frequently queried external data, create a **materialized view** that caches results in Snowflake:

  ```sql
  CREATE MATERIALIZED VIEW mv_recent_logs AS
  SELECT * FROM ext_server_logs WHERE timestamp > DATEADD(day, -7, CURRENT_TIMESTAMP);
  ```
- Add **partition columns** to the external table metadata for S3 prefix-based pruning.

**Alternative: Snowflake Iceberg Tables:**
If logs are in Iceberg format on S3, Snowflake can read them as native Iceberg tables with better performance than generic external tables.

---

### Q25. Your company acquires another company that uses BigQuery, while you use Snowflake. How do you integrate their data without migrating everything to one platform?

**Answer:**

**Multi-cloud data integration strategies:**

1. **Data sharing via open formats:**
   - Export BigQuery data to GCS as Parquet/Iceberg.
   - Snowflake reads from GCS using external stages or Iceberg integration.
   - Reverse: export Snowflake data to S3, BigQuery reads via external tables on GCS (cross-cloud transfer needed).

2. **Federation via query engines:**
   - Use **Trino/Starcountess** as a federated query engine that connects to both Snowflake and BigQuery simultaneously:

     ```sql
     SELECT s.customer_id, s.revenue, b.marketing_spend
     FROM snowflake.analytics.customers s
     JOIN bigquery.marketing.campaigns b ON s.customer_id = b.customer_id;
     ```

3. **Reverse ETL / Data movement:**
   - Use **Fivetran, Airbyte, or dlt** to replicate key BigQuery tables to Snowflake (or vice versa).
   - Only replicate shared/cross-team datasets — not everything.

4. **Shared open table format:**
   - Migrate both to **Apache Iceberg** on cloud-agnostic object storage.
   - Both Snowflake and BigQuery can read Iceberg tables natively.

5. **Long-term consolidation plan:**
   - Assess both platforms. Choose one as the primary analytics warehouse.
   - Migrate gradually (months, not weeks) using the phased approach.
   - During transition: use approach 1 or 2 for cross-platform queries.

**My recommendation:** Short-term: replicate 5–10 critical shared tables between platforms using Fivetran. Long-term: consolidate to one platform based on cost, team skills, and ecosystem needs.

---

### Q26. Your data lake has tables partitioned by `date`. An analyst wants to query "all orders for customer X across all dates." This requires scanning every partition. How do you optimize this?

**Answer:** This is a classic partition vs. access pattern mismatch:

**Options:**

1. **Secondary index via Z-ordering / clustering:**

   ```sql
   -- Delta Lake: Z-order by customer within date partitions
   OPTIMIZE orders ZORDER BY (customer_id);
   -- Iceberg: add customer_id to sort order
   ALTER TABLE orders WRITE ORDERED BY customer_id;
   ```
   Z-ordering co-locates customer data within files. Data skipping (min/max statistics per file) can skip files that don't contain the target customer. Won't eliminate partition scanning but can skip 90%+ of files within each partition.

2. **Duplicate table with different partitioning:**
   Create a second copy partitioned by `customer_id`:

   ```sql
   CREATE TABLE orders_by_customer AS
   SELECT * FROM orders DISTRIBUTE BY customer_id;
   ```
   Customer lookup queries use this table. Date-range queries use the original. Trade-off: 2x storage, ETL must update both.

3. **Materialized view / pre-computed table:**
   If the common query is "customer order history," pre-compute:

   ```sql
   CREATE TABLE customer_order_summary AS
   SELECT customer_id, ARRAY_AGG(STRUCT(order_id, date, amount) ORDER BY date) AS orders
   FROM orders GROUP BY customer_id;
   ```

4. **Bloom filter index (Delta Lake):**

   ```sql
   CREATE BLOOMFILTER INDEX ON orders(customer_id);
   ```
   Bloom filters enable probabilistic pruning — quickly determine that a file definitely doesn't contain a customer_id.

**Recommendation:** Z-ordering (option 1) is the best first step — no additional storage, automatic data skipping. If customer lookups are very frequent and need to be fast, add a bloom filter index. Only create a duplicate table (option 2) if Z-ordering doesn't provide sufficient performance.

---

### Q27. Your Snowflake environment has 200 dbt models. A full `dbt run` takes 3 hours. How do you speed it up?

**Answer:**

1. **Run only what changed (slim CI):**

   ```bash
   dbt run --select state:modified+  # Only modified models and their downstream dependencies
   ```
   Requires comparing against a production `manifest.json`. Reduces 200 models to 5–10 on typical PRs.

2. **Increase Snowflake warehouse size during dbt runs:**

   ```sql
   ALTER WAREHOUSE WH_DBT SET WAREHOUSE_SIZE = 'XLARGE';
   -- After dbt run completes:
   ALTER WAREHOUSE WH_DBT SET WAREHOUSE_SIZE = 'SMALL';
   ```
   Or use Snowflake's query acceleration for specific heavy models.

3. **Optimize model materializations:**
   - Convert large models from `table` to `incremental` (process only new data).
   - Use `ephemeral` for intermediate CTEs that are only used once.
   - Avoid `view` for models queried frequently by many downstream models (causes repeated computation).

4. **Reduce model complexity:**
   - Break complex models with multiple CTEs into separate models — dbt can parallelize separate models but runs CTEs within a model sequentially.
   - Set `threads` in `profiles.yml` to 8–16 (Snowflake handles concurrent queries well).

5. **Add clustering keys to large source tables** to speed up queries within dbt models.

6. **Profile the run:** `dbt run --log-format json` → parse logs to find the slowest models. Focus optimization on the top 10 slowest models (likely 80% of total run time).

---

### Q28. You have a fact table in Redshift with 5 billion rows. The table uses EVEN distribution but most queries join it with a dimension table on `customer_id`. What's the performance impact and how do you fix it?

**Answer:**

**Problem with EVEN distribution:**
- EVEN distribution spreads rows round-robin across all slices — every slice has the same number of rows.
- When joining with the dimension table on `customer_id`, Redshift must **redistribute** (shuffle) one or both tables across the network so matching `customer_id` values are co-located on the same slice.
- This shuffle of 5B rows is extremely expensive — terabytes of network transfer.

**Fix — change distribution to KEY on `customer_id`:**
```sql
CREATE TABLE fact_orders_new (
  order_id BIGINT,
  customer_id INT,
  order_date DATE,
  amount DECIMAL(12,2),
  ...
)
DISTSTYLE KEY DISTKEY(customer_id)
SORTKEY(order_date);

-- Migrate data
INSERT INTO fact_orders_new SELECT * FROM fact_orders;
DROP TABLE fact_orders;
ALTER TABLE fact_orders_new RENAME TO fact_orders;
```

**Also distribute the dimension table on the same key:**
```sql
CREATE TABLE dim_customer (...) DISTSTYLE KEY DISTKEY(customer_id);
```

**Now the join is co-located** — matching `customer_id` rows are on the same slice. No network shuffle needed. Join performance improves 10–100x.

**If the dimension is small (< 10M rows):**
```sql
CREATE TABLE dim_customer (...) DISTSTYLE ALL;
```
`ALL` distribution replicates the entire dimension to every slice. Join is always local regardless of fact table distribution. Best for small, frequently joined dimensions.

**SORTKEY consideration:** `SORTKEY(order_date)` enables zone map filtering for date-range queries. Combined with DISTKEY on customer_id, both filter patterns are optimized.

---

### Q29. You're building a real-time dashboard that shows "current orders being processed" with a 5-second refresh. Should you query the data warehouse directly, or use a different approach?

**Answer:** **Do NOT query the data warehouse for real-time dashboards.** Warehouses (Snowflake, BigQuery, Redshift) are optimized for analytical queries, not sub-second operational queries.

**Recommended architecture:**

1. **Operational data store for real-time:**

   ```
   Source DB → CDC (Debezium) → Kafka → Consumer → Redis/PostgreSQL (operational view)
   Dashboard → Redis API (5-second polling or WebSocket)
   ```

2. **Redis for the dashboard:**

   ```python
   # Consumer updates Redis on each order event
   redis.hset("current_orders:processing", order_id, json.dumps(order_data))
   redis.hset("current_orders:metrics", "count", redis.hlen("current_orders:processing"))
   
   # Dashboard reads from Redis (< 1ms)
   orders = redis.hgetall("current_orders:processing")
   ```

3. **Real-time OLAP (if complex aggregations needed):**
   Use ClickHouse, Druid, or Pinot for real-time analytical queries:

   ```sql
   -- ClickHouse: materialized view auto-aggregates streaming inserts
   SELECT status, COUNT(*) FROM orders_live 
   WHERE created_at > now() - INTERVAL 1 HOUR 
   GROUP BY status;
   ```

4. **Hybrid approach:**
   - Real-time metrics (current orders, processing queue depth) → Redis.
   - Last-hour trends (orders per minute chart) → ClickHouse.
   - Historical comparison (today vs. last week) → Snowflake/BigQuery (cached materialized view).

**Why not the warehouse?**
- Query latency: 1–10 seconds per query × 12 queries/minute × 50 dashboard users = 600 queries/minute. Warehouses aren't designed for this.
- Cost: Snowflake compute running continuously for a dashboard is expensive.
- Staleness: Warehouse data is typically 5–60 minutes behind real-time.

---

### Q30. You discover that your data lake has multiple copies of the same dataset in different formats and locations (a CSV in one folder, Parquet in another, a Delta table in a third). How do you clean this up and prevent it from happening again?

**Answer:** This is a **data swamp** symptom — lack of governance in the data lake.

**Cleanup:**

1. **Inventory:** Scan all S3 prefixes and catalog every dataset:

   ```bash
   aws s3 ls s3://data-lake/ --recursive | grep -E '\.(csv|parquet|json)$' | awk '{print $4}' > file_inventory.txt
   ```
   Use AWS Glue Crawlers or custom scripts to discover schemas and identify duplicates.

2. **Identify the authoritative version:**
   - Check data lineage: which version do downstream consumers (dashboards, ML models) actually use?
   - Check freshness: which version is most up-to-date?
   - Check quality: which version has the best schema (proper types, not all strings)?

3. **Consolidate:** Keep the best version, migrate consumers from other versions, then delete duplicates. Don't delete until all consumers are migrated and verified.

**Prevention — Data Lake Governance Framework:**

1. **Enforce structure:** Define a standard layout and enforce it:

   ```
   s3://data-lake/{layer}/{domain}/{entity}/
   s3://data-lake/bronze/sales/orders/dt=2024-03-15/
   s3://data-lake/silver/sales/orders/
   s3://data-lake/gold/sales/daily_revenue/
   ```

2. **Single format per layer:**
   - Bronze: Parquet or JSON (preserve source format).
   - Silver/Gold: Delta Lake or Iceberg exclusively. No CSV, no loose Parquet.

3. **Data catalog as the source of truth:**
   - Register every dataset in OpenMetadata/DataHub.
   - If it's not in the catalog, it doesn't exist (enforce via policy).

4. **IAM restrictions:**
   - Only ETL service roles can write to the data lake. Analysts get read-only access.
   - Restrict `PutObject` to specific pipeline IAM roles for each prefix.

5. **Automated cleanup:** Lambda/Airflow job that scans for files not registered in the catalog and alerts the team.

## Review questions

**1. Why read the last group?**

It may contain day six. Its maximum alone cannot rule that out.

**2. Can you infer billed cost directly?**

No. Compare measured bytes, execution duration and the warehouse pricing model.

**3. How would scattered late writes change the estimate?**

Broad overlapping date ranges weaken pruning. Measure the benefit of reorganizing against rewrite costs.
