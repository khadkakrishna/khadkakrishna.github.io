# Module 10 — Data Engineering Patterns

> **TLDR:** The production patterns behind reliable Spark and Delta Lake pipelines (medallion layering, ingestion, CDC, SCDs, idempotency, data quality, dedup, contracts, physical layout and PII), with the mechanism behind each and the failure modes it prevents.

## What you'll be able to do

- Design a Bronze/Silver/Gold lakehouse and justify what belongs in each layer, including when the layering is wrong for a workload.
- Choose between Lambda, Kappa and "lakehouse unified" designs and explain the operational cost of each.
- Implement full, incremental (high-watermark) and CDC ingestion, and know which failure modes each one has.
- Land Debezium and AWS DMS change streams into Delta with correct ordering, delete handling and out-of-order tolerance.
- Implement SCD Type 1/2/3 with Delta `MERGE`, including the "staged updates" trick for Type 2, and the declarative alternative (`AUTO CDC` / `APPLY CHANGES`).
- Make every pipeline safely re-runnable (`replaceWhere`, dynamic partition overwrite, `MERGE`, `txnAppId`/`txnVersion`, `COPY INTO`, Auto Loader checkpoints).
- Enforce data quality with Delta constraints and DLT/Lakeflow expectations, and build quarantine paths.
- Deduplicate in batch and streaming using the right tool (`dropDuplicates`, `dropDuplicatesWithinWatermark`, window + `row_number`, insert-only `MERGE`).
- Integrate Confluent Schema Registry (wire format, compatibility modes) and enforce data contracts between producers and consumers.
- Pick partitioning / clustering, control file sizes, use Z-order, bloom filters and liquid clustering for selective reads.
- Implement PII protection: masking functions, row filters, pseudonymisation, GDPR erasure with `DELETE` + `VACUUM`/`REORG`.

**Prerequisites:** [Module 02 (DataFrames)](02-dataframes-and-datasets.md), [Module 06 (Delta Lake)](06-delta-lake.md), [Module 07 (Structured Streaming)](07-structured-streaming.md), [Module 08 (Databricks platform)](08-databricks-platform.md) and [Module 09 (Workflows)](09-workflows-and-jobs.md). You should be comfortable reading `EXPLAIN` output and the Delta transaction log. Physical layout topics build on [Module 05 (Performance tuning)](05-performance-tuning.md); governance topics continue in [Module 14 (Security and compliance)](14-security-and-compliance.md).

### The three ideas behind every pattern here

Almost every pattern in this module is an application of three ideas. Keep them in mind and most "which option should I pick" questions answer themselves:

1. **At-least-once delivery + idempotent write = effectively once.** Sources, retries and restarts will deliver the same data more than once. Instead of trying to prevent that (which is impossible across system boundaries), make every write safe to repeat: keyed `MERGE`, predicate overwrite, transaction ids, file tracking.
2. **Keep a replayable source of truth.** If raw input is preserved (Bronze, a Kafka topic with long retention, CDC history), any downstream bug is a re-run, not a data-loss incident.
3. **Order by the source's sequence, not by arrival.** Events arrive out of order. Use the log position (LSN, offset, version) or a business timestamp to decide which version wins, and guard writes with "only if newer".

> Naming note: Delta Live Tables (DLT) was rebranded as Lakeflow Declarative Pipelines (later "Lakeflow Spark Declarative Pipelines") and the Python module `dlt` is superseded by `pyspark.pipelines` (commonly imported as `dp`) in recent releases. The `dlt` module and SQL syntax shown here continue to work at the time of writing; where the newer name differs it is called out.

---

## 1. Medallion Architecture

The medallion ("multi-hop") architecture organises a lakehouse into progressively refined layers. It is a *logical* convention, not a Delta feature: each layer is a set of Delta tables (in Unity Catalog usually a schema per layer, or a catalog per layer/environment).

```
 Sources                Bronze                 Silver                    Gold
 -------                ------                 ------                    ----
 Kafka  ─┐         raw, append-only      cleaned, typed,           business-level
 Files  ─┼──────►  as-received + meta ─► deduped, conformed ─────► aggregates, marts,
 CDC    ─┤         (replayable)           (enterprise "truth")      features, KPIs
 APIs   ─┘                                                          
          schema-on-read-ish             schema enforced          read-optimised,
          minimal transforms             joins / SCD / DQ         star schemas / wide tables
```

Why split it this way? Each hop separates a different *kind* of risk. Bronze isolates **source risk** (formats change, files arrive twice, records are malformed) and guarantees you never lose what you received. Silver isolates **semantic risk** (types, dedup, CDC, conformance) behind a stable schema that many teams can depend on. Gold isolates **consumer risk** (business definitions such as "active customer" or "net revenue" change more often than entities do) so a KPI redefinition rebuilds one Gold table instead of the whole pipeline. Because each layer is reproducible from the one before it, a bug at any layer is fixed by rerunning from the layer below.

```mermaid
flowchart LR
  K["Kafka / CDC"] --> B["Bronze: raw, append-only"]
  F["Files (Auto Loader)"] --> B
  B -->|"parse, dedup, MERGE, expectations"| S["Silver: conformed entities"]
  B -.->|"invalid rows"| Q["Quarantine"]
  S -->|"aggregate, model"| G["Gold: marts, features, KPIs"]
  G --> BI["BI / ML / apps"]
```

### Layer contracts

| Aspect | Bronze | Silver | Gold |
|---|---|---|---|
| Purpose | Immutable landing, replay source, audit | Validated, deduplicated, conformed entities | Consumption-ready, business semantics |
| Schema | Source schema + ingestion metadata; often keep raw payload (string/variant/binary) | Strongly typed, enforced, evolved deliberately | Modelled for consumers (star schema, aggregates) |
| Write pattern | Append only (streaming or Auto Loader) | `MERGE` / streaming upserts / SCD | Overwrite partitions, `MERGE`, or materialized views |
| Data quality | Almost none (never drop; quarantine parse failures) | Expectations, drop/quarantine | Business-rule checks, reconciliation |
| Retention | Long (it is your backup of the source) | Medium | As required by consumers |
| Consumers | Data engineers | DS, analysts, downstream pipelines | BI, ML features, apps |

### Bronze design rules

- **Append only, never mutate.** Corrections happen downstream. This is what makes full reprocessing of Silver possible.
- **Add ingestion metadata**: `_ingest_ts`, `_source_file` (`_metadata.file_path`), Kafka `topic/partition/offset/timestamp`, batch/run id.
- **Prefer schema resilience over schema strictness.** Auto Loader's `cloudFiles.schemaEvolutionMode = addNewColumns` (default when no schema is given) plus the `_rescued_data` column keeps unexpected fields instead of failing or dropping them. Alternative: store the raw payload as a string/`VARIANT` column and parse in Silver.
- **Do not drop bad records in Bronze.** Route unparsable records to a quarantine column/table.

```python
from pyspark.sql import functions as F

bronze = (
    spark.readStream.format("cloudFiles")
    .option("cloudFiles.format", "json")
    .option("cloudFiles.schemaLocation", "/Volumes/main/ops/chk/orders_schema")
    .option("cloudFiles.inferColumnTypes", "true")
    .load("/Volumes/main/landing/orders/")
    .select(
        "*",
        F.col("_metadata.file_path").alias("_source_file"),
        F.col("_metadata.file_modification_time").alias("_source_mtime"),
        F.current_timestamp().alias("_ingest_ts"),
    )
)

(bronze.writeStream
    .option("checkpointLocation", "/Volumes/main/ops/chk/orders_bronze")
    .option("mergeSchema", "true")
    .trigger(availableNow=True)
    .toTable("main.bronze.orders"))
```

### Silver design rules

- Parse and cast; apply the **natural-key dedup** (see section 8); apply expectations; conform names/units/time zones (store UTC).
- Apply CDC (`MERGE`/`AUTO CDC`) so Silver represents *current state* (SCD1) or *history* (SCD2).
- Silver tables are usually the **contract** with the rest of the company, so treat their schema as an API (section 10).
- Often stream Bronze to Silver with `foreachBatch` + `MERGE`, or use declarative pipelines.

### Gold design rules

- Modelled for the consumer: dimensional model, aggregates, wide denormalised feature tables.
- Prefer **materialized views** (section 6 of Module 11) or incremental `MERGE` over full recompute when data is large.
- Gold is where **liquid clustering / Z-order tuned for BI filter columns** pays off.

### When medallion is the wrong shape

- Tiny datasets: three hops for a 10 MB reference table is ceremony.
- Latency-critical paths (sub-second): skipping layers or using a serving store (Kafka -> online store) is justified; materialise the medallion path in parallel for analytics.
- Too many layers ("Silver-1, Silver-2, Platinum") usually signals unclear ownership. Each hop costs storage, compute, and latency; add a hop only if it has a distinct contract and consumer.

### Declarative implementation (DLT / Lakeflow Declarative Pipelines)

```python
import dlt
from pyspark.sql import functions as F

@dlt.table(name="orders_bronze", comment="Raw orders as ingested")
def orders_bronze():
    return (spark.readStream.format("cloudFiles")
            .option("cloudFiles.format", "json")
            .load("/Volumes/main/landing/orders/"))

@dlt.table(name="orders_silver")
@dlt.expect_or_drop("valid_id", "order_id IS NOT NULL")
@dlt.expect("positive_amount", "amount > 0")
def orders_silver():
    return (dlt.read_stream("orders_bronze")
            .select("order_id", F.col("amount").cast("decimal(18,2)").alias("amount"),
                    F.to_timestamp("order_ts").alias("order_ts"), "customer_id"))

@dlt.table(name="daily_revenue_gold")
def daily_revenue_gold():
    return (dlt.read("orders_silver")
            .groupBy(F.to_date("order_ts").alias("order_date"))
            .agg(F.sum("amount").alias("revenue")))
```

In recent releases the equivalent uses `from pyspark import pipelines as dp` with `@dp.table`, `@dp.materialized_view`, `@dp.expect...`. The streaming table vs materialized view distinction matters: `@dlt.table` returning a *streaming* DataFrame creates a streaming table; returning a batch DataFrame creates a materialized view.

### Pitfalls

- **Bronze schema inferred as all strings (JSON/CSV without `inferColumnTypes`)** then Silver silently casts invalid values to NULL (non-ANSI mode). Prefer ANSI mode (`spark.sql.ansi.enabled=true`, default in Spark 4.0) or explicit parse checks.
- **Late/duplicate files**: Bronze has at-least-once semantics in practice; dedup belongs in Silver.
- **Reprocessing cost**: keep Bronze partitioned/clustered by ingest date so Silver backfills can target ranges.

---

## 2. Lambda vs Kappa Architecture

### Lambda

Two parallel paths: a **batch layer** (accurate, complete, high latency) and a **speed layer** (approximate, low latency), merged in a **serving layer**.

```
            ┌──────────── batch layer (Spark batch, full recompute) ───────┐
 source ───►│ immutable master dataset ─► batch views (hours late) ────────┼─► serving layer ─► queries
   │        └──────────────────────────────────────────────────────────────┘    (merge batch + RT views)
   └──────► speed layer (stream) ─► realtime views (recent window only) ────────┘
```

Costs: two code bases that must produce the same numbers (logic drift), reconciliation logic in the serving layer, double infrastructure, and subtle bugs where batch and stream differ on late data, time zones, or dedup.

### Kappa

One streaming path over a replayable log (Kafka). Reprocessing = start a new consumer from an earlier offset, write to a new output, swap. Requires long retention in the log (or tiered storage), and the stream engine must handle both low-latency and high-throughput reprocessing.

### Lakehouse "unified batch/stream" (the pragmatic answer on Databricks)

Delta tables are both a streaming source/sink and a batch table. The same transformation code runs as `availableNow` (batch economics, incremental) or continuous micro-batches (low latency), differing only by the trigger.

```python
def run(trigger):
    (spark.readStream.table("main.bronze.events")
        .transform(silver_logic)                 # one code path
        .writeStream
        .option("checkpointLocation", "/Volumes/main/ops/chk/events_silver")
        .trigger(**trigger)
        .toTable("main.silver.events"))

run({"availableNow": True})          # cost-optimised, hourly job
# run({"processingTime": "30 seconds"})   # or low-latency continuous job
```

### Comparison

| Dimension | Lambda | Kappa | Lakehouse unified |
|---|---|---|---|
| Code paths | 2 (batch + stream) | 1 (stream) | 1 (trigger differs) |
| Reprocessing | Rerun batch | Replay log from offset | Rerun from Bronze (Delta is the replay log) |
| Source-of-truth storage | Data lake + log | Log (retention-bound) | Delta tables (cheap, long retention) |
| Latency | Seconds (speed) / hours (batch) | Seconds | Seconds to minutes (trigger-chosen) |
| Ops complexity | High | Medium (stateful stream ops, log retention) | Lower |
| Weak point | Logic drift, reconciliation | Log retention cost, complex stateful backfills | Micro-batch latency floor (~100s of ms to seconds), small files at short triggers |

Gotchas for Kappa-style reprocessing in Spark: a new job version with *changed stateful logic* cannot reuse the old checkpoint (state schema mismatch); reprocess into a new table with a new checkpoint, then cut over. Backfilling with a streaming job also needs `maxFilesPerTrigger`/`maxBytesPerTrigger`/`maxOffsetsPerTrigger` to avoid giant first batches, and watermarks interact with historical event time (everything is "late" if you replay with event time far behind processing time only if the watermark has advanced past it; during replay the watermark advances quickly so *order* of arrival matters).

---

## 3. Batch Ingestion Patterns

### Pattern matrix

