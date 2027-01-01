# Module 04 — Transformations and Actions

> **TLDR:** Transformations lazily build a plan, actions run it, and every shuffle (`Exchange`) cuts a stage. Most Spark performance and correctness work comes down to placing shuffles, caches, checkpoints and partition counts on purpose.

## What you'll be able to do

- Classify any operator (RDD or DataFrame) as narrow or wide, and predict exactly where Spark will cut stage boundaries and insert `Exchange` nodes.
- Explain what each action actually triggers (`collect`, `take`, `show`, `count`, `foreach`, writes), and why `take(n)` and `collect()` have very different cost profiles.
- Choose a storage level deliberately, explain what the DataFrame cache really stores, and manage cache lifetime without leaking executor memory.
- Pick between reliable checkpoint, local checkpoint and cache for lineage truncation, and know the failure modes of each.
- Choose `coalesce` vs `repartition` vs `repartitionByRange` vs AQE coalescing, including the "coalesce(1) collapses upstream parallelism" trap.
- Distinguish global sort (`orderBy`/`sort`/RDD `sortBy`) from local sort (`sortWithinPartitions`, `SORT BY`) and know when each is correct.
- Use `sample`, `sampleBy`, `randomSplit` and `limit` correctly, including the non-obvious cost and determinism characteristics.

**Prerequisites:** Modules 01 (architecture, DAG, stages/tasks, lazy evaluation), 02 (DataFrame API) and 03 (Spark SQL, `EXPLAIN`). You should be comfortable reading a physical plan.

Related modules: [Spark fundamentals](01-spark-fundamentals.md), [DataFrames and Datasets](02-dataframes-and-datasets.md), [Spark SQL](03-spark-sql.md), [Performance tuning](05-performance-tuning.md), [Delta Lake](06-delta-lake.md), [Advanced Spark internals](15-advanced-spark-internals.md).

---

## The mental model

A Spark program has two kinds of calls:

- **Transformations** (`select`, `filter`, `join`, `groupBy`, `map`, `repartition`, ...) return a new DataFrame/RDD and do no work. They only extend a plan: a logical plan for DataFrames, a lineage graph for RDDs.
- **Actions** (`count`, `collect`, `show`, `take`, `write`, `foreach`, ...) ask for a result. The driver hands the plan to Catalyst (DataFrames) and then the DAGScheduler, which cuts it into **stages** at shuffle boundaries and runs one **task** per partition per stage.

Why lazy? Because seeing the whole plan before running anything lets Spark optimise across operators: push filters into the Parquet/Delta scan, prune unused columns, fuse a chain of projections into one generated function, pick a broadcast join from table statistics, and avoid materialising intermediate results at all. The price is that *every action re-runs the plan from the source* unless something (cache, checkpoint, reused shuffle files, a written table) lets it start later.

```mermaid
flowchart LR
    A["Transformations (lazy)"] --> B["Logical plan / lineage"]
    B --> C["Action called"]
    C --> D["Catalyst: optimise + physical plan"]
    D --> E["DAGScheduler: cut stages at shuffles"]
    E --> F["TaskScheduler: one task per partition"]
    F --> G["Result to driver or write to storage"]
```

A minimal demonstration of laziness:

```python
from pyspark.sql import SparkSession, functions as F

spark = SparkSession.builder.appName("lazy-demo").getOrCreate()

df = spark.range(1_000_000)                     # no job yet
evens = df.filter(F.col("id") % 2 == 0)         # no job yet
doubled = evens.withColumn("x", F.col("id") * 2)  # still no job (check the Spark UI: zero jobs)

print(doubled.count())                          # action -> one job runs now
```

```text
500000
```

Three questions answer most "why is this slow / wrong" investigations, and the rest of this module is organised around them:

1. **Where are the shuffles?** (Sections 1-3, 8, 9) They decide stage count, network and disk I/O, and skew exposure.
2. **What does each action recompute?** (Sections 4-7) They decide whether data is read once or many times, and whether non-deterministic columns stay stable.
3. **How many partitions, of what size?** (Sections 8-10) They decide parallelism, task overhead and output file sizes.

## 1. Narrow vs wide: the shuffle boundary

### The dependency model

Every RDD records how each of its partitions depends on its parent's partitions. Internally this is the `Dependency` class hierarchy:

| Class | Meaning | Example |
|---|---|---|
| `OneToOneDependency` (a `NarrowDependency`) | child partition *i* reads exactly parent partition *i* | `map`, `filter`, `mapPartitions` |
| `RangeDependency` (a `NarrowDependency`) | contiguous range of parent partitions maps to a range of child partitions | `union` |
| `NarrowDependency` (custom `getParents`) | child partition reads a *small, fixed* set of parent partitions | `coalesce(shuffle=false)`, `PartitionerAwareUnionRDD`, co-partitioned `join` |
| `ShuffleDependency` | child partition may read from *every* parent partition | `reduceByKey`, `groupByKey`, `repartition`, `sortByKey`, non-co-partitioned joins |

A **narrow** dependency lets the scheduler *pipeline* a chain of operators inside one task: for each input record, the whole chain runs before the next record is touched. No intermediate collection is materialised. A **wide** dependency forces a **shuffle**: the map side writes partitioned output to local disk, and the reduce side fetches those blocks over the network.

```
 Narrow chain (one stage, one task per partition)          Wide boundary (new stage)

 P0 --map--> filter --> flatMap --> P0'                 Stage 1 (map side)      Stage 2 (reduce side)
 P1 --map--> filter --> flatMap --> P1'                 T0 --write--+ +--read-- T0'
 P2 --map--> filter --> flatMap --> P2'                 T1 --write--+-+--read-- T1'
                                                        T2 --write--+ +--read-- T2'
   no data movement; pipelined per record                 every reduce task reads from every map task
```

**Stage rule:** the DAGScheduler cuts the graph at every `ShuffleDependency`. Each stage is a set of tasks, one per partition of the final RDD of that stage. A job with *k* shuffles in a linear chain has *k+1* stages (ignoring broadcast/subquery jobs and AQE re-planning; a join of two shuffled inputs has two map stages feeding one reduce stage).

**Why a shuffle must be a stage boundary.** A reduce task for key range *r* needs records from *every* map task. It cannot start until all map tasks have finished writing their output for *r*, so the shuffle is a barrier: the map side is materialised to local disk, registered with the driver's `MapOutputTracker`, and only then do reduce tasks launch. That materialisation also defines the unit of fault tolerance. If a reduce task fails, it re-fetches; if a map output file is lost (executor died), only the missing map tasks of the parent stage are re-run. Within a narrow chain no such barrier is needed, so Spark pipelines records through all operators in one task and never writes intermediate data.

```mermaid
flowchart LR
    subgraph S0["Stage 0 (map side)"]
        R["Scan"] --> F1["filter"] --> P1["select"] --> PA["partial agg"]
    end
    subgraph S1["Stage 1 (reduce side)"]
        FA["final agg"] --> W["write / collect"]
    end
    PA -- "shuffle write, then fetch" --> FA
```

### How this shows up in DataFrame plans

In the DataFrame/SQL world you do not see `ShuffleDependency` directly; you see `Exchange` operators in the physical plan. Every `Exchange` is a stage boundary (when AQE is on, it is a `ShuffleQueryStage` boundary).

```python
from pyspark.sql import SparkSession, functions as F

spark = SparkSession.builder.appName("m04").getOrCreate()

df = spark.range(0, 10_000_000).withColumn("k", F.col("id") % 100)

narrow = df.filter("id % 2 = 0").select((F.col("id") * 2).alias("x"), "k")
narrow.explain()
# == Physical Plan ==
# *(1) Project [(id * 2) AS x, k]
# +- *(1) Filter ((id % 2) = 0)
#    +- *(1) Project [id, (id % 100) AS k]
#       +- *(1) Range (0, 10000000, step=1, splits=8)
# -> a single whole-stage-codegen stage "(1)", no Exchange

wide = narrow.groupBy("k").agg(F.sum("x"))
wide.explain()
# HashAggregate(keys=[k], functions=[sum(x)])
# +- Exchange hashpartitioning(k, 200), ENSURE_REQUIREMENTS
#    +- HashAggregate(keys=[k], functions=[partial_sum(x)])      <- map-side combine
#       +- ... (narrow chain)
```

Exchange variants you will see:

| Exchange | Produced by |
|---|---|
| `hashpartitioning(cols, N)` | `groupBy`, `distinct`, joins (SMJ/SHJ), `repartition(N, cols)`, window `partitionBy` |
| `rangepartitioning(sortExprs, N)` | global `orderBy`, `repartitionByRange` |
| `RoundRobinPartitioning(N)` | `repartition(N)` without columns |
| `SinglePartition` | global `limit` mid-plan, window without `partitionBy`, `repartition(1)`, global aggregate final stage |
| `BroadcastExchange` | broadcast join build side (not a stage cut for the probe side; it is a separate job/stage for the build side) |

### What a shuffle physically does (sort-based shuffle)

