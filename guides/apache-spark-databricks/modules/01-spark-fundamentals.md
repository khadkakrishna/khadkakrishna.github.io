# Module 01 — Spark Fundamentals

> **TLDR:** How a Spark program becomes plans, jobs, stages and tasks on a driver/executor cluster, why laziness and lineage matter, and how to read the Spark UI to find out why a job is slow.

## What you'll be able to do

- Explain where Spark sits relative to Hadoop MapReduce and why its execution model (DAG + in-memory pipelining + lineage) wins for iterative and interactive workloads.
- Trace a PySpark program from `SparkSession` through logical plan, physical plan, DAG, stages and tasks, and predict where shuffle boundaries and stage cuts appear.
- Reason about laziness: know exactly which calls trigger jobs, which only trigger metadata work, and why `df.count()` twice means two jobs.
- Choose a cluster manager and deployment mode for a given constraint (interactive notebook, production batch, multi-tenant Kubernetes) and configure the driver/executor resource model correctly.
- Read the Spark UI (Jobs, Stages, SQL/DataFrame, Executors) to diagnose skew, spill, shuffle and scheduling problems.

**Prerequisites:** working Python (and ideally some Scala/JVM literacy), basic SQL, familiarity with distributed storage (HDFS or object stores such as S3/ADLS). No prior Spark internals knowledge assumed beyond having run a PySpark job.

**Version scope:** Spark 3.5 and 4.x, current Databricks Runtime (DBR 14-17 era), Unity Catalog, Photon, serverless. Differences are flagged inline.

---

## The mental model in one page

Everything in this module hangs off one pipeline. Keep it in your head and most Spark behaviour (and most interview questions) become predictable:

```mermaid
flowchart LR
    A["Your code (DataFrame / SQL)"] --> B["Logical plan"]
    B --> C["Catalyst: analyze + optimize"]
    C --> D["Physical plan"]
    D --> E["Action called"]
    E --> F["Job"]
    F --> G["Stages (cut at shuffles)"]
    G --> H["Tasks (one per partition)"]
    H --> I["Executor slots"]
```

1. **Transformations only build a plan.** Nothing runs until an action (`count`, `collect`, `write`) asks for a result. This is what lets the optimizer see the whole query.
2. **An action becomes a job.** The scheduler walks the plan backwards and cuts it into **stages** wherever data has to be redistributed across the cluster (a shuffle).
3. **A stage becomes tasks.** Each task runs the stage's fused code over one partition. The number of partitions is the number of tasks, and the number of free cores (slots) decides how many run at once.
4. **Failures are fixed by recomputation.** Because the plan (lineage) is kept, a lost partition is rebuilt by re-running its tasks instead of being restored from a replica.

The three numbers you should always be able to estimate for a stage: **how many tasks** (partitions), **how many slots** (executors x cores), and **how much data per task** (input or shuffle bytes / tasks). Most performance problems are one of these being badly off.

---

## 1. What is Apache Spark

### History in one table

| Year | Milestone |
|------|-----------|
| 2009 | Started at UC Berkeley AMPLab (Matei Zaharia) to fix MapReduce's weakness on iterative ML and interactive queries |
| 2010 | Open-sourced (BSD) |
| 2012 | RDD paper (NSDI 2012): fault tolerance through lineage rather than replication |
| 2013-14 | Donated to Apache; top-level project Feb 2014; Spark 1.0 (May 2014) |
| 2015-16 | DataFrames (1.3), Tungsten (1.4-1.5), Spark 2.0: unified Dataset/DataFrame, SparkSession, whole-stage codegen, Structured Streaming |
| 2020 | Spark 3.0: Adaptive Query Execution, Dynamic Partition Pruning, pandas UDFs with type hints, Kubernetes GA (3.1) |
| 2023 | Spark 3.4/3.5: Spark Connect (client-server), Python/Scala Connect clients, `df.melt`, `OFFSET`, parameterized SQL |
| 2025 | Spark 4.0: ANSI SQL mode on by default, VARIANT type, SQL scripting, pipe syntax, Python Data Source API, Scala 2.13 only, Spark Connect as first-class, Mesos support removed |

Spark is a **unified, in-memory-capable, distributed compute engine** with libraries on top: Spark SQL/DataFrames, Structured Streaming, MLlib, GraphX (RDD-based, mostly dormant). It is **not a storage system** and has no built-in cluster resource manager that you are forced to use.

### Spark vs Hadoop MapReduce

| Dimension | Hadoop MapReduce | Apache Spark |
|-----------|------------------|--------------|
| Execution model | Rigid map -> shuffle -> reduce, each job = 2 phases | Arbitrary DAG of stages; many operators pipelined in one stage |
| Intermediate data | Always written to local disk, final output to HDFS between chained jobs | Pipelined in memory within a stage; shuffle files go to local disk (not HDFS); caching optional |
| Iteration | Each iteration is a new job re-reading HDFS | Cache working set in memory/disk; iterative algorithms 10-100x faster in the original claims |
| Task startup | New JVM per task (historically) | Long-lived executor JVMs; tasks are threads |
| Fault tolerance | Re-run failed map/reduce tasks, HDFS replication of outputs | Lineage-based recomputation of lost partitions; shuffle files can be re-fetched or stages recomputed |
| APIs | Java (low level), Hive/Pig on top | Scala, Java, Python, R, SQL; DataFrame with Catalyst optimizer |
| Latency | Minutes (batch only) | Seconds for batch, sub-second micro-batch, ~ms continuous (experimental) |
| Storage coupling | HDFS-centric | Any Hadoop FileSystem API: HDFS, S3, ADLS, GCS, local, plus JDBC, Kafka, Delta |

**Where Spark does NOT win:** very small data (single-node pandas/DuckDB/Polars is faster and cheaper), low-latency point lookups (use a serving store), workloads that are one-pass and I/O-bound (the engine matters less than the storage layout), and OLTP.

**Where "Spark is faster because of memory" is misleading:** Spark's biggest advantage over MapReduce for a *single-pass* job is the DAG scheduler, pipelining, and codegen, not RAM. A shuffle in Spark still writes map output to local disk (the OS page cache helps). Caching is an explicit optimisation, not the default.

### Typical use cases

- Large-scale ETL/ELT on columnar files (Parquet/Delta/Iceberg).
- Interactive analytics via Spark SQL (Databricks SQL on Photon, Thrift server).
- Streaming ingestion and stateful aggregation (Structured Streaming).
- Feature engineering and distributed ML (MLlib, pandas UDFs, `TorchDistributor`).
- Graph and geospatial extensions (GraphFrames, Apache Sedona).

### Choosing Spark (or not)

The honest question is "does this workload need more than one machine?" Spark pays a fixed tax: JVM start-up, task scheduling (milliseconds per task), serialization, and shuffle over the network. That tax is negligible on a 2 TB join and dominant on a 2 GB CSV. A useful rule:

| Data touched per run | Typical best tool | Why |
|----------------------|-------------------|-----|
| Fits comfortably in one machine's RAM (up to tens of GB) | DuckDB, Polars, pandas | No network, no scheduling overhead, vectorised single-process engines |
| Hundreds of GB to PB, or must scale with growth | Spark / Databricks | Horizontal scale, fault tolerance, one engine for batch + streaming |
| Point lookups, sub-10 ms latency | OLTP DB, key-value store, cache | Spark is a scan engine, not an index-serving system |

In production you often see both: Spark builds the curated tables, and small downstream consumers read them with a lighter engine.

---

## 2. Spark architecture overview

```
                         +----------------------------------------+
                         |            Cluster Manager             |
                         | (Standalone / YARN / K8s / local-mode) |
                         +-------------------+--------------------+
                                  ^          | allocate containers/pods
        request executors         |          v
+-------------------------+       |   +--------------------------+
|        DRIVER           |-------+   |  EXECUTOR (JVM) x N      |
|  SparkSession/Context   |   RPC     |  +--------------------+  |
|  DAGScheduler           |<--------->|  | Task slot (thread) |  |
|  TaskScheduler          |  tasks,   |  | Task slot (thread) |  |
|  SchedulerBackend       |  status,  |  +--------------------+  |
|  Catalyst planner       |  results  |  BlockManager (cache,    |
|  BlockManagerMaster     |           |   shuffle files, bcast)  |
|  UI (:4040)             |           |  Python workers (PySpark)|
+-------------------------+           +--------------------------+
           ^                                     |
           |   shuffle fetch (executor <-> executor, via ESS or direct)
```

The same picture as a flow (who talks to whom):

```mermaid
flowchart TB
    D["Driver: SparkSession, Catalyst, DAGScheduler, TaskScheduler"]
    CM["Cluster manager (YARN / K8s / Standalone / Databricks)"]
    E1["Executor 1: task slots + BlockManager"]
    E2["Executor 2: task slots + BlockManager"]
    S[("Storage: S3 / ADLS / HDFS / Delta")]
    D -->|"1. request resources"| CM
    CM -->|"2. launch JVMs"| E1
    CM -->|"2. launch JVMs"| E2
    D -->|"3. send tasks"| E1
    D -->|"3. send tasks"| E2
    E1 <-->|"shuffle blocks"| E2
    E1 --> S
    E2 --> S
    E1 -->|"status, small results"| D
    E2 -->|"status, small results"| D
```

**Why the split matters.** The driver is a single process that does all the *thinking* (planning, scheduling, tracking metadata), while executors do the *work*. That asymmetry explains two classes of production failures: anything that funnels data into one place (`collect`, `toPandas`, a huge broadcast, listing millions of files) breaks the driver; anything that makes one partition much bigger than the rest (skew) breaks a single executor task. Scaling out executors fixes neither.

### The three roles

**Driver** (one per application):
- Runs your `main()` / notebook REPL and hosts `SparkContext` (and `SparkSession`).
- Builds the logical plan, optimizes it with Catalyst, produces a physical plan.
- `DAGScheduler` splits RDD lineage into stages; `TaskScheduler` + `SchedulerBackend` submit task sets to executors and handle retries, locality, speculation.
- Holds metadata: broadcast variables' source, accumulator state, `MapOutputTracker` (where each shuffle map output lives), block manager master.
- Collects results of `collect()`, `toPandas()`, broadcast build side. A driver OOM is almost always `collect`/`toPandas`/huge broadcast/too many small files in the listing/too many partitions' task metadata.

**Executors** (N per application, long-lived):
- JVM processes that run tasks as threads (`spark.executor.cores` slots) and store cached blocks and shuffle files.
- For PySpark, each task additionally talks to a **Python worker process** over a socket (or Arrow streams for pandas UDFs). Python memory lives *outside* the JVM heap, in `spark.executor.memoryOverhead` (or governed by `spark.executor.pyspark.memory` when set).
- Registered with the driver; heartbeats at `spark.executor.heartbeatInterval` (10s default).

**Cluster manager**: only allocates resources (containers/pods/workers). It does not schedule tasks; Spark's own scheduler does that. Exception: YARN/K8s queues and quotas determine when executors arrive.

### Resource model

```
Application  = 1 driver + N executors   (one SparkContext)
Executor     = 1 JVM, C cores (slots), M heap memory + overhead
Task slots   = executors * (spark.executor.cores / spark.task.cpus)
```

Key sizing configs (names are exact):

| Config | Default | Notes |
|--------|---------|-------|
| `spark.driver.memory` | 1g | Must be set before the driver JVM starts (spark-submit/`--driver-memory`, not inside `SparkSession.builder` in client mode) |
| `spark.driver.cores` | 1 | Cluster mode only |
| `spark.driver.maxResultSize` | 1g | Cap on total serialized results returned to driver; exceeding it aborts the job |
| `spark.executor.memory` | 1g | JVM heap |
| `spark.executor.memoryOverhead` | max(0.10 x executor memory, 384 MiB) | Off-heap, Python workers, native libs, direct buffers |
| `spark.executor.cores` | 1 on YARN/K8s; all cores on standalone | |
| `spark.task.cpus` | 1 | Cores reserved per task |
| `spark.executor.instances` | 2 (YARN) | Ignored with dynamic allocation enabled (used as initial) |
| `spark.dynamicAllocation.enabled` | false (open source) | Databricks uses its own autoscaling instead |