| Pattern | How | Handles deletes? | Cost | Failure modes |
|---|---|---|---|---|
| Full load (snapshot) | Read entire source, overwrite target | Yes (implicitly) | O(source) every run | Source load, long windows, target briefly inconsistent unless atomic overwrite (Delta gives atomic) |
| Incremental by high-watermark | `WHERE updated_at > :last` | No (hard deletes invisible) | O(delta) | Clock skew, late commits (transaction commits with older `updated_at`), non-monotonic columns, missing index on source |
| Incremental by file arrival | Auto Loader / `COPY INTO` | n/a (immutable files) | O(new files) | Re-delivered/rewritten files, small files |
| Log-based CDC | Debezium / DMS / native CDC | Yes | O(changes) | Ordering, initial snapshot handoff, schema changes |
| Snapshot diff | Compare today's snapshot with yesterday's | Yes | O(source) read, small write | Needs full read; good when source offers no CDC |

### High-watermark done correctly

Store the watermark **in the target system or a control table**, advance it only after the target commit succeeds, and subtract a **safety lookback** to cover in-flight transactions at the source.

```python
from pyspark.sql import functions as F
from delta.tables import DeltaTable

CONTROL = "main.ops.ingest_watermarks"
TABLE = "customers"

last = (spark.table(CONTROL).where(F.col("table_name") == TABLE)
        .select("high_watermark").first())
last_wm = last.high_watermark if last else "1970-01-01 00:00:00"

# lookback: re-read 10 minutes to catch late-committing transactions; MERGE makes the overlap harmless
src = (spark.read.format("jdbc")
       .option("url", jdbc_url)
       .option("dbtable", f"(SELECT * FROM public.customers "
                          f" WHERE updated_at > TIMESTAMP '{last_wm}' - INTERVAL '10 minutes') q")
       .option("partitionColumn", "id").option("lowerBound", 1).option("upperBound", 50_000_000)
       .option("numPartitions", 16).option("fetchsize", 10000)
       .load())

# newest version per key
from pyspark.sql.window import Window
w = Window.partitionBy("id").orderBy(F.col("updated_at").desc())
latest = src.withColumn("_rn", F.row_number().over(w)).where("_rn = 1").drop("_rn")

(DeltaTable.forName(spark, "main.silver.customers").alias("t")
    .merge(latest.alias("s"), "t.id = s.id")
    .whenMatchedUpdateAll(condition="s.updated_at >= t.updated_at")
    .whenNotMatchedInsertAll()
    .execute())

new_wm = latest.agg(F.max("updated_at")).first()[0]
if new_wm:
    spark.sql(f"""
      MERGE INTO {CONTROL} c USING (SELECT '{TABLE}' AS table_name, TIMESTAMP '{new_wm}' AS high_watermark) n
      ON c.table_name = n.table_name
      WHEN MATCHED THEN UPDATE SET c.high_watermark = n.high_watermark
      WHEN NOT MATCHED THEN INSERT *""")
```

Key points:

- JDBC reads: `partitionColumn/lowerBound/upperBound/numPartitions` only control how the range is split, not filtering. `fetchsize` default is driver dependent (Oracle 10 rows!), raise it. Bounds that do not match actual data produce skewed partitions.
- If the control-table update fails after the data MERGE, the next run re-reads the same window; because the MERGE is idempotent (`s.updated_at >= t.updated_at`), this is safe. That is the core principle: **at-least-once delivery + idempotent write = effectively once**.
- High-watermark misses hard deletes. Either use soft-delete flags, periodic full-key reconciliation (`anti join` on primary keys), or CDC.

### Files: `COPY INTO` vs Auto Loader

| | `COPY INTO` | Auto Loader (`cloudFiles`) |
|---|---|---|
| Model | SQL command, batch, idempotent (tracks loaded files) | Structured Streaming source, incremental |
| File discovery | Directory listing each run | Directory listing or file notification (SNS/SQS, Event Grid, Pub/Sub); also "file events" with Unity Catalog external locations |
| Scale | Thousands of files per run fine; millions gets slow | Billions of files; incremental listing |
| State | Delta table metadata | RocksDB checkpoint of discovered files |
| Schema | `mergeSchema` copy option | Schema inference/evolution, rescued data |

```sql
COPY INTO main.bronze.orders
FROM 's3://acme-landing/orders/'
FILEFORMAT = JSON
FORMAT_OPTIONS ('inferSchema' = 'true')
COPY_OPTIONS ('mergeSchema' = 'true');   -- re-running skips files already loaded
```

Auto Loader notable options: `cloudFiles.useNotifications` (older toggle; file events preferred where available), `cloudFiles.maxFilesPerTrigger` (default 1000), `cloudFiles.maxBytesPerTrigger`, `cloudFiles.includeExistingFiles` (default true), `cloudFiles.backfillInterval`, `cloudFiles.schemaEvolutionMode` (`addNewColumns` | `rescue` | `failOnNewColumns` | `none`), `cloudFiles.allowOverwrites` (default false; reprocess files modified in place).

---

## 4. Change Data Capture (CDC)

Log-based CDC reads the database's transaction log (MySQL binlog, Postgres WAL via logical decoding, Oracle redo/LogMiner, SQL Server CDC tables) and emits row-level change events with before/after images. Compared to query-based incremental loads it captures deletes, intermediate states, and has low source load.

```
 OLTP DB ──log──► Debezium (Kafka Connect) ──► Kafka topic per table ──► Spark Structured Streaming
                  or AWS DMS ──► S3 (parquet/csv) ───────────────────► Auto Loader ──► Bronze ─► MERGE ─► Silver
```

### Debezium envelope

```json
{
  "before": {"id": 7, "email": "old@x.com"},
  "after":  {"id": 7, "email": "new@x.com"},
  "source": {"connector": "postgresql", "lsn": 24023128, "ts_ms": 1700000000000, "db": "app", "table": "customers", "snapshot": "false"},
  "op": "u",
  "ts_ms": 1700000000123
}
```

`op`: `c` create, `u` update, `d` delete (after is null, before has the key), `r` snapshot read, `t` truncate (Postgres). Debezium's `ExtractNewRecordState` SMT can flatten the envelope upstream; if you keep the full envelope you parse in Spark.

**Ordering key:** within one source table, use the log position (`source.lsn` for Postgres; `source.file` + `source.pos` for MySQL; `source.commit_lsn`/`change_lsn` for SQL Server; SCN for Oracle) rather than `ts_ms`. Timestamps can tie or be skewed; the log position is a total order per source. Kafka only orders within a partition; Debezium keys messages by primary key so all changes for one row go to one partition, which is what makes per-key ordering reliable.

```python
from pyspark.sql import functions as F, types as T

after_schema = T.StructType([
    T.StructField("id", T.LongType()), T.StructField("email", T.StringType()),
    T.StructField("updated_at", T.TimestampType())])
envelope = T.StructType([
    T.StructField("before", after_schema), T.StructField("after", after_schema),
    T.StructField("op", T.StringType()),
    T.StructField("source", T.StructType([T.StructField("lsn", T.LongType()),
                                           T.StructField("ts_ms", T.LongType())])),
    T.StructField("ts_ms", T.LongType())])

cdc = (spark.readStream.format("kafka")
       .option("kafka.bootstrap.servers", "broker:9092")
       .option("subscribe", "app.public.customers")
       .option("startingOffsets", "earliest")
       .option("failOnDataLoss", "true")
       .load()
       .select(F.from_json(F.col("value").cast("string"), envelope).alias("e"))
       .select(
           F.coalesce("e.after.id", "e.before.id").alias("id"),
           "e.after.email", "e.after.updated_at",
           (F.col("e.op") == "d").alias("_is_delete"),
           F.col("e.source.lsn").alias("_lsn")))
```

Note: Debezium wraps with a JSON schema envelope (`schema` + `payload`) if the JSON converter has `schemas.enable=true` (default). Then the data is under `payload`. With Avro + Schema Registry the value has the 5-byte Confluent header (section 9).

### Applying changes: `foreachBatch` + `MERGE`

Micro-batch may contain several events for one key. A `MERGE` with duplicate matching source rows fails ("multiple source rows matched"), so collapse to the latest event per key first.

```python
from delta.tables import DeltaTable
from pyspark.sql.window import Window

def upsert_cdc(batch_df, batch_id):
    w = Window.partitionBy("id").orderBy(F.col("_lsn").desc())
    latest = (batch_df.withColumn("_rn", F.row_number().over(w))
              .where("_rn = 1").drop("_rn"))
    (DeltaTable.forName(batch_df.sparkSession, "main.silver.customers").alias("t")
        .merge(latest.alias("s"), "t.id = s.id")
        .whenMatchedDelete(condition="s._is_delete")
        .whenMatchedUpdate(condition="NOT s._is_delete AND s._lsn > t._lsn",
                           set={"email": "s.email", "updated_at": "s.updated_at", "_lsn": "s._lsn"})
        .whenNotMatchedInsert(condition="NOT s._is_delete",
                              values={"id": "s.id", "email": "s.email",
                                      "updated_at": "s.updated_at", "_lsn": "s._lsn"})
        .execute())

(cdc.writeStream.foreachBatch(upsert_cdc)
    .option("checkpointLocation", "/Volumes/main/ops/chk/customers_cdc")
    .trigger(availableNow=True).start())
```

The `_lsn > t._lsn` guard makes replays and out-of-order batches harmless. Caveat: a hard delete removes the row, so a *late, older* update arriving after the delete would resurrect it. Mitigation: keep tombstones (soft-delete with `_deleted_at` and `_lsn`) and purge them after a retention window larger than your maximum disorder, which is exactly what `AUTO CDC` does internally with tombstones.

### AWS DMS

DMS writes files to S3: initial `LOAD00000001.parquet` (full load, no `Op` column unless `IncludeOpForFullLoad=true`) and then CDC files with an `Op` column (`I`, `U`, `D`) and, if configured, `TimestampColumnName` (commit timestamp) and `TransactionId`. Pitfalls: ordering across files requires the timestamp/`transact_id`/sequence column; full load and CDC overlap needs idempotent apply; DMS update records contain only changed columns unless the source has full supplemental logging (Oracle) or `REPLICA IDENTITY FULL` (Postgres).

### Declarative CDC (`APPLY CHANGES INTO` / `AUTO CDC INTO`)

```sql
CREATE OR REFRESH STREAMING TABLE customers_silver;

CREATE FLOW customers_cdc_flow AS AUTO CDC INTO customers_silver
FROM STREAM(customers_cdc_clean)
KEYS (id)
APPLY AS DELETE WHEN op = 'd'
SEQUENCE BY lsn
COLUMNS * EXCEPT (op, lsn)
STORED AS SCD TYPE 1;
```

```python
import dlt
dlt.create_streaming_table("customers_silver")
dlt.apply_changes(           # newer API name: dp.create_auto_cdc_flow(...)
    target="customers_silver",
    source="customers_cdc_clean",
    keys=["id"],
    sequence_by="lsn",
    apply_as_deletes=F.expr("op = 'd'"),
    except_column_list=["op", "lsn"],
    stored_as_scd_type=1,
)
```

It handles out-of-order events by sequence, maintains tombstones for deletes, and supports `STORED AS SCD TYPE 2` (adds `__START_AT`, `__END_AT`). `APPLY CHANGES INTO` is the older SQL spelling of the same feature. Limitations to remember: the target is managed by the pipeline (no external writers), the sequence column must be sortable and non-null, and one `sequence_by` per flow.

### Initial snapshot handoff

The classic bug: snapshot taken at T0, CDC stream starts at offset O. If O is after T0 you lose changes; if before, you replay changes already in the snapshot. With Debezium, the connector snapshots and streams under one connector so `op = 'r'` events precede the log tail (consistent). With DMS "full load + CDC" does similar. Whatever you do, apply the snapshot through the same idempotent, sequence-guarded `MERGE`.

### Lakeflow Connect / managed connectors

Databricks also offers managed ingestion connectors (database CDC and SaaS) that remove the need to run Debezium; check current availability per source. They write streaming tables via the same SCD machinery.

---

## 5. Slowly Changing Dimensions

| Type | Behaviour | Storage | Typical use |
|---|---|---|---|
| 0 | Never changes (retain original) | Current only | Birth date, original signup channel |
| 1 | Overwrite; no history | Current only | Typo corrections, non-analytical attributes |
| 2 | New row per change with validity interval | Full history | Customer address, tier, anything you need "as of" |
| 3 | Add column for previous value | Current + one prior | Limited history ("previous region") |
| 4 / 6 | History table / hybrid 1+2+3 | Varies | Rare |

### Type 1

```sql
MERGE INTO dim_customer t
USING updates s ON t.customer_id = s.customer_id
WHEN MATCHED AND (t.email <> s.email OR t.tier <> s.tier) THEN
  UPDATE SET t.email = s.email, t.tier = s.tier
WHEN NOT MATCHED THEN INSERT (customer_id, email, tier) VALUES (s.customer_id, s.email, s.tier);
```

The extra `AND (...)` condition avoids rewriting files when nothing changed. Use null-safe comparison `<=>` or `NOT (t.email <=> s.email)` to compare nullable columns: `<>` returns NULL if either side is NULL and the row silently never updates.

### Type 2 (staged-updates pattern)

A single `MERGE` cannot both close the old row and insert the new row for the same matched key, because a source row matches at most one action. The standard trick is to union the updates twice: once with a real merge key (to close the current row), once with a NULL merge key (never matches, so it is inserted).

