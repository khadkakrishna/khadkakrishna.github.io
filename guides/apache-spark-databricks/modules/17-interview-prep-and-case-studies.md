# Module 17 — Interview Preparation and Case Studies

> **TLDR:** Senior Spark and Databricks interview prep: internals-level answers, four whiteboard-ready system designs with capacity maths, and repeatable playbooks for slow jobs, skew, Delta layout and DBU cost.

## What you'll be able to do

- Answer senior-level Spark and Databricks interview questions with internals-level precision (not slogans), and anticipate the follow-up each answer invites.
- Run a structured system-design interview for streaming, batch, CDC and feature-store platforms: requirements, capacity maths, architecture, trade-offs, failure modes, and operations.
- Apply a repeatable methodology to debug a slow Spark job, diagnose and fix data skew, tune a Delta table, and cut DBU spend with evidence.
- Quantify designs (partition counts, shard counts, cluster sizes, file counts, cost) instead of hand-waving.

## Prerequisites

This module is a capstone: it assumes the material below and links back to it where a deeper treatment exists.

| Topic | Module |
|---|---|
| Execution model, stages, tasks | [01 — Spark fundamentals](01-spark-fundamentals.md) |
| DataFrame API, Catalyst | [02 — DataFrames](02-dataframes-and-datasets.md), [03 — Spark SQL](03-spark-sql.md) |
| Shuffles, joins, AQE, memory | [04 — Transformations](04-transformations-and-actions.md), [05 — Performance tuning](05-performance-tuning.md) |
| Delta protocol, MERGE, layout | [06 — Delta Lake](06-delta-lake.md) |
| Watermarks, state, exactly-once | [07 — Structured Streaming](07-structured-streaming.md) |
| Compute, Unity Catalog, jobs | [08 — Platform](08-databricks-platform.md), [09 — Workflows](09-workflows-and-jobs.md), [14 — Security](14-security-and-compliance.md) |
| Medallion, CDC, SCD patterns | [10 — Data engineering patterns](10-data-engineering-patterns.md) |
| Feature store design | [12 — Machine learning](12-machine-learning.md) |
| Spark UI, system tables | [13 — Monitoring](13-monitoring-and-observability.md), [15 — Advanced internals](15-advanced-spark-internals.md) |

## How to use this module

Sections 1-2 are *topic maps*: the themes interviewers probe, the senior-level answer, and the trap behind each. Sections 3-6 are system designs and sections 7-10 are operational playbooks; you should be able to whiteboard each in 35-45 minutes. The Deep-dive Q&A holds full answers; the worked examples, quiz and scenarios let you rehearse; Review questions at the end are a final self-test.

### A reusable system-design frame

Say the frame out loud at the start. It signals structure, and it stops you from drawing boxes before you know the scale.

```text
1. Clarify      : functional reqs, SLAs (freshness, availability), scale (events/s, GB/day, growth), consumers, retention, compliance
2. Capacity     : throughput -> partitions/shards, storage/day -> cost, file counts, cluster size
3. Architecture : sources -> ingest -> storage layers -> compute -> serving; draw it
4. Data model   : keys, partitioning/clustering, schema evolution, idempotency keys
5. Semantics    : delivery guarantees, ordering, late data, dedup, exactly-once-effect
6. Failure modes: what breaks, how you detect it, how you recover/replay
7. Ops          : monitoring, alerting, cost, backfills, DR, security/governance
8. Trade-offs   : name 2 alternatives and why you rejected them
```

### What a senior answer sounds like

Interviewers grade the shape of an answer as much as its facts. A junior answer names a feature ("use AQE"). A senior answer has four parts:

1. **Mechanism**: what the engine actually does ("AQE re-plans after each shuffle stage using real map-output sizes").
2. **Limit**: where the mechanism stops working ("it can split a skewed join partition, but not a skewed window partition").
3. **Evidence**: how you would prove it in a real system ("Stage summary max vs median, `AQEShuffleRead` node in the SQL tab").
4. **Trade-off or story**: what it costs, or when you used it ("salting multiplies the small side by N, so I only salt the top keys").

If you are unsure of an exact default or a product name that changes often (Databricks renames features regularly), say so and describe the behaviour. Precision about what you know beats confident invention.

```mermaid
flowchart LR
    A["Clarify scale and SLAs"] --> B["Capacity maths"]
    B --> C["Architecture sketch"]
    C --> D["Semantics: ordering, dedup, late data"]
    D --> E["Failure modes and recovery"]
    E --> F["Ops, cost, governance"]
    F --> G["Trade-offs vs 2 alternatives"]
```

---

## 1. Spark interview topics: internals and APIs

Almost every Spark question reduces to one of three costs: **data movement** (shuffles, broadcasts, `collect`), **memory pressure** (spill, GC, container kills), and **lost optimisation** (UDFs, opaque lambdas, missing statistics). When you get an unfamiliar question, ask yourself which of the three it is really about; the answer usually follows from the mechanism.

### 1.1 Topic map

| Theme | What the interviewer is testing | Senior-level key points |
|---|---|---|
| Execution model | Do you know what actually runs | Driver builds logical -> optimised -> physical plan; DAGScheduler cuts at shuffle boundaries into stages; TaskScheduler assigns tasks to executor cores; one task = one partition per stage |
| Lazy evaluation | Beyond "transformations are lazy" | Actions trigger jobs; Catalyst sees the whole plan so it can prune columns/push filters; but schema inference/`count` on cache can trigger hidden jobs |
| Shuffle | Cost model | Map-side write (sort/spill to disk), reduce-side fetch over network; `spark.sql.shuffle.partitions` (default 200); AQE coalesces (3.x default on) |
| Joins | Strategy selection | BroadcastHashJoin (threshold `spark.sql.autoBroadcastJoinThreshold`=10MB), ShuffledHashJoin, SortMergeJoin (default for large), BroadcastNestedLoop, CartesianProduct; AQE can switch SMJ to BHJ at runtime and split skewed partitions |
| Memory | OOM diagnosis | Unified memory (`spark.memory.fraction`=0.6, `storageFraction`=0.5); execution can evict cache; user memory; overhead (`spark.executor.memoryOverhead` = max(384MB, 10% of heap)) matters for PySpark/off-heap |
| Skew | Remediation ladder | AQE skew join (`spark.sql.adaptive.skewJoin.enabled`), salting, broadcast, isolate hot keys, pre-aggregation |
| Caching | When it helps | Only when reused >1 times and recompute is expensive; `cache()` = MEMORY_AND_DISK for DataFrames; lazy; unpersist; AQE interacts with cache plans |
| API choice | DataFrame vs RDD vs Dataset | Prefer DataFrame/SQL (Catalyst + Tungsten); typed Dataset lambdas are opaque to the optimiser; Python UDFs serialise rows - use built-ins, Pandas/Arrow UDFs |
| Fault tolerance | Lineage | Narrow dependency recompute single partition; wide dependency recompute multiple parents; shuffle files enable stage retry; checkpoint truncates lineage |
| Partitioning | Writes vs shuffles | `repartition` full shuffle; `coalesce` narrow (no shuffle, can cause skew); `partitionBy` on write; bucketing for join avoidance |
| Streaming | Semantics | Checkpoint + replayable source + idempotent sink = exactly-once effect; watermark bounds state |
| Delta | Transaction protocol | Optimistic concurrency on `_delta_log`; conflict detection by read/write sets |

### 1.2 Traps interviewers love

- "Does `repartition(10)` always produce 10 equal partitions?" No: round-robin for no-key repartition is balanced-ish, but `repartition(10, col)` is hash-partitioned and skews with key distribution; also AQE may coalesce post-shuffle partitions unless `repartition` was explicitly requested (user-specified repartition is respected in recent versions).
- "Why is my job with 200 shuffle partitions slow on 5 TB?" 200 partitions of 25 GB each - spills, GC; raise partitions or rely on AQE with a high initial count (`spark.sql.adaptive.coalescePartitions.initialPartitionNum`).
- "`groupByKey` vs `reduceByKey`" - map-side combine; DataFrame `groupBy().agg()` already does partial aggregation, so the question is RDD-only.
- "What does `collect()` do to the driver?" Pulls all results; bounded by `spark.driver.maxResultSize` (default 1g).
- "Is `df.count()` after `cache()` free?" The first count materialises the cache; later actions benefit. `count` on a Parquet file without cache uses column pruning to read almost nothing.
- "Where does the time go in a `show()`?" `show()` pulls enough partitions to get 20 rows (incremental scan - `limit` strategy) - cheap unless an earlier wide op forces full evaluation.

### 1.3 Quick reference answers

```text
Stage vs task vs job   : job = action; stage = pipelined narrow ops between shuffles; task = stage x partition
Wide vs narrow         : wide = output partition depends on many input partitions (shuffle)
Driver OOM causes      : collect, large broadcast build, too many partitions/task metadata, huge listing
Executor OOM causes    : skewed partition, large aggregation hash map, wide rows, insufficient overhead, pandas UDF batch
Speculation            : spark.speculation (default false); relaunches slow tasks; unsafe for non-idempotent side effects
Dynamic allocation     : spark.dynamicAllocation.enabled; needs shuffle tracking or external shuffle service
```

### 1.4 Prove it live: plans that answer questions

Strong candidates back claims with `explain()`. This self-contained snippet (local PySpark 3.5+ or any Databricks notebook) shows three facts interviewers like to probe: a small side is broadcast, `coalesce(1)` collapses upstream parallelism, and `repartition(1)` keeps it.

```python
from pyspark.sql import SparkSession, functions as F

spark = SparkSession.builder.appName("plans").getOrCreate()
facts = spark.range(10_000_000).withColumn("k", F.col("id") % 1000)
dims = spark.range(1000).withColumnRenamed("id", "k").withColumn("name", F.concat(F.lit("n"), "k"))

# 1. Small side under autoBroadcastJoinThreshold -> BroadcastHashJoin, no Exchange on the big side
facts.join(dims, "k").explain()

# 2. coalesce(1) is narrow: it is pipelined into the upstream stage, so the filter runs in ONE task
print(facts.where("k > 10").coalesce(1).rdd.getNumPartitions())     # 1

# 3. repartition(1) adds a shuffle: upstream stays parallel, only the final stage has one task
facts.where("k > 10").repartition(1).explain()                       # shows Exchange SinglePartition
```

Expected plan fragment for (1):

```text
== Physical Plan ==
AdaptiveSparkPlan isFinalPlan=false
+- Project [k#2L, id#0L, name#9]
   +- BroadcastHashJoin [k#2L], [k#6L], Inner, BuildRight, false
      :- Project [id#0L, (id#0L % 1000) AS k#2L]
      :  +- Range (0, 10000000, step=1, splits=8)
      +- BroadcastExchange HashedRelationBroadcastMode(List(input[0, bigint, false]),false)
         +- ...
```

(Attribute ids such as `#2L` and the split count vary by machine; the operators are what matter.)

---

## 2. Databricks interview topics: platform and UC

### 2.1 Topic map

| Theme | Probe | Senior-level key points |
|---|---|---|
| Architecture | Control vs data plane | Control plane (UI, jobs scheduler, notebooks, UC metadata) in Databricks account; classic compute plane in customer cloud account; serverless compute plane in Databricks account with network controls (NCC) |
| Unity Catalog | Governance model | Metastore -> catalog -> schema -> table/view/volume/function/model; privileges inherit downward; credential vending via storage credentials; lineage and audit in system tables; row filters/column masks; ABAC (tag-based policies) newer |
| Compute | Choose compute | All-purpose (interactive, expensive DBU rate), job (cheaper, ephemeral), SQL warehouse (Photon, serverless/pro/classic), serverless jobs/notebooks; access modes: standard (shared), dedicated (single user/group), legacy no-isolation |
| Delta features | Maintenance | OPTIMIZE, VACUUM (default retention 7 days), liquid clustering, deletion vectors, CDF, predictive optimization for UC managed tables |
| Ingestion | Auto Loader | `cloudFiles`, schema inference/evolution with rescued data column, checkpoint state (RocksDB), notifications vs listing |
| Pipelines | DLT / Lakeflow | Declarative; expectations (`expect`, `expect_or_drop`, `expect_or_fail`); streaming tables vs materialised views; `APPLY CHANGES INTO` (now `create_auto_cdc_flow` naming in newer docs - verify) |
| Workflows | Orchestration | Multi-task jobs, task values, `run_if`, repair runs, retries/timeouts, file arrival/continuous/table-update triggers, `run_as` |
| CI/CD | Deployment | Asset Bundles, Terraform, Git folders |
| Cost | DBUs | DBU rate x hours + cloud VMs (classic); serverless includes compute; tags, budgets, `system.billing.usage` |
| Security | Isolation | Private link, SCC, IP ACLs, CMK, secrets, service principals, audit logs |

### 2.2 Platform traps

- "Is Unity Catalog a Hive metastore replacement?" It replaces per-workspace `hive_metastore` with an account-level, multi-workspace governance layer; legacy tables can be upgraded (SYNC, `CREATE TABLE ... AS`, deep clone, UCX).
- "Why can a user see a table but not read it?" `BROWSE` / metadata visibility vs `SELECT`; also missing `USE SCHEMA`/`USE CATALOG` on parents.
- "What does `run_as` change?" Which identity authorises data access and owns outputs; separate from who triggered or owns the job.
- "Photon helps what?" Vectorised C++ engine for SQL/DataFrame scans, joins, aggregations, writes (Delta/Parquet); no help for Python UDFs, RDD code, or non-supported operators (falls back).
- "Serverless vs classic jobs compute" Serverless: no cluster config, fast startup, auto-optimised, different network model (NCC), limited init-script/library/Spark-conf freedom.

### 2.3 Compute access modes

| Mode | UC | Languages | Isolation | Typical use |
|---|---|---|---|---|
| Standard (formerly shared) | Yes | Python, SQL, Scala (newer DBRs) | Per-user process isolation, fine-grained access control enforced | Multi-user interactive, BI |
| Dedicated (formerly single user) | Yes | All incl. R, ML libs | One user or group; fine-grained controls via serverless filtering on newer DBRs | ML, jobs, init scripts |
| No isolation shared | Not UC | All | None | Legacy |

(Names and capabilities have been shifting; verify with current docs before quoting in an interview.)

### 2.4 Minimum grants, in SQL

A favourite practical question: "Give the `analysts` group read access to one table and nothing else." The answer needs the parent `USE` privileges, which are the most common omission.

```sql
GRANT USE CATALOG ON CATALOG main             TO `analysts`;
GRANT USE SCHEMA  ON SCHEMA  main.sales       TO `analysts`;
GRANT SELECT      ON TABLE   main.sales.orders TO `analysts`;

-- Verify what a principal effectively has
SHOW GRANTS `analysts` ON TABLE main.sales.orders;
```

Why the parents matter: Unity Catalog evaluates access top-down. `SELECT` on a table is useless without `USE CATALOG` and `USE SCHEMA` on its ancestors, and granting `SELECT` at schema level instead would also cover every *future* table in that schema, which is often more than intended. See [Module 14](14-security-and-compliance.md) for row filters, column masks and ABAC.

---

## 3. Design: real-time clickstream pipeline

### 3.1 Requirements (state them)