**Rule of thumb:** 4-5 cores per executor (HDFS client throughput and GC), heap 8-32 GB, avoid >32 GB heaps (compressed oops lose benefit around 32 GB). On Databricks you typically choose one executor per worker node, so "executor size = node size".

#### Worked sizing example (YARN, OSS Spark)

Ten worker nodes, each 16 cores and 64 GB RAM. Leave 1 core and ~4 GB per node for the OS and NodeManager:

```text
usable per node      = 15 cores, ~60 GB
executor cores       = 5            -> 3 executors per node
memory per executor  = 60 / 3 = 20 GB container
  overhead (10%)     ~ 2 GB          -> spark.executor.memory ~ 18g
executors total      = 10 x 3 = 30 (minus 1 if the AM / driver needs a slot in cluster mode)
task slots           = 30 x 5 = 150
```

```bash
spark-submit --master yarn --deploy-mode cluster \
  --num-executors 29 --executor-cores 5 --executor-memory 18g \
  --conf spark.executor.memoryOverhead=2g \
  app.py
```

Why not one fat executor per node (15 cores, 58 GB)? GC pauses grow with heap size, and many threads contending for one HDFS client hurt throughput. Why not 15 one-core executors? You lose the ability to share broadcast variables and cached blocks between tasks in one JVM, and per-JVM overhead is multiplied. For PySpark-heavy jobs (pandas UDFs, `applyInPandas`), give more `memoryOverhead`, because Python worker memory is not part of the JVM heap.

### Components inside the driver (order of a SQL query)

```
SQL / DataFrame --> Parser --> Unresolved Logical Plan
   --> Analyzer (catalog, resolve columns/types) --> Analyzed Logical Plan
   --> Optimizer (Catalyst rules, CBO)           --> Optimized Logical Plan
   --> SparkPlanner (strategies)                  --> Physical plan(s) --> cost pick
   --> prepareForExecution (AQE wrapper, codegen, exchange insertion)
   --> RDD[InternalRow] --> DAGScheduler --> stages --> tasks
```

---

## 3. Resilient Distributed Datasets (RDDs)

An RDD is an **immutable, partitioned, lazily evaluated collection** described by:

1. A list of **partitions**.
2. A function to **compute** each partition from its parent(s).
3. A list of **dependencies** on parent RDDs (narrow or shuffle).
4. Optionally a **Partitioner** (for key-value RDDs).
5. Optionally **preferred locations** per partition (data locality).

Fault tolerance = if a partition is lost, re-run `compute()` on the lineage. No replication of data required.

### Creating RDDs

```python
from pyspark.sql import SparkSession

spark = SparkSession.builder.appName("rdd-basics").master("local[4]").getOrCreate()
sc = spark.sparkContext

# 1. From a driver-side collection (numSlices controls partitions)
nums = sc.parallelize(range(1, 1_000_001), numSlices=8)

# 2. From files: one partition per HDFS block / file split (min partitions hint)
lines = sc.textFile("/data/logs/*.log", minPartitions=16)

# 3. whole files (small files; key = path, value = content)
blobs = sc.wholeTextFiles("/data/small/")

# 4. From a DataFrame
rdd_of_rows = spark.range(10).rdd           # RDD[Row]

# 5. From another RDD via transformation
squares = nums.map(lambda x: x * x)

print(nums.getNumPartitions())              # 8
print(sc.defaultParallelism)                # local[4] -> 4
```

### Transformations vs actions

| Category | Examples | Returns |
|----------|----------|---------|
| Narrow transformations | `map`, `filter`, `flatMap`, `mapPartitions`, `mapPartitionsWithIndex`, `union`, `sample`, `coalesce(shuffle=False)`, `zip` | new RDD, no shuffle |
| Wide transformations | `reduceByKey`, `groupByKey`, `aggregateByKey`, `combineByKey`, `sortByKey`, `join`, `cogroup`, `distinct`, `repartition`, `intersection` | new RDD with `ShuffleDependency` |
| Actions | `collect`, `count`, `take`, `first`, `reduce`, `fold`, `aggregate`, `foreach`, `saveAsTextFile`, `countByKey`, `takeOrdered` | value to driver or side effect |

```python
words = sc.parallelize(["spark", "delta", "spark", "photon", "delta", "spark"])

# BAD at scale: groupByKey ships every value across the network
bad = words.map(lambda w: (w, 1)).groupByKey().mapValues(sum)

# GOOD: reduceByKey does a map-side combine before shuffle
good = words.map(lambda w: (w, 1)).reduceByKey(lambda a, b: a + b)

print(sorted(good.collect()))         # action: triggers job (sorted: order is not guaranteed)
print(good.toDebugString().decode())  # lineage with shuffle boundary (PySpark returns bytes)
```

```text
[('delta', 2), ('photon', 1), ('spark', 3)]
```

Why `reduceByKey` wins: it runs the reduce function *inside each map task first* (a combiner), so a partition holding a million `("spark", 1)` pairs ships a single `("spark", 1000000)` across the network. `groupByKey` ships every pair and then builds a full in-memory list per key on the reducer. Same answer, very different shuffle bytes, and only the second one can OOM on a hot key. The DataFrame `groupBy().agg()` does the equivalent partial aggregation automatically (you will see `HashAggregate` twice in the plan).

Sample `toDebugString` shape (indentation = stage boundary):

```
(2) PythonRDD[5] at RDD at PythonRDD.scala:53 []
 |  MapPartitionsRDD[4] at mapPartitions at PythonRDD.scala:160 []
 |  ShuffledRDD[3] at partitionBy at NativeMethodAccessorImpl.java:0 []
 +-(2) PairwiseRDD[2] at reduceByKey at ...
    |  PythonRDD[1] at RDD at PythonRDD.scala:53 []
    |  ParallelCollectionRDD[0] at readRDDFromFile at ...
```

### Dependencies

```
Narrow (1 parent partition -> <=1 child partition; pipelined, no shuffle)
   map/filter:      P0 -> C0     P1 -> C1
   union:           P0 -> C0     Q0 -> C1
   coalesce(4->2):  P0,P1 -> C0  P2,P3 -> C1   (still narrow, many-to-one)

Wide / Shuffle (child partition depends on ALL/many parent partitions)
   reduceByKey:  P0 \   / C0
                 P1 -+-X- C1      -> stage boundary, map output files written
                 P2 /   \ C2
```

### Persistence on RDDs

```python
from pyspark import StorageLevel
rdd = sc.textFile("/data/big").map(lambda l: l.split(","))
rdd.persist(StorageLevel.MEMORY_AND_DISK)   # RDD.cache() == MEMORY_ONLY
rdd.count()                                  # first action materialises cache
rdd.unpersist()
```

Note: for PySpark RDDs, data is stored as pickled bytes (serialised), so `MEMORY_ONLY` is effectively serialised already. For DataFrames, `df.cache()` uses a memory-and-disk level (shown as `MEMORY_AND_DISK_DESER` in recent PySpark) and stores the data in Spark's compressed columnar in-memory format, which is far more compact than cached Java objects or pickled rows.

### Lineage is the fault-tolerance mechanism

The key idea from the RDD paper: instead of replicating every intermediate dataset (expensive: network and storage on every write), remember *how* each partition was derived. When an executor dies, the scheduler re-runs only the tasks needed to rebuild the lost partitions from their parents, and if a parent was shuffle output that also died, it re-runs that map stage too. Consequences you see in production:

- Recovery cost grows with lineage depth. A 300-step iterative plan that loses a partition may recompute a lot; `checkpoint()` truncates lineage by writing to reliable storage.
- Recomputation must reproduce the same data. Non-deterministic expressions (`rand()` without a seed, `uuid()`, reading a source that changed) break this assumption, which is why Spark tracks "indeterminate" stages and may re-run all downstream work.
- Shuffle files are the implicit checkpoints between stages. Losing them (spot reclaim, executor decommission without migration) is the most expensive kind of failure.

### When to use RDDs today

- Almost never for new code on structured data: you lose Catalyst, Tungsten, columnar I/O and AQE. An RDD lambda is a black box to the optimizer: it cannot push a filter past it, prune columns, or pick a join strategy.
- Legitimate uses: custom partitioning logic (`partitionBy` with custom function), low-level control (`mapPartitions` with per-partition resources like DB connections), unstructured/binary data, legacy GraphX.
- **Not available** on Spark Connect and Databricks serverless/shared (standard access mode) compute: `spark.sparkContext` is restricted and the RDD API raises `[JVM_ATTRIBUTE_NOT_SUPPORTED]` or similar errors. Prefer DataFrame, `mapInPandas`, `mapInArrow` or `applyInPandas`.

The usual reason people reach for `mapPartitions` is "set up something expensive once per partition". `mapInPandas` gives the same shape on the DataFrame API and works on Spark Connect:

```python
from typing import Iterator
import pandas as pd

def enrich(batches: Iterator[pd.DataFrame]) -> Iterator[pd.DataFrame]:
    lookup = {"EU": 0.2, "US": 0.0}          # stand-in for an expensive client/model, built once per task
    for pdf in batches:                      # Arrow batches, not single rows
        pdf["tax_rate"] = pdf["region"].map(lookup).fillna(0.0)
        yield pdf

df = spark.createDataFrame([(1, "EU"), (2, "US"), (3, "APAC")], "id INT, region STRING")
df.mapInPandas(enrich, schema="id INT, region STRING, tax_rate DOUBLE").orderBy("id").show()
```

```text
+---+------+--------+
| id|region|tax_rate|
+---+------+--------+
|  1|    EU|     0.2|
|  2|    US|     0.0|
|  3|  APAC|     0.0|
+---+------+--------+
```

### Pair-RDD gotchas

- `reduceByKey` requires an associative and commutative function; `aggregateByKey` lets the accumulator type differ from the value type.
- `groupByKey` materialises all values for a key in memory per key (OOM for hot keys).
- `sortByKey` does a sampling pass (an extra job!) to compute range partitioner bounds.
- `zip` requires same partition count *and* same element count per partition.
- Closures are serialised and shipped; capturing a non-serialisable object (e.g. a SparkSession, a DB connection) yields `PicklingError` / `Task not serializable`.

---

## 4. Directed Acyclic Graph (DAG)

### Logical vs physical plan

| Plan | Contains | Produced by | Inspect |
|------|----------|-------------|---------|
| Parsed / unresolved logical | Operators with unresolved names | Parser / DataFrame builder | `explain(extended=True)` -> "Parsed Logical Plan" |
| Analyzed logical | Resolved attributes, types, functions | Analyzer + Catalog | "Analyzed Logical Plan" |
| Optimized logical | After rules: predicate pushdown, constant folding, column pruning, join reorder (CBO), subquery rewriting | Catalyst Optimizer | "Optimized Logical Plan" |
| Physical plan | Concrete operators (`FileScan parquet`, `BroadcastHashJoin`, `Exchange`, `HashAggregate`) | `SparkPlanner` strategies + cost | `explain()` / `explain("formatted")` |
| Executed plan (with AQE) | Re-optimised at runtime at stage boundaries | `AdaptiveSparkPlanExec` | SQL tab, `isFinalPlan=true` |
| RDD DAG | RDDs + dependencies generated by the physical plan's `execute()` | `WholeStageCodegen` etc. | Jobs tab DAG viz |

```python
from pyspark.sql import functions as F

df = (spark.range(0, 10_000_000)
        .withColumn("k", F.col("id") % 100)
        .filter("k < 10")
        .groupBy("k").count())

df.explain("formatted")
```

```
== Physical Plan ==
AdaptiveSparkPlan (7)
+- HashAggregate (6)
   +- Exchange (5)                       <-- shuffle = stage boundary
      +- HashAggregate (4)               <-- partial (map-side) aggregation
         +- Project (3)
            +- Filter (2)
               +- Range (1)
```