```python
from delta.tables import DeltaTable
from pyspark.sql import functions as F

dim = DeltaTable.forName(spark, "main.gold.dim_customer")     # cols: customer_id, address, tier,
                                                              # effective_from, effective_to, is_current
# updates: one row per customer_id with the latest attributes and an effective timestamp
updates = spark.table("main.silver.customer_changes_latest")  # customer_id, address, tier, change_ts

current = spark.table("main.gold.dim_customer").where("is_current")

# rows that really changed (null-safe comparison)
changed = (updates.alias("u").join(current.alias("c"), "customer_id")
           .where("NOT (u.address <=> c.address) OR NOT (u.tier <=> c.tier)")
           .select("u.*"))

new_customers = updates.join(current.select("customer_id"), "customer_id", "left_anti")

# 1) changed rows with a real merge key: match and close the current row
close_rows = changed.select(F.col("customer_id").alias("merge_key"), "*")
# 2) changed rows + brand-new customers with NULL merge key: never match, so they are inserted
insert_rows = (changed.unionByName(new_customers)
               .select(F.lit(None).cast("long").alias("merge_key"), "*"))
staged = close_rows.unionByName(insert_rows)

(dim.alias("t").merge(staged.alias("s"), "t.customer_id = s.merge_key AND t.is_current")
    .whenMatchedUpdate(set={"is_current": F.lit(False), "effective_to": "s.change_ts"})
    .whenNotMatchedInsert(values={
        "customer_id": "s.customer_id", "address": "s.address", "tier": "s.tier",
        "effective_from": "s.change_ts", "effective_to": F.lit(None).cast("timestamp"),
        "is_current": F.lit(True)})
    .execute())
```

Reading: rows with `merge_key = customer_id` match and close the current row; rows with `merge_key = NULL` never match (`NULL = x` is not true) so they fall into `whenNotMatchedInsert`. New customers and the new versions of changed customers are both NULL-key rows.

Design notes:

- Use a half-open interval `[effective_from, effective_to)` with `effective_to = NULL` (or `9999-12-31`) for current. Point-in-time join: `f.ts >= d.effective_from AND (f.ts < d.effective_to OR d.effective_to IS NULL)`. A sentinel far-future date makes range joins/data skipping nicer than NULL.
- Surrogate key: use identity columns (`GENERATED ALWAYS AS IDENTITY`) or a hash of (business key, effective_from). Identity columns are not supported in `MERGE ... whenNotMatchedInsert` when you supply the value; let them auto-generate. Identity values are unique but not contiguous or ordered across concurrent writes.
- Only one change per key per run in `updates` (collapse by `change_ts`). If multiple versions per key arrive in one batch you must expand them into chained intervals (use `lead(change_ts)` to derive `effective_to`) and insert all of them.
- Late-arriving (backdated) changes require splitting an existing interval; the simple pattern above does not handle it. Rebuild affected keys from the full change history instead.
- **Concurrency:** two concurrent MERGEs into the same dimension conflict (`ConcurrentAppendException` if no partition/predicate isolation). Serialise dimension loads.

### Type 2 declaratively

```sql
CREATE OR REFRESH STREAMING TABLE dim_customer;
CREATE FLOW f AS AUTO CDC INTO dim_customer
FROM STREAM(customer_changes)
KEYS (customer_id)
SEQUENCE BY change_ts
COLUMNS * EXCEPT (change_ts)
STORED AS SCD TYPE 2
TRACK HISTORY ON address, tier;       -- only these columns create new versions
```

`__START_AT` and `__END_AT` are produced (same type as the sequence column; `__END_AT` is NULL for the current row). `TRACK HISTORY ON` / `except_column_list` in `track_history_*` options let you treat non-tracked columns as Type 1 changes.

### Type 3

```sql
MERGE INTO dim_customer t USING updates s ON t.customer_id = s.customer_id
WHEN MATCHED AND NOT (t.region <=> s.region) THEN
  UPDATE SET t.previous_region = t.region, t.region = s.region, t.region_changed_at = current_timestamp();
```

In `UPDATE SET`, right-hand sides read the *pre-update* values of the target row, so the order of assignments does not matter (all expressions are evaluated against the old row).

### Type 2 dimensions and streaming facts

Joining a stream of facts to a *changing* dimension is a stream-static join: the static side (Delta table) is re-read each micro-batch (latest version at batch start) — this gives "dimension as known at processing time", not event time. For event-time-correct attribution, do the range join in a batch/`foreachBatch` against the SCD2 table, or reprocess late facts.

---

## 6. Idempotent Pipelines

**Definition:** running the same job with the same input N times yields the same target state as running it once. Required because retries (Workflows `max_retries`, Spark task retries, speculative execution, manual reruns, backfills) are normal.

### Sources of non-idempotence

| Cause | Example | Fix |
|---|---|---|
| `append` on rerun | Job fails after the write, retry appends again | Overwrite-by-partition, `MERGE`, `txnAppId` |
| Non-deterministic columns | `current_timestamp()`, `uuid()`, `rand()` in business keys | Derive from input or a run parameter (`run_date`) |
| Reading "now" | `WHERE date = current_date()` | Pass logical date as parameter |
| External side effects | API calls, emails inside `foreachBatch` | Dedupe key at the sink, outbox pattern |
| Order-dependence | "first row wins" without ordering | Deterministic tiebreakers |
| Mutable inputs | Source overwritten between runs | Snapshot inputs / time travel by version |

### Toolbox

**1. Partition/predicate overwrite (`replaceWhere`)** — atomic replacement of a slice; the data being written must satisfy the predicate or the write fails (constraint check enabled by default).

```python
(df.write.format("delta").mode("overwrite")
   .option("replaceWhere", f"event_date = '{run_date}'")
   .saveAsTable("main.silver.events"))
```

**2. Dynamic partition overwrite** — overwrites only partitions present in the DataFrame.

```python
(df.write.format("delta").mode("overwrite")
   .option("partitionOverwriteMode", "dynamic")      # or spark.sql.sources.partitionOverwriteMode=dynamic
   .saveAsTable("main.silver.events"))
```

Do not combine both. Dynamic overwrite is risky: an upstream bug that yields an extra partition silently overwrites it. Prefer `replaceWhere` for explicitness. `INSERT OVERWRITE` in Databricks SQL on Delta partitioned tables uses dynamic partition overwrite behaviour by default for Unity Catalog / newer runtimes — verify for your runtime. Also, `REPLACE WHERE` exists in SQL: `INSERT INTO t REPLACE WHERE cond SELECT ...`.

**3. `MERGE` on a natural key** — the default for dimensions/CDC.

**4. Idempotent streaming `foreachBatch` writes** — a batch can be re-executed after failure (at-least-once for the batch function). Delta supports idempotent writes keyed by `(txnAppId, txnVersion)`; a write with a `txnVersion` less than or equal to the last committed version for that app id is skipped.

```python
def write_batch(df, batch_id):
    (df.write.format("delta")
       .option("txnAppId", "orders_silver_v1")      # stable per sink/stream; do not share across queries
       .option("txnVersion", batch_id)              # monotonically increasing across restarts
       .mode("append")
       .saveAsTable("main.silver.orders"))
```

Caveat: `batch_id` resets if you create a new checkpoint; use a new `txnAppId` in that case. Using the same `txnAppId` from multiple writers with unordered versions silently drops writes. For multiple writes in one `foreachBatch`, use distinct app ids per sink table. Config equivalents: `spark.databricks.delta.write.txnAppId` and `spark.databricks.delta.write.txnVersion`.

**5. Checkpoints** — Structured Streaming + Delta sink gives exactly-once because the sink records the batch id in the Delta log (`SetTransaction` action keyed by query id) and the offset log is written before processing (WAL), so a replayed batch is recognised.

**6. `COPY INTO` / Auto Loader** — track processed files; reruns skip them.

**7. Deterministic output paths** — for file outputs, write to `run_id=...` and swap pointer atomically; with Delta use versions.

### Orchestrator-level idempotency

- Pass a **logical run date** (`{{job.start_time...}}` / job parameter), not wall-clock.
- Make tasks atomic: write to a staging table then `MERGE`/`INSERT OVERWRITE` into the target in one commit.
- Avoid "delete then insert" as two commits (a crash between them loses data): use `replaceWhere` or a single `MERGE` with `WHEN NOT MATCHED BY SOURCE THEN DELETE`.

```sql
MERGE INTO tgt t USING src s ON t.id = s.id AND t.event_date = '2025-01-01'
WHEN MATCHED THEN UPDATE SET *
WHEN NOT MATCHED THEN INSERT *
WHEN NOT MATCHED BY SOURCE AND t.event_date = '2025-01-01' THEN DELETE;
```

(`WHEN NOT MATCHED BY SOURCE` is supported in Delta Lake 2.3+/DBR 12.2+. Always constrain it with a predicate or you delete the rest of the table.)

### Testing idempotency

Run twice, compare `DESCRIBE HISTORY` operation metrics (`numOutputRows`, `numTargetRowsInserted`), and assert table checksum equality: `SELECT sum(hash(*)) FROM t` before and after the second run.

---

## 7. Data Quality and Expectations

Data quality (DQ) enforcement happens at three levels. Use all three, each for what it is good at.

| Mechanism | Scope | On violation | Use for |
|---|---|---|---|
| Delta `NOT NULL` | Column | **Write fails** (whole transaction) | Hard invariants of the table |
| Delta `CHECK` constraint | Row expression | **Write fails** | Hard invariants (`amount >= 0`) |
| DLT/Lakeflow expectations | Row expression per flow | Track (`expect`), drop (`expect_or_drop`), fail (`expect_or_fail`) | Pipeline-level DQ with metrics |
| Custom checks (Great Expectations, Deequ, SQL asserts) | Dataset-level (uniqueness, row counts, distributions) | Your code | Aggregate/cross-table rules |

### Delta constraints

```sql
ALTER TABLE main.silver.orders ADD CONSTRAINT positive_amount CHECK (amount >= 0);
ALTER TABLE main.silver.orders ALTER COLUMN order_id SET NOT NULL;
```

Adding a `CHECK` constraint validates existing data first and fails if any row violates it. A violating write fails with `DeltaInvariantViolationException` (message mentions the constraint name). Constraints are table metadata (`delta.constraints.<name>`) and require writer protocol support (writer version 3, `checkConstraints` feature). They protect against *all* writers, unlike expectations which only protect one pipeline.

### DLT / Lakeflow expectations

```python
import dlt
from pyspark.sql import functions as F

rules = {
    "valid_order_id": "order_id IS NOT NULL",
    "valid_amount":   "amount BETWEEN 0 AND 1000000",
    "valid_currency": "currency IN ('USD','EUR','GBP')",
}

@dlt.table
@dlt.expect_all(rules)                          # warn: keep rows, record metrics
@dlt.expect_or_drop("has_customer", "customer_id IS NOT NULL")   # drop violating rows
@dlt.expect_or_fail("sane_timestamp", "order_ts > '2000-01-01'")  # fail the update
def orders_silver():
    return dlt.read_stream("orders_bronze")
```

Variants: `expect_all`, `expect_all_or_drop`, `expect_all_or_fail`. SQL:

```sql
CREATE OR REFRESH STREAMING TABLE orders_silver (
  CONSTRAINT valid_id EXPECT (order_id IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT valid_amount EXPECT (amount > 0),
  CONSTRAINT sane_ts EXPECT (order_ts > '2000-01-01') ON VIOLATION FAIL UPDATE
) AS SELECT * FROM STREAM(orders_bronze);
```

Behaviour details:

- Metrics (rows passed/failed per expectation) are written to the pipeline **event log** (`event_type = 'flow_progress'`, `details:flow_progress.data_quality.expectations`). Query it for DQ dashboards.
- `expect_or_fail` fails the *update*; for a triggered pipeline the update is rolled back for that flow (no partial commit), for continuous pipelines it restarts.
- Expectations are evaluated per row with SQL expressions; no cross-row logic (uniqueness, referential integrity). For those use an aggregate check table, or a materialized view that computes violations.
- Expectations on a materialized view are evaluated at each refresh against the result; on streaming tables only against newly arrived rows.

### Quarantine pattern

Dropping rows silently loses data. Route invalid rows to a quarantine table, with the reason.

```python
import dlt
from pyspark.sql import functions as F

RULES = {"valid_id": "order_id IS NOT NULL", "valid_amount": "amount > 0"}
ALL_VALID = " AND ".join(f"({r})" for r in RULES.values())

@dlt.view
def orders_flagged():
    return dlt.read_stream("orders_bronze").withColumn("_is_valid", F.expr(f"coalesce({ALL_VALID}, false)"))

@dlt.table
def orders_silver():
    return dlt.read_stream("orders_flagged").where("_is_valid").drop("_is_valid")

@dlt.table
def orders_quarantine():
    return dlt.read_stream("orders_flagged").where("NOT _is_valid").drop("_is_valid")
```

`coalesce(..., false)` matters: a NULL expression result is neither true nor false and `NOT NULL` is still NULL, so rows would land in neither table.

### Outside DLT: batch DQ with plain PySpark

```python
from pyspark.sql import functions as F

def check(df, name):
    stats = df.agg(
        F.count("*").alias("n"),
        F.sum(F.col("order_id").isNull().cast("int")).alias("null_ids"),
        F.countDistinct("order_id").alias("distinct_ids"),
    ).first()
    problems = []
    if stats.null_ids > 0: problems.append(f"{stats.null_ids} null ids")
    if stats.distinct_ids != stats.n - stats.null_ids: problems.append("duplicate ids")
    if problems:
        raise ValueError(f"{name}: " + "; ".join(problems))
```

Fail-fast gating (write to a staging table, validate, then publish with an atomic `MERGE`/`replaceWhere`) is the "write-audit-publish" pattern. Delta `CLONE` or branches via a staging table implement it cheaply.

### Choosing violation policy

| Policy | When |
|---|---|
| warn (`expect`) | New rule, unknown violation rate; measure first |
| drop | Rows are provably unusable and a quarantine copy exists elsewhere (Bronze) |
| fail | Violation means upstream is broken and downstream results would be wrong (e.g. all timestamps zero) |
| quarantine | Default for production Silver |

---

## 8. Deduplication Strategies

Duplicates arise from at-least-once delivery (Kafka producer retries, Auto Loader reprocessing after `allowOverwrites`, task retries, CDC replays) and from source data itself.

