# Module 07 — Structured Streaming

> **TLDR:** How Spark turns an unbounded stream into replayable incremental batches: sources, sinks, output modes, watermarks, state, joins, triggers, checkpoints and exactly-once delivery with Kafka and Delta Lake.

## What you'll be able to do

- Explain how Structured Streaming turns an unbounded table into incremental batch queries, and how micro-batch and continuous execution differ internally.
- Choose the right source, sink, output mode and trigger for a given latency, cost and delivery-guarantee requirement.
- Reason about event-time, watermarks, state stores (HDFS-backed vs RocksDB) and state expiration, and predict when results are emitted.
- Design stream-static and stream-stream joins with correct watermark and time-range constraints.
- Explain exactly what a checkpoint contains, what makes a pipeline exactly-once end to end, and which query changes are safe across restarts.
- Operate Kafka-based and Delta-based pipelines in production: offsets, rate limiting, `foreachBatch` idempotency, monitoring, schema evolution.

Prerequisites: [Module 01](01-spark-fundamentals.md) (architecture, execution model), [Module 02](02-dataframes-and-datasets.md) (DataFrames), [Module 05](05-performance-tuning.md) (shuffle, AQE, memory) and [Module 06](06-delta-lake.md) (Delta Lake transaction log). Target versions: Spark 3.5 and 4.x, Delta Lake 3.x, current Databricks Runtime.

How to use this module: read sections 1-9 in order, because each builds on the previous one (output modes only make sense once you know about state, and exactly-once only makes sense once you know about checkpoints). Sections 10-14 are production topics you can read in any order. Run the watermark lab in section 5 locally: it is the fastest way to build intuition for when results are emitted. Finish with the scenarios and review questions.

## 1. Overview: micro-batch vs continuous

### The programming model

Structured Streaming treats a live data stream as an **unbounded input table** to which rows are continually appended. You write a query as if against a static table; the engine runs it **incrementally** and updates a **result table**, then writes changes to a sink according to the **output mode**.

```
 Input stream                Unbounded input table             Result table             Sink
 ------------                ----------------------            -------------            ----
 offsets 0..100  ---->  rows appended each trigger  --query-->  state + results  --mode--> files/Kafka/Delta
```

The same DataFrame/SQL API is used for batch and streaming. `df.isStreaming` tells you which one you hold. Streaming DataFrames cannot call actions such as `show()`, `count()` or `collect()` directly; you must `writeStream.start()`.

Why this model matters: the engine, not you, is responsible for turning "the query over all data so far" into "the work needed for the new rows only". For a stateless query (filter, project, parse) that work is trivially "run the query on the new rows". For a stateful query (aggregation, dedupe, join) the engine must remember something between batches, and that memory, the **state store**, is what drives almost every hard problem in this module: how big it gets (watermarks), how it survives failure (checkpoints), and how it can change over time (restart compatibility).

Three ideas carry the whole module:

| Idea | Question it answers | Where it is covered |
|---|---|---|
| Replayable source + offset log | "Which input did batch N read?" | Sections 2, 9, 10 |
| Versioned state store | "What did the query remember after batch N?" | Sections 5, 6 |
| Idempotent sink keyed by batch id | "Did batch N's output already land?" | Sections 3, 9, 14 |

If all three hold, a crashed batch can be recomputed bit-for-bit and written once. That is the mechanism behind exactly-once, not a magic transactional protocol across systems.

### Micro-batch execution (default engine)

Each trigger the `MicroBatchExecution` loop does the following:

```
1. latestOffset()        ask each source for the newest available offset (bounded by rate limits)
2. WAL: write offsets/N  persist {start,end} offsets for batch N to checkpoint (write-ahead log)
3. getBatch(start,end)   build a DataFrame over exactly that range
4. Catalyst re-plans     the logical plan is re-optimised and executed as a normal batch job
                         (stateful ops read/write the state store, version N)
5. addBatch              write output to sink (sink must be idempotent per batchId)
6. commit: commits/N     mark batch complete; state store version N committed
```

```mermaid
sequenceDiagram
    participant D as "Driver (MicroBatchExecution)"
    participant S as "Source (Kafka/Delta/files)"
    participant C as "Checkpoint"
    participant E as "Executors + state store"
    participant K as "Sink"
    D->>S: latestOffset()
    D->>C: write offsets/N (WAL)
    D->>E: run batch N over [start, end)
    E->>C: commit state version N
    E->>K: addBatch(N, data)
    D->>C: write commits/N
```

The ordering is the whole trick: the offset range is made durable **before** any work happens, and the batch is marked complete only **after** the sink has accepted it. Any crash in between leaves an `offsets/N` without a `commits/N`, which tells the restarted query exactly which batch to redo and with which input.

Key consequences:

- **Latency floor** is roughly 100 ms – a few seconds (job scheduling, offset log writes, commit). The default trigger starts the next micro-batch as soon as the previous one finishes.
- **Replayability**: because offsets are written *before* processing, a restart re-runs the exact same offset range for any batch that has an `offsets/N` entry but no `commits/N` entry.
- **Full Catalyst + Tungsten + (on Databricks) Photon** apply; AQE does **not** re-optimise streaming micro-batch plans in open-source Spark (AQE is disabled for streaming queries; `spark.sql.shuffle.partitions` therefore matters and is frozen in stateful query checkpoints). On Databricks, check the documentation for your runtime for any streaming-specific adaptive behaviour rather than assuming it.

### Continuous processing (experimental)

Introduced in Spark 2.3, still marked experimental. Long-running tasks on each partition read, process and write records continuously with epoch markers coordinated by the driver for checkpointing.

```python
(df.writeStream
   .format("kafka")
   .option("kafka.bootstrap.servers", "b1:9092")
   .option("topic", "out")
   .trigger(continuous="1 second")   # checkpoint interval, NOT a batch interval
   .option("checkpointLocation", "/chk/cont")
   .start())
```

Limitations: only map-like operations (`select`, `where`, `map`, `flatMap`, ...; no aggregations, no joins, no `current_timestamp` style functions); few sources (Kafka, rate) and sinks (Kafka, memory, console); **at-least-once** guarantee only; needs one core per partition permanently; cannot be used with Delta. In practice most teams either accept micro-batch latency or use a dedicated low-latency engine (Flink, Kafka Streams). Databricks has been developing a lower-latency "real-time" execution mode for Structured Streaming; verify its current availability and limits in the Databricks docs before relying on it.

Why continuous mode is only at-least-once: there is no per-batch boundary at which the whole query pauses and commits. Epoch markers flow through long-running tasks and the driver records an epoch once every partition reports it, but a sink may already have received records of an epoch that is later replayed after a failure. Micro-batch pays for its exactly-once guarantee with the scheduling overhead of a job per batch.

| Aspect | Micro-batch | Continuous |
|---|---|---|
| End-to-end latency | ~100 ms to seconds | ~1 ms target |
| Guarantee | Exactly-once (with replayable source + idempotent sink) | At-least-once |
| Operations | All (aggregations, joins, state, windows) | Map-like only |
| Resource usage | Executors released/reused per batch | Tasks pinned for the query lifetime |
| Maturity | Production standard | Experimental |

### Creating and managing a query

```python
from pyspark.sql import SparkSession, functions as F

spark = SparkSession.builder.getOrCreate()

events = (spark.readStream
          .format("rate")
          .option("rowsPerSecond", 1000)
          .load())

agg = (events
       .withColumn("bucket", F.col("value") % 10)
       .groupBy("bucket").count())

q = (agg.writeStream
        .queryName("rate_counts")           # shows in UI / progress, memory sink table name
        .outputMode("update")
        .format("console")
        .option("checkpointLocation", "/tmp/chk/rate_counts")
        .trigger(processingTime="5 seconds")
        .start())

q.id          # UUID, persisted in checkpoint metadata; stable across restarts
q.runId       # new for every (re)start
q.status      # {'message': ..., 'isDataAvailable': ..., 'isTriggerActive': ...}
q.lastProgress
q.awaitTermination(30)   # returns bool when timeout given
q.stop()
spark.streams.active     # all active queries
```

Gotchas:

- `awaitTermination()` without a timeout blocks forever and re-raises query exceptions; on a driver running several queries use `spark.streams.awaitAnyTermination()`.
- `start()` returns immediately; if your `main` ends, the application ends (batch-style submit) unless you await.
- Each query needs its **own** `checkpointLocation`. Two queries sharing one corrupt each other.
- A streaming DataFrame used in two `writeStream` queries is **executed twice** (two independent queries, each reading the source). Use `foreachBatch` to fan out from a single read.

---

## 2. Streaming sources

| Source | Replayable | Fault-tolerant | Typical use |
|---|---|---|---|
| File (`parquet/json/csv/orc/text/avro`) | Yes | Yes | Landing-zone ingestion |
| Kafka | Yes (offsets) | Yes | Event streaming |
| Delta table | Yes (versions) | Yes | Medallion pipelines |
| Auto Loader `cloudFiles` (Databricks) | Yes | Yes | Scalable cloud file ingestion |
| Rate / rate-micro-batch | Yes | Yes | Testing, benchmarks |
| Socket | No | No | Demos only, never production |

### File source

```python
schema = "device STRING, ts TIMESTAMP, temp DOUBLE"

df = (spark.readStream
      .format("json")
      .schema(schema)                         # schema required by default
      .option("maxFilesPerTrigger", 100)      # rate limit per micro-batch
      .option("latestFirst", "false")
      .option("cleanSource", "archive")       # off | archive | delete (3.0+)
      .option("sourceArchiveDir", "/data/archive")
      .load("/data/landing/"))
```

Internals and defaults:

- Schema inference is disabled for streaming unless `spark.sql.streaming.schemaInference=true` (default `false`); a runtime schema change would otherwise break the stream.
- The source tracks processed files in the checkpoint (`sources/0/` metadata log, a `FileStreamSourceLog`). It lists the directory every trigger; with millions of files directory listing becomes the bottleneck. This is the motivation for Databricks **Auto Loader** (file-notification mode or incremental listing).
- `maxFileAge` (default `7d`) bounds how long file entries are retained for deduplication; files older than the newest file minus this age are ignored if they arrive late. `fileNameOnly` compares by name only (default `false`: full path).
- Files must be **atomically placed** (write elsewhere then rename/move). Appending to a file already seen is not re-read.
- `cleanSource` has a cost: it renames/deletes after each batch commit on the driver; on object stores rename is copy+delete, so avoid `archive` on S3 at high volume.

### Auto Loader (Databricks)

```python
raw = (spark.readStream
       .format("cloudFiles")
       .option("cloudFiles.format", "json")
       .option("cloudFiles.schemaLocation", "/Volumes/main/bronze/_schemas/events")
       .option("cloudFiles.schemaEvolutionMode", "addNewColumns")   # default when no schema given
       .option("cloudFiles.inferColumnTypes", "true")
       .option("cloudFiles.maxFilesPerTrigger", 1000)               # default 1000
       .load("s3://bucket/landing/events/"))
```

Two discovery modes: **directory listing** (default; incremental listing optimisations) and **file notification** (`cloudFiles.useNotifications=true`; Auto Loader provisions SNS/SQS on AWS, Event Grid + queue on Azure, Pub/Sub on GCP, or uses newer file-events services). Unparseable or unexpected fields land in `_rescued_data`. State is stored in a RocksDB instance in the checkpoint, giving exactly-once file ingestion.

### Kafka source