`Exchange` operators are inserted by the `EnsureRequirements` rule wherever a child's output partitioning/ordering does not satisfy the parent's required distribution (`ClusteredDistribution`, `OrderedDistribution`, `BroadcastDistribution`). **Every `Exchange` is a stage boundary** (shuffle exchange), while `BroadcastExchange` creates a separate broadcast job/stage whose result is shipped to executors.

**How to read it.** Plans print bottom-up: data flows from `Range` (the leaf) to the root. Notice there are two `HashAggregate` nodes. The lower one is a *partial* aggregate that runs before the shuffle and reduces each task's rows to at most 10 (one per `k`); the upper one merges those partial counts after the shuffle. This is the DataFrame equivalent of `reduceByKey`'s map-side combine and it is why `groupBy().count()` shuffles kilobytes, not the 10 million input rows. Partial aggregation only shrinks data when keys repeat within a task; on a near-unique key (for example `groupBy("order_id")`) both aggregates do work and the shuffle is roughly as large as the input.

### From plan to stages

```
          df.groupBy("k").count().collect()
                    |
                    v   Action -> SparkContext.runJob(rdd, ...)
             DAGScheduler.handleJobSubmitted
                    |   walk dependencies backwards from final RDD
                    v
   ResultStage (stage 1)  <-- parent: ShuffleMapStage (stage 0)
                              (cut at each ShuffleDependency)
                    |
                    v   each stage -> TaskSet, one task per partition
   ShuffleMapStage tasks write shuffle files:
          shuffle_<shuffleId>_<mapId>.data / .index
   ResultStage tasks fetch blocks and compute the final result
```

```mermaid
flowchart LR
    subgraph S0["Stage 0: ShuffleMapStage"]
        R["Scan / Range"] --> F1["Filter"] --> P["Project"] --> HA1["Partial HashAggregate"]
    end
    subgraph S1["Stage 1: ResultStage"]
        HA2["Final HashAggregate"] --> OUT["Return to driver"]
    end
    HA1 -->|"Exchange: shuffle files on local disk"| HA2
```

- **ShuffleMapStage**: output = shuffle map files; its tasks are `ShuffleMapTask`.
- **ResultStage**: computes the action's final result; tasks are `ResultTask`.
- Stages whose shuffle output already exists (from a previous job in the same app, for the *same* shuffle dependency) are **skipped** (greyed "skipped" stage in the UI): the shuffle files act as an implicit cache. This happens when a later job reuses the same RDD or the same executed physical plan (for example calling `collect()` or `show()` again on the same DataFrame object). It usually does *not* happen for `df.count()` twice, because each `count()` wraps the plan in a new aggregate and plans a fresh shuffle.
- A stage = a maximal pipeline of narrow transformations. A task = one stage applied to one partition.

### Tasks and partitions

```
number of tasks in stage = number of partitions of the stage's final RDD
  scan stage:        # of input splits (file splits, ~spark.sql.files.maxPartitionBytes=128MB)
  post-shuffle:      spark.sql.shuffle.partitions (200 default; AQE coalesces)
  RDD shuffle:       spark.default.parallelism or parent's max partitions
```

DataFrame file-scan partitioning: `spark.sql.files.maxPartitionBytes` (128 MiB), `spark.sql.files.openCostInBytes` (4 MiB, penalty added per file so tiny files are packed together), `spark.sql.files.minPartitionNum` (defaults to `spark.default.parallelism`-derived). Split size = `min(maxPartitionBytes, max(openCostInBytes, totalBytes / minPartitionNum))`.

You can check partition counts directly. On a 4-core local session:

```python
from pyspark.sql import functions as F

spark.conf.set("spark.sql.adaptive.enabled", "false")      # see the raw setting, not AQE's coalescing
spark.conf.set("spark.sql.shuffle.partitions", "200")

df = spark.range(0, 1_000_000)                             # splits = defaultParallelism
print(df.rdd.getNumPartitions())                            # 4 on local[4]

agg = df.groupBy((F.col("id") % 10).alias("k")).count()
print(agg.rdd.getNumPartitions())                           # 200: post-shuffle = shuffle.partitions

spark.conf.set("spark.sql.adaptive.enabled", "true")
agg2 = df.groupBy((F.col("id") % 10).alias("k")).count()
agg2.collect()                                              # in the SQL tab, AQEShuffleRead shows the
                                                            # 200 tiny partitions coalesced into 1 or a few
```

The AQE case is the reason "200 partitions" advice from older blogs is less important today: AQE measures real shuffle sizes after the map stage and merges small partitions before the reduce stage starts.

---

## 5. Lazy evaluation

Spark records **what** to compute (a plan) when you call transformations, and only **does** it when an action demands a result. Benefits:

1. **Whole-plan optimisation**: Catalyst sees `read -> filter -> select -> groupBy` as one tree and can push the filter into the Parquet reader, prune columns, and fuse operators into one generated function.
2. **Pipelining**: narrow operators run record-by-record (or batch-by-batch) in a single pass with no materialisation.
3. **Fault tolerance**: the plan *is* the lineage.
4. **Avoiding work**: `df.limit(10).show()` reads only as many partitions as needed (an incremental `take` scan: 1 partition, then x4 growth controlled by `spark.sql.limit.scaleUpFactor`, default 4).

You can watch benefit 1 happen. The filter is written *after* the column selection in code, yet the optimizer moves it into the file scan:

```python
from pyspark.sql import functions as F

(spark.range(0, 1000)
      .select("id", (F.col("id") % 7).alias("bucket"), F.lit("x").alias("pad"))
      .write.mode("overwrite").parquet("/tmp/lazy_demo"))

q = (spark.read.parquet("/tmp/lazy_demo")
          .select("id", "bucket")              # column pruning: 'pad' is never read
          .filter(F.col("bucket") == 3))       # predicate pushed into the Parquet reader

q.explain()
```

```text
== Physical Plan ==
*(1) Filter (isnotnull(bucket#1L) AND (bucket#1L = 3))
+- *(1) ColumnarToRow
   +- FileScan parquet [id#0L,bucket#1L] ... PushedFilters: [IsNotNull(bucket), EqualTo(bucket,3)],
      ReadSchema: struct<id:bigint,bucket:bigint>
```

(Attribute ids such as `#1L` and the exact formatting vary between versions.) `ReadSchema` lists only two columns and `PushedFilters` shows the predicate handed to the reader, which uses Parquet row-group statistics to skip data. An eager engine executing line by line could not do this, because it would have materialised all three columns before it ever saw the filter.

### What triggers computation

| Triggers a job | Does NOT trigger a job (usually) |
|----------------|----------------------------------|
| `count`, `collect`, `show`, `take`, `first`, `head`, `toPandas`, `reduce`, `foreach`, `foreachPartition` | `select`, `filter`, `withColumn`, `join`, `groupBy().agg()`, `union`, `repartition`, `cache()`/`persist()` |
| `write.*`/`saveAsTable`/`insertInto` | `explain`, `printSchema`, `df.columns`, `df.schema` (analysis only, may list files) |
| `df.rdd.getNumPartitions()` can trigger file listing | `createOrReplaceTempView` |
| `sortByKey`/`orderBy` range partitioning: sampling job | `broadcast(df)` hint |
| `spark.read.csv(..., inferSchema=True)`: a full extra scan | `spark.read.parquet(path)`: reads footers only (a small job in some cases) |
| `spark.read.json(path)` without schema: schema inference scan | |
| `cache()` followed by an action: that action materialises | `df.checkpoint(eager=False)` / `localCheckpoint(eager=False)` |
| `df.checkpoint()` / `df.localCheckpoint()` (eager by default) | |

**Hidden eager behaviours (frequent exam/interview traps):**

- Schema inference for CSV/JSON launches Spark jobs at *read* time.
- `spark.read.table()` / `spark.table()` resolves the table in the catalog eagerly (analysis), so a missing table fails at definition, not at the action. Likewise, `df.select("nonexistent")` fails immediately at analysis because DataFrame API analyses eagerly (even though execution is lazy). Errors in *data* (bad cast under ANSI, divide by zero, corrupt files) only surface at the action.
- `df.cache()` is lazy; `spark.catalog.cacheTable("t")` is *also lazy* in Spark 3.x+ (`CACHE TABLE t` is eager by default, `CACHE LAZY TABLE t` is lazy).
- Python `UDF` side effects run when and as often as the plan runs: possibly multiple times (retries, speculation, recompute without cache), possibly not at all if pruned.

```python
import time
from pyspark.sql import functions as F

t = time.time()
df = (spark.read.parquet("/data/events")          # plan only (metadata/footers)
        .filter(F.col("dt") == "2025-01-01")      # plan only
        .groupBy("user_id").count())              # plan only
print("definition:", time.time() - t)              # milliseconds

t = time.time()
n = df.count()                                     # JOB 1 (reads, shuffles, counts)
m = df.count()                                     # JOB 2 (recomputes everything!)
print("two actions:", time.time() - t)

df.cache()
df.count()   # JOB 3 materialises the cache
df.count()   # JOB 4 served from cache (InMemoryTableScan)
```

### Laziness pitfalls

- **Non-determinism + recompute**: `F.rand()`, `current_timestamp()`, `monotonically_increasing_id()`, `uuid()` evaluated again each action unless cached/checkpointed/written. Two actions can see different values; retried tasks can produce different data (the infamous "non-deterministic shuffle + retry = duplicated/missing rows" class of bugs). `.cache()` is not a guarantee (blocks can be evicted and recomputed); write to storage or checkpoint for stability.
- **Python closures bind late**: a lambda captures variables by reference, and Spark pickles it later than you wrote it (RDD functions typically when the first action builds the job; DataFrame UDFs when the UDF is applied to a column). Lambdas created in a loop therefore often all see the loop variable's *last* value (the classic Python late-binding trap). Bind values explicitly with default arguments or `functools.partial`:

```python
rdd = sc.parallelize([1, 2, 3])
bad  = [rdd.map(lambda x: x * k) for k in (10, 100)]          # both may use k = 100
good = [rdd.map(lambda x, k=k: x * k) for k in (10, 100)]     # k frozen per lambda
print([r.collect() for r in good])                             # [[10, 20, 30], [100, 200, 300]]
```
- **Accumulators in transformations** can double-count on retry/recompute; only reliable inside actions (`foreach`).
- **Long lineages**: iterative loops (`for i in range(500): df = df.withColumn(...)` or `df = df.union(...)`) grow the logical plan; analysis time explodes (driver-bound), StackOverflow occurs. Break lineage with `df.checkpoint()`, `localCheckpoint()`, or writing/reading, or use `select` with one list of columns instead of repeated `withColumn` (and note `withColumns` in 3.3+).

```python
# Anti-pattern: 300 chained withColumn calls -> huge plan, slow analysis
for c in cols:
    df = df.withColumn(c + "_clean", F.trim(F.col(c)))

# Better: single projection
df = df.select("*", *[F.trim(F.col(c)).alias(c + "_clean") for c in cols])
# or (Spark 3.3+): df.withColumns({c + "_clean": F.trim(F.col(c)) for c in cols})
```

---

## 6. Spark execution model

### Vocabulary

| Term | Definition | Created by |
|------|------------|------------|
| **Application** | One SparkContext/SparkSession lifetime; one driver + executors | `spark-submit` / notebook attach |
| **Job** | All work triggered by a single action | Each action (`count`, `write`, `collect`) |
| **Stage** | Set of tasks executing the same pipelined code on different partitions, delimited by shuffle (or broadcast) boundaries | `DAGScheduler` |
| **Task** | Stage logic on one partition; the unit of scheduling, retry, locality | `TaskScheduler` |
| **Task slot** | One unit of parallelism on an executor: `executor.cores / task.cpus` | Configuration |
| **Wave** | A round of tasks fitting the slots: `ceil(tasks / slots)` | Emergent |