- 50,000 events/s average, 150,000/s peak (3x), avg event 1 KB -> 50 MB/s avg, 150 MB/s peak, ~4.3 TB/day raw.
- Freshness: dashboards within 1 minute; sessionisation within 5 minutes.
- Late data up to 15 minutes; duplicates from client retries (at-least-once).
- Retention: raw 30 days replayable in Kafka 3 days; Delta bronze 13 months.
- Consumers: BI, ML features, fraud detection (separate low-latency path).

### 3.2 Capacity maths

```text
Kafka partitions:
  producer throughput per partition ~ 10 MB/s comfortable (varies); 150 MB/s peak -> >= 15; choose 48 for headroom and Spark parallelism
  replication factor 3 -> disk = 50MB/s * 86400 * 3 days * 3 replicas ~ 38.9 TB cluster-wide (plus overhead) - size brokers accordingly

Spark micro-batch:
  trigger 30 s -> 1.5 GB per batch avg (4.5 GB at peak)
  48 Kafka partitions -> 48 read tasks (maxOffsetsPerTrigger caps), parsing ~ 40-60 MB/s/core for JSON
  need ~ 150MB/s / 50MB/s/core = 3 cores at peak for parsing alone; with Delta write + shuffle + dedup state, plan 48-96 cores
  cluster: 6 x 16-core workers = 96 cores (+ spot with on-demand driver)

Delta writes:
  per batch 1.5 GB -> compress ~4-5x -> ~350 MB/batch -> target 128-256 MB files -> 2-3 files per partition-value per batch
  too many partitions (e.g. hour x country x app) -> small files; use liquid clustering or partition by date only
  file count/day if uncontrolled: 2880 batches x (#tasks 48) = ~138k files -> use optimized writes + auto compaction, or repartition before write

State (dedup with watermark):
  dedup key 16 bytes + timestamp ~ 50 B/row in RocksDB; 15 min window * 50k/s = 45M keys ~ 2-3 GB across the cluster - fine with RocksDB state store
```

### 3.3 Architecture

```mermaid
flowchart TD
    SDK["Web and app SDK"] --> EDGE["Edge collector: batching, retries, event_id"]
    EDGE --> K["Kafka: 48 partitions, RF=3, key = user_id"]
    K --> BR["Stream 1: bronze append (raw string + Kafka metadata)"]
    K -.-> FR["Optional low-latency fraud path (Flink or Kafka Streams)"]
    BR --> SI["Stream 2: silver (parse, dedup, sessionise, watermark 15 min)"]
    SI --> Q["Quarantine table for bad records"]
    SI --> GO["Gold: 1-minute aggregates, MVs or streaming tables"]
    GO --> BI["SQL warehouse dashboards"]
    GO --> FT["Feature tables, Delta Sharing, reverse ETL"]
```

What each hop is for, and why it is a separate query:

- **Bronze** stores the raw payload as a string plus `topic/partition/offset`. Parsing logic will change; a raw copy lets you replay history through new logic without depending on Kafka's short retention. The offsets also make gap detection and targeted backfills possible (see Scenario 2).
- **Silver** enforces schema, deduplicates client retries on `event_id`, and sessionises (`flatMapGroupsWithState`, or `transformWithState` on newer runtimes). Bad records go to a quarantine table instead of failing the stream.
- **Gold** holds small, query-shaped aggregates so dashboards never scan the event table.
- Separate queries per hop isolate failures (a silver bug does not stop ingestion) and let each tier have its own trigger, cluster size and checkpoint.

### 3.4 Code skeleton

```python
from pyspark.sql import functions as F, types as T

schema = T.StructType([
    T.StructField("event_id", T.StringType()),
    T.StructField("user_id", T.StringType()),
    T.StructField("event_type", T.StringType()),
    T.StructField("event_ts", T.TimestampType()),
    T.StructField("props", T.MapType(T.StringType(), T.StringType())),
])

bronze = (spark.readStream.format("kafka")
    .option("kafka.bootstrap.servers", BOOTSTRAP)
    .option("subscribe", "clicks")
    .option("startingOffsets", "earliest")        # only used on first start; checkpoint wins afterwards
    .option("maxOffsetsPerTrigger", 5_000_000)    # back-pressure: ~ 5M records per batch
    .option("failOnDataLoss", "true")             # fail loudly when retention expired offsets
    .load()
    .select(
        F.col("key").cast("string").alias("k"),
        F.col("value").cast("string").alias("raw"),
        "topic", "partition", "offset", F.col("timestamp").alias("kafka_ts"))
    .withColumn("_ingest_ts", F.current_timestamp()))

(bronze.writeStream.format("delta")
    .option("checkpointLocation", f"{CHK}/bronze_clicks")
    .trigger(processingTime="30 seconds")
    .toTable("main.bronze.clicks_raw"))

# Silver
silver = (spark.readStream.table("main.bronze.clicks_raw")
    .withColumn("j", F.from_json("raw", schema))
    .select("j.*", "partition", "offset")
    .withWatermark("event_ts", "15 minutes")
    .dropDuplicatesWithinWatermark(["event_id"]))   # Spark 3.5+

(silver.writeStream
    .option("checkpointLocation", f"{CHK}/silver_clicks")
    .trigger(processingTime="1 minute")
    .toTable("main.silver.clicks"))
```

Why `dropDuplicatesWithinWatermark` (Spark 3.5+) rather than `dropDuplicates`: with a plain streaming `dropDuplicates(["event_id"])` Spark cannot ever evict a key, so state grows forever. The classic workaround, `dropDuplicates(["event_id", "event_ts"])` with a watermark, lets state expire but treats a retry with a slightly different `event_ts` (client clock drift, re-stamped retries) as a *new* event. `dropDuplicatesWithinWatermark` dedups on `event_id` alone and keeps each key only until the watermark passes the first-seen row's event time plus the delay. The guarantee is bounded: a duplicate that arrives later than the delay is not caught, so choose the delay from the observed retry horizon. On older runtimes use the `dropDuplicates` form that includes the event-time column.

### 3.5 Delivery semantics

| Hop | Guarantee | How |
|---|---|---|
| Client -> Kafka | At-least-once | Producer retries `acks=all`, `enable.idempotence=true` handles broker-level duplicates only; client retries produce duplicates -> `event_id` |
| Kafka -> Bronze | Exactly-once effect | Checkpoint stores offsets + batch commit; Delta sink idempotent via `txnAppId`/batch id per query |
| Bronze -> Silver | Exactly-once effect | Delta source (file-based, offsets in checkpoint) + stateful dedup |
| Silver -> Gold | Exactly-once effect | `foreachBatch` MERGE must be idempotent: use `txnAppId` + `txnVersion=batchId` |

### 3.6 Failure modes and operations

| Failure | Detection | Response |
|---|---|---|
| Kafka retention shorter than outage | `failOnDataLoss` error | Alert on consumer lag > retention/2; backfill from batch archive (mirror Kafka to object storage via bronze) |
| Poison message | Parse failure counts, `_corrupt_record`/null `j` | `from_json` yields null; route to quarantine; never fail the stream on bad data |
| Schema change upstream | Rescued data/new fields | Bronze stores raw string; silver evolves with explicit mapping |
| Skewed partition key (bot traffic) | Task-duration skew in Spark UI | Key on `event_id` hash for even partitions; handle hot users in aggregations with two-stage aggregation |
| State growth | `stateOperators.numRowsTotal`, state memory in progress | Watermark; RocksDB; `spark.sql.streaming.stateStore.providerClass` = RocksDB provider; monitor |
| Checkpoint loss | Stream restarts from `startingOffsets` | Protect checkpoints (separate prefix, no lifecycle expiry); recovery: replay from bronze (Delta table is the system of record) |
| Small files | `DESCRIBE DETAIL` numFiles | `delta.autoOptimize.optimizeWrite`, scheduled `OPTIMIZE`, liquid clustering |
| Backlog after deploy | `inputRowsPerSecond` > `processedRowsPerSecond` | Temporarily scale cluster, raise `maxOffsetsPerTrigger`; use `availableNow` catch-up then resume continuous |

Monitoring signals (`StreamingQueryListener` / progress JSON): `inputRowsPerSecond`, `processedRowsPerSecond`, `batchDuration`, `latestOffset` vs `endOffset` (Kafka lag), `stateOperators`, `eventTime.watermark`. Rule: `batchDuration` should be < 70% of trigger interval at peak.

### 3.7 Trade-offs to articulate

| Choice | Alternative | Rationale |
|---|---|---|
| Micro-batch 30s | Continuous processing / Flink | Seconds-level SLA not required; micro-batch offers full DataFrame API and exactly-once to Delta. Real-time mode (low latency) exists on newer Databricks - verify before citing |
| Bronze raw string | Parse at ingest | Replayability when parsing logic changes; cost: double storage |
| Kafka key = user_id | Random key | Ordering per user, sessionisation locality; risk skew from bots |
| Delta as bronze | Kafka as the source of truth | Kafka retention is short/expensive; Delta cheap and replayable with time travel |
| Single stream with multi-hop | Separate bronze/silver queries | Separate queries isolate failures and let each tier scale independently |

---

## 4. Design: daily batch ETL at scale

### 4.1 Requirements

- 40 source systems, 8 TB/day compressed landing (about 30 TB/day uncompressed), delivered as files (CSV/JSON/Parquet) between 00:00-04:00 UTC; downstream SLA 07:00 UTC.
- Historical reprocessing capability (backfill 2 years); idempotent re-runs; lineage and quality gates.

### 4.2 Architecture

```text
 landing/ (S3, per source/date)  -- Auto Loader (availableNow) -->  BRONZE  (append, raw typed-as-string + metadata)
                                                                      |
                                           (dedup, type cast, DQ expectations, SCD2 merges)
                                                                      v
                                                                   SILVER (conformed, keyed, cleansed)
                                                                      |
                                              (aggregation, joins, business logic, star schema)
                                                                      v
                                                                   GOLD (marts, MVs) --> SQL warehouses / BI
 Orchestration: Workflow (task per source -> silver per domain -> gold), dependency fan-in, run_if, retries
 Quarantine: failed expectations -> *_quarantine tables, daily DQ report
```

### 4.3 Capacity maths

```text
Daily volume 30 TB uncompressed.
Read throughput: Parquet scan ~ 100-200 MB/s/core effective for simple transforms (CSV/JSON 20-50 MB/s/core).
  Bronze CSV/JSON portion say 20 TB: 20e6 MB / (30 MB/s/core) = ~667k core-seconds = 185 core-hours.
  Window 3 h -> ~62 cores minimum; plan 2x for shuffles/spill/skew -> ~128 cores.
Silver/gold: 10 TB working set post-Delta; joins/aggregations ~ 3 shuffles. Plan 256 cores for 2 hours.
Shuffle sizing: shuffle partitions ~ shuffle bytes / 128-200 MB. 5 TB shuffle -> ~25-40k partitions.
  Let AQE coalesce: set spark.sql.shuffle.partitions high (e.g. 8192-20000) or "auto" on Databricks (spark.sql.shuffle.partitions=auto).
Files: output target 256 MB-1 GB for large tables -> 8 TB/day compressed bronze/silver ~ 8-32k files/day. Fine.
Cost shape (illustrative, use your rates): 256 cores x 4 h of m6gd-class instances ~ 16 nodes x 4 h; spot ~70% discount vs on-demand.
```

### 4.4 Idempotent, restartable design

```python
from pyspark.sql import functions as F

def process_partition(run_date: str):
    bronze = (spark.read.table("main.bronze.orders")
              .where(F.col("_ingest_date") == F.lit(run_date).cast("date")))

    silver = (bronze
        .withColumn("order_id", F.col("order_id").cast("bigint"))
        .withColumn("amount", F.col("amount").cast("decimal(18,2)"))
        .withColumn("order_date", F.to_date("order_ts"))
        .where("order_id IS NOT NULL")
        .dropDuplicates(["order_id", "order_version"]))

    # Idempotent write: replace exactly the slice this run READ (the ingest date).
    # Using order_date here would be wrong: one ingest day can contain late orders
    # from earlier order dates, and Delta rejects rows outside the replaceWhere predicate.
    (silver.write.format("delta").mode("overwrite")
        .option("replaceWhere", f"_ingest_date = DATE'{run_date}'")
        .saveAsTable("main.silver.orders"))
```