Covered fully in [section 10](#10-kafka-integration). Schema of the source DataFrame:

```
key: binary, value: binary, topic: string, partition: int, offset: long,
timestamp: timestamp, timestampType: int, (headers: array<struct<key,value>> if includeHeaders=true)
```

### Rate and rate-micro-batch sources

```python
# Rate: rows per second generated by wall-clock, columns: timestamp, value (long)
spark.readStream.format("rate") \
     .option("rowsPerSecond", 100) \
     .option("rampUpTime", "10s") \
     .option("numPartitions", 4).load()

# rate-micro-batch (Spark 3.3+): deterministic rows per batch, independent of wall clock
spark.readStream.format("rate-micro-batch") \
     .option("rowsPerBatch", 10000) \
     .option("numPartitions", 4) \
     .option("startTimestamp", 0) \
     .option("advanceMillisPerBatch", 1000).load()
```

Use `rate-micro-batch` for reproducible tests (including event-time/watermark tests, because event time advances deterministically by `advanceMillisPerBatch` per batch).

### Socket source

`spark.readStream.format("socket").option("host","localhost").option("port",9999).load()`. No offsets, no replay, data lost on failure. Testing only.

### Other sources

- **Delta** (`spark.readStream.table("t")` or `.format("delta").load(path)`), see section 13.
- **Python custom data sources** (Spark 4.0): `pyspark.sql.datasource.DataSource` supports streaming readers (`DataSourceStreamReader`, `SimpleDataSourceStreamReader`) and writers, so you can implement a source in Python without Scala.
- **Kinesis / Event Hubs / Pub/Sub**: Databricks provides a Kinesis source; Event Hubs is consumed through its Kafka-compatible endpoint or the Azure connector; Pub/Sub has a Databricks-supported connector. Check current docs for options.

### Testing helper: MemoryStream (Scala)

```scala
import org.apache.spark.sql.execution.streaming.MemoryStream
implicit val sqlCtx = spark.sqlContext
val input = MemoryStream[(String, Long)]
val q = input.toDF().groupBy("_1").count()
  .writeStream.format("memory").queryName("out").outputMode("complete").start()
input.addData(("a", 1L), ("a", 2L))
q.processAllAvailable()
spark.table("out").show()
```

---

## 3. Streaming sinks

| Sink | Fault tolerance | Output modes | Notes |
|---|---|---|---|
| File (parquet/orc/json/csv/avro/text) | Exactly-once | Append only | Writes `_spark_metadata` log in the output dir |
| Delta | Exactly-once | Append, Complete (Update is rejected; use `foreachBatch` + MERGE for upserts) | Transaction-based idempotency |
| Kafka | At-least-once | Append, Update, Complete | Duplicates possible on retries |
| `foreachBatch` | Depends on your code (at-least-once by default) | All supported by the query | Gives a batch DataFrame and `batchId` |
| `foreach` (ForeachWriter) | Depends (open/process/close with epochId) | Append, Update, Complete | Row-at-a-time |
| Console | None | All | Debug only |
| Memory | None (driver memory) | Append, Complete (Update is written as append) | Debug only, collects to the driver |

### File sink and `_spark_metadata`

```python
(df.writeStream
   .format("parquet")
   .option("path", "/data/out/events")
   .option("checkpointLocation", "/chk/events_out")
   .partitionBy("date")
   .outputMode("append")
   .start())
```

The sink writes data files to staging then commits the list of files for batch N to `/data/out/events/_spark_metadata/N`. Spark readers of that directory consult the log, so uncommitted files from a failed batch are ignored. Non-Spark readers (e.g. Athena) see the stray files, a classic reason to prefer Delta as the sink. The metadata log is compacted every 10 batches by default (`spark.sql.streaming.fileSink.log.compactInterval`).

### Delta sink

```python
(df.writeStream
   .format("delta")
   .outputMode("append")
   .option("checkpointLocation", "/chk/silver")
   .toTable("main.silver.events"))       # toTable: Spark 3.1+, path alternative: .start("/path")
```

Exactly-once because the Delta writer records `(appId = query id, version = batchId)` in the transaction (a `txn` action in the `_delta_log`); if a batch is replayed, the commit is detected as already applied and skipped.

### Kafka sink

```python
out = df.select(
    F.col("device").cast("string").alias("key"),
    F.to_json(F.struct("device", "ts", "temp")).alias("value"))

(out.writeStream
    .format("kafka")
    .option("kafka.bootstrap.servers", "b1:9092")
    .option("topic", "enriched")                       # or a "topic" column per row
    .option("checkpointLocation", "/chk/kafka_out")
    .start())
```

Required column: `value` (string/binary). Optional: `key`, `headers`, `topic`, `partition`. At-least-once: if a task retries after partially producing, duplicates reach the topic. Consumers must dedupe (e.g. on a deterministic id), or you use `foreachBatch` with a transactional producer you manage yourself.

### Console and memory

```python
q = df.writeStream.format("console").option("truncate", False).option("numRows", 50).start()

q = agg.writeStream.format("memory").queryName("tmp_counts").outputMode("complete").start()
spark.sql("SELECT * FROM tmp_counts").show()
```

The memory sink holds the whole result on the driver; do not use it with high-cardinality aggregates.

### foreach (row-level)

```python
class MyWriter:
    def open(self, partition_id, epoch_id):
        self.conn = connect()          # create a connection per partition per epoch
        return True                    # False => skip this partition (e.g. already written)
    def process(self, row):
        self.conn.write(row.asDict())
    def close(self, error):
        self.conn.close()

df.writeStream.foreach(MyWriter()).start()
```

`(partition_id, epoch_id)` is the idempotency key. In practice, `foreachBatch` is preferred for anything non-trivial.

---

## 4. Output modes

| Mode | What is written each trigger | State requirement |
|---|---|---|
| **Append** | Only rows that will never change again | Finalised rows only |
| **Update** | Only rows of the result table that changed since last trigger | Holds state, sink must support upserts to be useful |
| **Complete** | The entire result table | Keeps all groups forever (no state cleanup) |

Which mode is legal for which query:

| Query type | Append | Update | Complete |
|---|---|---|---|
| Map-like (select/filter/join with static) | Yes | Yes (same as append) | No |
| Aggregation, no watermark | **No** | Yes | Yes |
| Aggregation on event-time column **with watermark** | Yes (row emitted once, after watermark passes window end) | Yes (emitted every time it changes) | Yes (but watermark does not clear state) |
| `mapGroupsWithState` | No | Yes | No |
| `flatMapGroupsWithState` | Append or Update (as declared) | Update only if declared Update | No |
| `dropDuplicates` | Yes | Yes | No |
| Stream-stream join | Append only | No | No |
| Sort (`orderBy`) | No | No | Yes (only after aggregation, in complete mode) |

```python
from pyspark.sql import functions as F

# Windowed aggregation with watermark: append emits one final row per (window, key)
windowed = (events
    .withWatermark("event_time", "10 minutes")
    .groupBy(F.window("event_time", "5 minutes"), "device")
    .agg(F.avg("temp").alias("avg_temp")))

windowed.writeStream.outputMode("append").format("delta") \
        .option("checkpointLocation", "/chk/w").toTable("main.gold.device_5m")
```

Practical rules:

- **Append + watermark** = latency penalty: a 5-minute window with a 10-minute watermark is emitted only after event time reaches roughly `window_end + 10 min`. Choose Update for dashboards that need early results, but then your sink must upsert (Delta MERGE through `foreachBatch`).
- **Update mode on file or Delta sinks** is not allowed: the file sink is append only, and the Delta sink accepts only append and complete. A query in update mode that targets Delta fails at start. Use `foreachBatch` + MERGE, which turns "this group's new value" into an upsert keyed on the group.
- **Complete mode** keeps every group in state forever; fine for a small, bounded cardinality (e.g. 10 country codes), dangerous otherwise.
- Update mode semantic nuance: "update" for a query *without* aggregation behaves like append.

How to choose, in one pass:

| Consumer need | Mode | Sink pattern |
|---|---|---|
| Immutable facts, downstream streams read the table | Append | Native Delta sink (`toTable`) |
| Final windowed results, lateness tolerated | Append + watermark | Native Delta sink; accept `window_end + delay` latency |
| Fresh partial results (dashboards, alerting) | Update | `foreachBatch` + MERGE that **overwrites** the aggregate |
| Small, bounded result set rewritten every batch | Complete | Delta sink (each batch overwrites the table) |

The underlying trade-off is always the same: append mode buys immutability (simple downstream, streamable output) at the cost of latency; update mode buys freshness at the cost of a mutable target that downstream streams cannot easily consume without Change Data Feed.

---

## 5. Watermarks and late data

### How the watermark is computed

For event-time stateful operations, the engine must know when it is safe to drop state. A **watermark** is a moving threshold:

```
watermark(batch N+1) = max(event_time seen up to end of batch N) - delayThreshold
```

Two important properties:

- The watermark used in micro-batch N+1 is computed from data seen in batches up to **N** (it lags by one batch). If no new data arrives, the watermark does not advance, so the last window may not be emitted in append mode until later data or the next batch with new data. (`onQueryIdle`/no-data batches: Spark runs an extra "no-data" batch to flush state when the watermark advances, controlled by `spark.sql.streaming.noDataMicroBatches.enabled`, default `true`.)
- Semantic guarantee is **one-sided**: data delayed by less than the threshold is *guaranteed* to be processed; data later than that *may or may not* be dropped.

Why "max event time minus a delay" and not wall clock: the engine has no way to know how late data can be, but it does know how far event time has progressed. Deriving the watermark from data makes the query's output depend only on its input, which is what makes replays and backfills deterministic: reprocessing last week's data produces the same windows as running live. The cost is that event time only moves when data moves, so idle sources stall the watermark (see Scenario 1). It also means one producer with a skewed clock (events stamped in the future) can push the watermark forward and cause everyone else's data to be dropped as "late"; filter or clamp implausible future timestamps before `withWatermark`.

```python
events = (spark.readStream.table("main.bronze.events")
          .withWatermark("event_time", "10 minutes"))     # must be called BEFORE the stateful op

agg = (events
       .groupBy(F.window("event_time", "5 minutes", "1 minute"), "device")   # sliding window
       .count())
```

### Watermark rules and gotchas

1. `withWatermark` must reference the **same timestamp column** used in the aggregation/join; calling it after the aggregation has no effect (and `withWatermark` on a derived/renamed column works only if the column lineage is preserved).
2. Must be set on the input side of the stateful op, not just before `writeStream`.
3. Watermark delay is a business trade-off: larger delay = more state + higher append latency but fewer dropped rows.
4. With **multiple streams/watermarks** (joins, unions), the global watermark is chosen by `spark.sql.streaming.multipleWatermarkPolicy`: `min` (default, safest, slowest) or `max`. Since Spark 3.4, multiple stateful operators can be chained, each with its own watermark propagated, which was previously rejected for append mode.
5. Rows dropped by the watermark are counted in `stateOperators[i].numRowsDroppedByWatermark` in progress reports. Monitor it; silent data loss is the main risk.
6. `window()` column is a struct `{start, end}`; the window is closed for append when `watermark >= window.end`.
7. Watermark does not delay processing of data in **update** mode; it only controls state cleanup (and dropping of too-late records for aggregation).

### Deduplication with watermark

```python
# Classic: key includes event time column, watermark bounds state
(events.withWatermark("event_time", "1 hour")
       .dropDuplicates(["event_id", "event_time"]))

# Spark 3.5+: dedupe on id only, within watermark of event time of the first-seen record
(events.withWatermark("event_time", "1 hour")
       .dropDuplicatesWithinWatermark(["event_id"]))
```

Without a watermark, `dropDuplicates` keeps every key forever (unbounded state).

### Watermark timeline example

Delay = 10 minutes, 5-minute tumbling windows, append mode. "WM in effect" is the watermark used while the batch runs, computed from the max event time of all *earlier* batches.

| Batch | Arriving event times | WM in effect | Max seen after batch | What happens |
|---|---|---|---|---|
| 0 | 10:01, 10:03, 10:07 | none | 10:07 | Rows go into windows [10:00,10:05) and [10:05,10:10) |
| 1 | 10:12 | 09:57 | 10:12 | Nothing is final yet |
| 2 | 10:20, 10:04 | 10:02 | 10:20 | 10:04 is late but newer than the WM: accepted, [10:00,10:05) now has 3 rows |
| 3 | 10:03 | 10:10 | 10:20 | 10:03 is older than the WM: dropped (`numRowsDroppedByWatermark` = 1). Windows ending at or before 10:10 are emitted and their state is removed |

Two lessons: a row can be late and still counted (batch 2), and the emitted result for [10:00,10:05) appears only once event time has moved 10 minutes past the window end. The watermark is monotonic: it never moves backwards even if a later batch has a lower max event time. Exact boundary handling (a row exactly equal to the watermark) is an implementation detail; do not build business logic on it. Assert behaviour in tests, as in the lab below.

### Lab: watch a watermark close windows

This runs on a laptop (`pip install pyspark`, Java 17+) and replays the timeline above. Each file is written atomically (temp name, then rename), and `processAllAvailable()` runs everything currently available, so each file becomes its own micro-batch.

```python
import json, os, tempfile
from pyspark.sql import SparkSession, functions as F

spark = (SparkSession.builder.master("local[2]")
         .config("spark.sql.shuffle.partitions", "2")
         .config("spark.sql.session.timeZone", "UTC")
         .getOrCreate())
spark.sparkContext.setLogLevel("WARN")

src, chk = tempfile.mkdtemp(), tempfile.mkdtemp()

def land(n, times):
    tmp = os.path.join(src, f"_tmp_{n}.json")          # files starting with _ are ignored by the source
    with open(tmp, "w") as f:
        for t in times:
            f.write(json.dumps({"ts": f"2026-01-10T{t}:00"}) + "\n")
    os.rename(tmp, os.path.join(src, f"batch_{n}.json"))   # atomic publish

counts = (spark.readStream.schema("ts TIMESTAMP").json(src)
          .withWatermark("ts", "10 minutes")
          .groupBy(F.window("ts", "5 minutes"))
          .count())

q = (counts.writeStream.outputMode("append").format("memory")
     .queryName("win_counts").option("checkpointLocation", chk).start())

batches = [["10:01", "10:03", "10:07"], ["10:12"], ["10:20", "10:04"], ["10:03"],
           ["11:00"], ["11:01"]]                           # last two only advance the watermark
for i, times in enumerate(batches):
    land(i, times)
    q.processAllAvailable()

spark.sql("""
  SELECT date_format(window.start, 'HH:mm') AS start,
         date_format(window.end,   'HH:mm') AS end, count
  FROM win_counts ORDER BY start""").show()
q.stop()
```

Expected output:

```
+-----+-----+-----+
|start|  end|count|
+-----+-----+-----+
|10:00|10:05|    3|
|10:05|10:10|    1|
|10:10|10:15|    1|
|10:20|10:25|    1|
+-----+-----+-----+
```

Read it against the table: the 10:03 row in batch 3 is missing from the first window (dropped as too late), and the 11:00 / 11:01 windows are absent because the watermark (10:50) has not passed their end. Try changing the output mode to `update` and printing the table after every batch: you will see the same windows emitted repeatedly with growing counts, and the memory sink will hold several versions of each window.

---

## 6. Stateful operations

### State store architecture

```
              Executor                                 Checkpoint (durable)
  task(partition p) ──► StateStore[p] (in-memory map)    state/<opId>/<partition>/<version>.delta
                          │  per batch: get / put / remove      state/.../<version>.snapshot
                          └─ commit() ─────────────────────────► (written by the executor, async cleanup)
```

- State is **partitioned by key hash into `spark.sql.shuffle.partitions` partitions, a number frozen at the first run**. Changing it for an existing checkpoint fails or is ignored; you need a new checkpoint (reprocess) to repartition state. Set it deliberately before first start (default 200 is too high for small jobs and too low for huge state).
- **HDFSBackedStateStoreProvider** (default): whole partition state in JVM heap as a `HashMap`, written as delta files plus periodic snapshots (`spark.sql.streaming.stateStore.minDeltasForSnapshot`, default 10). Heap pressure and GC pauses grow with state size.
- **RocksDBStateStoreProvider** (Spark 3.2+): state in native memory/disk via RocksDB, only a working set in heap. Enable:

```python
spark.conf.set(
  "spark.sql.streaming.stateStore.providerClass",
  "org.apache.spark.sql.execution.streaming.state.RocksDBStateStoreProvider")
# Spark 3.5+: upload only changelogs instead of full RocksDB snapshots at each commit
spark.conf.set("spark.sql.streaming.stateStore.rocksdb.changelogCheckpointing.enabled", "true")
```

  On Databricks, RocksDB state store is enabled with
  `spark.conf.set("spark.sql.streaming.stateStore.providerClass", "com.databricks.sql.streaming.state.RocksDBStateStoreProvider")`
  (Databricks-specific class name; it is the default in recent runtimes for some workloads, check your DBR docs). RocksDB gives far lower GC and supports state sizes well beyond heap; trade-off is serialisation cost.
- State store maintenance (snapshotting, cleanup of old versions) runs in a background thread; `spark.sql.streaming.minBatchesToRetain` (default 100) keeps that many versions.
- Changing state schema (e.g. adding an aggregate) across restarts is **not** supported: you must start a new checkpoint.

### Built-in stateful operators

- `groupBy().agg()` (streaming aggregation), including `window()`.
- `dropDuplicates`, `dropDuplicatesWithinWatermark`.
- Stream-stream joins (state per side).
- `limit`/`distinct` restrictions: `limit` and `take` not supported; `distinct` is supported only as part of stateful dedupe; `sort` only after aggregation in complete mode; `count()` -> use `groupBy().count()`.

### Arbitrary stateful processing

Scala/Java (Typed Dataset API):

```scala
import org.apache.spark.sql.streaming._

case class Event(user: String, ts: java.sql.Timestamp, amount: Double)
case class SessionState(count: Long, total: Double, lastTs: Long)
case class SessionOut(user: String, count: Long, total: Double, expired: Boolean)

def update(user: String, events: Iterator[Event],
           state: GroupState[SessionState]): Iterator[SessionOut] = {
  if (state.hasTimedOut) {
    val s = state.get
    state.remove()
    Iterator(SessionOut(user, s.count, s.total, expired = true))
  } else {
    val s = state.getOption.getOrElse(SessionState(0, 0.0, 0L))
    val evs = events.toSeq
    val ns = SessionState(s.count + evs.size, s.total + evs.map(_.amount).sum,
                          evs.map(_.ts.getTime).max)
    state.update(ns)
    state.setTimeoutDuration("30 minutes")        // ProcessingTimeTimeout
    Iterator.empty
  }
}

ds.groupByKey(_.user)
  .flatMapGroupsWithState(OutputMode.Append, GroupStateTimeout.ProcessingTimeTimeout)(update)
```

PySpark (3.4+): `applyInPandasWithState`:

```python
from pyspark.sql.streaming.state import GroupStateTimeout
import pandas as pd

def update(key, pdf_iter, state):
    (user,) = key
    if state.hasTimedOut:
        (count, total) = state.get
        state.remove()
        yield pd.DataFrame({"user": [user], "count": [count], "total": [total]})
        return
    count, total = state.get if state.exists else (0, 0.0)
    for pdf in pdf_iter:
        count += len(pdf); total += float(pdf["amount"].sum())
    state.update((count, total))
    state.setTimeoutDuration(30 * 60 * 1000)           # milliseconds
    # Emit nothing until the timeout fires. The function must still be a generator,
    # so yield from an empty iterator instead of building an untyped empty DataFrame.
    yield from ()

out = (events.groupBy("user")
       .applyInPandasWithState(update,
            outputStructType="user string, count long, total double",
            stateStructType="count long, total double",
            outputMode="append",
            timeoutConf=GroupStateTimeout.ProcessingTimeTimeout))
```

Timeout types:

| Timeout | Based on | Fires when | Notes |
|---|---|---|---|
| `NoTimeout` | none | never | You must manage state removal |
| `ProcessingTimeTimeout` | wall clock | `setTimeoutDuration` elapses | Only fires when a trigger runs; non-deterministic on replay |
| `EventTimeTimeout` | watermark | `setTimeoutTimestamp` <= watermark | Requires `withWatermark`; deterministic |

Important semantics: the function is called for a key **when data arrives or its timeout fires**; timeouts are checked only when the query processes a batch (hence no-data batches matter). State must be small and serialisable.

**Spark 4.0: `transformWithState`** (Scala/Java and PySpark `transformWithStateInPandas`) is the successor API: a `StatefulProcessor` with typed `ValueState`, `ListState`, `MapState`, per-state **TTL**, timers (processing and event time), multiple state variables per key, and state schema evolution. Requires the RocksDB state store. Use it for new code on Spark 4.x / recent Databricks runtimes; `flatMapGroupsWithState` remains supported.

### State data source (Spark 4.0)

```python
# Inspect checkpoint state offline (Spark 4.0 state data source, read-only)
spark.read.format("statestore").load("/chk/my_query").show()
spark.read.format("state-metadata").load("/chk/my_query").show()
```

Useful for debugging key skew and state growth. (On Databricks the equivalent is the `state reader` capability in recent runtimes; confirm syntax in the docs for your DBR.)

### State growth checklist

- Aggregation by event-time window without watermark: **unbounded**.
- `dropDuplicates` without watermark: **unbounded**.
- `groupBy("user_id")` without time dimension: **unbounded** by design; pair with arbitrary state + timeout/TTL.
- Stream-stream join without time constraint: **unbounded**.

---

## 7. Stream-static and stream-stream joins

### Stream-static join

Enrich a stream with a slowly changing dimension.

```python
dim = spark.read.table("main.ref.devices")                 # static (batch) DataFrame
stream = spark.readStream.table("main.bronze.readings")

enriched = stream.join(F.broadcast(dim), "device_id", "left")   # stream on the left
```

- Supported: inner; left outer (stream on left); right outer (stream on right). **Not** supported: full outer, or the *static* side being the preserved side (e.g. stream left-joined as right).
- **Stateless**: no state store, no watermark needed.
- Freshness: the static side's plan is re-executed every micro-batch. For a **Delta** static table, each micro-batch reads the latest committed snapshot, so dimension updates are picked up automatically (this is a major Delta advantage over Parquet-based static sides, where caching and file listing behaviour can lead to stale reads). If you call `.cache()` on the static DataFrame you freeze it.
- Pair with `broadcast()` hint; a shuffle-based join in every micro-batch is wasteful for small dimensions.
- Late-arriving dimension rows cause missing matches with no retroactive fix. If a stream row arrives before its dimension row, a left join emits NULLs permanently. Mitigations: stream-stream join to the dimension change stream, or periodic re-processing.

### Stream-stream joins

Both sides are buffered in state because any row may match a future row from the other side.

```python
impressions = (spark.readStream.table("main.bronze.impressions")
               .withWatermark("imp_time", "2 hours")
               .select(F.col("ad_id").alias("imp_ad"), "imp_time"))

clicks = (spark.readStream.table("main.bronze.clicks")
          .withWatermark("click_time", "3 hours")
          .select(F.col("ad_id").alias("clk_ad"), "click_time"))

joined = impressions.join(
    clicks,
    F.expr("""
        imp_ad = clk_ad AND
        click_time >= imp_time AND
        click_time <= imp_time + interval 1 hour
    """),
    "leftOuter")
```

Requirements and behaviour:

| Join type | Supported | Requirements |
|---|---|---|
| Inner | Yes | Watermark + time-range condition optional but **strongly recommended** to bound state |
| Left/Right outer | Yes | Watermark on the non-preserved side **and** a time-range condition **required**; watermark on the preserved side recommended so its state is also cleaned |
| Full outer | Yes (Spark 3.1+) | Watermark on at least one side plus time-range condition; in practice set both |
| Left semi | Yes (3.1+) | Watermark on the right side + time-range condition |
| Left anti | No (batch only) | Rewrite as left outer + `WHERE right_key IS NULL` |

- Output mode must be **append**. Unmatched rows in outer joins are emitted **late**: only when the watermark proves no match can arrive, so NULL-padded rows appear after `time-range upper bound + watermark delay`.
- State eviction is driven by watermark + the time constraint: the join can drop buffered right rows once `watermark > left_time + 1 hour`.
- Plan shows `StreamingSymmetricHashJoin`. State for each side is stored using a key-to-value state store with an additional "matched" flag for outer joins.
- Equality keys give hash partitioning; without an equi-join key it degenerates into a huge cross product; do not.
- Chaining: before Spark 3.4, you could not do an aggregation after a stream-stream join in append mode; from 3.4, multiple stateful operators are allowed provided each operator's input has correct watermark propagation (the join output carries the `max`/`min` watermark column semantics defined by the operator; for window after join, use the `window` struct or explicit event-time columns).

```python
# Verify a plan uses the streaming join and look for state operators
joined.writeStream.format("memory").queryName("j").outputMode("append").start()
```

### Stream-static vs stream-stream decision

```
Is the other side a slowly changing table you can re-read each batch?  -> stream-static (stateless, cheap)
Is the other side an event stream with matching in a bounded time?     -> stream-stream + watermarks + time range
Is the other side unbounded and matching is unbounded?                 -> redesign (state store of key -> latest), e.g. flatMapGroupsWithState or MERGE into a Delta table
```

A useful way to see the difference: in a stream-static join the *static side is re-read and the stream side is forgotten* (no state), so correctness depends on the dimension being ready before the fact arrives. In a stream-stream join *both sides are remembered for a bounded time*, so either side may arrive first, and the time bound is what you pay in state. Choosing the join is really choosing which side is allowed to be late.

---

## 8. Trigger types

| Trigger | API | Behaviour |
|---|---|---|
| Default (unspecified) | — | Next micro-batch starts as soon as the previous one ends (max throughput, no idle waiting beyond polling) |
| Fixed interval | `trigger(processingTime="1 minute")` | Batches start at fixed intervals; if a batch overruns, next starts immediately after; no batch if no new data |
| Once (deprecated) | `trigger(once=True)` | One micro-batch of *all* available data, then stop. Deprecated in favour of `availableNow` (Spark 3.4+) |
| AvailableNow | `trigger(availableNow=True)` | Process all data available at start, **in multiple micro-batches** honouring rate limits, then stop. Spark 3.3+ (Delta, files, Kafka) |
| Continuous | `trigger(continuous="1 second")` | Experimental low-latency mode, see section 1 |
| Real-time (Databricks, newer) | see Databricks docs | Lower-latency mode under active development; check current documentation for API and limits |

```python
# Cheap scheduled "streaming as incremental batch" job
(df.writeStream
   .trigger(availableNow=True)
   .option("checkpointLocation", "/chk/daily")
   .toTable("main.silver.t")
   .awaitTermination())
```

Why `availableNow` beats `once`:

- `once` ignores `maxFilesPerTrigger` / `maxOffsetsPerTrigger` / `maxBytesPerTrigger`: a large backlog becomes one gigantic batch with OOM or long-tail risk. `availableNow` splits it.
- `availableNow` fixes the end offset at query start (for Kafka/Delta it snapshots latest offsets/version), so a producer that never stops does not make the query run forever.
- With stateful ops and watermarks, `availableNow` runs an extra no-data batch at the end so the final windows are flushed (when `noDataMicroBatches.enabled`).

Fixed interval details:

- Micro-batch is skipped if no new data (but a no-data batch can still be run to expire state when a watermark is pending).
- Choosing an interval: set it to the staleness your consumers tolerate; a longer interval yields larger, fewer batches (fewer small files in Delta, fewer commits, better throughput), a shorter interval raises per-batch overhead. If `batchDuration` in progress is consistently larger than the interval, the query is falling behind.
- **Default trigger on Delta** with tiny batches creates tiny files; combine with `delta.autoOptimize.optimizeWrite` and periodic `OPTIMIZE` (or predictive optimization on UC managed tables).

Cost pattern: a continuous cluster running a stream 24x7 versus a job cluster running `availableNow` every 15 minutes. If a 15-minute latency is acceptable, the latter is usually cheaper; this is a recurring "streaming on a schedule" design on Databricks Workflows.

---

## 9. Checkpointing and exactly-once

### Checkpoint directory layout

```
/chk/my_query/
  metadata               # {"id":"<query-uuid>"} - stable query identity
  offsets/               # WAL: offsets/N contains source end-offsets + batch conf + watermark for batch N
    0  1  2 ...
  commits/               # commits/N exists => batch N fully completed
    0  1  2 ...
  sources/0/             # per-source metadata (e.g. FileStreamSourceLog, Auto Loader RocksDB)
  state/<opId>/<part>/   # state store files (delta + snapshot) / RocksDB
  (sink metadata: Delta txn app id is the query id)
```

### Recovery algorithm

```
on restart:
  last_offsets = max N in offsets/        last_commit = max N in commits/
  if last_offsets == last_commit:   start new batch N+1 from end offsets of N
  if last_offsets == last_commit+1: batch N was planned but not committed
        -> re-run batch N with the SAME offset range (read from offsets/N)
        -> restore state at version N-1
        -> sink must make the re-run idempotent
```

### What makes end-to-end exactly-once

```
Source: replayable (offsets/versions)           +
Engine: deterministic reprocessing of the same offset range, WAL of offsets, versioned state   +
Sink:   idempotent per (queryId, batchId)       =  exactly-once
```

- File sink: `_spark_metadata/N` commit log.
- Delta sink: txn `appId=queryId`, `version=batchId`.
- Kafka sink: **not** idempotent => at-least-once.
- `foreachBatch`: you must make the body idempotent, using `batchId`.
- Non-deterministic transformations break the guarantee in practice (`rand()`, `current_timestamp()`, calling external APIs, `uuid()`): a replayed batch may produce different output. Exactly-once is "effectively once" under determinism.

### Changes allowed on restart from the same checkpoint

| Change | Allowed? |
|---|---|
| Change rate limits (`maxOffsetsPerTrigger`, `maxFilesPerTrigger`) | Yes |
| Change trigger interval, switch trigger types | Yes (continuous<->micro-batch is not) |
| Add/remove filters, change projections (stateless) | Generally yes |
| Change sink output path / table | Depends; sink to a different output is allowed for some sinks, but results undefined for already-written data |
| Change number or type of sources | **No** (source ordinals are positional in checkpoint) |
| Change output mode (e.g. append<->complete) | **No** |
| Change aggregation keys / aggregate functions / `groupBy` columns | **No** (state schema) |
| Change `spark.sql.shuffle.partitions` for stateful queries | **No** (ignored or fails) |
| Change join type / join keys of stream-stream join | **No** |
| Change watermark delay | Allowed technically, but semantics are murky (it applies from next run) |
| Spark version upgrades | Mostly yes within minor lines; state format compatibility is documented per release |
| Change `checkpointLocation` | Starts as a new query: offsets restart at `startingOffsets`/`startingVersion` |

### Operational notes

- Place checkpoints on reliable storage (S3/ADLS/GCS, DBFS/UC volume). Object stores have no atomic rename, so the checkpoint file manager writes each log file in a way that never exposes partial files (on S3 this relies on the store being strongly consistent and on careful write-then-commit logic). On Databricks, use UC volumes or cloud storage paths and let the runtime handle it. Do not put checkpoints on local disk of a cluster you may lose.
- **Never delete** `offsets/N` to "skip" a failing batch lightly; deleting commits or offsets by hand can produce duplicates or loss. The supported way to reset is a new checkpoint plus an explicit start position.
- Checkpoint compatibility is not forever: Databricks recommends keeping the same DBR major line when possible and reading release notes on state format changes.
- Checkpoint growth: `spark.sql.streaming.minBatchesToRetain` (default 100) bounds `offsets`/`commits` retention; state files are cleaned by maintenance.
- Delta checkpoints: also see `spark.databricks.delta.streaming...` options in docs; not covered here.

---

## 10. Kafka integration

### Reading from Kafka

```python
raw = (spark.readStream
       .format("kafka")
       .option("kafka.bootstrap.servers", "b1:9092,b2:9092")
       .option("subscribe", "orders")                      # or subscribePattern / assign (JSON of partitions)
       .option("startingOffsets", "latest")                # latest | earliest | JSON per partition
       .option("maxOffsetsPerTrigger", 500000)             # total across partitions per micro-batch
       .option("minPartitions", 48)                        # split big topic partitions into more Spark tasks
       .option("failOnDataLoss", "true")                   # default true
       .option("kafka.security.protocol", "SASL_SSL")
       .option("kafka.sasl.mechanism", "PLAIN")
       .option("kafka.sasl.jaas.config", dbutils.secrets.get("kafka", "jaas"))
       .load())

orders = (raw
   .select(F.col("key").cast("string").alias("k"),
           F.from_json(F.col("value").cast("string"), "order_id STRING, amt DOUBLE, ts TIMESTAMP").alias("v"),
           "topic", "partition", "offset", "timestamp")
   .select("k", "v.*", "partition", "offset", F.col("timestamp").alias("kafka_ts")))
```

### Offsets are managed by Spark, not by consumer groups

- Spark **does not commit offsets to Kafka** for progress. The source of truth is the checkpoint `offsets/N` file. The Kafka consumer is created with `enable.auto.commit=false`.
- **Consumer group**: by default Spark generates a unique group id per query (`spark-kafka-source-<uuid>-...`) so that multiple queries do not interfere. Since Spark 3.0 you can set `kafka.group.id` (use with care: two queries sharing a group can fight; it matters mainly for ACL-restricted clusters) or `groupIdPrefix`. Consequently **consumer lag in Kafka tooling is not authoritative** for a Spark query (the group may show no committed offsets at all). Read lag from `StreamingQueryProgress.sources[].metrics` (`avgOffsetsBehindLatest`, `maxOffsetsBehindLatest`, `minOffsetsBehindLatest`; Kafka source, Spark 3.x+) instead.
- `startingOffsets` applies **only on the first run** (no checkpoint). After that the checkpoint wins. A JSON spec: `{"orders":{"0":23,"1":-2}}` where `-2` = earliest and `-1` = latest. `startingTimestamp` / `startingOffsetsByTimestamp` also exist (3.0+).
- `endingOffsets` is for batch reads only.

### Rate limiting and partitioning

- `maxOffsetsPerTrigger` is split proportionally across partitions based on their backlog. Default is unbounded (read everything available), a risk after downtime.
- `minPartitions` forces more Spark partitions than Kafka partitions (ranges in a Kafka partition are divided). Useful when Kafka partitions are few but heavy; the cost is that consumers can no longer be reused as effectively (Spark 3.x connects with a pool of consumers, cached per executor: `spark.kafka.consumer.cache.capacity` default 64).
- `maxTriggerDelay` (3.2+, default `15m`) with `minOffsetsPerTrigger` lets Spark wait to accumulate data for bigger batches (reduces tiny batches).

### Data loss detection

`failOnDataLoss=true` (default) throws if offsets are no longer available (topic deleted, retention expiry while the query was down, log truncation). Setting `false` lets the query continue skipping missing data, which hides loss; use only deliberately. Retention shorter than your maximum downtime + backfill window is the usual root cause; compacted topics also can cause apparent gaps. Related: `kafka.group.id`/ACL errors surface as "Failed to find data source" or authorization errors at startup.

### Writing to Kafka

See section 3. Options: `topic`, `kafka.*` producer settings (`kafka.acks=all`, `kafka.enable.idempotence=true` reduces duplicates *within a producer session* but not across Spark task retries), `includeHeaders`.

### Exactly-once into Kafka?

Not with the built-in sink. Options: (a) accept at-least-once and make consumers idempotent; (b) write to Delta with exactly-once and have a separate publisher; (c) custom `foreachBatch` with a transactional producer keyed deterministically by `(batchId, partition)` (complex because task retries can reuse transactional ids).

### Message formats

Avro with Confluent Schema Registry: use Databricks `from_avro(col, schemaRegistryAddress=..., subject=...)` (Databricks runtime) or the Spark `spark-avro` `from_avro` with an explicit schema JSON; the Confluent wire format has a 5-byte prefix (magic byte + schema id), which open-source `from_avro` does **not** strip. Protobuf: `from_protobuf` (Spark 3.4+). 

### Minimal secure config on Databricks

Use secret scopes for credentials, `kafka.ssl.truststore.location` on a UC volume or `/dbfs` path, and prefer IAM/OAuth mechanisms (`AWS_MSK_IAM`) for MSK. Event Hubs via its Kafka endpoint: bootstrap `<ns>.servicebus.windows.net:9093`, `SASL_SSL`, `PLAIN`, username `$ConnectionString`.

---

## 11. Monitoring streaming queries

### The progress object

`query.lastProgress` / `query.recentProgress` return a dict like:

```json
{
  "id": "…", "runId": "…", "name": "orders_silver", "timestamp": "2026-01-10T10:00:00.000Z",
  "batchId": 421, "numInputRows": 120000,
  "inputRowsPerSecond": 4000.0, "processedRowsPerSecond": 6000.0,
  "durationMs": {"addBatch": 18000, "commitOffsets": 120, "getBatch": 3, "latestOffset": 40,
                 "queryPlanning": 150, "triggerExecution": 20500, "walCommit": 95},
  "eventTime": {"avg": "…", "max": "…", "min": "…", "watermark": "…"},
  "stateOperators": [{"operatorName":"stateStoreSave","numRowsTotal":2400000,"numRowsUpdated":120000,
                      "numRowsDroppedByWatermark": 12,"memoryUsedBytes": 512000000,
                      "customMetrics": {"rocksdbCommitCompactLatency": 0, "...": 0}}],
  "sources": [{"description":"KafkaV2[Subscribe[orders]]",
               "startOffset":{"orders":{"0":100}},"endOffset":{"orders":{"0":150}},"latestOffset":{"orders":{"0":900}},
               "numInputRows":120000,
               "metrics":{"avgOffsetsBehindLatest":"750","maxOffsetsBehindLatest":"800","minOffsetsBehindLatest":"700"}}],
  "sink": {"description":"DeltaSink[…]","numOutputRows": -1}
}
```

How to read it:

- `inputRowsPerSecond` vs `processedRowsPerSecond`: if input > processed persistently, you fall behind.
- `triggerExecution` vs trigger interval: sustained near 100% utilisation means no headroom.
- `addBatch` dominating: the actual compute/IO; `walCommit`/`commitOffsets` large: checkpoint store latency (S3 listing/rename issues); `latestOffset` large: source listing (file sources) or Kafka metadata calls; `queryPlanning`: large plans, many columns.
- `numRowsDroppedByWatermark` > 0: data loss by lateness policy.
- `numRowsTotal` of state operators growing monotonically: state leak.
- `memoryUsedBytes` (HDFS provider) near executor heap: move to RocksDB.

### StreamingQueryListener

PySpark (3.4+):

```python
from pyspark.sql.streaming import StreamingQueryListener

class Alerting(StreamingQueryListener):
    def onQueryStarted(self, event):
        print(f"started {event.name} {event.id}")

    def onQueryProgress(self, event):
        p = event.progress
        if p.processedRowsPerSecond is not None and p.inputRowsPerSecond > 1.5 * (p.processedRowsPerSecond or 1):
            print(f"WARN lagging: {p.name} batch={p.batchId}")
        for s in p.stateOperators:
            if s.numRowsDroppedByWatermark > 0:
                print(f"WARN dropped {s.numRowsDroppedByWatermark} late rows")

    def onQueryIdle(self, event):                # Spark 3.5+
        pass

    def onQueryTerminated(self, event):
        if event.exception:
            print(f"FAILED: {event.exception}")

spark.streams.addListener(Alerting())
```

Scala: extend `org.apache.spark.sql.streaming.StreamingQueryListener`. Listener callbacks are invoked on a **single thread of the driver listener bus**; slow handlers delay events and can be dropped when the bus queue fills; never block.

For a broader observability setup (metrics pipelines, alert design, system tables) see [Module 13](13-monitoring-and-observability.md).

Other tooling: Spark UI **Structured Streaming** tab (input rate, process rate, batch duration, operation durations, state metrics); on Databricks, the query dashboard in the notebook cell and the **Streaming** tab of the Spark UI; metrics sinks (Prometheus servlet, `spark.sql.streaming.metricsEnabled=true` exposes Dropwizard metrics, default `false`). Alert on: job failure (Workflows alert), `maxOffsetsBehindLatest` growth, batch duration > SLA, state size growth.

Auto-restart: Databricks Workflows jobs with a **continuous** trigger restart the job on failure with exponential backoff; for streaming tasks set retries appropriately (see Module 09).

---

## 12. Schema changes in streaming

Scenarios and strategies:

| Change | What happens | Strategy |
|---|---|---|
| Upstream adds a column (files) | Declared schema ignores it; with `cloudFiles`, `addNewColumns` evolution fails the stream once and updates the schema file, restart picks it up | Auto Loader schema location + automatic restart in Workflows; or `rescue` mode |
| Upstream removes/renames column | Nulls or parse failures | `_rescued_data`, schema contracts, validate with expectations |
| Type widening upstream | Parser may null out or fail | `cloudFiles.schemaHints`, `schemaEvolutionMode=rescue` |
| Kafka JSON payload evolves | `from_json` silently yields nulls for missing fields and ignores extras | Use a permissive schema with `mode PERMISSIVE`, keep raw `value`, add `columnNameOfCorruptRecord` |
| Avro with Schema Registry | Writer schema id changes per message | `from_avro` with registry resolution per record (Databricks) |
| Delta source schema changes | Stream fails on non-additive changes (column drop/rename, type change) when reading | `schemaTrackingLocation` + column mapping (see section 13) |
| Delta sink target needs new column | Write fails (schema enforcement) | `mergeSchema` option or `spark.databricks.delta.schema.autoMerge.enabled`; for MERGE in `foreachBatch`, auto merge conf |
| Stateful query state schema | Cannot evolve (HDFS/RocksDB provider) | New checkpoint, reprocess; Spark 4 `transformWithState` supports state schema evolution |

Auto Loader schema evolution modes (`cloudFiles.schemaEvolutionMode`):

- `addNewColumns` (default if no schema provided): stream stops with `UnknownFieldException` when it sees new columns, schema updated, restart succeeds. Not available when you supply an explicit schema.
- `rescue`: schema never evolves; new data lands in `_rescued_data`.
- `failOnNewColumns`: fail until schema updated manually.
- `none`: default when you provide a schema; new columns ignored (unless rescued data column is configured).

```python
(spark.readStream.format("cloudFiles")
   .option("cloudFiles.format", "json")
   .option("cloudFiles.schemaLocation", "/Volumes/main/bronze/_schemas/orders")
   .option("cloudFiles.schemaHints", "amount DECIMAL(18,2), ts TIMESTAMP")
   .load(path)
 .writeStream
   .option("checkpointLocation", chk)
   .option("mergeSchema", "true")           # let Delta sink add new columns
   .toTable("main.bronze.orders"))
```

Principles: land raw data with permissive schemas (Bronze keeps `_rescued_data`/raw payload) and enforce strict schemas at Silver where failures are explicit and recoverable.

---

## 13. Delta Lake as source and sink

### Delta as a streaming source

```python
src = (spark.readStream
       .option("maxFilesPerTrigger", 1000)           # default 1000
       .option("maxBytesPerTrigger", "10g")          # soft max
       .option("startingVersion", 120)               # or "latest"; or startingTimestamp
       .option("ignoreDeletes", "true")              # tolerate partition-level deletes
       .option("skipChangeCommits", "true")          # ignore commits that UPDATE/DELETE/MERGE (Delta 2.3+, DBR 12.2+)
       .table("main.bronze.events"))
```

How it works: the source reads the transaction log, processes the initial snapshot (all current files, in batches honouring rate limits, unless `startingVersion` is specified), then tails new commits. Each commit's *added files* are the new rows. Offsets are `(reservoirVersion, index, isStartingVersion)`.

Gotchas:

- Upstream **UPDATE/DELETE/MERGE** rewrite files; the rewritten files look like "new data" and would re-emit rows, so Delta **fails** the stream with "detected a data update ... not supported". Choices: `skipChangeCommits=true` (ignore), `ignoreChanges` (older; re-emits rewritten files = duplicates), or read **Change Data Feed** (`readChangeFeed=true`) to process changes properly (see Module 06).
- `OPTIMIZE`/compaction commits are marked `dataChange=false` and are skipped, so compaction does not break streams.
- **VACUUM** with a retention shorter than your downtime deletes files the stream needs; you get FileNotFound. Keep `delta.logRetentionDuration`/deleted file retention above the maximum restart gap.
- **Schema evolution on source**: non-additive changes (rename/drop/type change with column mapping) require `schemaTrackingLocation`:

```python
(spark.readStream
   .option("schemaTrackingLocation", "/chk/events/_schema_log")   # must be inside the checkpoint directory
   .table("main.bronze.events"))
```

- Deletion vectors: DV-enabled tables are supported by the streaming source for append-only reads; DML producing DVs counts as a change commit.
- Delta sharing, views, and UC table with row filters/column masks: streaming reads have restrictions; check docs for current behaviour.
- Rate limits: `maxFilesPerTrigger` and `maxBytesPerTrigger` can be combined; the lower bound hits first. For `availableNow`, they define batch splits.

### Delta as a sink

```python
(stream.writeStream
   .outputMode("append")
   .option("checkpointLocation", "/chk/silver/events")
   .option("mergeSchema", "true")
   .trigger(processingTime="1 minute")
   .toTable("main.silver.events"))
```

- Exactly-once as described; concurrent writers (a batch job, another stream) are protected via optimistic concurrency, but conflicts (e.g. an `OPTIMIZE` rewriting files you just appended) are resolved by retry for append-only; UPDATE/DELETE conflicts can fail.
- **Small files**: each micro-batch writes at least one file per task per partition; solve with `delta.autoOptimize.optimizeWrite=true`, `delta.autoOptimize.autoCompact=true`, a longer trigger, fewer shuffle partitions or predictive optimization on UC managed tables, and liquid clustering rather than fine partitioning.
- **Update mode / upserts**: use `foreachBatch` + MERGE (section 14).
- Multiple streams can read one Delta table; multiple queries writing the same table need separate checkpoints and each gets its own `appId` for idempotency.
- `DESCRIBE HISTORY` shows `streamingUpdate` operations with `epochId` and `queryId` for debugging.

### Delta-to-Delta incremental pipelines

```mermaid
flowchart LR
    L["Landing files / Kafka"] -->|"Auto Loader or Kafka source, append"| B["Bronze Delta"]
    B -->|"readStream, parse, dedupe, append"| S["Silver Delta"]
    S -->|"foreachBatch MERGE"| G["Gold Delta"]
    B -.- CB["checkpoint: bronze"]
    S -.- CS["checkpoint: silver"]
    G -.- CG["checkpoint: gold"]
```

Latency is bounded by the trigger plus commit overhead of each hop, so three hops with 1-minute triggers give roughly a few minutes end to end. Checkpoint each hop separately: each query then fails, restarts and is reset independently, and a Silver bug can be fixed by resetting only Silver's checkpoint and replaying from Bronze.

Design rules that keep the chain streamable:

- Keep Bronze and Silver **append-only** where possible, so the next hop can read them as a plain Delta stream. Once a hop performs MERGE, downstream streams must read it with `readChangeFeed` or `skipChangeCommits`.
- Materialise non-deterministic values (`ingest_ts`, generated ids) once, at Bronze. Later hops read the stored values, so replays are deterministic.
- Size Bronze retention (`VACUUM`, `delta.deletedFileRetentionDuration`, `delta.logRetentionDuration`) to cover the longest time you might need to replay a downstream hop.
- Orchestrate continuous hops as separate tasks of one job, or use `availableNow` hops chained in a scheduled job when minutes of latency are acceptable (see [Module 09](09-workflows-and-jobs.md)). Lakeflow Declarative Pipelines (formerly Delta Live Tables) automate much of this pattern.

---

## 14. foreachBatch

```python
def upsert_to_silver(batch_df, batch_id):
    batch_df.sparkSession.conf.set("spark.databricks.delta.schema.autoMerge.enabled", "true")
    batch_df.createOrReplaceTempView("updates")
    batch_df.sparkSession.sql("""
        MERGE INTO main.silver.customers t
        USING (SELECT * FROM (
                 SELECT *, row_number() OVER (PARTITION BY id ORDER BY updated_at DESC) rn
                 FROM updates) WHERE rn = 1) s
        ON t.id = s.id
        WHEN MATCHED AND s.updated_at > t.updated_at THEN UPDATE SET *
        WHEN NOT MATCHED THEN INSERT *
    """)

(spark.readStream.table("main.bronze.customers_cdc")
   .writeStream
   .foreachBatch(upsert_to_silver)
   .option("checkpointLocation", "/chk/silver_customers")
   .trigger(availableNow=True)
   .start().awaitTermination())
```

Why use it:

- Upserts/MERGE (the streaming Delta sink only appends).
- **Multiple sinks** from one read (write to Delta and to Kafka) in one query.
- Sinks without a streaming writer (JDBC, Cosmos, Elasticsearch, REST APIs).
- Batch-only operations on the micro-batch DataFrame (e.g. `join` with non-supported shapes, window functions across the batch, `limit`).
- It enables batch-level reuse: `batch_df.persist()` then multiple writes then `unpersist()`.

Semantics:

- The function is called once per micro-batch with the batch DataFrame (non-streaming) and `batch_id`. Guarantee is **at-least-once** by default: on failure after partial side effects, the same `batch_id` is re-run with the same data.
- **Making it idempotent**: (1) deterministic MERGE keyed on business key (naturally idempotent); (2) for multi-table writes use Delta `txnAppId` / `txnVersion` writer options:

```python
def write_idempotent(batch_df, batch_id):
    (batch_df.write.format("delta")
        .option("txnAppId", "orders_stream_v1")
        .option("txnVersion", batch_id)          # Delta skips if this (app, version) was already committed
        .mode("append").saveAsTable("main.silver.orders"))
```

  (3) For external stores, store `batch_id` with the write and ignore re-deliveries.
- `txnVersion` must be monotonically increasing per `txnAppId`; do **not** reuse the same `txnAppId` across checkpoint resets (batch ids restart from 0 and writes get silently skipped). Include a version/epoch string in the app id.
- Do not rely on `batch_id` being unique across a **new checkpoint**.
- Performance: the batch DataFrame is recomputed for each action. Persist when writing to several sinks: `batch_df.persist(); ...; batch_df.unpersist()`.
- Python: the function runs on the driver, executes Spark actions; PySpark uses a Py4J callback server, which is slightly different from Scala; in Spark Connect (4.x, shared clusters) `foreachBatch` is supported with the function serialised to the server.
- `foreachBatch` is not supported in continuous mode; it can emit no output metrics to the progress `sink.numOutputRows` (shows -1/`None`).

Gotchas:

- Setting Spark conf inside the function mutates the *session* conf: use scoped settings carefully.
- MERGE inside `foreachBatch` must dedupe the source (one source row per key) or Delta raises "multiple source rows matched".
- A long MERGE per batch with default trigger can starve; use larger triggers.
- For CDC, order within a batch: take the latest change per key by sequence column; also guard with `t.updated_at < s.updated_at` for out-of-order delivery across batches.

---

## Worked examples

### Example 1: Kafka to Silver with dedupe

Goal: ingest order events from Kafka, parse, drop duplicates (producers retry), write to a Silver Delta table, handle bursts.

```python
from pyspark.sql import functions as F

schema = "order_id STRING, customer_id STRING, amount DECIMAL(18,2), event_time TIMESTAMP"

spark.conf.set("spark.sql.shuffle.partitions", 64)   # fixed for the life of the checkpoint (state!)
spark.conf.set("spark.sql.streaming.stateStore.providerClass",
               "org.apache.spark.sql.execution.streaming.state.RocksDBStateStoreProvider")

bronze = (spark.readStream.format("kafka")
    .option("kafka.bootstrap.servers", BOOTSTRAP)
    .option("subscribe", "orders")
    .option("startingOffsets", "earliest")
    .option("maxOffsetsPerTrigger", 2_000_000)
    .option("failOnDataLoss", "true")
    .load())

parsed = (bronze
    .select(F.from_json(F.col("value").cast("string"), schema).alias("o"),
            F.col("timestamp").alias("kafka_ts"), "partition", "offset")
    .select("o.*", "kafka_ts", "partition", "offset"))

silver = (parsed
    .withWatermark("event_time", "30 minutes")
    .dropDuplicatesWithinWatermark(["order_id"]))        # Spark 3.5+

q = (silver.writeStream
    .queryName("orders_silver")
    .option("checkpointLocation", "/Volumes/main/chk/orders_silver")
    .trigger(processingTime="30 seconds")
    .toTable("main.silver.orders"))
```

Under the hood:

1. Each trigger: Kafka source computes latest offsets, caps at 2M total rows, writes `offsets/N`.
2. Rows are shuffled by `order_id` into 64 state partitions; the `StreamingDeduplicateWithinWatermark` operator looks up each key in RocksDB, keeps first-seen rows and records an expiry from the row's event time plus delay.
3. After the batch, the watermark advances to `max(event_time) - 30m`; keys whose recorded event time is below the watermark are evicted on the next batch.
4. The Delta sink commits with `txn(appId, batchId)`. A crash replay is deduplicated by the sink; duplicates arriving after the 30 minutes window pass through (accepted trade-off, document it).
5. Observability: add a listener alerting when `numRowsDroppedByWatermark > 0`, when `maxOffsetsBehindLatest` grows for 10 minutes, and when `numRowsTotal` of state exceeds a budget.

### Example 2: Sessionization with event-time timeouts

Goal: emit one row per user session (30 minutes inactivity gap) with event time based timeout, so replays are deterministic.

```python
import pandas as pd
from pyspark.sql.streaming.state import GroupStateTimeout
from pyspark.sql import functions as F

GAP_MS = 30 * 60 * 1000

def sessionize(key, pdfs, state):
    (user,) = key
    if state.hasTimedOut:
        start, end, n = state.get
        state.remove()
        yield pd.DataFrame({"user": [user], "session_start": [start],
                            "session_end": [end], "events": [n]})
        return
    start, end, n = state.get if state.exists else (None, None, 0)
    for pdf in pdfs:
        ts = pdf["event_ms"]
        start = int(ts.min()) if start is None else min(start, int(ts.min()))
        end = int(ts.max()) if end is None else max(end, int(ts.max()))
        n += len(pdf)
    state.update((start, end, n))
    state.setTimeoutTimestamp(end + GAP_MS)               # event-time timeout (ms)
    yield from ()                                           # no output yet; still a generator

events = (spark.readStream.table("main.silver.clicks")
          .withColumn("event_ms", (F.col("event_time").cast("double") * 1000).cast("long"))
          .withWatermark("event_time", "10 minutes"))

sessions = (events.groupBy("user").applyInPandasWithState(
    sessionize,
    outputStructType="user string, session_start long, session_end long, events long",
    stateStructType="start long, end long, n long",
    outputMode="append",
    timeoutConf=GroupStateTimeout.EventTimeTimeout))

(sessions.writeStream.option("checkpointLocation", "/chk/sessions")
         .toTable("main.gold.sessions"))
```

Notes: the function must be a generator of pandas DataFrames; `yield from ()` keeps it a generator when nothing is emitted. One known simplification: if a user's next event arrives before the timeout has fired (for example because the watermark is held back by another partition), it is merged into the same session even if the gap exceeded 30 minutes; a strict implementation keeps the sorted event list or checks `event_ms - end > GAP_MS` and closes the old session itself. The timeout fires once the watermark passes `end + 30 min`; with the watermark delay of 10 minutes, a session is emitted when event time reaches about `end + 40 min`. Because the timeout is event-time based, a replay yields identical sessions. In Spark 4.x prefer `transformWithStateInPandas` with `ValueState` and a timer.

### Example 3: Upserted windowed aggregates

Goal: maintain `gold.revenue_5m(window_start, region, revenue)` with early results and correct handling of late rows.

```python
agg = (spark.readStream.table("main.silver.orders")
       .withWatermark("event_time", "20 minutes")
       .groupBy(F.window("event_time", "5 minutes").alias("w"), "region")
       .agg(F.sum("amount").alias("revenue"))
       .select(F.col("w.start").alias("window_start"), "region", "revenue"))

def merge_batch(df, batch_id):
    df.createOrReplaceTempView("u")
    df.sparkSession.sql("""
        MERGE INTO main.gold.revenue_5m t
        USING u s
        ON t.window_start = s.window_start AND t.region = s.region
        WHEN MATCHED THEN UPDATE SET t.revenue = s.revenue      -- overwrite, update mode emits totals
        WHEN NOT MATCHED THEN INSERT *
    """)

(agg.writeStream
    .outputMode("update")
    .foreachBatch(merge_batch)
    .option("checkpointLocation", "/chk/revenue_5m")
    .trigger(processingTime="1 minute")
    .start())
```

Under the hood: update mode emits the full current total for any (window, region) touched in the batch. Late rows within 20 minutes re-emit the corrected total; rows older than the watermark are dropped before aggregation (counted in `numRowsDroppedByWatermark`), so Gold never changes after a window finalises. Idempotency: replay of a batch re-sends the same totals; the overwrite semantic makes it safe. Compare with computing a SUM in the MERGE (`t.revenue + s.revenue`): incorrect (see Q18).

---

## Cheat sheet

| Area | Item | Default / note |
|---|---|---|
| Trigger | `processingTime`, `availableNow`, `continuous`, `once` (deprecated) | default = back-to-back micro-batches |
| Rate limit (Kafka) | `maxOffsetsPerTrigger`, `minOffsetsPerTrigger`, `maxTriggerDelay` | unlimited / unset / 15m |
| Rate limit (files) | `maxFilesPerTrigger`, `maxBytesPerTrigger` | files: 1000 (Delta, Auto Loader), unlimited for plain file source |
| Delta source | `startingVersion`, `skipChangeCommits`, `ignoreDeletes`, `readChangeFeed`, `schemaTrackingLocation` | |
| Kafka | `subscribe/subscribePattern/assign`, `startingOffsets`, `failOnDataLoss`, `minPartitions`, `includeHeaders` | failOnDataLoss=true |
| Checkpoint | `checkpointLocation` or `spark.sql.streaming.checkpointLocation` | one per query |
| State provider | `spark.sql.streaming.stateStore.providerClass` | HDFSBackedStateStoreProvider |
| State partitions | `spark.sql.shuffle.partitions` | 200; frozen at first run for stateful queries |
| Retention | `spark.sql.streaming.minBatchesToRetain` | 100 |
| No-data batches | `spark.sql.streaming.noDataMicroBatches.enabled` | true |
| Multiple watermarks | `spark.sql.streaming.multipleWatermarkPolicy` | min |
| Schema inference | `spark.sql.streaming.schemaInference` | false |
| Metrics | `spark.sql.streaming.metricsEnabled` | false |
| Watermark | `df.withWatermark(col, "10 minutes")` | before the stateful op |
| Dedupe | `dropDuplicates`, `dropDuplicatesWithinWatermark` (3.5+) | |
| Arbitrary state | `flatMapGroupsWithState`, `applyInPandasWithState` (3.4+), `transformWithState` (4.0) | |
| Idempotent foreachBatch | `txnAppId` + `txnVersion` writer options | |
| Query API | `start`, `stop`, `awaitTermination`, `lastProgress`, `recentProgress`, `status`, `explain`, `processAllAvailable` | |
| Listener | `StreamingQueryListener` (Python 3.4+) | onQueryIdle in 3.5 |
| Auto Loader | `cloudFiles.format`, `schemaLocation`, `schemaEvolutionMode`, `useNotifications`, `schemaHints` | |

Delivery summary: Kafka source + Delta sink = exactly-once; Kafka source + Kafka sink = at-least-once; File source + file sink = exactly-once; foreachBatch = as good as your idempotency; Continuous = at-least-once.

---

## Quiz

1. A streaming query aggregates `groupBy(window(event_time, "10 minutes"))` with a 15-minute watermark and append mode. When is the window `[10:00, 10:10)` first emitted?
   - A. When the first row for it arrives
   - B. When the watermark exceeds 10:10, i.e. max event time seen exceeds 10:25
   - C. At 10:10 wall-clock time
   - D. At the end of every micro-batch

2. Which trigger processes a large backlog in several micro-batches then stops?
   - A. `once=True`  B. `availableNow=True`  C. `processingTime="0 seconds"`  D. `continuous="1 second"`

3. Which sink provides exactly-once for micro-batch queries without extra code?
   - A. Kafka  B. Console  C. Delta  D. Socket

4. You restart a stateful query with a different `spark.sql.shuffle.partitions`. What happens?
   - A. State is automatically re-sharded
   - B. The stored partition count is used (or the query fails); no re-sharding
   - C. State is dropped silently
   - D. Only the sink partitioning changes

5. Which stream-stream join type does not work in streaming?
   - A. Inner  B. Left outer  C. Left anti  D. Full outer (3.1+)

6. In Kafka source, where does Spark keep its authoritative progress?
   - A. Kafka `__consumer_offsets`  B. Zookeeper  C. The checkpoint `offsets/` log  D. The driver memory

7. A Delta source stream fails after an upstream MERGE. Which option ignores such commits?
   - A. `ignoreDeletes`  B. `skipChangeCommits`  C. `failOnDataLoss=false`  D. `mergeSchema`

8. What does `numRowsDroppedByWatermark > 0` indicate?
   - A. State was cleaned  B. Late rows beyond the watermark were discarded  C. Sink dropped rows  D. Kafka retention dropped data

9. Which statement about `foreachBatch` is true?
   - A. It is exactly-once by default  B. It is at-least-once; make the body idempotent  C. It works in continuous mode  D. It receives a streaming DataFrame

10. Which operation is allowed in a stream-static join?
   - A. Full outer  B. Static left outer stream  C. Stream left outer static  D. Static-side stateful aggregation required

<details markdown="1">
<summary>Answers</summary>

1. B. The window closes when watermark (max event time minus 15 min) passes the window end 10:10.
2. B. `availableNow` splits the backlog respecting rate limits; `once` uses a single batch.
3. C. Delta uses `txn` app/version records for idempotency; Kafka is at-least-once.
4. B. State partition count is fixed in the checkpoint; change requires a new checkpoint.
5. C. Left anti stream-stream is not supported in streaming (batch only).
6. C. Spark stores offsets in the checkpoint WAL, not in Kafka consumer groups.
7. B. `skipChangeCommits` skips commits that update/delete/merge existing data.
8. B. Late rows older than the watermark were discarded before aggregation or join.
9. B. Replays re-run the same batch id; idempotency is the user's job.
10. C. Stream left outer static is supported; full outer and static-preserved joins are not.

</details>

---

## Scenario-based problems

### Scenario 1: Windows missing over the weekend

A retail pipeline reads store events from Kafka (3,000 events/s weekdays, near zero on weekends overnight) and writes 15-minute windowed counts in append mode with a 1-hour watermark to Delta. On Monday, Friday evening's last windows are still missing. Dashboards complain. What is happening, and what do you change?

<details markdown="1">
<summary>Solution</summary>

The watermark is derived from max event time seen. After Friday night traffic ends, max event time stops advancing, so the watermark stalls at (last event time - 1h). Windows ending after that point stay open in append mode until new data arrives Monday.

Fixes, in order of preference:

1. If latency matters, emit **update mode** via `foreachBatch` MERGE (overwrite totals) so partial windows are visible while open.
2. Inject heartbeat events (one per store per minute, a synthetic `event_type='heartbeat'` filtered out of the counts after the watermark is computed) to keep event time moving.
3. Reduce the delay if observed lateness (p99) is below 1 hour; measure with `max(kafka_ts - event_time)`.
4. For batch-like consumers, run `availableNow` on a schedule; the final no-data batch flushes windows at end of input only if the watermark advances, so this alone does not help unless data moves it.

```python
late_p99 = (spark.read.table("main.bronze.events")
            .select(F.expr("percentile_approx(unix_timestamp(ingest_ts) - unix_timestamp(event_time), 0.99)"))
            .first()[0])
```
</details>

### Scenario 2: Duplicates after a Kafka outage

A stream reads Kafka and writes with `foreachBatch` doing an `append` into a Delta Silver table (no MERGE). After a 20-minute broker outage and automatic job retry, Silver contains duplicates of ~1.2M rows. The job runs Databricks Workflows with retries=3. Why, and how do you fix it without changing the sink semantics for downstream readers?

<details markdown="1">
<summary>Solution</summary>

`foreachBatch` is at-least-once. The batch was partially written (the function wrote several outputs, or a task failure happened after the Delta commit but before the Spark `commits/N` file was written), then retried with the same `batch_id`. Plain `append` has no idempotency.

Fix with Delta idempotent writes:

```python
APP = "orders_silver_v1"        # include a version to change when the checkpoint is reset

def write_batch(df, batch_id):
    (df.write.format("delta")
       .option("txnAppId", APP)
       .option("txnVersion", batch_id)
       .mode("append")
       .saveAsTable("main.silver.orders"))

(stream.writeStream.foreachBatch(write_batch)
   .option("checkpointLocation", chk).start())
```

Alternative: drop `foreachBatch` and use the native Delta sink (`toTable`), which is idempotent itself, or use MERGE on a business key. Clean up existing duplicates once with a `MERGE ... WHEN MATCHED` dedupe or `CREATE OR REPLACE TABLE ... SELECT DISTINCT` using `row_number()` on the key. Caveat: when resetting the checkpoint bump `APP` (batch ids restart at 0 and would be skipped otherwise).
</details>

### Scenario 3: Click attribution join

Impressions (20k/s) and clicks (800/s) arrive on separate Kafka topics, with clicks arriving up to 30 minutes after the impression and watermarks needing to stay bounded. Produce, per impression, a row with the click (if any within 30 minutes), written to Delta in append mode. Starter code:

```python
imp = spark.readStream.table("main.bronze.impressions")   # imp_id, ad_id, imp_time
clk = spark.readStream.table("main.bronze.clicks")        # click_id, ad_id, click_time

# TODO: add watermarks, join condition with time range, outer join type
joined = None

# TODO: write to main.silver.attributed with a checkpoint, append mode
```

<details markdown="1">
<summary>Solution</summary>

```python
from pyspark.sql import functions as F

imp = (spark.readStream.table("main.bronze.impressions")
       .select("imp_id", F.col("ad_id").alias("imp_ad"), "imp_time")
       .withWatermark("imp_time", "10 minutes"))

clk = (spark.readStream.table("main.bronze.clicks")
       .select("click_id", F.col("ad_id").alias("clk_ad"), "click_time")
       .withWatermark("click_time", "10 minutes"))

joined = imp.join(
    clk,
    F.expr("""
        imp_ad = clk_ad
        AND click_time >= imp_time
        AND click_time <= imp_time + interval 30 minutes
    """),
    "leftOuter")

(joined.writeStream
   .outputMode("append")
   .option("checkpointLocation", "/Volumes/main/chk/attributed")
   .toTable("main.silver.attributed"))
```

Reasoning: left outer requires watermarks on both sides plus the time-range condition so Spark can compute when an impression is guaranteed to have no click. Matches are emitted immediately; unmatched impressions appear after roughly `imp_time + 30m` and the right watermark passing it (about 40 minutes of event time here). State per side is bounded by those windows: with 20k impressions/s and 30-40 minutes retention, that is on the order of 40-50M buffered impression rows, so use RocksDB and a generous `shuffle.partitions` (e.g. 200+) fixed up front. Joining on `ad_id` alone would match any click on that ad within the window (many impressions per ad); use a finer key (`user_id`, `imp_id` carried into the click event) in production to avoid one-to-many fan-out. Output is NOT unique per impression if one impression matches multiple clicks; dedupe downstream if needed.
</details>

### Scenario 4: Idempotent CDC upsert

A Bronze Delta table `main.bronze.customer_cdc(id, name, email, op, seq, ts)` receives Debezium-style events (`op` in `c,u,d`). `seq` is a monotonic per-key sequence but events can arrive out of order across batches and duplicates are possible. Build a stream that maintains `main.silver.customers` as the latest state, handles deletes, and survives replays. Starter:

```python
def upsert(batch_df, batch_id):
    # TODO
    pass

(spark.readStream.table("main.bronze.customer_cdc")
   .writeStream.foreachBatch(upsert)
   .option("checkpointLocation", "/chk/customers")
   .trigger(availableNow=True).start())
```

<details markdown="1">
<summary>Solution</summary>

```python
from pyspark.sql import functions as F, Window
from delta.tables import DeltaTable

def upsert(batch_df, batch_id):
    w = Window.partitionBy("id").orderBy(F.col("seq").desc())
    latest = (batch_df.withColumn("rn", F.row_number().over(w))
                      .filter("rn = 1").drop("rn"))

    target = DeltaTable.forName(batch_df.sparkSession, "main.silver.customers")
    (target.alias("t")
       .merge(latest.alias("s"), "t.id = s.id")
       .whenMatchedDelete(condition="s.op = 'd' AND s.seq > t.seq")
       .whenMatchedUpdate(condition="s.op <> 'd' AND s.seq > t.seq",
                          set={"name": "s.name", "email": "s.email", "seq": "s.seq", "ts": "s.ts"})
       .whenNotMatchedInsert(condition="s.op <> 'd'",
                             values={"id": "s.id", "name": "s.name", "email": "s.email",
                                     "seq": "s.seq", "ts": "s.ts"})
       .execute())

(spark.readStream.table("main.bronze.customer_cdc")
   .writeStream.foreachBatch(upsert)
   .option("checkpointLocation", "/chk/customers")
   .trigger(availableNow=True).start().awaitTermination())
```

Reasoning: (1) in-batch dedupe is needed because MERGE fails when several source rows match one target row; (2) `s.seq > t.seq` makes the merge idempotent and order-safe across batches: replays and stale events are no-ops; (3) deletes physically delete; if a late older insert for a deleted key could arrive, it would resurrect the row, so for strict correctness keep a tombstone (soft-delete column) with the seq instead of deleting, and purge with a retention job; (4) at-least-once replay of the same `batch_id` is safe because the MERGE is idempotent; (5) enable deletion vectors and cluster by `id` (liquid clustering) so updates touch few files.
</details>

### Scenario 5: State explosion

A stream computing distinct users per 1-hour window over 400M events/day (60M distinct users) uses `groupBy(window("ts","1 hour"), "user_id").count()` with a 24-hour watermark; executors (16 GB heap) crash with OOM every few days; batches slow down. Propose a redesign.

<details markdown="1">
<summary>Solution</summary>

Diagnosis: with a 24-hour watermark every (hour, user) group is retained 24 hours past window end; at up to 60M users per hour across 24+ hours, state reaches billions of rows in the HDFS-backed heap store. The watermark is far larger than needed (is true lateness 24h?).

Redesign:

1. Measure real lateness (`max(ingest_ts - event_time)` percentiles) and cut the watermark to the p99.9 (often 5-15 minutes). State shrinks by an order of magnitude.
2. Move to RocksDB with changelog checkpointing.
3. Avoid exact distinct per hour in streaming state: compute `approx_count_distinct` / HLL sketches (`hll_sketch_agg`, Spark 3.5+/Databricks) per (hour) with a small state, or land minute-level `(hour, user_id)` dedup rows in Delta and compute distinct counts in batch/SQL on a schedule.
4. Fix `shuffle.partitions` up front (e.g. 400) for even sharding; check key skew via state metrics per partition.
5. Use `update` mode with `foreachBatch` MERGE for freshness, append mode only if needed.
6. Set executor memory overhead / off-heap for RocksDB block cache and bound it (`boundedMemoryUsage`).

```python
agg = (events.withWatermark("ts", "15 minutes")
       .groupBy(F.window("ts", "1 hour"))
       .agg(F.approx_count_distinct("user_id", 0.01).alias("uniq_users")))
```
</details>

### Scenario 6: Backlog catch-up after outage

A Kafka-reading query with default settings was down for 6 hours; topic has 40 partitions, 2.4B backlog messages. On restart the first batch runs for 2 hours, then the driver or executors fail with OOM/timeouts and the query keeps restarting from the same offsets. How do you recover?

<details markdown="1">
<summary>Solution</summary>

Default `maxOffsetsPerTrigger` is unlimited, so the first batch tries to read the whole backlog and, because offsets are written before processing, every restart retries the same enormous batch. Recovery: restart with the same checkpoint but add `maxOffsetsPerTrigger` (changing rate limits is allowed). However, the **already planned batch N is replayed with its original offset range** (from `offsets/N`), regardless of the new limit. If that batch is the problem, you must either allocate more resources to get through it once, or (consciously, accepting reprocessing/loss decisions) delete the uncommitted `offsets/N` entry so the planner recomputes a bounded batch; this is safe only if `commits/N` does not exist and the sink did not commit that batch (for Delta check `DESCRIBE HISTORY` for the `epochId`/txn version). Document it as an incident action. Then keep `maxOffsetsPerTrigger` sized so that a batch completes in well under the trigger interval (e.g. 200M-ish rows is far too large; start from throughput measurements: `processedRowsPerSecond * target_batch_seconds`), temporarily scale the cluster, and use `availableNow` for catch-up runs. Prevention: always set rate limits.
</details>

---

## Review questions

Mix of concept checks and interview-style questions. Try to answer each before reading the answer; the scenarios above are good follow-up practice.

**1. Why does a streaming aggregation in append mode without a watermark fail, and what does the error really mean?**

Append mode promises that an emitted row is final. For `groupBy(window(...))` or any aggregation, the engine can only know a group is final if it knows no more input for that group can arrive; that knowledge is the watermark. Without it you get `AnalysisException: Append output mode not supported when there are streaming aggregations on streaming DataFrames/DataSets without watermark`. Fixes: add `withWatermark` on the grouping event-time column, or use update/complete mode (and accept unbounded state for non-windowed keys).

**2. Explain exactly how the watermark advances and why a window may not appear when traffic stops.**

Watermark for batch N+1 = max event time observed through batch N minus the delay. It is computed from data, not wall-clock. If the source goes quiet, max event time stops moving, so the watermark stalls and windows ending after it are never finalised in append mode. Spark runs one extra "no-data" batch when the previous batch advanced the watermark (so state is flushed after the last data batch), but it cannot invent progress with no new timestamps. Mitigations: a heartbeat/sentinel event stream per partition, a lower delay, `update` mode for dashboards, or `availableNow` jobs where end-of-input triggers the final flush.

**3. A stateful query was running fine with 200 shuffle partitions. You change `spark.sql.shuffle.partitions` to 800 and restart from the same checkpoint. What happens?**

State is partitioned by key hash with the partition count recorded in the checkpoint metadata of each state operator. The restarted query uses the stored count for state operators regardless of the new conf (or fails with a state-store partition mismatch depending on version/operator); it does not re-shard. You can neither increase parallelism of the state operator nor reduce it. To change it you must start a new checkpoint and rebuild state (reprocess from retained source data), or, in Spark 4, use the state data source to rewrite state offline (advanced, version-specific). Lesson: size `shuffle.partitions` for the state's *lifetime* (a multiple of your max expected executor cores), before the first run.

**4. What is the difference between `trigger(once=True)` and `trigger(availableNow=True)`?**

Both process everything available and stop. `once` does it in one micro-batch and ignores source rate limits, so a large backlog is a single huge batch (memory/skew risk, no incremental commit progress). `availableNow` honours `maxFilesPerTrigger`/`maxOffsetsPerTrigger`/`maxBytesPerTrigger`, splitting the backlog into several micro-batches committed sequentially, and fixes the end target at start. `once` is deprecated in favour of `availableNow`.

**5. Your Delta-to-Delta stream fails after an upstream team runs `MERGE` on the source table. Explain and fix.**

The Delta source treats files added by a commit as new rows. A MERGE/UPDATE/DELETE commit rewrites existing files (`dataChange=true`), so the same logical rows would be re-emitted. Delta fails fast with "Detected a data update (for example ...) in the source table at version N. This is currently not supported". Options: (1) `skipChangeCommits=true` if downstream only cares about appends; (2) consume the Change Data Feed (`readChangeFeed=true`) and apply `_change_type` semantics downstream (correct for upserts/deletes); (3) `ignoreChanges` (legacy; yields duplicates of unchanged rows in rewritten files, so downstream must be idempotent). After changing options you can resume from the same checkpoint; the failed commit may need to be skipped consciously (`skipChangeCommits` will skip it).

**6. Is Structured Streaming exactly-once with a Kafka sink?**

No: end-to-end it is at-least-once. The engine replays failed batches or retries tasks and the Kafka sink is not transactional/idempotent across task retries or restarts. `enable.idempotence` only protects within a single producer session. Use idempotent downstream consumers (dedupe by key), or write exactly-once to Delta and publish from there, or do transactional produce in `foreachBatch` with deterministic ids.

**7. How do you make a `foreachBatch` MERGE robust against out-of-order and duplicate CDC records?**

(1) Deduplicate inside the batch using `row_number() over (partition by key order by seq desc)` keeping rank 1 (otherwise "multiple source rows matched" when there are updates, or non-deterministic winners). (2) Guard the update with `WHEN MATCHED AND s.seq > t.seq` so stale replays from earlier batches cannot overwrite newer rows. (3) Handle deletes via `WHEN MATCHED AND s.op = 'D' THEN DELETE` and keep tombstones if late rows can resurrect keys. (4) The MERGE is naturally idempotent for the same batch, so at-least-once replay is safe. Cost: file rewriting, so enable deletion vectors, and add a clustering/partition predicate on the ON clause for pruning.

**8. Why does a stream-stream left outer join emit NULL-padded rows late?**

The engine cannot emit "no match" until it is certain no matching right row can still arrive. That certainty comes from the watermark on the right side plus the time-range join condition: when `watermark(right) > left_time + upperBound`, the unmatched left row is emitted with NULLs and its state is evicted. So latency of unmatched rows = time-range upper bound + right watermark delay (+ batch lag). Matched rows are emitted immediately.

**9. You see micro-batch durations growing steadily over weeks for a deduplicating stream, and executor GC time is rising. Diagnose.**

Check `stateOperators[].numRowsTotal` and `memoryUsedBytes` in progress. Steady growth means unbounded state: probably `dropDuplicates(["id"])` without a watermark, or a watermark on the wrong column, or a delay too long. The default HDFS-backed provider keeps all state in heap, so GC time rises. Fixes: add `withWatermark("event_time", "X")` and include the event time column in dedupe keys (or use `dropDuplicatesWithinWatermark` on 3.5+), size X to the true duplicate window, switch to RocksDB, and verify `numRowsDroppedByWatermark` is acceptable. State cleanup is bounded by the watermark, so verify the watermark advances (check `eventTime.watermark` in progress).

**10. What does `startingOffsets` do when the query already has a checkpoint?**

Nothing; it applies only at the very first start. After that, the last offsets in `offsets/N` define where to continue. To reprocess, delete the checkpoint (new query) or create a new checkpoint location, then set `startingOffsets="earliest"` (or by timestamp). Likewise for Delta, `startingVersion` is ignored once a checkpoint exists.

**11. Spark reports "Partition orders-3's offset was changed from 9500 to 100, some data may have been missed" (`failOnDataLoss`). What happened and how do you respond?**

The expected next offset (9500) is greater than the earliest available offset or the log end: causes are topic deletion/recreation, retention/compaction removing offsets while the query was stopped, unclean leader election truncating the log, or a different cluster. With `failOnDataLoss=true` the query refuses to proceed so you can decide. Response: confirm the cause (broker logs, topic describe), quantify the gap; if acceptable, restart with `failOnDataLoss=false` temporarily (or new checkpoint with a defined `startingOffsets`), then restore `true`. Prevent: retention > worst-case downtime, alerts on lag, `minPartitions`, and not recreating topics.

**12. How do stream-static joins pick up changes to the static side?**

The static DataFrame's plan is re-executed for each micro-batch. For Delta, each execution resolves the latest table snapshot, so updates become visible in the next batch. If the static side is a Parquet directory it lists files per batch (could also be metadata-cached via the catalog); if you `.cache()` it you freeze it; broadcasting is rebuilt per batch. No retroactive correction for past rows.

**13. When would you choose RocksDB state store over the default and what are the caveats?**

Choose it when state is large (millions to billions of keys per partition), you see long GC pauses or `memoryUsedBytes` approaching heap, or you have many stateful queries per cluster. State lives in off-heap RocksDB with local-disk spill and checkpoint upload (changelog checkpointing reduces upload cost). Caveats: it must be selected before the first run (providers are not interchangeable for an existing checkpoint, although recent versions document migration paths for some cases), native memory must be budgeted (`spark.sql.streaming.stateStore.rocksdb.boundedMemoryUsage`, Spark 3.x+; and block cache sizing), per-op serialisation cost for small states, and local disk must be fast (NVMe instance types). Monitor RocksDB custom metrics in `stateOperators[].customMetrics`.

**14. A job writes streaming output with the file sink to S3, and a downstream Athena query returns duplicate rows after a failure. Why?**

A failed batch's files remain in the directory but are not listed in `_spark_metadata`. Spark readers honour the metadata log, so they ignore them; Athena lists the directory and reads everything, including orphaned and duplicate files from re-run batches. Fix: use Delta as the sink (readers resolve files via transaction log), or avoid non-Spark readers on a file-sink directory.

**15. Explain what happens, step by step, when the driver crashes between writing `offsets/42` and finishing the Delta write for batch 42.**

On restart the query reads `offsets/42` (end offsets) but no `commits/42`. It restores state to version 41, re-reads the *same* offset range (Kafka offsets or Delta version/index) and re-executes batch 42. If the Delta commit for batch 42 had actually succeeded before the crash, the Delta writer sees `txn(appId=queryId, version=42)` already recorded and skips the duplicate; otherwise it commits. Then `commits/42` is written and state version 42 committed. Exactly-once holds provided the batch is deterministic.

**16. Why can `current_timestamp()` or `rand()` in a streaming transformation break exactly-once, and what do you do?**

Replay re-executes the plan, producing different values than the first (possibly partially committed) attempt. For idempotent sinks keyed on content this means duplicates or divergent rows. Fix: derive values from the data (Kafka `timestamp`, event time), or set them once at an earlier idempotent layer (Bronze `ingest_ts` is materialised by the first write; subsequent layers read the stored value). `_metadata.file_modification_time` and Kafka `timestamp` are deterministic.

**17. How do you scale a Kafka-reading query that has 12 partitions on a cluster with 96 cores?**

Parallelism of the scan is bounded by Kafka partitions (12 tasks). Options: `minPartitions=96` to split offset ranges (more consumers reading the same partition concurrently at different offset ranges, safe for append-style processing), repartition after the read (`repartition(96)`, adding a shuffle) before expensive work, or increase topic partitions (cannot reduce later; changes key-to-partition mapping). For stateful queries, state parallelism comes from `shuffle.partitions`, independent of Kafka partitions.

**18. Debug: a windowed aggregation in update mode writes each window several times via `foreachBatch` into a MERGE target, and totals are double-counted. What is wrong?**

In update mode a window's *full current aggregate* is emitted each time it changes, not deltas. If the MERGE does `UPDATE SET total = t.total + s.total` it double-counts. Correct: `UPDATE SET total = s.total` (overwrite with the latest aggregate), keyed on `(window.start, key)`. If you need increments instead, compute them from raw events (append-only) not from update-mode aggregates.

**19. Why does writing an update-mode aggregation straight to a Delta table fail, and what is the idiomatic fix?**

The Delta streaming sink supports only append and complete output modes, because a plain append cannot express "replace the previous value of this group". Update mode needs upsert semantics, so the query is rejected at start. The fix is `foreachBatch` with a MERGE keyed on the grouping columns (window start plus keys) that overwrites the aggregate. That MERGE is naturally idempotent for a replayed batch because it sets values rather than adding to them.

**20. A producer with a misconfigured clock emits events stamped one day in the future. What happens to a watermarked aggregation, and how do you protect against it?**

The watermark is max event time minus the delay, so a single future-dated row moves the watermark roughly a day ahead. From the next batch on, every correctly timestamped row looks older than the watermark and is dropped, and open windows are finalised early. Because the watermark never moves backwards, restarting does not help; you need a new checkpoint to recover. Protect by filtering or clamping implausible timestamps (for example `event_time > current_timestamp() + interval 5 minutes` routed to a quarantine table) before `withWatermark`, and alert on a sudden jump of `eventTime.watermark` in progress reports.

**21. When would you replace a 24x7 streaming job with `availableNow` runs on a schedule, and what do you lose?**

When the consumers tolerate minutes of latency, the input is bursty or low volume, or the cluster would be idle most of the time. A scheduled job cluster that starts, drains the backlog in rate-limited micro-batches and stops is usually much cheaper than an always-on cluster, and it keeps the same checkpoint, so you can switch back and forth. You lose low latency, pay cluster start-up time on every run, and stateful queries only flush windows when event time advances, so the last windows of a run wait for the next run's data.

---

## References

- Structured Streaming Programming Guide: https://spark.apache.org/docs/latest/structured-streaming-programming-guide.html
- Structured Streaming + Kafka Integration Guide: https://spark.apache.org/docs/latest/structured-streaming-kafka-integration.html
- Spark configuration reference: https://spark.apache.org/docs/latest/configuration.html
- Spark SQL configuration reference: https://spark.apache.org/docs/latest/configuration.html#spark-sql
- Databricks Structured Streaming docs: https://docs.databricks.com/en/structured-streaming/index.html
- Databricks Auto Loader: https://docs.databricks.com/en/ingestion/auto-loader/index.html
- Delta Lake documentation (streaming): https://docs.delta.io/latest/delta-streaming.html
- Delta Lake documentation home: https://docs.delta.io/latest/index.html
- Armbrust et al., "Structured Streaming: A Declarative API for Real-Time Applications in Apache Spark", SIGMOD 2018.
- Armbrust et al., "Delta Lake: High-Performance ACID Table Storage over Cloud Object Stores", PVLDB 2020.
- Zaharia et al., "Discretized Streams: Fault-Tolerant Streaming Computation at Scale", SOSP 2013 (background on micro-batching).
- Akidau et al., "The Dataflow Model: A Practical Approach to Balancing Correctness, Latency, and Cost in Massive-Scale, Unbounded, Out-of-Order Data Processing", PVLDB 2015 (watermarks, event time).
- Books: Chambers & Zaharia, "Spark: The Definitive Guide" (O'Reilly); Jules Damji et al., "Learning Spark, 2nd Edition" (O'Reilly); Akidau, Chernyak, Lax, "Streaming Systems" (O'Reilly).