```text
Application  (agg = df.groupBy("k").agg(...))
 +- Job 0 (action: agg.collect())
 |   +- Stage 0 (ShuffleMapStage)  one task per input split -> write shuffle files
 |   +- Stage 1 (ResultStage)      tasks 0..199            -> read shuffle, return rows
 +- Job 1 (action: agg.collect() again, same DataFrame object)
 |   +- Stage 2 (skipped: same shuffle as Stage 0 already on disk)
 |   +- Stage 3 (ResultStage)      tasks 0..199
 +- Job 2 (action: agg.write.parquet(...))
     +- new plan -> new shuffle -> Stage 4 (map) + Stage 5 (result), nothing skipped
```

One SQL query can produce **multiple jobs**: broadcast exchange builds (a job), AQE re-optimisation stages (each query stage materialisation is its own job), `sort` sampling, schema inference, `Delta` log replay (job for checkpoint parquet), subquery evaluation.

### Parallelism arithmetic

```
cluster: 10 executors x 8 cores = 80 slots, spark.task.cpus=1
stage with 200 tasks => 200/80 = 2.5 => 3 waves; the last wave is only 40 % utilised.
Guideline: partitions = 2-4 x total slots (and 100-200 MB per shuffle partition target).
```

Why "2-4x slots" and not exactly "= slots"? With exactly one wave, a single slow task (bad node, slightly bigger partition) leaves every other core idle until it finishes. Several smaller waves let fast slots pick up more work, so stragglers cost less. Too many partitions swings the other way: each task carries fixed overhead (scheduling, deserialising the task, opening files, writing a shuffle file per reducer), and with tasks of a few tens of milliseconds that overhead becomes the runtime. Partition *size* is the better target; the count follows from data volume.

### Task lifecycle

```
TaskSetManager --(offer: executor, locality level)--> Executor.launchTask
   Executor: deserialise task binary (broadcast to executors once per stage)
             -> run() -> read input / shuffle blocks -> compute
             -> write shuffle files OR send result (direct if < maxDirectResultSize, else via BlockManager)
   status update -> driver; failure -> retry up to spark.task.maxFailures (default 4; 1 in local mode)
   stage failure (FetchFailed) -> map stage resubmitted (up to spark.stage.maxConsecutiveAttempts, default 4)
```

### Data locality levels

`PROCESS_LOCAL` -> `NODE_LOCAL` -> `NO_PREF` -> `RACK_LOCAL` -> `ANY`. The scheduler waits `spark.locality.wait` (3s default) per level before falling back. On disaggregated object-store architectures (S3/ADLS) locality is irrelevant (everything is `ANY`/`NO_PREF`), so some teams set `spark.locality.wait=0`; Databricks cache (disk cache) provides soft affinity instead.

### Scheduling within an application

- Across jobs in the *same* SparkContext: `spark.scheduler.mode` = `FIFO` (default) or `FAIR` with pools. Threads submitting jobs concurrently (e.g. `ThreadPoolExecutor` calling actions) run in parallel; a single thread's actions are sequential.
- Across applications: the cluster manager decides (YARN queues, K8s quotas, standalone `spark.cores.max`).

A common production use: a driver that loads many small, independent tables one after another wastes most of the cluster, because each job only has a few tasks. Submitting the actions from threads lets the scheduler overlap them:

```python
from concurrent.futures import ThreadPoolExecutor

tables = ["bronze.orders", "bronze.customers", "bronze.products", "bronze.returns"]

def load(name: str) -> int:
    spark.sparkContext.setJobDescription(f"load {name}")   # readable label in the Jobs tab
    df = spark.read.table(name)
    df.write.mode("overwrite").saveAsTable(name.replace("bronze.", "silver."))
    return df.count()

with ThreadPoolExecutor(max_workers=4) as pool:
    for name, n in zip(tables, pool.map(load, tables)):
        print(name, n)
```

With `FIFO`, the first job submitted still gets priority for free slots; with `FAIR` (plus pools set via `sc.setLocalProperty("spark.scheduler.pool", ...)`) slots are shared more evenly, which matters when one thread runs a huge job and others run small ones. On Spark Connect / Databricks serverless, `sparkContext` is unavailable; drop the `setJobDescription` line and the threading pattern still works.

### Shuffle mechanics (brief; see Module 05)

Map side: each task writes one sorted data file + index file (`SortShuffleManager`; the only manager since 2.0). Reduce side: tasks fetch their byte range from every map output via the block transfer service (or an external shuffle service). Key configs: `spark.shuffle.compress` (true), `spark.shuffle.spill.compress` (true), `spark.reducer.maxSizeInFlight` (48m), `spark.shuffle.file.buffer` (32k), `spark.sql.shuffle.partitions` (200). Full treatment in [Module 05 — Performance Tuning](05-performance-tuning.md); scheduler and memory internals in [Module 15 — Advanced Spark Internals](15-advanced-spark-internals.md).

Why shuffles dominate cost: every map task writes its output partitioned by reducer to local disk, and every reducer then fetches a slice from *every* map task, so the work is roughly M x R small network reads plus serialisation and compression on both sides. Shuffle is also where most failures land (lost executors, fetch failures, skew), so "how many shuffles does this plan have and how big are they?" is the first question when tuning.

---

## 7. Cluster managers

| Manager | `--master` URL | Status | Notes |
|---------|----------------|--------|-------|
| **Local** | `local`, `local[N]`, `local[*]`, `local[N,F]` | Supported | Driver + executor in one JVM; `N` threads; `F` = max task failures. Great for tests; no shuffle service, no network. |
| **Standalone** | `spark://host:7077` | Supported | Spark's built-in master/worker. Simple; limited multi-tenancy. Supports client and cluster deploy modes, though PySpark applications historically could not use cluster mode on standalone (verify for your version). |
| **YARN** | `yarn` | Supported | Hadoop's RM. Queues, ACLs, Kerberos, external shuffle service as NodeManager aux-service. Dominant on-prem Hadoop. |
| **Kubernetes** | `k8s://https://<api>:443` | Supported (GA since 3.1) | Driver and executors are pods; image-based deps; dynamic allocation via shuffle tracking (no ESS). |
| **Mesos** | `mesos://host:5050` | **Deprecated in 3.2, removed in Spark 4.0** | Do not use for new work. |
| **Databricks** | managed | n/a | Control plane provisions VMs in your cloud account (classic) or Databricks account (serverless); you never see `--master`. |

### Standalone specifics

```bash
# start
$SPARK_HOME/sbin/start-master.sh                       # UI :8080
$SPARK_HOME/sbin/start-worker.sh spark://master:7077   # (start-slave.sh pre-3.1)

spark-submit --master spark://master:7077 \
  --deploy-mode client \
  --total-executor-cores 32 --executor-memory 8g app.py
```

Standalone default: one application grabs **all** cores (`spark.cores.max` unset). Use `spark.cores.max` and `spark.deploy.spreadOut` (true) to control it. Executor cores default to all available on the worker unless `spark.executor.cores` set.

### YARN specifics

```bash
spark-submit --master yarn --deploy-mode cluster \
  --queue etl --num-executors 20 --executor-cores 5 --executor-memory 18g \
  --conf spark.executor.memoryOverhead=3g \
  --conf spark.yarn.maxAppAttempts=2 \
  --conf spark.dynamicAllocation.enabled=true \
  --conf spark.shuffle.service.enabled=true \
  --py-files deps.zip app.py
```

- Container size requested = `executor.memory + memoryOverhead (+ pyspark.memory + offHeap.size)`. If it exceeds `yarn.scheduler.maximum-allocation-mb`, submission fails.
- Classic failure: `Container killed by YARN for exceeding memory limits` -> raise `spark.executor.memoryOverhead` (very common with PySpark/pandas UDFs).
- ApplicationMaster hosts the driver in cluster mode; in client mode it is just an executor launcher.

### Kubernetes specifics

```bash
spark-submit \
  --master k8s://https://k8s-api.example.com:443 \
  --deploy-mode cluster \
  --name etl \
  --conf spark.kubernetes.container.image=myrepo/spark-py:3.5.1 \
  --conf spark.kubernetes.namespace=data \
  --conf spark.kubernetes.authenticate.driver.serviceAccountName=spark \
  --conf spark.executor.instances=10 \
  --conf spark.dynamicAllocation.enabled=true \
  --conf spark.dynamicAllocation.shuffleTracking.enabled=true \
  local:///opt/app/main.py
```

- `local://` scheme = file already inside the image; `file://` and `--files` are uploaded via a staging location (requires `spark.kubernetes.file.upload.path`).
- Executors are pods; a pod OOMKilled (exit 137) is the K8s analogue of YARN container kill; raise memoryOverhead (set `spark.executor.memoryOverhead` explicitly, or the factor: `spark.executor.memoryOverheadFactor` in 3.3+, which supersedes the older `spark.kubernetes.memoryOverheadFactor`; historically non-JVM jobs such as PySpark/R got a much larger default factor on K8s, so check the defaults for your version).
- `spark.kubernetes.driver.pod.name` and `spark.kubernetes.executor.deleteOnTermination` (true) matter for debugging; set the latter false to keep failed pods' logs.
- Spark 3.3+ supports pod templates (`spark.kubernetes.driver.podTemplateFile`), and Volcano/YuniKorn batch schedulers (3.3-3.4+). The Spark Kubernetes Operator (separate project) is also available.

### Choosing a cluster manager

```
Need Hadoop ecosystem, Kerberos, existing queues        -> YARN
Container-native platform, GitOps, mixed workloads      -> Kubernetes
Small dedicated cluster, simple ops                     -> Standalone
Tests / laptop                                          -> local[*]
Managed lakehouse, autoscaling, Photon, Unity Catalog   -> Databricks
```

---

## 8. SparkContext vs SparkSession

| | `SparkContext` (1.x) | `SparkSession` (2.0+) |
|-|---------------------|----------------------|
| Role | Connection to cluster; RDD API, broadcast, accumulators, config of the app | Unified entry point wrapping a SparkContext; DataFrame/SQL/Streaming/Catalog |
| Count per JVM | Exactly **one** active | Many sessions can share one context |
| State | Cluster-level (jars, files, scheduler) | Per-session: SQL confs, temp views, UDFs, current database |
| Older entry points subsumed | | `SQLContext`, `HiveContext` (see [Module 03](03-spark-sql.md)) |

```python
from pyspark.sql import SparkSession

spark = (SparkSession.builder
         .appName("etl")
         .config("spark.sql.shuffle.partitions", "400")
         .config("spark.sql.adaptive.enabled", "true")
         .enableHiveSupport()            # optional: persistent Hive metastore
         .getOrCreate())                 # returns existing session if one is active

sc = spark.sparkContext                   # underlying context

# A second, isolated session sharing the same SparkContext & cached data in the same JVM
spark2 = spark.newSession()
spark.sql("CREATE OR REPLACE TEMP VIEW v AS SELECT 1 AS x")
spark2.sql("SELECT * FROM v")             # AnalysisException: v not found (temp views are session-scoped)
spark2.conf.set("spark.sql.shuffle.partitions", "50")   # does not affect `spark`
```

### Important behaviours

- **`getOrCreate()` is sticky for core-level configs**: if a SparkContext already exists, static/launch-time configs (`spark.executor.memory`, `spark.driver.memory`, `spark.master`) passed to the builder are ignored (SQL runtime confs are applied to the session). The classic "my config is not taking effect" bug in notebooks.
- **Runtime-mutable vs static**: `spark.conf.set` works for `spark.sql.*` runtime confs; `spark.sql.warehouse.dir`, `spark.executor.*`, `spark.driver.*`, `spark.sql.extensions`, `spark.sql.catalogImplementation` are static (`AnalysisException: Cannot modify the value of a Spark config`).
- **Global temp views** (`createGlobalTempView`) live in `global_temp` database and are shared across sessions of the same application, not across applications.
- **`SparkSession` and Spark Connect**: In Spark 3.4+, `SparkSession.builder.remote("sc://host:15002")` yields a thin client; there is **no `sparkContext`**, no RDD API, no `_jvm`. Databricks Connect (13+), serverless, and shared-access-mode clusters work this way. In Spark 4.0 `pyspark-connect` is a first-class package and `spark.api.mode` can choose classic vs connect.
- On Databricks notebooks the session `spark` (and `sc` on classic compute) is pre-created; calling `SparkSession.builder.getOrCreate()` returns it. Do not call `spark.stop()`.
- Thread safety: a `SparkSession` is shared by threads; `spark.conf` changes are per-session (thread-local active session via `SparkSession.setActiveSession`).