1. **Map side.** Each map task writes *one data file and one index file* (`shuffle_<id>_<mapId>_0.data` / `.index`). Records are partitioned by the target reduce partition; the index file stores offsets. Writers (`SortShuffleManager` picks one):
   - `BypassMergeSortShuffleWriter` — if no map-side combine and reduce partitions <= `spark.shuffle.sort.bypassMergeThreshold` (default `200`): one temp file per reducer, concatenated at the end.
   - `UnsafeShuffleWriter` (serialized/Tungsten sort) — used when the serializer supports relocation (Kryo, or Spark SQL's `UnsafeRow` path), no map-side aggregation, and < 16,777,216 partitions. Sorts serialized records by partition id only.
   - `SortShuffleWriter` — the general fallback (uses `ExternalSorter`, supports map-side combine and spilling).
2. **Reduce side.** `ShuffleBlockFetcherIterator` fetches blocks; limits in flight are governed by `spark.reducer.maxSizeInFlight` (default `48m`) and `spark.reducer.maxReqsInFlight`. Fetch failures trigger stage re-submission (`FetchFailedException`).
3. **Shuffle files outlive the stage.** They are kept until the driver-side `ContextCleaner` drops the `ShuffleDependency` (GC-driven) or the application ends. This is why a re-used DataFrame shows a **"skipped stage"** in the UI: the map output is still registered with the `MapOutputTracker`, so downstream jobs reuse it. It is also why a long-lived driver with many shuffles can fill executor local disks.
4. **External shuffle service / dynamic allocation.** `spark.shuffle.service.enabled` lets shuffle files survive executor removal. Without it, dynamic allocation can use `spark.dynamicAllocation.shuffleTracking.enabled` (the default has changed across releases, so check your version; it is the usual choice on Kubernetes) to keep executors that hold live shuffle data from being removed.

### Narrow is not "cheap"; wide is not "bad"

- A narrow `flatMap` that explodes 1 row into 10,000 can be dominated by CPU and GC.
- A wide operation on a pre-partitioned input can be free: `join` between two RDDs with the *same partitioner* and the same partition count has a `OneToOneDependency` and does not shuffle. Likewise, bucketed tables (`bucketBy`) with matching bucket specs avoid the shuffle on join/aggregation (Spark SQL checks `outputPartitioning` against `requiredChildDistribution` and only inserts an `Exchange` when unsatisfied).
- Shuffle *cost* is dominated by: bytes written/read (serialization + compression `spark.shuffle.compress=true`, codec `spark.io.compression.codec=lz4`), number of map*reduce blocks (small-block metadata overhead), disk spill, and skew.

### Pitfalls: stage boundaries

- **`groupByKey` vs `reduceByKey` (RDD):** `reduceByKey` does map-side combine; `groupByKey` ships every value. For DataFrames, `groupBy().agg(sum)` always performs partial aggregation (`partial_sum`), but `collect_list` and other non-algebraic aggregates cannot shrink data much.
- **Hidden shuffles:** `distinct`, `dropDuplicates`, `Window.partitionBy`, `join` (non-broadcast), `intersect`, `except`, `orderBy`, `repartition` — all wide. `union` and `unionByName` are narrow.
- **Number of post-shuffle partitions** is `spark.sql.shuffle.partitions` (default `200`) for DataFrames; `spark.default.parallelism` for RDD shuffles when no explicit count is given. With AQE (default on from Spark 3.2) the 200 is an *initial* count that is coalesced at runtime.

---

## 2. Common narrow transformations

### Narrow RDD operators

| Transformation | Notes |
|---|---|
| `map(f)` | 1:1; new `MapPartitionsRDD`. Preserves partition count, **drops partitioner** (Spark cannot prove the key is unchanged). |
| `mapValues(f)` | Pair RDDs; **preserves partitioner** (`preservesPartitioning=True`). Prefer over `map` on pair RDDs before a join. |
| `filter(p)` | Preserves partitioner. May leave many empty/tiny partitions. |
| `flatMap(f)` | 1:N; watch memory when `f` returns a materialised list rather than an iterator/generator. |
| `mapPartitions(f)` / `mapPartitionsWithIndex` | One call per partition; amortise expensive setup (DB connection, model load). `f` receives and should return an *iterator*; returning a fully materialised list defeats streaming. |
| `union(other)` | No dedup (SQL `UNION ALL`). Result partitions = sum of inputs, unless both have the same partitioner (then `PartitionerAwareUnionRDD`, partitions preserved). |
| `coalesce(n)` (no shuffle) | Narrow; reduces partitions (Section 8). |
| `sample`, `zipWithIndex` (triggers a job to count partitions, but is itself narrow), `glom`, `zip` (requires identical partition counts/sizes) | |
| `pipe`, `cartesian` | `cartesian` is narrow in dependency terms (`CartesianRDD` reads parent partition pairs) but O(n*m) in output. |

```python
sc = spark.sparkContext
rdd = sc.parallelize(range(1, 11), 4)

# narrow chain: one stage
out = (rdd.map(lambda x: x * 2)
          .filter(lambda x: x % 3 != 0)
          .flatMap(lambda x: (x, x + 1)))

print(out.toDebugString().decode())
# (4) PythonRDD[3] at RDD at PythonRDD.scala:...
#  |  ParallelCollectionRDD[0] at readRDDFromFile ...
# no ShuffledRDD -> no stage boundary

def with_conn(it):
    conn = make_connection()          # once per partition, not per row
    try:
        for row in it:
            yield conn.lookup(row)
    finally:
        conn.close()

enriched = rdd.mapPartitions(with_conn)
```

### Narrow DataFrame equivalents

| RDD | DataFrame |
|---|---|
| `map` / `flatMap` | `select`, `withColumn`, `selectExpr`, `explode`, `transform` (higher-order function) |
| `filter` | `filter` / `where` |
| `mapPartitions` | `mapInPandas` (3.0+), `mapInArrow` (3.3+), Scala `mapPartitions` on `Dataset[T]` |
| `union` | `union` (positional), `unionByName(allowMissingColumns=True)` |

Narrow DataFrame operators compile into one `WholeStageCodegen` stage (`*(1)` in plans). Catalyst can also *fuse* adjacent projections and filters (`CollapseProject`, `CombineFilters`), so the Python-visible chain `withColumn().withColumn().filter()` becomes one generated function.

```python
a = spark.range(5).withColumnRenamed("id", "x")
b = spark.range(3).withColumnRenamed("id", "x")
u = a.union(b)           # UNION ALL semantics, narrow
u.explain()
# Union
# :- Project [id AS x]  ...
# +- Project [id AS x]  ...
# union of two scans: partitions = sum; no Exchange
u.distinct()             # now adds an Exchange (HashAggregate + Exchange)
```

`mapInPandas` is the DataFrame-native `mapPartitions`: a narrow, per-partition function that receives an iterator of pandas DataFrames (Arrow batches), so per-partition setup is amortised and data crosses the JVM/Python boundary in columnar batches rather than pickled rows.

```python
from typing import Iterator
import pandas as pd

def add_band(batches: Iterator[pd.DataFrame]) -> Iterator[pd.DataFrame]:
    # expensive setup (model load, client creation) would go here, once per partition
    for pdf in batches:
        pdf["band"] = (pdf["id"] // 10).astype("int64")
        yield pdf

out = spark.range(25).mapInPandas(add_band, schema="id long, band long")
out.groupBy("band").count().orderBy("band").show()
```

```text
+----+-----+
|band|count|
+----+-----+
|   0|   10|
|   1|   10|
|   2|    5|
+----+-----+
```

The `mapInPandas` step adds no `Exchange`; only the subsequent `groupBy` does.

### Pitfalls: narrow operators

- **Python lambdas in RDD `map`/`filter`** serialise every row JVM <-> Python worker (pickle). Use DataFrame expressions or pandas/Arrow UDFs; see Module 03.
- **`union` creates partition explosion** in loops: `reduce(DataFrame.union, list_of_100_dfs)` builds a deep plan (analysis slows down quadratically in older versions) and a union of partitions equal to the sum. Prefer one `read` of a path list, or `unionByName` with a balanced tree, and `coalesce` afterwards.
- **Partitioner loss:** `rdd.map(...)` followed by `reduceByKey` shuffles again even if the key is unchanged. Use `mapValues`.
- **Closure capture:** lambdas capture driver variables by pickling; capturing a large object (or `self`/the SparkSession) serialises it with every task. Use `broadcast`.

---

## 3. Common wide transformations

### Wide RDD operators

| Transformation | Shuffle pattern |
|---|---|
| `reduceByKey`, `aggregateByKey`, `combineByKey`, `foldByKey` | map-side combine, then hash shuffle |
| `groupByKey` | no combine; every value shuffled; a single hot key must fit in memory of one task (values are materialised as an Iterable) |
| `sortByKey`, `sortBy` | `RangePartitioner` (**runs a sampling job**) then sorted shuffle |
| `distinct` | `map(x => (x, null)).reduceByKey(...)` |
| `join`, `cogroup`, `leftOuterJoin`... | `CoGroupedRDD`; narrow for sides that already have the target partitioner |
| `repartition(n)` / `coalesce(n, shuffle=True)` | round-robin distribution |
| `partitionBy(n, f)` | explicit partitioner |
| `repartitionAndSortWithinPartitions` | shuffle with secondary sort in the shuffle machinery (cheaper than repartition then sort) |

### Wide DataFrame and SQL operators

```python
from pyspark.sql import functions as F, Window

orders = spark.read.table("sales.orders")
cust   = spark.read.table("sales.customers")

# 1) aggregation -> Exchange hashpartitioning(group keys) with partial aggregation
agg = orders.groupBy("customer_id").agg(F.sum("amount").alias("total"))

# 2) join -> broadcast if small, else SortMergeJoin with Exchange on both sides
j = orders.join(cust, "customer_id")

# 3) distinct / dropDuplicates -> HashAggregate + Exchange on all (or subset) columns
d = orders.dropDuplicates(["order_id"])

# 4) window -> Exchange hashpartitioning(partitionBy) + Sort
w = orders.withColumn("rn", F.row_number().over(
        Window.partitionBy("customer_id").orderBy(F.col("ts").desc())))

# 5) explicit
r1 = orders.repartition(400)                       # RoundRobinPartitioning(400)
r2 = orders.repartition(400, "customer_id")        # hashpartitioning
r3 = orders.repartitionByRange(400, "ts")          # rangepartitioning (samples)
```

### Aggregation internals worth knowing

`groupBy().agg()` is planned as **partial (map-side) aggregate -> Exchange -> final aggregate**. Aggregate operator choice:

1. `HashAggregateExec` — when aggregation buffers are mutable fixed-width types (`sum`, `count`, `min`, `max`, `avg` on numerics); uses an `UnsafeFixedWidthAggregationMap` over Tungsten memory. When the map cannot grow (execution memory exhausted) it sorts and spills what it has and continues with sort-based merging, so a big group-by degrades rather than OOMs.
2. `ObjectHashAggregateExec` — for `collect_list`, `collect_set`, `percentile_approx`, UDAFs (object buffers); falls back to sort aggregation after `spark.sql.objectHashAggregate.sortBased.fallbackThreshold` (default `128`) distinct keys held in the hash map.
3. `SortAggregateExec` — last resort (e.g., non-mutable buffer types such as string `min`/`max` in older versions, or when fallback triggers). Needs its input sorted by the grouping keys, so a `Sort` appears below it in the plan.

Why partial aggregation matters: with `sum` grouped by a key that has 1,000 distinct values, each map task emits at most 1,000 partial rows no matter how many input rows it read. The shuffle shrinks from "all rows" to "keys x map tasks". With `collect_list` there is nothing to shrink: the partial buffer holds every value, so the shuffle is as large as the input.

`count(DISTINCT x)` is planned as two aggregations (first group by the grouping keys plus `x`, then count). When a query has several `DISTINCT` aggregates over *different* columns, `RewriteDistinctAggregates` adds an `Expand` operator that replicates each input row once per distinct group, multiplying intermediate data. Prefer `approx_count_distinct` when an estimate is acceptable.

#### Worked example: reduceByKey vs groupByKey vs aggregateByKey

```python
sc = spark.sparkContext
sales = sc.parallelize([("a", 3), ("b", 1), ("a", 5), ("b", 4), ("a", 1)], 2)

# reduceByKey: combines inside each map task first, then shuffles one value per key per task
print(sorted(sales.reduceByKey(lambda x, y: x + y).collect()))

# groupByKey: ships every value, then you reduce on the reduce side
print(sorted((k, sum(vs)) for k, vs in sales.groupByKey().collect()))

# aggregateByKey: different accumulator type (sum, count) to compute an average
zero = (0, 0)
seq  = lambda acc, v: (acc[0] + v, acc[1] + 1)        # within a partition
comb = lambda a, b: (a[0] + b[0], a[1] + b[1])        # across partitions
avg = sales.aggregateByKey(zero, seq, comb).mapValues(lambda s: s[0] / s[1])
print(sorted(avg.collect()))
```

```text
[('a', 9), ('b', 5)]
[('a', 9), ('b', 5)]
[('a', 3.0), ('b', 2.5)]
```

Same answers; very different shuffle volumes at scale. The DataFrame equivalent, `groupBy("k").agg(F.avg("v"))`, does the `aggregateByKey` pattern automatically (partial `sum` and `count`, then final division).

### Pitfalls: wide operators

- `distinct` on wide rows shuffles the entire row. Project first.
- `repartition(n)` before a join does not help the join (the join re-shuffles to satisfy its own distribution) unless AQE/`ENSURE_REQUIREMENTS` finds the output partitioning already satisfies it (`repartition(n, join_key)` with the same `n` as the join's partition count can *skip* the join's exchange; `REPARTITION_BY_COL` origin keeps the user's `n`).
- A wide transformation's partition count defaults silently to `spark.sql.shuffle.partitions`. Always know what that is on your cluster; Databricks often has `auto` shuffle partitions on serverless / SQL warehouses and AQE auto-tuning.

---

## 4. Actions

An **action** forces evaluation: the driver submits a job (`SparkContext.runJob`), the DAGScheduler builds stages from the final RDD backwards, and tasks run. Transformations only build the plan.

### Action catalogue and what each really does

| Action | Behaviour | Cost profile |
|---|---|---|
| `collect()` | all rows to driver | O(total data) driver memory; bounded by `spark.driver.maxResultSize` (default `1g`); exceeding it aborts the job |
| `toPandas()` | collect + conversion; with `spark.sql.execution.arrow.pyspark.enabled=true` uses Arrow batches | still O(total data) on driver; `spark.sql.execution.arrow.pyspark.fallback.enabled` governs fallback |
| `count()` | per-partition partial counts, then one final aggregate | cheap for Parquet/Delta (column pruning to zero columns; Delta can answer from stats metadata) |
| `take(n)` / `head(n)` / `first()` | **incremental partition scan** | scans 1 partition, then grows by a scale-up factor (`spark.sql.limit.scaleUpFactor` in SQL, `spark.rdd.limit.scaleUpFactor` for RDDs; both default `4`) until n rows found (SQL `CollectLimit` follows the same idea) |
| `show(n)` | `take(n+1)`-like plus formatting; truncates strings to 20 chars by default | cheap; but with a preceding `orderBy`, it runs a top-K (`TakeOrderedAndProject`) not a full sort |
| `foreach(f)` | `f` runs on **executors** per row; nothing returned | side-effect only; at-least-once on task retry/speculation |
| `foreachPartition(f)` | same, per partition iterator | use for batched external writes |
| `reduce`, `fold`, `aggregate` | per-partition fold + driver-side combine (`treeReduce`/`treeAggregate` to reduce driver load) | |
| `countByKey`, `countByValue`, `collectAsMap` | return maps to the driver | OOM risk with high cardinality |
| `saveAsTextFile`, `df.write...`, `saveAsTable`, `insertInto` | distributed write job via `FileFormatWriter` + commit protocol | the standard way to "finish" a pipeline |
| `df.cache().count()` | materialises the cache | see Section 5 |
| `df.isEmpty()` (3.3+) / `rdd.isEmpty()` | `limit(1)` style; far cheaper than `count() == 0` | |
| `df.summary()`, `df.describe()` | compute statistics with an aggregation over the data and return a small DataFrame | a full scan of the selected columns; select only the columns you need first |

```python
df = spark.read.parquet("/data/events")

df.take(5)                       # job reads 1 partition first, scales up if short
df.limit(5).collect()            # same data, but plan-level: LocalLimit -> GlobalLimit
df.show(5, truncate=False)

# foreachPartition with batching to an external system
def write_batch(rows):
    batch = []
    for r in rows:
        batch.append(r.asDict())
        if len(batch) >= 500:
            sink.bulk_insert(batch); batch.clear()
    if batch:
        sink.bulk_insert(batch)

df.foreachPartition(write_batch)  # runs on executors; sink must be created inside or be picklable
```

### One action, several jobs

One action can launch several jobs:

- `df.write...` on a sort-based plan: a sampling job for `RangePartitioner` first (global `orderBy`, `sortByKey`, `repartitionByRange`).
- `spark.read.csv(..., inferSchema=True)` / `json` without a schema: an extra full pass to infer the schema (an action performed eagerly at DataFrame creation, not at `.show()`).
- Broadcast join: build side executes as its own job.
- AQE: reoptimisation introduces `ShuffleQueryStage` materialisation jobs, so the UI shows more (and skipped) stages.
- `zipWithIndex` computes per-partition counts first.
- `count()` after `cache()` on an uncached DF: one job that populates the cache.

### Laziness and determinism pitfalls

- Every action re-executes the lineage unless cached/checkpointed/shuffle output reused. `df.count(); df.write...` reads the source twice.
- Non-deterministic expressions (`rand()`, `uuid()`, `monotonically_increasing_id()`, `current_timestamp()` is evaluated once per query though) give different results on recompute. After a fetch failure or cache loss, a *different* result can silently be produced for retried partitions. Cache/checkpoint before relying on stable random IDs; Spark marks such RDDs as "indeterminate" and may fail or recompute the whole stage in shuffle retry scenarios.
- `foreach` closures run in executors: modifying a driver-side Python list/counter inside `foreach` has no effect on the driver. Use accumulators (and remember accumulator updates in *transformations* may be double-counted on retries; only action-contained updates are exactly-once).
- `collect()` on a large DF: set `spark.driver.maxResultSize` thoughtfully, prefer `limit`, `toLocalIterator()` (streams partition by partition, one job per partition), or write to storage.

```python
# toLocalIterator: bounded driver memory, partition-at-a-time (sequential jobs unless prefetch)
for row in df.toLocalIterator(prefetchPartitions=False):
    handle(row)
```

#### Worked example: driver variables vs accumulators

```python
sc = spark.sparkContext
rdd = sc.parallelize(range(10), 2)

seen = []
rdd.foreach(lambda x: seen.append(x))     # appends to a copy inside each Python worker
print(len(seen))

acc = sc.accumulator(0)
rdd.foreach(lambda x: acc.add(1))         # updates are sent back with task results
print(acc.value)

# existence check: stops after the first non-empty partition instead of counting everything
df = spark.range(10_000_000).filter("id = 42")
print(df.isEmpty(), df.count() == 0)
```

```text
0
10
False False
```

The first `print` shows the classic closure bug: the lambda's `seen` is a pickled copy shipped to executors. The accumulator works because Spark merges updates from *successful* tasks of an action on the driver. Inside a transformation (`map`), a retried or recomputed task can apply its update again, so treat accumulators in transformations as debugging aids, not as correct counts.

### Why take(n) is cheap and collect() is not

`collect()` runs one task per partition and ships every row to the driver, so cost and driver memory scale with the whole dataset. `take(n)` (and `limit(n)` when it is the last operator, planned as `CollectLimit`) runs a job over a *few* partitions first, and only if those return fewer than `n` rows does it launch another job over more partitions (multiplying the count by the scale-up factor). On a plain scan, `take(5)` touches one file. The catch: if a selective filter sits before it (`df.filter("rare_condition").take(5)`), Spark may need several rounds and eventually scan most of the data, and each round is a separate job in the UI.

---

## 5. Caching and persistence

### API and semantics

```python
from pyspark import StorageLevel

df.cache()                                   # == persist(StorageLevel.MEMORY_AND_DISK_DESER) for DataFrame/Dataset
df.persist(StorageLevel.MEMORY_AND_DISK)     # explicit
rdd.cache()                                  # == persist(MEMORY_ONLY) for RDDs
df.storageLevel                              # inspect
spark.catalog.cacheTable("t")                # SQL/table cache
spark.sql("CACHE TABLE t")                   # EAGER by default
spark.sql("CACHE LAZY TABLE t")              # lazy
spark.sql("CACHE TABLE t OPTIONS ('storageLevel' 'DISK_ONLY')")
```

Key facts:

- `cache()`/`persist()` are **lazy** (except SQL `CACHE TABLE`, which is eager unless `LAZY`). Data is materialised partition-by-partition the first time an action computes it. A `take(1)` therefore caches only the scanned partition(s); the cache is *partial*. Use `count()` or a full action to populate.
- **Default levels:** RDD `cache()` = `MEMORY_ONLY`. Dataset/DataFrame `cache()` = `MEMORY_AND_DISK` (Scala/Java shows `MEMORY_AND_DISK`; in PySpark `cache()` uses deserialised memory & disk — `StorageLevel(True, True, False, True, 1)` in PySpark 3.x, i.e. `MEMORY_AND_DISK_DESER` in 3.4+/4.x naming). The config `spark.sql.defaultCacheStorageLevel` (added in a recent release; check your version) sets the default for `Dataset.cache()` and `CACHE TABLE`.
- Caching is keyed on the **analysed logical plan** via `CacheManager`. A later query containing an equivalent plan fragment automatically substitutes `InMemoryRelation`. Consequence: `df2 = df.filter(...)` benefits from `df.cache()` because the plan contains `df`'s plan as a sub-tree (Spark checks plan-match; this can also match across DataFrame variables you did not expect).
- Caching a DataFrame *after* a shuffle caches the post-shuffle result: later stages start from the cache with no Exchange re-execution.

### Storage levels

| Level | Serialized? | Memory | Disk | Replicas | Notes |
|---|---|---|---|---|---|
| `MEMORY_ONLY` | no (objects) | yes | no | 1 | RDD default. Partitions that don't fit are **recomputed**, not spilled. Fast reads, heavy GC and ~2-5x footprint of raw data. |
| `MEMORY_ONLY_SER` | yes | yes | no | 1 | Compact; CPU cost to deserialise. Jvm only (Scala/Java). In PySpark RDD data is always pickled so "SER" is implicit. |
| `MEMORY_AND_DISK` | no | yes | spill | 1 | Spills evicted blocks to local disk instead of dropping. |
| `MEMORY_AND_DISK_SER` | yes | yes | spill | 1 | Good default for large cached datasets under GC pressure. |
| `DISK_ONLY` | yes | no | yes | 1 | Re-read from local disk; still avoids recomputing a long lineage. |
| `*_2` variants | | | | 2 | Replicate on two executors; faster recovery after executor loss; 2x footprint. |
| `OFF_HEAP` | yes | off-heap | maybe | 1 | Needs `spark.memory.offHeap.enabled=true` and `spark.memory.offHeap.size`. Avoids GC. |

**DataFrame cache format.** For DataFrames, `InMemoryRelation` stores data in a **columnar, compressed format** (`DefaultCachedBatchSerializer`, `CachedBatch` of `ColumnBuilder` per column): run-length, dictionary, bit-packing, etc. Controlled by:

- `spark.sql.inMemoryColumnarStorage.compressed` (default `true`)
- `spark.sql.inMemoryColumnarStorage.batchSize` (default `10000` rows per batch)
- `spark.sql.inMemoryColumnarStorage.partitionPruning` (default `true`; uses per-batch min/max stats to skip batches for filters)
- `spark.sql.inMemoryColumnarStorage.enableVectorizedReader` (default `true`)

So "deserialised" for DataFrames is not Java objects per row — it is columnar byte buffers; the `_SER` vs non-`_SER` distinction matters less than for RDDs. Storage UI shows the size in memory vs disk.

### What to cache (decision rules)

```
Cache when ALL are true:
  1. The dataset is reused by >= 2 actions/branches (or an iterative algorithm).
  2. Recomputing it is expensive (wide ops, remote reads, heavy UDFs).
  3. It fits (or MEMORY_AND_DISK/DISK_ONLY is still cheaper than recompute).
  4. It is already reduced (filter/project/aggregate BEFORE caching).
Do NOT cache when:
  - used once;  - plain Parquet/Delta scan of a column subset (re-reading is as fast and benefits from pushdown);
  - it blocks pushdown (see pitfalls);  - data is huge and would evict hotter blocks.
```

### Pitfalls: caching

- **Cache blocks pushdown / data skipping on the cached side.** `df.cache()` then `df.filter(...)` filters over the *cached columnar batches* (with batch-level min/max pruning), not the source files, so Parquet/Delta file-level skipping, partition pruning on the original data, and Delta stats-based skipping do not apply. Cache *after* applying the selective filters/projections when possible.
- **Stale cache for file-based sources.** If underlying files change, the cached data is stale until `spark.catalog.refreshTable`/`REFRESH TABLE` (which invalidates and re-caches lazily). For Delta tables read via a cached DF, a new commit is *not* reflected.
- **Databricks disk cache (formerly Delta cache)** is a different mechanism: it caches *remote Parquet file bytes* on local NVMe (`spark.databricks.io.cache.enabled`, on by default for many instance types), works for any Parquet/Delta read, requires no code, and is **not** invalidated incorrectly because it is file-keyed (immutable files). It does not cache query results. Use Spark cache for post-transformation results; rely on the disk cache for repeated reads of source files. On serverless compute `cache()` / `persist()` on DataFrames is **not supported** in several modes (serverless notebooks/jobs reject `df.cache()` and `persist()`: treat as unsupported and restructure with temp tables/Delta checkpoints). Verify for your runtime.
- **Caching and lineage:** cache does not truncate lineage. Losing a cached block triggers recomputation from lineage.
- **Unpersisted caches pin memory.** See Section 6.
- **AQE and cached plans:** AQE can apply to the plan under a cache (`spark.sql.optimizer.canChangeCachedPlanOutputPartitioning`, introduced in 3.2; default has been `true` in recent releases, check your version), so a cached post-shuffle result is no longer stuck with 200 tiny partitions. If it is `false`, the cached plan's output partitioning is frozen.
- **Concurrent first access:** two actions racing to populate the same cache both compute (no single-flight guarantee at partition granularity beyond block-manager locking for the same block).

### Inspecting the cache

```python
spark.catalog.isCached("t")
df.explain()                      # shows InMemoryTableScan + InMemoryRelation
# Spark UI -> Storage tab: RDD name, storage level, cached partitions fraction, size in memory/disk
```

```
== Physical Plan ==
InMemoryTableScan [k#12, total#15]
   +- InMemoryRelation [k#12, total#15], StorageLevel(disk, memory, deserialized, 1 replicas)
         +- *(2) HashAggregate ...
```

### Worked example: cache once, reuse in two branches

A typical case: an expensive aggregate feeds two different outputs. Without a cache both writes recompute the scan, join and shuffle.

```python
from pyspark.sql import functions as F

orders = spark.range(0, 5_000_000).select(
    (F.col("id") % 1000).alias("customer_id"),
    (F.col("id") % 97).cast("double").alias("amount"),
)

per_customer = (orders.groupBy("customer_id")
                      .agg(F.sum("amount").alias("total"), F.count("*").alias("n"))
                      .cache())
per_customer.count()                     # materialise all partitions once

top    = per_customer.orderBy(F.desc("total")).limit(3)   # branch 1
counts = per_customer.filter("n > 4000")                  # branch 2 (substitutes the cache)

counts.explain()
print(top.count(), counts.count())
per_customer.unpersist()                 # free memory as soon as the last consumer has run
```

```text
== Physical Plan ==
AdaptiveSparkPlan isFinalPlan=false
+- Filter (n#.. > 4000)
   +- InMemoryTableScan [customer_id#.., total#.., n#..], [(n#.. > 4000)]
         +- InMemoryRelation [customer_id#.., total#.., n#..], StorageLevel(disk, memory, deserialized, 1 replicas)
               +- ...HashAggregate / Exchange (not re-executed)
3 1000
```

Things to notice: `counts` was defined from `per_customer` but you never told Spark to use the cache; `CacheManager` matched the plan fragment and substituted `InMemoryTableScan`. The filter is applied to cached columnar batches, with batch-level min/max pruning, not pushed to any source. Exact plan text differs between versions; the presence of `InMemoryTableScan` is what to look for.

---

## 6. Unpersist and when to evict cached data

```python
df.unpersist()                  # non-blocking by default (blocking=False)
df.unpersist(blocking=True)     # wait until blocks are removed
spark.catalog.uncacheTable("t") # SQL
spark.sql("UNCACHE TABLE IF EXISTS t")
spark.catalog.clearCache()      # drop every cached table/DF in this session
```

### Eviction mechanics

- Cached blocks live in the **storage side of the unified memory region** (see memory management in [Module 05](05-performance-tuning.md)). Storage can borrow free execution memory and execution can borrow free storage memory. When execution needs memory back, it can evict cached blocks, but only down to the protected amount `spark.memory.storageFraction` (default `0.5` of the unified region); storage can never evict execution memory. Practical effect: a memory-hungry shuffle or sort can silently push your cached data out, and the next action recomputes or re-reads it.
- Under memory pressure Spark evicts cached blocks **LRU** (per `MemoryStore`). `MEMORY_ONLY` blocks are dropped (recomputed later); `MEMORY_AND_DISK` blocks are written to disk. Blocks of the same RDD are never evicted to make room for another partition of the same RDD (avoids cycling).
- The `ContextCleaner` removes cached data when the corresponding RDD/DataFrame object is garbage-collected on the driver, but this depends on driver GC timing; **do not rely on it**.
- Executor loss: cached blocks on the lost executor disappear (unless replicated `_2` or on a surviving disk with an external block store); recomputed on demand.

### Eviction policy checklist

1. Unpersist as soon as the last consumer action has run — typically right after the last write/action that uses it, not at the end of the script.
2. In loops (iterative ML, graph algorithms), persist iteration *n*, materialise it, then unpersist iteration *n-1*. Otherwise memory grows monotonically.

```python
prev = initial.cache(); prev.count()
for i in range(20):
    cur = step(prev).cache()
    cur.count()                  # materialise cur BEFORE dropping prev
    prev.unpersist()
    prev = cur
```

3. `unpersist` on a DataFrame **does not cascade** to other cached DataFrames derived from it, but see the next point.
4. **Dependent caches:** cascade behaviour differs by API (table-level operations such as `DROP TABLE` / `REFRESH TABLE` invalidate dependent cached plans; `Dataset.unpersist()` only removes that plan's own cache). Exact rules have changed across versions, so verify in the Storage tab rather than relying on them.
5. Keep an eye on the Storage tab: "Fraction Cached" < 100% means partitions did not fit (MEMORY_ONLY) or were never touched.

### Pitfalls: unpersist

- `unpersist()` immediately followed by use of a downstream DF that was never materialised re-runs the full lineage, silently.
- Unpersisting before the lazy dependent action executes: `b = a.cache().filter(...)`, `a.unpersist()`, `b.count()` — the cache is gone before `b` runs (recomputes `a`).
- Long-lived shared clusters / notebooks: cached tables from other users' sessions are session-scoped in Spark, but on Databricks all-purpose clusters with shared SparkSession per notebook, large caches from abandoned notebooks occupy memory until detach/restart. Use `spark.catalog.clearCache()` in notebooks that leave state.
- Unity Catalog / shared access mode (and serverless) restrict some APIs; `cache()` support differs by compute type.

---

## 7. Checkpointing: reliable vs local

Checkpointing **truncates lineage** by saving data and replacing the plan with a read of the saved data. Use it when lineage is very long (iterative algorithms, many chained `withColumn`/joins in loops) or when recomputation is prohibitively expensive or non-deterministic.

### Reliable checkpoint

```python
spark.sparkContext.setCheckpointDir("s3://bucket/ckpt/")   # or hdfs:// / abfss:// / dbfs:/ ; must be fault-tolerant storage

df2 = df.checkpoint(eager=True)      # default eager=True: runs a job NOW and writes serialized RDD partitions to the checkpoint dir
df3 = df.checkpoint(eager=False)     # lazy: written the first time df3 is computed by some action
```

- Implementation: `Dataset.checkpoint` -> `RDD.checkpoint()` + materialisation. The data is written as **serialised RDD partitions** (`part-00000` files), *not* a user-readable Parquet table. A new `LogicalRDD` replaces the plan, **dropping lineage**. Older Spark versions also dropped statistics and output partitioning, so Catalyst lost size information (auto-broadcast decisions) for the checkpointed side; newer versions carry some of this over from the original plan. Check `explain("cost")` on your version rather than assuming.
- Written to a **reliable** FS, so it survives executor loss and spot preemption (nothing upstream is recomputed). It does not help after a driver failure: the application is gone and the next one cannot reuse the files. The checkpoint directory is **not cleaned up automatically on application end by default**; it is cleaned when the RDD is GC'd only if `spark.cleaner.referenceTracking.cleanCheckpoints=true` (default `false`). Housekeep it yourself.
- A checkpoint is **not a restart mechanism** across applications: a new application cannot reload an RDD checkpoint (use an explicit Delta/Parquet write for that).
- Cost: in the RDD API, `rdd.checkpoint()` only *marks* the RDD; the data is written by a **separate job after the first action completes**, and that job recomputes the lineage unless the RDD is persisted. The Dataset `checkpoint(eager=True)` triggers materialisation immediately, but internally it is the same mechanism (compute, then a checkpoint-writing job), so the upstream plan can run twice. **Persist before checkpointing** when the upstream is expensive, then unpersist the persisted copy afterwards.

### Local checkpoint

```python
df4 = df.localCheckpoint(eager=True)          # stores in executors' local storage (using the cache layer)
df4 = df.localCheckpoint(eager=True, storageLevel=StorageLevel.DISK_ONLY)   # storageLevel arg only in newer releases; check your version
```

- Uses executor storage (`StorageLevel.MEMORY_AND_DISK` default in `localCheckpoint`; `DISK_ONLY` possible) and **does not write to reliable storage**: it is fast and needs no checkpoint dir, but **loses data if an executor dies** (or is removed by dynamic allocation!), yielding a job failure rather than recompute because lineage was cut.
- Interaction with dynamic allocation: the API docs warn that local checkpoints are not reliable when executors can be removed, and recommend setting `spark.dynamicAllocation.cachedExecutorIdleTimeout` to a finite-but-long value or disabling dynamic allocation for jobs that depend on them. Spot/preemptible nodes make this worse.

### cache vs localCheckpoint vs checkpoint

| | `cache()`/`persist()` | `localCheckpoint()` | `checkpoint()` |
|---|---|---|---|
| Lineage truncated | no | yes | yes |
| Survives executor loss | recompute from lineage | **no (job fails)** | yes |
| Storage | executor mem/disk | executor mem/disk | reliable FS |
| Write cost | none/low | low | high (network + replication of FS) |
| Stats kept | yes | limited (version-dependent) | limited (version-dependent) |
| Cleanup | `unpersist` / GC | GC / unpersist-like | manual or cleaner flag |
| Typical use | reuse within app | iterative loops on stable cluster / dev | long lineage, expensive recompute, spot instances |

### Alternatives (commonly better on Databricks)

- **Write intermediate result to a Delta table / Parquet and re-read it** ("manual checkpoint"). Keeps statistics, is inspectable, survives across applications, supports data skipping. Usually the preferred production pattern.
- **Structured Streaming checkpoints** (Module 07) are unrelated: they store offsets and state, not lineage.
- Not supported or restricted on some Databricks compute types (shared/UC clusters historically; serverless). Check support before designing around `checkpoint()`.

### When checkpointing actually pays

```python
# Iterative lineage growth: the plan size grows each iteration -> analysis/optimization time explodes
df = base
for i in range(200):
    df = df.withColumn("v", F.col("v") * 1.01).join(small, "k", "left")   # plan keeps growing
    if i % 10 == 9:
        df = df.checkpoint()      # reset plan every 10 iterations
```

Without it you see driver-side symptoms: long gaps before jobs start, `StackOverflowError` in the optimizer, slow `explain`. This is *driver* cost, not executor cost — checkpointing (or write/read) is the fix.

The "manual checkpoint" version of the same loop, which works on any compute type and keeps statistics:

```python
scratch = ["main.scratch.iter_state_a", "main.scratch.iter_state_b"]   # alternate two tables
df = base
for i in range(200):
    df = df.withColumn("v", F.col("v") * 1.01).join(small, "k", "left")
    if i % 10 == 9:
        target = scratch[(i // 10) % 2]
        df.write.mode("overwrite").saveAsTable(target)
        df = spark.read.table(target)         # plan is now a plain table scan
for t in scratch:
    spark.sql(f"DROP TABLE IF EXISTS {t}")
```

Why two tables: after the first round, the plan being written starts from a read of the previous scratch table. Overwriting the *same* table you are reading from is rejected for plain Parquet tables ("Cannot overwrite a path that is also being read from"); Delta tolerates it because the read is pinned to the old snapshot, but alternating names avoids the question entirely.

---

## 8. Coalesce vs repartition

### Partitioning APIs compared

| API | Shuffle? | Can increase partitions? | Partition sizing | Notes |
|---|---|---|---|---|
| `df.coalesce(n)` | no (narrow `CoalescedRDD`) | no (n > current is a no-op) | uneven (merges neighbouring partitions, locality-aware) | cheapest way to cut file count at the end of a pipeline |
| `df.repartition(n)` | yes (`RoundRobinPartitioning`) | yes | near-uniform sizes | full shuffle, even distribution |
| `df.repartition(n, *cols)` | yes (hash) | yes | depends on key skew | co-locates equal keys; `n` optional (then `spark.sql.shuffle.partitions`/AQE) |
| `df.repartitionByRange(n, *cols)` | yes (sample + range) | yes | roughly even by value ranges; sorted across partitions | for ordered output / range-based skipping |
| `rdd.coalesce(n, shuffle=True)` | yes | yes | | `repartition` = this |
| SQL hints | | | | `/*+ COALESCE(n) */`, `/*+ REPARTITION(n[, cols]) */`, `/*+ REPARTITION_BY_RANGE(n, cols) */`, `/*+ REBALANCE */` (3.2+, AQE required) |

### The `coalesce` trap: upstream parallelism collapses

Because `coalesce` is narrow, Spark pipelines the whole preceding stage into the reduced number of tasks.

```python
# Heavy transformation upstream
result = (spark.read.parquet("/big")           # 2000 input splits
          .withColumn("x", expensive_udf("c"))
          .coalesce(1))                        # ENTIRE stage now runs in 1 task!
result.write.parquet("/out")
```

Plan: `Coalesce 1` is just a node on top of the scan stage, so one task does the read + UDF for all 2000 splits sequentially. Fix: `repartition(1)` (the heavy work happens in 2000 tasks, then a shuffle into 1), or better avoid single-file output at scale. For moderate reductions (e.g. 2000 -> 200) coalesce is fine and usually best.

Also: `coalesce` keeps the *existing* distribution of data (a skewed input stays skewed; merging neighbours can produce unbalanced output files).

### When to use which

- **Reduce file count right before a write**: `coalesce(n)` if the reduction is modest and the stage is cheap; else `repartition(n)`.
- **Increase parallelism** (e.g. small number of big input files, non-splittable gzip): `repartition(n)`.
- **Co-locate by key for downstream group-by/join/window or partitioned write**: `repartition(n, key)`.
- **Partitioned write control**: `df.repartition("date")` before `.partitionBy("date").write` gives one file per date value (but a single huge task per hot date — skew). Use `repartition(n, "date", F.rand())`-style salting, or `repartitionByRange`, or on Delta/Databricks `optimizeWrite`/`autoCompact` (Module 06) instead.
- **Use AQE** where you can: `spark.sql.adaptive.coalescePartitions.enabled=true` (default) merges small *post-shuffle* partitions toward `spark.sql.adaptive.advisoryPartitionSizeInBytes` (default `64MB`) with `spark.sql.adaptive.coalescePartitions.initialPartitionNum` (default unset -> `spark.sql.shuffle.partitions`) and `minPartitionSize` (default `1MB`). Since 3.2 `coalescePartitions.parallelismFirst` defaults `true`, which means it tries to keep parallelism and may *ignore* the advisory size down to `minPartitionSize`; set to `false` to honour the advisory size strictly.
- **`REBALANCE`** hint (AQE): tries to produce evenly sized output partitions after a shuffle, splitting skewed ones and coalescing small ones — a good match for writes to avoid both small files and giant files. In a `repartition(n)` the user's `n` is respected and AQE does not touch it (the exchange is a `REPARTITION_BY_NUM` origin); `repartition(cols)` without n *can* be coalesced by AQE.

```python
# Even-sized output files without choosing n by hand (AQE on)
(df.hint("rebalance", "date")
   .write.partitionBy("date").mode("overwrite").parquet(out))
```

```sql
INSERT OVERWRITE TABLE t PARTITION (dt)
SELECT /*+ REBALANCE(dt) */ * FROM src;
```

### Choosing n

Target 100-512 MB per output file (Delta/Parquet), ~2-4 tasks per core for compute stages, 128-200 MB per shuffle partition for shuffles. See Module 05 for sizing.

```python
# bytes -> n
target = 256 * 1024**2
n = max(1, int(total_bytes / target))
```

### Pitfalls: coalesce and repartition

- `coalesce(n)` *larger* than current partitions does nothing; you need `repartition`.
- `repartition(n)` round-robin assignment depends on input row order, which is not stable across retries. Spark marks such shuffle stages as *indeterminate* and, on a fetch failure, recomputes the affected downstream stages as a whole (and may abort in cases where it cannot guarantee correctness). If determinism matters, use `repartition(n, key)` or sort first.
- `repartition(n)` before `groupBy(key)` is wasted: the groupBy will shuffle by key anyway.
- Over-partitioned small data: `repartition(10000)` of 100 MB -> 10 KB files and scheduler overhead.
- Reading: `spark.sql.files.maxPartitionBytes` (default `128MB`), `spark.sql.files.openCostInBytes` (default `4MB`), `spark.sql.files.minPartitionNum` determine *input* partitions; this is a different knob from `coalesce/repartition`.

---

## 9. Global vs local sort

### Sort APIs compared

| API | Scope | Shuffle | Notes |
|---|---|---|---|
| `df.orderBy(...)` / `df.sort(...)` | **global total order** | yes: `Exchange rangepartitioning(...)` + `Sort` | sampling job to compute range bounds; output partition *i* all <= partition *i+1* |
| `df.sortWithinPartitions(...)` | **local** (each partition independently) | no | basically `SORT BY` in SQL |
| SQL `ORDER BY` | global | yes | |
| SQL `SORT BY` | local per partition | no extra | |
| SQL `DISTRIBUTE BY a SORT BY b` / `CLUSTER BY a` (= distribute + sort by a) | co-locate by a, sort inside each partition | hash exchange | like `repartition(cols).sortWithinPartitions(...)` |
| RDD `sortBy(f)`, `sortByKey()` | global | yes: `RangePartitioner` sampling job | `numPartitions` param; `ascending` |
| RDD `repartitionAndSortWithinPartitions(partitioner)` | partitioner-defined partitions, sorted within | yes (sort done inside the shuffle) | cheaper than separate repartition + sort; the secondary-sort pattern |

```python
df.orderBy("ts").explain()
# Sort [ts ASC NULLS FIRST], true         <- global=true
# +- Exchange rangepartitioning(ts ASC NULLS FIRST, 200)
#    +- FileScan ...

df.sortWithinPartitions("ts").explain()
# Sort [ts ASC NULLS FIRST], false        <- global=false, no Exchange
```

### Details and gotchas

- **`RangePartitioner` samples** the data (a separate job) to pick partition boundaries. This means (a) an apparent extra job before the sort; (b) with heavy duplicates on the sort key, partitions can be heavily skewed (all identical values must go to the same partition); (c) the total sample size is capped (about `min(20 * numPartitions, 1e6)` keys), so very many partitions with skewed distributions get coarse boundaries.
- **Ordering is only guaranteed in the final output order if you consume it in partition order.** `df.orderBy(...).write.parquet(...)` writes sorted files, but listing order of the files / reading them back with multiple tasks does not preserve global order; **sorting before a write only helps via clustering/min-max stats** (e.g. Parquet row group stats), and does not guarantee order on read.
- **Sorting before a partitioned write:** `df.write.partitionBy("d")` requires each task to have data grouped by `d` or it opens many writers (dynamic partition writer sorts by partition columns when `spark.sql.maxConcurrentOutputFileWriters` (default `0`) is exceeded; fallback to sort-based writes). Pre-clustering with `repartition("d")` / `sortWithinPartitions("d", "other")` avoids this.
- **`orderBy + limit`** is optimised to `TakeOrderedAndProject` (top-K via per-partition priority queue, no full sort, no full shuffle) when `limit` is below `spark.sql.execution.topKSortFallbackThreshold` (default `2147483632`, i.e. practically always). `limit` without ordering returns arbitrary rows.
- **Sort and spill:** `UnsafeExternalSorter` spills to disk when execution memory is short (internal numeric thresholds exist but you rarely tune them; give more execution memory or more partitions instead).
- **Nulls:** default null ordering: `ASC` -> NULLS FIRST, `DESC` -> NULLS LAST; override with `F.col("x").asc_nulls_last()` / `NULLS LAST`.
- **Window `orderBy` is not the same as global sort**: it sorts within the window partition after a hash exchange. A window without `partitionBy` pushes all data into a single partition (`Exchange SinglePartition`) — Spark logs a warning. A common perf bomb.
- **Do not sort unless you must.** Global sort of N rows is O(N log N) with a full shuffle; use it for final presentation of small results, range-partitioned output, or top-K only.

### sortBy (RDD) example

```python
pairs = sc.parallelize([("b", 2), ("a", 5), ("c", 1)], 3)
pairs.sortBy(lambda kv: kv[1], ascending=False, numPartitions=2).collect()
# [('a', 5), ('b', 2), ('c', 1)]

# secondary sort: partition by key, sort by (key, ts) inside partitions
from pyspark.rdd import portable_hash
recs = sc.parallelize([(("u1", 3), "x"), (("u1", 1), "y"), (("u2", 2), "z")])
by_user = recs.repartitionAndSortWithinPartitions(
    numPartitions=4,
    partitionFunc=lambda k: portable_hash(k[0]),   # partition by user only
    ascending=True)                                # sorted by full (user, ts) tuple inside partition
```

---

## 10. Sample and limit

### sample, sampleBy and randomSplit

```python
df.sample(fraction=0.01, seed=42)                      # Bernoulli sampling, withReplacement=False by default
df.sample(withReplacement=True, fraction=0.5, seed=42) # Poisson sampling
df.sampleBy("label", fractions={"a": 0.1, "b": 0.5}, seed=7)   # stratified
train, test = df.randomSplit([0.8, 0.2], seed=1)
```

- **`fraction` is a probability, not an exact proportion.** The result size is random (binomial). It is not "exactly 1% of rows". For exact counts use `orderBy(rand(seed)).limit(n)` (expensive) or a reservoir approach.
- **A full scan still occurs** (no random I/O): every row is read and a Bernoulli trial applied. Sampling reduces downstream work, not scan cost — except that file-level scan cost can be reduced by `TABLESAMPLE` on some sources with block sampling. In SQL: `TABLESAMPLE (10 PERCENT)`, `TABLESAMPLE (100 ROWS)` (a limit-like), `TABLESAMPLE (BUCKET 1 OUT OF 10)`.
- **Determinism:** given the same seed *and the same partitioning/data order*, results are stable. Re-partitioning or a different file layout changes which rows are selected. Sampling after a non-deterministic shuffle can differ across retries.
- `randomSplit` normalises weights and requires **deterministic ordering within partitions** to give disjoint splits: it samples each partition with the same seed and complementary ranges. If the input lineage is non-deterministic (e.g. unsorted shuffle output re-computed, or an uncached source that changes), rows may appear in both or neither split. **Cache the input (or sort within partitions) before `randomSplit`.**
- Sampling for skew/key diagnostics: `df.groupBy("k").count().orderBy(F.desc("count")).limit(20)` is better than a sample of rows for finding hot keys, since hot keys dominate a sample anyway but rare ones do not.
- `sampleBy` takes per-class fractions; missing classes get 0.

### limit, take and tail

```python
df.limit(100)                  # a transformation: LocalLimit + GlobalLimit
df.limit(100).collect()
df.orderBy("x").limit(10)      # TakeOrderedAndProject
```

- `limit` is a **transformation** that returns a DataFrame (unlike `take`, which is an action).
- Physical: `LocalLimit(n)` per partition, then `GlobalLimit(n)` after an `Exchange SinglePartition`: *all* local-limit output (up to n rows * #partitions) is shuffled to one task. For large n this makes a single-task bottleneck (`limit(1_000_000)` of a wide table).
- When `limit` is the **last** operation of the query (collect), Spark uses `CollectLimitExec`, which does incremental partition scan like `take` (no full-shuffle). Mid-plan limit (e.g. `df.limit(1000).join(...)`) uses the shuffle form.
- `limit` without `orderBy` is **non-deterministic** as to which rows; it can differ run to run and across cluster sizes. Never use for "sample" semantics in tests expecting stability.
- Limit pushdown: Catalyst pushes `LocalLimit` through `UNION ALL`, outer joins (to the preserved side) and some projections; DataSource V2 can accept limit pushdown (`SupportsPushDownLimit`) for JDBC etc. in 3.3+. Delta/Parquet generally do not benefit beyond reading fewer files after the first partitions finish.
- `df.limit(n).write` writes up to n rows into `1`-ish partition (GlobalLimit forces a SinglePartition): you'll get a single output file. Combine with `repartition` if needed.
- `head(n)` / `take(n)` return Python lists (actions); `df.limit(n)` returns DataFrame.
- `df.tail(n)` (3.0+) is an action that collects the last n rows to the driver, reading all partitions needed from the end.

## Worked examples

### Example 1: reading a plan for stage cuts

```python
from pyspark.sql import functions as F, Window

events = spark.read.format("delta").load("/lake/events")        # ~2 TB, 12k files
users  = spark.read.format("delta").load("/lake/users")         # ~50 MB

top = (events
       .filter(F.col("event_date") >= "2025-01-01")             # narrow, pushed down
       .select("user_id", "event_type", "amount")               # narrow, column pruned
       .join(F.broadcast(users.select("user_id", "country")), "user_id")   # broadcast hash join
       .groupBy("country", "event_type").agg(F.sum("amount").alias("amt"))  # wide #1
       .withColumn("rk", F.rank().over(
            Window.partitionBy("country").orderBy(F.desc("amt"))))          # wide #2
       .filter("rk <= 3"))

top.explain()
```

Expected shape (abridged):

```
Filter (rk <= 3)
+- Window [rank() OVER (PARTITION BY country ORDER BY amt DESC)]
   +- Sort [country ASC, amt DESC]
      +- Exchange hashpartitioning(country, 200)                  <- stage cut #2
         +- HashAggregate(keys=[country, event_type], functions=[sum(amount)])
            +- Exchange hashpartitioning(country, event_type, 200)  <- stage cut #1
               +- HashAggregate(... partial_sum(amount))
                  +- Project [country, event_type, amount]
                     +- BroadcastHashJoin [user_id], [user_id], Inner, BuildRight
                        :- Project [user_id, event_type, amount]
                        :  +- Filter (event_date >= 2025-01-01)   PushedFilters, PartitionFilters
                        :     +- FileScan delta ...
                        +- BroadcastExchange                       <- separate job for the build side
                           +- FileScan delta users
```

What happens under the hood:

1. **Stage 0:** scan (with partition pruning/data skipping), filter, project, broadcast probe, partial aggregate, shuffle write — all in one pipelined task per input split. The probe side never shuffles.
2. **Stage 1:** shuffle read, final aggregate, shuffle write for the window (`hashpartitioning(country)`).
3. **Stage 2:** shuffle read, sort, window, filter, result.
4. The window shuffle is on `country`; if there are only ~200 countries and a few are huge, skew is likely (Module 05). Coalescing by AQE merges small partitions after stage 1 (final aggregate output is tiny).
5. Number of **jobs**: one for the broadcast build (collected to driver, then broadcast) + the main job; AQE can add `ShuffleQueryStage` materialisation steps.

Try it: replace `groupBy.agg + window` with `groupBy.agg` followed by `orderBy("amt").limit(10)` and observe `TakeOrderedAndProject` replace the range exchange.

### Example 2: caching and lineage in a loop

Goal: iterative label propagation-style loop, 30 iterations, each joining a growing DataFrame with an edges table. Without care, the plan grows linearly per iteration (analysis time grows, then driver OOM/StackOverflow), and each action recomputes everything.

```python
from pyspark import StorageLevel
from pyspark.sql import functions as F

spark.sparkContext.setCheckpointDir("s3://my-bucket/tmp/ckpt/lp")

edges  = spark.read.parquet("/graph/edges").repartition(400, "src").persist(StorageLevel.MEMORY_AND_DISK)
edges.count()                                           # materialise once

labels = spark.read.parquet("/graph/seed").select("node", "label").cache()
labels.count()

for i in range(30):
    new = (edges.join(labels, edges.src == labels.node)                   # shuffle (or reuse edges' partitioning)
                .groupBy(F.col("dst").alias("node"))
                .agg(F.min("label").alias("label")))
    new = new.cache()

    if i % 5 == 4:
        new = new.checkpoint(eager=True)                # truncate lineage every 5 iterations
    else:
        new.count()                                     # materialise before dropping previous

    labels.unpersist()                                  # free iteration i-1 AFTER i is materialised
    labels = new

labels.write.mode("overwrite").parquet("/graph/out")
edges.unpersist()
```

Under the hood:

- `edges` is cached once, so each iteration's join reads memory, not Parquet. `repartition(400, "src")` makes the cached relation's `outputPartitioning` `hashpartitioning(src)`; Catalyst may avoid re-shuffling `edges` in the join *if* the join key matches `src` with the same partition count (check for `Exchange` on that side in `explain`).
- `new.count()` populates the cache; only then is `labels` dropped, so a task failure can still recompute `new` from `labels`.
- `checkpoint(eager=True)` runs a job that writes `new` to the reliable dir; the plan collapses to a `LogicalRDD`, so the plan depth resets. The cost: the checkpoint loses stats (no auto-broadcast decisions on this side) and writes to remote storage; cleanup of `s3://.../ckpt/lp` is manual.
- If this ran on Databricks serverless, you would replace `cache`/`checkpoint` with writes to a scratch Delta table per few iterations.

### Example 3: output file count after a UDF

Requirement: daily job processes ~800 GB, writes Delta partitioned by `event_date`, 256 MB target files, no tiny files, no single hot task.

```python
from pyspark.sql import functions as F

raw = spark.read.table("bronze.clicks").filter(F.col("event_date") == run_date)

silver = (raw
    .withColumn("ua", F.udf(parse_ua)("user_agent"))        # expensive, needs full parallelism
    .dropDuplicates(["click_id"]))                           # shuffle: hashpartitioning(click_id, N)

# BAD: collapses the UDF stage
# silver.coalesce(40).write...

# GOOD (AQE): let the rebalance hint size the output
(silver.hint("rebalance")                                    # 3.2+, requires AQE
       .write.format("delta").mode("overwrite")
       .option("replaceWhere", f"event_date = '{run_date}'")
       .partitionBy("event_date")
       .saveAsTable("silver.clicks"))
```

Under the hood: `dropDuplicates` produces an Exchange; the `REBALANCE` hint adds another `Exchange RoundRobin/rebalance` that AQE sizes using actual shuffle statistics, splitting oversized and merging undersized partitions toward `advisoryPartitionSizeInBytes` (default 64 MB; raise to 256 MB for big-file output: `spark.conf.set("spark.sql.adaptive.advisoryPartitionSizeInBytes", "256m")`). The result: file sizes bounded without choosing `n` manually and without `coalesce` collapsing the UDF stage. On Databricks Delta also offers `delta.autoOptimize.optimizeWrite` (Module 06), which does the same type of repartition within the write.

---

## Cheat sheet

| Topic | API / config | Notes |
|---|---|---|
| Narrow ops | `map`, `filter`, `flatMap`, `mapPartitions`, `union`, `coalesce(n)`, `select`, `withColumn`, `explode` | pipelined; no Exchange |
| Wide ops | `groupBy`, `join` (non-broadcast), `distinct`, `dropDuplicates`, `orderBy`, `repartition*`, window `partitionBy` | Exchange = stage boundary |
| Shuffle partitions | `spark.sql.shuffle.partitions` (default `200`) | initial count when AQE on |
| RDD shuffle default | `spark.default.parallelism` | local: cores; cluster: total cores or 2 |
| Shuffle compress | `spark.shuffle.compress` (`true`), `spark.io.compression.codec` (`lz4`) | |
| Bypass merge writer | `spark.shuffle.sort.bypassMergeThreshold` (`200`) | |
| Fetch tuning | `spark.reducer.maxSizeInFlight` (`48m`) | |
| Driver result cap | `spark.driver.maxResultSize` (`1g`) | `0` = unlimited |
| RDD cache | `rdd.cache()` = `MEMORY_ONLY` | |
| DF cache | `df.cache()` = `MEMORY_AND_DISK` | columnar, compressed |
| Storage levels | `StorageLevel.MEMORY_AND_DISK`, `DISK_ONLY`, `OFF_HEAP`, `*_2` | |
| Columnar cache confs | `spark.sql.inMemoryColumnarStorage.compressed` / `.batchSize` (`10000`) | |
| SQL caching | `CACHE [LAZY] TABLE t`, `UNCACHE TABLE`, `REFRESH TABLE`, `spark.catalog.clearCache()` | |
| Unpersist | `df.unpersist(blocking=False)` | |
| Reliable ckpt | `sc.setCheckpointDir(p)`; `df.checkpoint(eager=True)` | lineage cut; manual cleanup |
| Local ckpt | `df.localCheckpoint()` | fast; lost with executor |
| Cleaner | `spark.cleaner.referenceTracking.cleanCheckpoints` (`false`) | |
| Coalesce | `df.coalesce(n)` | narrow; only decreases |
| Repartition | `df.repartition(n[, cols])`, `repartitionByRange` | shuffle |
| Hints | `/*+ COALESCE(n) */`, `REPARTITION(n, c)`, `REPARTITION_BY_RANGE`, `REBALANCE` | |
| AQE coalesce | `spark.sql.adaptive.coalescePartitions.enabled` (`true`), `.parallelismFirst` (`true`), `spark.sql.adaptive.advisoryPartitionSizeInBytes` (`64MB`) | |
| Global sort | `orderBy`/`sort`, RDD `sortBy`/`sortByKey` | range shuffle + sampling |
| Local sort | `sortWithinPartitions`, SQL `SORT BY` | no shuffle |
| Top-K | `orderBy(...).limit(k)` | `TakeOrderedAndProject` |
| Sampling | `sample(fraction, seed)`, `sampleBy`, `randomSplit`, `TABLESAMPLE` | probabilistic size |
| Limit | `limit(n)` (transformation), `take(n)`/`head(n)` (action), `tail(n)` | |
| Input split size | `spark.sql.files.maxPartitionBytes` (`128MB`), `spark.sql.files.openCostInBytes` (`4MB`) | |

---

## Quiz

**1.** Which operation does NOT introduce a shuffle in a DataFrame plan?
- A. `df.distinct()`
- B. `df1.unionByName(df2)`
- C. `df.repartition(10)`
- D. `df.orderBy("x")`

**2.** `df.cache()` followed by `df.take(1)` — what is cached?
- A. The whole DataFrame
- B. Nothing, `take` never populates the cache
- C. Only the partition(s) computed to satisfy `take(1)`
- D. Only the first row

**3.** What is the default storage level of `Dataset.cache()` (Scala/Python DataFrame)?
- A. `MEMORY_ONLY`
- B. `MEMORY_AND_DISK`
- C. `DISK_ONLY`
- D. `OFF_HEAP`

**4.** You run `df.coalesce(1).write.parquet(p)` after an expensive UDF. What is the main risk?
- A. Data loss
- B. The UDF stage runs in a single task
- C. The write is not atomic
- D. Coalesce triggers a full shuffle

**5.** Which statement about `localCheckpoint()` is true?
- A. It writes to the configured checkpoint directory
- B. It keeps lineage
- C. It truncates lineage but loses data if the executor is lost
- D. It is only available for RDDs

**6.** Which gives a global total order of output?
- A. `sortWithinPartitions("x")`
- B. SQL `SORT BY x`
- C. `orderBy("x")`
- D. `repartition(10).sortWithinPartitions("x")`

**7.** `df.sample(0.1, seed=1).count()` on 1,000,000 rows returns:
- A. Exactly 100,000
- B. About 100,000, varying with partitioning/data
- C. Always the first 100,000 rows' count
- D. 0 unless `withReplacement=True`

**8.** In a physical plan, `TakeOrderedAndProject` is produced from:
- A. `orderBy` + `limit`
- B. `groupBy` + `limit`
- C. `distinct` + `show`
- D. `sample` + `limit`

**9.** Which RDD transformation preserves the partitioner of a pair RDD?
- A. `map`
- B. `mapValues`
- C. `flatMap`
- D. `keyBy`

**10.** After `df.write...` finishes and you no longer need a cached intermediate `c`, the best action is:
- A. Do nothing, GC will handle it promptly
- B. `c.unpersist()` (optionally `blocking=True`)
- C. `spark.stop()`
- D. `c.cache()` again

### Quiz answers

<details markdown="1">
<summary>Show answers</summary>

1. **B** — `unionByName` is narrow (like `UNION ALL`); the others add an `Exchange`.
2. **C** — Caching is per-partition and lazy; `take(1)` computes only the partitions it scans, so the cache is partial.
3. **B** — DataFrame `cache()` uses `MEMORY_AND_DISK` (RDD `cache()` is `MEMORY_ONLY`).
4. **B** — `coalesce` is narrow, so the whole upstream stage is merged into 1 task and loses parallelism.
5. **C** — Local checkpoints cut lineage but store blocks on executors only; losing an executor fails the job.
6. **C** — Only `orderBy`/`sort` does a range shuffle for a total order; the others are per-partition.
7. **B** — `fraction` is a Bernoulli probability, so the size is random around n*fraction.
8. **A** — `Sort` followed by `Limit` is collapsed into top-K `TakeOrderedAndProject`.
9. **B** — `mapValues` cannot change keys, so the partitioner is preserved (`map` drops it).
10. **B** — Explicit `unpersist()` frees memory deterministically; the ContextCleaner relies on driver GC.

</details>

---

## Scenario-based problems

### Scenario 1: coalesce(1) slows a nightly job

**Symptoms.** A nightly job reads ~600 GB of Parquet (3,000 splits), applies a pandas UDF for feature enrichment, and writes a single CSV extract for a downstream partner. A developer added `.coalesce(1)` to "avoid many files" and the job went from 25 minutes to 5+ hours. Cluster has 64 cores sitting idle; Spark UI shows one long-running task in the final stage.

**Question.** Explain, fix, and still deliver one file.

<details markdown="1">
<summary>Solution</summary>

`coalesce(1)` is narrow, so the scan + pandas UDF + write all collapse into one task. Idle cores confirm the single-task bottleneck.

Fix options:

1. Keep the heavy stage parallel and do the single-file step on reduced data:

```python
enriched = spark.read.parquet(src).withColumn("f", enrich_udf("c"))
enriched.write.mode("overwrite").parquet(tmp)          # parallel, cheap

# second tiny job: if the output is small enough for one file
spark.read.parquet(tmp).repartition(1).write.mode("overwrite").csv(out, header=True)
```

2. Or `enriched.repartition(1).write.csv(out)` — the shuffle keeps the upstream stage at 3,000 tasks, and only the final write is one task (single writer still limits throughput; fine if the final dataset is a few GB).
3. If the partner can accept multiple files, use `repartition(k)` with k = size / 256 MB, or `REBALANCE`.

Reasoning: pay a shuffle to preserve upstream parallelism. Also verify the extract size: a 600 GB input rarely produces a CSV that should be a single file.
</details>

### Scenario 2: iterative job degrades

**Symptoms.** A convergence loop (up to 100 iterations) over a 200 GB DataFrame takes longer each iteration: iteration 1 takes 20 s, iteration 40 takes 6 minutes with the driver at 100% CPU before each job starts; around iteration 70 the driver fails with `StackOverflowError`. Executors are mostly idle between jobs.

**Starter code**

```python
df = spark.read.parquet("/data/state")
for i in range(100):
    df = df.join(updates, "id", "left").withColumn("score", F.coalesce(F.col("new_score"), F.col("score"))).drop("new_score")
    if df.filter("converged = false").count() == 0:
        break
```

**Task.** Fix the plan growth and avoid recomputing everything for each `count()`.

<details markdown="1">
<summary>Solution</summary>

Diagnosis: lineage (plan) grows linearly with iterations; Catalyst analysis/optimisation is super-linear in plan depth (driver CPU), and each `count()` recomputes the entire history. Executors are idle during driver planning.

```python
from pyspark import StorageLevel
from pyspark.sql import functions as F

spark.sparkContext.setCheckpointDir("s3://bucket/tmp/ckpt/state")
updates = updates.cache(); updates.count()

df = spark.read.parquet("/data/state").persist(StorageLevel.MEMORY_AND_DISK)
df.count()

for i in range(100):
    nxt = (df.join(updates, "id", "left")
             .withColumn("score", F.coalesce("new_score", "score"))
             .drop("new_score"))
    nxt = nxt.localCheckpoint(eager=True) if i % 10 else nxt.checkpoint(eager=True)
    # (alternatively checkpoint every k iterations and cache in-between)
    df.unpersist()
    df = nxt
    if df.filter("converged = false").limit(1).count() == 0:   # cheap existence check
        break
```

Notes: checkpoint (eager) truncates the plan so planning time stays constant; the convergence check becomes a read of materialised data; `limit(1).count()` or `df.filter(...).isEmpty()` short-circuits. Use reliable `checkpoint()` periodically (e.g. every 10th iteration) so an executor loss does not fail the job, and local checkpoints (or cache) in between for speed. On serverless/UC compute where these are restricted, write to a scratch Delta table every k iterations and re-read it. Remember to delete the checkpoint dir afterwards.
</details>

### Scenario 3: cached table ignores new data

**Symptoms.** A long-running notebook caches `dim_customer` (`spark.table("dim_customer").cache()`) at the start. A separate job updates the Delta table hourly. The notebook's report keeps showing yesterday's customer attributes, but a fresh notebook shows correct data. Data volume: 40 GB dimension.

<details markdown="1">
<summary>Solution</summary>

The DataFrame was materialised once into `InMemoryRelation`; later queries on the same plan hit the cache, not the table. Writes by another cluster do not invalidate this session's cache.

Fixes:
- Short-term: `spark.catalog.refreshTable("dim_customer")` (or `REFRESH TABLE`) before each report run, which invalidates and lets the cache rebuild; or `df.unpersist()` and re-read.
- Better: do not cache a changing table for hours; rely on the Databricks disk cache (file-keyed, immutable Parquet files, always consistent because Delta snapshots reference file names) and Delta data skipping. Cache only per-run, derived, reduced data.
- If the cache is genuinely needed for a few queries, scope it: read the table once per run, cache, run reports, `unpersist()` in a `finally`.

```python
def run_report():
    dim = spark.table("dim_customer").select("id", "segment", "region").cache()
    try:
        dim.count()
        return build(dim)
    finally:
        dim.unpersist()
```
</details>

### Scenario 4: partitioned write, tiny files

**Symptoms.** A job writes 1.2 TB/day partitioned by `country` (190 values) and `event_date`. Output has ~80,000 files averaging 15 MB; Delta reads are slow and listing/commit is slow. The dev uses `df.repartition(800).write.partitionBy("country").parquet(...)`. A few countries hold 40% of the data.

<details markdown="1">
<summary>Solution</summary>

`repartition(800)` is round-robin, so every task holds rows for most of the 190 countries; each task opens a writer per country, producing up to 800*190 files, most tiny, while hot countries still get many small files.

Fix: cluster by the partition column and size output per partition value.

Option A (AQE; simplest):

```python
(df.repartition("country")                # or hint("rebalance", "country")
   .write.partitionBy("country").mode("overwrite").parquet(out))
```
`repartition("country")` alone gives one task per country (hot countries get one giant task: skew). Prefer:

```python
spark.conf.set("spark.sql.adaptive.advisoryPartitionSizeInBytes", "256m")
(df.hint("rebalance", "country")           # AQE splits skewed, coalesces small
   .write.partitionBy("country").mode("overwrite").parquet(out))
```

Option B (manual salting): `repartition(n, "country", F.floor(F.rand(seed) * k))` with `k` chosen per size class (join on a small table `country -> k`).

Option C (Delta on Databricks): enable `delta.autoOptimize.optimizeWrite=true` (and `autoCompact`), or use liquid clustering (`CLUSTER BY (country, event_date)`), and run `OPTIMIZE`. Also question the partitioning: 190 countries x date over 1.2 TB/day is probably too fine; consider partition by date only and cluster by country.
</details>

### Scenario 5: driver OOM on a "small" result

**Symptoms.** A job ends with `.collect()` of a grouped result that is supposed to be small (10k rows) but fails with `Total size of serialized results ... bigger than spark.driver.maxResultSize (1024.0 MiB)`. The input is 5 TB of events; the code is:

```python
res = (events.groupBy("session_id").agg(F.collect_list("event").alias("events"))).collect()
```

<details markdown="1">
<summary>Solution</summary>

The grouping key `session_id` has tens of millions of values, and `collect_list` aggregates all event structs; the result is not small — the "10k rows" assumption was wrong (and per-session lists add overhead). Raising `maxResultSize` only moves the OOM to the driver heap.

Remedies:
- Decide what the consumer actually needs: aggregate further (`size(events)`, top events) in Spark and `collect` only the final small result.
- If the full result is needed, write to storage (`write.parquet`) and read incrementally.
- For driver-side iteration use `toLocalIterator()`.
- Validate the size before collecting: `res_df.count()` / `approx_count_distinct("session_id")`, and `limit` as a guard.
</details>

### Scenario 6: train/test leakage after retries

**Symptoms.** An ML team uses `train, test = df.randomSplit([0.8, 0.2], seed=42)` on a DataFrame built from a shuffle (`join` + `groupBy`) and saw (rarely) the same user in both train and test, only on days with spot-instance preemptions. Data: 300M rows.

<details markdown="1">
<summary>Solution</summary>

`randomSplit` relies on the same row order inside each partition for both evaluations (train and test are two lazy plans). Shuffle outputs are unordered across retries; with executor loss a recomputed partition can have a different row order, so the per-row random draws map to different rows -> overlap/omission.

Fixes (any):
1. Make the split a pure function of a stable key (best, also stable across runs and data refreshes):

```python
bucket = F.abs(F.xxhash64("user_id")) % 100
train = df.filter(bucket < 80)
test  = df.filter(bucket >= 80)
```
This also splits *by user* (the correct unit for leakage) instead of by row.
2. Materialise `df` before splitting: write to Delta (preferred), checkpoint, or `sortWithinPartitions` on a unique key before `randomSplit`.
</details>

---

## Review questions

**1. How does Spark decide where a stage ends, and how can you see it without the UI?**

At every `ShuffleDependency` (RDD) / `Exchange` (SQL). With RDDs, `rdd.toDebugString()` prints indentation changes (`+-` / `|`) at shuffle boundaries and a `ShuffledRDD`. For DataFrames, `df.explain()` shows `Exchange` nodes; `*(n)` prefixes are whole-stage-codegen *subtrees*, not stages, but each `Exchange` separates codegen groups. With AQE enabled the final plan (`AdaptiveSparkPlan isFinalPlan=true`) is only visible after execution (`df.explain()` before an action shows `isFinalPlan=false`; use the SQL tab).

**2. Why is `reduceByKey` preferred over `groupByKey`, and does the same logic apply to DataFrames?**

`reduceByKey` combines values per key inside each map task (`mapSideCombine=true`) so shuffle bytes shrink to roughly (#keys per partition). `groupByKey` ships every record and materialises all values of a key as an in-memory iterable in one reduce task (OOM on hot keys). For DataFrames, `groupBy().agg(sum/count/min/max/avg)` is always partial-then-final aggregation, so the equivalent of `reduceByKey` is the default. The `groupByKey` problem reappears with `collect_list`/`collect_set` (no shrinkage; large buffers) and with Dataset `groupByKey(...).mapGroups(...)`, which has no combiner (use `reduceGroups` or untyped `agg`).

**3. A job does `df.cache()` then `df.take(1)`, then `df.count()` and the Storage tab shows "Fraction Cached = 3%" after the first action and 100% after the second. Explain.**

`take(1)` scans only the first partition(s); only partitions that were actually *computed* get written to the BlockManager. `count()` computes all partitions, caching the rest. A subtle consequence: with `MEMORY_ONLY` RDD caching, partitions that don't fit are not stored and are recomputed every time (fraction stays < 100%); with `MEMORY_AND_DISK` they spill.

**4. You cache a DataFrame read from a Delta table, a downstream job later appends to the table. Does your cached DataFrame see the new rows?**

No. `df.cache()` binds to the data computed at first materialisation (and a plan that references a Delta snapshot resolved at analysis time). Delta also pins the snapshot per DataFrame definition in many cases. You must `spark.catalog.refreshTable`/`REFRESH TABLE`, or re-create the DataFrame via `spark.read.table(...)`. Conversely, `CACHE TABLE`-ed Delta tables are invalidated by writes performed *through the same Spark session* (the write path calls `recacheByPath`/`uncache`), but not by writes from other clusters/sessions.

**5. Compare `cache()` default levels for RDD vs DataFrame, and explain why "MEMORY_ONLY_SER" is less relevant for DataFrames.**

RDD `cache()` = `MEMORY_ONLY` (deserialised Java objects, drops partitions that don't fit). DataFrame `cache()` = `MEMORY_AND_DISK` and stores `CachedBatch` columnar compressed buffers (`DefaultCachedBatchSerializer`), so it's already compact and GC-friendly (large byte arrays, few objects). The deserialised/serialised choice mostly affects how the cached batches are held; the real lever for DataFrames is memory-vs-disk and replication.

**6. Your pipeline does `df.coalesce(1).write.parquet(...)` and went from 10 minutes to 3 hours after adding a Python UDF upstream. Why?**

`coalesce` is a narrow transformation, so Spark merges the final stage into a single task: the scan *and the UDF* for all input partitions now run in one task sequentially (and the Python worker is a single process). Parallelism upstream collapsed to 1. Fix: `repartition(1)` (adds a shuffle so upstream work stays parallel), or better skip single-file output; if one file is mandatory, write normally to a temp path and compact the small result in a second tiny job.

**7. `orderBy` vs `sortWithinPartitions` — which should you use before writing partitioned Parquet to maximise data skipping, and why?**

For per-file min/max skipping you want rows with similar values *within each file* clustered, which `sortWithinPartitions` provides cheaply after a `repartition` on the partition column(s) (no global range shuffle). A global `orderBy` gives cross-file ordering too (files cover disjoint ranges: best skipping on the sort key) but costs a sampling job + range shuffle and can be skewed by duplicates. On Delta/Databricks prefer `OPTIMIZE ... ZORDER BY` or liquid clustering (Module 06).

**8. Why can `df.orderBy("x").show()` finish quickly on 1 TB, but `df.orderBy("x").write.parquet(...)` takes long?**

`show()` adds a limit(21) on top: `orderBy+limit` becomes `TakeOrderedAndProject` (per-partition top-K heap, then merge). No range shuffle or full sort. The write needs the full global order: sampling job, range exchange of the full dataset, sorts, then write.

**9. What exactly happens with `df.limit(1_000_000).write...` and why do you get a single big file and a slow stage?**

The plan has `GlobalLimit` over `Exchange SinglePartition` over `LocalLimit`. All local-limit output (up to 1M rows from each partition!) is shuffled to a single reduce task, which applies the global limit and then writes its (single) partition. Slow single-task stage and a single file. Fix: do you need the limit? Otherwise `sample`/filter at the source, or `repartition` after the limit; for exact top-K, order+limit uses TakeOrderedAndProject but still collapses to one partition for big K.

**10. When is `checkpoint()` better than `cache()`? When is writing to Delta better than both?**

`cache()` keeps lineage and loses data on executor failure (recomputes). `checkpoint()` truncates lineage and is durable within an app. Use it for iterative jobs whose plan size/lineage explodes or on spot-heavy clusters where recompute is costly. Writing to Delta/Parquet is generally better in production because it keeps stats, can be inspected/restarted across applications, enables data skipping, and doesn't require a checkpoint directory cleanup strategy; the cost is a table to manage (use a scratch schema/TTL).

**11. What is wrong with this code and how do you fix it?**

```python
from pyspark.sql import functions as F
df = spark.read.parquet("/events").withColumn("id", F.monotonically_increasing_id())
a = df.filter("kind = 'a'")
b = df.filter("kind = 'b'")
a.join(b, "id")   # expected: matches the same original row?
```

`monotonically_increasing_id()` depends on partition index and row position within partition. Each branch recomputes the lineage; if the partitioning of the scan differs between executions (file listing order, AQE, different `maxPartitionBytes` effects on retry) IDs are not guaranteed stable; and since a row has one `kind`, the join is meaningless anyway. More generally, any non-deterministic column (`rand`, `uuid`, `monotonically_increasing_id`) used by multiple consumers must be materialised (`cache()` is not a guarantee against eviction; prefer write/checkpoint) before being consumed twice. Use stable business keys or hash (`xxhash64`) of content.

**12. Explain why `repartition(200, "k")` before a join sometimes eliminates the join's shuffle and sometimes does not.**

Catalyst's `EnsureRequirements` compares each child's `outputPartitioning` with the join's `requiredChildDistribution` (`ClusteredDistribution(joinKeys)`). `hashpartitioning(k, 200)` satisfies a requirement on `k` when the partition count matches what the join uses (or the other side is shuffled to match). If the user partitions both sides by the same key and same `n`, no further exchange is added. It fails to help if the join keys are a *different/superset* column list, if the `n` differs and the other side must match, or if a projection/`withColumn` destroys partitioning knowledge (e.g. rename the column or cast). It also gets complicated with AQE (user-specified `n` is kept; join may still add `ENSURE_REQUIREMENTS` exchange that AQE coalesces).

**13. What does `df.count()` do on a Parquet table with 1000 files and how do you make it cheaper?**

It prunes all columns (reads only footers / row group counts when possible; `Aggregate [count(1)]` with partial counts per task and a final single-partition combine). Cost is mostly file listing + opening files (the `openCostInBytes` factor). Make it cheaper with Delta (answer from log statistics when no filter: `SELECT COUNT(*)` can be served from metadata), fewer larger files, or by caching/storing a count.

**14. A job fails with `Total size of serialized results of N tasks (X) is bigger than spark.driver.maxResultSize`. What are your options?**

(1) Don't `collect` large data: aggregate/limit first, or write to storage. (2) Use `toLocalIterator()` for streaming consumption. (3) Raise `spark.driver.maxResultSize` (default `1g`; `0` = unlimited) *and* driver memory; remember the driver holds results in serialised then deserialised form. (4) For `treeReduce`-style needs use `treeAggregate`/`treeReduce`. (5) Large broadcast creation (collecting the build side to the driver) counts too: reduce what's broadcast.

**15. You call `df.cache()` on a DataFrame produced by an aggregation then run `df.filter(...)` actions many times. The Spark UI shows each action runs 200 tiny tasks. Why and how to fix?**

The cached relation holds 200 post-shuffle partitions (default `spark.sql.shuffle.partitions`). In versions/configs where AQE can't change the cached plan's partitioning the 200-partition layout is frozen. Fix: enable AQE coalescing and ensure `spark.sql.optimizer.canChangeCachedPlanOutputPartitioning` is `true` (recent versions), or explicitly `coalesce`/`repartition` to a sensible number before `cache()`.

**16. `foreach` vs `foreachPartition` vs `foreachBatch`: when each?**

`foreach` row-wise, executor-side, simplest but per-row overhead (connection per row if written naively). `foreachPartition` for batched writes with one connection per task. `foreachBatch` is a Structured Streaming sink hook (Module 07) giving a DataFrame per micro-batch on the driver for batch-style writes; semantics are at-least-once unless you make writes idempotent. For all executor-side side effects assume task retries and speculation run your code more than once for the same data.

**17. Describe how sort-based shuffle chooses a writer, and why Python `reduceByKey` is slower than DataFrame groupBy even with identical logic.**

See Section 1: bypass (<= 200 reducers, no combine), unsafe/serialized (relocatable serializer, no combine), sort writer (combine / fallback). RDD Python path pickles each record across the JVM<->Python boundary twice and the combine runs in Python; Spark SQL runs `partial_*` aggregates in generated JVM code on `UnsafeRow`s, so shuffled rows are compact binary and no Python process is involved, aside from Arrow-based UDFs where you opt in.

**18. How do `sample` and `randomSplit` produce non-disjoint train/test sets in a real incident, and how do you prevent it?**

`randomSplit` assigns each row to a split by evaluating a seeded random number per row within each partition, assuming the same row appears in the same partition position on each evaluation. If the input is recomputed with a different row order (non-deterministic upstream such as shuffle output without sort, or the source changing between the two evaluations) a row can land in both splits or neither. Prevent: cache/persist (or checkpoint/write) before `randomSplit`, or split deterministically by hash of a stable key: `F.abs(F.xxhash64("id")) % 100 < 80`.

---

## References

- Spark RDD Programming Guide (transformations, persistence, shuffle): https://spark.apache.org/docs/latest/rdd-programming-guide.html
- Spark SQL Performance Tuning (caching, partitioning hints, AQE): https://spark.apache.org/docs/latest/sql-performance-tuning.html
- Spark Configuration reference: https://spark.apache.org/docs/latest/configuration.html
- Spark SQL guide (hints, `SORT BY`, `TABLESAMPLE`, `CACHE TABLE`): https://spark.apache.org/docs/latest/sql-ref.html
- PySpark API reference: https://spark.apache.org/docs/latest/api/python/index.html
- Databricks documentation (caching, disk cache, compute): https://docs.databricks.com/
- Zaharia et al., "Resilient Distributed Datasets: A Fault-Tolerant Abstraction for In-Memory Cluster Computing" (NSDI 2012)
- Armbrust et al., "Spark SQL: Relational Data Processing in Spark" (SIGMOD 2015)
- Books: *Spark: The Definitive Guide* (Chambers, Zaharia); *High Performance Spark* (Karau, Warren); *Learning Spark, 2nd ed.* (Damji, Wenig, Das, Lee)
