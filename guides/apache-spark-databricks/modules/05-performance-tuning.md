# Module 05 — Performance Tuning

> **TLDR:** Find the slow stage, attribute its time to shuffle, skew, spill, GC or scan, then fix it in order of leverage: avoid work, balance work, make work cheaper, and only then add hardware.

## What you'll be able to do

- Read a physical plan and the Spark UI and attribute time to shuffle, skew, spill, GC, scan or serialization.
- Size shuffle partitions and input partitions from data volume, and know which AQE knobs override your choices.
- Diagnose and fix data skew using AQE, skew hints, salting and two-phase aggregation, and know which of these apply to which join types.
- Choose between broadcast hash, sort-merge, shuffle hash and broadcast nested loop joins, and predict what Catalyst/AQE will pick.
- Verify predicate and projection pushdown actually happened (and explain why it did not).
- Explain Catalyst (rules and CBO), Tungsten (whole-stage codegen, `UnsafeRow`, off-heap), AQE, DPP and speculative execution.
- Tune the unified memory model, GC, and serialization, and produce a defensible configuration for a given workload.

**Prerequisites:** [Module 01](01-spark-fundamentals.md) to [Module 04](04-transformations-and-actions.md), especially the stage/task model, `Exchange` operators and caching. Storage-layout tuning (Z-order, liquid clustering, `OPTIMIZE`) continues in [Module 06](06-delta-lake.md); deeper engine internals are in [Module 15](15-advanced-spark-internals.md).

---

## A tuning method before any knobs

```
1. Find the slow stage  (Spark UI -> Jobs -> Stages, sorted by duration)
2. Inside the stage, compare task metrics (Summary Metrics: min / 25% / median / 75% / max)
      max >> median          -> skew (data) or straggler (node)
      high GC time           -> memory / object churn
      spill (memory/disk)    -> too little execution memory per task / too few partitions
      shuffle read blocked   -> network / remote fetch / too many small blocks
      scheduler delay high   -> too many tiny tasks / driver bottleneck
      input size large       -> pushdown / pruning / file layout issue
3. Map to a fix in order of leverage:
      avoid work (filter early, prune columns/partitions, broadcast, skip shuffles)
      >  balance work (partition count, skew)
      >  make work cheaper (formats, codegen, serializers)
      >  give more resources
```

Always change one thing at a time and compare the **same** metric (stage time, shuffle bytes, spill) rather than wall-clock alone, since cluster noise and caching confound results.

Why this order? Each step down the list multiplies the gain of the steps after it. Skipping 90% of the input through partition pruning makes every later operator 10x cheaper. Tuning serializers on a job that reads 10x more data than it needs speeds up the wrong thing. Adding executors to a skewed stage leaves the one long task exactly as long as before, because a single task runs on a single core whatever the cluster size.

### Measuring a change reproducibly

`count()` is a poor benchmark: Catalyst can prune columns, skip whole operators, or answer it from metadata. Use the `noop` sink (Spark 3.0+), which runs the full plan, writes nothing, and keeps one job per run that you can find in the UI by its description.

```python
import time

def bench(df, label):
    spark.sparkContext.setJobDescription(label)       # shows up in the Jobs/SQL tabs
    t0 = time.perf_counter()
    df.write.format("noop").mode("overwrite").save()   # executes everything, writes nothing
    print(f"{label}: {time.perf_counter() - t0:.1f}s")

spark.conf.set("spark.sql.adaptive.enabled", "false")
bench(query(), "aqe-off")
spark.conf.set("spark.sql.adaptive.enabled", "true")
bench(query(), "aqe-on")
```

Run each variant at least twice and discard the first run. The first run warms the JIT, the OS page cache and (on Databricks) the disk cache, so it is usually the slowest. Then compare stage-level metrics in the SQL tab, not only the printed seconds.

---

## 1. Shuffle overview

### What causes shuffles

Any operation that needs rows with the same key (or global order) co-located: `groupBy`/aggregations, joins (except broadcast / already co-partitioned / bucketed), `distinct`, `repartition*`, `orderBy`, window functions with `partitionBy`, `intersect`/`except`, `cogroup`, and some `union`-based dedup. Each shows as `Exchange` in the plan.

### Why shuffles are expensive

```
Map task                                       Reduce task
 rows -> partition by hash(key) % N             fetch block (mapId, reduceId) from M map outputs
 serialize (UnsafeRow / Kryo / Java)            deserialize
 [optionally sort / combine / spill]            merge / aggregate / sort
 compress (lz4 default)                         (may spill)
 write 1 data + 1 index file to LOCAL DISK  ->  network (M x N logical blocks)
```

Costs, roughly in order of how often they dominate: (1) disk write + read of all shuffled bytes, (2) network transfer, (3) serialization/compression CPU, (4) M x N small-block overhead (many partitions x many map tasks -> millions of tiny fetches), (5) skew (one reducer fetching/processing a disproportionate share), (6) spill when a reducer's aggregation/sort buffer exceeds execution memory.

### Shuffle metrics to read in the UI

| Metric | Meaning | Red flag |
|---|---|---|
| Shuffle Write Size / Records | bytes written by map side | much larger than input after filter -> missed projection or combiner |
| Shuffle Read Size / Records | bytes fetched | max >> median -> skew |
| Shuffle Remote Reads / Local Blocks | locality of fetch | high remote fetch wait -> network/disk bottleneck |
| Spill (Memory) / Spill (Disk) | data that did not fit in execution memory | any large number -> raise partitions or memory |
| Fetch wait time | time blocked on shuffle fetch | high -> overloaded shuffle service/disks |

### Reducing shuffle cost

1. **Eliminate it:** broadcast the small side; pre-partition/bucket tables on the join key (`bucketBy`); reuse partitioning (`repartition(n, key)` once, then several key-based operations); use `mapValues` / avoid `map` that drops partitioners on RDDs.
2. **Shrink it:** filter and project before the shuffle (Catalyst usually does, but UDFs and `cache()` can block it); use algebraic aggregates (map-side combine); avoid `collect_list` over wide structs; select only needed columns before `distinct`.
3. **Tune it:** right-size partitions (Section 2), keep AQE on, `spark.shuffle.compress=true`, `spark.io.compression.codec` (`lz4` default; `zstd` often smaller, more CPU), `spark.shuffle.file.buffer` (default `32k`), `spark.reducer.maxSizeInFlight` (`48m`), `spark.shuffle.io.maxRetries` (`3`) / `spark.shuffle.io.retryWait` (`5s`) for flaky nodes.
4. **Move it off the executors:** use the external shuffle service, or push-based shuffle (`spark.shuffle.push.enabled`, Spark 3.2+, YARN only, default `false`), or graceful decommissioning with fallback storage on Kubernetes (`spark.storage.decommission.fallbackStorage.path`). These keep shuffle files available when executors are removed. Without them, losing an executor also loses its map outputs, and the parent stage has to be recomputed (`FetchFailedException` followed by a stage retry).

### Why "eliminate" beats "tune"

A shuffle is a full barrier. Every map task must finish writing before reducers can do useful work, so a slow map task delays the whole next stage. The shuffled bytes also hit local disk twice (write, then read) and cross the network once. Tuning knobs like buffer sizes or codecs make those steps somewhat cheaper. Removing the `Exchange` (broadcast, bucketing, reusing an existing partitioning) removes the barrier, the disk I/O and the network transfer all at once. Count the `Exchange` nodes in `explain()` before and after a change. That count is the most direct measure of shuffle work.

```python
# Reuse one hash partitioning for two key-based operations: one Exchange instead of two
from pyspark.sql import functions as F
orders = spark.range(1_000_000).selectExpr("id % 5000 AS customer_id", "id AS amount")
p = orders.repartition(400, "customer_id")
per_cust = p.groupBy("customer_id").agg(F.sum("amount").alias("total"))
ranked = p.join(per_cust, "customer_id")      # both children already hash-partitioned on customer_id
ranked.explain()
# expect exactly one shuffle: Exchange hashpartitioning(customer_id, 400), REPARTITION_BY_NUM
# (a BroadcastExchange may also appear if the small aggregate side gets broadcast)
```

### Shuffle files and disk

- Written under `spark.local.dir` (comma-separated; default `/tmp`; on YARN set by NodeManager local dirs; Databricks uses local NVMe). Fill-up of local disk is a common failure (`No space left on device`). Use instance types with local SSD, or `spark.local.dir` on bigger volumes.
- Shuffle files are removed by `ContextCleaner` when the shuffle's RDD is garbage collected on the driver; **if the driver holds a reference** (e.g. a DataFrame variable kept in a notebook) the files remain. Hence "skipped stages" and reuse, but also disk growth in long notebooks.
- **Shuffle reuse (`ReusedExchange`):** Spark detects identical Exchange subplans in one query and reuses output (`spark.sql.exchange.reuse`, default `true`; plan shows `ReusedExchange`). Self-joins/unions of the same aggregate benefit.

```python
df = spark.range(10_000_000).selectExpr("id % 1000 as k", "id as v")
agg = df.groupBy("k").sum("v")
agg.join(agg.withColumnRenamed("sum(v)", "s2"), "k").explain()
# look for ReusedExchange in the second branch
```

### Version/Databricks notes

- Spark 3.0+: AQE reads shuffle statistics (map output sizes) after each shuffle stage to re-plan (Section 10).
- Spark 3.2+: push-based shuffle (YARN), `REBALANCE`.
- Spark 3.5/4.0: `spark.sql.shuffle.partitions` default is still `200`. On Databricks, `spark.sql.shuffle.partitions` can be set to `auto` (auto-optimized shuffle, partitions derived from input size) and SQL warehouses/serverless manage it for you; verify per runtime.
- Databricks Photon uses its own native shuffle implementation for supported operators; the config knobs largely carry over.

---

## 2. Partitioning strategy

### Three kinds of partitions (do not conflate)

| Where | Controlled by | Typical target |
|---|---|---|
| **Input** (scan) partitions | `spark.sql.files.maxPartitionBytes` (`128MB`), `spark.sql.files.openCostInBytes` (`4MB`), `spark.sql.files.minPartitionNum` (default: default parallelism); source splittability | 128-256 MB per task |
| **Shuffle** (post-exchange) partitions | `spark.sql.shuffle.partitions` (`200`), `repartition(n)`, AQE | 100-200 MB of shuffled data per task (compressed shuffle bytes are smaller than in-memory) |
| **Output** (write) partitions / files | final partitioning, `partitionBy` layout | 128 MB - 1 GB per file; Delta default target 128 MB-1 GB depending on features |

`spark.default.parallelism` only affects RDD operations without an explicit partition count (and `parallelize`).

### How input partitions are computed (file sources)

```
maxSplitBytes = min(maxPartitionBytes, max(openCostInBytes, totalBytes / minPartitionNum))
where totalBytes = sum(file sizes + openCost per file)
Files are split at maxSplitBytes (if splittable) and bin-packed into partitions up to maxSplitBytes.
```

Consequences: millions of tiny files -> per-file `openCostInBytes` makes tasks hold ~32 small files each, but listing and open overhead still dominates (fix at the storage layer: compaction). Non-splittable inputs (gzip CSV/JSON, some custom formats) cap parallelism at the number of files; `repartition` after read to spread downstream work. Parquet/ORC/Avro (block-compressed) and Delta are splittable (by row group/stripe).

### Sizing shuffle partitions

```
partitions ~= shuffle_bytes_after_compression / 128-200 MB          (lower bound)
partitions >= total_cores * 2..4                                      (utilisation)
partitions <= ~ 10-20k for typical drivers (scheduling and map-output tracker overhead)
```

Worked numbers: 2 TB shuffle on 400 cores -> 2 TB / 150 MB ~= 14,000 partitions (>= 1,600 for cores). A 20 GB shuffle on the same cluster: 20 GB / 150 MB ~= 135 -> but below 400 cores; use ~400 to saturate, tasks of 50 MB are OK.

Rules of thumb:

- **Too few partitions:** huge tasks -> spill, GC, OOM, poor parallelism, long straggler tails. Symptoms: spill > 0, task time >> 2 minutes, fewer tasks than cores.
- **Too many partitions:** scheduler overhead (~ms per task), tiny tasks (<100 ms), many small shuffle blocks (M x N), tiny output files.
- With AQE on, **set `spark.sql.shuffle.partitions` high** (e.g. the largest plausible need or `spark.sql.adaptive.coalescePartitions.initialPartitionNum`) and let coalescing shrink it; without AQE you must pick one number for every shuffle in the application.

```python
spark.conf.set("spark.sql.adaptive.enabled", "true")                         # default true since 3.2
spark.conf.set("spark.sql.adaptive.coalescePartitions.initialPartitionNum", "4000")
spark.conf.set("spark.sql.adaptive.advisoryPartitionSizeInBytes", "128m")   # default 64MB
spark.conf.set("spark.sql.adaptive.coalescePartitions.parallelismFirst", "false")  # honour advisory size
```

### Partitioning for storage layout (`partitionBy`)

- Partition columns must be **low cardinality** (date, country, tenant tier), never high-cardinality IDs. Rule of thumb: each partition directory should hold >= 1 GB of data (Databricks guidance for Delta is "partition only for tables > 1 TB, and each partition >= 1 GB"; on newer runtimes prefer liquid clustering, Module 06).
- Too many partitions -> small files, expensive listing, metadata overhead (Hive metastore partition count issues).
- Dynamic partition overwrite: `spark.sql.sources.partitionOverwriteMode=dynamic` (default `static`) to overwrite only partitions present in the data.

### Bucketing

```python
(df.write.bucketBy(64, "customer_id").sortBy("customer_id")
   .mode("overwrite").saveAsTable("sales.orders_b"))
```

- Eliminates shuffles (and sort if `sortBy`) for joins/aggregations on the bucket key when both sides are bucketed on the same key with compatible bucket counts (`spark.sql.sources.bucketing.enabled` default `true`; `spark.sql.bucketing.coalesceBucketsInJoin.enabled` (default `false`) allows differing counts when one is a multiple of the other).
- Works only with Hive-style tables (`saveAsTable`) with a metastore; **not supported for Delta tables** (use Z-order/liquid clustering instead).
- Bucket count is fixed at write time, files per bucket explode when combined with `partitionBy` (partitions x buckets x writers).

### Controlling partition counts in code

```python
df.rdd.getNumPartitions()                       # current
df.repartition(400, "customer_id")              # exact n, hash by key
df.repartitionByRange(400, "ts")                # range
df.coalesce(100)                                # narrow shrink
# Partition size distribution diagnostic
from pyspark.sql import functions as F
(df.withColumn("pid", F.spark_partition_id())
   .groupBy("pid").count()
   .agg(F.min("count"), F.expr("percentile_approx(count, 0.5)"), F.max("count"))
   .show())
```

### Partitioning pitfalls

- Changing `spark.sql.shuffle.partitions` mid-session in Structured Streaming does **not** change existing stateful queries (state partition count is fixed in the checkpoint).
- `repartition(n)` explicit `n` is honoured by AQE (not coalesced); only Exchanges whose `n` came from `spark.sql.shuffle.partitions` are candidates.
- Wide tables: partition *bytes* matter, not row counts; 200 partitions x 1 GB each will spill even with small row counts.

---

## 3. Skew handling

### Recognising skew

- Stage with 1 or few tasks running long while others finish (UI: Event Timeline, summary metrics max >> 75th percentile for duration and shuffle read size).
- Spill and OOM confined to a few tasks.
- Hot key diagnosis:

```python
(df.groupBy("join_key").count()
   .orderBy(F.desc("count")).limit(20).show())      # top-K via TakeOrderedAndProject
```

Typical hot keys: `NULL`, empty string, `-1`/`unknown`, default tenants, bot users, popular products. **NULL keys deserve special handling:** in an inner join they never match but still hash to a single partition on the shuffle side; filter or split them out before joining.