### SparkContext still useful for

```python
sc.setLogLevel("WARN")
sc.setJobGroup("nightly-etl", "load dim_customer", interruptOnCancel=True)
sc.setLocalProperty("spark.scheduler.pool", "etl_pool")   # FAIR scheduling pool for this thread
sc.addPyFile("deps.zip")
b = sc.broadcast({"a": 1})
acc = sc.accumulator(0)            # PySpark API; Scala uses sc.longAccumulator("bad_rows")
print(sc.applicationId, sc.uiWebUrl, sc.defaultParallelism)
```

### Classic session vs Spark Connect session

```python
from pyspark.sql import SparkSession

# Classic: driver JVM lives in this process (or this cluster's driver node)
classic = SparkSession.builder.master("local[2]").getOrCreate()
print(type(classic).__module__)          # pyspark.sql.session

# Connect: this process is only a client; the driver runs behind the endpoint
# (requires a running Spark Connect server, e.g. sbin/start-connect-server.sh)
remote = SparkSession.builder.remote("sc://localhost:15002").getOrCreate()
print(type(remote).__module__)           # pyspark.sql.connect.session
remote.range(5).count()                  # plan sent over gRPC, result streamed back as Arrow
# remote.sparkContext                    # raises: not supported in Spark Connect
```

The design reason for Spark Connect: in classic mode user code shares a JVM with the driver, so a client bug (or a malicious user on a shared cluster) can crash or inspect everyone's driver, and the client must match the server's Spark version exactly. Connect decouples them: the client sends unresolved logical plans, the server analyses and runs them. That is also why everything that needs the JVM directly (`sparkContext`, RDDs, `_jvm`) disappears.

---

## 9. Deployment modes (client vs cluster)

The **deploy mode** decides *where the driver runs*.

```
CLIENT MODE                                CLUSTER MODE
+-----------------+                        +-----------------+
| Submitting host |                        | Submitting host |   (exits / just monitors)
|  DRIVER (JVM +  |                        +--------+--------+
|  python proc)   |                                 | submit
+--------+--------+                        +--------v--------+
         | RPC (needs inbound from          |  Cluster node   |
         | executors to driver!)            |  DRIVER         |
+--------v--------+                        +--------+--------+
|   Executors     |                        |   Executors     |
+-----------------+                        +-----------------+
```

| Aspect | Client | Cluster |
|--------|--------|---------|
| Driver location | Submitter machine (laptop, edge node, notebook server) | A node/container inside the cluster |
| Interactivity | Yes: REPL, notebooks, `spark-shell`, `pyspark` | No (batch only; no interactive shells) |
| Driver stdout/logs | Local terminal | Cluster logs (`yarn logs -applicationId ...`, `kubectl logs`) |
| Network | Executors must reach the driver (`spark.driver.host`, `spark.driver.port`, `spark.blockManager.port`): firewalls/NAT problems | Driver is colocated with executors: low latency |
| Failure of submitter | Application dies | Job continues; YARN can retry the AM (`spark.yarn.maxAppAttempts`) |
| Result collection | Fast to local machine | Needs write-out / logs |
| Typical use | Dev, exploration, notebook | Production `spark-submit`, scheduled jobs |
| Resources for driver | Local machine (`--driver-memory` still applies to local JVM) | Cluster allocates (`--driver-cores`, `--driver-memory`) |

```bash
# Production batch (waitAppCompletion=false: the client returns right after submission)
spark-submit --master yarn --deploy-mode cluster \
  --driver-memory 8g --driver-cores 2 \
  --conf spark.yarn.submit.waitAppCompletion=false \
  s3://bucket/jobs/etl.py --date 2025-01-31

# Interactive
pyspark --master yarn --deploy-mode client
```

**How to choose.** The deciding question is "where should the single most fragile, chattiest process live?" The driver exchanges messages with every executor for the whole run (task launches, heartbeats, status, results, broadcast pieces). Put it next to the executors (cluster mode) for anything unattended; put it next to a human (client mode) only when someone needs an interactive prompt, and accept that the network path from executors back to that machine is now on the critical path.

```mermaid
sequenceDiagram
    participant U as spark-submit client
    participant RM as Cluster manager
    participant D as Driver
    participant E as Executors
    U->>RM: submit app (cluster mode)
    RM->>D: start driver container
    D->>RM: request executors
    RM->>E: launch executors
    E->>D: register, heartbeat
    D->>E: tasks
    E->>D: task status and results
    D->>RM: application finished
```

### Databricks mapping

- **Notebook / interactive cluster**: behaves like client mode with the driver node *in the cluster* (the notebook REPL runs on the driver node). There is no "submitter laptop".
- **Jobs**: the driver is a cluster node too; the workflow service plays the role of the submitter. You cannot choose deploy mode; `spark-submit` task type exists for JARs/Python files but is restricted (not supported on UC shared/serverless).
- **Databricks Connect**: a Spark Connect client on your laptop; the *driver stays in the cluster*, only the logical plan and results (Arrow batches) cross the wire. This removes the executors-to-client network requirement of classic client mode.

### Client-mode gotchas

- Driver behind NAT: set `spark.driver.host` (advertised) and `spark.driver.bindAddress`; fix ports with `spark.driver.port` and `spark.blockManager.port`.
- Driver memory settings via `SparkConf` inside code have no effect (JVM already started). Use `--driver-memory` or `spark-defaults.conf`.
- `--py-files`, `--files`, `--archives` semantic differences: in client mode local paths are read from the submitter; in cluster mode they are uploaded/distributed first.
- Python version/env mismatch: `PYSPARK_PYTHON` (executors) and `PYSPARK_DRIVER_PYTHON`; minor version mismatches cause `Python in worker has different version`.

---

## 10. Spark Web UI

Default port 4040 on the driver (4041, 4042 ... if taken; `spark.ui.port`). After completion, the **History Server** (`spark.history.fs.logDirectory`, requires `spark.eventLog.enabled=true`, `spark.eventLog.dir`) replays event logs. On Databricks, access via the cluster's **Spark UI** tab (live and after termination for ~30 days).

### Tabs

| Tab | What to look at |
|-----|-----------------|
| **Jobs** | One row per action: duration, stages succeeded/total (`skipped`), tasks. Event timeline shows executor add/remove and job overlap. DAG viz per job. |
| **Stages** | Per-stage: tasks, input/output, shuffle read/write, spill (memory/disk), GC time. **Summary metrics quantiles** (min/25/median/75/max) across tasks reveal skew. Task table sorted by duration. |
| **Storage** | Cached RDDs/DataFrames: storage level, fraction cached, size in memory/disk. Fraction < 100 % = eviction. |
| **Environment** | Effective configs, classpath, system props: verify your config actually applied. |
| **Executors** | Per-executor memory, disk, cores, active/failed tasks, GC time, shuffle I/O, thread dumps (recent versions also offer a flame-graph view), driver row included. |
| **SQL / DataFrame** | One entry per query execution. Click for the physical-plan DAG annotated with metrics. |
| **Structured Streaming** | Input rate, process rate, batch duration, state rows (when streaming queries are active). |
| **JDBC/ODBC Server** | Thrift server sessions/queries. |

### Reading a Stage page

```
Summary Metrics for 200 Completed Tasks
Metric            Min    25th   Median  75th   Max
Duration          0.4 s  0.6 s  0.7 s   0.9 s  7.2 min   <-- one straggler = skew
Shuffle Read Size 5 MB   6 MB   6 MB    7 MB   3.9 GB    <-- confirms key skew
Spill (memory)    0      0      0       0      24 GB     <-- straggler spilled
GC Time           0.0 s  ...                   3.1 min   <-- memory pressure
```

Diagnostic patterns:

| Symptom | Likely cause | Where to confirm |
|---------|--------------|------------------|
| Max task >> median, Shuffle Read max >> median | Data skew on join/group key | Stages -> Summary Metrics |
| Many tiny tasks (~10-50 ms each), huge scheduler delay | Too many partitions / small files | Stages -> tasks count, Scheduler Delay column |
| Spill (disk) large | Partitions too big for execution memory | Stage page, SQL tab "spill size" |
| GC time > 10 % of task time | Heap pressure, too many objects (Python UDF rows, wide rows), cache pressure | Executors tab |
| Stage "skipped" | Shuffle output reused | Jobs tab |
| Long gap between jobs on timeline | Driver-side work (collect, Python loop, file listing, planning) | Jobs timeline |
| Failed stage with `FetchFailedException` | Executor lost / spot reclaim / shuffle file lost | Stage failure reason, Executors tab dead executors |
| Input size >> expected, many files | No partition pruning or predicate pushdown | SQL tab `FileScan` node: "number of files read", "size of files read", "partition filters", "PushedFilters" |
| Task "Peak execution memory" huge | Hash aggregation/sort memory | Stage page extra columns |

### SQL tab essentials

In the plan graph, for each node check:

- `number of output rows` through the plan: where does cardinality explode (bad join key)?
- `FileScan`: `PartitionFilters`, `PushedFilters`, `DataFilters`, `ReadSchema` (column pruning), `number of files read`, `metadata time` (listing cost), `scan time`.
- `Exchange`: `shuffle bytes written`, `records`, `data size`, `number of partitions` (AQE `CustomShuffleReader`/`AQEShuffleRead` shows coalesced or skew-split reads).
- `SortMergeJoin` vs `BroadcastHashJoin` and AQE's `isFinalPlan=true` vs initial plan; AQE may flip a sort-merge join to a broadcast join at runtime.
- `WholeStageCodegen (n)` boxes: operators inside the box are fused; the number matches `explain codegen` ids.
- Photon on Databricks: nodes prefixed `Photon...` (e.g. `PhotonScan`, `PhotonGroupingAgg`); a non-Photon node in the middle (e.g. Python UDF, `ColumnarToRow`/`PhotonResultStage` transitions) signals fallback.

### Programmatic access

```python
sc = spark.sparkContext
tracker = sc.statusTracker()
print(tracker.getActiveJobsIds(), tracker.getActiveStageIds())

# REST API of the driver / history server (OSS)
#   GET http://<driver>:4040/api/v1/applications/<app-id>/stages
#   GET .../executors, .../sql
```

Log + UI hygiene: set `sc.setJobGroup(...)` / `setJobDescription(...)` so jobs are identifiable in the UI; on Databricks, `spark.sparkContext.setJobDescription("step: load dim_customer")` in notebooks also helps cost/perf attribution.

---

## Deep-dive Q&A

**Q1 (Intermediate). Why is Spark faster than MapReduce for a multi-stage pipeline, and is "it keeps data in memory" the right answer?**

Partly. The real reasons: (1) a general DAG replaces rigid map/reduce pairs, so a 10-step pipeline needs one job rather than a chain of jobs with HDFS writes between them; (2) narrow operators are pipelined within a stage without materialising intermediate results; (3) long-lived executor JVMs avoid per-task JVM startup; (4) Tungsten/codegen removes virtual-call and object overhead; (5) optional in-memory caching helps iterative workloads. Shuffles still write map output to local disk, so for a one-pass job with one shuffle the gap is much smaller than "100x".

**Q2 (Intermediate). You call `df.count()` twice on an uncached DataFrame built from a Parquet read plus a groupBy. How many jobs, and could a stage be skipped?**