The subtle bug this avoids: the slice you overwrite must be the same slice you recomputed. If the job reads by ingest date but overwrites by order date, a rerun either fails (Delta's `replaceWhere` constraint check rejects rows outside the predicate) or, with the check disabled, deletes orders that arrived on other days.

Principles: partition (or cluster) output by the *processing date* so a rerun overwrites exactly that slice (`replaceWhere`/dynamic partition overwrite `spark.sql.sources.partitionOverwriteMode=dynamic`); for upserts, MERGE on a natural key with a deterministic source (dedup before merge: duplicate source keys cause "multiple source rows matched" errors); record run metadata (`run_id`, row counts) in an audit table; pass `run_date` as a job parameter.

### 4.5 Quality gates

```python
# DLT / Lakeflow Declarative Pipelines expectation style
# (newer docs also show `from pyspark import pipelines as dp`; the dlt module still works)
import dlt

@dlt.table
@dlt.expect_or_drop("valid_id", "order_id IS NOT NULL")
@dlt.expect("positive_amount", "amount >= 0")
@dlt.expect_or_fail("fresh_data", "order_ts > current_timestamp() - INTERVAL 3 DAYS")
def silver_orders():
    return spark.readStream.table("main.bronze.orders")
```

Plain-Spark gate before publishing gold: compute counts/null rates/range checks into a metrics DataFrame; fail the task (raise) when thresholds break, so downstream tasks (`depends_on`) do not run; compare today's volume to the 7-day mean +/- 3 sigma.

```python
from pyspark.sql import functions as F

def quality_gate(df, run_date: str, max_null_rate: float = 0.01):
    m = df.agg(
        F.count("*").alias("rows"),
        F.avg(F.col("customer_id").isNull().cast("int")).alias("null_rate"),
        F.sum((F.col("amount") < 0).cast("int")).alias("negative_amounts"),
    ).first()
    problems = []
    if m.rows == 0:
        problems.append("no rows")
    if (m.null_rate or 0) > max_null_rate:
        problems.append(f"customer_id null rate {m.null_rate:.2%}")
    if m.negative_amounts:
        problems.append(f"{m.negative_amounts} negative amounts")
    if problems:
        # Raising fails the task, so dependent gold tasks never publish bad data
        raise ValueError(f"DQ gate failed for {run_date}: " + "; ".join(problems))
    return m.asDict()
```

The design choice to articulate: *drop* (quarantine bad rows, keep the pipeline flowing) vs *fail* (stop publishing). Row-level problems usually warrant drop-and-quarantine; batch-level problems (volume collapse, a column suddenly 40% null) mean the source is broken, and publishing would silently corrupt every downstream report, so fail.

### 4.6 Failure modes

| Failure | Mitigation |
|---|---|
| Late source file | Landing completeness check task (expected file manifest), SLA alert; downstream waits via file-arrival trigger or polling task with timeout |
| Duplicate delivery | Bronze keeps `_source_file`; silver dedups on business key + version; `MERGE` with `WHEN MATCHED AND source.version > target.version` |
| Schema drift | Auto Loader `rescuedDataColumn` + `addNewColumns` evolution mode; contract tests; quarantine on type failure |
| Spot loss mid-job | Task retries; Spark stage retries; `first_on_demand=1` for driver; avoid spot for shuffle-heavy long tail stages when SLA tight (or use decommissioning: `spark.decommission.enabled`) |
| Backfill collision with daily run | Separate job + separate cluster; partition-scoped writes; Delta optimistic concurrency conflicts - avoid overlapping partitions in concurrent writers; use `ConcurrentAppendException` retry |
| Skewed key (e.g. `customer_id` null) | See section 8 |
| Gold rebuild cost | Incremental MVs / MERGE only changed partitions (CDF) |

### 4.7 Trade-offs

- Full overwrite gold vs incremental: full is simpler/correct; incremental saves cost but needs change tracking (CDF or watermark column). Choose incremental when gold rebuild exceeds ~30% of the SLA window.
- Partitioning: raw/bronze by ingest date; silver/gold with liquid clustering on query columns; avoid partitioning by high-cardinality columns.
- One big job vs task per source: task per source gives isolation, per-source retry, and parallelism (fan-out) but more cluster startups unless a shared job cluster is used.

---

## 5. Design: CDC pipeline with Debezium and MERGE

### 5.1 Requirements

- Mirror 300 tables from PostgreSQL/MySQL OLTP into Delta with < 5 minute lag; handle deletes, updates, schema changes; initial snapshot + ongoing; reproducible history (SCD2 for 20 tables).

### 5.2 Architecture

```mermaid
flowchart LR
    DB["OLTP database (WAL or binlog)"] --> DZ["Debezium on Kafka Connect"]
    DZ --> KT["Kafka topic per table, key = primary key"]
    SR["Schema Registry (Avro or Protobuf)"] -.-> KT
    KT --> BZ["Bronze: append raw change events"]
    BZ --> FB["foreachBatch: latest event per key by LSN"]
    FB --> SV["Silver mirror via MERGE"]
    FB --> H["Optional SCD2 history table"]
```

Two design decisions carry the whole pipeline. First, the Kafka message key is the table's primary key, so every change to one row lands in one partition, in commit order. Second, bronze is append-only and keeps the full envelope (`op`, `before`, `after`, `source.lsn` or binlog `file`/`pos`, `ts_ms`); silver is *derived*, so a bug in the MERGE logic is fixed by replaying bronze, not by re-snapshotting the source database.

Debezium envelope fields you must know: `before`, `after`, `op` (`c` create, `u` update, `d` delete, `r` snapshot read, `t` truncate), `ts_ms`, `source` (`lsn` for Postgres, `file`+`pos` for MySQL binlog, `snapshot` flag), `transaction` metadata if enabled.

### 5.3 The correct CDC MERGE

```python
from delta.tables import DeltaTable
from pyspark.sql import functions as F, Window

TARGET = "main.silver.customers"     # columns: id, name, email, ..., _lsn

def upsert_batch(micro_df, batch_id):
    # 1. Normalise the envelope. Keep the key separately: for deletes `after` is null,
    #    so the key must come from `before`.
    ev = micro_df.select(
        F.coalesce("after.id", "before.id").alias("_key"),
        "after",
        "op",
        F.col("source.lsn").alias("_lsn"),          # log position: the source's true order
        "ts_ms")

    # 2. Keep only the LAST event per key in this micro-batch (order by log position, not arrival)
    w = Window.partitionBy("_key").orderBy(F.col("_lsn").desc())
    latest = (ev.withColumn("rn", F.row_number().over(w)).where("rn = 1")
                .select("_key", "op", "_lsn", "after.*"))    # after.* is all-null for deletes

    # 3. MERGE with an explicit column map, so helper columns (_key, op) never leak into the target
    tgt = DeltaTable.forName(spark, TARGET)
    cols = {c: f"s.{c}" for c in tgt.toDF().columns}        # includes _lsn
    cols["id"] = "s._key"
    (tgt.alias("t")
        .merge(latest.alias("s"), "t.id = s._key")
        .whenMatchedDelete(condition="s.op = 'd' AND s._lsn >= t._lsn")
        .whenMatchedUpdate(condition="s.op <> 'd' AND s._lsn >= t._lsn", set=cols)
        .whenNotMatchedInsert(condition="s.op <> 'd'", values=cols)
        .execute())

(spark.readStream.table("main.bronze.cdc_customers")
    .writeStream
    .foreachBatch(upsert_batch)
    .option("checkpointLocation", f"{CHK}/silver_customers")
    .trigger(processingTime="1 minute")
    .start())
```

Notes:

- Why collapse to one event per key first: MERGE fails with "multiple source rows matched" if two source rows hit the same target row, and even if it did not, applying them in arbitrary order would be wrong. Ordering by `_lsn` (not Kafka timestamp or `ts_ms`, which can tie or drift) reproduces the database's own commit order.
- The `_lsn` guard makes MERGE idempotent and order-safe (replays or out-of-order batches cannot move a row backwards). Store `_lsn` as a column on the silver table.
- Delete handling: hard-delete in silver, or soft-delete (`_is_deleted`, `_deleted_at`) when downstream needs to know. With hard deletes you also lose the ability to replay a delete after a late-arriving earlier update unless you keep tombstones - the `lsn` guard on a *soft-delete* row solves this.
- On Databricks the declarative option is `AUTO CDC` / `APPLY CHANGES INTO` in DLT with `sequence_by`, `apply_as_deletes`, and `stored_as_scd_type` (verify current syntax in docs). It handles out-of-order data and SCD2 for you.
- `foreachBatch` is at-least-once per batch: a failure after MERGE but before checkpoint commit replays the batch; the `lsn` guard keeps it correct. For non-idempotent sinks, add `txnAppId`/`txnVersion`.

### 5.4 Snapshot + stream handoff

```text
1. Start Debezium with snapshot.mode=initial: emits op='r' for existing rows then streams WAL.
2. Land all in Kafka; bronze append captures everything in order per partition (key = PK keeps per-key ordering).
3. Silver MERGE treats r like c/u. No separate bulk load needed.
Alternative for huge tables: bulk copy via JDBC/export to Delta (fast, parallel), then start CDC from the recorded LSN of the bulk copy (Debezium incremental snapshots/signal table exist). Risk: gap or overlap -> idempotent MERGE tolerates overlap; gap is the failure to avoid.
```

### 5.5 Schema evolution

| Change | Handling |
|---|---|
| Add nullable column | Avro/Schema Registry compatible (BACKWARD); Delta `mergeSchema` / `spark.databricks.delta.schema.autoMerge.enabled` for MERGE |
| Drop column | Keep column in silver (null), or column mapping rename/drop (`delta.columnMapping.mode = name`) |
| Type widening | Delta type widening (newer; table feature) or cast in bronze->silver and rebuild |
| Rename | Appears as drop+add in Debezium; map explicitly |
| PK change | Breaks key-based merge: treat as delete + insert; require contract |

### 5.6 Failure modes

| Failure | Impact | Response |
|---|---|---|
| DB failover / replication slot lost (Postgres) | Gap in WAL -> data loss | Monitor slot lag and WAL retention; re-snapshot table(s); keep slots alive; heartbeat events for idle DBs |
| Replication slot growing | Disk fill on OLTP | Alert on `pg_replication_slots` lag; ensure Debezium running |
| Kafka retention < downtime | Lost events | Retention >= 7 days; bronze is durable once ingested |
| Duplicate events | None if idempotent merge | `_lsn` guard |
| Out-of-order across partitions | Wrong final state | Key = PK ensures single-partition ordering; guard on lsn anyway |
| Large transactions | Memory in connector, batch spikes | `max.batch.size`, split MERGE; watch `maxOffsetsPerTrigger` |
| Hot row (counter updated 10k/s) | MERGE conflicts, one key in many events | Pre-collapse to latest per key within batch (already done) |
| MERGE slow | Full-table file rewrites | Cluster/Z-order on PK, deletion vectors, partition pruning predicates in merge condition (`t.date = s.date`) |

### 5.7 Trade-offs

| Option | Pros | Cons |
|---|---|---|
| Debezium + Kafka | Open, rich semantics, replay | Operate Connect + Kafka |
| AWS DMS -> S3/Kinesis | Managed | Less precise ordering metadata, schema change quirks |
| Lakeflow Connect / managed connectors | Least ops | Source coverage, cost, vendor lock |
| Direct JDBC polling (updated_at) | Simple | Misses hard deletes; load on OLTP; clock/ordering issues |

---

## 6. Design: feature store for ML

### 6.1 Requirements

- 200 features across 5 entities (user, merchant, device...), used by 12 models; training needs point-in-time correct joins; online serving < 50 ms p99 lookup for fraud scoring at 5,000 QPS; streaming features (last-5-minute counts) with < 30 s freshness; offline/online parity.

### 6.2 Architecture

```text
            +--------------------- Feature definitions (code, versioned) ------------------+
            |                                                                              |
 Batch sources --> Spark batch job (daily/hourly) --> Offline feature tables (Delta, UC: PK + timestamp key)
                                                          |                  |
 Event stream --> Structured Streaming (windowed aggs) ---+                  +--> Training set builder: point-in-time (as-of) join
                                                          |
                                                          +--> Online store (publish: Databricks online tables / Lakebase, DynamoDB, Cosmos, Redis)
                                                                       |
 Model Serving endpoint --(automatic feature lookup by key)--> low-latency features + request-time (on-demand) features
```

Databricks specifics: in Unity Catalog any Delta table with a primary key constraint (and a `TIMESERIES` timestamp key for time-aware tables) is a feature table; `FeatureEngineeringClient.create_training_set` does point-in-time lookups; models logged with `fe.log_model` carry feature lookup metadata so Model Serving fetches features from an online store automatically; on-demand features are Python UDFs in UC (`FeatureFunction`). Online store product names have changed (online tables -> newer Lakebase-based online feature stores) - verify before citing.

### 6.3 Point-in-time correctness

The cardinal sin is label leakage: joining a label at time T to a feature value computed after T.

```python
from databricks.feature_engineering import FeatureEngineeringClient, FeatureLookup

fe = FeatureEngineeringClient()

lookups = [
    FeatureLookup(
        table_name="main.features.user_stats",
        feature_names=["txn_count_7d", "avg_amount_30d"],
        lookup_key="user_id",
        timestamp_lookup_key="txn_ts",           # label timestamp; as-of join
    ),
]
training_set = fe.create_training_set(
    df=labels_df,                                # user_id, txn_ts, is_fraud
    feature_lookups=lookups,
    label="is_fraud",
)
train_df = training_set.load_df()
```

Equivalent plain-Spark as-of join (when not using the client): for each label row take the latest feature row with `feature_ts <= label_ts`.

```python
from pyspark.sql import functions as F, Window
j = (labels.alias("l").join(feats.alias("f"),
        (F.col("l.user_id") == F.col("f.user_id")) & (F.col("f.feature_ts") <= F.col("l.txn_ts")), "left"))
w = Window.partitionBy("l.user_id", "l.txn_ts").orderBy(F.col("f.feature_ts").desc())
pit = j.withColumn("rn", F.row_number().over(w)).where("rn = 1")
```
(That formulation joins every label to *all* earlier feature rows for the key before ranking, so cost grows with labels x feature history per key; for large data bound the join with a lookback window, e.g. `f.feature_ts >= l.txn_ts - INTERVAL 30 DAYS`, or use the native as-of lookup. It also assumes `(user_id, txn_ts)` identifies a label; add a label id to the window if not.)

Why leakage is so damaging: the model trains on information that will never be available at prediction time, so offline metrics look excellent and production performance collapses. Interviewers often ask how you would *detect* it: a feature with suspiciously high importance, or a large gap between offline AUC and online performance, is the classic signal; a deliberate test is to shift all feature timestamps forward by the feature pipeline's real latency and check that metrics do not change much.

### 6.4 Streaming features

```python
from pyspark.sql import functions as F

txns = (spark.readStream.table("main.silver.transactions")
        .withWatermark("txn_ts", "2 minutes"))

feat = (txns.groupBy("user_id", F.window("txn_ts", "5 minutes", "1 minute"))
        .agg(F.count("*").alias("txn_count_5m"), F.sum("amount").alias("amt_sum_5m"))
        .select("user_id",
                F.col("window.end").alias("feature_ts"),
                "txn_count_5m", "amt_sum_5m"))

(feat.writeStream
     .outputMode("append")          # emits a window after watermark passes -> latency = window + watermark
     .option("checkpointLocation", f"{CHK}/feat_user_5m")
     .toTable("main.features.user_stats_5m"))
```

Latency trap: `append` mode with watermark emits a window only after it closes + watermark delay (up to ~7 min here), violating a 30 s freshness SLA. For fresh partial aggregates use `update` mode into a keyed sink (foreachBatch MERGE into the feature table / online store) and accept that values change as late data arrives; or design the feature as "events in the last N minutes at time of scoring" computed on-demand from a recent-events table.

### 6.5 Offline/online parity and skew prevention

- Single feature definition code path: the same transformation function used for batch backfill and streaming (DataFrame function applied to both `read` and `readStream` frames).
- Training-serving skew sources: different null handling, time zones, as-of semantics, unit conversions. Mitigate with shared UC functions, and automated parity tests comparing online lookups to offline values for sampled keys.
- Freshness SLAs per feature table, monitored via max(`feature_ts`) lag alerts.

### 6.6 Capacity maths (online store)

```text
5,000 QPS x ~40 features per request across 3 tables => 15,000 key lookups/s (batch get per entity reduces to ~5,000 requests/s)
Value size: 40 features x 8 B = ~320 B; with overhead ~1 KB per entity row.
Entities: 50M users x 1 KB = 50 GB (fits Redis/Dynamo easily); 3x for replicas.
Write path: streaming updates 2,000 entities/s changing -> trivially handled; daily full refresh of 50M rows must be rate-limited (e.g. 20k writes/s -> 42 min) to avoid p99 spikes.
```

### 6.7 Failure modes

| Failure | Response |
|---|---|
| Online store stale (stream down) | Freshness metric; serving falls back to default values + flag, or fails closed for high-risk decisions |
| Missing key at serving | Default/imputed with indicator feature; log misses |
| Backfill rewrites history | Feature tables with timestamp keys are append-only; versioned feature table names for breaking changes |
| Entity skew (a merchant with 10M txns) | Pre-aggregate; cap window; separate hot-key path |
| Schema change in feature | Models pinned to table versions via lookup metadata; deprecate with notice |

---

## 7. Debugging a slow Spark job

### 7.1 The ladder (always in this order)

```text
0. Define "slow": vs what baseline? Regression (code/data/cluster changed) or never-fast? Get run history.
1. Locate    : which job/stage/task dominates wall-clock (Spark UI Jobs -> Stages -> Tasks; SQL tab DAG)
2. Classify  : the stage's bottleneck type (below)
3. Confirm   : with metrics (task distribution, spill, GC, shuffle read, input size) - not intuition
4. Fix cheapest-first: plan/shape -> config -> data layout -> hardware
5. Verify    : rerun, compare same metrics, record before/after
```

### 7.2 Classify using the Stage / Task summary

| Observation | Diagnosis | Typical fixes |
|---|---|---|
| Max task time >> median (e.g. 20x), few tasks run long | Skew | AQE skew join, salting, broadcast, filter nulls/hot keys (section 8) |
| All tasks slow, high "Shuffle Read Blocked Time" | Network/shuffle fetch bound, too many small blocks | Fewer/larger shuffle partitions; local SSD; enable AQE coalesce |
| Spill (Memory/Disk) large | Partitions too big for execution memory | More partitions, fewer cores per executor memory ratio, bigger executors, reduce wide rows |
| GC time > 10% of task time | Memory pressure/object churn | Use DataFrame not RDD, reduce cached data, off-heap/Photon, larger heap, G1GC |
| Scheduler delay / long gaps between stages | Driver bottleneck, too many tiny tasks, listing | Fewer partitions, avoid `collect`, check driver CPU, listing time in SQL tab |
| Huge task count (100k+) each few ms | Over-partitioned/small files | `coalesce`, `OPTIMIZE`, increase `maxPartitionBytes` |
| Stage reading far more than expected | No pushdown/pruning | Check `PushedFilters`, partition filters in plan; function on column defeats pushdown; non-partition-aligned predicates |
| Python-heavy executor time | Python UDF serialisation | Use built-ins/pandas UDF/SQL expressions |
| Long time with idle executors | Insufficient parallelism, or dynamic allocation ramp | Increase partitions; set min workers; check serial dependency like a single big file (gzip unsplittable) |
| Job fast, then long tail "write" | Commit/rename on object store, small output files | Delta; optimised writes; fewer output files |
| Same query slower every week | Data growth, small file accumulation, stale stats | OPTIMIZE, ANALYZE TABLE, check join strategy flip |

### 7.3 Spark UI workflow

```text
Jobs tab     : sort by duration; find the job; note stages
Stages tab   : click slow stage -> Summary Metrics (Min/25/50/75/Max) for Duration, GC Time, Shuffle Read Size, Spill
               Executors aggregated metrics: uneven executor time suggests skew or bad node
SQL tab      : the physical plan graph with per-operator metrics: "number of output rows", "scan time", "data size", "spill size"
               Look for: SortMergeJoin where a side is small; Exchange with large data size; Filter after Scan (no pushdown)
Storage tab  : unexpected cached RDDs eating memory
Environment  : confirm the configs actually applied (a config typo silently does nothing)
```

### 7.4 Programmatic evidence

```python
# 1. Plan
df.explain("formatted")        # look at: join strategy, PushedFilters, PartitionFilters, Exchange counts

# 2. Partition size distribution
from pyspark.sql import functions as F
(df.withColumn("pid", F.spark_partition_id())
   .groupBy("pid").count().orderBy(F.desc("count")).show(10))

# 3. Key distribution
df.groupBy("join_key").count().orderBy(F.desc("count")).show(20)

# 4. Delta layout
spark.sql("DESCRIBE DETAIL main.silver.orders").select("numFiles", "sizeInBytes").show()

# 5. Config sanity
for k in ["spark.sql.shuffle.partitions", "spark.sql.adaptive.enabled",
          "spark.sql.autoBroadcastJoinThreshold", "spark.sql.files.maxPartitionBytes"]:
    print(k, spark.conf.get(k, None))
```

### 7.5 Reading a plan like a pro

```text
== Physical Plan ==
AdaptiveSparkPlan isFinalPlan=true
+- == Final Plan ==
   *(5) HashAggregate(keys=[cust_id], functions=[sum(amount)])
   +- AQEShuffleRead coalesced
      +- ShuffleQueryStage 3
         +- Exchange hashpartitioning(cust_id, 200)
            +- *(4) HashAggregate(keys=[cust_id], functions=[partial_sum(amount)])
               +- *(4) Project [cust_id, amount]
                  +- *(4) SortMergeJoin [cust_id], [id], Inner   <-- if right side is small, why not broadcast? stats missing / threshold
                     :- ...Sort ... Exchange hashpartitioning(cust_id)
                     +- ...Sort ... Exchange hashpartitioning(id)
```

Look for: `BroadcastHashJoin` vs `SortMergeJoin`; `Exchange` count (each = shuffle); `Scan parquet ... PushedFilters: [...]`, `PartitionFilters: [...]` (empty = full scan), `DataFilters`; `Generate`/`ArrowEvalPython` (Python UDFs); `CartesianProduct` / `BroadcastNestedLoopJoin` (usually a missing join condition or non-equi join); `Photon*` operators on Databricks and "Photon fallback" nodes.

### 7.6 Fix order: cheapest and safest first

1. Remove unnecessary work: filter early, select needed columns, drop `distinct`/`orderBy` not needed, avoid repeated actions without cache, avoid `count()` debugging in prod.
2. Fix the plan: broadcast hints for small dims; remove UDFs; pre-aggregate before join; replace `explode` + groupBy patterns.
3. Fix data layout: compaction, clustering/Z-order, partition pruning, stats (`ANALYZE TABLE ... COMPUTE STATISTICS FOR ALL COLUMNS` for CBO).
4. Tune configs: shuffle partitions/AQE, executor sizing, memory overhead.
5. Scale hardware last: more nodes rarely helps skew/serial stages (Amdahl), and costs money.

### 7.7 Regression-specific checklist

```text
- Did input volume change? (Delta `DESCRIBE HISTORY`, row counts per day)
- Did file count explode? (small files)
- Did a table's stats/layout change? (OPTIMIZE not running, clustering keys changed)
- Did the runtime/DBR/Photon version change? (plan diffs: compare `explain` outputs)
- Did the cluster change? (spot interruptions, node type, autoscaling min)
- Did a new hot key appear? (key histogram)
- Did a concurrent job contend? (shared cluster, storage throttling, metastore latency)
```

---

## 8. Handling data skew

### 8.1 Diagnosis

Symptoms: a stage with 1-5 tasks running for an hour while 995 finished in 2 minutes; OOM in specific executors; "Shuffle Read Size / Records" Max >> 75th percentile (Stage Summary).

```python
# Which keys?
(df.groupBy("customer_id").count()
   .orderBy(F.desc("count")).limit(20).show())

# Quantify skew: ratio of max partition to median after the shuffle
cnt = df.groupBy("customer_id").count()
cnt.select(F.max("count").alias("max"), F.expr("percentile_approx(count, 0.5)").alias("p50")).show()
```

Common causes: NULL or default/sentinel keys (`-1`, `'unknown'`), bot/test accounts, popular entities (a top merchant), low-cardinality partition column, date skew (Black Friday), joins on non-unique keys that explode (row multiplication skew, not just input skew).

### 8.2 Remediation ladder

```text
1. Remove the cause     : filter null/sentinel keys before join; handle them separately (they never join anyway for inner joins)
2. Broadcast            : if one side fits (10 MB default; raise carefully, up to hundreds of MB; driver memory + executor memory impact)
3. AQE skew join        : free in Spark 3+: splits skewed partitions of the SMJ stream side
4. Isolate hot keys     : process hot and normal keys separately, union results
5. Salting              : spread hot keys across N sub-keys, replicate the other side N times
6. Pre-aggregate        : reduce rows per key before the join/shuffle (aggregations with partial agg are skew-tolerant)
7. Change the algorithm : e.g. approximate (HLL) distinct counts, two-phase aggregation
```

### 8.3 AQE skew join

Configs (Spark 3.x/4.x):

| Config | Default | Meaning |
|---|---|---|
| `spark.sql.adaptive.enabled` | true (3.2+) | Master switch |
| `spark.sql.adaptive.skewJoin.enabled` | true | Enable skew handling |
| `spark.sql.adaptive.skewJoin.skewedPartitionFactor` | 5.0 | Partition is skewed if > factor x median size ... |
| `spark.sql.adaptive.skewJoin.skewedPartitionThresholdInBytes` | 256MB | ... and > this absolute threshold |
| `spark.sql.adaptive.advisoryPartitionSizeInBytes` | 64MB | Target size when splitting |

Limitations: only for shuffle-based joins (sort-merge, and shuffled hash join in recent Spark versions), not aggregations; applies to the splittable side per join type (e.g. cannot split the preserved side in some outer joins), kicks in after a shuffle completes (so the skewed shuffle still gets written), and does nothing for skew in `groupBy` aggregations with huge per-key state, windows (`partitionBy` skewed key), `explode` skew, or skew in the final write.

### 8.4 Salting join

```python
from pyspark.sql import functions as F

N = 32  # salt buckets; choose so hot key rows / N is manageable

# Large skewed side: add a random salt
big = fact.withColumn("salt", (F.rand() * N).cast("int"))

# Small(er) side: replicate each row N times with each salt value
salts = spark.range(N).withColumnRenamed("id", "salt")
dim_rep = dim.crossJoin(F.broadcast(salts))

joined = big.join(dim_rep, ["customer_id", "salt"], "inner").drop("salt")
```

Why it works: the hot key's rows are scattered across N reducers by the random salt, and each reducer still finds its match because the dimension row exists once per salt value. Cost: dim data is multiplied by N. Selective salting only for hot keys is far cheaper:

```python
# Hot keys stay a (small) DataFrame: no collect to the driver, and the key type is preserved
hot_df = (fact.groupBy("customer_id").count()
              .where("count > 50000000")
              .select("customer_id"))

fact_hot  = fact.join(F.broadcast(hot_df), "customer_id", "left_semi")
fact_cold = fact.join(F.broadcast(hot_df), "customer_id", "left_anti")

res_cold = fact_cold.join(dim, "customer_id")                       # normal SMJ
res_hot  = (fact_hot.withColumn("salt", (F.rand() * N).cast("int"))
            .join(dim.join(F.broadcast(hot_df), "customer_id", "left_semi")
                     .crossJoin(F.broadcast(salts)), ["customer_id", "salt"]).drop("salt"))
result = res_cold.unionByName(res_hot)
```

Note `rand()` in salting is non-deterministic: if a stage is retried after a failure, a different salt can be assigned, which is harmless for joins (replicated side contains all salts) but can break exactly-once assumptions for aggregation-with-side-effects; use a deterministic salt (e.g. `pmod(hash(event_id), N)`) when retries must be reproducible.

### 8.5 Skewed aggregations: two-phase

```python
N = 64
partial = (df.withColumn("salt", F.pmod(F.hash("event_id"), F.lit(N)))
             .groupBy("customer_id", "salt").agg(F.sum("amount").alias("s"), F.count("*").alias("c")))
final = partial.groupBy("customer_id").agg(F.sum("s").alias("total"), F.sum("c").alias("cnt"))
```
When is this worth it? For `sum`/`count`, plain `groupBy().agg()` already does map-side partial aggregation: each map task sends at most one partial row per key, so a hot key costs the reducer only (number of map tasks) rows. Two-phase salting is rarely needed there. It matters for aggregates whose partial state is large or that cannot be partially combined cheaply: `collect_list`/`collect_set`, exact percentiles, and `count(DISTINCT ...)` (whose partial state is the set of distinct values). Window functions have no partial aggregation at all, which is why they need a different fix (8.6).

### 8.6 Skew in window functions and writes

- `Window.partitionBy("customer_id")` with a hot key puts all its rows in one task: cannot be split by AQE. Fixes: add secondary partitioning that does not change semantics (e.g. compute per (customer_id, day) then combine), approximate algorithms, or process hot keys separately with a different method.
- Skewed writes with `partitionBy("country")` produce one huge task: repartition by `country, salt` before write, or use Delta optimised writes / liquid clustering.
- Skew from `explode` of large arrays: filter/limit array length, or explode then repartition by random key.

### 8.7 Verifying the fix

Spark UI: Stage Summary Max duration within ~3x of median; SQL tab shows `AQEShuffleRead skewed` (`skewed partitions: N`) / `OptimizeSkewedJoin` in the plan; no spill on the hot tasks; end-to-end time drops. Record before/after.

---

## 9. Optimizing a Delta table for query performance

### 9.1 Mental model: read fewer bytes

```text
Query latency ~ (files listed + files opened) x overhead  +  bytes scanned / throughput  +  compute (joins/aggs)
Levers:
 1. Data skipping : per-file min/max (first 32 columns by default) lets the engine skip files -> need DATA CLUSTERED by filter columns
 2. Clustering    : liquid clustering / Z-order / partition to co-locate filter keys
 3. File sizing   : avoid tiny files (open overhead) and giant files (poor skipping granularity / parallelism)
 4. Column pruning: Parquet columnar - select only needed columns; wide tables fine if you project
 5. Stats         : `delta.dataSkippingNumIndexedCols` (default 32), ANALYZE for CBO and join ordering
 6. Caching       : Delta/disk cache (SSD-based) on classic compute; Photon; serverless warehouses cache results
 7. Maintenance   : OPTIMIZE, VACUUM, predictive optimization (UC managed tables)
```

### 9.2 Diagnose before changing

```sql
DESCRIBE DETAIL main.sales.orders;            -- numFiles, sizeInBytes, partitionColumns, clusteringColumns
DESCRIBE HISTORY main.sales.orders;           -- OPTIMIZE cadence, write patterns, operationMetrics
-- Rows per file: reveals small files and skewed files (use _metadata instead of input_file_name())
SELECT _metadata.file_path AS file, count(*) AS row_count
FROM main.sales.orders
GROUP BY 1
ORDER BY row_count DESC
LIMIT 20;
```
```python
detail = spark.sql("DESCRIBE DETAIL main.sales.orders").first()
avg_mb = detail.sizeInBytes / max(detail.numFiles, 1) / 1e6
print(f"files={detail.numFiles}, avg file size={avg_mb:.1f} MB")   # <32 MB avg => small file problem
```

Query-side: Query Profile shows "files read vs pruned" and "bytes read"; Spark UI SQL tab scan node metrics: `number of files read`, `files pruned`, `size of files read`. If a selective query reads >50% of files, clustering is wrong or absent.

### 9.3 Choose a layout

| Approach | Use when | Caveats |
|---|---|---|
| Hive-style partitioning | Low cardinality (date), always filtered, partitions >= 1 GB | Over-partitioning -> small files; changing keys requires rewrite; <= ~thousands of partitions |
| Z-order (`OPTIMIZE ... ZORDER BY`) | Legacy/OSS, 1-4 columns, tables on non-liquid layouts | Full rewrite of un-optimised files each time; effectiveness drops past ~3-4 columns; not incremental in older versions |
| **Liquid clustering** (`CLUSTER BY`) | New default recommendation: change keys without rewrite, incremental, handles skew and concurrent writes better | Cannot combine with partitioning/ZORDER on the same table; key count limit (up to 4); requires supported DBR; `CLUSTER BY AUTO` (automatic key selection for UC managed tables with predictive optimization) - verify availability |
| Bloom filter index | High-cardinality equality lookups (IDs) not covered by clustering | Per-file index overhead; Databricks-specific `CREATE BLOOMFILTER INDEX`; benefits depend on cardinality/selectivity |

```sql
-- New table with liquid clustering
CREATE TABLE main.sales.orders (
  order_id BIGINT, customer_id BIGINT, order_ts TIMESTAMP, region STRING, amount DECIMAL(18,2)
) CLUSTER BY (order_ts, customer_id);

-- Convert existing unpartitioned table
ALTER TABLE main.sales.orders CLUSTER BY (order_ts, customer_id);
OPTIMIZE main.sales.orders;           -- clusters incrementally; use OPTIMIZE ... FULL to recluster everything (verify syntax in your DBR)

-- Change keys later with no rewrite of existing data being forced
ALTER TABLE main.sales.orders CLUSTER BY (customer_id, region);
```

Pick keys by filter/join predicates in the *top queries* (use query history: `system.query.history`), prefer columns with high-enough cardinality but not unique-per-row; order matters less than with Z-order but put most-selective-and-most-used first.

### 9.4 Table properties that matter

| Property | Default | Effect |
|---|---|---|
| `delta.targetFileSize` | auto-tuned (Databricks) / 1 GB OPTIMIZE target | Target file size for OPTIMIZE and auto-tuned writes |
| `delta.tuneFileSizesForRewrites` | auto | Smaller files for MERGE-heavy tables |
| `delta.autoOptimize.optimizeWrite` | off (on by default for some operations on Databricks) | Shuffles to right-size files at write |
| `delta.autoOptimize.autoCompact` | off | Small post-write compaction |
| `delta.dataSkippingNumIndexedCols` | 32 | Columns with stats; order wide tables so filter columns are first, or set explicit `delta.dataSkippingStatsColumns` |
| `delta.enableDeletionVectors` | false (true by default on new tables in recent DBRs) | Cheaper UPDATE/DELETE/MERGE (merge-on-read); `OPTIMIZE`/`REORG ... APPLY (PURGE)` rewrites |
| `delta.logRetentionDuration` | 30 days | Log history retention |
| `delta.deletedFileRetentionDuration` | 7 days | VACUUM safety window |
| `delta.checkpointInterval` | 10 commits (OSS) | Checkpoint frequency (affects log replay latency) |

```sql
ALTER TABLE main.sales.orders SET TBLPROPERTIES (
  'delta.autoOptimize.optimizeWrite' = 'true',
  'delta.autoOptimize.autoCompact'   = 'true',
  'delta.enableDeletionVectors'      = 'true',
  'delta.dataSkippingStatsColumns'   = 'order_ts,customer_id,region'
);
ANALYZE TABLE main.sales.orders COMPUTE STATISTICS FOR COLUMNS order_ts, customer_id, region;
```
(`delta.dataSkippingStatsColumns` is supported on recent runtimes; verify. For UC managed tables, enable predictive optimization at account/catalog/schema level instead of cron OPTIMIZE/VACUUM.)

### 9.5 Join and query-side practices

- Join on same-typed keys (implicit casts defeat pushdown and can disable broadcast).
- Predicates directly on columns: `WHERE order_ts >= '2026-01-01'` not `WHERE date(order_ts) = ...` (use range or generated columns; Delta generated columns can derive a partition/cluster key like `order_date` and still prune on `order_ts` predicates).
- Pre-aggregate for dashboards (gold tables/materialised views) rather than scanning facts.
- Avoid `SELECT *` on wide tables; Photon + columnar read.
- Keep statistics fresh when CBO matters (`ANALYZE`); Databricks can collect stats automatically for UC managed tables with predictive optimization.
- Use deletion vectors + scheduled `OPTIMIZE` for update-heavy tables; use `REORG TABLE ... APPLY (PURGE)` to physically remove deleted data (GDPR).

### 9.6 Before and after example

```text
Table: 3.2 TB, 180,000 files avg 18 MB, partitioned by (date, region, product) -> 41,000 partitions
Query: WHERE customer_id = X AND order_ts >= now() - 30 days
Before: reads 61,000 files, 1.1 TB, 94 s on Medium warehouse
Fix   : recreate as CLUSTER BY (order_ts, customer_id), optimizeWrite, OPTIMIZE; 3.1 TB in 6,400 files avg 480 MB
After : reads 85 files, 38 GB, 2.4 s
```

---

## 10. Cost case study: cut DBU spend 50%

### 10.1 Situation

A data platform spends $180k/month on Databricks (DBUs) + cloud infra. Breakdown from `system.billing.usage` joined with list prices: 45% all-purpose clusters (interactive + scheduled-on-all-purpose), 30% jobs compute, 15% SQL warehouses, 10% DLT/other. Goal: -50% without breaking SLAs.

### 10.2 Method: measure, attribute, eliminate

```sql
-- Spend by SKU and tag (system tables; column names per current schema - verify)
SELECT u.sku_name,
       u.usage_metadata.cluster_id,
       u.custom_tags['team'] AS team,
       SUM(u.usage_quantity)                      AS dbus,
       SUM(u.usage_quantity * p.pricing.default)  AS list_cost_usd
FROM system.billing.usage u
JOIN system.billing.list_prices p
  ON u.sku_name = p.sku_name
 AND u.usage_start_time >= p.price_start_time
 AND (p.price_end_time IS NULL OR u.usage_end_time <= p.price_end_time)
WHERE u.usage_date >= date_sub(current_date(), 30)
GROUP BY ALL
ORDER BY list_cost_usd DESC
LIMIT 50;
```
(Plus cloud provider cost for classic compute from the CUR/Cost Management export keyed by cluster tags; serverless DBU rates include infrastructure.)

### 10.3 Levers, ordered by typical ROI

| # | Lever | Mechanism | Typical saving | Risk |
|---|---|---|---|---|
| 1 | Move scheduled work off all-purpose to job clusters / serverless jobs | Jobs compute DBU rate is much lower than all-purpose; ephemeral lifetime | 30-50% of that workload | Cluster startup time; use pools or serverless |
| 2 | Aggressive auto-termination (10-30 min), idle-cluster policies, cluster policies requiring autotermination | Eliminate idle burn | 10-20% of interactive | User friction |
| 3 | Kill zombie clusters/jobs/warehouses | Usage audit: DBUs with no queries/task output | 5-15% | Low |
| 4 | Right-size by profile | Spark UI/Ganglia/metrics: low CPU < 40% -> fewer/smaller nodes; memory-bound -> memory-optimised fewer nodes | 15-30% | Re-test OOM |
| 5 | Autoscaling bounds + spot for workers | `SPOT_WITH_FALLBACK`, `first_on_demand=1`; 60-90% off VM cost | VM cost 50-70% | Spot loss -> retries; avoid for tight SLAs |
| 6 | Photon where it pays | Same job often 2-3x faster for SQL/DataFrame at ~2x DBU rate -> cheaper if speedup > rate ratio | 10-40% on SQL-heavy | Gains vary; benchmark |
| 7 | Fix inefficient queries | Skew, UDFs, small files, full scans, repeated recompute (cache) | 20-50% of worst jobs | Engineering time |
| 8 | Delta layout & predictive optimization | Fewer bytes scanned -> shorter jobs | 10-30% | Low |
| 9 | Incremental processing | Replace daily full rebuilds with incremental (Auto Loader, CDF, MERGE, streaming `availableNow`) | 30-80% of those pipelines | Complexity |
| 10 | SQL warehouse sizing | Right-size (2X-Small -> ...), auto-stop 5-10 min, serverless for spiky BI, scaling clusters min/max, query result cache | 20-40% | Latency |
| 11 | ARM/Graviton instances | Better price/perf for many Spark workloads | 10-20% | Library compatibility |
| 12 | Commit discounts | Databricks commit contracts (DBCU), cloud savings plans/RIs for baseline VM | 10-30% on baseline | Over-commit |
| 13 | Storage hygiene | Lifecycle on landing/raw, VACUUM, remove duplicate copies, abort multipart | storage 10-30% | Low |
| 14 | Data egress & NAT | VPC endpoints, same-region | varies | Low |

### 10.4 The worked arithmetic

```text
Baseline $180k/mo:
  all-purpose  $81k  (45%)   <- of which: scheduled notebooks $48k, idle burn $20k, genuinely interactive $13k
  jobs         $54k  (30%)
  SQL          $27k  (15%)
  DLT/other    $18k  (10%)

Action                                                         Saving/month
 1. Scheduled notebooks -> job/serverless compute (-45%)         -$21.6k  (48k x 0.45)
 2. Autotermination 120 -> 20 min + idle policy (-70% of idle)   -$14.0k  (20k x 0.70)
 3. Right-size jobs (-20%) and spot workers (-15% more)          -$17.0k  (54k + moved 26k = ~80k x ~0.21 blended, rounded)
 4. Fix top-5 most expensive jobs (skew/small files, -50%)       -$9.0k
 5. SQL warehouses: auto-stop 5 min, right-size (-25%)           -$6.8k   (27k x 0.25)
 6. Incremental gold instead of full rebuilds                    -$5.0k
 7. Photon on SQL-heavy jobs (net of rate)                       -$3.0k
 Subtotal                                                        ~ -$76.4k (42%)
 8. Commit discount (~10%) on the remaining ~$104k baseline      -$10.4k
 Total                                                           ~ -$86.8k (48%); item 4 applied to the next 5 jobs closes the gap to 50%
```

Use this as a template: always show the baseline split, the action, the mechanism and an evidence query; don't cite the numbers as universal.

### 10.5 Guardrails to keep the savings

- Cluster policies: enforce `autotermination_minutes`, max workers, allowed node types, mandatory tags (`team`, `cost_center`, `env`), force job compute for scheduled tasks.
- Budgets/alerts (account console budgets) per tag; weekly dashboard on `system.billing.usage`.
- Chargeback via tags; "cost per pipeline run" and "cost per TB processed" KPIs; PR review checks for `all-purpose` usage in bundles.
- Cost regression test: compare DBUs/run for key jobs release over release.

### 10.6 Photon break-even

```text
Photon DBU multiplier ~ 2x (classic jobs; check current rates; SQL warehouses always Photon).
Cost_photon / Cost_standard = (rate_photon x time_photon) / (rate_std x time_std)
If speedup S = time_std / time_photon, Photon is cheaper iff S > rate_photon / rate_std (~2). 
Join/scan/aggregate heavy over Parquet/Delta often S = 2-5x; Python-UDF or tiny-data jobs S ~ 1x -> don't enable.
VM cost is also time-proportional, so the break-even is better than the DBU-only view suggests.
```

### 10.7 Serverless considerations

Serverless jobs/notebooks/warehouses bundle infra into the DBU price and remove idle/startup waste; typically cheaper for bursty/short workloads, potentially more expensive for steady, long, heavily-utilised workloads that you could run on well-tuned spot clusters. Evaluate with the same metric: $ per run, from `system.billing.usage`.

---

## Deep-dive Q&A

Part A covers Spark, Part B Databricks, Part C design/debugging. Difficulty is marked per question.

### Part A — Spark

**Q1 (Intermediate). Walk me through what happens from `df.groupBy("k").count().write.parquet(p)` to bytes on disk.**

1. The call is analysed into an unresolved logical plan, resolved against the catalog, optimised by Catalyst (column pruning, predicate pushdown, constant folding), and planned physically: `HashAggregate(partial)` -> `Exchange hashpartitioning(k, N)` -> `HashAggregate(final)` -> write.
2. The write action submits a job. DAGScheduler splits at the Exchange: stage 0 (scan + partial agg + shuffle write), stage 1 (shuffle read + final agg + file write).
3. Stage 0 tasks (one per input split, sized by `spark.sql.files.maxPartitionBytes` = 128 MB) write sorted shuffle blocks and an index file to local disk. The map output location is registered with the driver's MapOutputTracker.
4. Stage 1 tasks (`spark.sql.shuffle.partitions`, default 200, possibly coalesced by AQE) fetch their blocks from all map outputs, merge-aggregate, and write Parquet files to a staging dir; the commit protocol (FileOutputCommitter or cloud committer) publishes them at job commit.
5. AQE re-optimises between stages using real shuffle statistics (coalescing partitions).

**Q2 (Advanced). Why can `spark.sql.shuffle.partitions=200` be wrong at both 10 GB and 10 TB, and what do you do in 3.5/4.x?**

At 10 GB, 200 partitions of 50 MB is OK; at small scale the default creates too many tiny tasks. At 10 TB shuffle, 200 partitions of 50 GB each spill massively. With AQE (`spark.sql.adaptive.enabled=true`, default since 3.2) set the initial partition count high (`spark.sql.adaptive.coalescePartitions.initialPartitionNum`, or just a large shuffle partitions value) and let `coalescePartitions` merge small ones towards `advisoryPartitionSizeInBytes` (64 MB). Databricks also supports `spark.sql.shuffle.partitions=auto` (auto-optimised shuffle). Non-AQE contexts (structured streaming stateful ops fix the partition count at first checkpoint - cannot be changed without a new checkpoint) need an explicit, well-chosen value.

**Q3 (Intermediate). Explain the join strategies and how Spark picks one.**

Order of preference for equi-joins (roughly): broadcast hash join if one side's estimated size <= `spark.sql.autoBroadcastJoinThreshold` (10 MB) or hinted; shuffled hash join if `spark.sql.join.preferSortMergeJoin=false` and one side is much smaller (3x) and fits per-partition hash maps; sort-merge join (default for large/large); broadcast nested loop join for non-equi joins with a small side; cartesian product for cross joins without condition (requires explicit `crossJoin()` or `spark.sql.crossJoin.enabled=true` in Spark 2.x; allowed by default in 3.x). Hints override statistics (`BROADCAST`, `MERGE`, `SHUFFLE_HASH`, `SHUFFLE_REPLICATE_NL`). AQE converts SMJ to BHJ at runtime if a side turns out small after filtering (threshold `spark.sql.adaptive.autoBroadcastJoinThreshold`, default inherits the static one), and can convert to local shuffled hash join.

**Q4 (Advanced). A broadcast join OOMs the driver. Why, and what are the fixes?**

The broadcast table is collected to the driver, built as a hash relation, then broadcast to executors. With estimated size under threshold but actual size much larger (stale stats, compressed Parquet inflates 5-10x in memory, wide strings), driver memory or `spark.driver.maxResultSize` is exhausted; executors can also OOM holding the relation per JVM. Fixes: lower the threshold or remove explicit hint; ensure accurate stats; filter/project before broadcasting; raise driver memory; use shuffled hash/SMJ. AQE uses runtime sizes, reducing mis-estimation.

**Q5 (Intermediate). `cache()` vs `persist()` vs `checkpoint()`: differences and when each is right?**

`cache()` = `persist(MEMORY_AND_DISK)` for DataFrames (deserialised in memory, spills to disk); lineage kept; recomputed if blocks evicted/lost. `persist(level)` chooses storage. `checkpoint()` writes to reliable storage, truncates lineage, requires `setCheckpointDir`; `localCheckpoint()` writes to executor local storage (fast, not fault tolerant). Use cache for reuse in same app; checkpoint for very long lineages (iterative ML/graph) or to cut recomputation cost after expensive deterministic steps. In Databricks, the disk cache (Delta cache) caches remote Parquet files on local SSD automatically, separate from Spark cache.

**Q6 (Advanced). Describe Spark's unified memory model and an OOM where heap is fine but container is killed.**

Heap = 300 MB reserved + (heap - 300MB) x `spark.memory.fraction` (0.6) for unified region (execution + storage; storage protected up to `spark.memory.storageFraction` = 0.5 of that; execution can evict storage but not vice-versa beyond the boundary) + the remainder "user memory". Off-heap: `spark.memory.offHeap.enabled/size`. Container memory = heap + `spark.executor.memoryOverhead` (default max(384 MB, 0.10 x heap); for PySpark also `spark.executor.pyspark.memory` cap). Killed-by-YARN/K8s "Container killed ... exceeding memory limits" happens when non-heap use (Python workers, Arrow buffers, netty shuffle buffers, JNI/Photon, thread stacks) exceeds overhead. Fix: raise overhead, reduce Python UDF batch (`spark.sql.execution.arrow.maxRecordsPerBatch`, default 10000), fewer cores per executor.

**Q7 (Intermediate). Why are Python UDFs slow and what are the alternatives?**

Rows are pickled to Python worker processes, evaluated row-by-row, pickled back; breaks whole-stage codegen and Photon, blocks optimisation, adds JVM<->Python serialisation. Alternatives in order: built-in functions/SQL expressions; `pandas_udf` (Arrow batches, vectorised); `mapInPandas`/`applyInPandas`; Scala/Java UDFs registered from JARs; Arrow-optimised Python UDFs (`spark.sql.execution.pythonUDF.arrow.enabled`, Spark 3.5+) and Python UDTFs (3.5+).

```python
import pandas as pd
from pyspark.sql.functions import pandas_udf

@pandas_udf("double")
def zscore(s: pd.Series) -> pd.Series:
    return (s - s.mean()) / s.std()          # NOTE: mean/std are per Arrow batch, not per group!
```
Gotcha above: scalar pandas UDFs see arbitrary batches; use `groupBy().applyInPandas` for per-group statistics.

**Q8 (Advanced). What does dynamic partition pruning do and when does it fail?**

For a fact table partitioned by `date` joined to a filtered dimension, DPP (`spark.sql.optimizer.dynamicPartitionPruning.enabled`, default true) injects a runtime subquery from the dimension's filtered join keys as a partition filter on the fact scan (reusing the broadcast result when possible). Requires: join key is a partition column of the fact table, the other side has a selective filter, the pruning side is a file-based source (Parquet/ORC/Delta in Databricks), and the cost heuristic (`...pruningSideExtraFilterRatio`) says it's worthwhile. Fails when the join key isn't the partition column, fact is not partitioned (use clustering/data skipping + Delta's runtime file pruning instead), or the dim filter isn't selective.