### Batch

```python
# exact duplicate rows
df.dropDuplicates()

# by key; ARBITRARY row kept per key (non-deterministic!)
df.dropDuplicates(["order_id"])

# deterministic: keep latest per key
from pyspark.sql import Window, functions as F
w = Window.partitionBy("order_id").orderBy(F.col("updated_at").desc(), F.col("_ingest_ts").desc())
dedup = df.withColumn("rn", F.row_number().over(w)).where("rn = 1").drop("rn")
```

`dropDuplicates(cols)` is implemented as a `First` aggregate on the non-key columns (`Deduplicate` logical node rewritten to `Aggregate`), so which row survives is not defined. Never rely on it with a prior `orderBy`; ordering is not preserved through the shuffle. Alternative with struct max: `groupBy("order_id").agg(F.max_by("payload", "updated_at"))` (`max_by` is in Spark 3.0+ SQL and `F.max_by` in PySpark 3.3+). The `row_number` approach shuffles by key and sorts within partitions; `max_by` avoids the sort and uses partial aggregation, usually cheaper at scale.

### Against the target: insert-only `MERGE`

Prevents duplicates across runs:

```sql
MERGE INTO main.silver.events t
USING (SELECT * FROM staging_events) s
ON t.event_id = s.event_id AND t.event_date >= current_date() - INTERVAL 7 DAYS   -- bound the scan
WHEN NOT MATCHED THEN INSERT *;
```

- Source must itself be unique on the key (dedup first) or you insert twice.
- Add a time predicate on the target side, otherwise the `MERGE` joins against the whole table. With the predicate, a duplicate older than the window is *not* detected: this is a deliberate trade-off (same as a streaming watermark). Delta's partition/file pruning applies to predicates in `ON`.
- Insert-only merges (no `WHEN MATCHED`) have a faster path ("insert-only merge") that doesn't rewrite target files, only an anti join, and has relaxed conflict semantics with concurrent appends.

### Streaming

```python
# unbounded state: keeps every key forever
stream.dropDuplicates(["event_id"])

# bounded state: needs a watermark on an event-time column that is part of the dedup columns (or implied)
(stream.withWatermark("event_ts", "1 hour")
       .dropDuplicates(["event_id", "event_ts"]))
```

With the watermark, state for `(event_id, event_ts)` is dropped once the watermark passes `event_ts`. Duplicates are only caught if both copies carry the **same** `event_ts`, which is why the event-time column must be included in the dedup key. If a producer retry stamps a new `event_ts`, the dedup fails; use a producer-assigned timestamp or id.

**`dropDuplicatesWithinWatermark`** (Spark 3.5+): deduplicate by key only, with state bounded by the watermark, even if duplicate events have *different* event times, as long as they are within the watermark delay of each other.

```python
(stream.withWatermark("event_ts", "10 minutes")
       .dropDuplicatesWithinWatermark(["event_id"]))
```

State is retained until the watermark passes `event_ts + delay` of the first seen event for the key. Delay should be at least the maximum gap between duplicates.

State size check: `StreamingQueryProgress.stateOperators[].numRowsTotal`, `memoryUsedBytes`. Use RocksDB state store for large state (`spark.sql.streaming.stateStore.providerClass = org.apache.spark.sql.execution.streaming.state.RocksDBStateStoreProvider`; on Databricks enabled via cluster/pipeline config and the default on newer runtimes, and in Spark 4.0 still opt-in).

### Within `foreachBatch`

```python
def upsert(batch_df, batch_id):
    deduped = batch_df.dropDuplicates(["event_id"])          # within batch
    deduped.createOrReplaceTempView("batch")
    batch_df.sparkSession.sql("""
        MERGE INTO main.silver.events t USING batch s
        ON t.event_id = s.event_id AND t.event_date = s.event_date
        WHEN NOT MATCHED THEN INSERT *""")                    # across batches
```