At least two executions (one per action), and normally nothing is skipped: `count()` wraps the DataFrame in a new global aggregate, so each call is a new query that is planned from scratch with fresh shuffle dependencies, and the Parquet scan plus groupBy shuffle run twice. Stage skipping requires the *same* shuffle dependency to be reused, which happens when a later job reuses the same RDD or the same executed plan (for example `agg.collect()` twice on the same DataFrame object): the `MapOutputTracker` still knows where the map outputs are, so only the final stage re-runs. Even then it is opportunistic, not a cache: if the executor holding those shuffle files died or was scaled away without a shuffle service or shuffle tracking, the map stage re-runs. If you need reuse, `cache()` or write the result.

**Q3 (Intermediate). What is the difference between a job, a stage and a task? How many of each does `spark.read.parquet(p).groupBy("a").count().write.parquet(o)` create?**

One action (`write`) = one job (plus possibly small side jobs: file listing for >`spark.sql.sources.parallelPartitionDiscovery.threshold`=32 paths runs a distributed listing job; AQE query-stage materialisation counts are folded into the same SQL execution but appear as additional jobs). Stages: scan+partial aggregate (ShuffleMapStage, one task per input split), then final aggregate+write (ResultStage, one task per post-shuffle partition, 200 by default unless AQE coalesces). Roughly: 1 SQL execution, 1-2 jobs, 2 stages, `splits + shufflePartitions` tasks.

**Q4 (Advanced). Why does `df.select("nope")` fail immediately even though Spark is lazy?**

DataFrame construction runs the *analyzer* eagerly (`Dataset.ofRows` calls `qe.assertAnalyzed()`), which resolves column names, types and functions against the catalog. Laziness applies to *execution* (optimisation, planning, running tasks). Consequently schema errors surface at definition time, whereas data-dependent errors (ANSI cast overflow, divide by zero, corrupt record under FAILFAST, missing file at read time) surface at the action. Note that in Spark 3.x `spark.read.parquet("missing/")` throws immediately because path existence is checked when building the relation.

**Q5 (Advanced). A job has 2000 tasks in the last stage, 100 slots, and every task takes 2 s of compute but the stage takes 90 s. Explain, and what do you check?**

Ideal: 2000/100 = 20 waves x 2 s = 40 s. Observed 90 s means overhead: scheduler delay, task deserialisation, shuffle fetch wait, or a few stragglers. Check Stage page columns Scheduler Delay, Task Deserialization Time, Shuffle Read Blocked Time, and quantiles. Tiny tasks mean per-task overhead (tens of ms for serialization, launch, result handling) dominate; fix by coalescing partitions (AQE `spark.sql.adaptive.coalescePartitions.enabled`, advisory size `spark.sql.adaptive.advisoryPartitionSizeInBytes`=64MB) or fewer, larger input splits. Also check that executors were all alive during the stage (dynamic allocation ramp-up) via the Jobs event timeline.

**Q6 (Intermediate). Client vs cluster mode: your `spark-submit --deploy-mode client` job from a laptop hangs at "Registered executor" then times out. Why?**

In client mode executors connect back to the driver on the laptop (`spark.driver.host:spark.driver.port`, and block manager ports). NAT, VPN or firewalls block inbound traffic, so executors cannot register/fetch broadcast and results. Fixes: run in cluster mode, run the client on an edge node inside the network, or set `spark.driver.host`/`spark.driver.bindAddress`/fixed ports with the right firewall rules. Modern alternative: Spark Connect / Databricks Connect, where only the client opens an outbound gRPC connection.

**Q7 (Intermediate). What does `SparkSession.builder.config("spark.executor.memory", "16g").getOrCreate()` do in a notebook where a session already exists?**

Nothing for that setting. `getOrCreate()` returns the existing session; builder options are applied to the session's runtime SQL conf where possible, but a launch-time resource config cannot change a running executor set. In PySpark you may see a warning that some configuration may not take effect. Set cluster-level confs in the cluster/spark-submit definition. On Databricks set them in the cluster's Spark config (applied at start-up).

**Q8 (Advanced). Explain what Exchange/BroadcastExchange mean as stage boundaries and why a broadcast join produces a separate job.**

`ShuffleExchangeExec` splits stages: the map side writes shuffle files, the reduce side reads them. `BroadcastExchangeExec` materialises the build side by executing its child as its own Spark job (`relationFuture` runs in a thread pool on the driver), collects the result to the driver as `HashedRelation`, then broadcasts through the `TorrentBroadcast`. Therefore a `BroadcastHashJoin` shows a broadcast job before the main stage, the build side has to fit in driver memory (and 8 GB hard limit for the broadcast relation / 512M rows), and timeouts apply (`spark.sql.broadcastTimeout` = 300 s).

**Q9 (Advanced). Two actions on a DataFrame that uses `F.rand()` return different results. Is `cache()` enough to make results stable? What can go wrong on executor loss?**

`cache()` makes the second action reuse materialised blocks, so values appear stable *while the blocks exist*. If an executor is lost or blocks evicted (`MEMORY_ONLY`/memory pressure), partitions are recomputed from lineage with a fresh `rand()` draw (seeded by partition index only if you pass a seed; even then a changed partition layout changes results), silently producing different data. For stability: pass an explicit seed (still sensitive to partitioning), use `checkpoint()` (reliable storage), or persist by writing to a table. This is also why non-deterministic operators before a shuffle can cause inconsistent retries (Spark marks such RDDs "indeterminate" and may fail/re-run whole downstream stages, SPARK-23207).

**Q10 (Intermediate). `spark.sql.shuffle.partitions=200` and 10 TB shuffle. What happens, and what is the modern approach?**

Each reduce task handles ~50 GB: spills, OOM, long tail, shuffle fetch failures. Old advice: set partitions ~ shuffle size / 128-200 MB manually, per job. Modern: enable AQE (default on since 3.2), set `spark.sql.shuffle.partitions` high (or leave `spark.sql.adaptive.coalescePartitions.initialPartitionNum` large) and let AQE coalesce small partitions to `advisoryPartitionSizeInBytes` (64 MB default) and split skewed ones. On Databricks, `spark.sql.shuffle.partitions` defaults to `auto` for some compute types (auto-optimized shuffle), which picks the count from stage sizes. Note that AQE can coalesce *down* but not up beyond the initial number, so a too-small initial value still hurts.

**Q11 (Advanced). Why can't you use `spark.sparkContext.parallelize` or `df.rdd` on a Databricks shared (standard access mode) cluster or serverless?**

These run via Spark Connect style isolation: user code runs in a sandboxed client process and the driver JVM is not exposed. Direct JVM/SparkContext access (`sc._jvm`, `df.rdd`, RDD API, `sc.broadcast`, `spark.sparkContext.hadoopConfiguration`) is blocked for security isolation between users under Unity Catalog. Use DataFrame API, `mapInPandas`/`mapInArrow`, `applyInPandas`, SQL, and `spark.range` instead of `parallelize`. Dedicated (single-user) access mode clusters still allow RDD/`sparkContext`.

**Q12 (Advanced). Describe how a task failure vs executor loss vs fetch failure is handled and how the three retry settings differ.**

Task failure (exception, OOM): `TaskSetManager` retries the task up to `spark.task.maxFailures` (4) on possibly another executor, then fails the stage/job. Executor loss: its running tasks are rescheduled (when the cluster manager reports the loss was not caused by the application, e.g. preemption, the failure is not counted toward `spark.task.maxFailures`), and its shuffle files are lost unless an external shuffle service/remote shuffle storage exists. Fetch failure: reducer cannot fetch map output, so the DAGScheduler marks the map output unavailable, re-runs the necessary map tasks (stage resubmission), and the reduce stage retries; limit `spark.stage.maxConsecutiveAttempts` (4). Excluding bad nodes: `spark.excludeOnFailure.enabled` (3.1+; formerly `spark.blacklist.enabled`). Whole-application retry (YARN AM) is `spark.yarn.maxAppAttempts`.

**Q13 (Intermediate). In what order should you read the SQL tab, Stages tab and Executors tab when a query is slow?**

SQL tab first for *where* time goes at operator level and which plan was chosen (join strategies, pushdown, row counts). Then the Stages tab for the stage(s) behind the slow operator: task quantiles for skew, spill, GC, shuffle read, scheduler delay. Finally the Executors tab for systemic issues: dead executors, GC, uneven task distribution, memory. Jobs timeline helps for driver-side gaps between jobs.

**Q14 (Advanced). What is the 'speculative' interplay with non-idempotent side effects such as foreach writing to an external DB?**

With `spark.speculation=true` (default false), slow tasks are duplicated; both may run `foreach` code, so side effects execute twice (the output committer protects only file outputs written through Hadoop committers). Retries have the same effect. Make sinks idempotent (upsert by key, transaction id from `TaskContext.get().partitionId()` plus batch id) or disable speculation for such jobs. Speculation is tuned with `spark.speculation.interval`, `spark.speculation.multiplier` (how many times slower than the median a task must be) and `spark.speculation.quantile` (fraction of tasks that must finish first); the defaults have changed across releases, so read them from the configuration page for your version.

**Q15 (Intermediate). How does `local[*]` differ from a real cluster in terms of bugs that only show up at scale?**

Single JVM: no serialization of closures between processes in some paths (though tasks are still serialised in local mode), no real network shuffle, no memory overhead outside heap, one filesystem (relative paths always resolve), `spark.task.maxFailures` = 1, no separate Python worker lifecycle differences. Bugs that hide: non-serialisable captured objects (usually still caught), reading local files that exist only on the driver, `foreach` writes to driver-local files, driver-only temp dirs, skew (small data), OOM from overhead, and broadcast limits. Test with a small real cluster or `local-cluster[2,1,1024]` (internal test master).

**Q16 (Advanced). How does Spark decide the number of partitions when reading a directory of 10,000 x 5 MB Parquet files vs 10 x 5 GB?**

For file sources `FilePartition.maxSplitBytes` = `min(maxPartitionBytes (128 MiB), max(openCostInBytes (4 MiB), totalBytesWithOpenCost / minPartitionNum))`. Files are split (if splittable: Parquet row groups, uncompressed CSV, bzip2; gzip is not splittable) into chunks and then bin-packed into partitions up to that size, adding `openCostInBytes` per file. 10,000 x 5 MB: each file costs 9 MB effective, so ~14 files per partition -> ~700 tasks, plus a long listing phase (driver metadata time) and per-file open cost; 10 x 5 GB: ~40 splits per file -> 400 tasks of 128 MB. Fix for small files: compaction (Delta `OPTIMIZE`), larger `maxPartitionBytes`, auto-compaction on write.

**Q17 (Advanced). Why do RDD `PythonRDD` and DataFrame operations differ in cost for Python code, and what do `mapInPandas`/Arrow change?**

Python lambdas on RDDs (and classic row-at-a-time Python UDFs) move each row JVM -> pickle -> Python worker -> pickle -> JVM, so serialisation dominates. DataFrame built-ins execute in JVM/Photon with no Python at all. Arrow-based paths (`mapInPandas`, `mapInArrow`, pandas UDFs, `applyInPandas`) move columnar batches (`spark.sql.execution.arrow.maxRecordsPerBatch` = 10000) so overhead amortises, typically several-fold faster than row UDFs, but still slower than native expressions, and each worker needs Python memory counted in overhead. Details in Module 03.

## Worked examples

### Example 1: Trace a job through plans and stages

```python
from pyspark.sql import SparkSession, functions as F

spark = (SparkSession.builder.master("local[4]")
         .config("spark.sql.shuffle.partitions", "8")
         .config("spark.sql.adaptive.enabled", "false")   # keep plan static for the demo
         .getOrCreate())

orders = spark.range(0, 1_000_000).select(
    F.col("id").alias("order_id"),
    (F.col("id") % 1000).alias("customer_id"),
    (F.rand(seed=7) * 100).alias("amount"))
customers = spark.range(0, 1000).select(
    F.col("id").alias("customer_id"),
    F.when(F.col("id") % 2 == 0, "EU").otherwise("US").alias("region"))

result = (orders.filter("amount > 10")
          .join(customers, "customer_id")              # small side -> broadcast
          .groupBy("region").agg(F.sum("amount").alias("revenue")))

result.explain("extended")
result.collect()
```