**Q9 (Intermediate). Explain `repartition` vs `coalesce` and the trap with `coalesce(1)` before write.**

`repartition(n)` = full shuffle, balanced; `repartition(cols)` hash by key. `coalesce(n)` merges existing partitions without shuffle (narrow). Trap: `coalesce` pushes up the pipeline: `df.filter(...).join(...).coalesce(1)` makes the *whole stage* run with 1 task unless a shuffle precedes (AQE or repartition). Use `repartition(1)` when you need a single file but upstream parallelism, and understand the single-writer bottleneck.

**Q10 (Advanced). Exactly-once in Structured Streaming: what are the three requirements and where can you still get duplicates?**

Replayable source (offsets), checkpointed progress (offset log + commit log, state store), idempotent/transactional sink. Duplicates can occur with non-idempotent `foreachBatch` side-effects (batch replay after failure between sink write and commit log), sinks that don't dedup (Kafka sink is at-least-once), source-side duplicates (producer retries), and changing the checkpoint/start offsets. Delta sink is idempotent per (queryId, batchId) via `txnAppId`; in `foreachBatch` set `txnAppId`/`txnVersion` options on Delta writes.

**Q11 (Advanced). Explain watermark semantics precisely. What does the engine do with a late row?**

Watermark = max(event time seen) - delay, advanced at batch boundaries (the value used in batch N is computed from data up to batch N-1). State for windows with end <= watermark is finalised/evicted; rows whose event time is older than the watermark may be dropped (guarantee only in one direction: data later than the threshold *may* be dropped, data within the threshold is *guaranteed* to be aggregated). In `append` mode a window result is emitted only after the watermark passes window end; `update` mode emits updates each batch; `complete` mode keeps all state (no eviction). With multiple input streams, `spark.sql.streaming.multipleWatermarkPolicy` (default `min`) decides the global watermark. Watermark needs the event-time column unchanged through the plan (it is attached as metadata to that attribute).