### Where skew bites

| Operation | Effect |
|---|---|
| Sort-merge join | reducer for hot key gets disproportionate rows from one/both sides |
| `groupBy` | hot key group aggregated by one task (partial aggregation mitigates when algebraic) |
| Window `partitionBy(hot key)` | one task sorts/windows the whole hot partition (no partial agg) |
| `groupByKey`/`collect_list` | hot key must fit in memory -> OOM |
| `repartition(key)` / `partitionBy` writes | giant files from hot partitions |

### Technique 1: AQE skew join

```python
spark.conf.set("spark.sql.adaptive.enabled", "true")
spark.conf.set("spark.sql.adaptive.skewJoin.enabled", "true")                          # default true
spark.conf.set("spark.sql.adaptive.skewJoin.skewedPartitionFactor", "5")               # default 5
spark.conf.set("spark.sql.adaptive.skewJoin.skewedPartitionThresholdInBytes", "256MB") # default 256MB
spark.conf.set("spark.sql.adaptive.advisoryPartitionSizeInBytes", "64MB")              # split target
```

A reduce partition is **skewed** iff `size > skewedPartitionFactor * median partition size` **AND** `size > skewedPartitionThresholdInBytes`. AQE then splits the skewed partition on the skewed side into sub-partitions (by map-output ranges, each ~`advisoryPartitionSizeInBytes`) and **replicates** the matching partition of the other side to each sub-task:

```
 before:                              after (AQE OptimizeSkewedJoin):
 L part 7 (2 GB) <-> R part 7 (50MB)   L part 7a (200MB) <-> R part 7 (50MB)
                                       L part 7b (200MB) <-> R part 7 (50MB)  ... (10 tasks)
```

Limits and gotchas:
- Works for **sort-merge joins** (and, in recent versions, shuffled hash joins), and only on the side that is safe to split for the join type:

  | Join type | Side AQE may split |
  |---|---|
  | Inner, cross | either side |
  | Left outer, left semi, left anti | left only |
  | Right outer | right only |
  | Full outer | neither |

  The rule follows from correctness. If AQE split the *non-preserved* side of an outer join, every sub-task would see only part of the matches, and each would emit the same preserved row as "unmatched" with nulls. That produces wrong, duplicated output.
- AQE splits a partition along **map-output boundaries**: each sub-partition is a contiguous range of map tasks' blocks for that reducer. A hot key whose rows come from many map tasks splits well. If almost all of a hot key's rows come from a single map task (for example, input that was already sorted or clustered by that key), the partition cannot be cut finer than that one block.
- Does **not** handle skew in `groupBy`/window/`distinct`; there partial aggregation mitigates algebraic aggregates, but windows need manual treatment.
- Skew thresholds are based on *shuffle bytes*, not row counts; a key with many tiny rows may fall below 256 MB while still being slow.
- Databricks runtimes include additional skew optimizations (e.g. in Photon and `spark.databricks.adaptive.*` settings), plus skew hints.

### Technique 2: SKEW hint (Databricks)

```sql
SELECT /*+ SKEW('orders', 'customer_id') */ *
FROM orders o JOIN customers c ON o.customer_id = c.customer_id;
```

The `SKEW` hint is a **Databricks Runtime** feature (documented in the Databricks SQL hints reference). It is not part of open-source Apache Spark 3.5 SQL hints (which are `BROADCAST`, `MERGE`, `SHUFFLE_HASH`, `SHUFFLE_REPLICATE_NL`, `COALESCE`, `REPARTITION`, `REPARTITION_BY_RANGE`, `REBALANCE`). Prefer AQE where possible; the hint is mainly useful where skew is known in advance and AQE statistics are unavailable. Check current Databricks docs for support status on your runtime.

### Technique 3: Salting

**Aggregation salting (two-phase):**

```python
from pyspark.sql import functions as F
K = 32
salted = (df.withColumn("salt", (F.rand(7) * K).cast("int"))
            .groupBy("k", "salt").agg(F.sum("v").alias("s"), F.count("*").alias("c")))
final = salted.groupBy("k").agg(F.sum("s").alias("s"), F.sum("c").alias("c"))
```
Only valid for decomposable aggregates (sum/count/min/max; avg = sum/count; approx_count_distinct via HLL sketches; not exact median).

**Join salting (skewed large side, replicate the other side):**

```python
K = 16
big_s   = big.withColumn("salt", (F.rand(3) * K).cast("int"))
small_s = small.withColumn("salt", F.explode(F.array(*[F.lit(i) for i in range(K)])))
joined  = big_s.join(small_s, ["k", "salt"]).drop("salt")
```

**Salt only hot keys** to avoid exploding the whole small side:

```python
hot = [r["k"] for r in big.groupBy("k").count().filter("count > 50000000").collect()]   # small list
hot_b = F.broadcast(spark.createDataFrame([(k,) for k in hot], "k string"))

big_hot   = big.join(hot_b, "k", "left_semi")
big_cold  = big.join(hot_b, "k", "left_anti")
small_hot = small.join(hot_b, "k", "left_semi")
small_cold = small.join(hot_b, "k", "left_anti")

res = (big_cold.join(small_cold, "k")
       .unionByName(
         big_hot.withColumn("salt", (F.rand() * K).cast("int"))
                .join(small_hot.withColumn("salt", F.explode(F.array(*[F.lit(i) for i in range(K)]))), ["k", "salt"])
                .drop("salt")))
```
Better still: broadcast `small_hot` and join `big_hot` with a **broadcast join** (no salt) when the hot-key slice of the small side is small.

### Technique 4: Isolate hot keys and NULLs

Process `NULL`/default keys separately (they usually do not match in an inner join anyway), broadcast the hot slice, union results.

### Technique 5: Avoid the shuffle

Broadcast join, bucketing, or pre-aggregating the large side before the join (reduce to one row per key).

### Technique 6: Skew in windows and writes

For windows, add an extra partition column (e.g. a bucket of `rand()` for associative running totals computed in two phases) or compute per-chunk partial results then combine.

### Skew handling decision table

| Situation | First choice |
|---|---|
| SMJ with skewed key, AQE available | AQE skew join (verify `OptimizeSkewedJoin` with `explain`/UI "skew join" in SQL tab: `AQEShuffleRead ... skewed`) |
| One side small enough | Broadcast |
| Skew in groupBy with algebraic aggregates | Partial aggregation already helps; add salting if still skewed |
| Skew in window | Manual: split hot keys, pre-aggregate, two-phase |
| NULL/sentinel keys | Filter/split before join |
| Full outer join skew | AQE can't help; split keys manually or restructure as two left joins + union |

### Reproducing skew to practise on

The fastest way to learn the UI signatures is to build a skewed join on purpose and look at it with AQE skew handling off and on. The thresholds are lowered so that a laptop-sized dataset counts as skewed.

```python
from pyspark.sql import functions as F

spark.conf.set("spark.sql.autoBroadcastJoinThreshold", "-1")      # force a sort-merge join
spark.conf.set("spark.sql.adaptive.enabled", "true")
spark.conf.set("spark.sql.adaptive.skewJoin.skewedPartitionThresholdInBytes", "4MB")
spark.conf.set("spark.sql.adaptive.advisoryPartitionSizeInBytes", "4MB")

# 80% of rows share key 0; the rest are spread over 10k keys
facts = spark.range(20_000_000).select(
    F.when(F.rand(1) < 0.8, F.lit(0)).otherwise((F.col("id") % 10_000) + 1).alias("k"),
    F.col("id").alias("v"))
dims = spark.range(10_001).select(F.col("id").alias("k"), (F.col("id") * 2).alias("attr"))

for enabled in ["false", "true"]:
    spark.conf.set("spark.sql.adaptive.skewJoin.enabled", enabled)
    facts.join(dims, "k").write.format("noop").mode("overwrite").save()
```

With `skewJoin.enabled=false`, the join stage's task summary shows one task with most of the shuffle read. With it on, the SQL tab's `AQEShuffleRead` node reports "number of skewed partitions: 1" and a count of skewed splits, and the task durations even out. The dimension partition for key 0 is read once per split, which is the replication cost AQE pays for balance.

---

## 4. Broadcast join

### Mechanism

```
 driver  <-- collect small side (executes as a job) --  executors
 driver  --- broadcast (torrent-like, TorrentBroadcast) --> every executor
 each probe-side task: build/lookup HashedRelation (in-memory hash table, UnsafeHashedRelation / LongHashedRelation), stream big side, NO shuffle
```

Spark 3.x collects the build side to the driver, builds the `HashedRelation` there, then broadcasts it; each executor caches it for the duration of the query. Memory is needed on the driver (the collected, serialized and then hashed data) *and* on every executor.

### Thresholds and config

| Config | Default | Meaning |
|---|---|---|
| `spark.sql.autoBroadcastJoinThreshold` | `10MB` | max *estimated* size of a relation to auto-broadcast; `-1` disables auto broadcast |
| `spark.sql.broadcastTimeout` | `300` (seconds) | time to wait for the broadcast to complete; exceeded -> `SparkException: Could not execute broadcast in 300 secs` |
| `spark.sql.adaptive.autoBroadcastJoinThreshold` | unset (falls back to `autoBroadcastJoinThreshold`) | threshold AQE uses at runtime with *actual* sizes |
| `spark.sql.adaptive.localShuffleReader.enabled` | `true` | after AQE converts SMJ -> BHJ, reads shuffle data locally, avoiding network |
| `spark.driver.maxResultSize` | `1g` | broadcast data passes through the driver; hard cap |
| `spark.sql.broadcastTimeout` | see above | |

The 10 MB default is deliberately conservative. Estimated sizes come from file sizes (for Parquet: compressed bytes! the *in-memory* hash table can be 3-10x larger) or from CBO statistics when `ANALYZE TABLE ... COMPUTE STATISTICS` was run. Decompressed Parquet that expands >10x is a classic cause of broadcast OOM.

### Forcing and preventing

```python
from pyspark.sql.functions import broadcast

big.join(broadcast(small), "k")                                  # DataFrame hint
big.join(small.hint("broadcast"), "k")                           # equivalent
```
```sql
SELECT /*+ BROADCAST(c) */ * FROM orders o JOIN customers c ON o.cid = c.cid;
-- BROADCASTJOIN and MAPJOIN are aliases
```
(To disable automatic broadcast for a session: `spark.conf.set("spark.sql.autoBroadcastJoinThreshold", -1)`. Other strategy hints: `MERGE`, `SHUFFLE_HASH`, `SHUFFLE_REPLICATE_NL`; priority BROADCAST > MERGE > SHUFFLE_HASH > SHUFFLE_REPLICATE_NL.)

### Which side can be broadcast

| Join type | Broadcastable (build) side |
|---|---|
| Inner | either |
| Left outer, left semi, left anti | **right** side only |
| Right outer | **left** side only |
| Full outer | neither (BHJ not supported; falls to SMJ/SHJ) |
| Left semi/anti with broadcast left? | not supported (build side must be the "other" side) |

Broadcast of the *preserved* side of an outer join is not possible because a hash lookup per probe row from the other side cannot emit unmatched build rows without an extra pass; Spark handles this only with `BroadcastNestedLoopJoin` (non-equi conditions).

### Limitations and failure modes

- Hard limits: a broadcast relation is capped at roughly 8 GB and about 512 million rows (`BroadcastExchangeExec` fails with "Cannot broadcast the table that is larger than 8GB" / "...over 512 millions rows"); practical limits from driver/executor memory hit much earlier.
- **Driver memory:** build side is collected: `spark.driver.memory`/`maxResultSize` must accommodate it. Multiple concurrent broadcasts multiply memory.
- **Executor memory:** every executor holds a copy (in the storage/off-heap region as broadcast blocks). 2 GB build x 100 executors = 200 GB cluster-wide.
- **Timeouts:** large or slow-to-compute build sides (a broadcast of an expensive subquery) time out at 300 s. The broadcast build runs in a separate thread pool while other stages proceed.
- **Stale estimates:** a cached/non-stat'd subquery may be mis-estimated; use AQE (runtime stats) or explicit hints.
- **Notebook/compute:** serverless and Databricks SQL warehouses set sizing automatically; Photon supports broadcast hash joins natively.
- Memory estimation trick: `df.cache().count()` then read size from Storage tab (columnar compressed in-memory size) — still smaller than the hash table size; budget ~2-4x.

### AQE-driven broadcast (runtime conversion)

If either side's *actual* post-shuffle size is under `spark.sql.adaptive.autoBroadcastJoinThreshold` after filters, AQE converts SMJ -> BHJ (the shuffle for the small side has already happened, but the large side's shuffle is skipped if not yet executed; and with `localShuffleReader`, the big side reads local). This is why a join whose static estimate was huge can still run as a broadcast.

### Broadcast variables (RDD-level) vs broadcast joins

`sc.broadcast(obj)` is for arbitrary driver-side lookups inside UDFs/RDD closures; unrelated to join planning but shares `TorrentBroadcast` and `spark.broadcast.blockSize` (`4m`), `spark.broadcast.compress` (`true`).

```python
lookup = spark.sparkContext.broadcast(dict_from_driver)       # use when UDF needs a small map
@F.udf("string")
def tag(k): return lookup.value.get(k, "unknown")
# Prefer a join against a broadcast DataFrame; UDF lookups defeat codegen & pushdown.
```

---

## 5. Join strategies compared

### Strategy selection (`JoinSelection`, equi-joins)

Order of consideration (with no hints):

```
1. Broadcast hash join (BHJ)        if one side (that can be built for the join type) is <= autoBroadcastJoinThreshold
2. Shuffle hash join (SHJ)          if spark.sql.join.preferSortMergeJoin=false AND one side is "much smaller"
                                    (canBuildLocalHashMap: size < autoBroadcastThreshold * numShufflePartitions)
                                    AND that side is >= 3x smaller than the other
3. Sort-merge join (SMJ)            default for large-large equi-joins when keys are sortable
4. Broadcast nested loop join       non-equi / no equi keys, one side small enough (or last resort)
5. Cartesian product                inner non-equi join with no broadcastable side -> needs spark.sql.crossJoin.enabled (default true in 3.x)
```

Hints override: `BROADCAST` > `MERGE` > `SHUFFLE_HASH` > `SHUFFLE_REPLICATE_NL`.

```mermaid
flowchart TD
    A["Join with equi-keys?"] -->|no| N["Broadcast nested loop join if one side is small, else cartesian product"]
    A -->|yes| H{"Join hint present?"}
    H -->|yes| HS["Use hinted strategy if valid for the join type"]
    H -->|no| B{"Buildable side under broadcast threshold?"}
    B -->|yes| BHJ["Broadcast hash join"]
    B -->|no| P{"preferSortMergeJoin = false and one side much smaller?"}
    P -->|yes| SHJ["Shuffle hash join"]
    P -->|no| SMJ["Sort-merge join"]
    SMJ -.->|"AQE: actual size small"| BHJ
```

The dotted edge matters in practice. The static choice uses *estimates*, while AQE revisits it after the shuffle stages run, using *measured* sizes. So the plan you see before execution (`isFinalPlan=false`) can differ from the plan that actually ran.

### Comparison