What happens:

1. Parsed/analyzed plans: `Aggregate -> Join -> Filter -> Project -> Range` resolved against generated attributes (`customer_id#12L`).
2. Optimizer and planner: the `customers` side is estimated at roughly 1000 rows x a few dozen bytes, far below `spark.sql.autoBroadcastJoinThreshold` (10 MB), so the planner picks `BroadcastHashJoin`; the filter stays below the join (it can't be pushed into `Range`, and it depends on a non-deterministic `rand`, which limits reordering); unused columns such as `order_id` are pruned by `Project`.
3. Physical plan (abridged):

```
HashAggregate(keys=[region], functions=[sum(amount)])
+- Exchange hashpartitioning(region, 8)                       <- stage boundary #1
   +- HashAggregate(keys=[region], functions=[partial_sum(amount)])
      +- Project [amount, region]
         +- BroadcastHashJoin [customer_id], [customer_id], Inner, BuildRight
            :- Filter (amount > 10.0)
            :  +- Project [..., rand(7) AS amount]
            :     +- Range (0, 1000000, step=1, splits=4)
            +- BroadcastExchange HashedRelationBroadcastMode     <- separate broadcast job
               +- Project [id AS customer_id, CASE ... AS region]
                  +- Range (0, 1000, step=1, splits=4)
```

4. Execution: Job 0 (broadcast build: 4 tasks, result collected to driver and broadcast), Job 1 with Stage A (4 tasks, whole-stage-codegen over range->filter->join->partial agg, writes shuffle files) and Stage B (8 tasks, merges partial sums, `collect`). The Spark UI SQL tab shows `number of output rows` after the filter ~ 900k and the two-row result.

Takeaways: the 4 scan tasks come from `Range splits=4` (= `local[4]` default parallelism); the 8 reduce tasks from `spark.sql.shuffle.partitions`; only one shuffle exists because the join was broadcast; with 2 regions, at least 6 of the 8 reduce tasks process no data (a hint that 8 is wasteful and AQE would coalesce them). The general lesson: the number of distinct grouping keys caps useful parallelism after a shuffle, no matter how many partitions you configure.

### Example 2: Fix a driver OOM and a driver-side gap

Symptom: nightly job on Databricks fails with `java.lang.OutOfMemoryError` on the driver after "collect" in a step that builds a lookup dict from a 40M-row dimension; another step spends 6 minutes between jobs with zero tasks running.

```python
# BEFORE
from pyspark.sql import functions as F

dim = spark.table("main.sales.dim_product")                     # 40M rows
lookup = {r["sku"]: r["category"] for r in dim.collect()}        # driver OOM, slow
events = spark.table("main.sales.events")

@F.udf("string")
def cat(sku): return lookup.get(sku)                              # lookup pickled in every task

out = events.withColumn("category", cat("sku"))
```

Why it breaks: `collect()` serialises 40M rows to the driver (`spark.driver.maxResultSize` 1g default may abort first with `Total size of serialized results ... is bigger than`); the dict is pickled into the UDF closure and shipped with every task set.

```python
# AFTER: treat the lookup as data and let the engine join
dim_slim = dim.select("sku", "category")                          # prune before joining
out = events.join(dim_slim, "sku", "left")                        # planner/AQE pick the strategy

# Only if you *know* the pruned dim is small (tens to a few hundred MB in memory):
# out = events.join(F.broadcast(dim_slim), "sku", "left")
```

Avoid deciding the strategy with a `dim_slim.count()` pre-check: it is an extra full job, and AQE already does this better by measuring the actual size of the join sides after their map stages finish and switching a planned sort-merge join to a broadcast join when one side turns out small (`spark.sql.adaptive.autoBroadcastJoinThreshold`, which defaults to the value of `spark.sql.autoBroadcastJoinThreshold`). The 6-minute gap was driver-side: Python loop building the dict plus `spark.read` over 80k tiny files listing from the driver. The listing shows as a gap in the Jobs timeline; fix by compacting files (`OPTIMIZE`) and using Delta (listing replaced by transaction log).

### Example 3: Verify laziness and caching in the UI

```python
import time
from pyspark.sql import functions as F

df = (spark.range(0, 50_000_000)
        .withColumn("bucket", F.col("id") % 500)
        .groupBy("bucket").agg(F.sum("id").alias("s")))

def timed(label, f):
    t = time.time(); r = f(); print(f"{label}: {time.time()-t:.2f}s"); return r

timed("count #1", df.count)           # full recompute: scan + aggregation shuffle
timed("count #2", df.count)           # full recompute again: count() plans a new query
timed("collect #1", df.collect)       # full recompute
timed("collect #2", df.collect)       # same executed plan: map stage usually "skipped"
df.cache()
timed("cache materialise", df.count)  # computes once more and fills the cache
timed("count #3 (cached)", df.count)  # InMemoryTableScan: the 50M-row aggregation is not redone
print(df.storageLevel)                # e.g. StorageLevel(True, True, False, True, 1) = disk+memory, deserialized
df.unpersist()
```

In the UI: the Jobs tab shows each `count` re-running the big stage, while the second `collect` shows the map stage as skipped. The Storage tab lists the cached relation with a size of tens of KB (500 rows). After `unpersist()` the entry vanishes. The cached count is fast because the cached relation is *post-aggregation*: caching after the expensive step and before the result is reused is what pays off. Caching the raw 50M-row input instead would cost memory and still redo the aggregation every time.

## Cheat sheet

| Area | Item | Value / Command |
|------|------|-----------------|
| Entry point | Create session | `SparkSession.builder.appName("x").getOrCreate()` |
| Entry point | Spark Connect | `SparkSession.builder.remote("sc://host:15002").getOrCreate()` |
| Plans | Show all plans | `df.explain("extended")` / `"formatted"` / `"cost"` / `"codegen"` |
| RDD | Lineage | `rdd.toDebugString()` |
| RDD | Partition count | `rdd.getNumPartitions()` / `df.rdd.getNumPartitions()` |
| Parallelism | Default shuffle partitions | `spark.sql.shuffle.partitions` = 200 |
| Parallelism | RDD default | `spark.default.parallelism` (total cores; min 2) |
| Input splits | Max partition bytes | `spark.sql.files.maxPartitionBytes` = 128 MiB |
| Input splits | Open cost | `spark.sql.files.openCostInBytes` = 4 MiB |
| Memory | Driver / Executor heap | `spark.driver.memory` 1g / `spark.executor.memory` 1g |
| Memory | Overhead | `spark.executor.memoryOverhead` = max(10%, 384MiB) |
| Memory | Collect cap | `spark.driver.maxResultSize` = 1g |
| Resilience | Task retries | `spark.task.maxFailures` = 4 |
| Resilience | Speculation | `spark.speculation` = false |
| Resilience | Excluding nodes | `spark.excludeOnFailure.enabled` (false) |
| Scheduling | Scheduler mode | `spark.scheduler.mode` = FIFO (or FAIR) |
| Scheduling | Locality wait | `spark.locality.wait` = 3s |
| Join | Auto broadcast | `spark.sql.autoBroadcastJoinThreshold` = 10MB; timeout `spark.sql.broadcastTimeout` = 300s |
| AQE | Enabled | `spark.sql.adaptive.enabled` = true (3.2+) |
| UI | Port / history | `spark.ui.port` 4040; `spark.eventLog.enabled`, `spark.eventLog.dir` |
| Submit | YARN cluster | `spark-submit --master yarn --deploy-mode cluster ...` |
| Submit | K8s | `--master k8s://https://<api>:443 --conf spark.kubernetes.container.image=...` |
| Debug | Job labelling | `sc.setJobGroup(id, desc)`; `sc.setJobDescription(desc)` |
| Deprecated | Mesos | Deprecated 3.2, removed 4.0 |
| Deprecated | Standalone `start-slave.sh` | renamed `start-worker.sh` (3.1+) |

## Quiz

**1.** Which component splits an RDD lineage into stages?
A. TaskScheduler  B. DAGScheduler  C. SchedulerBackend  D. BlockManager

**2.** Which of these triggers a Spark job?
A. `df.filter(...)`  B. `df.cache()`  C. `df.count()`  D. `df.printSchema()`

**3.** What delimits a stage?
A. Every transformation  B. Every shuffle (wide) dependency  C. Every cached RDD  D. Every action only

**4.** In client mode, the driver runs:
A. On a cluster worker chosen by the cluster manager  B. On the submitting machine  C. Inside the ApplicationMaster only  D. On the history server

**5.** With 6 executors x 4 cores, `spark.task.cpus=2`, how many concurrent task slots exist?
A. 24  B. 12  C. 6  D. 48

**6.** Which cluster manager was removed in Spark 4.0?
A. YARN  B. Kubernetes  C. Mesos  D. Standalone

**7.** A stage shows "skipped" in the UI. Why?
A. It failed  B. Its shuffle output from an earlier job was reused  C. It had zero tasks by AQE  D. It was cached in memory

**8.** Which is true about `SparkSession.builder.config("spark.executor.memory","8g").getOrCreate()` when a session exists?
A. Executors restart with 8g  B. The setting does not resize running executors  C. It raises an error  D. It only applies to the driver

**9.** Which transformation is narrow?
A. `reduceByKey`  B. `groupByKey`  C. `coalesce(2)` (no shuffle)  D. `distinct`

**10.** A single task takes 20x the median and shuffle read is 30x the median. Most likely cause?
A. Network outage  B. Data skew on the key  C. Too many executors  D. Python version mismatch

### Quiz answers

<details markdown="1">
<summary>Show answers</summary>

1. **B**. The DAGScheduler cuts the graph at shuffle dependencies and creates stages; TaskScheduler schedules task sets.
2. **C**. `count()` is an action; the others are lazy or metadata-only.
3. **B**. Stages are separated by shuffle (ShuffleDependency) boundaries.
4. **B**. Client mode runs the driver in the submitting process.
5. **B**. 6 x (4 / 2) = 12 concurrent tasks.
6. **C**. Mesos was deprecated in 3.2 and removed in 4.0.
7. **B**. Existing shuffle map output was reused, so the map stage did not need to re-run.
8. **B**. Launch-time resource configs cannot change a running application's executors.
9. **C**. `coalesce` without shuffle merges partitions through a narrow many-to-one dependency.
10. **B**. A max far above the median in both duration and shuffle read size is classic key skew.

</details>

## Scenario-based problems

### Scenario 1: Slow report over millions of small files

**Situation.** A Databricks job reads `s3://lake/raw/clicks/` (Parquet, hive-partitioned by `dt` and `hour`, 3 years of data, 4.2 million files averaging 2 MB, 8 TB total). A daily report filters `dt = '2025-01-31'` and sums by `campaign_id`. It takes 45 minutes, 35 of which show no running tasks. The UI shows 40,000 tasks in the scan stage, each ~100 ms.

Starter code:

```python
clicks = spark.read.parquet("s3://lake/raw/clicks/")
report = (clicks.filter(F.col("dt") == "2025-01-31")
                .groupBy("campaign_id").agg(F.count("*").alias("clicks")))
report.write.mode("overwrite").saveAsTable("main.rpt.daily_clicks")
```

**Task.** Diagnose why driver time is high and tasks are tiny, and rewrite for ~1 minute runtime without changing source data layout permanently (but you may add a pipeline step).

<details markdown="1">
<summary>Solution</summary>

**Diagnosis.**
- 35 min of idle = driver-side file listing/inference. Reading a raw hive-partitioned Parquet path means `InMemoryFileIndex` lists the *whole tree* (millions of objects) to discover partitions, even though partition pruning later discards most. The listing is a parallel job above `spark.sql.sources.parallelPartitionDiscovery.threshold` but still seconds-to-minutes per million objects on S3.
- Tiny tasks = small files: 2 MB files each costing `openCostInBytes` (4 MiB) -> packing roughly 20 files per partition, but across even one day (e.g. 24 hours x ~5,000 files) it creates thousands of tasks with per-task overheads dominating.

**Fixes (layered).**
1. Do not let Spark list everything: point at the partition directory, or better use a table (Delta/UC) so partition pruning and file skipping come from the transaction log.
2. Compact: `OPTIMIZE` (Delta) or a daily compaction job to ~128 MB-1 GB files.
3. Reduce the open cost for remaining small files by letting AQE and bigger `maxPartitionBytes` pack them.

```python
from pyspark.sql import functions as F

# Option A (immediate): restrict the listing with basePath + explicit partition path
day = "2025-01-31"
clicks = (spark.read
          .option("basePath", "s3://lake/raw/clicks/")
          .parquet(f"s3://lake/raw/clicks/dt={day}/"))   # lists 24 dirs, not 1000+ days

report = clicks.groupBy("campaign_id").agg(F.count("*").alias("clicks"))
report.write.mode("overwrite").saveAsTable("main.rpt.daily_clicks")

# Option B (durable): convert once to Delta and compact
spark.sql("CONVERT TO DELTA parquet.`s3://lake/raw/clicks/` PARTITIONED BY (dt STRING, hour STRING)")
spark.sql("OPTIMIZE delta.`s3://lake/raw/clicks/` WHERE dt = '2025-01-31'")
# subsequent reads: transaction-log based file listing; no object-store tree walk
```

On OSS Spark also consider `spark.sql.files.maxPartitionBytes=256m` for the compaction-less case and `spark.sql.files.openCostInBytes=1m`... but check results in the Stages tab (target tasks ~100-300 MB input each). Expected: listing drops from ~35 min to seconds; tasks drop from 40k to a few hundred.

</details>

### Scenario 2: Driver OOM from a "small" collect

**Situation.** An engineer builds a per-customer config dict for a mapping step: `cfg = {r.id: r.cfg for r in spark.table("main.core.customers").collect()}`. Customers grew from 50k to 60M rows (~25 GB). The cluster has a 16 GB driver and the job now dies with `OutOfMemoryError: Java heap space` / `Total size of serialized results ... is bigger than spark.driver.maxResultSize`. The mapping function is applied to a 2B-row fact table.

Starter code:

```python
cfg = {r["id"]: r["cfg"] for r in spark.table("main.core.customers").collect()}

def apply_cfg(cid, amount):
    c = cfg.get(cid)
    return amount * (1 + c["fee_rate"]) if c else amount

apply_udf = F.udf(apply_cfg, "double")
facts = spark.table("main.core.fact_sales")
out = facts.withColumn("net", apply_udf("customer_id", "amount"))
```

**Task.** Rewrite so nothing large is collected, no Python UDF is needed, and it scales. State what you would monitor.

<details markdown="1">
<summary>Solution</summary>

**Why it fails.** `collect()` pulls all 60M rows through the driver as pickled Rows (heap blowup plus `maxResultSize` cap), then the dict is pickled into every task closure (hundreds of MB to GB per task set, broadcast of a closure is not used for UDF closures that big). Then each row crosses JVM <-> Python.

**Rewrite: treat configuration as data and join.**

```python
from pyspark.sql import functions as F

customers = (spark.table("main.core.customers")
             .select("id", F.col("cfg.fee_rate").alias("fee_rate")))   # prune to needed field

facts = spark.table("main.core.fact_sales")

out = (facts.join(customers, facts.customer_id == customers.id, "left")
            .withColumn("net", F.col("amount") * (1 + F.coalesce(F.col("fee_rate"), F.lit(0.0))))
            .drop("id", "fee_rate"))
```

- `customers` projected to two columns is 60M x ~16 B ~ 1 GB: above the 10 MB auto-broadcast threshold, so Spark plans a sort-merge join (shuffling both sides). That is fine for 2B rows; AQE will coalesce/skew-split. If you want broadcast, the relation would be ~1-2 GB in memory on every executor and driver: possible with `F.broadcast` and large driver/executor memory, but SMJ or a shuffle-hash join (`/*+ SHUFFLE_HASH(c) */`) is the safer default at this size.
- No Python worker, so Photon can vectorise the whole plan.

**Monitor:** SQL tab join node (SortMergeJoin, `Exchange` data size, spill), Stages tab skew metrics (hot `customer_id`, e.g. null or a default id), driver heap in Executors tab (should be flat now). If skew on a few customers: AQE skew join (`spark.sql.adaptive.skewJoin.enabled`, default true) handles it automatically for SMJ.

</details>

### Scenario 3: Client-mode submit times out over VPN

**Situation.** A PySpark app runs on an on-prem Spark 3.5 standalone cluster. Developers run `spark-submit --deploy-mode client` from laptops over VPN; executors register and then tasks fail with `Connection timed out: /10.8.4.17:41233` and `Failed to connect to ...` for block manager traffic. Running the same command from an edge node works. 

**Task.** Explain the cause and give two durable fixes.

<details markdown="1">
<summary>Solution</summary>

**Cause.** In client mode the driver lives on the laptop; executors must open connections *to* the driver (RPC on `spark.driver.port`, block-manager `spark.blockManager.port`, plus the file server for `--py-files`). The VPN gives the laptop a NATed/dynamic address advertised as `spark.driver.host`; random ephemeral ports are blocked by the corporate firewall. The edge node is in the same network segment so it works.

**Fixes.**
1. Submit in cluster mode from CI/an edge node for anything beyond exploration (driver colocated with executors).
2. If client mode is needed: pin the advertised host and ports and open them.

```bash
spark-submit --master spark://master:7077 --deploy-mode client \
  --conf spark.driver.host=10.8.4.17 \
  --conf spark.driver.bindAddress=0.0.0.0 \
  --conf spark.driver.port=40000 \
  --conf spark.blockManager.port=40001 \
  --conf spark.port.maxRetries=16 \
  app.py
```
3. Longer term: adopt Spark Connect (`sc://host:15002`) so laptops only make an outbound gRPC connection and the driver stays in the cluster.

</details>

### Scenario 4: Spot executor loss and stage retries

**Situation.** An AWS Databricks job on spot workers (8 of 32 nodes reclaimed on average per 3-hour run) shows `FetchFailedException`, stages re-run multiple times, and the job takes 3x the on-demand time. Shuffle sizes are ~4 TB. Cost savings are being eaten by retries.

**Task.** Explain what is happening and recommend mitigations, with trade-offs.

<details markdown="1">
<summary>Solution</summary>

**What happens.** Shuffle map outputs live on executor local disks. When a spot node is reclaimed, its shuffle files vanish; downstream tasks get `FetchFailedException`; the DAGScheduler marks those map outputs lost and resubmits the *map tasks that produced them* (possibly the whole map stage if many executors vanish), which in turn may depend on earlier lost stages. Repeated reclamations during recompute cascade. Counting `spark.stage.maxConsecutiveAttempts` (4), the job can fail outright.

**Mitigations.**
- Keep the driver and a minimum number of workers on on-demand (Databricks: first_on_demand=1 driver, `availability: SPOT_WITH_FALLBACK`), so reclaim does not kill the driver (driver loss = job loss).
- Reduce shuffle exposure: fewer wide stages, pre-aggregate, filter early, broadcast small sides, use AQE.
- Use decommissioning (OSS: `spark.decommission.enabled=true`, `spark.storage.decommission.enabled`, `spark.storage.decommission.shuffleBlocks.enabled`, `spark.storage.decommission.rddBlocks.enabled`) to migrate shuffle blocks on a termination notice; Databricks handles spot termination notices with graceful decommissioning on supported runtimes.
- For the heaviest steps, run on on-demand workers or mix (e.g. 70/30), or use Databricks serverless jobs compute where capacity management is not yours.
- Checkpoint to Delta between expensive phases so a failure replays only the latest phase (trade-off: extra write cost and latency).
- Optionally, remote shuffle storage on platforms that support it.

Trade-off summary: spot saves 60-80 % of instance cost but adds variance; the break-even is when retry overhead stays below the discount. Measure with the Jobs timeline (executor removed events) and stage attempt counts.

</details>

### Scenario 5: Config not applied in a shared notebook

**Situation.** A data scientist sets `spark.conf.set("spark.executor.memory", "32g")` and `spark.conf.set("spark.sql.shuffle.partitions", 1000)` in a notebook, reruns a job, and sees no improvement for memory but a changed shuffle partition count. Another user on the same cluster says their `shuffle.partitions` is unchanged.

**Task.** Explain both observations and the correct approach.

<details markdown="1">
<summary>Solution</summary>

- `spark.executor.memory` is a static, launch-time application setting. Executors already exist with their JVM heap, so setting it at runtime either raises `Cannot modify the value of a Spark config` or is silently ignored depending on platform. It must be set in the cluster configuration (Databricks: cluster Spark config / node type choice; OSS: `spark-submit --executor-memory` or `spark-defaults.conf`) before start.
- `spark.sql.shuffle.partitions` is a runtime SQL conf, stored per `SparkSession`. Databricks notebooks each get their own session, sharing one SparkContext on the cluster. The setting affects only that notebook's session; the other user's session retains its own value (confirm with `spark.conf.get`). On shared clusters rely on cluster-level config or per-job settings; with AQE and `auto` shuffle partitions less manual tuning is needed.

Check effective values with `spark.sparkContext.getConf().getAll()` (static, classic compute only) vs `spark.conf.get(...)` (session), and the Environment tab.

</details>

## Trace a shuffle through a slow task

Suppose four map tasks each produce the same count of records. After a shuffle by customer, one reducer gets most records. In this simplified schedule each task handles one record per millisecond and all reducers run concurrently.

```python
from collections import Counter
partitions = [0] * 90 + [1] * 4 + [2] * 3 + [3] * 3
times = Counter(partitions)
print(sum(times.values()) / 4, max(times.values()))
```

```text
25.0 90
```

## Review questions

**1. Why does the stage wait 90 ms when the mean is 25?**

The next barrier needs all outputs. Three executors can sit idle while one finishes the dominant key.

**2. Will doubling the partition count split that customer?**

Equal keys still travel together. For an associative sum, first aggregate salted subkeys and then combine their partial sums.

**3. Why might a second action repeat the shuffle work?**

A lineage describes how to recompute results. Persist a reused intermediate and check actual materialization and eviction before assuming reuse.

## References

- Apache Spark documentation (overview, cluster overview, submitting applications, tuning, monitoring): https://spark.apache.org/docs/latest/
- Cluster Mode Overview: https://spark.apache.org/docs/latest/cluster-overview.html
- Submitting Applications: https://spark.apache.org/docs/latest/submitting-applications.html
- Running on Kubernetes: https://spark.apache.org/docs/latest/running-on-kubernetes.html
- Running on YARN: https://spark.apache.org/docs/latest/running-on-yarn.html
- Spark Configuration: https://spark.apache.org/docs/latest/configuration.html
- Web UI guide: https://spark.apache.org/docs/latest/web-ui.html
- Spark SQL Performance Tuning (AQE etc.): https://spark.apache.org/docs/latest/sql-performance-tuning.html
- Spark Connect overview: https://spark.apache.org/docs/latest/spark-connect-overview.html
- Databricks documentation home: https://docs.databricks.com/
- Papers: Zaharia et al., "Resilient Distributed Datasets: A Fault-Tolerant Abstraction for In-Memory Cluster Computing" (NSDI 2012); Zaharia et al., "Spark: Cluster Computing with Working Sets" (HotCloud 2010); Armbrust et al., "Spark SQL: Relational Data Processing in Spark" (SIGMOD 2015).
- Books: Chambers & Zaharia, *Spark: The Definitive Guide* (O'Reilly); Karau et al., *Learning Spark, 2nd ed.* (O'Reilly); Holden Karau & Rachel Warren, *High Performance Spark* (O'Reilly).