**Q12 (Intermediate). Why does `df.count()` sometimes take 10x longer after `join`, even though count doesn't need columns?**

Count after join still needs the join (to know cardinality), but Catalyst prunes all unneeded columns, so scans read only join keys; if the plan is slow, it is the join/shuffle. Conversely `count()` on a plain table is metadata/footers only. For Delta, count without filter can be answered from file-level stats (`numRecords`) in some engine versions - don't rely on it.

**Q13 (Advanced). Describe the Delta Lake concurrency model. Two MERGEs run concurrently on the same table: when does one fail?**

Optimistic concurrency: a writer reads a snapshot version, performs its work, then attempts to commit version N+1 by atomically creating the log file. If another commit landed, the loser checks for logical conflicts: did the concurrent commit add/remove files that *this transaction read* (per its predicate/read set) or removed files it also rewrote? Exceptions: `ConcurrentAppendException` (files added matching read predicate), `ConcurrentDeleteReadException`, `ConcurrentDeleteDeleteException`, `ConcurrentTransactionException`, `MetadataChangedException`, `ProtocolChangedException`. Isolation level default `WriteSerializable` (allows some reorderings of blind appends); `Serializable` is stricter. Mitigation: make the MERGE condition include partition/cluster predicates so read sets are disjoint; row-level concurrency (Databricks, with deletion vectors/liquid clustering) reduces conflicts for different rows in the same file; retry with backoff.