| | Broadcast hash join | Shuffle hash join | Sort-merge join |
|---|---|---|---|
| Shuffle | none (build side broadcast) | both sides shuffled | both sides shuffled |
| Sort | none | none | both sides sorted per partition |
| Memory | build side fully in each executor | per-partition hash table of the build side must fit in execution memory (**OOM-prone**, spills not supported for the hash map in SHJ — it can fail rather than spill) | streaming merge, spills gracefully |
| Best when | one side tiny | one side moderately smaller, no sort wanted | both large; robust default |
| Skew sensitivity | none (no shuffle) | high (hot key's build rows in one hash table) | moderate; AQE skew join handles it |
| Join types | all except full outer (side-dependent) | all (3.1+ supports full outer) | all |
| Plan node | `BroadcastHashJoin` | `ShuffledHashJoin` | `SortMergeJoin` |

### SMJ internals

1. Exchange both sides by `hashpartitioning(joinKeys, N)`.
2. `Sort` each side's partition by key (`UnsafeExternalSorter`, spillable).
3. Merge with a two-pointer scan. For duplicate keys, the buffered side's matching rows are held in an `ExternalAppendOnlyUnsafeRowArray`, which switches to a spillable sorter beyond `spark.sql.sortMergeJoinExec.buffer.in.memory.threshold` and spills per `spark.sql.sortMergeJoinExec.buffer.spill.threshold`. A key that is hot on *both* sides makes this buffer huge and the output explosive (n x m rows for that key). No join algorithm fixes that; deduplicate or pre-aggregate one side.
4. Interaction with sort-order reuse: if inputs are already sorted/bucketed on the key, the `Sort` and `Exchange` are elided.

### SHJ notes

- Enabled by `SHUFFLE_HASH` hint or `spark.sql.join.preferSortMergeJoin=false`.
- 3.1+ supports build-side selection for all join types (including full outer); the build side is the smaller side where allowed.
- In Photon on Databricks, hash joins (shuffled) are the common implementation and are spill-capable; do not assume open-source SHJ OOM behaviour applies.
- If the build partition does not fit memory -> `OutOfMemoryError: Unable to acquire ... bytes of memory`/hash map growth failures. Use only when you know the smaller side's partitions are small (raise `shuffle.partitions` to shrink per-partition build size).

### Non-equi joins

```python
# range / inequality join -> BroadcastNestedLoopJoin or CartesianProduct (O(n*m))
events.join(windows, (events.ts >= windows.start) & (events.ts < windows.end))
```
Mitigations: add an equi key (bucket the time, e.g. `hour`) and then filter; Databricks "range join" optimisation (`/*+ RANGE_JOIN(t, 10) */` on DBR) with bin size hint for interval overlap; broadcast the smaller side.

### Reading the plan

```
== Physical Plan ==
AdaptiveSparkPlan isFinalPlan=true
+- BroadcastHashJoin [k#1], [k#9], Inner, BuildRight, false
   :- ...
   +- BroadcastQueryStage 2
      +- BroadcastExchange HashedRelationBroadcastMode(...)
```
```
SortMergeJoin [k#1], [k#9], Inner
:- Sort [k#1 ASC NULLS FIRST], false, 0
:  +- Exchange hashpartitioning(k#1, 200), ENSURE_REQUIREMENTS
```
The UI SQL tab shows per-operator metrics: "number of output rows", "data size", "spill size" (sort), "build side size" (hash).

### Practical guidance

- Default to SMJ + AQE for large-large; broadcast when you know a side is small after filtering (hint it — estimates before filters are often wrong).
- For repeated joins on the same large keys, bucket or `repartition(key)` once and persist.
- Always filter and project both sides before the join; Catalyst pushes filters but UDF-based filters and `cache()` may block it.
- Join key type mismatches (`int` vs `string`) cause implicit casts that disable pushdown/bucketing and can change semantics; cast explicitly.

---

## 6. Predicate pushdown

### Levels of pushdown

```
SQL/DF filter
  |-- Catalyst: PushDownPredicates, CombineFilters, InferFiltersFromConstraints, ... move filter close to scan
  |-- Partition pruning:  filter on partition columns -> only matching directories listed/read   (PartitionFilters)
  |-- Data source filters: translated to sources.Filter and handed to the reader   (PushedFilters)
  |      Parquet : row-group min/max statistics, dictionary filtering, bloom filters, page index (column index)
  |      ORC     : stripe/row-group statistics, bloom filters
  |      JDBC    : becomes a WHERE clause in the generated SQL
  |      Delta   : file-level data skipping from stats in the transaction log (min/max/nullCount of first 32 columns by default)
  '-- Remaining Filter node above scan: re-applies filter on rows (pushdown is a *hint* for skipping, not a guarantee)
```

### Verify with `explain`

```python
df = spark.read.parquet("/lake/events").filter("event_date = '2025-06-01' AND user_id = 42 AND upper(country) = 'DE'")
df.explain(True)
# FileScan parquet [...]
#   PartitionFilters: [isnotnull(event_date#5), (event_date#5 = 2025-06-01)]
#   PushedFilters:    [IsNotNull(user_id), EqualTo(user_id,42)]
#   (the upper(country) predicate is NOT pushed -> evaluated after scan)
```

Look for `PartitionFilters` (directory pruning), `PushedFilters` (reader-level), `DataFilters`, and in the SQL tab: "number of files read", "files pruned", "metadata time", "scan time", and for Delta "number of files skipped" (on Databricks).

### What is pushed and what is not

| Pushed | Not pushed (usually) |
|---|---|
| `=`, `<`, `<=`, `>`, `>=`, `IN`, `IS NULL`, `IS NOT NULL`, `AND`, `OR`, `NOT`, `StartsWith/EndsWith/Contains` (Parquet supports some) | filters wrapped in **UDFs** (Python/Scala), non-deterministic functions, most expressions on columns (`upper(col) = ..`, `col + 1 > 5`, `cast(col as ...)` on the column side) |
| comparisons of a column with a literal of the same type | type-mismatched comparisons causing a cast on the column (e.g. string column vs int literal) |
| partition column equality / ranges / IN | filters on nested fields in older versions (Parquet nested pushdown: `spark.sql.optimizer.nestedPredicatePushdown.supportedFileSources` default `parquet,orc`) |
| `LIKE 'abc%'` (as `StartsWith`) | `LIKE '%abc%'` on some sources; regex |
| join-derived filters via `InferFiltersFromConstraints` (e.g. `a.k = b.k AND a.k > 5` -> also `b.k > 5`) | filters that depend on another table's values (unless DPP/runtime filters) |

Configs: `spark.sql.parquet.filterPushdown` (`true`), `spark.sql.orc.filterPushdown` (`true`), `spark.sql.parquet.pushdown.inFilterThreshold` (default `10`), `spark.sql.optimizer.inSetConversionThreshold` (default `10`), `spark.sql.parquet.aggregatePushdown` (default `false`, 3.3+: MIN/MAX/COUNT from footer stats), `spark.sql.parquet.recordLevelFilter.enabled` (default `false`; lets the parquet-mr reader drop non-matching records itself, and only takes effect when the vectorized reader is off, so it is rarely worth enabling).

### Pitfalls and fixes

1. **Cast on the column side** kills pushdown and partition pruning:
   ```python
   df.filter(F.col("event_date").cast("string") == "2025-06-01")    # BAD for date partition col
   df.filter(F.col("event_date") == F.lit("2025-06-01").cast("date")) # GOOD (literal cast)
   ```
2. **Python UDF filters:** replace with built-in functions; if unavoidable, apply built-in coarse filters first so the UDF sees fewer rows.
3. **Cache barrier:** filters applied *after* `df.cache()` cannot skip files (see Module 04).
4. **Filter after a join/aggregate that references an aggregate** cannot be pushed below the aggregate (unless it only references grouping keys; Catalyst handles that case).
5. **`OR` across partition and non-partition columns** cannot prune partitions.
6. **Schema mismatch / `mergeSchema`:** pushdown into Parquet uses file schema; columns missing in some files evaluate as nulls and may disable skipping for those files.
7. **Statistics quality:** Parquet min/max are only useful if data is *clustered* on the filter column. Random order = every row group's min/max spans the whole domain, so nothing is skipped. Cluster data on write (sort, Z-order, liquid clustering, bucketing) — see Module 06.
8. **Delta data skipping** only uses stats for the first `delta.dataSkippingNumIndexedCols` (default `32`) columns; long strings (>32 chars) have truncated stats; reorder columns or set `delta.dataSkippingStatsColumns` (newer runtimes) for filter columns.
9. **JDBC:** only simple predicates push down; `pushDownPredicate` (default `true`), `pushDownAggregate`, `pushDownLimit`, `pushDownOffset`, `pushDownTableSample` options exist per-source in 3.3+/3.5. For large tables use `partitionColumn/lowerBound/upperBound/numPartitions` for parallel reads.
10. **Bloom filters (Parquet):** write with `parquet.bloom.filter.enabled#col=true` options; reader uses them for equality/IN predicates on high-cardinality columns. On Databricks Delta, use Bloom filter *indexes* (`CREATE BLOOMFILTER INDEX`) — largely superseded by liquid clustering/Predictive I/O in new workloads; check current docs.

### Runtime filters (beyond static pushdown)

- **Dynamic partition pruning** (Section 11): runtime-derived partition filter from the other side of a join.
- **Runtime Bloom filter join** (Spark 3.3+: `spark.sql.optimizer.runtime.bloomFilter.enabled`, off by default in 3.3 and on by default from 3.4). It builds a Bloom filter from the selective side's join keys and applies it to the large side *before* the shuffle, so non-matching rows are never shuffled. Unlike DPP it works on non-partition columns, but it filters rows after they are read rather than skipping files. Databricks has comparable "dynamic file pruning" for Delta (non-partition columns, using file statistics).

---

## 7. Projection pushdown

Reading only the needed columns. Columnar formats (Parquet, ORC) store each column in its own column chunks, so unreferenced columns are never read from storage. Row formats (CSV, JSON, Avro) must parse each record regardless; Spark's CSV/JSON readers (`spark.sql.csv.parser.columnPruning.enabled` default `true`, JSON analogously) avoid *materialising* unneeded fields but still read all bytes.

```python
df = spark.read.parquet("/lake/events")
df.select("user_id", "amount").explain()
# FileScan parquet [user_id#1, amount#4] ReadSchema: struct<user_id:bigint,amount:double>
```

Check `ReadSchema` in the scan: it must list only needed columns.

### Nested-column pruning

`spark.sql.optimizer.nestedSchemaPruning.enabled` (default `true`) prunes struct fields: `select("payload.user.id")` reads only that leaf column in Parquet/ORC rather than the full `payload` struct. Pruning through some array/map/explode combinations or when the whole struct is referenced (e.g. `select("payload")`, `payload.*` via UDF) reads everything. JSON-as-string columns (`from_json` after the fact) defeat pruning; parse into structs at ingestion (Silver) with a schema.

### What defeats projection pushdown

- `select("*")` or `df.rdd`/Dataset typed lambdas (`ds.map(_.a)` with case class: Spark has to deserialise the full object → all columns read). `Dataset.map` with a typed lambda is a black box; `ds.select($"a")` is not.
- `df.cache()` before selecting: you cache all columns present at that point (cache narrower projections).
- UDFs that take a whole `struct`/`Row` (`F.struct("*")`).
- Wide `SELECT *` in views joined later with unused columns usually *is* pruned (Catalyst's `ColumnPruning`), except across `cache` boundaries, `distinct`, `union` with differing schemas, and non-deterministic subexpressions.
- `Generate`/`explode` of a wide array of structs: nested pruning helps if only a few leaf fields are used.

### Interaction with file formats

| Format | Column pruning | Predicate skipping | Notes |
|---|---|---|---|
| Parquet | yes (column chunks) | row group stats, dictionary, page index, bloom | default choice; vectorized reader `spark.sql.parquet.enableVectorizedReader=true` |
| ORC | yes | stripe stats, bloom | |
| Delta | via Parquet | + file-level stats skipping, partition pruning | adds log overhead; Photon speeds scans |
| Avro | no (row-oriented; skips fields during decode) | no stats | good for streaming/Kafka interchange |
| CSV/JSON | parse-time only | none | convert to Parquet/Delta early |

### Practical checks

```python
# Compare bytes read for select(*) vs narrow projection
spark.read.parquet(p).selectExpr("count(*)").explain()      # ReadSchema: struct<>  (reads no data columns; uses row counts)
```
In the UI SQL tab, "size of files read" and the scan node's "number of output rows". On Databricks also see the query profile "Bytes read" and "Files pruned".

---

## 8. Catalyst optimizer

### Pipeline

```
SQL string / DataFrame ops
  -> Parser                       -> Unresolved Logical Plan (AST)
  -> Analyzer (+ Catalog)         -> Analyzed Logical Plan   (resolve names, types, functions; rule batches until fixed point)
  -> Logical Optimizer            -> Optimized Logical Plan  (rule-based; plus CBO rules if enabled)
  -> SparkPlanner (strategies)    -> candidate Physical Plans -> pick one (cost model for joins)
  -> Preparation rules            -> EnsureRequirements (Exchange/Sort), CollapseCodegenStages, ReuseExchange, AQE wrapping
  -> Execution (RDD[InternalRow])
```

`df.explain(mode="extended"|"formatted"|"cost"|"codegen")` shows parsed/analysed/optimized/physical plans; `"cost"` includes statistics (`sizeInBytes`, `rowCount`).

### Rule-based optimization (RBO): important rules

| Rule | Effect |
|---|---|
| `ConstantFolding`, `BooleanSimplification`, `SimplifyCasts`, `NullPropagation` | evaluate/prune expressions at plan time |
| `PushDownPredicates` (`PushPredicateThroughJoin`, through Project, Union, etc.) | filters closer to sources |
| `ColumnPruning` | drop unused columns |
| `CollapseProject`, `CombineFilters`, `CombineUnions`, `RemoveRedundantAliases` | plan compaction |
| `InferFiltersFromConstraints` | derive extra `IS NOT NULL` and equality-propagated predicates (e.g. `a.k=b.k AND a.k=5 => b.k=5`) |
| `ReorderJoin` / `CostBasedJoinReorder` | join order (greedy by size or CBO DP) |
| `EliminateOuterJoin` | outer -> inner when a null-rejecting filter exists above |
| `LimitPushDown`, `PushProjectionThroughUnion`, `ConvertToLocalRelation` | |
| `OptimizeIn` (`InSet` for large lists), `ReplaceDistinctWithAggregate`, `RewriteDistinctAggregates`, `RewriteCorrelatedScalarSubquery`, `RewritePredicateSubquery` (IN/EXISTS -> semi/anti joins) | |
| `PropagateEmptyRelation`, `EliminateSorts` (drops redundant sorts below aggregates), `RemoveNoopOperators` | |
| `DynamicPruningSubquery` insertion (`PartitionPruning`) | DPP |
| `SimplifyConditionals`, `OptimizeCsvJsonExprs`, `PushFoldableIntoBranches` | |

Seeing which rules fired: `spark.conf.set("spark.sql.planChangeLog.level", "WARN")` (shows plan changes per rule; use on a small query), and `spark.sql.optimizer.excludedRules` to disable specific rules for debugging (comma-separated fully-qualified rule names). `spark.sql.optimizer.maxIterations` (`100`) bounds fixed-point batches.

### Cost-based optimization (CBO)

Off by default: `spark.sql.cbo.enabled=false`. When on, with statistics:

```sql
ANALYZE TABLE sales.orders COMPUTE STATISTICS;                       -- sizeInBytes, rowCount
ANALYZE TABLE sales.orders COMPUTE STATISTICS FOR COLUMNS customer_id, amount;  -- min, max, ndv, nullCount, avgLen, maxLen, (histograms if enabled)
```
```python
spark.conf.set("spark.sql.cbo.enabled", "true")
spark.conf.set("spark.sql.cbo.joinReorder.enabled", "true")      # reorder multi-way joins (default false)
spark.conf.set("spark.sql.cbo.joinReorder.dp.threshold", "12")   # max joins for DP enumeration (default 12)
spark.conf.set("spark.sql.statistics.histogram.enabled", "true") # equi-height histograms (default false; costs a pass)
```

What CBO uses stats for: filter selectivity estimation (using min/max/ndv/histogram), join cardinality, join reordering, and sizing decisions for broadcast (`sizeInBytes`). Without CBO, the optimizer uses file sizes (scan) and simple size propagation (filters barely reduce the estimate), so broadcast decisions based on pre-filter sizes are often too pessimistic.

Limitations: stats are static and go stale; Delta tables maintain their own file-level stats (used for data skipping) and on Databricks Predictive Optimization can run `ANALYZE` automatically; for Delta, `ANALYZE TABLE ... COMPUTE STATISTICS` is supported and collects table-level stats used by the optimizer. AQE largely reduces the *need* for CBO by using runtime shuffle statistics. In production most teams keep `spark.sql.cbo.enabled=false` in OSS, while Databricks' optimizer uses collected Delta statistics and has CBO on by default in recent runtimes (verify your runtime).

### Extending / inspecting

- Custom rules: `SparkSessionExtensions.injectOptimizerRule` (Module 15).
- `df.queryExecution.optimizedPlan`, `.executedPlan` (Scala); in PySpark `df._jdf.queryExecution().toString()` for debugging only.
- `EXPLAIN COST SELECT ...` to see stats propagation.

### Practical implications

- Write declarative, filter-early code and let Catalyst do the rest, but know its blind spots: UDFs (opaque to optimizer: no pushdown, no codegen fusion), `Dataset.map/filter` typed lambdas (deserialise to JVM objects, no pushdown), `cache()` barriers, `checkpoint` (loses stats), `repartition` (is optimiser-visible but not removable).
- Catalyst cannot reorder across non-deterministic expressions.
- Subexpression elimination (`spark.sql.subexpressionElimination.enabled` default `true`) reuses repeated common expressions inside a projection.

---

## 9. Tungsten execution engine

Project Tungsten (since 1.4/1.5, matured in 2.0) targets CPU/memory efficiency:

1. **Binary in-memory row format (`UnsafeRow`)**: fixed-width region (null bitset + 8-byte words) + variable-length region; no Java object overhead, no per-field boxing, direct byte comparison for sort/hash, cheap hashing.
2. **Off-heap / explicit memory management (`sun.misc.Unsafe`, `TaskMemoryManager`, `MemoryBlock`)**: pages of memory allocated from the unified execution pool, on-heap (long[] arrays) or off-heap, avoiding GC for aggregation/sort/join buffers.
3. **Cache-aware algorithms**: `UnsafeExternalSorter` sorts compact (prefix, pointer) pairs so comparisons hit CPU cache.
4. **Whole-stage code generation (WSCG)**: collapses a pipeline of operators into one generated Java method (a hand-written-loop equivalent), eliminating virtual calls (`Iterator.next` per operator), keeping data in registers.
5. **Vectorized readers / columnar batches**: Parquet/ORC vectorized scan, `ColumnarBatch`; `spark.sql.parquet.enableVectorizedReader` (`true`); Arrow for Pandas UDFs.

### Whole-stage codegen details

- Plan nodes with `*(n)` are in codegen stage n. Operators supporting codegen implement `CodegenSupport` (`produce`/`consume`): scans (columnar input), filter, project, hash aggregate, broadcast hash join, sort-merge join (with limits), sort, `Range`, limit, expand. Codegen stages always end at an `Exchange` (data must be materialised to cross the network), and some operators break the fused loop: Python UDF evaluation (`BatchEvalPython`/`ArrowEvalPython`), `ObjectHashAggregate`, some generators, and subtrees whose expressions are too large.
- Configs: `spark.sql.codegen.wholeStage` (`true`), `spark.sql.codegen.maxFields` (`100`: more than this many fields in schema disables WSCG for that subtree), `spark.sql.codegen.hugeMethodLimit` (`65535` bytes: methods beyond JVM's 64KB limit fall back; the JIT also refuses to compile methods > 8000 bytes of bytecode (`-XX:-DontCompileHugeMethods` workaround, but test)), `spark.sql.codegen.fallback` (`true`; fall back to interpretation on codegen failure), `spark.sql.codegen.factoryMode`.
- Wide tables (hundreds of columns, deeply nested `withColumn` chains of CASE WHEN) can exceed method size limits, WSCG is disabled for that subtree, and CPU-bound stages can slow down several-fold. Symptoms: plan shows no `*` for the node, or logs: "Whole-stage codegen disabled for plan". Mitigations: reduce column count in the stage, break into stages via an intermediate write/`cache`, raise nothing blindly; use `EXPLAIN CODEGEN` (Module 03) to inspect.
- Debug generated code: `df.explain("codegen")`; in Scala `import org.apache.spark.sql.execution.debug._; df.debugCodegen()`.

```
Without WSCG (Volcano)               With WSCG
 Project.next()                       for (row in scan) {        // one generated loop
   -> Filter.next()                     if (!(row.a > 5)) continue;
     -> Scan.next()                     out = row.a * 2;          // fused
 virtual call per operator per row      append(out)
                                      }
```

### Off-heap memory

```
spark.memory.offHeap.enabled = true          # default false
spark.memory.offHeap.size    = 8g            # must be set when enabled; counts toward container memory
```
- Off-heap execution/storage memory is used by Tungsten structures (aggregation hash maps, sort buffers, cached blocks with `OFF_HEAP` level) and supports `spark.sql.columnVector.offheap.enabled` (default `false`) for columnar vectors.
- **Container accounting:** executor container = `spark.executor.memory` + `spark.executor.memoryOverhead` (default `max(384MB, 0.10 * executorMemory)`; `spark.executor.memoryOverheadFactor`, 0.10 by default; on Kubernetes non-JVM jobs such as PySpark default to a higher factor, 0.40) + off-heap size + `spark.executor.pyspark.memory` (if set). On YARN/K8s, forgetting to include off-heap in the overhead leads to container kills ("Container killed by YARN for exceeding memory limits"). In Spark 3.x, off-heap size is added to the container request automatically, but verify on your cluster manager.
- Benefits: lower GC pressure and pauses for large heaps; costs: no automatic compaction/leak detection; some operations still on-heap.
- Photon (Databricks) runs in native C++ code using off-heap memory managed by the platform; the split between JVM heap and off-heap is chosen by Databricks per instance type.

### Columnar and Arrow

`spark.sql.execution.arrow.pyspark.enabled` (opt-in in OSS; commonly on by default on Databricks) and `spark.sql.execution.arrow.maxRecordsPerBatch` (`10000`) for vectorised Python UDFs. Spark 4.x continues expanding Arrow-based Python UDFs and the Python Data Source API.

---

## 10. Adaptive Query Execution (AQE)

Enabled by default since Spark 3.2 (`spark.sql.adaptive.enabled=true`; it was default-false in 3.0/3.1). Databricks enables it by default.

### How it works

```
initial physical plan (static estimates)
   |
   v   split plan at Exchange boundaries into "query stages" (ShuffleQueryStage / BroadcastQueryStage)
 materialise leaf stages first -> collect runtime stats (bytes per reduce partition, row counts, via MapOutputStatistics)
   |
   v   re-optimise the *remaining* logical plan with the real statistics, re-plan physical -> submit next stages
   repeat until all stages done
```

```mermaid
flowchart LR
    P["Static physical plan"] --> S["Split at Exchange boundaries into query stages"]
    S --> R["Run stages whose inputs are ready"]
    R --> M["Collect map output statistics"]
    M --> O["Re-optimise remaining plan: coalesce, switch join, split skew"]
    O -->|"more stages"| R
    O -->|"done"| F["Final plan (isFinalPlan=true)"]
```

The key idea is that a shuffle boundary is a natural checkpoint. Once the map side of an `Exchange` has run, Spark knows the exact byte count of every reduce partition. AQE uses that ground truth to fix the decisions that static estimates got wrong. It never changes work that has already run, which is why it cannot fix the first scan stage.

The UI SQL tab shows `AdaptiveSparkPlan` and, once finished, `isFinalPlan=true` with the executed plan; `AQEShuffleRead` (3.2+ name; earlier `CustomShuffleReader`) nodes annotate coalesced/skewed/local reads.

### Three headline optimisations

1. **Coalescing post-shuffle partitions** (`spark.sql.adaptive.coalescePartitions.enabled` default `true`)
   - Merges adjacent small reduce partitions up to `advisoryPartitionSizeInBytes` (`64MB`).
   - `initialPartitionNum` (default: `spark.sql.shuffle.partitions`), `minPartitionSize` (`1MB`), `parallelismFirst` (`true`: prioritises parallelism over the advisory size; set `false` in production for predictable file sizes).
2. **Converting sort-merge join to broadcast join** at runtime when the actual size < `spark.sql.adaptive.autoBroadcastJoinThreshold` (falls back to `autoBroadcastJoinThreshold`), including via `localShuffleReader` (`spark.sql.adaptive.localShuffleReader.enabled`, `true`) which avoids the network read for the converted join. Also converts to **shuffled hash join** when partitions are small enough (`spark.sql.adaptive.maxShuffledHashJoinLocalMapThreshold`, default `0` = off).
3. **Skew join optimisation** (Section 3).

Additional:
- Empty-relation propagation: a stage that materialises as empty lets AQE prune the dependent subtree (e.g. an inner join with an empty side).
- `spark.sql.adaptive.optimizeSkewsInRebalancePartitions.enabled` (`true`) splits skewed partitions produced by `REBALANCE`; `spark.sql.adaptive.forceOptimizeSkewedJoin` (default `false`) forces skew-join optimisation even if it needs an extra shuffle.
- `spark.sql.adaptive.nonEmptyPartitionRatioForBroadcastJoin` (default `0.2`): a side with many empty partitions is not converted to a local-read broadcast.
- `spark.sql.adaptive.rebalancePartitionsSmallPartitionFactor` (`0.2`), `spark.sql.adaptive.customCostEvaluatorClass`, `spark.sql.adaptive.logLevel`.
- AQE keeps gaining features across 3.x/4.x releases; consult the release notes for your version rather than assuming the list above is exhaustive.

### What AQE cannot do

- No help for **scan-time** skew/partition sizing (it only reacts to shuffle statistics).
- No effect on queries with no Exchange (or, in 3.x, **streaming** queries — AQE is not applied to Structured Streaming micro-batches, except in `foreachBatch` batch queries).
- Explicit `repartition(n)` and `coalesce(n)` partition counts are preserved.
- Can't fix a bad *initial* join order (that is CBO's job), though broadcast conversion often masks it.
- AQE adds re-planning latency for very short queries (negligible usually) and disables some physical-plan-dependent features: the final plan appears only after execution; `df.explain()` before running shows an `AdaptiveSparkPlan isFinalPlan=false` stub.
- AQE does not guarantee the shuffle partition count used by the user for downstream `ENSURE_REQUIREMENTS`.

### Reading AQE in practice

```python
df = big.join(mid, "k").groupBy("g").count()
df.collect()
df.explain()        # after execution: isFinalPlan=true, plan shows AQEShuffleRead coalesced / skewed
```
```
AQEShuffleRead coalesced                       # post-shuffle partitions merged (e.g. 200 -> 7)
AQEShuffleRead skewed                          # skewed partitions split
AQEShuffleRead local                           # SMJ->BHJ local reads
```
Metrics on those nodes: "number of partitions", "partition data size", "number of skewed partitions".

### Tuning recipes

- Large jobs: raise `initialPartitionNum` (e.g. 2000-8000) and set `advisoryPartitionSizeInBytes` to 128-256 MB; set `parallelismFirst=false`.
- Latency-sensitive small queries: leave defaults; consider `minPartitionSize` to prevent over-coalescing.
- If AQE picks a poor plan, compare with `spark.sql.adaptive.enabled=false` for a controlled A/B test.

---

## 11. Dynamic partition pruning

### Problem

Star-schema join: fact table `sales` partitioned by `date_id`, dimension `dates` with filter `year = 2025`. Static pruning cannot use the dimension filter to skip fact partitions because the date_ids are only known after evaluating the dimension.

### Mechanism (Spark 3.0+)

```
SELECT * FROM sales s JOIN dates d ON s.date_id = d.date_id WHERE d.year = 2025

Logical: Join(sales, Filter(year=2025, dates))
DPP adds on the fact scan:  PartitionFilters: [dynamicpruningexpression(date_id IN subquery#N)]
  subquery#N = SELECT date_id FROM dates WHERE year = 2025   (executed first; often reuses the broadcast of the dim side)
```

At runtime the small side's join keys are collected (via the broadcast exchange reuse or as a separate subquery), turned into a filter, and applied to the fact scan's partition listing so non-matching partitions/files are never read.

### Conditions (`PartitionPruning` rule)

- `spark.sql.optimizer.dynamicPartitionPruning.enabled` = `true` (default).
- The join is an equi-join on a **partition column** of a file-based/V2 table that supports partition filters (Parquet/ORC/Delta etc.).
- The other side has a selective filter (cost heuristic: `spark.sql.optimizer.dynamicPartitionPruning.pruningSideExtraFilterRatio` default `0.04`; `fallbackFilterRatio` default `0.5` when stats are unavailable; `useStats` default `true`).
- `spark.sql.optimizer.dynamicPartitionPruning.reuseBroadcastOnly` = `true` (default): DPP is only applied when the filtering side will be broadcast (so the filter subquery is "free"). Set `false` to allow DPP with a separate subquery even for SMJ (extra cost; test).
- Join type must allow the pruning side to be filtered (inner, left semi, right outer (fact on the right) etc.).

### Verifying

```python
spark.conf.set("spark.sql.optimizer.dynamicPartitionPruning.enabled", "true")
q = spark.sql("""
  SELECT s.* FROM sales s JOIN dates d ON s.date_id = d.date_id WHERE d.year = 2025
""")
q.explain()
# FileScan parquet sales ... PartitionFilters: [isnotnull(date_id), dynamicpruningexpression(date_id IN dynamicpruning#42)]
# +- SubqueryBroadcast dynamicpruning#42 ...
```
SQL tab: "number of partitions read" much lower than the table's total; `partition pruning time` / "dynamic partition pruning" metrics.

### DPP pitfalls

- **Not a partitioned fact table** -> no DPP (non-partitioned files can't be pruned by directory). On Delta/Databricks, **dynamic file pruning** applies the same idea to data files using min/max stats on non-partition columns (Databricks feature; enabled by default for supported Delta operations, check docs for runtime requirements).
- Join key cast mismatch (`int` partition col vs `string` dim key) prevents DPP.
- Filter on dimension not selective -> DPP not triggered (cost heuristic).
- DPP + AQE: DPP works with AQE (since 3.0 it was implemented with `PlanAdaptiveDynamicPruningFilters`).
- Partition column must be *directly* in the join condition; derived expressions (e.g. `date_trunc` of partition col) don't prune.
- **Runtime Bloom/IN filters** (Spark 3.3+ optional runtime bloom filter) extend the idea to non-partition columns for shuffled joins.

---

## 12. Speculative execution

Mitigates **stragglers** caused by slow nodes (bad disk, noisy neighbour, GC storm) by launching duplicate attempts of slow tasks; the first to finish wins, the other is killed.

```python
spark = (SparkSession.builder
  .config("spark.speculation", "true")                   # default false
  .config("spark.speculation.interval", "100ms")         # how often to check for stragglers (default 100ms)
  .config("spark.speculation.multiplier", "1.5")         # task is slow if > 1.5x median of finished tasks (default 1.5)
  .config("spark.speculation.quantile", "0.75")          # start after 75% of tasks in the stage have finished (default 0.75)
  .config("spark.speculation.minTaskRuntime", "100ms")   # 3.2+: don't speculate tasks shorter than this
  .config("spark.speculation.task.duration.threshold", "")  # 3.2+: optional fixed threshold regardless of quantile
  .getOrCreate())
```

(Defaults as documented: interval `100ms`, multiplier `1.5`, quantile `0.75`.)

### When it helps / hurts

| Helps | Hurts or is unsafe |
|---|---|
| node-level slowness, bad disks, transient network issues, preempted spot hosts | **data skew** (the duplicate has the same big input: wastes resources and does not finish faster) |
| long tail with homogeneous task sizes | tasks with **non-idempotent side effects** (writes to external systems via `foreach`/JDBC, API calls) — duplicates execute twice |
| | output committers without proper task-attempt isolation (S3 with legacy `FileOutputCommitter` v1/rename; use S3A magic committer / Delta's transaction semantics); Spark's `OutputCommitCoordinator` ensures only one attempt commits file output, but side effects elsewhere are not protected |
| | resource-constrained clusters (duplicates compete with real work) |

Details:
- Speculated tasks require a free slot; with dynamic allocation, speculation can trigger executor requests (`spark.dynamicAllocation.*` counts speculative tasks in pending count).
- A speculated attempt is not started on the **same host** as the original (`spark.excludeOnFailure.*` / blacklist (renamed) interact; node exclusion: `spark.excludeOnFailure.enabled`, default `false`, named `spark.blacklist.*` before 3.1).
- Speculation is disabled for stages with barrier execution mode.
- On Databricks, speculation is available as a standard Spark conf; for Delta writes and file sink commits it is safe because of atomic commit protocol, but external-sink `foreachBatch`/`foreach` code must be idempotent.
- Accumulator updates from duplicate attempts: only successful attempt updates count for **actions**, but for **transformations** accumulators may over-count under re-execution/speculation.

Diagnose first: if the Stage summary shows `max >> 75th percentile` *and* the max task's input size is also huge, it's skew, not a slow node — fix skew, don't speculate. If the slow task has a normal input size but long runtime on one host (check Executors tab for GC time / disk), speculation or node exclusion (`spark.excludeOnFailure.enabled=true`) fits.

---

## 13. Memory management

### Executor memory layout (JVM heap + off-heap + overhead)

```
Container memory (YARN/K8s limit)
|-- spark.executor.memory  (JVM heap, -Xmx)
|     |-- Reserved memory                      300 MB fixed
|     '-- (heap - 300MB) x spark.memory.fraction (0.6)  = UNIFIED REGION  (execution + storage)
|           |-- Storage  (cached blocks, broadcast, unroll)   protected floor = unified x spark.memory.storageFraction (0.5)
|           '-- Execution (shuffle, join, sort, agg buffers)   can evict storage down to that floor
|     '-- remaining (heap - 300MB) x 0.4          = USER MEMORY (user data structures, UDF objects, internal metadata)
|-- spark.memory.offHeap.size                (if offHeap.enabled)   execution + storage off-heap pools, same unified rules
|-- spark.executor.memoryOverhead            (default max(384MB, 10% of executor.memory); JVM overheads, thread stacks, native libs, Netty direct buffers, Python workers if pyspark.memory unset)
'-- spark.executor.pyspark.memory            (optional cap for Python workers)
```

Defaults: `spark.memory.fraction=0.6`, `spark.memory.storageFraction=0.5`, `spark.memory.offHeap.enabled=false`.

### Unified memory manager rules

- Execution and storage share one region. **Execution may borrow** free storage memory and *evict cached blocks* (LRU) to reclaim space, but only down to the storage floor (`storageFraction` of the unified region). **Storage may borrow** free execution memory but **cannot evict execution** memory; it waits/spills.
- Within execution, memory is divided **fairly among active tasks** in an executor: each task gets between `1/(2N)` and `1/N` of execution memory where N = number of running tasks in the executor (`ExecutionMemoryPool`). Hence **more cores per executor = less memory per task**: executor with 8 GB execution space and 16 cores gives each task ~0.25-0.5 GB.
- The number that matters is **heap per concurrent task**, roughly `spark.executor.memory / spark.executor.cores`. A common misconception is that splitting one 16-core, 64 GB executor into four 4-core, 16 GB executors gives each task more memory. It does not: both layouts give about 4 GB of heap per task slot. Smaller executors help GC pause times and reduce the blast radius when one executor dies. To give each task *more* memory, raise memory per core (`executor.memory` up, or `executor.cores` down with the same memory, accepting fewer slots), or make each task's input smaller (more partitions).
- When a task's operator (sorter, hash map) cannot acquire memory it **spills to disk** (`UnsafeExternalSorter`, `ExternalAppendOnlyMap`, hash aggregate fallback). Spill is visible in the stage's "Spill (Memory)" and "Spill (Disk)" columns. Spill is not an error but is costly; the "memory" figure is the deserialised size, the "disk" figure is compressed serialised size.
- OOMs happen when something *cannot* spill: a huge single record, a hash map in SHJ/broadcast build, `collect_list` buffers, a Python worker exceeding limits, a `groupByKey` value iterator, or user-memory structures.

### Where OOM comes from (diagnosis table)

| Symptom | Likely cause | Fix |
|---|---|---|
| `java.lang.OutOfMemoryError: Java heap space` in a task | skewed partition, giant records, UDF building big objects, too few partitions | more partitions, fix skew, reduce cores per executor, raise `executor.memory` |
| `OutOfMemoryError: GC overhead limit exceeded` | heap churn, caching deserialised data | serialised cache, G1 tuning, more memory, less cache |
| `Container killed by YARN/K8s for exceeding memory limits` / exit code 137 (OOMKilled) | **off-heap/native/Python** usage beyond overhead | raise `spark.executor.memoryOverhead`, `spark.executor.pyspark.memory`, reduce Arrow batch size, tune Netty (`spark.network.io.preferDirectBufs`) |
| `Unable to acquire N bytes of memory, got 0` | too many concurrent tasks per memory (SHJ, sort) | fewer cores/executor, more partitions |
| Driver OOM | `collect`, large broadcast, many partitions' metadata (MapOutputTracker), large plan | `spark.driver.memory`, avoid collect, reduce partitions, checkpoint lineage |

### Sizing recipe (non-Databricks)

```
Executor cores:   4-5 per executor (HDFS throughput / GC pauses), memory per core 4-8 GB for typical ETL; 8+ GB/core for wide aggregations/joins
Executor memory:  (cores * memory per core) <= ~32-64 GB heap (G1 behaves well; avoid > 64GB heaps)
Overhead:         10-20% (PySpark/Arrow/pandas UDF heavy: 25-40%)
```
On Databricks, instance type selection (memory-optimised vs compute-optimised) replaces most of this; the platform sets heap/overhead by instance size, with `spark.executor.memory` rarely overridden manually.

### Tuning knobs

| Config | Default | Notes |
|---|---|---|
| `spark.memory.fraction` | `0.6` | raise to give more to execution/storage if user memory unused (0.7-0.8) |
| `spark.memory.storageFraction` | `0.5` | lower it for ETL with little caching (e.g. `0.3`) |
| `spark.executor.memoryOverhead` | `max(384m, 0.10*mem)` | raise for PySpark/off-heap/Netty |
| `spark.executor.pyspark.memory` | unset | cap per Python worker space |
| `spark.driver.memory`, `spark.driver.memoryOverhead` | `1g`, `max(384m, 0.1*)` | driver sizing |
| `spark.memory.offHeap.enabled/size` | `false` / `0` | Section 9 |
| `spark.sql.shuffle.partitions` | `200` | increases partitions -> smaller per-task memory |
| `spark.sql.files.maxPartitionBytes` | `128MB` | smaller input splits for memory-heavy scans |
| `spark.python.worker.memory` | `512m` | memory per Python worker for aggregation before spilling |

### Practical heuristics

- Prefer **more, smaller tasks** over more memory: halve partition size by doubling partitions before raising memory.
- For wide tables / big shuffles, **fewer cores per executor while keeping the same executor heap** improves memory per task (at the cost of fewer concurrent tasks). Splitting a node into more, smaller executors with proportionally smaller heaps does not.
- Do not cache by default in ETL; set `storageFraction` low if you never cache.
- Python UDF/pandas UDF jobs: budget overhead for Python processes (they live outside the JVM heap; `spark.executor.pyspark.memory`) and keep `spark.sql.execution.arrow.maxRecordsPerBatch` modest for wide rows.

---

## 14. GC tuning for Spark

### Why GC matters

Spark creates many short-lived objects (deserialised rows in non-codegen paths, Python/Java conversions, UDF objects) and some long-lived ones (cached partitions, broadcast tables). High GC time shows in the UI (Executors tab "GC Time" red when > 10% of task time; stage's task "GC Time" metric).

### Collector choice

| Collector | Use |
|---|---|
| **G1GC** (default collector on JDK 9+) | Recommended for heaps 4-64+ GB; low pause targets |
| ParallelGC (default on JDK 8) | Higher throughput, longer pauses; legacy |
| ZGC / Generational ZGC (JDK 21) | Low pause for very large heaps; experimentally used with Spark; validate before production |

Spark 3.5 runs on JDK 8, 11 and 17; Spark 4.0 drops JDK 8 and 11 and runs on JDK 17 or 21. Databricks Runtimes ship tuned JDK settings; manual `-XX` tuning is rarely required and some flags may be overridden.

### Example executor options

```
spark.executor.extraJavaOptions = -XX:+UseG1GC -XX:InitiatingHeapOccupancyPercent=35 -XX:G1HeapRegionSize=16m \
   -XX:+ParallelRefProcEnabled -XX:ConcGCThreads=<cores/4> -Xlog:gc*:file=/tmp/gc.log   (JDK 11+: unified logging)
# JDK 8 style: -verbose:gc -XX:+PrintGCDetails -XX:+PrintGCTimeStamps
```

Notes:
- Do not set `-Xmx`/`-Xms` through `extraJavaOptions` (use `spark.executor.memory`; Spark rejects it).
- `G1HeapRegionSize`: with large objects (humongous allocations = objects >= 50% of region), raising region size (up to 32m) avoids humongous fragmentation (affects wide Arrow buffers, large byte arrays, big shuffle pages on-heap).
- `InitiatingHeapOccupancyPercent` (default 45): lower to start concurrent marking earlier if you see Full GCs.

### Diagnosis workflow

1. Enable GC logging; look for **Full GC**/ to-space exhausted / long pauses.
2. Compare GC time to task time (UI). < 5% fine; > 10-15% problematic.
3. Reduce object churn first: use built-in functions/codegen paths (UnsafeRow), avoid RDD of JVM objects and typed `Dataset.map`, avoid `collect_list`, prefer `mapPartitions` with iterators.
4. Cache serialised/columnar (`MEMORY_ONLY_SER`/DataFrame cache) and reduce `spark.memory.storageFraction` if the old generation fills.
5. Use **off-heap** (Section 9) for large aggregation/sort state.
6. Reduce cores per executor or heap size (e.g. 4 x 16 GB executors rather than 1 x 64 GB), and increase partitions to reduce per-task live set.
7. If Full GCs occur because the old generation is full of cached deserialised objects, the usual fix is serialised/columnar caching or a smaller `spark.memory.storageFraction`, not manual generation sizing.

(Note: older tuning guides adjust `-XX:NewRatio` under ParallelGC; with G1 prefer region/IHOP settings rather than manual generation sizing.)

### Driver GC

Driver with large plans / many tasks: set `spark.driver.extraJavaOptions=-XX:+UseG1GC` and enough heap; very long lineages cause large JVM object graphs (Section 7 of Module 04).

---

## 15. Serialization

### Where serialization happens

| Path | Serializer |
|---|---|
| Closures (task binaries) | Java serialization (always `JavaSerializer`; `spark.closure.serializer` is fixed) |
| RDD shuffle, RDD cache `_SER`, broadcast of RDD objects | `spark.serializer` (default `org.apache.spark.serializer.JavaSerializer`) |
| DataFrame/Dataset shuffle, cache, join, aggregation | **Tungsten `UnsafeRow` binary format** — Java/Kryo not involved for the row data (it is already bytes) |
| Dataset typed encoders (`Encoder[T]`) | Catalyst encoders convert objects <-> `InternalRow`; independent of Kryo |
| Python RDD/UDF | pickle (RDD/UDF), Arrow IPC (pandas/Arrow UDFs, `toPandas`) |
| Spark Connect (3.4+/4.0) | gRPC + Arrow IPC |

So the Java-vs-Kryo choice **mainly matters for the RDD API** and for objects shipped in closures/broadcast/accumulators; for pure DataFrame workloads the effect is small (but still affects some internal objects like `TaskMetrics`, and Dataset `kryo()` encoders).

### Java vs Kryo

| | Java serialization | Kryo |
|---|---|---|
| Speed | slow | ~2-10x faster |
| Size | verbose (class metadata per object) | compact |
| Compatibility | any `Serializable` | needs registration for best performance (unregistered writes full class names); handles most types but some `Serializable` classes with custom logic may fail |
| Config | default | `spark.serializer=org.apache.spark.serializer.KryoSerializer` |

```python
spark = (SparkSession.builder
  .config("spark.serializer", "org.apache.spark.serializer.KryoSerializer")
  .config("spark.kryo.registrationRequired", "false")       # default false; set true in tests to find unregistered classes
  .config("spark.kryo.classesToRegister", "com.acme.Event,com.acme.User")
  .config("spark.kryoserializer.buffer", "64k")             # initial buffer, default 64k
  .config("spark.kryoserializer.buffer.max", "64m")         # default 64m; raise for "Buffer overflow" errors (max < 2048m)
  .getOrCreate())
```
```scala
// Scala: registrator
class MyRegistrator extends org.apache.spark.serializer.KryoRegistrator {
  override def registerClasses(kryo: com.esotericsoftware.kryo.Kryo): Unit = {
    kryo.register(classOf[Event]); kryo.register(classOf[Array[Event]])
  }
}
// spark.kryo.registrator = com.acme.MyRegistrator
```

Gotchas:
- `KryoException: Buffer overflow. Available: 0, required: N` -> raise `spark.kryoserializer.buffer.max`.
- With PySpark, `spark.serializer` affects only JVM-side serialization (Python objects are pickled regardless).
- Closure serializer remains Java: `Task not serializable: java.io.NotSerializableException` arises from capturing non-serializable objects (loggers, connections, `SparkSession`, enclosing class `this`). Fix: make objects `@transient lazy val`, create inside `mapPartitions`, or broadcast serializable data.
- `Dataset.map` with `Encoders.kryo[T]` produces a single binary column (opaque, no pushdown). Use `Encoders.product`/case classes whenever possible.
- Shuffle serialization of RDD objects with Kryo enables the `UnsafeShuffleWriter` path (relocatable serializer) — a real shuffle-speed benefit.
- Spark 4.x: Kryo remains optional; encoders and Arrow dominate DataFrame paths.

### Other serialization-related settings

`spark.rdd.compress` (`false`; compress serialised RDD partitions), `spark.shuffle.compress`, `spark.broadcast.compress`, `spark.io.compression.codec` (`lz4`; options `lzf`, `snappy`, `zstd`), `spark.io.compression.zstd.level` (`1`), `spark.sql.parquet.compression.codec` (default `snappy`; `zstd` increasingly popular for better ratio), Delta/Parquet decisions in Module 06.

---

## 16. Configuration reference

Only configs with well-established semantics are listed; verify defaults against the docs for your exact version (Spark 3.5 / 4.x, Databricks Runtime). Databricks may override defaults (e.g. AQE and Photon settings).

### Application / resources

| Config | Default | Purpose |
|---|---|---|
| `spark.driver.memory` | `1g` | driver heap |
| `spark.driver.memoryOverhead` | `max(384m, 0.10*driver.memory)` | driver non-heap |
| `spark.driver.cores` | `1` | cluster mode only |
| `spark.driver.maxResultSize` | `1g` | cap on serialized results returned to driver |
| `spark.executor.memory` | `1g` | executor heap |
| `spark.executor.cores` | `1` (YARN/K8s), all cores (standalone) | cores per executor |
| `spark.executor.instances` | `2` | static allocation count |
| `spark.executor.memoryOverhead` | `max(384m, 0.10*mem)` | non-heap |
| `spark.task.cpus` | `1` | cores per task (raise for multi-threaded tasks) |
| `spark.default.parallelism` | cores (or 2 min) | RDD default partitions |
| `spark.dynamicAllocation.enabled` | `false` | scale executors |
| `spark.dynamicAllocation.minExecutors` / `maxExecutors` / `initialExecutors` | `0` / `infinity` / `minExecutors` | bounds |
| `spark.dynamicAllocation.executorIdleTimeout` | `60s` | release idle executors |
| `spark.dynamicAllocation.shuffleTracking.enabled` | version-dependent (check your release's docs) | allow DA without ext. shuffle service |
| `spark.local.dir` | `/tmp` | scratch / shuffle spill dir |

### SQL & shuffle

| Config | Default | Purpose |
|---|---|---|
| `spark.sql.shuffle.partitions` | `200` | post-shuffle partitions |
| `spark.sql.adaptive.enabled` | `true` (3.2+) | AQE |
| `spark.sql.adaptive.coalescePartitions.enabled` | `true` | merge small partitions |
| `spark.sql.adaptive.coalescePartitions.initialPartitionNum` | unset | start count |
| `spark.sql.adaptive.coalescePartitions.minPartitionSize` | `1MB` | |
| `spark.sql.adaptive.coalescePartitions.parallelismFirst` | `true` | |
| `spark.sql.adaptive.advisoryPartitionSizeInBytes` | `64MB` | target partition size |
| `spark.sql.adaptive.skewJoin.enabled` | `true` | |
| `spark.sql.adaptive.skewJoin.skewedPartitionFactor` | `5.0` | |
| `spark.sql.adaptive.skewJoin.skewedPartitionThresholdInBytes` | `256MB` | |
| `spark.sql.adaptive.localShuffleReader.enabled` | `true` | |
| `spark.sql.autoBroadcastJoinThreshold` | `10MB` | `-1` disables |
| `spark.sql.broadcastTimeout` | `300` | seconds |
| `spark.sql.join.preferSortMergeJoin` | `true` | |
| `spark.sql.files.maxPartitionBytes` | `128MB` | input split size |
| `spark.sql.files.openCostInBytes` | `4MB` | small file packing |
| `spark.sql.files.maxRecordsPerFile` | `0` (unlimited) | cap rows per output file |
| `spark.sql.sources.partitionOverwriteMode` | `static` | `dynamic` for partition-level overwrite |
| `spark.sql.optimizer.dynamicPartitionPruning.enabled` | `true` | DPP |
| `spark.sql.cbo.enabled` | `false` | CBO |
| `spark.sql.statistics.histogram.enabled` | `false` | |
| `spark.sql.codegen.wholeStage` | `true` | |
| `spark.sql.parquet.filterPushdown` | `true` | |
| `spark.sql.parquet.compression.codec` | `snappy` | |
| `spark.sql.inMemoryColumnarStorage.compressed` | `true` | |
| `spark.sql.execution.arrow.pyspark.enabled` | `false` in OSS (opt-in; commonly enabled on Databricks) | Arrow for pandas conversion |
| `spark.sql.execution.arrow.maxRecordsPerBatch` | `10000` | |
| `spark.sql.ansi.enabled` | `false` (3.5), `true` (4.0) | ANSI semantics - behavioural change in 4.0 |
| `spark.sql.sources.bucketing.enabled` | `true` | |

### Memory / shuffle / serialization / speculation

| Config | Default |
|---|---|
| `spark.memory.fraction` / `storageFraction` | `0.6` / `0.5` |
| `spark.memory.offHeap.enabled` / `size` | `false` / `0` |
| `spark.shuffle.compress` | `true` |
| `spark.shuffle.file.buffer` | `32k` |
| `spark.reducer.maxSizeInFlight` | `48m` |
| `spark.shuffle.sort.bypassMergeThreshold` | `200` |
| `spark.shuffle.service.enabled` | `false` |
| `spark.serializer` | `JavaSerializer` |
| `spark.kryoserializer.buffer.max` | `64m` |
| `spark.speculation` | `false` |
| `spark.speculation.multiplier` / `quantile` | `1.5` / `0.75` |
| `spark.network.timeout` | `120s` |
| `spark.executor.heartbeatInterval` | `10s` (must be << network.timeout) |
| `spark.task.maxFailures` | `4` |
| `spark.stage.maxConsecutiveAttempts` | `4` |

Setting configs: `SparkSession.builder.config(...)`, `spark.conf.set(...)` (runtime SQL confs only), `spark-submit --conf`, `spark-defaults.conf`, Databricks cluster "Spark config" (static) and notebook `spark.conf.set` (session-scoped). Static confs (executor memory, serializer, extensions) cannot be changed after the session starts.

---

## Worked examples

### Example 1: Fixing a skewed join

**Situation.** `clicks` (4 TB, 90B rows) join `campaigns` (20 GB) on `campaign_id`. A single campaign ("house ads") accounts for 18% of clicks (~16B rows). The join stage runs 1,500 tasks; 1,499 finish in 3 min; one runs 70 min and spills 400 GB.

**Step 1 — confirm.**

```python
top = (clicks.groupBy("campaign_id").count()
       .orderBy(F.desc("count")).limit(5))
top.show()
```

**Step 2 — try AQE first.**

```python
spark.conf.set("spark.sql.adaptive.skewJoin.enabled", "true")
spark.conf.set("spark.sql.adaptive.skewJoin.skewedPartitionThresholdInBytes", "128MB")
spark.conf.set("spark.sql.adaptive.advisoryPartitionSizeInBytes", "128MB")
res = clicks.join(campaigns, "campaign_id")
res.write.format("delta").mode("overwrite").save(out)
```
In the SQL tab check `AQEShuffleRead skewed` and "number of skewed partitions". If the hot partition was split into ~60 sub-partitions of ~128 MB each and the campaign partition replicated 60 times (small, 20 GB / 1500 ~ 13 MB), the long tail disappears.

**Step 3 — if AQE does not split it (for example the hot key's rows arrive in very few map blocks, or an extra `Exchange` between the scan and the join prevents `OptimizeSkewedJoin`), isolate the hot key.**

```python
HOT = ["house_ads"]
hot_df = F.broadcast(spark.createDataFrame([(k,) for k in HOT], "campaign_id string"))

clicks_hot  = clicks.join(hot_df, "campaign_id", "left_semi")
clicks_cold = clicks.join(hot_df, "campaign_id", "left_anti")
camp_hot    = F.broadcast(campaigns.join(hot_df, "campaign_id", "left_semi"))   # 1 row
camp_cold   = campaigns.join(hot_df, "campaign_id", "left_anti")

res = (clicks_cold.join(camp_cold, "campaign_id")
       .unionByName(clicks_hot.join(camp_hot, "campaign_id")))
```

**Under the hood.** The hot slice joins against a 1-row broadcast relation: no shuffle, runs entirely in the scan stage across all input splits. The cold slice shuffles with a balanced distribution. `unionByName` is narrow. Cost: `clicks` is scanned twice (once per branch). That is usually acceptable because a scan is far cheaper than a skewed shuffle. Caching 4 TB to avoid the second scan is rarely worth it. If the double scan matters, use a single plan instead: salt only the hot key (`CASE WHEN campaign_id IN (...) THEN rand-based salt ELSE 0 END`) and explode the matching campaign row across the salt values.

### Example 2: Sizing a heavy aggregation job

**Situation.** Nightly rollup over 6 TB Parquet (Snappy) input, ~1.8 TB after projecting/filtering and ~600 GB shuffle write (compressed, after partial aggregation). Cluster: 40 workers x 16 cores x 128 GB, currently one 16-core, 112 GB-heap executor per node, `spark.sql.shuffle.partitions=200`, AQE on with defaults. The job spills heavily and 4% of tasks OOM.

**Calculations.**

- Input partitions: 6 TB / 128 MB ≈ 48k tasks (scan stage). 640 cores -> 75 waves; fine.
- Shuffle: 600 GB / 150 MB = 4,000 partitions. 4,000 / 640 ≈ 6 waves. Start AQE higher (8,000) and let it coalesce toward the advisory size.
- Current per-partition size: 600 GB / 200 ≈ 3 GB compressed, several times that once deserialised. That alone explains the spill and OOMs. AQE coalescing only *merges* partitions; it cannot split 200 large ones into more.
- Memory per task: unified region ≈ (112 GB - 300 MB) x 0.6 ≈ 67 GB shared by 16 tasks, so each task gets ≈ 2.1-4.2 GB. That is plenty for a 150-250 MB partition and hopeless for a 3 GB one.
- Executor layout: 40 nodes x 4 executors of 4 cores / 24 GB heap + 4 GB overhead = 160 executors, 640 cores. Per task this is roughly the *same* memory as before ((24 GB - 0.3) x 0.6 / 4 ≈ 3.6 GB max). The reason to re-slice is shorter G1 pauses on 24 GB heaps and a smaller blast radius per lost executor, not more memory per task.

```python
conf = {
 "spark.executor.cores": "4",
 "spark.executor.memory": "24g",
 "spark.executor.memoryOverhead": "4g",
 "spark.memory.storageFraction": "0.2",                 # no caching in this job
 "spark.sql.shuffle.partitions": "6000",                # upper bound; AQE will coalesce
 "spark.sql.adaptive.coalescePartitions.initialPartitionNum": "8000",
 "spark.sql.adaptive.advisoryPartitionSizeInBytes": "256m",
 "spark.sql.adaptive.coalescePartitions.parallelismFirst": "false",
 "spark.sql.files.maxPartitionBytes": "256m",           # fewer, larger scan tasks (24k)
}
```

**Result reasoning.** The fix that removes spill is the partition count: starting from 8,000 shuffle partitions and letting AQE coalesce toward 256 MB gives roughly 2,500-4,000 reduce tasks of a size that fits in each task's ~2-4 GB share. The executor re-slicing does not change memory per task. It shortens GC pauses and reduces lost work when an executor dies. A lower `storageFraction` lets execution use the memory the job would otherwise reserve for caching. Verify afterwards: spill columns near zero, max task shuffle read within ~2x of the median, GC time under ~10% of task time.

### Example 3: Making a query prune

**Situation.** Dashboard query on a 40 TB Delta table partitioned by `event_date`, with `customer_id` data-skipping. Typical query:

```sql
SELECT customer_id, sum(amount)
FROM sales s JOIN calendar c ON s.event_date = c.d
WHERE c.fiscal_quarter = 'FY25Q2' AND upper(s.channel) = 'WEB'
GROUP BY customer_id
```
Initial plan: scans 100% of `sales`.

**Diagnosis from `EXPLAIN FORMATTED`.**
- No `dynamicpruningexpression` on `event_date` -> `calendar` is small but DPP wasn't applied: the join condition compares `s.event_date` (DATE) to `c.d` (TIMESTAMP in the calendar table), an implicit cast on the partition column side.
- `upper(channel) = 'WEB'` is not in `PushedFilters`.

**Fix.**

```sql
SELECT customer_id, sum(amount)
FROM sales s
JOIN (SELECT CAST(d AS DATE) AS d FROM calendar WHERE fiscal_quarter = 'FY25Q2') c
  ON s.event_date = c.d
WHERE s.channel IN ('WEB', 'web', 'Web')      -- or normalise channel at ingest to a canonical value
GROUP BY customer_id
```
**Under the hood.** Cast moved to the dimension side, so the join key types match and the partition column is referenced directly; DPP inserts the dynamic filter from the broadcast calendar subset, restricting the scan to ~90 partitions (a quarter) out of ~1,500. The channel predicate becomes a simple pushed `In` filter used by Parquet row-group stats/dictionary filtering. Longer term: store a normalised `channel` column at ingestion (Silver) so pruning and skipping are possible.

---

## Cheat sheet

| Need | Setting / API | Default | Note |
|---|---|---|---|
| Shuffle partitions | `spark.sql.shuffle.partitions` | `200` | set high with AQE; `auto` on Databricks |
| AQE | `spark.sql.adaptive.enabled` | `true` (3.2+) | master switch |
| Target partition size | `spark.sql.adaptive.advisoryPartitionSizeInBytes` | `64MB` | 128-256 MB for big jobs |
| Preserve parallelism | `...coalescePartitions.parallelismFirst` | `true` | set `false` for size-driven coalescing |
| Skew join | `spark.sql.adaptive.skewJoin.enabled` / `skewedPartitionFactor` / `skewedPartitionThresholdInBytes` | `true` / `5` / `256MB` | SMJ only |
| Broadcast threshold | `spark.sql.autoBroadcastJoinThreshold` | `10MB` | `-1` disables; hint `broadcast()` |
| Broadcast timeout | `spark.sql.broadcastTimeout` | `300s` | |
| Prefer SMJ | `spark.sql.join.preferSortMergeJoin` | `true` | `false` allows SHJ |
| Join hints | `BROADCAST`, `MERGE`, `SHUFFLE_HASH`, `SHUFFLE_REPLICATE_NL` | | priority in that order |
| Input split | `spark.sql.files.maxPartitionBytes` / `openCostInBytes` | `128MB` / `4MB` | |
| DPP | `spark.sql.optimizer.dynamicPartitionPruning.enabled` | `true` | needs partitioned fact + selective dim |
| CBO | `spark.sql.cbo.enabled`, `...joinReorder.enabled` | `false`/`false` | `ANALYZE TABLE` |
| Codegen | `spark.sql.codegen.wholeStage`, `...maxFields` | `true`, `100` | |
| Parquet pushdown | `spark.sql.parquet.filterPushdown` | `true` | |
| Nested pruning | `spark.sql.optimizer.nestedSchemaPruning.enabled` | `true` | |
| Memory fractions | `spark.memory.fraction` / `storageFraction` | `0.6` / `0.5` | |
| Off-heap | `spark.memory.offHeap.enabled` / `size` | `false` / `0` | |
| Overhead | `spark.executor.memoryOverhead` | `max(384m, 10%)` | raise for PySpark |
| Speculation | `spark.speculation`, `.multiplier`, `.quantile` | `false`, `1.5`, `0.75` | idempotent sinks only |
| Serializer | `spark.serializer` | Java | Kryo for RDD-heavy code |
| Driver result | `spark.driver.maxResultSize` | `1g` | |
| Shuffle compression | `spark.shuffle.compress`, `spark.io.compression.codec` | `true`, `lz4` | |
| Plan inspection | `df.explain("formatted")`, `explain("cost")`, `explain("codegen")` | | SQL tab for AQE final plan |
| Rule debugging | `spark.sql.planChangeLog.level`, `spark.sql.optimizer.excludedRules` | | |
| Diagnose skew | `groupBy(key).count().orderBy(desc)` ; `spark_partition_id()` | | |
| Bucketing | `bucketBy(n, col).sortBy(col).saveAsTable` | | not for Delta |

---

## Quiz

**1.** A stage's slowest task reads 40x more shuffle data than the median. Which is the most direct fix for a skewed sort-merge inner join in Spark 3.5?
- A. Increase `spark.executor.memory`
- B. Ensure AQE skew join is enabled and thresholds suit the data
- C. Enable speculation
- D. Increase `spark.sql.shuffle.partitions` to 100,000

**2.** Which join can Spark NOT run as a broadcast hash join?
- A. Inner join, either side small
- B. Left outer join, small right side
- C. Left outer join, small left side
- D. Left semi join, small right side

**3.** Default value of `spark.sql.autoBroadcastJoinThreshold`:
- A. 1 MB  B. 10 MB  C. 100 MB  D. 1 GB

**4.** Which filter is most likely to be pushed down to a Parquet scan?
- A. `upper(country) = 'DE'`
- B. `my_udf(country) = 'DE'`
- C. `country = 'DE'`
- D. `cast(country as int) = 5`

**5.** Which statement about the unified memory model is correct?
- A. Storage can evict execution memory
- B. Execution can evict storage down to the storage floor
- C. Both are fixed sizes
- D. User memory is shared with execution

**6.** What does AQE's `AQEShuffleRead coalesced` indicate?
- A. Small post-shuffle partitions were merged at runtime
- B. The join was converted to a broadcast
- C. Skewed partitions were split
- D. Data was read from cache

**7.** Speculative execution is most dangerous for:
- A. Idempotent Delta writes
- B. Tasks with non-idempotent external side effects
- C. CPU-bound narrow transformations
- D. Parquet scans

**8.** Which is true about the default Java serializer vs Kryo for DataFrame shuffles?
- A. Kryo is always used for DataFrame shuffles
- B. DataFrame shuffle rows use Tungsten binary format; the serializer choice matters little
- C. Java serialization is used for every row
- D. Kryo is required for UnsafeRow

**9.** Dynamic partition pruning requires (default settings):
- A. A non-partitioned fact table
- B. An equi-join on a partition column with a selective filter on the other side that can be broadcast
- C. CBO to be enabled
- D. Bucketed tables

**10.** An executor is killed by the cluster manager with heap usage well under `-Xmx`. Which config is the first candidate?
- A. `spark.sql.shuffle.partitions`
- B. `spark.executor.memoryOverhead`
- C. `spark.memory.fraction`
- D. `spark.sql.adaptive.enabled`

### Quiz answers

<details markdown="1">
<summary>Show answers</summary>

1. **B** — AQE splits skewed SMJ partitions at runtime; more memory/speculation do not rebalance the work.
2. **C** — The preserved (left) side of a left outer join cannot be the broadcast build side.
3. **B** — 10 MB (`10485760` bytes).
4. **C** — Column-vs-literal comparisons are translated to data source filters; functions/UDFs/casts on the column are not.
5. **B** — Execution may evict cached blocks down to the protected storage floor; storage cannot evict execution.
6. **A** — "coalesced" means adjacent small shuffle partitions were merged; "skewed" and "local" are the other variants.
7. **B** — Duplicate attempts re-run external side effects; file commit is coordinated but external calls are not.
8. **B** — Row data in shuffles/caches is already `UnsafeRow`/columnar bytes; Kryo matters for RDD/closure objects.
9. **B** — DPP needs a partition-column equi-join, a selective dimension filter, and (by default) a broadcastable filtering side.
10. **B** — Off-heap/native/Python memory counts toward the container limit via overhead, not heap.

</details>

---

## Scenario-based problems

### Scenario 1: Aggregation spills and loses executors

**Symptoms.** 5 TB input, groupBy on `(tenant_id, day)` with `count(distinct user_id)` and `percentile_approx`. The stage after the shuffle shows 200 tasks, each ~6 GB of shuffle read, huge spill (disk 3 TB), executors dying with `OutOfMemoryError: Java heap space`. Cluster: 30 nodes x 16 cores x 64 GB; one executor per node with 56 GB heap.

<details markdown="1">
<summary>Solution</summary>

Root cause: 200 shuffle partitions for a ~1.2 TB shuffle (6 GB per partition), and 16 concurrent tasks per executor each with only ~1-2 GB of the unified region (a 6 GB partition cannot fit in that, so it spills or OOMs); `count(distinct)` + `percentile_approx` use `ObjectHashAggregate`/Expand-based plans (large buffers).

Plan:
1. Partitions: 1.2 TB / ~150 MB = 8,000. Set `spark.sql.shuffle.partitions=8000` (or `initialPartitionNum=8000` with AQE, advisory 128m).
2. Executors: per-task memory today is (56 GB - 0.3) x 0.6 / 16 ≈ 2.1 GB max (≈ 1 GB min). That is enough for a 150 MB partition, so the partition count, not the executor layout, is the main fix. Optionally re-slice into 4 executors per node (4 cores, 12 GB heap + 3 GB overhead; per task ≈ 1.75 GB max, about the same) for shorter GC pauses. If the aggregation buffers still spill, lower cores per executor while keeping the heap to raise memory per task.
3. Reduce per-key state: replace `count(distinct user_id)` with `approx_count_distinct` (HLL, `rsd` 0.01-0.05) if exactness isn't required; or do a two-step exact count: `dropDuplicates(["tenant_id","day","user_id"])` (shuffle) then `count`.
4. `spark.memory.storageFraction=0.2` (no caching), keep AQE.

```python
spark.conf.set("spark.sql.shuffle.partitions", "8000")
spark.conf.set("spark.sql.adaptive.advisoryPartitionSizeInBytes", "128m")
agg = (events.groupBy("tenant_id", "day")
       .agg(F.approx_count_distinct("user_id", 0.02).alias("users"),
            F.expr("percentile_approx(latency_ms, 0.95, 1000)").alias("p95")))
```
Verify: spill metrics near zero; no task with shuffle read > ~300 MB; check for tenant skew (one giant tenant): if present, salt `(tenant_id, day, salt)` with two-phase aggregation for the decomposable parts (HLL sketches can be merged: use `hll_sketch_agg`/`hll_union_agg` in Spark 3.5+; percentile needs t-digest/approx-merge alternatives or accept single-stage).
</details>

### Scenario 2: A join that used to be fast

**Symptoms.** A daily join of `orders` (2 TB) and `customers` (400 MB Parquet) was a broadcast join taking 8 min. After a pipeline change that wrapped `customers` in a view computing `SELECT *, md5(email) AS email_hash FROM raw.customers`, it takes 70 min and shows `SortMergeJoin`. `autoBroadcastJoinThreshold` is the default.

<details markdown="1">
<summary>Solution</summary>

Even before the change, 400 MB exceeded the 10 MB threshold, so the broadcast came from either an explicit hint, a raised threshold, or AQE converting at runtime using actual sizes after filters. The view adds a `Project` with an expression; the size estimate becomes `sizeInBytes` scaled by schema width (an added string column increases the estimate beyond the previously-just-under threshold) and loses hint propagation if the hint was applied to the table name inside a different query block.

Debug:
```python
spark.sql("SELECT * FROM customers_v").explain("cost")   # compare sizeInBytes to threshold
```
Fix: apply the hint where it will apply to the final relation:
```python
from pyspark.sql.functions import broadcast
res = orders.join(broadcast(spark.table("customers_v").select("customer_id", "segment", "email_hash")), "customer_id")
```
Also (1) project only the needed columns before broadcasting (400 MB -> maybe 40 MB), (2) set `spark.sql.adaptive.autoBroadcastJoinThreshold=200MB` so AQE converts at runtime, (3) verify driver memory/`maxResultSize` can hold the build side, (4) compute `md5` after the join if only needed on a few rows.
</details>

### Scenario 3: Choose and configure the joins

**Problem.** `events` (3 TB, partitioned by `event_date`, ~1,000 days) joins to `dim_date` (3,650 rows) filtered to a fiscal quarter, then to `devices` (80 GB) on `device_id`, and finally `dim_country` (250 rows). The query currently reads all partitions and runs two SMJs. Write the optimised PySpark and explain the plan expectations.

**Starter code**

```python
q = (events
     .join(dim_date, events.event_date == dim_date.d)
     .join(devices, "device_id")
     .join(dim_country, "country_code")
     .filter(dim_date.fiscal_quarter == "FY25Q2")
     .groupBy("country_name", "device_type").agg(F.count("*").alias("n")))
```

<details markdown="1">
<summary>Solution</summary>

```python
from pyspark.sql import functions as F
from pyspark.sql.functions import broadcast

dd = (dim_date.filter(F.col("fiscal_quarter") == "FY25Q2")
              .select(F.col("d").cast("date").alias("event_date")))      # match key type; filter BEFORE join

ev = events.select("event_date", "device_id", "country_code")            # projection pushdown, only 3 cols

dev = devices.select("device_id", "device_type")                         # 80 GB -> a few GB with 2 columns

q = (ev.join(broadcast(dd), "event_date")                                # DPP: partition filter from dd (tiny)
       .join(broadcast(dim_country.select("country_code", "country_name")), "country_code")
       .join(dev, "device_id")                                           # SMJ or AQE-converted join
       .groupBy("country_name", "device_type").agg(F.count("*").alias("n")))

spark.conf.set("spark.sql.adaptive.autoBroadcastJoinThreshold", "512MB") # AQE may broadcast `dev` if projection makes it small
q.explain("formatted")
```

Expected plan notes: (1) `PartitionFilters: [dynamicpruningexpression(event_date IN ...)]` or, since `dd` is tiny and literal, a collected filter, reading ~90 partitions instead of ~1,000; (2) `BroadcastHashJoin` for `dd` and `dim_country`; (3) `devices` projected to 2 columns — `ReadSchema` shows only `device_id`, `device_type`; if its in-memory size is under the AQE threshold the final plan converts to `BroadcastHashJoin`, otherwise SMJ/SHJ (hint `SHUFFLE_HASH` on `dev` if it is 3x+ smaller than the 90-partition event slice and partitions fit memory); (4) two-phase aggregation with a tiny final shuffle (country x device_type). Reorder the filter before joins (Catalyst would push it, but making it explicit also fixes the cast issue that blocks DPP).
</details>

### Scenario 4: Salt a skewed window

**Problem.** `pageviews` (60B rows) has a hot `site_id` (35% of rows). Required: (a) hourly distinct-visitor-agnostic view counts per `site_id`, and (b) for each site, the top 3 pages by views per hour. Current code OOMs on the hot site's window partition. Fix it.

**Starter code**

```python
agg = pageviews.groupBy("site_id", "hour", "page").agg(F.count("*").alias("views"))
w = Window.partitionBy("site_id", "hour").orderBy(F.desc("views"))
top3 = agg.withColumn("rk", F.row_number().over(w)).filter("rk <= 3")
```

<details markdown="1">
<summary>Solution</summary>

Analysis: the `groupBy(site_id, hour, page)` is fine (key cardinality is high across `page`, partial aggregation helps). The OOM is in the *window*: one `(site_id, hour)` partition lists all pages for the hot site-hour. After the aggregation, that partition has at most `#distinct pages` rows (not 35% of 60B), so the issue may be the aggregation's skew in `site_id` (not at `site_id, hour, page` level). Check numbers first: rows per `(site_id, hour)` after `agg`.

If a hot partition still has e.g. 500M distinct pages, use a two-level top-N:

```python
N = 3
S = 64
salted = (agg.withColumn("salt", F.abs(F.hash("page")) % S))             # deterministic salt from page, not rand()
local = (salted
    .withColumn("rk", F.row_number().over(
        Window.partitionBy("site_id", "hour", "salt").orderBy(F.desc("views"))))
    .filter(F.col("rk") <= N)                                            # keep top-N per salt bucket
    .drop("rk", "salt"))

top3 = (local
    .withColumn("rk", F.row_number().over(
        Window.partitionBy("site_id", "hour").orderBy(F.desc("views"), "page")))
    .filter(F.col("rk") <= N))
```

Reasoning: the global top-N of a partition is contained in the union of the per-bucket top-Ns (pages are disjoint across buckets since the salt is a function of `page`). The first window works on `1/S` of the hot partition per task; the second window sees at most `S * N` rows per `(site, hour)`. Using `hash(page)` rather than `rand()` makes the plan deterministic across retries (a `rand()` salt could assign the same page to different buckets across recomputes and break the "disjoint" guarantee for pre-aggregated pages, though since `agg` already has one row per page it would still be correct; hash is safer for any un-aggregated variant). Add a tiebreak (`"page"`) for deterministic ordering. Also set `spark.sql.shuffle.partitions` high / rely on AQE.
</details>

### Scenario 5: OOMKilled pandas UDF executors on K8s

**Symptoms.** Spark on K8s, PySpark job with `applyInPandas` over groups; pods are `OOMKilled` (exit code 137) while the Spark UI shows low JVM heap usage. `spark.executor.memory=16g`, overhead default; 8 cores per executor; groups are ~1.5 GB each in memory; a few groups are 6 GB.

<details markdown="1">
<summary>Solution</summary>

The Python workers (one per concurrent task: 8 per executor) each materialise a group as a pandas DataFrame plus Arrow buffers plus copies during processing (often 2-3x group size) — all *outside* the JVM heap, counted against the container limit through overhead. With default overhead (10% / 40% factor for PySpark on K8s ≈ 6.4 GB), 8 workers x several GB blow the pod limit.

Fixes:
1. Raise `spark.executor.memoryOverhead` (e.g. 24g) and/or set `spark.executor.pyspark.memory` explicitly so the budget is intentional.
2. Reduce concurrency: fewer cores per executor (`spark.executor.cores=2-4`), same pods count x2.
3. Shrink groups: add a secondary key (sub-groups) where the algorithm permits, or skew-split the 6 GB groups.
4. Reduce `spark.sql.execution.arrow.maxRecordsPerBatch` (applies to batches within a group for `mapInPandas`; `applyInPandas` still loads whole groups).
5. Use `spark.sql.execution.arrow.pyspark.selfDestruct.enabled` (`false` by default; helps `toPandas`) where relevant, and avoid unnecessary pandas copies in the UDF (`inplace`, drop columns early).
6. Reduce JVM heap if mostly idle so the pod has more room: heap 16g -> 8g, overhead 16g.
</details>

### Scenario 6: Small-file read amplification

**Symptoms.** A table of 2.5M Parquet files averaging 4 MB (10 TB) is read daily. Driver spends 15 min listing before any task starts; the scan stage has ~160k tasks, most under 1 s; scheduler delay dominates. Cluster is mostly idle.

<details markdown="1">
<summary>Solution</summary>

Problems: listing/metadata cost on the driver, plus per-file and per-task fixed overhead. With default settings each file "costs" its size plus `openCostInBytes`: 4 MB + 4 MB = 8 MB, so about 16 files fit in a 128 MB split. That gives 2.5M / 16 ≈ 156k tasks, each spending more time opening files and reading footers than reading data.

Short term:
- `spark.sql.files.maxPartitionBytes=512m` (fewer, larger tasks), `spark.sql.files.openCostInBytes` unchanged or bigger; parallel listing `spark.sql.sources.parallelPartitionDiscovery.threshold` (default `32`) is already parallel but still slow at this scale. For Delta tables listing isn't needed (the transaction log provides the file list) — checkpoint files make this fast; verify the table is Delta rather than raw Parquet.
- Compact: `OPTIMIZE` (Delta) with target ~1 GB files, or a Spark job `repartition(n)` rewrite for plain Parquet.
- Fix the writer: coalesce/`REBALANCE` before write, `optimizeWrite`/`autoCompact`, `maxRecordsPerFile`, reduce partition cardinality.

Verification: files count, average size, scan task count (target ~ total_bytes / 256 MB ≈ 40k tasks), listing time in the driver log/"metadata time" in the SQL tab.
</details>

---

## Review questions

The first twenty are deep-dive interview questions on the topics above; the last few check common misconceptions.

**1. (Intermediate) A stage has 200 tasks; 199 finish in 20 s and one takes 25 minutes. List the possible causes and how you distinguish them.**

Compare the slow task's metrics with the median: (a) *Input/shuffle-read size* much larger -> data skew (hot key or giant partition); (b) similar size but longer *GC time* -> memory pressure on that executor; (c) similar size, high *scheduler delay / fetch wait* on one host -> bad node/disk/network (speculation or exclusion fits); (d) high *spill* only on that task -> skew-related memory pressure; (e) it processes a different *locality level* (e.g. remote read) -> storage issue. Group by executor/host in the Stage page's task table. Fix skew by AQE/broadcast/salting; fix node issues by speculation or `excludeOnFailure`.

**2. (Advanced) Explain exactly when AQE considers a partition skewed and what it does. Why might your obviously skewed join not be split?**

Partition is skewed if `size > skewedPartitionFactor (5) * median` AND `size > skewedPartitionThresholdInBytes (256MB)`. AQE splits it into sub-partitions by map-output ranges (~`advisoryPartitionSizeInBytes`) and duplicates the matching partition of the other side. Not split when: (1) the join isn't an SMJ (e.g. already BHJ, or full outer); (2) the skewed side is the non-splittable side for the join type (e.g. the right side of a left outer join); (3) the partition is below 256 MB (lower the threshold, e.g. 64MB, for mid-size data) or below 5x median (when *many* partitions are large the median is large, so the factor isn't met); (4) skew is in an aggregation/window, not a join; (5) the hot key's rows originate from a single map task, so there is nothing to split by; (6) AQE disabled or the plan contains an extra `Exchange` that makes `OptimizeSkewedJoin` not applicable (it needs the SMJ children to be shuffle stages directly; an extra shuffle between can disable it unless `forceOptimizeSkewedJoin=true`).

**3. (Advanced) You join a 5 TB fact with a 3 GB dimension. Broadcast would be ideal but fails. Why, and what are your alternatives?**

3 GB compressed Parquet can be tens of GB as a hash table; the driver must collect it (`maxResultSize`, driver heap), serialise, and broadcast to each executor, hitting the 300 s timeout or OOM, and near the ~8 GB cap. Alternatives: (1) filter/project the dimension to only needed columns/rows (often reduces by 10x), then broadcast; (2) shuffle hash join with the dimension as the build side (`SHUFFLE_HASH` hint) and many partitions so each build partition fits memory; (3) SMJ + AQE skew handling; (4) bucket both sides on the key; (5) semi-join pre-filter: derive the distinct keys present in the fact (or its filtered slice), semi-join the dimension to those keys, then broadcast; (6) DPP/dynamic file pruning if the fact is partitioned/clustered on the join key; (7) on Databricks, Photon's hash joins and larger instances.

**4. (Intermediate) What is the difference between `spark.sql.shuffle.partitions` and `spark.default.parallelism`? Which applies to `df.groupBy`?**

`spark.sql.shuffle.partitions` (200) applies to DataFrame/SQL shuffles (joins, aggregations, window). `spark.default.parallelism` applies to RDD shuffles without an explicit count and `parallelize`. `df.groupBy` uses the SQL one (and AQE may coalesce it).

**5. (Advanced) Why does executor core count affect OOM likelihood even though total memory stays the same?**

Execution memory is shared by concurrently running tasks (each gets between 1/2N and 1/N of the pool). With 16 cores each task gets ~1/16 of the pool; doubling cores with the same heap halves per-task memory, so sorts/hash maps spill earlier and non-spillable structures (build-side hash maps, `collect_list`) OOM. The fix is to raise the heap-per-core ratio: lower `spark.executor.cores` while keeping `spark.executor.memory`, or raise memory. Note the trap: re-slicing a node into more executors with proportionally smaller heaps keeps heap-per-task constant and does not reduce OOMs (it mainly helps GC).

**6. (Intermediate) `Container killed by YARN for exceeding memory limits` appears but heap usage looks fine. What do you change?**

The JVM heap is within limits; the container exceeded heap + overhead because of off-heap/native memory: Netty direct buffers (shuffle), Python workers, Arrow buffers, off-heap Tungsten, thread stacks, Parquet native buffers. Raise `spark.executor.memoryOverhead` (and `spark.executor.pyspark.memory` for PySpark), reduce `spark.sql.execution.arrow.maxRecordsPerBatch`, reduce cores per executor (fewer concurrent Python workers/native buffers), reduce `spark.reducer.maxSizeInFlight` if fetch buffers are the cause. On K8s the same appears as `OOMKilled` / exit code 137.

**7. (Advanced) A query filters on `WHERE to_date(ts) = '2025-06-01'` over a Delta table clustered by `ts`; scan reads 100% of files. Why, and what is the fix?**

The predicate wraps the column in a function, so it is not pushed as a column-versus-literal comparison and file statistics (min/max of `ts`) can't be used (Databricks can derive some date expressions on generated columns, but a plain function call is not enough). Rewrite as a range: `ts >= '2025-06-01' AND ts < '2025-06-02'`, or define a generated column `ts_date = CAST(ts AS DATE)` on the table and filter on it (Delta can use generated-column partition filters). Verify `PushedFilters` / "files pruned" afterwards.

**8. (Advanced) Describe whole-stage codegen's failure modes in production and how to detect them.**

Detection: plan nodes lack the `*(n)` prefix, `EXPLAIN CODEGEN` shows no generated subtree, or the logs show "Whole-stage codegen disabled for plan (id=...)" / "Code of method grows beyond 64 KB" followed by fallback to interpreted execution. Causes: schema with > `spark.sql.codegen.maxFields` (100) fields, very large expressions (huge `CASE WHEN`, hundreds of `withColumn`), many nested struct accessors. Impact: 2-10x CPU slowdown, no cross-operator fusion. Fixes: narrow schemas before heavy projections, split the transformation across stages (write intermediate or insert an `Exchange`/cache), simplify expression trees, move logic to joins with lookup tables, or on Databricks use Photon which has its own execution model (though unsupported expressions fall back to Spark JVM execution).

**9. (Advanced) When is shuffle hash join better than sort-merge join and what is its risk?**

When one side is much smaller (about 3x) but too large to broadcast, per-partition build hash tables fit memory, and you want to avoid sorting both sides (CPU saved). Risk: the hash map isn't spillable in OSS Spark SHJ; a hot key or too few partitions leads to `OutOfMemoryError`/"Unable to acquire memory" for the build partition. SMJ spills and is robust. AQE can pick SHJ when `maxShuffledHashJoinLocalMapThreshold` allows it; the `SHUFFLE_HASH` hint forces it.

**10. (Intermediate) What is the `NULL` join key problem in skew?**

Rows with `NULL` keys all hash to the same shuffle partition because the hash of null is a constant; an inner/semi join never matches them but they still travel to that single partition on both sides (for outer joins they must be preserved anyway). Filter them out before an inner join (`isNotNull`; Catalyst usually inserts `IsNotNull` filters via `InferFiltersFromConstraints` for inner equi-joins, but not for outer joins), or process them separately for outer joins (null-keyed rows from the preserved side are output with nulls, no shuffle needed).

**11. (Advanced) Explain dynamic partition pruning's `reuseBroadcastOnly` and why DPP sometimes doesn't kick in for SMJ.**

`spark.sql.optimizer.dynamicPartitionPruning.reuseBroadcastOnly=true` (default) means the pruning subquery is only added if the dimension side's result is already going to be broadcast (so the keys come for free from `BroadcastExchange` reuse). With SMJ (dim side too big to broadcast), DPP would need to run an extra subquery, which Spark skips by default. Set to `false` to allow an extra aggregate-based subquery (compute cost vs partition savings) or ensure the filtered dimension is small enough to broadcast (hint it).

**12. (Intermediate) Compare Kryo and Java serialization and say when it matters for DataFrame jobs.**

Kryo is faster/smaller but needs configuration; for DataFrames, shuffle/cache data is in `UnsafeRow`/columnar bytes, so Kryo mostly matters for RDD-API code, closures-adjacent objects (broadcast of JVM objects), `Encoders.kryo`, and some internal objects. Closures themselves always use Java serialization. If you run pure Spark SQL/DataFrame with built-in functions, switching to Kryo yields little.

**13. (Advanced) You set `spark.sql.shuffle.partitions=5000` and AQE is on. The job still has 5000 tasks in a join stage. Why?**

(1) The Exchange was created by an explicit `repartition(5000, ...)`/`REPARTITION` hint, which AQE doesn't coalesce; (2) AQE coalescing is limited by `parallelismFirst=true` and the min partition size (default behaviour tries to keep parallelism at the cluster's default parallelism, so 5000 partitions that are each >1MB aren't merged below the target parallelism); (3) bucketed or already-partitioned inputs bypass the exchange; (4) streaming query (no AQE); (5) coalescing doesn't apply to stages without shuffle statistics yet (first stage reading input); (6) on Databricks, check the runtime's own auto-sizing.

**14. (Advanced) Why can `cache()` slow down a selective query on a Delta table?**

Cached data loses file-level data skipping and partition pruning of the source (filter runs over all cached batches, with only batch-level min/max pruning), the whole table's columns present at cache time are in memory (projection pushdown reduced beforehand only if you selected columns), and the cache competes with execution memory. See Module 04.

**15. (Advanced) A job with speculation enabled writes via `foreachPartition` to a REST API and sometimes produces duplicate records. Explain and fix.**

Speculative attempts run the same partition code concurrently; both can send their requests before one is killed. Spark only coordinates file output commit, not external side effects. Fix: disable speculation for that job, or make the writes idempotent (idempotency keys, upserts keyed by `(partition_id, batch_id, row_id)`), or write to a Delta staging table and push from there.

**16. (Intermediate) How can you check whether Spark used a broadcast join and why would it not, given a small table?**

`explain()` shows `BroadcastHashJoin` / `BroadcastExchange`. Reasons for not broadcasting: estimated size (not actual) > threshold (e.g. Parquet file size small but estimated after join/aggregate with no stats, or a subquery with unknown stats = defaults to huge), the table is on the preserved side of an outer join, the threshold was set to -1, the join is non-equi without a hint (nested loop), or stats from a view/cached relation are missing. Use a hint, run `ANALYZE TABLE`, or rely on AQE which uses real sizes.

**17. (Advanced) What is the unified memory model's eviction asymmetry and what does it mean for caching in a heavy ETL job?**

Execution can evict storage blocks down to the protected storage floor (`storageFraction` * unified region), but storage can never evict execution. So cached data is only guaranteed up to the floor; beyond it, big shuffles or sorts will push cached blocks out (LRU) and `MEMORY_ONLY` data is recomputed. Conversely a job that caches heavily while executing large sorts starves *execution* only to the extent execution is not currently using memory, avoiding deadlock. Practical: when you rely on a cache, use `MEMORY_AND_DISK` (spill instead of drop) and keep `storageFraction` high enough; for ETL without caching set it low.

**18. (Advanced) Explain what changes in the plan when you add `/*+ REBALANCE */` and when it's preferable to `repartition(n)`.**

It inserts a `RebalancePartitions` node that becomes an Exchange whose partitioning AQE can *adjust at runtime*: it coalesces small partitions and splits skewed ones toward the advisory size. `repartition(n)` is a fixed count. Prefer REBALANCE before writes when the output size per task is unknown. It requires AQE; without AQE it behaves like a plain round-robin/hash exchange.

**19. (Advanced) What is the effect of `spark.sql.autoBroadcastJoinThreshold` on AQE, and why might you set `spark.sql.adaptive.autoBroadcastJoinThreshold` higher than the static one?**

The static threshold is compared against *estimates* at planning time; since estimates are conservative or unavailable, you keep it low to avoid broadcasting something large by mistake (an OOM risk with little recovery). AQE compares the threshold with *actual* materialised shuffle sizes of the stage, which are reliable, so you can allow a larger value (e.g. 100-200 MB) with less risk, still bounded by driver/executor memory. Note the actual size is the serialised shuffle size, not hash-table size.

**20. (Intermediate) How do you decide between more executors vs bigger executors?**

Prefer a moderate size (e.g. 4-8 cores, 16-64 GB heap): enough cores to share broadcast/ cached data and reduce per-executor overheads, small enough for G1 GC and for failure blast radius. Very large executors suffer GC pauses and, in HDFS, throughput limits; very small ones duplicate broadcast variables and waste overhead memory, increase shuffle connections. On Databricks choose the instance family (memory-optimised for joins/caching, compute-optimised for CPU-bound, storage-optimised/NVMe for shuffle/disk-cache-heavy) and scale workers, not executor flags.

**21. (Intermediate) A colleague splits each 16-core, 64 GB executor into four 4-core, 16 GB executors to "give each task more memory". Does it work?**

No. Execution memory is shared by the tasks running concurrently in one executor, so what matters is heap per task slot: 64 GB / 16 = 4 GB before and 16 GB / 4 = 4 GB after. The change can still help, through shorter GC pauses on smaller heaps and less lost work when one executor dies. But it adds per-executor overhead and duplicates every broadcast four times per node. To give tasks more memory, raise memory per core or shrink each task's input with more partitions.

**22. (Intermediate) Why is `df.count()` a misleading way to benchmark a tuning change?**

Catalyst optimises the plan for the action you call. For `count()` it prunes every column it doesn't need. Parquet and Delta can answer parts of it from footer or log statistics, and projections or UDFs that do not affect the row count may be removed. The timing then reflects a different, cheaper plan from the one your real job runs. Use `df.write.format("noop").mode("overwrite").save()` to execute the full plan without writing output, and compare stage metrics rather than one wall-clock number.

**23. (Advanced) How do dynamic partition pruning and the runtime Bloom filter join differ?**

Both use a selective join side to reduce the large side at runtime. DPP turns the selective side's keys into a *partition filter*, so whole directories or files are never listed or read, but it only works on partition columns (on Databricks, dynamic file pruning extends the idea to Delta file statistics). The runtime Bloom filter works on any join key. It is applied to rows after they are scanned and before the shuffle, so it saves shuffle and join work but not scan I/O. False positives are harmless because the join still checks every match.

**24. (Advanced) Your job's scan stage is slow, and AQE settings make no difference. Why, and where do you look instead?**

AQE re-plans only at shuffle boundaries, using map-output statistics. The first stage reads input splits whose sizes come from `spark.sql.files.maxPartitionBytes`, `openCostInBytes` and file layout, so AQE never sees them. Look at the scan node instead: files read vs pruned, `PartitionFilters` and `PushedFilters`, `ReadSchema` width, file count and average file size. Fix it with partition or file pruning (filter rewrites, DPP), narrower projections, compaction (`OPTIMIZE`), clustering on filter columns, or a different split size.

---

## References

- Spark SQL Performance Tuning (caching, join hints, AQE, coalescing): https://spark.apache.org/docs/latest/sql-performance-tuning.html
- Spark Tuning Guide (memory, GC, serialization): https://spark.apache.org/docs/latest/tuning.html
- Spark Configuration: https://spark.apache.org/docs/latest/configuration.html
- Spark SQL hints reference: https://spark.apache.org/docs/latest/sql-ref-syntax-qry-select-hints.html
- Spark Web UI guide: https://spark.apache.org/docs/latest/web-ui.html
- Spark Job Scheduling (dynamic allocation, speculation context): https://spark.apache.org/docs/latest/job-scheduling.html
- Databricks documentation (optimization, AQE, Photon, skew/range join hints): https://docs.databricks.com/
- Databricks blog: "Adaptive Query Execution: Speeding Up Spark SQL at Runtime" (databricks.com/blog)
- Armbrust et al., "Spark SQL: Relational Data Processing in Spark" (SIGMOD 2015) — Catalyst
- Zaharia et al., "Resilient Distributed Datasets: A Fault-Tolerant Abstraction for In-Memory Cluster Computing" (NSDI 2012)
- Neumann, "Efficiently Compiling Efficient Query Plans for Modern Hardware" (VLDB 2011) — the push-based compilation idea behind whole-stage codegen
- Books: *High Performance Spark* (Karau, Warren); *Spark: The Definitive Guide* (Chambers, Zaharia); *Learning Spark, 2nd ed.*