Note: `batch_df.sparkSession` is the proper session to use inside `foreachBatch` (in the Python API the batch DataFrame's session; on older runtimes use `batch_df._jdf.sparkSession()` or the global `spark`). Cache the batch if it is used multiple times: `batch_df.persist()` then `unpersist()`.

### Choosing

| Situation | Tool |
|---|---|
| One-off cleanup of a table | Window `row_number` or `max_by`, overwrite |
| Daily batch, key + recency | `row_number` in staging, then `MERGE` |
| Append stream, ids unique, duplicates close in time | `withWatermark` + `dropDuplicatesWithinWatermark` |
| Duplicates arbitrarily far apart | `MERGE` insert-only with full key (cost grows with table) or CDC upsert |
| CDC | Sequence-guarded upsert (section 4) |

---

## 9. Schema Registry

Confluent Schema Registry stores versioned schemas (Avro, Protobuf, JSON Schema) per **subject** (default naming `<topic>-value` / `<topic>-key`: `TopicNameStrategy`). Producers register/lookup schemas; messages carry a 5-byte header: **magic byte `0x0`** + **4-byte big-endian schema id**, followed by the serialised payload.

```
byte 0     bytes 1-4         bytes 5..
[ 0x00 ][ schema id (int32) ][ avro binary payload ]
```

That header is why `from_avro(col("value"), schema)` from Spark *fails or gives garbage* on Confluent-encoded messages unless you skip 5 bytes or use the Databricks-integrated function.

### Compatibility modes

| Mode | Allowed change | Upgrade order |
|---|---|---|
| BACKWARD (default) | Delete fields; add optional fields (with default) | Upgrade **consumers** first |
| BACKWARD_TRANSITIVE | Same, against all prior versions | Consumers first |
| FORWARD | Add fields; delete optional fields | Upgrade **producers** first |
| FULL | Both (add/remove optional-with-default fields) | Any order |
| NONE | Anything | Coordinate manually |

For a lakehouse consumer replaying old Bronze data, you want BACKWARD_TRANSITIVE or FULL_TRANSITIVE so that the *newest* reader schema can read *every* historical message.

### Databricks: `from_avro` with Schema Registry

On Databricks Runtime, `from_avro`/`to_avro` accept a Schema Registry address and handle the header and schema lookup:

```python
from pyspark.sql.functions import col
from pyspark.sql.avro.functions import from_avro   # Databricks Runtime variant has registry-aware overloads

schema_registry_options = {
    "schema.registry.subject": "orders-value",
    "schema.registry.address": "https://sr.example.com",
    # auth, e.g. basic auth (store creds in secrets):
    "confluent.schema.registry.basic.auth.credentials.source": "USER_INFO",
    "confluent.schema.registry.basic.auth.user.info": dbutils.secrets.get("kafka", "sr_key") + ":" + dbutils.secrets.get("kafka", "sr_secret"),
}

df = (spark.readStream.format("kafka")
      .option("kafka.bootstrap.servers", "broker:9092")
      .option("subscribe", "orders")
      .load()
      .select(from_avro(col("value"), options=schema_registry_options).alias("o"))   # Databricks-specific signature
      .select("o.*"))
```

The registry-aware signature (`from_avro(data, options=...)` with `schema.registry.*` keys, optionally with `schemaRegistryAddress`/`subject` in the Scala API) is a **Databricks Runtime** feature. In OSS Apache Spark, `from_avro(data, jsonFormatSchema, options)` requires you to supply the writer schema yourself, so the pattern is: strip the 5-byte header and use a fixed schema (or fetch it with the Confluent client and cache it).

```python
# OSS Spark approach: strip header, use known reader schema (reader must be compatible with writer)
from pyspark.sql.avro.functions import from_avro
from pyspark.sql import functions as F
payload = F.expr("substring(value, 6, length(value) - 5)")     # 1-based; skip magic + id
parsed = raw.select(F.col("value").alias("raw"),
                    from_avro(payload, reader_schema_json).alias("o"),
                    F.conv(F.hex(F.expr("substring(value, 2, 4)")), 16, 10).alias("schema_id"))
```

Caveat: this fails if the writer schema differs in an incompatible way from the reader schema you supply, since Avro resolution needs the writer schema; the stripped payload is decoded using the schema you pass as if it were the writer schema (Spark's `from_avro` uses the given schema as both). Practically: with OSS Spark, evolving schemas need schema lookup by id per record batch; the Databricks function handles that.

### Evolution handling in the lakehouse

- Bronze: store the decoded struct and enable `mergeSchema` on the sink so new optional fields appear as new columns.
- Cache lookups: Schema Registry client caches ids; avoid a registry lookup per record.
- Avro logical types: `decimal` -> `DecimalType`, `timestamp-millis`/`micros` -> `TimestampType`, `date` -> `DateType`. Unions with null map to nullable fields; other unions become structs `member0..n`.
- Protobuf/JSON Schema: `from_protobuf` exists in Spark 3.4+ (needs the `spark-protobuf` module and a descriptor file or class name); Databricks has registry-aware support there as well.
- Subject naming: `RecordNameStrategy`/`TopicRecordNameStrategy` allow multiple event types per topic; this complicates a one-schema-per-topic Spark read. Prefer one type per topic, or parse by record name.

### Without Confluent: Auto Loader

Files use their own embedded schema (Avro/Parquet), and Auto Loader tracks evolution in `cloudFiles.schemaLocation`, a *file-based* registry of schema versions (`_schemas` directory). It is not Confluent-compatible but plays the same role for file ingestion.

---

## 10. Data Contracts

A data contract is a **machine-checkable, versioned agreement** between a data producer and its consumers: schema, semantics, quality, freshness (SLA), ownership, and change process. The idea: shift failures left to the producer instead of discovering them in Gold.

### What a contract contains

| Element | Example |
|---|---|
| Schema | Column names, types, nullability, PK |
| Semantics | Units, time zone (UTC), enum meanings, PII classification |
| Quality rules | `amount >= 0`, uniqueness of `order_id`, null rate < 0.1% |
| SLA | Freshness < 15 min, availability, completeness by 06:00 UTC |
| Ownership | Team, on-call, escalation |
| Evolution policy | Backward-compatible additions allowed; breaking change needs new major version + deprecation window |

A common open format is the Open Data Contract Standard (ODCS) and Data Contract Specification (YAML); a minimal homegrown YAML works too.

```yaml
# contracts/orders.v1.yaml
dataset: main.silver.orders
version: 1.2.0
owner: team-commerce@example.com
schema:
  - {name: order_id,    type: bigint,        nullable: false, pk: true}
  - {name: customer_id, type: bigint,        nullable: false}
  - {name: amount,      type: "decimal(18,2)", nullable: false, checks: ["amount >= 0"]}
  - {name: email,       type: string,        nullable: true,  pii: email}
  - {name: order_ts,    type: timestamp,     nullable: false}
sla:
  freshness_minutes: 30
```

### Enforcement points

1. **At the producer boundary**: Schema Registry compatibility rules (reject incompatible schema registration); CI check that a PR does not break the contract (diff of schema vs. last released version).
2. **At the lakehouse boundary (write)**: Delta schema enforcement + `CHECK`/`NOT NULL` constraints + DLT expectations. Schema enforcement is the default: appends with extra columns or incompatible types fail unless `mergeSchema`/`overwriteSchema` is set. Treat `mergeSchema = true` on contract tables as a smell: it silently lets producers change the contract.
3. **At the read boundary**: expose a **versioned view** (`orders_v1`) over the physical table so you can evolve the table while keeping old consumers working.
4. **Monitoring**: freshness and volume checks on the SLA (Lakehouse Monitoring, DLT event log, SQL alerts).

### Programmatic schema check

```python
import yaml
from pyspark.sql import types as T

def check_contract(table: str, contract_path: str):
    contract = yaml.safe_load(open(contract_path))
    actual = {f.name: (f.dataType.simpleString(), f.nullable) for f in spark.table(table).schema.fields}
    errors = []
    for col in contract["schema"]:
        name, typ = col["name"], col["type"].replace(" ", "")
        if name not in actual:
            errors.append(f"missing column {name}")
            continue
        a_type, a_nullable = actual[name]
        if a_type != typ:
            errors.append(f"{name}: type {a_type} != {typ}")
        if not col.get("nullable", True) and a_nullable:
            errors.append(f"{name}: should be NOT NULL")
    if errors:
        raise AssertionError("\n".join(errors))
```

### Breaking vs. non-breaking

| Change | Breaking? |
|---|---|
| Add nullable column | No |
| Add NOT NULL column without default | Yes (producers must supply) |
| Rename column | Yes (Delta column mapping makes it metadata-only, but consumers break) |
| Widen type (int -> bigint) | Often no for Delta type widening, but breaks strictly-typed readers/ Avro readers |
| Narrow type, drop column | Yes |
| Change semantics (UTC -> local) with same type | **Yes, and invisible** -- the worst kind; only caught by rules and conventions |

Delta features that help: `delta.columnMapping.mode = 'name'` (rename/drop columns without rewriting), type widening (`delta.enableTypeWidening`, preview/GA depending on runtime), Unity Catalog column tags and comments to carry semantics and PII classes, and table/column `COMMENT`.

---

## 11. Partitioning Strategy in Practice

### Mechanics

Hive-style partitioning writes one directory per distinct value tuple (`event_date=2025-01-01/`). Benefits: **partition pruning** (static and dynamic), cheap partition-level deletes/overwrites, parallel ingestion isolation (concurrent writes to different partitions don't conflict when predicates are explicit). Costs: more directories/files; a skewed or high-cardinality column yields tiny files.

### Rules of thumb

- **Don't partition tables below ~1 TB** (Databricks guidance: most tables < 1 TB should not be partitioned, and each partition should hold at least ~1 GB). Delta data skipping on min/max statistics + Z-order/liquid clustering covers most selective-read needs.
- Partition on **low-cardinality, frequently filtered, rarely changing** columns, typically a date (day, sometimes month) derived from event time.
- Never partition on high-cardinality columns (`user_id`, `order_id`, timestamp with seconds). Thousands of partitions of kilobytes each is the classic small-file disaster.
- Partition column should be *used in filters*. A filter on `order_ts` does not prune partitions of a table partitioned on `order_date` unless you use a **generated column** (`order_date DATE GENERATED ALWAYS AS (CAST(order_ts AS DATE))`), which lets Delta derive the partition filter from the `order_ts` predicate.

```sql
CREATE TABLE main.silver.events (
  event_id STRING, event_ts TIMESTAMP, user_id STRING, payload STRING,
  event_date DATE GENERATED ALWAYS AS (CAST(event_ts AS DATE))
) PARTITIONED BY (event_date);
```

- Count: keep partitions under ~10^4 to 10^5 total; very many partitions slow down metadata (listing is from the Delta log so it is better than Hive, but log checkpoint size and planning grow).
- Partitioning choices are hard to change later (rewrite the table); **liquid clustering** (`CLUSTER BY`) lets you change keys without rewriting everything and is recommended for new tables:

```sql
CREATE TABLE main.silver.events (...) CLUSTER BY (event_date, user_id);
ALTER TABLE main.silver.events CLUSTER BY (event_date, tenant_id);   -- change keys, applies to future OPTIMIZE
ALTER TABLE main.silver.events CLUSTER BY AUTO;                      -- automatic liquid clustering (predictive optimization)
```

Liquid clustering cannot be combined with `PARTITIONED BY` or `ZORDER BY` on the same table. Clustering is applied incrementally by `OPTIMIZE` (and on write for some paths); data is only clustered after `OPTIMIZE` or when clustering-on-write applies, so an unoptimised ingest leaves unclustered files.

### Spark writer partitioning vs. table partitioning

Don't confuse `df.repartition(...)` (in-memory shuffle partitions) with `partitionBy` (on-disk layout). Writing a DataFrame with 200 shuffle partitions into 365 date partitions can produce up to 200 x 365 files, each tiny. Fix: repartition by the partition column before writing so each date goes to few tasks:

```python
(df.repartition("event_date")                 # one task per date (can skew!) 
   .write.partitionBy("event_date").mode("append").saveAsTable("t"))

# or bound files per partition with a salt
(df.repartition(8, "event_date", F.expr("pmod(hash(event_id), 4)"))
   .write.partitionBy("event_date").saveAsTable("t"))
```

On Databricks, **optimized writes** (`delta.autoOptimize.optimizeWrite`) does this shuffle for you.

### Choosing the grain

| Daily volume | Suggestion |
|---|---|
| < 1 GB/day | No partition; liquid clustering or Z-order on time/filter columns |
| 1-100 GB/day | Partition by day *or* cluster by date + key; ~1 GB+ per partition |
| > 100 GB/day | Partition by day (or day + coarse tenant bucket); liquid clustering on query keys |

### Gotchas

- `partitionBy` columns move to the path and are stored as strings in directory names; Delta stores the typed values in the log.
- Deleting a partition: `DELETE WHERE event_date < ...` on a partition column is a metadata-only operation (no data rewrite) -- great for retention.
- Partition evolution: Delta cannot do Iceberg-style hidden partition evolution; changing means rewrite or liquid clustering.
- NULL partition values go to `__HIVE_DEFAULT_PARTITION__`.

---

## 12. File Size Optimization

**The small-file problem:** each file costs an object-store request (LIST/GET latency of ~10-100 ms), a task (scheduling overhead ~ tens of ms), a Parquet footer read, and a row in the Delta log. Thousand-fold more files than necessary can make a query 10-100x slower and slow `OPTIMIZE`/`VACUUM`/planning.

Target: ~128 MB to 1 GB per file; Databricks auto-tunes the OPTIMIZE target based on table size (about 256 MB default `delta.targetFileSize` unset; autotune scales up to 1 GB for large tables).

### Sources of small files

- Streaming with short triggers (every micro-batch writes at least one file per task/partition).
- High `spark.sql.shuffle.partitions` (200) on a small dataset, or over-partitioned tables.
- Frequent `MERGE`/`UPDATE` of a few rows (rewrites whole files; with deletion vectors, writes small DV files instead).
- Many concurrent writers each with a few rows.

### Tools

| Tool | Where | Effect |
|---|---|---|
| `OPTIMIZE table [WHERE ...] [ZORDER BY ...]` | Explicit | Bin-packing compaction to target size; idempotent; non-blocking for readers |
| Optimized writes: `delta.autoOptimize.optimizeWrite = true` | Write time | Extra shuffle to produce right-sized files; more latency per write, fewer files |
| Auto compaction: `delta.autoOptimize.autoCompact = true` | After write | Synchronous small compaction job after commit if many small files (`spark.databricks.delta.autoCompact.minNumFiles` default 50; max file size default 128 MB) |
| Predictive optimization (Unity Catalog managed tables) | Background | Databricks runs OPTIMIZE/VACUUM (and ANALYZE) for you based on usage; recommended default |
| `delta.targetFileSize` / `delta.tuneFileSizesForRewrites` | Table prop | Fixed or rewrite-tuned size |
| `spark.sql.files.maxRecordsPerFile` | Writer | Upper bound on rows per file |
| `coalesce(n)` before write | Code | Cheap reduction of file count, no shuffle (may reduce parallelism upstream if used early) |

```sql
ALTER TABLE main.bronze.events SET TBLPROPERTIES (
  'delta.autoOptimize.optimizeWrite' = 'true',
  'delta.autoOptimize.autoCompact'   = 'true'
);

OPTIMIZE main.silver.events WHERE event_date >= current_date() - INTERVAL 7 DAYS;
```

Open-source Delta equivalents: `spark.databricks.delta.optimizeWrite.enabled` and `delta.autoOptimize.*` are Databricks-flavoured; OSS Delta 3.x added `OPTIMIZE`, auto compaction (`delta.autoOptimize.autoCompact`) and optimize write (`delta.autoOptimize.optimizeWrite`) support as well; verify per version.

### Streaming and small files

- Increase trigger interval, or use `availableNow` on a schedule.
- Run `OPTIMIZE` as a separate job (not in the stream's own cluster: OPTIMIZE on a table that is being streamed into can conflict only with operations that *delete* data it touches; appends do not conflict with OPTIMIZE).
- Downstream streaming readers of a heavily-OPTIMIZEd table are unaffected: compaction commits are `dataChange = false` and are ignored by streaming reads (unlike `UPDATE`/`DELETE`, which need `skipChangeCommits`/CDF).

### Inspect

```sql
DESCRIBE DETAIL main.silver.events;      -- numFiles, sizeInBytes
```

```python
d = spark.sql("DESCRIBE DETAIL main.silver.events").first()
print(d.numFiles, d.sizeInBytes / max(d.numFiles, 1) / 1e6, "MB avg")
```

`OPTIMIZE` returns metrics (`numFilesAdded`, `numFilesRemoved`, `filesAdded.min/max/avg`, `partitionsOptimized`). Run it after large deletes/updates too. Remember that compaction creates new files and old ones remain until `VACUUM` (default retention 7 days: `delta.deletedFileRetentionDuration` = `interval 7 days`).

---

## 13. Z-Ordering and Bloom Filters

### Data skipping basics

Delta stores per-file min/max/null-count statistics for the first **32 columns** (`delta.dataSkippingNumIndexedCols`, default 32; or choose with `delta.dataSkippingStatsColumns`). A predicate `col = x` or `col BETWEEN a AND b` skips files whose min/max range excludes the value. This works only if values of `col` are *clustered* across files; random data has overlapping ranges in every file so nothing is skipped.

Tip: put long strings and rarely-filtered columns beyond the 32nd column, or exclude them via `dataSkippingStatsColumns`, because stats on long strings are truncated (first 32 characters) and cost write time.

### Z-order

`OPTIMIZE t ZORDER BY (a, b)` rewrites files so that rows close in the multi-dimensional space (a, b) are co-located, using a space-filling (Z/Morton) curve over the *ranks/normalised* values. Skipping then works for filters on any of the Z-ordered columns, with effectiveness degrading as the number of columns grows (2-4 is typical).

```sql
OPTIMIZE main.silver.events ZORDER BY (user_id, event_type);
-- only optimise recent data
OPTIMIZE main.silver.events WHERE event_date >= '2025-01-01' ZORDER BY (user_id);
```

Facts and gotchas:

- Z-order is **not incremental** in the way liquid clustering is: re-running `OPTIMIZE ZORDER BY` rewrites files in scope that are not already well-sorted, and the cost grows with table size. Scope it with `WHERE` on partition columns.
- Columns must have statistics (within the first 32 / listed stats columns). Z-ordering on a column without stats does nothing useful.
- Cannot Z-order on partition columns.
- Cannot be used with liquid clustering. Liquid clustering is incremental, key-changeable, and the recommended replacement.
- Z-order does not help `LIKE '%x%'` or functions applied to the column (`WHERE lower(col) = ...`) because stats are on raw values.
- Check effectiveness in the query profile / Spark UI: "files pruned", "data skipping" metrics; or the SQL tab scan node (`number of files read` vs `files in table`).

### Bloom filter indexes (Databricks Delta)

For **high-cardinality equality lookups** on columns that data skipping can't help (random IDs: UUIDs, hashes) where Z-order is already used for another column.

```sql
CREATE BLOOMFILTER INDEX ON TABLE main.silver.events
FOR COLUMNS (session_id OPTIONS (fpp = 0.1, numItems = 50000000));
```

- `fpp` = false-positive probability (default 0.1), `numItems` = expected distinct values *per file* (default 1,000,000) -- these are used to size the filter.
- A bloom filter index is written per data file and is **only built for files written after creation** (and for files rewritten by OPTIMIZE); it supports `=`, `IN`, `<=>` predicates, not ranges.
- Bloom filter indexes are a Databricks feature (not in OSS Delta) and are generally considered a niche tool now: **predictive I/O**, liquid clustering, and Photon often outperform them; they are not supported on tables with liquid clustering/deletion vectors in some scenarios, and Databricks docs recommend them mostly for legacy workloads. Check the current docs before adopting.
- Parquet-native bloom filters can also be written by Spark's Parquet writer: `df.write.option("parquet.bloom.filter.enabled#col", "true")` / `parquet.bloom.filter.expected.ndv#col`; Spark's Parquet reader uses them for filter pushdown (`spark.sql.parquet.filterPushdown`, Spark 3.2+ with Parquet 1.12), but these apply to plain Parquet tables, not Delta's own file skipping stats.

### Decision table

| Query pattern | Best tool |
|---|---|
| Range/equality on date + 1-3 other columns | Partition by date and/or liquid clustering (or Z-order) |
| Equality on a high-cardinality ID, table > 1 TB | Liquid clustering on ID, else Z-order, else bloom filter |
| Multiple evolving filter columns | Liquid clustering (change keys with `ALTER TABLE ... CLUSTER BY`) |
| Point lookups at low latency (ms) | Not a lakehouse job: serve from an online store / Lakebase / Databricks SQL with caching |

---

## 14. Handling PII and Data Masking

### Principles

1. **Classify** (Unity Catalog tags: `pii=email`, `sensitivity=high`; automated data classification where available).
2. **Minimise**: don't carry PII past Bronze unless required; tokenise in Silver, mask in Gold.
3. **Separate** identifying attributes from behavioural data (vault pattern: PII in a restricted table keyed by a surrogate id).
4. **Control access by policy**, not by copies: column masks and row filters in Unity Catalog.
5. **Erasure and retention**: be able to delete a subject from *all* layers, including Delta history.

### Techniques

| Technique | Reversible? | Join-preserving? | Notes |
|---|---|---|---|
| Redaction / nulling | No | No | Simple, loses utility |
| Partial masking (`***@x.com`, last 4 digits) | No | No | Display use |
| Hashing (`sha2`) | No (but guessable) | Yes | Unsalted hashes of low-entropy PII (emails, phones) are brute-forceable; use **keyed hash** (`HMAC`) with a secret in a secret scope |
| Tokenisation (surrogate id + vault) | Yes via vault | Yes | Strongest operationally |
| Encryption (AES, `aes_encrypt`/`aes_decrypt`) | Yes with key | Deterministic mode only | Key management via secrets/KMS; AES-GCM default in `aes_encrypt` |
| Generalisation (age band, zip3) | No | Partly | k-anonymity |
| Differential privacy / noise | No | No | Aggregates |

```python
from pyspark.sql import functions as F

salt = dbutils.secrets.get("pii", "hmac_key")            # never hard-code
masked = (df
    .withColumn("email_token", F.sha2(F.concat(F.lit(salt), F.lower(F.trim("email"))), 256))   # salted hash (join key)
    .withColumn("email_masked", F.regexp_replace("email", r"(^.).*(@.*$)", r"$1***$2"))
    .withColumn("phone_masked", F.concat(F.lit("***-***-"), F.substring("phone", -4, 4)))
    .withColumn("birth_year", F.year("birth_date"))      # generalise
    .drop("email", "phone", "birth_date"))
```

A plain `sha2(salt || value)` is better than unsalted, but for stronger guarantees use `HMAC`-style keyed hashing in a UDF or `aes_encrypt` with a deterministic setup; SQL `aes_encrypt(expr, key [, mode [, padding [, iv [, aad]]]])` uses GCM by default with a random IV (non-deterministic, so ciphertext can't be joined on).

### Unity Catalog column masks and row filters

```sql
-- Column mask: function returns masked value based on the caller's group
CREATE OR REPLACE FUNCTION main.gov.mask_email(email STRING)
RETURNS STRING
RETURN CASE WHEN is_account_group_member('pii_readers') THEN email
            ELSE regexp_replace(email, '^[^@]+', '*****') END;

ALTER TABLE main.silver.customers ALTER COLUMN email SET MASK main.gov.mask_email;

-- Row filter
CREATE OR REPLACE FUNCTION main.gov.region_filter(region STRING)
RETURNS BOOLEAN
RETURN is_account_group_member('global_admins') OR is_account_group_member(concat('region_', region));

ALTER TABLE main.silver.customers SET ROW FILTER main.gov.region_filter ON (region);
```

Notes: masks/filters apply at query time to all readers with Unity Catalog compute (SQL warehouses; shared/standard clusters; single-user/dedicated access mode historically could not read tables with masks directly and went through serverless fine-grained access control; behaviour has evolved, check docs for your runtime). Masking functions are SQL UDFs and can include joins to mapping tables (row filters). Newer Unity Catalog also offers attribute-based access control (ABAC) policies driven by tags (preview/GA depending on date). Use `current_user()`, `is_account_group_member()` (preferred over workspace-level `is_member()`).

Masked/filtered tables cannot be the source of some features (e.g. certain shallow clones, Delta Sharing recipients receiving non-masked data -- sharing masked tables requires views or is limited). Check current limits.

### GDPR erasure ("right to be forgotten") in Delta

`DELETE FROM t WHERE user_id = X` only logically removes the rows: older files still contain the data and **time travel can read it** until `VACUUM`. To physically purge:

```sql
DELETE FROM main.silver.events WHERE user_id = 'u-123';
-- with deletion vectors enabled the files still contain the rows; rewrite them:
REORG TABLE main.silver.events APPLY (PURGE);
VACUUM main.silver.events;                -- after retention (default 7 days) old files are removed
```

Considerations:

- Apply to **every** layer and derived dataset (Bronze, Silver, features, ML training sets, backups, caches, Delta Sharing copies).
- Bronze is the hard part: append-only and immutable, yet contains PII. Options: tokenise before Bronze, keep PII in a separate vault table and delete from there (crypto-shredding: delete the key and ciphertext becomes unreadable), or run scheduled erasure jobs (batched deletes of accumulated requests, e.g. weekly, to amortise the rewrite cost).
- Shorten `delta.deletedFileRetentionDuration` only with care (breaks time travel and long-running readers/streams); batch requests so one `VACUUM` serves many.
- CDF history (`_change_data` files) also contains deleted values; they're removed by `VACUUM` as well.
- Streams reading from a table where rows are deleted need `skipChangeCommits` or CDF.

### Pipelines and logging

- Never log PII (`df.show()` in production notebooks, exception messages containing rows). Notebook outputs are stored.
- Use secret scopes (`dbutils.secrets`); values are redacted in notebook output.
- Use tags + lineage to find downstream copies.

---

## Deep-dive Q&A

**Q1. (Intermediate) Why should Bronze be append-only and keep raw data, instead of cleaning on ingest?**
Because Bronze is your replay source. If a Silver bug is found (wrong parse, wrong dedup rule), you fix the code and rebuild Silver from Bronze. If Bronze already dropped or mutated records, the bug is unrecoverable without going back to the source (which may no longer hold the data, e.g. Kafka retention expired or the OLTP row was updated). Append-only also gives you an audit trail and makes ingestion trivially idempotent (checkpoint-based). Exceptions: PII, where you may tokenise on the way in, and unparsable records, which should be captured (in `_rescued_data` or a quarantine) rather than dropped.

**Q2. (Intermediate) A `MERGE` fails with "Cannot perform Merge as multiple source rows matched and attempted to modify the same target row". What happened and how do you fix it?**
Delta requires that for `WHEN MATCHED UPDATE/DELETE`, each target row is matched by at most one source row (otherwise the result is ambiguous). Typical cause: a CDC micro-batch with two events for one key. Fix by reducing the source to one row per key with a deterministic ordering before the merge (`row_number() over (partition by key order by lsn desc) = 1`, or `max_by`). Note that the check is only enforced when there is a matched clause that modifies rows; an insert-only merge with duplicate source rows will happily insert duplicates, which is a different problem.

**Q3. (Advanced) Explain why SCD Type 2 with Delta needs the "staged updates" union and what the NULL merge key does.**
In a `MERGE`, each source row is evaluated once against the `ON` condition and takes exactly one action. For a changed customer we need two actions: expire the old row (matched, update) and insert the new version (not matched, insert). A single source row can't do both. So we emit the changed row twice: once with `merge_key = customer_id` which matches the current target row and runs `UPDATE` (close it), and once with `merge_key = NULL`. `t.customer_id = NULL` is never true (three-valued logic), so the second copy is "not matched" and runs `INSERT` (open the new version). Brand-new customers also use the NULL-key copy. An alternative is two statements (update then insert) but that loses atomicity.

**Q4. (Intermediate) Why is `dropDuplicates(["id"])` risky for "keep the latest record"?**
It does not guarantee which duplicate is kept; the analyser rewrites it into an aggregate using `first`-style semantics over the shuffled data, and a prior `orderBy` is not honoured (sort is not preserved across the shuffle). Results can differ between runs depending on partition/arrival order, breaking idempotency. Use `row_number()` with a deterministic `ORDER BY` including tiebreakers, or `max_by(struct/cols, ordering_col)`.

**Q5. (Advanced) A streaming dedup job's state grows without bound and executors OOM. Why, and what are your options?**
`dropDuplicates(["event_id"])` with no watermark must remember every key ever seen. Options: (1) add `withWatermark("event_ts", "X")` and dedup on `["event_id", "event_ts"]` (requires duplicates share the exact event time); (2) use `dropDuplicatesWithinWatermark(["event_id"])` (Spark 3.5+) when duplicates may have different event times but arrive within the delay; (3) move dedup out of state: insert-only `MERGE` into the target with a time-bounded `ON` predicate; (4) switch to the RocksDB state store to keep state off-heap (reduces GC/OOM but not total state size). Validate with `stateOperators.numRowsTotal` and `memoryUsedBytes` in `lastProgress`.

**Q6. (Intermediate) What's the difference between `replaceWhere` and dynamic partition overwrite? Which is safer?**
`replaceWhere` replaces exactly the rows matching the predicate you state; Delta verifies written data satisfies the predicate (unless `spark.databricks.delta.replaceWhere.constraintCheck.enabled` is disabled), so a bug cannot overwrite unintended data. Dynamic partition overwrite replaces whichever partitions appear in the incoming DataFrame, so an upstream bug (extra or wrongly-dated partition) silently overwrites data outside your intention. `replaceWhere` is explicit and safer. Also, you cannot combine both modes in one write.

**Q7. (Advanced) How does Delta make a streaming `foreachBatch` write idempotent, and when does it break?**
`foreachBatch` provides at-least-once: after a crash between committing the sink write and committing the offset/commit log, the same batch id is re-executed. If the write inside is a plain append, you get duplicates. Using `txnAppId` + `txnVersion=batch_id`, Delta records a `SetTransaction(appId, version)` action in the same commit as the data; on replay a write with `txnVersion <= lastVersion(appId)` is skipped. It breaks when: the checkpoint is recreated (batch ids restart at 0 and are all skipped as "old" unless you change `txnAppId`), two queries share an `appId`, you write multiple tables with the same appId/version (that's fine across *different tables*, but not for multiple writes to the same table within one batch), or non-Delta side effects occur in the batch function.

**Q8. (Intermediate) Why does a high-watermark incremental load miss data even though it "worked in testing"?**
(a) Source transactions commit later than their `updated_at`, so a row with `updated_at` older than the stored watermark appears after you advanced it. Fix with a lookback window plus idempotent merge. (b) `updated_at` isn't updated on every change (triggers missing, bulk loads bypass the app). (c) Hard deletes aren't visible. (d) Time zone/clock skew between app servers and DB. (e) Using the *job's* clock for the watermark rather than the max value actually read.

**Q9. (Advanced) You must support late-arriving updates in an SCD2 dimension. What breaks in the simple pattern?**
The simple pattern assumes changes arrive in order and each change is newer than the current row: it closes the current row at `change_ts` and inserts the new row. A backdated change belongs in the middle of history: you must split an existing interval (`[a, c)` becomes `[a, b)` and `[b, c)` with the new attributes) and possibly alter the following row's attributes. Approaches: recompute the affected keys' full history from a change log (sorted by `change_ts`, derive `effective_to` using `lead`) and `MERGE`/`replaceWhere` those keys; or use `AUTO CDC ... STORED AS SCD TYPE 2` with `SEQUENCE BY`, which handles out-of-order events natively.

**Q10. (Intermediate) What does `cloudFiles.schemaEvolutionMode = addNewColumns` do when a new field appears?**
The stream **fails** the first time (with an `UnknownFieldException`), after updating the schema stored in `schemaLocation` to include the new column; on restart (automatically retried in Workflows) it proceeds with the new schema. That is intentional so that you notice. `rescue` never fails and puts unexpected fields into `_rescued_data`; `failOnNewColumns` fails and requires you to update the schema manually; `none` ignores new columns (unless rescued data column exists). `addNewColumns` is the default when no schema is provided, and `none` when you provide a schema explicitly.

**Q11. (Advanced) Why can't `OPTIMIZE ZORDER BY` be used on a partition column, and why does Z-order degrade as columns are added?**
Within a partition all rows share the same partition value, so there is nothing to order by; Delta rejects it. Z-order interleaves the bits of the (normalised) column values into a one-dimensional key and sorts by it. With k columns, each file's range along each dimension shrinks only roughly as N^(1/k) of what a single-column sort would achieve, so min/max pruning on any one column weakens as k grows. 2-4 columns is practical; beyond that it approaches random layout.

**Q12. (Intermediate) You ran `DELETE FROM users WHERE id = 7` for GDPR, but the data is still recoverable. Why, and what is the full purge?**
Delta `DELETE` only writes new files without the row (or a deletion vector) and logs a remove action; old files stay for time travel until `VACUUM` removes files older than `delta.deletedFileRetentionDuration` (7 days default). If deletion vectors are on, even the "current" files still physically contain the row until rewritten. Full purge: `DELETE`, `REORG TABLE ... APPLY (PURGE)` to rewrite files with DVs, then `VACUUM` (after retention; shortening below the default requires disabling `spark.databricks.delta.retentionDurationCheck.enabled` and is dangerous for concurrent readers). Also purge CDF files, downstream copies, and Bronze.

**Q13. (Intermediate) Auto compaction vs optimized writes: what is the difference and can you use both?**
Optimized writes add a shuffle *before* writing so each output partition gets right-sized files (adds write latency, reduces file count at the source). Auto compaction runs a small `OPTIMIZE`-like job *after* the write commits if the partition has more than `minNumFiles` small files (default 50), merging them toward a max size (default 128 MB). Both can be enabled together (and usually are for streaming/MERGE-heavy tables); neither replaces a periodic full `OPTIMIZE` (Z-order/clustering is not done by auto compaction). On UC managed tables, predictive optimization can take over OPTIMIZE/VACUUM scheduling.

**Q14. (Advanced) Compare partitioning, Z-order and liquid clustering for a 20 TB events table queried by `tenant_id` and date range.**
Partition by date (low cardinality, always filtered) would give ~1 GB+ per partition if daily volume is large enough; then Z-order by `tenant_id` within partitions. Drawbacks: partition scheme is fixed; Z-order re-runs are expensive and require partition scoping. Liquid clustering `CLUSTER BY (event_date, tenant_id)`: incremental `OPTIMIZE` only touches unclustered files, keys changeable with `ALTER TABLE ... CLUSTER BY`, handles skew in tenant sizes better than hash buckets, and avoids partition-count explosion. Constraint: cannot combine with `PARTITIONED BY`/`ZORDER`. For new tables, liquid clustering is the default recommendation; stay with partition + Z-order only on runtimes/engines (or external readers) that don't support clustering.

**Q15. (Intermediate) A downstream streaming job reading your Silver Delta table started failing after you ran a GDPR `DELETE`. Why?**
Streaming reads of a Delta table assume append-only. Commits that update/delete existing data (`dataChange = true` removes) cause an error: "Detected a data update ... This is currently not supported. If you'd like to ignore updates, set the option 'skipChangeCommits' to 'true'". Choices: `.option("skipChangeCommits", "true")` (ignores the rewritten files; downstream does not see deletes), or read the Change Data Feed (`readChangeFeed`) to propagate deletes explicitly. `ignoreDeletes` is narrower (only whole-partition drops). OPTIMIZE commits do not trigger this because they set `dataChange = false`.

**Q16. (Advanced) Confluent-encoded Avro messages fail with Spark's open-source `from_avro`. Why?**
The Confluent serializer prepends a magic byte and 4-byte schema id; OSS `from_avro` treats the whole value as raw Avro binary using the schema you pass, so the first bytes decode as garbage (often an `AvroTypeException` or `IndexOutOfBounds`/malformed record errors, or silent nonsense in PERMISSIVE mode). Fix: on Databricks use registry-aware `from_avro` options; in OSS, strip 5 bytes and decode with the correct (writer-compatible) schema, or use a UDF with the Confluent deserializer. Remember the reader schema must match the writer schema used for each message, which is why using per-record schema ids matters when schemas evolve.

**Q17. (Intermediate) How do you prevent a row filter/column mask policy from being bypassed through a downstream table created by a `CREATE TABLE AS SELECT`?**
A CTAS executed by a user who is *allowed* to see unmasked data materialises the real values into a new, unprotected table. Controls: restrict who can see unmasked data (mask function based on group), don't grant `CREATE TABLE` in unrestricted schemas to those users, apply tags and ABAC policies/masks to derived columns, track with lineage, and prefer exposing governed views/Delta Sharing. Masks are enforced at query time on the table they are attached to, not transitively propagated to copies.

**Q18. (Advanced) Why can a `MERGE` into a big Delta table be slow even when the source is tiny?**
Without a predicate that lets Delta prune target files, the join scans the whole target (phase 1: find touched files), and any file with at least one matched row is fully rewritten (phase 2). Fixes: add partition/cluster-key predicates to `ON` (`t.event_date = s.event_date`), co-locate with Z-order/liquid clustering on the merge key, enable deletion vectors (writes DV instead of rewriting), reduce file size (`delta.tuneFileSizesForRewrites`), enable low-shuffle merge (default in recent DBR; `spark.databricks.delta.merge.enableLowShuffle` on older), and make sure the source is broadcastable or sized sensibly. Check `DESCRIBE HISTORY` `operationMetrics`: `numTargetFilesAdded/Removed`, `rewriteTimeMs`, `scanTimeMs`.

**Q19. (Intermediate) What problem does the "write-audit-publish" pattern solve?**
It prevents consumers from seeing bad data. Write to a staging table/branch (or a Delta `CLONE`), run audits (counts, uniqueness, referential checks, DQ rules), and only then publish by an atomic operation (`MERGE`, `replaceWhere`, or swapping a view). On failure, the production table never changed. It complements DLT expectations (row-level) by enabling dataset-level checks.

**Q20. (Advanced) CDC events arrive from Debezium with `op = 'd'` followed (seconds later) by a delayed older update for the same key. The row reappears in Silver. How do you prevent it?**
An unguarded merge treats the late update as an insert (target row absent). Keep tombstones: instead of physically deleting, set `_deleted = true` plus the delete's sequence, and apply updates only if `s.seq > t.seq`. Physically purge tombstones after a retention period that exceeds the maximum expected disorder. `AUTO CDC` does this automatically (tombstones retained per `pipelines.cdc.tombstoneGCThresholdInSeconds`, default 2 days, which should be set above your out-of-order window).

---

## Worked examples

### Example A — Bronze -> Silver CDC with Debezium, tombstones, and a Gold aggregate

Goal: ingest `public.orders` change events from Kafka, maintain Silver as current state with soft-delete tombstones, then Gold daily revenue.

```python
from delta.tables import DeltaTable
from pyspark.sql import functions as F, types as T, Window

# 1. Bronze: raw bytes + kafka metadata, append-only
(spark.readStream.format("kafka")
    .option("kafka.bootstrap.servers", "broker:9092")
    .option("subscribe", "app.public.orders")
    .option("startingOffsets", "earliest")
    .option("maxOffsetsPerTrigger", 2_000_000)
    .load()
    .select("topic", "partition", "offset", "timestamp", F.col("value").cast("string").alias("raw"))
    .writeStream
    .option("checkpointLocation", "/Volumes/main/ops/chk/orders_bronze")
    .trigger(availableNow=True)
    .toTable("main.bronze.orders_cdc"))

# 2. Silver: parse, collapse per key, sequence-guarded MERGE with tombstones
row = T.StructType([T.StructField("order_id", T.LongType()), T.StructField("amount", T.DecimalType(18, 2)),
                    T.StructField("status", T.StringType()), T.StructField("order_ts", T.TimestampType())])
env = T.StructType([T.StructField("before", row), T.StructField("after", row), T.StructField("op", T.StringType()),
                    T.StructField("source", T.StructType([T.StructField("lsn", T.LongType())]))])

def apply_batch(bdf, batch_id):
    parsed = (bdf.select(F.from_json("raw", env).alias("e"))
              .select(F.coalesce("e.after.order_id", "e.before.order_id").alias("order_id"),
                      "e.after.amount", "e.after.status", "e.after.order_ts",
                      (F.col("e.op") == "d").alias("_deleted"),
                      F.col("e.source.lsn").alias("_lsn")))
    w = Window.partitionBy("order_id").orderBy(F.col("_lsn").desc())
    latest = parsed.withColumn("rn", F.row_number().over(w)).where("rn = 1").drop("rn")

    (DeltaTable.forName(bdf.sparkSession, "main.silver.orders").alias("t")
        .merge(latest.alias("s"), "t.order_id = s.order_id")
        .whenMatchedUpdate(
            condition="s._lsn > t._lsn",
            set={"amount": F.expr("CASE WHEN s._deleted THEN t.amount ELSE s.amount END"),
                 "status": F.expr("CASE WHEN s._deleted THEN t.status ELSE s.status END"),
                 "order_ts": F.expr("CASE WHEN s._deleted THEN t.order_ts ELSE s.order_ts END"),
                 "_deleted": "s._deleted", "_lsn": "s._lsn"})
        .whenNotMatchedInsertAll()
        .execute())

(spark.readStream.table("main.bronze.orders_cdc")
    .writeStream.foreachBatch(apply_batch)
    .option("checkpointLocation", "/Volumes/main/ops/chk/orders_silver")
    .trigger(availableNow=True).start().awaitTermination())

# 3. Gold: expose only live rows
spark.sql("""
CREATE OR REPLACE VIEW main.gold.orders_live AS
SELECT order_id, amount, status, order_ts FROM main.silver.orders WHERE NOT _deleted""")
```

What happens under the hood:

1. The Kafka source records `(topic, partition) -> offset` ranges in the checkpoint's `offsets/` log *before* the batch runs (write-ahead), and `commits/` after. On restart, an uncommitted batch is replayed with the same offset range (deterministic).
2. `maxOffsetsPerTrigger` bounds each micro-batch so a first run with a huge backlog does not spawn one giant batch; `availableNow` loops micro-batches until caught up.
3. Within `apply_batch`, Spark shuffles by `order_id` for the window; the `MERGE` runs phase 1 (inner join of source and target on the key to find touched files, using stats pruning), then phase 2 (rewrite touched files with updates applied).
4. `s._lsn > t._lsn` makes a replay of the same batch a no-op for already-applied rows (the `MERGE` rewrites nothing for non-matching conditions), so the at-least-once `foreachBatch` is safe. Add `txnAppId`/`txnVersion` only if the write is a plain append.
5. Deletes are tombstones, so a late older update fails the `_lsn` guard and cannot resurrect the row. A separate maintenance job purges tombstones older than N days.

### Example B — SCD Type 2 customer dimension with a point-in-time fact join

```python
from delta.tables import DeltaTable
from pyspark.sql import functions as F

spark.sql("""
CREATE TABLE IF NOT EXISTS main.gold.dim_customer (
  sk BIGINT GENERATED ALWAYS AS IDENTITY,
  customer_id BIGINT, tier STRING, country STRING,
  effective_from TIMESTAMP, effective_to TIMESTAMP, is_current BOOLEAN
) CLUSTER BY (customer_id)""")

def scd2_upsert(updates_df):
    """updates_df: one row per customer_id: customer_id, tier, country, change_ts"""
    dim = DeltaTable.forName(spark, "main.gold.dim_customer")
    cur = spark.table("main.gold.dim_customer").where("is_current")

    changed = (updates_df.alias("u").join(cur.alias("c"), "customer_id", "left")
               .where("c.customer_id IS NULL OR NOT (u.tier <=> c.tier) OR NOT (u.country <=> c.country)")
               .select("u.*"))

    close_rows  = (changed.join(cur.select("customer_id"), "customer_id", "inner")
                   .select(F.col("customer_id").alias("merge_key"), "*"))
    insert_rows = changed.select(F.lit(None).cast("long").alias("merge_key"), "*")

    (dim.alias("t")
        .merge(close_rows.unionByName(insert_rows).alias("s"),
               "t.customer_id = s.merge_key AND t.is_current = true")
        .whenMatchedUpdate(set={"is_current": F.lit(False), "effective_to": "s.change_ts"})
        .whenNotMatchedInsert(values={
            "customer_id": "s.customer_id", "tier": "s.tier", "country": "s.country",
            "effective_from": "s.change_ts",
            "effective_to": F.lit(None).cast("timestamp"), "is_current": F.lit(True)})
        .execute())

# point-in-time join: which tier did the customer have when the order was placed?
spark.sql("""
SELECT f.order_id, f.amount, d.tier
FROM main.silver.orders f
JOIN main.gold.dim_customer d
  ON f.customer_id = d.customer_id
 AND f.order_ts >= d.effective_from
 AND (f.order_ts < d.effective_to OR d.effective_to IS NULL)
""")
```

Under the hood:

- `close_rows` match the current row (`is_current = true` appears in the `ON` clause, which also helps pruning and guarantees at most one match per key since there is only one current row).
- `insert_rows` carry a NULL `merge_key`, so they bypass matching and trigger `whenNotMatchedInsert`. New customers and new versions are treated the same.
- The point-in-time join is a non-equi (range) join: Spark plans it as a sort-merge or broadcast-nested-loop join on `customer_id` equality with a post-filter on the range, which is fine because the equi-key narrows the candidate set to a handful of versions per customer. Without the equality on `customer_id` it would degenerate to a cartesian-like plan.
- Concurrent runs: serialise this job (Workflows `max_concurrent_runs = 1`), since two MERGEs touching the same files raise `ConcurrentAppendException`/`ConcurrentDeleteReadException`.

### Example C — Idempotent daily batch with `replaceWhere`, DQ gate, and compaction

```python
import sys
from pyspark.sql import functions as F

dbutils.widgets.text("run_date", "")
run_date = dbutils.widgets.get("run_date")            # e.g. 2025-03-14; never current_date()

raw = (spark.read.format("parquet")
       .load(f"s3://acme-landing/sales/dt={run_date}/"))

clean = (raw.select("sale_id", F.col("amount").cast("decimal(18,2)").alias("amount"),
                    F.to_timestamp("sale_ts").alias("sale_ts"), "store_id")
         .withColumn("sale_date", F.to_date("sale_ts"))
         .where(F.col("sale_date") == F.lit(run_date).cast("date"))      # only this date
         .dropDuplicates(["sale_id"]))

# DQ gate: audit before publish
bad = clean.where("sale_id IS NULL OR amount < 0").count()
total = clean.count()
if total == 0 or bad / total > 0.001:
    raise RuntimeError(f"DQ gate failed for {run_date}: {bad}/{total} bad rows")

(clean.write.format("delta").mode("overwrite")
      .option("replaceWhere", f"sale_date = '{run_date}'")
      .saveAsTable("main.silver.sales"))

spark.sql(f"OPTIMIZE main.silver.sales WHERE sale_date = '{run_date}'")
```

Under the hood: the overwrite is one atomic commit containing `remove` actions for the existing files of that date and `add` actions for the new ones; if the job dies before commit, nothing changes; if it is rerun, the same slice is replaced with the same content. `clean.count()` and the write recompute `clean` unless you `cache()` it; for large inputs write to a staging table first (write-audit-publish) rather than reading twice. The `replaceWhere` constraint check fails the write if any row has a different `sale_date`.

---

## Cheat sheet

| Topic | Key command / config | Notes |
|---|---|---|
| Auto Loader | `format("cloudFiles")`, `cloudFiles.format`, `cloudFiles.schemaLocation`, `cloudFiles.schemaEvolutionMode`, `cloudFiles.maxFilesPerTrigger` (1000) | `_rescued_data` column holds unparsed data |
| Idempotent append | `txnAppId` + `txnVersion` | Reset appId if checkpoint recreated |
| Slice overwrite | `.option("replaceWhere", "dt = '...'")` | Constraint-checked |
| Dynamic overwrite | `partitionOverwriteMode=dynamic` | Risky; prefer replaceWhere |
| MERGE delete unmatched | `WHEN NOT MATCHED BY SOURCE [AND cond] THEN DELETE` | Always add predicate |
| CDC declarative | `AUTO CDC INTO` / `APPLY CHANGES INTO` / `dlt.apply_changes` | `KEYS`, `SEQUENCE BY`, `STORED AS SCD TYPE 1|2` |
| SCD2 columns | `__START_AT`, `__END_AT` | Declarative SCD2 |
| Expectations | `@dlt.expect`, `expect_or_drop`, `expect_or_fail`, `expect_all*` | Metrics in event log |
| Constraints | `ALTER TABLE ADD CONSTRAINT c CHECK (...)`, `ALTER COLUMN SET NOT NULL` | Writes fail on violation |
| Stream dedup | `dropDuplicates`, `dropDuplicatesWithinWatermark` (3.5+) | Watermark bounds state |
| Row mask | `ALTER TABLE t ALTER COLUMN c SET MASK fn` | UC |
| Row filter | `ALTER TABLE t SET ROW FILTER fn ON (c)` | UC |
| Compaction | `OPTIMIZE t [WHERE p] [ZORDER BY (c)]` | Idempotent |
| Auto optimize | `delta.autoOptimize.optimizeWrite`, `delta.autoOptimize.autoCompact` | Table properties |
| Clustering | `CLUSTER BY (a,b)`, `CLUSTER BY AUTO` | Not with PARTITIONED BY / ZORDER |
| Stats columns | `delta.dataSkippingNumIndexedCols` (32), `delta.dataSkippingStatsColumns` | Skipping uses first N columns |
| Bloom index | `CREATE BLOOMFILTER INDEX ON TABLE t FOR COLUMNS (c OPTIONS (fpp=0.1, numItems=...))` | Databricks only |
| Retention | `delta.deletedFileRetentionDuration` (7 days), `delta.logRetentionDuration` (30 days) | VACUUM uses the former |
| GDPR purge | `DELETE`, `REORG TABLE t APPLY (PURGE)`, `VACUUM t` | Also CDF, copies |
| Schema registry | `from_avro(col, options=...)` (Databricks) | Confluent header = 5 bytes |

---

## Quiz

**1.** In medallion architecture, which statement about Bronze is best practice?
A. Drop invalid rows to keep Bronze clean. B. Store data append-only with ingestion metadata. C. Apply SCD2 in Bronze. D. Always partition by user_id.

**2.** A MERGE with duplicate source rows for one key, and a `WHEN MATCHED THEN UPDATE` clause, will:
A. Apply the last row. B. Apply an arbitrary row. C. Fail with a multiple-source-row-match error. D. Skip the key.

**3.** Which is the safest way to idempotently rewrite one day of a partitioned Delta table?
A. `mode("append")` after DELETE. B. `replaceWhere` on that date. C. `mode("overwrite")` without options. D. `saveAsFile`.

**4.** In SCD2 via MERGE, a source row with a NULL merge key will:
A. Match every target row. B. Fail. C. Never match, so it triggers the not-matched insert. D. Be dropped.

**5.** `dropDuplicatesWithinWatermark` differs from `dropDuplicates(["id","event_ts"])` with watermark in that it:
A. Needs no watermark. B. Dedups by key even when duplicates have different event times within the delay. C. Works only in batch. D. Stores state forever.

**6.** Which table is a poor candidate for Hive-style partitioning?
A. 50 TB events table by day. B. 200 GB table by `user_id` (50M distinct). C. 5 TB by region (10 values). D. 10 TB logs by month.

**7.** After `DELETE FROM t WHERE id = 7` with deletion vectors on, which sequence physically removes the row from storage?
A. VACUUM only. B. REORG TABLE ... APPLY (PURGE) then VACUUM (after retention). C. OPTIMIZE ZORDER. D. ANALYZE TABLE.

**8.** A Confluent-encoded Avro message begins with:
A. 4-byte schema id. B. Magic byte 0 + 4-byte schema id. C. JSON schema. D. Parquet footer.

**9.** `OPTIMIZE ... ZORDER BY (col)` cannot be used with:
A. Partitioned tables. B. A partition column as the Z-order column. C. Tables with more than 10 files. D. Unity Catalog.

**10.** Which DLT expectation form stops the update when violated?
A. `expect` B. `expect_or_drop` C. `expect_or_fail` D. `expect_all`

<details markdown="1">
<summary>Answers</summary>

1. **B** - Bronze is the replay/audit source; keep it raw and append-only.
2. **C** - Delta raises an error when multiple source rows match the same target row for update/delete.
3. **B** - `replaceWhere` is atomic, explicit, and constraint-checked.
4. **C** - `NULL = x` is not true, so the row is unmatched and inserted.
5. **B** - It dedups on key only, bounded by watermark delay, even if event times differ.
6. **B** - High-cardinality partition column produces millions of tiny partitions.
7. **B** - DV delete is logical; PURGE rewrites files, VACUUM deletes the old files.
8. **B** - Magic byte 0x0 followed by a 4-byte big-endian schema id.
9. **B** - Partition values are constant per partition; Z-ordering them is meaningless and disallowed.
10. **C** - `expect_or_fail` fails the update; `expect` only records, `expect_or_drop` drops rows.

</details>

---

## Scenario-based problems

### Scenario 1 — Orders stream duplicates after job restarts (Coding)

**Symptoms:** A `foreachBatch` job appends to `main.silver.orders` (800M rows). After cluster preemptions, finance finds ~0.3% duplicate `order_id`s. Batches are ~5M rows. Table is not merge-able cheaply (append-only requirement from downstream streaming readers).

Starter code:

```python
def write_batch(df, batch_id):
    df.write.format("delta").mode("append").saveAsTable("main.silver.orders")

(spark.readStream.table("main.bronze.orders")
   .writeStream.foreachBatch(write_batch)
   .option("checkpointLocation", "/Volumes/main/ops/chk/orders_silver")
   .start())
```

<details markdown="1">
<summary>Solution</summary>

Cause: `foreachBatch` is at-least-once. If the executor/driver dies after the Delta commit but before the streaming commit log entry, the batch re-runs with the same `batch_id` and appends again. Fix: make the write idempotent with `txnAppId` / `txnVersion`, and dedup within the batch (Bronze itself may contain duplicates).

```python
def write_batch(df, batch_id):
    (df.dropDuplicates(["order_id"])                         # intra-batch dupes
       .write.format("delta")
       .option("txnAppId", "orders_silver_v1")
       .option("txnVersion", batch_id)
       .mode("append")
       .saveAsTable("main.silver.orders"))
```

Reasoning: the `SetTransaction` is committed atomically with the data; on replay `batch_id <= last version` and the write is skipped. Existing duplicates must be cleaned once (row_number over `order_id`, rewrite via `MERGE ... WHEN MATCHED AND s.rn > 1 THEN DELETE` or rebuild the table). If cross-batch duplicates exist in Bronze (producer retries), an append-only sink cannot catch them; use insert-only `MERGE` with a bounded `ON` predicate, or `dropDuplicatesWithinWatermark` upstream. Caveats: use a new `txnAppId` if the checkpoint is recreated; do not reuse the id across queries.
</details>

### Scenario 2 — Nightly SCD2 job is 6 hours and growing (Design)

**Symptoms:** `dim_customer` (900M rows including history, 40 columns) is updated nightly from 3M changed customers. The MERGE rewrites ~85% of the files. Table is unpartitioned, files ~1 GB, no clustering. SLA 2 hours.

<details markdown="1">
<summary>Solution</summary>

Diagnosis: `DESCRIBE HISTORY` shows `numTargetFilesRemoved` ~ most of the table: the merge key (`customer_id`) is randomly distributed across files, so any file contains at least one touched customer. Fixes (combine):

1. Layout: `ALTER TABLE ... CLUSTER BY (customer_id)` (or Z-order on `customer_id` if clustering is unavailable) then `OPTIMIZE`, so a customer's rows live in few files and data skipping prunes the join. Add `is_current = true` in the `ON` clause.
2. Reduce rewrite size: enable deletion vectors (`delta.enableDeletionVectors = true`) so closing a row writes a DV instead of rewriting a 1 GB file; set `delta.tuneFileSizesForRewrites = true` (smaller files, ~64-256 MB, for merge-heavy tables).
3. Reduce candidate set: only merge *really* changed rows (null-safe comparison against current rows), as in the staged-updates pattern; hash the tracked columns into `row_hash` and compare one column.
4. Consider splitting: keep a small `dim_customer_current` (SCD1-like, ~50M rows) that is merged nightly, and append closed history rows to `dim_customer_history` (append-only, no rewrite).
5. Use `AUTO CDC ... STORED AS SCD TYPE 2` if on declarative pipelines; it optimises these paths.

Expected effect: touched files drop from ~85% to the ~3-5% holding changed customers; runtime falls from hours to tens of minutes. Verify with `operationMetrics` (`numTargetFilesRemoved`, `executionTimeMs`).
</details>

### Scenario 3 — Debezium topic reprocessing after a bad deploy (Operations)

**Symptoms:** A bug in the Silver transform wrote wrong `status` values for 3 days. Bronze (raw Kafka payloads) has all events. Silver is a CDC-maintained current-state table of 2B rows consumed by a streaming Gold job. Constraint: Gold must not double count; Silver downtime < 1 hour.

<details markdown="1">
<summary>Solution</summary>

1. Fix the transform and add a regression test.
2. Do **not** reuse the Silver checkpoint (state/offsets point past the bad range, and the sink table already contains wrong data). Option A (preferred): build `silver.orders_v2` as a `DEEP CLONE` of the old Silver, then reprocess only the affected 3-day Bronze range (filter on Kafka `timestamp` or `ingest_date`) with a *new checkpoint* using the same keyed `MERGE`. Trap: the events being replayed carry the same LSNs that were already applied, so the normal guard `s._lsn > t._lsn` would **skip** them and leave the wrong values in place. For the one-off repair load use `s._lsn >= t._lsn` (equal sequence overwrites), then switch back to `>` for the steady-state job.
3. Swap: `ALTER TABLE ... RENAME` is not atomic across two tables; instead, repoint the consumer view (`CREATE OR REPLACE VIEW silver.orders AS SELECT * FROM silver.orders_v2`) which is atomic.
4. Gold streaming reads: a rewritten Silver (or changed table identity) breaks stream continuity. Either point Gold at the view with a new checkpoint and recompute Gold for the affected dates via `replaceWhere`, or read Silver's Change Data Feed so corrections flow as updates (`_change_type` = `update_preimage/update_postimage`) and Gold applies deltas, preventing double counting.
5. Prevent recurrence: write-audit-publish for Silver deploys; keep Bronze retention > detection time.

Key point: reprocessing logic must be idempotent *and* the "newer wins" guard must allow equal-sequence overwrite during repair; otherwise correct data is rejected.
</details>

### Scenario 4 — Streaming dedup state explosion (Coding)

**Symptoms:** A click stream (40k events/s, ids unique, producer retries up to 5 minutes later) uses `dropDuplicates(["click_id"])`. After 3 days, micro-batch time rises from 4 s to 90 s, executors OOM; state is 1.2 TB. Starter:

```python
clicks = (spark.readStream.format("kafka")...load()
          .select(F.from_json(F.col("value").cast("string"), schema).alias("c")).select("c.*"))
deduped = clicks.dropDuplicates(["click_id"])
```

<details markdown="1">
<summary>Solution</summary>

State holds every click id forever. Bound it: duplicates arrive within 5 minutes, so a 10-minute watermark is sufficient.

```python
deduped = (clicks
    .withWatermark("click_ts", "10 minutes")
    .dropDuplicatesWithinWatermark(["click_id"]))      # Spark 3.5+

(deduped.writeStream
    .option("checkpointLocation", "/Volumes/main/ops/chk/clicks_dedup")
    .option("maxOffsetsPerTrigger", 5_000_000)
    .toTable("main.silver.clicks"))
```

On Spark < 3.5 use `.dropDuplicates(["click_id", "click_ts"])` provided retries preserve `click_ts`. Also enable RocksDB: `spark.conf.set("spark.sql.streaming.stateStore.providerClass", "org.apache.spark.sql.execution.streaming.state.RocksDBStateStoreProvider")` (must be set before the first run with the checkpoint; changing provider on an existing checkpoint is not supported, so start a new checkpoint). State shrinks to roughly 10 minutes x 40k/s = 24M keys (~ low GBs). Trade-off: a duplicate older than the watermark delay slips through; add a nightly batch dedup of Silver (insert-only anti-join against the last N days) if exactness is required. Because the state schema/operator changed, a new checkpoint is required, so replay from Kafka offsets/Bronze with `availableNow` first.
</details>

### Scenario 5 — GDPR erasure across a lakehouse (Governance)

**Symptoms:** Legal requires erasing a user within 30 days from all data. PII lives in Bronze (raw JSON), Silver `customers`, Gold aggregates (non-PII), and ML feature tables. Daily volume 2 TB; 40 requests/week.

<details markdown="1">
<summary>Solution</summary>

1. Inventory with Unity Catalog tags/lineage: which tables contain `user_id`/PII columns (column lineage identifies downstream copies).
2. Maintain a `privacy.erasure_requests(user_id, requested_at, completed_at)` table.
3. Weekly batch job (amortise rewrites): for each PII table run `DELETE FROM t WHERE user_id IN (SELECT user_id FROM privacy.erasure_requests WHERE completed_at IS NULL)` — for Bronze, clustered/Z-ordered on `user_id` to limit rewritten files; enable deletion vectors for cheap deletes, then `REORG TABLE t APPLY (PURGE)` and `VACUUM` after retention.
4. Better long-term: **tokenise at ingest** so Bronze holds `user_token` and the token-to-identity map lives in one vault table; erasure deletes the vault row (crypto-shredding), making all downstream copies non-identifying. Gold aggregates need no action.
5. Streaming consumers: add `skipChangeCommits` or consume CDF.
6. Evidence: record `DESCRIBE HISTORY` versions and VACUUM completion in the request table for audit.

Reason for batching: every `DELETE` rewrites touched files; 40 individual deletes/week against a multi-TB Bronze would be 40 passes, while one weekly `IN` pass costs one scan.
</details>

---

## Reconcile a restarted incremental load

A checkpoint answers how far the reader progressed. A sink receipt answers which effects actually committed. Simulate a crash after persisting batch 8 but before recording its checkpoint. The retry must preserve the original contribution to revenue.

```python
receipts = {}
for batch, cents in [(7, 200), (8, 150), (8, 150)]:
    assert receipts.setdefault(batch, cents) == cents
print(sum(receipts.values()))
```

```text
350
```

## Review questions

**1. Why compare amounts on duplicate IDs?**

A reused ID with changed data is a conflict. Ignoring it silently would hide upstream corruption.

**2. What makes this safe across process restarts?**

Persist a unique pipeline and batch key with the output in one transaction, or make the sink operation itself idempotent.

**3. What if two distinct batches contain the same sale?**

A batch receipt only covers delivery retries. Enforce a separate business key for the sale at the appropriate grain.

## References

- Delta Lake documentation: https://docs.delta.io/
- Databricks documentation (medallion, Delta, Unity Catalog, Auto Loader, DLT/Lakeflow, SQL): https://docs.databricks.com/
- Apache Spark documentation (Structured Streaming programming guide, SQL, `dropDuplicates`): https://spark.apache.org/docs/latest/
- Confluent Schema Registry documentation: https://docs.confluent.io/platform/current/schema-registry/index.html
- Debezium documentation: https://debezium.io/documentation/
- Open Data Contract Standard (Bitol): https://bitol.io/
- Armbrust et al., "Delta Lake: High-Performance ACID Table Storage over Cloud Object Stores", PVLDB 13(12), 2020.
- Armbrust et al., "Lakehouse: A New Generation of Open Platforms that Unify Data Warehousing and Advanced Analytics", CIDR 2021.
- Armbrust et al., "Structured Streaming: A Declarative API for Real-Time Applications in Apache Spark", SIGMOD 2018.
- Kleppmann, *Designing Data-Intensive Applications* (O'Reilly) - CDC, stream processing, log-based architectures.
- Kimball & Ross, *The Data Warehouse Toolkit* - SCD types and dimensional modelling.
- Chambers & Zaharia, *Spark: The Definitive Guide* (O'Reilly).
- Marz & Warren, *Big Data: Principles and best practices of scalable realtime data systems* - origin of the Lambda architecture.