**Q14 (Advanced). VACUUM with retention 0 on a table being streamed: what breaks?**

VACUUM removes files not referenced by the current version and older than retention. Retention below the default 7 days requires disabling `spark.databricks.delta.retentionDurationCheck.enabled` (safety check). Concurrent readers/streams that are still reading a snapshot (long queries) or a stream that is behind and needs files from older versions will hit `FileNotFoundException`; time travel beyond retention stops working; also cloning/CDF readers. Keep retention >= longest-running query/stream lag + safety margin.

**Q15 (Intermediate). What is the difference between `orderBy` and `sortWithinPartitions`?**

`orderBy` = global sort via range partitioning (sampling job to compute range bounds, shuffle, local sort) - extra job for sampling and skew in range boundaries on skewed data; `sortWithinPartitions` = local sort, no shuffle. For writing sorted files per partition (better compression and data skipping) use `repartitionByRange(...).sortWithinPartitions(...)`.

**Q16 (Advanced). A job has a stage with 40,000 tasks of 50 ms each and 90% scheduler delay. Diagnose.**

Task-launch overhead dominates: too many tiny partitions (small files or over-partitioned). Driver becomes bottleneck (task serialisation, listener bus, `MapOutputTracker`). Fix: compaction / `maxPartitionBytes` up; `spark.sql.files.openCostInBytes` considered when packing files into partitions; coalesce; fewer shuffle partitions; enable AQE coalescing; check `spark.driver.cores`/memory; check `listenerbus` queue dropping events in logs.

**Q17 (Intermediate). Dynamic allocation: how does it work and why does it need shuffle tracking?**

Executors are requested when tasks are backlogged and released after idle (`spark.dynamicAllocation.executorIdleTimeout`, 60 s). Removing an executor deletes its shuffle files; to avoid recomputation you need an external shuffle service, or `spark.dynamicAllocation.shuffleTracking.enabled` (K8s, no ESS) so executors holding needed shuffle data are not released, or (Spark 3.4+ on K8s / Databricks) storage migration (`spark.storage.decommission.*`). On Databricks, autoscaling is a platform feature with its own logic (enhanced autoscaling for DLT).

**Q18 (Advanced). Explain bucketing and when it beats shuffle joins. Why is it rarely used on Databricks/Delta?**

`bucketBy(n, col)` + `sortBy` pre-partitions data at write so equi-joins/aggregations on that column on both tables with the same bucket count skip the shuffle. Costs: Hive-compatible bucket files, only for saveAsTable, tied to a fixed bucket count, hard to evolve, small-file risk, and unsupported by Delta tables (Delta doesn't support bucketing). With Delta, rely on AQE, broadcast, liquid clustering/Z-order and storage-partitioned joins in Iceberg (SPJ in Spark 3.3+ for V2 sources).

### Part B — Databricks

**Q19 (Intermediate). Compare all-purpose, job, and serverless compute; when do you use each?**

All-purpose: interactive development/ad hoc, shared, billed at the higher all-purpose DBU rate, keeps running until terminated. Job compute: ephemeral cluster per run (or serverless), lower DBU rate, ideal for production. Serverless (jobs/notebooks/warehouses/pipelines): Databricks-managed, fast start, per-second billing, no idle, constraints on configs/libraries/network; best for bursty workloads and BI. SQL warehouses: Photon-based, T-shirt sizing, classic/pro/serverless types.

**Q20 (Intermediate). Explain Unity Catalog privilege inheritance and the minimum grants for a user to query a table.**

Securables: metastore > catalog > schema > table/view/volume/function/model. Privileges granted at a level inherit to children (e.g. `SELECT` on schema applies to all current and future tables). Minimum: `USE CATALOG` on the catalog, `USE SCHEMA` on the schema, `SELECT` on the table. Ownership implies all privileges plus ability to grant. For views: the view owner needs access to the underlying tables; the querying user only needs `SELECT` on the view (definer-rights semantics) - the basis of secure views/dynamic views. Row filters and column masks are functions attached to tables.

**Q21 (Advanced). How do row filters/column masks work and what's the performance implication?**

A SQL UDF is registered and attached (`ALTER TABLE ... SET ROW FILTER fn ON (cols)`, `ALTER COLUMN ... SET MASK fn`); on read, the engine injects the function into the plan for any principal (evaluating `is_account_group_member()`, `current_user()`). Filters are applied after scan so data skipping on the filter predicate may not apply; keep functions simple/deterministic, avoid subqueries to large tables; they force fine-grained access enforcement so on dedicated compute the query is routed through serverless filtering. ABAC (tag-driven policies) scales this across many tables - verify availability in your region/workspace.

**Q22 (Advanced). What's the difference between a streaming table, a materialised view, and a regular view in Databricks SQL / DLT?**

View: stored query, recomputed each read. Materialised view: precomputed result stored as a table, refreshed incrementally when possible (managed by pipeline; incremental refresh depends on operators supported), good for gold aggregates and BI. Streaming table: Delta table with an attached streaming flow that ingests append-only sources incrementally (Auto Loader/Kafka/other streaming tables); state tracked via checkpoint; refresh = process new data. Use streaming tables for ingestion and append-only transforms; MVs for aggregations/joins requiring recompute logic.

**Q23 (Intermediate). Explain Auto Loader's schema handling.**

`cloudFiles.schemaLocation` stores inferred schema history; inference samples files (`cloudFiles.schemaInference.sampleSize.numBytes` default 50 GB / `numFiles` 1000). For text formats columns default to strings unless `cloudFiles.inferColumnTypes=true`. `cloudFiles.schemaEvolutionMode`: `addNewColumns` (default when no schema provided; stream fails once on new columns, then restarts with updated schema), `rescue` (new columns go to `_rescued_data`), `failOnNewColumns`, `none`. `_rescued_data` captures type mismatches and unexpected columns as JSON. Combine with `schemaHints` for known types.

**Q24 (Advanced). A Workflow job's task 3 of 6 failed after 2 hours. How do you recover without rerunning everything, and what must your tasks guarantee?**

Use Repair Run: reruns the failed task and its dependents using successful upstream outputs. Tasks must be idempotent (partition overwrite, MERGE, idempotent token) and parameterised by run date, not wall clock, because repair may run on a later day. Task values (`dbutils.jobs.taskValues`) from upstream tasks are retained. Retries (`max_retries`, `min_retry_interval_millis`, `retry_on_timeout`) handle transient failures; use `run_if` (e.g. `ALL_DONE`) for cleanup/notify tasks; `For each` tasks for fan-out over lists with concurrency limits.

**Q25 (Intermediate). Why should production jobs run as service principals?**

Decouples execution from a person's lifecycle (leaving employees, expired tokens), supports least-privilege grants, provides stable audit identity, and allows UC ownership of produced objects. Use OAuth M2M or OIDC federation; set job `run_as`.

**Q26 (Advanced). Describe how you would migrate from Hive metastore tables (DBFS mounts, instance profiles) to Unity Catalog with minimal downtime.**

Assess (UCX or manual inventory of tables, mounts, jobs, init scripts, libraries, ACLs); set up metastore, storage credentials, external locations, catalogs by domain/env; migrate external tables by `SYNC` (registers metadata, keeps data, both metastores can point to the same path - writes from both sides risk divergence, so cut writers over together) or recreate with `LOCATION`; managed Hive tables need `DEEP CLONE`/CTAS (data copy) or upgrade tooling; convert permissions (table ACLs -> UC grants, groups at account level); update code paths (mounts -> volumes/tables), compute (access mode, DBR >= LTS supporting UC), jobs `run_as`; dual-run validate; decommission. Special cases: streaming checkpoints referencing old paths, views referencing hive_metastore three-part names, libraries needing allowlisting on standard compute.

**Q27 (Advanced). What does Photon not accelerate, and how do you tell from a plan?**

Python/Scala UDFs, RDD API, some complex-type operations, certain expressions not yet vectorised, streaming stateful operators (partial), writes to unsupported formats. In the plan/Query Profile, Photon operators appear as `Photon*`; a non-Photon node between Photon nodes introduces row<->columnar transitions (`ColumnarToRow`/`RowToColumnar`) and signals fallback; the Query Profile/Spark UI shows "Photon" percentage and fallback reasons.

### Part C — Design and debugging

**Q28 (Advanced). Design question: how do you guarantee exactly-once for a Kafka -> Delta stream when the job is redeployed with changed logic?**

Keep the checkpoint if the query logic change is compatible (stateless changes, adding columns); changes to stateful operators (aggregation keys, window, dedup keys, number of shuffle partitions) are incompatible and fail on restart ("Error reading streaming state"). For incompatible changes: stop, record the last processed offsets (progress JSON / bronze max offsets per partition), start a new checkpoint with `startingOffsets` set to those offsets (JSON `{"topic":{"0":123,...}}`), or rebuild state from bronze by replaying with a bounded `startingTimestamp`. Delta sink idempotence (`txnAppId`) is per query id, so a new checkpoint is a new application id: dedup downstream by (partition, offset) or key to avoid duplicates at the boundary.

**Q29 (Intermediate). A daily job's runtime doubled with no code change. What do you check first?**

Input volume growth; file count/small files; new skew (hot key); plan change (join strategy flipped after stats/threshold or after a DBR upgrade); cluster change (spot instances replaced by on-demand? node type? autoscaling min lowered); competing workloads on shared cluster/warehouse; storage throttling; table growth making MERGE rewrite more files; checkpoint/state growth in streaming. Compare Spark UI of a good vs bad run side by side (stage durations, input size, shuffle sizes, task skew).

**Q30 (Advanced). You must deduplicate 5 TB of events by `event_id` daily, with duplicates possible across days. Options and trade-offs.**

(a) Batch window dedup: `dropDuplicates(["event_id"])` on the day's data is a full shuffle on a high-cardinality key - fine, but cross-day duplicates require joining against history. (b) `MERGE` into silver with `WHEN NOT MATCHED INSERT`: needs a pruning predicate (e.g. `t.event_date >= s.event_date - 2`) to avoid scanning the full table; cluster/partition by event date and add a bloom filter or cluster on `event_id`. (c) Streaming `dropDuplicatesWithinWatermark` bounded to a horizon (state size = keys within horizon). (d) Hash-bucket the key space (`pmod(hash(event_id), 256)`) as partition-like cluster key to reduce MERGE scan scope. Choose by max duplicate lag: <= 1 day -> (c) or windowed (b); unbounded -> (b)+index.

**Q31 (Advanced). A streaming job's micro-batch duration grows linearly over days. Causes?**

State growth without watermark eviction (missing/never advancing watermark - e.g. event time column from an idle partition holds the global watermark back, or `outputMode complete`), growing Delta log without checkpoints (rare), small file accumulation in the sink making each batch's commit slower, source lag accumulating (batch sizes growing), RocksDB state compaction. Evidence: `stateOperators.numRowsTotal`, `memoryUsedBytes`, `numFilesOutput` per batch, `durationMs.addBatch/commitOffsets/triggerExecution` breakdown.

**Q32 (Intermediate). What do you put in a runbook for "pipeline late" alerts?**

Check upstream landing (arrival time, file counts vs expected), job run state (queued? waiting for cluster? failed/retrying), cluster events (spot loss, quota errors, init script failures), Spark UI slow stage, data volume anomaly, downstream impact, escalation path, the safe repair command (repair run / backfill parameters), and rollback (RESTORE, previous bundle version).

---

## Worked examples

### Example 1: fix a 3-hour daily job

Symptom: `orders_enriched` job grew from 40 min to 3 h 10 min over a month. Query:

```python
orders = spark.table("main.silver.orders")             # 2.4 TB, 310k files
customers = spark.table("main.silver.customers")       # 90 GB
enriched = (orders.join(customers, "customer_id", "left")
            .withColumn("risk", risk_udf("amount", "country"))     # Python UDF
            .groupBy("country", "order_date").agg(F.sum("amount").alias("rev")))
enriched.write.mode("overwrite").saveAsTable("main.gold.rev_by_country")
```

Step 1 - locate: Spark UI Jobs tab: job with 3 stages dominating. Stage 4 (join) takes 2 h 20 min.

Step 2 - classify: Stage 4 summary: Duration min 8 s, median 41 s, max 2 h 11 min; Shuffle Read Size max 38 GB vs median 140 MB; Spill (disk) 190 GB on the max task. Classic skew. The SQL tab shows `SortMergeJoin` and `AQEShuffleRead` with no skewed partitions split. A key histogram identifies the cause:

```python
orders.groupBy("customer_id").count().orderBy(F.desc("count")).show(3)
# customer_id | count
# NULL        | 1,040,000,000     (guest checkouts, ~22% of rows)
# 8800123     |     9,100,000
```

Why AQE did not rescue it: the NULL group is one giant shuffle partition; splitting it is limited by how the map-side data is laid out, and the work is pure waste anyway because NULL keys never match in an equi-join.

Step 3 - fix: nulls never match in an equi-join; separate them.

```python
valid = orders.where("customer_id IS NOT NULL").join(customers, "customer_id", "left")
guest = (orders.where("customer_id IS NULL")
         .select("*", *[F.lit(None).cast(f.dataType).alias(f.name)
                                 for f in customers.schema.fields if f.name != "customer_id"]))
enriched = valid.unionByName(guest)
```

Also: replace the Python UDF with SQL `CASE` / `pandas_udf`; compaction (`OPTIMIZE` on orders: 310k files at 7.7 MB avg -> 5k files); broadcast hint not applicable (90 GB).

Step 4 - verify: join stage max/median ratio 3x; total runtime 38 min. Under the hood: by removing the NULL partition, the hash distribution is uniform; the UDF replacement lets Photon execute the pipeline end-to-end; compaction cuts task count from 310k to 20k, cutting scheduler overhead and S3 request cost.

### Example 2: replay-safe CDC upsert

Goal: prove idempotence of the `_lsn`-guarded MERGE from section 5 with a unit-test-able sequence.

```python
from pyspark.sql import functions as F
from delta.tables import DeltaTable

spark.sql("CREATE TABLE IF NOT EXISTS main.test.cust (id INT, name STRING, _lsn BIGINT) USING DELTA")

def apply(events):
    ev = spark.createDataFrame(events, "id INT, name STRING, op STRING, lsn BIGINT")
    (DeltaTable.forName(spark, "main.test.cust").alias("t")
        .merge(ev.alias("s"), "t.id = s.id")
        .whenMatchedDelete(condition="s.op = 'd' AND s.lsn >= t._lsn")
        .whenMatchedUpdate(condition="s.op <> 'd' AND s.lsn >= t._lsn",
                           set={"name": "s.name", "_lsn": "s.lsn"})
        .whenNotMatchedInsert(condition="s.op <> 'd'",
                              values={"id": "s.id", "name": "s.name", "_lsn": "s.lsn"})
        .execute())

apply([(1, "ann",  "c", 100)])
apply([(1, "anna", "u", 120)])
apply([(1, "ann2", "u", 110)])      # late, older lsn: ignored
apply([(1, "anna", "u", 120)])      # replay of batch 2: no change
apply([(1, None,   "d", 130)])      # delete
apply([(1, "ghost","u", 125)])      # late update after delete: the row does not exist -> NOT MATCHED, op <> 'd' -> RESURRECTED (bug!)
```

The last step exposes the classic hole: after a hard delete, an older late event re-inserts the row. Fixes:

1. Soft delete: keep the row with `_is_deleted = true` and `_lsn = 130`; late update with lsn 125 is ignored by the guard. Purge tombstones after a retention window larger than max out-of-order lag.
2. Or maintain a small tombstone table `(id, delete_lsn)` and add `AND NOT EXISTS (tombstone)` to the insert path.

Under the hood: MERGE runs two phases - an inner join of source and target to find touched files, then a rewrite of touched files with the changes applied (outer join); with deletion vectors enabled, matched rows are marked deleted rather than rewriting the Parquet files; with `_lsn` conditions the conditional clauses are evaluated per matched row, so a replayed batch matches rows but applies no actions, so replays tend to be cheap (verify with the MERGE operation metrics `numTargetRowsUpdated`, `numTargetFilesRemoved` in `DESCRIBE HISTORY`).

### Example 3: clickstream capacity and cost

Inputs: 150 MB/s peak, 50 MB/s average ingest; JSON parse + dedup + write.

```text
Step 1 - throughput per core (measured by a 10-minute load test, not guessed):
   bronze (parse JSON string only, write):   ~35 MB/s per core
   silver (from_json, dedup state, write):   ~12 MB/s per core
Step 2 - cores for peak: bronze 150/35 = 4.3; silver 150/12 = 12.5 -> 17 cores; apply 2x headroom for GC/state/compaction -> 34 cores.
Step 3 - choose nodes: 4 x 16-core workers (64 cores, ~2x headroom for catch-up after outage).
Step 4 - catch-up capacity: after a 2 h outage backlog = 2 h x 50 MB/s = 360 GB. Theoretical silver capacity at 64 cores = 64 x 12 = 768 MB/s, but the Kafka source gives one task per partition, so with 48 partitions parallelism is capped at 48 x 12 = 576 MB/s. Drain rate = 576 - 50 = 526 MB/s -> 360,000 MB / 526 = ~11.4 min. (Use maxOffsetsPerTrigger to keep catch-up batches bounded, or `minPartitions` to split partitions.)
Step 5 - cost: (VM $/h + DBU $/h) x 24 h / 4.3 TB per day = $ per TB ingested. Use your own price list; track this KPI over time.
Step 6 - validate: run at 2x expected peak in staging for 1 hour; watch batchDuration < 0.7 x trigger, state size slope flat, no spill.
```

Lesson: derive cores from *measured* MB/s per core per stage, and cap by source partition count; always compute catch-up time, since SLA breaches come from recovery, not steady state.

---

## Cheat sheet

| Area | Item | Default / Value |
|---|---|---|
| Shuffle | `spark.sql.shuffle.partitions` | 200 |
| AQE | `spark.sql.adaptive.enabled` | true (3.2+) |
| AQE | `spark.sql.adaptive.advisoryPartitionSizeInBytes` | 64 MB |
| AQE skew | `skewedPartitionFactor` / `skewedPartitionThresholdInBytes` | 5.0 / 256 MB |
| Broadcast | `spark.sql.autoBroadcastJoinThreshold` | 10 MB (-1 disables) |
| Input splits | `spark.sql.files.maxPartitionBytes` | 128 MB |
| Memory | `spark.memory.fraction` / `storageFraction` | 0.6 / 0.5 |
| Overhead | `spark.executor.memoryOverhead` | max(384 MB, 10% heap) |
| Driver result cap | `spark.driver.maxResultSize` | 1 GB |
| Speculation | `spark.speculation` | false |
| Streaming | `maxOffsetsPerTrigger`, `failOnDataLoss`, `startingOffsets` | unbounded / true / latest (streaming) |
| Delta retention | `delta.deletedFileRetentionDuration` / `delta.logRetentionDuration` | 7 days / 30 days |
| Delta skipping | `delta.dataSkippingNumIndexedCols` | 32 |
| Layout | Liquid clustering | `CLUSTER BY (a,b)`; up to 4 keys; no partition/ZORDER combination |
| Triage | Spark UI | Stage summary metrics (max vs median), Spill, GC, Shuffle read, SQL tab plan |
| Plan | Commands | `df.explain("formatted")`, `EXPLAIN COST`, `DESCRIBE DETAIL`, `DESCRIBE HISTORY` |
| Cost | System tables | `system.billing.usage`, `system.billing.list_prices`, `system.compute.clusters`, `system.query.history` |
| Streaming health | Progress fields | `inputRowsPerSecond`, `processedRowsPerSecond`, `durationMs`, `stateOperators`, `eventTime.watermark` |
| Interview frame | Order | Clarify -> capacity -> architecture -> semantics -> failure -> ops -> trade-offs |

Methodology one-liners:

- Slow job: locate -> classify -> confirm with metrics -> cheapest fix first -> verify.
- Skew: filter nulls -> broadcast -> AQE -> isolate hot keys -> salt -> pre-aggregate.
- Delta: measure files/size -> choose clustering -> compact -> stats -> maintenance automation.
- Cost: attribute -> eliminate idle -> right-size -> optimise worst jobs -> commit last.

---

## Quiz

**1.** A stage's Summary Metrics show Duration median 40 s, max 2 h; Shuffle Read max 38 GB vs median 140 MB. The most likely cause is:
A. Insufficient executor memory overhead  B. Data skew  C. Slow network  D. Too few shuffle partitions only

**2.** In a Debezium-to-Delta MERGE, the most robust ordering key within a Postgres source is:
A. Kafka arrival timestamp  B. `ts_ms`  C. `source.lsn`  D. Spark `current_timestamp()`

**3.** Which change to a streaming query typically requires a new checkpoint?
A. Adding a stateless filter  B. Changing the grouping key of a stateful aggregation  C. Changing the sink table's comment  D. Raising `maxOffsetsPerTrigger`

**4.** Why does `append` mode with a 2-minute watermark and 5-minute windows give > 7-minute latency for a window's result?
A. Triggers are slow  B. The window is only emitted after the watermark passes the window end  C. Kafka batching  D. Delta commit time

**5.** Photon is cheaper than standard runtime for a job when:
A. It uses Python UDFs  B. Speedup exceeds the DBU rate ratio  C. It is a tiny job  D. Always

**6.** With AQE enabled, which skew scenario is NOT handled automatically?
A. Skewed sort-merge join partition  B. Skewed `Window.partitionBy` key  C. Many small shuffle partitions  D. SMJ that could become broadcast

**7.** The best first step when a job slows down with no code change is:
A. Double the cluster  B. Compare Spark UI of a good run vs bad run  C. Rewrite in Scala  D. Disable AQE

**8.** For a table filtered mostly on `customer_id` and `order_ts` and prone to small files, the preferred modern layout is:
A. Partition by customer_id  B. Liquid clustering on (order_ts, customer_id)  C. Partition by order_ts (second granularity)  D. No layout, rely on cache

**9.** The largest typical saving from moving scheduled notebooks off all-purpose clusters comes from:
A. Faster Spark  B. Lower DBU rate and no idle time on job compute  C. Better compression  D. Fewer partitions

**10.** In the clickstream sizing, why cap parallelism by Kafka partitions?
A. Spark can't read more tasks  B. Each Kafka partition is read by one task per micro-batch (unless `minPartitions` splits), so partitions bound read parallelism  C. Kafka limits consumers  D. Delta limits files

<details markdown="1">
<summary>Answers</summary>

1. B - one task receives a huge share of the data; max >> median is the skew signature.
2. C - log sequence number is the source's authoritative order.
3. B - stateful operator schema/keys/partitioning changes invalidate stored state.
4. B - the result is emitted only after watermark >= window end (watermark lags max event time by the delay).
5. B - Photon doubles the DBU rate roughly, so it must be more than ~2x faster to pay off.
6. B - AQE does not split a window partition; handle it manually.
7. B - evidence before changes; diff the runs.
8. B - liquid clustering clusters incrementally and tolerates key changes without static partitions.
9. B - job compute is billed at a lower rate and ephemeral.
10. B - the Kafka source maps partitions to Spark tasks (`minPartitions` can split further).

</details>

---

## Scenario-based problems

### Scenario 1: skewed nightly join OOMs

Context: Fact table `events` (4 TB, 18B rows), dim `accounts` (120 GB). Join on `account_id`; 30% of events have `account_id = 'UNKNOWN'` and 2% belong to one enterprise account. Cluster: 40 x 16-core workers, 128 GB each. Spark UI: stage 7: 20,000 tasks, 19,990 finish in 3 min; 10 tasks run 5+ hours and some die with `java.lang.OutOfMemoryError: Java heap space` after spilling 400 GB. AQE is on. Must finish < 90 min.

Starter code:

```python
events = spark.table("main.silver.events")
accounts = spark.table("main.silver.accounts")
out = events.join(accounts, "account_id", "left")
out.write.mode("overwrite").saveAsTable("main.gold.events_enriched")
```

<details markdown="1">
<summary>Solution</summary>

Reasoning: `UNKNOWN` (30% of rows) and the enterprise account (2%) are hot keys; every row of a key lands in one shuffle partition. AQE skew-join splitting can help the stream side of a sort-merge join, but a 5B-row single key is far beyond what splitting recovers in the time budget, and the work on `UNKNOWN` is pure waste anyway. Remove the structural cause instead of fighting the optimiser:

1. `UNKNOWN` never has real dim attributes - skip the join for those rows and fill with default columns.
2. Isolate the enterprise hot key and join it via broadcast of just that one dim row (tiny!).
3. Remaining rows join with a standard SMJ with AQE.

```python
from pyspark.sql import functions as F

HOT = ["ENT-0001"]
dim_cols = [f for f in accounts.schema.fields if f.name != "account_id"]

unknown = (events.where("account_id = 'UNKNOWN'")
    .select("*", *[F.lit(None).cast(f.dataType).alias(f.name) for f in dim_cols]))

hot_dim = accounts.where(F.col("account_id").isin(HOT))           # 1 row -> broadcast
hot = events.where(F.col("account_id").isin(HOT)).join(F.broadcast(hot_dim), "account_id", "left")

rest = (events.where(~F.col("account_id").isin(HOT + ["UNKNOWN"]))
        .join(accounts, "account_id", "left"))

out = rest.unionByName(hot).unionByName(unknown)
(out.write.mode("overwrite").saveAsTable("main.gold.events_enriched"))
```
Make the hot-key list data-driven (top-N keys > 0.1% of rows from a nightly `groupBy().count()` stored in a config table). Also set `spark.sql.adaptive.skewJoin.enabled=true` (already) for the residual. Expected result: no task above ~3x median; total ~50-70 min. Avoid the temptation to scale the cluster: it would not fix the straggler tasks.
</details>

### Scenario 2: stream loses data after a deploy

Context: stream at 45k events/s; after a deploy the query restarted with a *new* checkpoint (someone changed the path) and `startingOffsets=latest`. Three hours of data are missing from silver. Kafka retention is 3 days. Constraints: no duplicates in silver, fix within the hour.

<details markdown="1">
<summary>Solution</summary>

1. Stop the new query. Determine the gap: last committed offsets in the *old* checkpoint (`offsets/` + `commits/` dirs; the highest committed batch's offsets per partition), or `SELECT partition, max(offset) FROM bronze GROUP BY partition` if bronze stores Kafka metadata (it should - this is why we store `partition`/`offset`).
2. Start a one-off backfill query to a *separate* checkpoint with explicit `startingOffsets` JSON built from the max bronze offsets + 1 and `endingOffsets` (batch read) equal to the new query's first offsets (from the new checkpoint's first batch or by bronze min offset after the gap).

```python
import json
from pyspark.sql import functions as F

# First offset NOT yet in bronze, per partition
last = {r.partition: r.mx + 1 for r in
        spark.table("main.bronze.clicks_raw").groupBy("partition")
             .agg(F.max("offset").alias("mx")).collect()}
start = json.dumps({"clicks": {str(p): o for p, o in last.items()}})

gap = (spark.read.format("kafka")
       .option("kafka.bootstrap.servers", BOOTSTRAP).option("subscribe", "clicks")
       .option("startingOffsets", start)
       .option("endingOffsets", end_json)      # JSON of the offsets where the new stream started
       .load())                                 # (exclusive), read from its checkpoint offsets/0 file

# Apply the SAME projection as the bronze stream so the schemas match
(gap.select(F.col("key").cast("string").alias("k"), F.col("value").cast("string").alias("raw"),
            "topic", "partition", "offset", F.col("timestamp").alias("kafka_ts"))
    .withColumn("_ingest_ts", F.current_timestamp())
    .write.mode("append").saveAsTable("main.bronze.clicks_raw"))
```
3. Silver is downstream via stream from bronze: since bronze is append-only Delta, the silver stream picks the new rows up, but late rows may fall below the watermark -> they'd be dropped from stateful dedup/windows. Handle by running the backfill for silver as a *batch* job over the gap window with `dropDuplicates(["event_id"])` and MERGE into silver (insert if not matched), outside the stream's state.
4. Prevent: checkpoint path owned by the bundle/job config (not a notebook parameter), `failOnDataLoss=true`, deployment checklist and an automatic check that fails if a new checkpoint is created for an existing target table (compare to `DESCRIBE HISTORY` of last streaming `txnAppId`).
</details>

### Scenario 3: 90-second dashboard query

Context: `main.sales.orders`, 3.2 TB, 180k files (18 MB avg), partitioned by `date, region, product` (41k partitions). Top query: `WHERE customer_id = ? AND order_ts >= current_date() - 30`. Medium serverless warehouse. Target < 5 s.

<details markdown="1">
<summary>Solution</summary>

Diagnosis: over-partitioning (41k partitions) -> tiny files; `customer_id` is not a partition or clustering column, so no data skipping; filter on `order_ts` prunes by date partition only if the predicate is on `date` column. Fix:

```sql
CREATE TABLE main.sales.orders_v2 CLUSTER BY (order_ts, customer_id)
AS SELECT * FROM main.sales.orders;

ALTER TABLE main.sales.orders_v2 SET TBLPROPERTIES (
  'delta.autoOptimize.optimizeWrite'='true',
  'delta.autoOptimize.autoCompact'='true');
OPTIMIZE main.sales.orders_v2;
ANALYZE TABLE main.sales.orders_v2 COMPUTE STATISTICS FOR ALL COLUMNS;
```
Swap via view or rename (`ALTER TABLE ... RENAME TO` with a short maintenance window; or keep the name stable via a view during migration). Validate with Query Profile: files read from 61k -> < 100, bytes 1.1 TB -> < 50 GB. Update writers (streaming/MERGE jobs) to the new table; enable predictive optimization. If the table must stay partitioned (external consumers), instead drop `product` and `region` from partitioning, keep `date`, and `OPTIMIZE ... ZORDER BY (customer_id)`.
</details>

### Scenario 4: idempotent daily load

Context: Daily job loads yesterday's data from bronze to silver; runs may be repeated (repair runs, backfills of arbitrary dates). Must be safe to run twice, must not touch other dates, must fail if the source day has fewer than 50% of the 7-day average rows. Starter:

```python
def load(run_date):
    df = spark.table("main.bronze.orders").where(f"ingest_date = '{run_date}'")
    df.write.mode("append").saveAsTable("main.silver.orders")   # BUG: not idempotent
```

<details markdown="1">
<summary>Solution</summary>

```python
from pyspark.sql import functions as F
from datetime import date, timedelta

def load(run_date: str):
    d = date.fromisoformat(run_date)               # validate; avoids SQL injection from job params
    src = (spark.table("main.bronze.orders")
           .where(F.col("ingest_date") == F.lit(run_date).cast("date")))

    cleaned = (src.where("order_id IS NOT NULL")
                  .dropDuplicates(["order_id", "order_version"])
                  .withColumn("order_date", F.to_date("order_ts")))

    # Volume gate (compare to trailing 7 days of silver)
    n = cleaned.count()
    hist = (spark.table("main.silver.orders")
            .where(F.col("ingest_date").between(d - timedelta(days=7), d - timedelta(days=1)))
            .groupBy("ingest_date").count().agg(F.avg("count")).first()[0])
    if hist and n < 0.5 * hist:
        raise ValueError(f"Volume gate failed for {run_date}: {n} rows vs avg {hist:.0f}")

    (cleaned.write.format("delta").mode("overwrite")
        .option("replaceWhere", f"ingest_date = DATE'{run_date}'")
        .saveAsTable("main.silver.orders"))

    spark.sql(f"""INSERT INTO main.ops.load_audit
                  VALUES ('silver.orders', DATE'{run_date}', {n}, current_timestamp())""")
```
One refinement: `cleaned` is computed twice (once for `count()`, once for the write). For large days, write first to a staging table or cache `cleaned`, or read the row count from the write's operation metrics in `DESCRIBE HISTORY`.

Why correct: `replaceWhere` atomically deletes and inserts the slice in one Delta commit, so a rerun replaces identical data; other dates untouched (the predicate must cover all written rows or Delta raises a constraint error); the gate prevents publishing partial data; table needs `ingest_date` in cluster/partition columns so the replace touches only relevant files. For concurrent backfills of different dates, disjoint predicates avoid `ConcurrentAppendException` when `ingest_date` is the partition/cluster key.
</details>

### Scenario 5: cut a $200k/month bill by 40%

Context: `system.billing.usage` shows 52% all-purpose, 30% jobs, 12% SQL, 6% other. 38% of all-purpose DBUs occur between 20:00 and 06:00 with near-zero CPU. Many jobs scheduled with `existing_cluster_id`. A single warehouse (4X-Large) runs 24x7 with auto-stop disabled; average concurrency 3 queries.

<details markdown="1">
<summary>Solution</summary>

Prioritised plan with evidence:

1. Idle night-time all-purpose burn (52% x 38% = ~20% of bill): enforce policy `autotermination_minutes = 20` (fixed, hidden); identify clusters with `system.compute.clusters` + utilisation; expected -15% of total.
2. Scheduled jobs on `existing_cluster_id`: switch to job clusters or serverless jobs through bundles; remove all-purpose from schedule; expected -8% to -12% (rate difference).
3. Warehouse: right-size from 4X-Large to Large or Medium with scaling 1-3 clusters; auto-stop 5-10 min; test with query history (p95 latency, queued time); expected -6% of total.
4. Spot for jobs workers with fallback; expected -5% (VM side).
5. Top-10 expensive jobs: apply skew/layout fixes (optional follow-up).
6. Guardrails: cluster policies, tag enforcement, budget alerts.

Sum: ~ -35% to -40% from items 1-4 alone; 5-6 take it past 40% and keep it there. Validate each step by the same query over 2 weeks, and monitor SLA regressions (job duration, query latency) so savings are not just moved cost.
</details>

### Scenario 6: feature freshness SLA missed

Context: Feature table `user_stats_5m` built with `append` mode, 5-minute windows, 2-minute watermark; fraud model requires features < 30 s old. Observed lag 7+ minutes.

<details markdown="1">
<summary>Solution</summary>

Cause: `append` emits a window only after watermark passes its end: lag = window length + watermark delay + trigger. Options: (1) sliding 1-minute windows with 10 s watermark (less late data tolerance; features approximations), (2) `update` mode + `foreachBatch` MERGE into the online store/feature table so current partial aggregates are visible (consumers must accept revisions), (3) compute "last 5 minutes" at serving time from a recent-events table (on-demand feature), keeping streaming aggregates only for longer windows (1 h, 24 h) where staleness of 1-2 minutes is acceptable. Recommended: (3) for the 5-minute feature + streaming for longer windows; document the semantic change and parity-test against offline recomputation.
</details>

---

## Review questions

A final self-test across the whole module. Answer out loud before reading the answer; aim for mechanism, limit, evidence and trade-off.

**1. An interviewer asks "how would you make this job faster?" before giving you any metrics. What is your first move?**
Ask for evidence, not guess: is this a regression or never fast, and which stage dominates wall-clock time? Then classify that stage from its task summary (skew, spill, shuffle fetch, scheduler overhead, Python time) before proposing a fix. Proposing "add nodes" first is the classic junior answer, because scaling does nothing for skewed or serial stages.

**2. Why must a `replaceWhere` predicate match the slice the job actually read, and what goes wrong otherwise?**
Idempotence comes from "recompute slice X, atomically replace slice X". If the job reads by ingest date but replaces by order date, one rerun either fails Delta's constraint check (rows outside the predicate) or, with the check disabled, deletes rows that arrived on other days. The read predicate and the overwrite predicate must describe the same set.

**3. In the CDC MERGE, why order by `source.lsn` instead of Kafka timestamp or `ts_ms`?**
The LSN (or binlog file and position) is the database's own commit order and is strictly increasing within a source. Kafka timestamps reflect when the connector produced the record, and `ts_ms` can tie or reflect connector time, so both can misorder two updates to the same row. Storing `_lsn` on the target and guarding every action with `s._lsn >= t._lsn` also makes replays and out-of-order batches harmless.

**4. Why does a hard-deleted row get resurrected by a late update, and how do you prevent it?**
After the delete the key is gone, so the late update finds no match and the `WHEN NOT MATCHED` insert branch fires. The LSN guard cannot help because there is no target row to compare against. Keep a soft-delete tombstone (row with `_is_deleted = true` and the delete's `_lsn`) for longer than the maximum out-of-order lag, or keep a separate tombstone table checked on insert.

**5. AQE is on, yet one task of a window function runs for an hour. Why didn't AQE fix it, and what would you do?**
AQE's skew handling splits skewed partitions of shuffle-based *joins*; a window function needs every row of a `partitionBy` key in one task to compute its ordering, so AQE cannot split it. Fixes: filter or separately handle the hot key, add a semantically safe secondary partition (for example per key and day, then combine), or replace the window with an aggregate that supports partial aggregation.

**6. How do you size Spark cores for a streaming ingest, and why is catch-up time the number that matters?**
Measure MB/s per core for each stage with a load test, divide peak throughput by it, add headroom, and cap read parallelism by the Kafka partition count (one task per partition per batch unless `minPartitions` splits them). Steady state is rarely where SLAs break; recovery after an outage is. Compute drain time as backlog / (capacity - ingest rate) and confirm it fits the freshness SLA.

**7. When is Photon cheaper, and why is the "speedup above roughly 2x" rule conservative?**
Photon is billed at a higher DBU rate, so on DBU cost alone it pays off only if the speedup exceeds the rate ratio. VM cost on classic compute is also time-proportional, and a shorter run cuts it too, so the true break-even speedup is lower than the DBU ratio. It still does not help Python UDF or RDD-heavy jobs, which fall back to the non-Photon engine.

**8. Why can `append` output mode not meet a 30-second freshness SLA for 5-minute windowed features?**
In `append` mode a window is emitted once, only after the watermark passes the window end, so latency is at least window length plus watermark delay plus trigger interval. To be fresh you either emit revising partial results (`update` mode into a keyed sink via `foreachBatch` MERGE) or compute short-horizon features at request time from a recent-events table.

**9. A selective dashboard query on a Delta table reads more than half of its files. What does that tell you and what do you change?**
Data skipping is not working: the filter columns are not clustered, so every file's min/max range covers the predicate value. Check `DESCRIBE DETAIL` for file count and layout, then cluster on the top queries' filter columns (liquid clustering, or Z-order on legacy layouts), compact small files, and make sure the predicates are on raw columns rather than functions of them.

**10. Where does most avoidable Databricks spend usually come from, and what keeps the savings from eroding?**
Scheduled work on all-purpose compute (higher rate plus idle time), clusters without auto-termination, and oversized always-on SQL warehouses usually dominate, followed by inefficient jobs. Savings stick only with guardrails: cluster policies that enforce auto-termination and job compute, mandatory cost tags, budget alerts, and a per-pipeline cost KPI tracked release over release from `system.billing.usage`.

---

## References

- Apache Spark documentation: https://spark.apache.org/docs/latest/
- Spark SQL performance tuning guide: https://spark.apache.org/docs/latest/sql-performance-tuning.html
- Spark configuration reference: https://spark.apache.org/docs/latest/configuration.html
- Structured Streaming programming guide: https://spark.apache.org/docs/latest/structured-streaming-programming-guide.html
- Spark monitoring and instrumentation (Web UI): https://spark.apache.org/docs/latest/monitoring.html
- Databricks documentation: https://docs.databricks.com/
- Delta Lake: https://delta.io/ and https://docs.delta.io/latest/
- Debezium documentation: https://debezium.io/documentation/
- Apache Kafka documentation: https://kafka.apache.org/documentation/
- Databricks system tables (billing/compute/query): see the Databricks docs "Monitor account activity with system tables" under https://docs.databricks.com/
- Paper: Zaharia et al., "Resilient Distributed Datasets: A Fault-Tolerant Abstraction for In-Memory Cluster Computing", NSDI 2012.
- Paper: Armbrust et al., "Spark SQL: Relational Data Processing in Spark", SIGMOD 2015.
- Paper: Armbrust et al., "Delta Lake: High-Performance ACID Table Storage over Cloud Object Stores", PVLDB 2020.
- Paper: Armbrust et al., "Structured Streaming: A Declarative API for Real-Time Applications in Apache Spark", SIGMOD 2018.
- Paper: Behm et al., "Photon: A Fast Query Engine for Lakehouse Systems", SIGMOD 2022.
- Book: *Designing Data-Intensive Applications* (Kleppmann), O'Reilly - replication, streams, CDC, exactly-once.
- Book: *Spark: The Definitive Guide* (Chambers, Zaharia), O'Reilly.
- Book: *High Performance Spark* (Karau, Warren), O'Reilly.
- Book: *Delta Lake: The Definitive Guide* (Lee, Wentling, Das, et al.), O'Reilly.
