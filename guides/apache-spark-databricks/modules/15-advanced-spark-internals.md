# Module 15 — Advanced Spark Internals

> **TLDR:** How Spark really works below the DataFrame API (executor memory regions, the task scheduler, barrier mode, RDD lineage, partitioners, broadcasts and accumulators, DataSource V2, sinks, Catalyst extensions, profiling, Arrow and Photon) and how to use that knowledge to debug and extend production jobs.

## What you'll be able to do

- Compute the exact memory regions of an executor (reserved, user, execution, storage, off-heap, overhead) and explain how execution and storage borrow from each other.
- Configure FIFO and FAIR scheduling with pools, weights and minShare, and predict their effect on concurrent jobs.
- Write a barrier-mode stage for gang-scheduled workloads (distributed training, MPI-style) and explain its failure semantics.
- Read an RDD lineage as five properties and implement a custom RDD and a custom `Partitioner`.
- Use broadcast variables and accumulators correctly, including accumulator double-counting semantics.
- Implement custom batch and streaming data sources (Scala DataSource V2 and the Python Data Source API in Spark 4.0) and custom sinks (`ForeachWriter`, `foreachBatch`).
- Extend Catalyst with `SparkSessionExtensions` (rules, strategies, parser, functions).
- Profile JVM and Python executors with async-profiler, JFR, and py-spy and read flame graphs.
- Explain Arrow-based exchange and how Photon (and open-source native engines) replace Spark's execution layer.

**Prerequisites:** [Module 01](01-spark-fundamentals.md), [Module 04](04-transformations-and-actions.md), [Module 05](05-performance-tuning.md) (Catalyst, Tungsten, AQE, memory management), [Module 07](07-structured-streaming.md) (streaming), [Module 13](13-monitoring-and-observability.md) (observability). Scala reading ability helps for sections 4, 5, 7, 9.

---

## 1. Spark Memory Model

### Container-level view

```
 Container / pod memory limit  (what YARN / Kubernetes / cgroup enforces)
 +--------------------------------------------------------------------------------+
 | JVM heap = spark.executor.memory                                               |
 | +----------------------------------------------------------------------------+ |
 | | Reserved memory: 300 MB (fixed)                                            | |
 | +----------------------------------------------------------------------------+ |
 | | User memory  = (heap - 300MB) * (1 - spark.memory.fraction)    -> 40%      | |
 | |   user data structures, UDF objects, metadata, safeguard against OOM       | |
 | +----------------------------------------------------------------------------+ |
 | | Unified region = (heap - 300MB) * spark.memory.fraction        -> 60%      | |
 | |   +--------------------------------+---------------------------------+     | |
 | |   | Storage (cache, broadcast)     |  Execution (shuffle, join, sort,|     | |
 | |   | initial = storageFraction 0.5  |  aggregation buffers)           |     | |
 | |   |<----- soft boundary: both borrow from each other ------------>|   |     | |
 | |   +--------------------------------+---------------------------------+     | |
 | +----------------------------------------------------------------------------+ |
 | Off-heap (if spark.memory.offHeap.enabled): spark.memory.offHeap.size, split   |
 |   into storage/execution with the same storageFraction logic                   |
 +--------------------------------------------------------------------------------+
 | spark.executor.memoryOverhead  (non-heap: thread stacks, metaspace, direct     |
 |   buffers/Netty, JVM internals, Python workers unless pyspark.memory is set)   |
 | spark.executor.pyspark.memory  (optional cap for Python workers)               |
 +--------------------------------------------------------------------------------+
   Container limit = heap + memoryOverhead + pyspark.memory (+ offHeap.size)
```

### Defaults and formulas

| Config | Default | Notes |
|---|---|---|
| `spark.executor.memory` | `1g` | JVM heap (`-Xmx`) |
| `spark.memory.fraction` | `0.6` | Fraction of `(heap - 300MB)` for execution + storage |
| `spark.memory.storageFraction` | `0.5` | Part of the unified region immune to eviction by execution |
| `spark.memory.offHeap.enabled` | `false` | Tungsten/columnar may use off-heap |
| `spark.memory.offHeap.size` | `0` | Must be > 0 when enabled; **additive** to the container request |
| `spark.executor.memoryOverhead` | `max(384MB, 0.10 * executorMemory)` | `0.10` is `spark.executor.memoryOverheadFactor`; K8s non-JVM (Python/R) jobs default factor `0.40` (`spark.kubernetes.memoryOverheadFactor` in older versions) |
| `spark.executor.pyspark.memory` | unset | If set, Python workers are limited via `resource` module (Linux) and added to container size |
| `spark.driver.memory`, `spark.driver.memoryOverhead` | `1g`, same formula | Driver analogues |
| `spark.driver.maxResultSize` | `1g` | Max total serialized result size across partitions for an action |
| `spark.memory.useLegacyMode` | removed | Static memory manager removed in Spark 3.0 |

Why these regions exist: the **reserved** 300 MB protects Spark's own bookkeeping; **user memory** is deliberately left unmanaged so your code (UDF objects, broadcast values deserialized by your code, Scala collections) has headroom that Spark does not account for; the **unified region** is the only part Spark tracks precisely, which is why Spark can *spill* there instead of crashing. Everything outside the heap (overhead, Python workers, off-heap) is invisible to the JVM garbage collector but very visible to the container's memory limit, which is why "healthy GC, container killed" is such a common combination.

Worked example: `spark.executor.memory=10g` (10240 MB).

```
usable   = 10240 - 300                    = 9940 MB
unified  = 9940 * 0.6                     = 5964 MB
storage  (protected) = 5964 * 0.5         = 2982 MB
user     = 9940 * 0.4                     = 3976 MB
overhead = max(384, 0.1 * 10240 = 1024)   = 1024 MB
container request = 10240 + 1024          = 11264 MB   (+ offHeap.size + pyspark.memory if set)
```

The same arithmetic as a small, runnable helper (handy when sizing clusters or answering interview questions):

```python
def executor_budget(heap_mb: int, cores: int, fraction: float = 0.6,
                    storage_fraction: float = 0.5, overhead_factor: float = 0.10,
                    offheap_mb: int = 0, pyspark_mb: int = 0) -> dict:
    usable = heap_mb - 300
    unified = usable * fraction
    overhead = max(384, overhead_factor * heap_mb)
    return {
        "unified_mb": round(unified),
        "protected_storage_mb": round(unified * storage_fraction),
        "user_mb": round(usable * (1 - fraction)),
        "exec_per_task_min_mb": round(unified / (2 * cores)),   # 1/(2N) guarantee, pool fully free of cache
        "exec_per_task_max_mb": round(unified / cores),         # 1/N cap
        "container_mb": round(heap_mb + overhead + offheap_mb + pyspark_mb),
    }

print(executor_budget(10240, cores=5))
```

```text
{'unified_mb': 5964, 'protected_storage_mb': 2982, 'user_mb': 3976, 'exec_per_task_min_mb': 596, 'exec_per_task_max_mb': 1193, 'container_mb': 11264}
```

(Spark actually computes `usableMemory = systemMemory - reservedMemory` where `systemMemory` is `Runtime.maxMemory`, slightly less than `-Xmx` because of survivor space accounting. Observed values in the UI Executors tab "Storage Memory" will be a bit lower than the formula. Minimum heap is `1.5 * reserved = 450MB`, otherwise Spark refuses to start.)

### Borrowing rules (UnifiedMemoryManager)

- Execution can **evict cached blocks** from storage, but only down to the protected storage amount (`storageFraction` of the unified region). Cached data within that protected amount cannot be evicted by execution.
- Storage can borrow free execution memory, but execution memory is **never evicted by storage** (a running task's memory cannot be released arbitrarily; it can only spill itself).
- Per-task fairness: with N active tasks in an executor, each task can acquire between `1/(2N)` and `1/N` of the execution pool. A task asking for more than its share **blocks** until others release, and a consumer that cannot get memory **spills** (sorters, aggregations, hash maps implement `spill()`).
- Spill, not OOM, is the usual outcome of insufficient execution memory. `OutOfMemoryError` occurs when memory that Spark does not manage grows: user memory (huge UDF objects, collected arrays), a single oversized record, a hash map of a skewed key that cannot be split, or broadcast data on the driver.

### Tungsten memory

Tungsten manages memory explicitly: `UnsafeRow` (binary row format, null bitset, fixed-length region, variable-length region), `BytesToBytesMap` for hash aggregation/joins, `UnsafeExternalSorter` for sort, and page-based allocation (`TaskMemoryManager` hands out pages, default max page size depends on cores/memory; heap pages are `long[]` arrays, off-heap pages use `sun.misc.Unsafe`). On-heap Tungsten still lives inside the JVM heap, with the GC cost of large `long[]` pages; **off-heap mode** avoids GC scanning (pages are outside the heap) at the price of explicit sizing.

```python
spark = (SparkSession.builder
    .config("spark.executor.memory", "8g")
    .config("spark.memory.offHeap.enabled", "true")
    .config("spark.memory.offHeap.size", "4g")      # off-heap EXECUTION + STORAGE pool
    .config("spark.executor.memoryOverhead", "2g")  # still needed for threads, netty, python
    .getOrCreate())
```

Gotcha: `spark.memory.fraction` applies to the **heap** pool only; the off-heap pool of size `offHeap.size` is separate and split by the same `storageFraction`. Total managed capacity = heap unified pool + off-heap pool. When off-heap is enabled, the `TaskMemoryManager` allocates Tungsten pages (sorters, hash maps) off-heap, so execution memory pressure moves away from the GC. Columnar vectors used by the vectorized Parquet reader and in-memory cache can separately be placed off-heap with `spark.sql.columnVector.offheap.enabled`.

### Storage side: what lives where

| Data | Region |
|---|---|
| `cache()`/`persist(MEMORY_ONLY)` blocks | Storage (heap, deserialized objects `MEMORY_ONLY` or serialized `MEMORY_ONLY_SER`; DataFrame cache is columnar `CachedBatch`, compressed, `spark.sql.inMemoryColumnarStorage.compressed=true`, batch size 10000) |
| Broadcast variable blocks on executors | Storage (`MEMORY_AND_DISK` level); on the driver the original object is also held |
| Shuffle map output | Local disk (not memory); sort buffers in execution memory |
| Shuffle fetch buffers | Netty off-heap/direct buffers (overhead), `spark.reducer.maxSizeInFlight` 48m, `spark.reducer.maxReqsInFlight` unlimited |
| Python worker data (Arrow batches) | Python process RSS (overhead / pyspark.memory) |
| Task result/serialization buffers | User/overhead |

### Diagnosing memory problems

| Symptom | Likely cause | Action |
|---|---|---|
| `java.lang.OutOfMemoryError: Java heap space` in executor, few GC pauses before | Single huge record, `collect_list` on skewed key, giant UDF object | Increase partitions, fix skew, avoid `collect_list`, bump `executor.memory` |
| `GC overhead limit exceeded` | Heap thrash from many small objects (RDD of tuples, deserialized cache) | Use DataFrames, `MEMORY_ONLY_SER` with Kryo, G1GC tuning, off-heap |
| `Container killed by YARN for exceeding memory limits` / K8s exit 137 / `OOMKilled` | RSS beyond container: off-heap, direct buffers, Python | Raise `memoryOverhead`, set `pyspark.memory`, reduce Arrow batch size |
| Large `Spill (Disk)` in stage | Insufficient execution memory per task | More partitions (smaller per-task data), fewer cores per executor, more memory |
| Cached data partially evicted ("Fraction Cached" < 100%) | Execution reclaiming storage, or cache bigger than storage | `MEMORY_AND_DISK`, bigger executors, unpersist unused |
| Driver OOM | `collect`, `toPandas`, large broadcast, too many partitions metadata (`MapStatus`), huge plan | Raise `driver.memory`, avoid collecting, `spark.driver.maxResultSize` guard |

Per-task memory heuristic: `execution pool / concurrent tasks` ~ `(heap-300MB)*0.6*(1 - storageUsedFraction) / cores`. With 10 GB heap and 5 cores: about 1.2 GB per task before spill. Halving cores per executor doubles per-task memory without changing total memory (at the cost of fewer concurrent tasks and more broadcast copies).

### Memory: Databricks specifics

- Databricks sizes memory settings per instance type; custom `spark.executor.memory` on Databricks is generally not recommended (instance type determines it); `spark.executor.memoryOverhead` can be set in cluster Spark config.
- **Photon** uses off-heap memory heavily; Photon-enabled clusters set off-heap size automatically; custom off-heap sizing may conflict. The Spark UI "Executors" tab may show lower on-heap memory on Photon runtimes for that reason.
- Memory inspection: Spark UI Executors tab (peak JVM, off-heap, storage memory), compute Metrics tab (RSS by node), `system.compute.node_timeline`.

### Memory pitfalls

- Setting `spark.memory.fraction` very high (0.9) starves user memory and metadata: more OOMs, not fewer.
- `spark.executor.memory` too large (> ~64 GB heap) increases GC pauses; prefer more executors with G1GC.
- Forgetting that `offHeap.size` is **not** carved out of the heap: the container request must grow.
- Confusing `spark.executor.memoryOverhead` (non-heap, per executor) with `spark.memory.offHeap.size` (Spark-managed off-heap pool). They both live outside the heap but are separate.

---

## 2. Task Scheduling: FIFO, FAIR and Pools

### Two levels of scheduling

```
Level 1 (between applications): cluster manager - static partitioning, dynamic allocation, YARN queues,
                                K8s resource quotas. Decides how many executors an app gets.
Level 2 (within an application): TaskScheduler / Pool hierarchy - decides which job/stage's tasks run on free slots.
```

Within one SparkContext, multiple jobs can run concurrently only if they are submitted from **different threads** (actions block the calling thread). The scheduler (`TaskSchedulerImpl` + `SchedulableBuilder`) holds a `rootPool` containing `TaskSetManager`s (one per stage attempt).

```
rootPool
 ├── Pool "production" (FAIR, weight 2, minShare 4)
 │     ├── TaskSetManager stage 7 (job A)
 │     └── TaskSetManager stage 9 (job B)
 ├── Pool "adhoc" (FIFO, weight 1, minShare 0)
 │     └── TaskSetManager stage 12 (job C)
 └── Pool "default"
```

### FIFO (default)

`spark.scheduler.mode=FIFO` (default). Jobs are ordered by job id (then stage id): the first job gets all available resources (up to its parallelism), and later jobs get leftovers. Fine for a single pipeline; bad for mixed workloads: a large job blocks short interactive queries (head-of-line blocking).

### FAIR

`spark.scheduler.mode=FAIR` assigns tasks round-robin between pools (and between jobs inside a pool when the pool's own mode is FAIR). Pools are configured in an XML file:

```xml
<?xml version="1.0"?>
<allocations>
  <pool name="production">
    <schedulingMode>FAIR</schedulingMode>
    <weight>2</weight>
    <minShare>10</minShare>
  </pool>
  <pool name="adhoc">
    <schedulingMode>FIFO</schedulingMode>
    <weight>1</weight>
    <minShare>0</minShare>
  </pool>
</allocations>
```

Config: `spark.scheduler.allocation.file=/path/fairscheduler.xml` (defaults to `fairscheduler.xml` on the classpath/`conf/`). Pool properties:

| Property | Default | Meaning |
|---|---|---|
| `schedulingMode` | `FIFO` | Policy **among jobs inside the pool** (FIFO or FAIR) |
| `weight` | `1` | Relative share of the cluster when pools compete (weight 2 gets about 2x tasks of weight 1) |
| `minShare` | `0` | Minimum number of CPU cores the pool should get before weighted sharing applies |

Scheduling order between pools: pools with running tasks below `minShare` get priority (ordered by ratio running/minShare); then by running/weight ratio. Pools not listed in the file are created on demand with the defaults above (FIFO, weight 1, minShare 0). Without any pool assignment, jobs go to the pool named `default`.

Assigning a thread's jobs to a pool uses a **thread-local property**:

```python
sc = spark.sparkContext
sc.setLocalProperty("spark.scheduler.pool", "production")   # affects jobs submitted by THIS thread
df.write.saveAsTable("t")
sc.setLocalProperty("spark.scheduler.pool", None)           # reset to default pool
```

Because the property is thread-local, Python needs care: PySpark threads share the JVM, but `setLocalProperty` from a Python `threading.Thread` is **not reliably propagated** unless each Python thread is pinned to its own JVM thread. Pinned thread mode (`PYSPARK_PIN_THREAD=true`) is the default since Spark 3.2, and `pyspark.InheritableThread` additionally copies the parent thread's local properties (job group, pool) into the child. Use:

```python
from pyspark import InheritableThread
def run(pool, query):
    spark.sparkContext.setLocalProperty("spark.scheduler.pool", pool)
    spark.sql(query).write.mode("overwrite").saveAsTable(f"out_{pool}")
ts = [InheritableThread(target=run, args=("production", q1)),
      InheritableThread(target=run, args=("adhoc", q2))]
[t.start() for t in ts]; [t.join() for t in ts]
```

### What fair scheduling does and does not do

- It only matters when **demand exceeds slots**. If the cluster has idle cores, all jobs run regardless of mode.
- It controls **task-level** sharing; it does not preempt running tasks. A long-running task keeps its slot until finished, so FAIR does not guarantee latency for the short query: it only controls who gets the next freed slot. For latency isolation use separate clusters/warehouses or smaller task granularity.
- Spark has **no preemption** (no task kill for fairness). `spark.scheduler.minRegisteredResourcesRatio`/`maxRegisteredResourcesWaitingTime` affect startup only.
- SQL queries: `spark.sql` jobs use the local property of the submitting thread. Spark Thrift Server / Databricks SQL use their own pool assignment (the Thrift server uses `spark.sql.thriftserver.scheduler.pool`).

### Task placement within the scheduler: locality

For each free executor offer, `TaskSetManager` picks tasks by **locality level**: `PROCESS_LOCAL` > `NODE_LOCAL` > `NO_PREF` > `RACK_LOCAL` > `ANY`. It waits `spark.locality.wait` (default `3s`) at each level before degrading (`spark.locality.wait.process`, `.node`, `.rack` default to the same). Reading from object storage has no locality (`NO_PREF`), so waiting only hurts there; for cached RDD partitions the wait helps. On Databricks and cloud storage setting `spark.locality.wait=0` is a common micro-optimization for scan-heavy jobs; it can hurt cache locality.

Other scheduler settings: `spark.task.cpus` (default 1), `spark.task.maxFailures` (4), `spark.stage.maxConsecutiveAttempts` (4), `spark.scheduler.revive.interval` (1s), `spark.excludeOnFailure.enabled` (renamed from `spark.blacklist.*` in 3.1), speculative execution `spark.speculation` (false; `.multiplier` 1.5, `.quantile` 0.75).

### Dynamic resource allocation interaction

With `spark.dynamicAllocation.enabled=true`, executors are requested based on pending tasks (`spark.dynamicAllocation.schedulerBacklogTimeout` 1s, `sustainedSchedulerBacklogTimeout` 1s) and released after `executorIdleTimeout` (60s; `cachedExecutorIdleTimeout` infinite). Pools inform pending-task counts only indirectly. Stage-level scheduling (3.1+, `ResourceProfile`) lets different stages request different executor resources (e.g. GPU for training stage).

### Scheduling: Databricks specifics

- Databricks clusters can enable FAIR via Spark config; SQL warehouses and shared clusters use per-query fair scheduling internally (query watchdog, `spark.databricks.queryWatchdog.*` to kill runaways) and **autoscaling** to resolve concurrency. Job clusters run a single job at a time typically.
- On interactive clusters, notebooks attached to the same cluster compete for the same executors. Databricks runs these clusters with fair sharing between notebooks so one heavy notebook does not completely starve another, but the same "no preemption" caveat applies: a long task still holds its slot. Check the Jobs tab "Pool" column to see how your jobs were assigned.

### Scheduling pitfalls

- Setting a pool name without defining it silently creates a FIFO weight-1 pool.
- `setLocalProperty` before `spark.read` in another thread has no effect on the original thread.
- Expecting FAIR to speed up total throughput: it only redistributes.
- Many tiny jobs from many threads can saturate the driver (scheduler thread, listener bus) before executors.

---

## 3. Barrier Execution Mode

### Motivation

Standard Spark tasks are independent and can be retried individually. Distributed ML training (Horovod, XGBoost-on-Spark, `TorchDistributor`, MPI) needs **all workers alive simultaneously**, able to talk to each other, and restarted together on any failure. Barrier execution (SPARK-24374, Spark 2.4+) provides **gang scheduling**.

### Semantics

```
 Normal stage:   tasks launch as slots free up (wave 1, wave 2, ...), retried independently
 Barrier stage:  ALL N tasks launched at the same time or none launch
                 - if free slots < N: the stage waits (or fails the check, see below)
                 - any task failure => the whole stage attempt is killed and all tasks restarted
                 - speculative execution is disabled for barrier stages
                 - BarrierTaskContext.barrier() = global sync point (like MPI_Barrier)
```

API:

```python
from pyspark import BarrierTaskContext

def train(iterator):
    ctx = BarrierTaskContext.get()
    rank = ctx.partitionId()
    peers = [i.address for i in ctx.getTaskInfos()]   # "host:port" of every task (port is Spark's, not yours)
    ctx.barrier()                                     # wait for all tasks to reach here

    data = list(iterator)
    # Exchange small values between all tasks (3.0+). Returns list of messages ordered by partition id
    hosts = ctx.allGather(message=peers[rank])
    # ... init process group using rank 0's host as master ...
    ctx.barrier()                                     # sync before finishing / after each epoch
    yield (rank, len(data))

rdd = sc.parallelize(range(1000), 4).barrier().mapPartitions(train)
result = rdd.collect()
```

- Entry point: `rdd.barrier()` returns `RDDBarrier` supporting `mapPartitions` (and `mapPartitionsWithIndex` in Scala; PySpark: `mapPartitions`). For DataFrames use `df.rdd.barrier().mapPartitions(...)`; `TorchDistributor` (Spark 3.4+) wraps this. Since Spark 3.5, `DataFrame.mapInPandas(..., barrier=True)` and `mapInArrow(..., barrier=True)` run the function as a barrier stage without dropping to RDDs.
- `BarrierTaskContext` extends `TaskContext`: `barrier()`, `allGather(message: str)`, `getTaskInfos()`, `partitionId()`, `stageId()`, `attemptNumber()`.
- A barrier call has a timeout `spark.barrier.sync.timeout` (default effectively 365 days). `barrier()` throws if tasks time out; each task must call `barrier()` the **same number of times** or you hang until timeout.

### Scheduling constraints

- The stage's task count must be <= total cluster slots (`total executor cores / spark.task.cpus`) *at submission*, otherwise Spark throws `SparkException: [SPARK-24819]: Barrier execution mode does not allow run a barrier stage that requires more slots than the total number of slots in the cluster currently`. The check reruns with backoff while the cluster is still scaling up: `spark.scheduler.barrier.maxConcurrentTasksCheck.interval` (15s) and `...maxFailures` (40).
- Dynamic allocation: the slot check counts currently registered executors, so scale-up must complete first, and open-source Spark's `DAGScheduler` has historically rejected barrier stages outright when dynamic allocation is enabled (SPARK-24942). Use a fixed-size cluster (disable autoscaling) for barrier workloads.
- The barrier RDD chain must keep a 1:1 mapping between barrier tasks and partitions within the stage. Spark rejects stage shapes where that is broken, for example a `coalesce` (narrow, changes partition count) applied to a barrier RDD in the same stage, `union`/`zip` that mixes barrier and non-barrier RDDs in one stage, or a `PartitionPruningRDD` ancestor. A shuffle (`repartition`) before `.barrier()` is fine because it creates a stage boundary.
- Result stage failure semantics: tasks in a barrier stage retried together up to `spark.stage.maxConsecutiveAttempts`; ordering of retried data is nondeterministic unless upstream is deterministic. Barrier stage with a non-deterministic upstream (e.g. `repartition` of unordered data) triggers a **full re-run of the upstream stage** (SPARK-23243/indeterminate stage handling: barrier stages are treated as indeterminate when parents are).

### Practical gang scheduling for ML

```python
# TorchDistributor (pyspark.ml.torch.distributor) builds on barrier mode
from pyspark.ml.torch.distributor import TorchDistributor

def train_fn(lr):
    import torch, torch.distributed as dist
    dist.init_process_group("nccl")
    ...
    return metric

result = TorchDistributor(num_processes=8, local_mode=False, use_gpu=True).run(train_fn, 0.01)
```

`local_mode=False` launches one barrier task per process across workers: each task starts the training script with `torchrun`-style environment (MASTER_ADDR from `allGather` of task addresses). `spark.task.resource.gpu.amount=1` and `spark.executor.resource.gpu.amount` handle GPU assignment (`ctx.resources()["gpu"].addresses`).

### Barrier mode pitfalls

- A single straggler or OOM kills all N tasks, so the cost of failure is N times the usual. Checkpoint model state inside the training loop to your own storage.
- Using fewer partitions than workers wastes GPUs; using more than slots fails scheduling check.
- Heterogeneous skew: one big partition makes all other workers idle at the next `barrier()`.
- Spark Connect / standard access mode / serverless do not support RDD APIs, so barrier mode via RDD is unavailable there; use dedicated access-mode classic clusters or `TorchDistributor`/Ray on Spark.

---

## 4. RDD Internals

### The five properties

An RDD is an immutable, partitioned, lazily evaluated collection defined by:

| # | Property | Method | Purpose |
|---|---|---|---|
| 1 | List of partitions | `getPartitions: Array[Partition]` | Unit of parallelism |
| 2 | Compute function for a partition | `compute(split, context): Iterator[T]` | How to produce a partition from parents |
| 3 | List of dependencies | `getDependencies: Seq[Dependency[_]]` | Lineage for recomputation and stage boundaries |
| 4 | Optional partitioner | `partitioner: Option[Partitioner]` | Hash/range placement of keys (for key-value RDDs) |
| 5 | Optional preferred locations | `getPreferredLocations(split): Seq[String]` | Data locality hints |

```
         textFile("s3://...")            map                     reduceByKey
HadoopRDD ---OneToOneDep---> MapPartitionsRDD ---ShuffleDep---> ShuffledRDD
 (P0..P3)                       (P0..P3)                         (R0..R1, partitioner = HashPartitioner(2))
           [narrow: pipelined in one stage]      [wide: stage boundary]
```

### Dependencies

```scala
abstract class Dependency[T] { def rdd: RDD[T] }
abstract class NarrowDependency[T](_rdd: RDD[T]) extends Dependency[T] {
  def getParents(partitionId: Int): Seq[Int]      // each child partition depends on a small, known set of parent partitions
}
class OneToOneDependency[T](rdd: RDD[T]) extends NarrowDependency[T](rdd)      // map, filter
class RangeDependency[T](rdd: RDD[T], inStart: Int, outStart: Int, length: Int) // union
class PruneDependency[T](rdd: RDD[T], partitionFilterFunc: Int => Boolean)      // PartitionPruningRDD
class ShuffleDependency[K, V, C](rdd, partitioner, serializer, keyOrdering, aggregator, mapSideCombine, shuffleWriterProcessor)
// coalesce(shuffle=false) uses a custom NarrowDependency (PartitionCoalescer): many parents -> one child, still narrow
```

Stage boundaries are drawn at `ShuffleDependency`. Narrow dependencies are pipelined: `compute()` calls chain via iterators, so `map(f).filter(g)` is one pass over the data with no intermediate collection (Volcano-style iterator model at the RDD level; DataFrames replace this with whole-stage codegen).

### Execution path of a task

```
Action (count/collect/save)
  -> SparkContext.runJob(rdd, func)
  -> DAGScheduler.submitJob: build ResultStage; walk dependencies backwards creating ShuffleMapStages
  -> submit stages whose parents are complete (getMissingParentStages)
  -> each stage becomes a TaskSet: ShuffleMapTask (writes shuffle files) | ResultTask (runs func)
  -> TaskSchedulerImpl + SchedulerBackend offer executors; tasks serialized: (rdd, func) closure + task binary (broadcast)
  -> Executor: Task.run -> rdd.iterator(partition, context)
        iterator: if storageLevel != NONE -> getOrCompute (BlockManager) else computeOrReadCheckpoint -> compute()
  -> results via MapOutputTracker (shuffle) or direct/BlockManager (large results > spark.task.maxDirectResultSize 1MiB / maxResultSize)
```

Key internals:
- The **task binary** (RDD + function) is serialized once per stage and broadcast; task deserialization time in the UI is mostly this.
- `MapOutputTracker` on the driver stores `MapStatus` per map task (location + compressed sizes of each reduce partition block; `HighlyCompressedMapStatus` when partitions > `spark.shuffle.minNumPartitionsToHighlyCompress` = 2000, which stores only average sizes plus a bitmap of empty blocks; hence skew detection and `maxSizeInFlight` heuristics are approximate for huge partition counts).
- Shuffle write: `SortShuffleManager` chooses `BypassMergeSortShuffleWriter` (partitions <= `spark.shuffle.sort.bypassMergeThreshold` = 200 and no map-side combine), `UnsafeShuffleWriter` (serialized sorting; requires relocatable serializer, no aggregation, < 16M partitions), or `SortShuffleWriter` (otherwise). One data file + one index file per map task.

The same flow as a diagram:

```mermaid
flowchart TD
    A["Action: count / collect / save"] --> B["SparkContext.runJob"]
    B --> C["DAGScheduler: split DAG at ShuffleDependency into stages"]
    C --> D["Submit stages whose parents are complete"]
    D --> E["TaskSet per stage: ShuffleMapTask or ResultTask"]
    E --> F["TaskSchedulerImpl + pools: assign tasks to executor slots by locality"]
    F --> G["Executor: Task.run calls rdd.iterator(partition)"]
    G --> H{"Shuffle map stage?"}
    H -- yes --> I["Write data + index file, report MapStatus to MapOutputTracker"]
    H -- no --> J["Run action function, return result to driver"]
    I --> D
```

### Writing a custom RDD

```scala
import org.apache.spark.{Partition, SparkContext, TaskContext, NarrowDependency, Dependency}
import org.apache.spark.rdd.RDD

// 1. Partition type
class RangePartition(val index: Int, val start: Long, val end: Long) extends Partition

// 2. A source RDD with no parents: generates numbers from a function, partitioned by range
class GeneratedRDD[T](sc: SparkContext, total: Long, numSlices: Int, gen: Long => T)
    extends RDD[T](sc, Nil) {                                   // Nil => no dependencies

  override protected def getPartitions: Array[Partition] = {
    val step = math.ceil(total.toDouble / numSlices).toLong
    Array.tabulate[Partition](numSlices) { i =>
      new RangePartition(i, i * step, math.min(total, (i + 1) * step))
    }
  }

  override def compute(split: Partition, ctx: TaskContext): Iterator[T] = {
    val p = split.asInstanceOf[RangePartition]
    // lazy iterator: never materialize the partition
    Iterator.range(p.start, p.end).map(gen)
  }

  override protected def getPreferredLocations(split: Partition): Seq[String] = Nil
}

// 3. A dependent RDD: narrow dependency, each child partition reads the same parent partition
class MyMappedRDD[T, U](prev: RDD[T], f: T => U) extends RDD[U](prev) {   // RDD(oneParent) => OneToOneDependency
  override protected def getPartitions: Array[Partition] = firstParent[T].partitions
  override def compute(split: Partition, ctx: TaskContext): Iterator[U] = firstParent[T].iterator(split, ctx).map(f)
}
```

Notes: `compute` must be side-effect-safe (tasks can be retried, speculated). The closure `f` is serialized: capture only serializable values. Calling `iterator(split, ctx)` (not `compute`) on parents honors caching/checkpointing. `getPartitions` is called once on the driver and cached in `partitions_`; it must be deterministic.

### Inspecting lineage

```python
rdd = sc.textFile("data/*.txt").flatMap(str.split).map(lambda w: (w, 1)).reduceByKey(lambda a, b: a + b)
print(rdd.toDebugString().decode())
# (2) PythonRDD[5] at RDD at PythonRDD.scala:53 []
#  |  MapPartitionsRDD[4] at mapPartitions at PythonRDD.scala:145 []
#  |  ShuffledRDD[3] at partitionBy at <unknown>:0 []
#  +-(2) PairwiseRDD[2] at reduceByKey at ...
#     |  PythonRDD[1] at RDD at PythonRDD.scala:53 []
#     |  data/*.txt MapPartitionsRDD[0] ...
print(rdd.getNumPartitions(), rdd.partitioner)       # partitioner: <pyspark.rdd.Partitioner ...>
```

Indentation with `+-(N)` marks shuffle boundaries (the number is the partition count of that RDD). Use `rdd.glom().map(len).collect()` to view partition sizes (cheap skew check on RDDs), `mapPartitionsWithIndex` for per-partition diagnostics.

### Checkpointing and lineage truncation

`rdd.checkpoint()` (with `sc.setCheckpointDir`) is performed **after** the first action by re-running the lineage (unless also persisted: always `cache()` before `checkpoint()`); it replaces dependencies with a `ReliableCheckpointRDD`. Long iterative lineages (ML loops, GraphX) cause `StackOverflowError` on serialization of deep dependency chains and slow recovery: checkpoint every N iterations. `localCheckpoint()` stores in executor storage (fast, not fault tolerant). DataFrame `.checkpoint()` is eager by default (`eager=True`).

### Fault tolerance

Lost partition -> recompute from lineage via `DAGScheduler` resubmitting stages whose shuffle outputs are missing (`FetchFailed` triggers map stage re-run). Narrow-dependency loss recomputes only the needed parent partitions; wide dependency loss may recompute many map outputs. **Indeterminate** computations (random, `repartition` round-robin, non-deterministic UDFs) can produce inconsistent re-computation: Spark 3.x marks such stages indeterminate and re-runs all downstream tasks of a failed fetch to preserve correctness (the "rollback" of result stages is not possible for output already committed, so result stages with indeterminate parents may throw `Spark cannot rollback the ResultStage`).

### RDD pitfalls

- RDD API bypasses Catalyst and Tungsten: no predicate pushdown, Java-object serialization overhead (use Kryo: `spark.serializer=org.apache.spark.serializer.KryoSerializer`, register classes with `spark.kryo.classesToRegister`; `spark.kryo.registrationRequired` default false), 2-5x memory overhead for deserialized objects.
- `rdd.cache()` of a non-serializable class under `MEMORY_ONLY_SER` fails.
- `getPartitions` doing expensive I/O (listing millions of files) stalls the driver at job submit.
- PySpark RDDs pickle every record between JVM and Python (`PythonRDD`, `BatchedSerializer`), the slowest path in Spark.
- RDD API unavailable on Spark Connect, Databricks serverless, and UC standard access mode (use DataFrames; `df.rdd` fails).

---

## 5. Custom Partitioners

### What a Partitioner does

```scala
abstract class Partitioner extends Serializable {
  def numPartitions: Int
  def getPartition(key: Any): Int       // must return 0 <= p < numPartitions, deterministic, null-safe
}
```

Used by `ShuffleDependency` to route each map output record to a reduce partition. Built-ins:

| Partitioner | Rule | Notes |
|---|---|---|
| `HashPartitioner(n)` | `nonNegativeMod(key.hashCode, n)` | Default for `reduceByKey`, `groupByKey`, `join` when no partitioner is set; `null` keys go to partition 0 |
| `RangePartitioner(n, rdd)` | Sampled key boundaries, binary search | Used by `sortByKey`, `repartitionAndSortWithinPartitions`; samples the RDD (an extra job) to compute bounds; `spark.sql.execution.rangeExchange.sampleSizePerPartition` is the SQL analogue (default 100) |
| `PythonPartitioner` | `portable_hash`-based | PySpark `partitionBy` |

Two RDDs with **equal partitioners** (`equals` is implemented: same class and same `numPartitions`) joined by key do **not shuffle** the already-partitioned side (narrow dependency on both): the classic optimization for repeatedly joining a large static table with updates: `big = big.partitionBy(P).persist()`. Operations that preserve the partitioner: `mapValues`, `filter`, `flatMapValues`, `sortByKey`-after-range; `map` and `flatMap` drop it (may change keys) unless `preservesPartitioning=true`.

### Example: hot-key and tenant routing

```scala
import org.apache.spark.Partitioner

// Route hot keys to dedicated partitions, spread the rest by hash.
class HotKeyPartitioner(val numParts: Int, hotKeys: Set[String]) extends Partitioner {
  private val hotIndex: Map[String, Int] = hotKeys.toSeq.sorted.zipWithIndex.toMap
  private val numHot = hotIndex.size
  require(numParts > numHot, "need at least one non-hot partition")

  override def numPartitions: Int = numParts

  override def getPartition(key: Any): Int = key match {
    case null => 0
    case k: String =>
      hotIndex.get(k) match {
        case Some(i) => i                                              // dedicated partition per hot key
        case None    => numHot + Math.floorMod(k.hashCode, numParts - numHot)
      }
    case other => Math.floorMod(other.hashCode, numParts)
  }

  // equals/hashCode are REQUIRED for co-partitioning detection (avoiding shuffles)
  override def equals(other: Any): Boolean = other match {
    case p: HotKeyPartitioner => p.numParts == numParts && p.hotIndex == hotIndex
    case _ => false
  }
  override def hashCode: Int = 31 * numParts + hotIndex.hashCode
}

val partitioned = pairs.partitionBy(new HotKeyPartitioner(64, Set("tenant-A", "tenant-B")))
```

PySpark equivalent: `partitionBy(numPartitions, partitionFunc)` where `partitionFunc` is any `key -> int` function (the function is hashed to detect equality, so use a module-level function, not a fresh lambda, if you want co-partitioning to be recognized):

```python
from pyspark.rdd import portable_hash

NUM_PARTS = 64
HOT = ("tenant-A", "tenant-B")                      # fixed, sorted tuple: deterministic slot per hot key

def tenant_partition(key):                          # module-level function, not a lambda
    if key in HOT:
        return HOT.index(key)                       # dedicated partitions 0..len(HOT)-1
    return len(HOT) + portable_hash(key) % (NUM_PARTS - len(HOT))

rdd = pairs.partitionBy(NUM_PARTS, tenant_partition)   # PySpark applies `% NUM_PARTS` to the result
print(rdd.glom().map(len).collect()[:4])               # per-partition row counts: hot tenants isolated
```

Python 3 randomizes `hash()` of `str` per process. PySpark's `portable_hash` refuses to run unless `PYTHONHASHSEED` is set, and Spark sets `PYTHONHASHSEED` for executor Python workers (defaulting to `0`) so all workers agree. Never use plain `hash(str)` for a routing decision that must be consistent between the driver and workers, or across application runs.

### Design rules

1. **Deterministic and pure**: the same key must map to the same partition across tasks, retries, and recomputation, otherwise results get duplicated or dropped.
2. **Balanced for the key distribution, not the key space**: sample or use histograms. `HashPartitioner` on skewed keys yields skewed partitions; combine with salting (`(key, rand % k)`) and a second aggregation stage.
3. **Implement `equals`/`hashCode`**, or Spark will treat two instances as different and shuffle again.
4. `numPartitions` must be fixed at construction; Spark calls it on the driver when building the `ShuffleDependency`.
5. Keep `getPartition` allocation-free; it's called once per record on the map side.

### DataFrame world

DataFrames do not accept a custom `Partitioner`. Equivalent controls: `repartition(n, cols...)` (hash on expressions, `HashPartitioning` using Murmur3 on `Row` columns, **not** `hashCode`), `repartitionByRange(n, cols...)` (`RangePartitioning` with sampling), `df.rdd.partitionBy` hop for truly custom logic (drops to RDD and loses optimizations), `bucketBy` for storage-time hash bucketing (`HashPartitioning` stored as table metadata, enabling shuffle-free joins and aggregations on bucket columns), and AQE's skew join splitting. Spark 3.3+ **Storage-Partitioned Join** (DSv2 `KeyGroupedPartitioning`; `spark.sql.sources.v2.bucketing.enabled`) allows connectors (Iceberg, Delta in some versions) to report their partitioning for shuffle-free joins. Custom data sources can report `SupportsReportPartitioning`.

Important detail: RDD `HashPartitioner` (Java `hashCode` mod n) and SQL `HashPartitioning` (Murmur3 over the UnsafeRow) produce **different** placements. Re-partitioning an RDD created from a DataFrame with `HashPartitioner` does not match `bucketBy` layout.

### Partitioner pitfalls

- `getPartition` returning out-of-range values causes `ArrayIndexOutOfBoundsException` inside the shuffle writer.
- A partitioner that depends on mutable driver state (a changing hot-key set) is non-deterministic across stage retries.
- `partitionBy` with huge `numPartitions` and tiny data creates many empty tasks; with `HighlyCompressedMapStatus` you lose size info.
- Forgetting `persist()` after `partitionBy`: partitioned layout is recomputed (and re-shuffled) every action.

---

## 6. Broadcast Variables and Accumulators

### Broadcast variables

A broadcast variable ships a read-only value to each executor **once** (not once per task) using a `TorrentBroadcast`: the driver splits the serialized value into blocks (`spark.broadcast.blockSize`, default `4m`), executors fetch blocks from the driver **and from peers** that already have them (BitTorrent-like), avoiding a driver bottleneck. The value is stored in each executor's BlockManager (`MEMORY_AND_DISK`) and deserialized lazily on first `.value` access, once per executor JVM.

```
 closure capture (no broadcast):      broadcast:
 driver --(copy per TASK)--> task 1   driver --(blocks)--> exec A <--> exec B   (peer fetch)
 driver --(copy per TASK)--> task 2          each executor deserializes once, all its tasks share it
```

```python
lookup = {"US": "United States", "DE": "Germany"}          # a few MB
b = spark.sparkContext.broadcast(lookup)

@F.udf("string")
def country_name(code):
    return b.value.get(code)                                # access via .value on the executor

df.select(country_name("code"))

b.unpersist()      # drop executor copies (recomputed/fetched again if used)
b.destroy()        # release everywhere including driver; unusable afterwards
```

Facts:
- Config: `spark.broadcast.compress` (true), `spark.broadcast.blockSize` (4m), `spark.broadcast.checksum` (true).
- Size limit: values are serialized into a byte array on the driver; arrays are limited to 2 GB (`Integer.MAX_VALUE`) and Python pickling doubles memory. The **SQL broadcast hash join** has a separate limit: `spark.sql.autoBroadcastJoinThreshold` (default 10MB; -1 disables) and a hard cap of about 8 GB / 512M rows in `BroadcastExchangeExec` ("Cannot broadcast the table that is larger than 8GB"). `spark.sql.broadcastTimeout` default 300s.
- Broadcasting is for **read-only** data: mutation on an executor affects only the local copy; do not.
- Python: the value is pickled once and unpickled per Python worker process (not per JVM): `n` Python workers per executor = `n` copies of the deserialized object in memory. For big models use `spark.python.worker.reuse` (default true) to keep workers alive across tasks, and load lazily at module level; or use `mapInPandas` iterators.
- Broadcast + closures: referencing a large driver object in a UDF closure without `broadcast()` serializes it into every task binary (warning: "Stage contains a task of very large size").
- DataFrame joins: `F.broadcast(small_df)` or `/*+ BROADCAST(t) */` hints; AQE can convert sort-merge to broadcast at runtime when the shuffle output is below `spark.sql.adaptive.autoBroadcastJoinThreshold` (defaults to the static threshold).
- Cleanup: unreferenced broadcasts are removed by the `ContextCleaner` upon driver-side GC of the `Broadcast` object (`spark.cleaner.referenceTracking` true). Long-lived drivers that never trigger GC may hold executor copies; call `unpersist` explicitly.
- Spark Connect: `sc.broadcast` is not available (no SparkContext on the client); use DataFrame broadcast join hints or UDF-captured values.

### Accumulators

Accumulators are **write-only from tasks, read-only on the driver**, aggregating values through an associative and commutative `AccumulatorV2[IN, OUT]` (`isZero`, `copy`, `reset`, `add`, `merge`, `value`). Built-in: `LongAccumulator`, `DoubleAccumulator`, `CollectionAccumulator`.

```scala
val bad = spark.sparkContext.longAccumulator("badRecords")
df.rdd.foreach(r => if (r.isNullAt(0)) bad.add(1))
println(bad.value)
```

```python
bad = spark.sparkContext.accumulator(0)
def check(row):
    if row.id is None:
        bad.add(1)
df.foreach(check)
print(bad.value)
```

Semantics you must know (a frequent interview topic):

| Context | Guarantee |
|---|---|
| Updates inside an **action** (`foreach`, `foreachPartition`) | Each task's update applied **exactly once** per successful task, even if a task is retried (updates from failed attempts are discarded), including for speculative duplicates |
| Updates inside a **transformation** (`map`, `filter`, UDF) | **At-least-once**: if a task is re-executed (stage retry, speculation, cached partition recomputed after eviction, or a second action re-evaluating the lineage), updates are applied again, so counts can be inflated |
| Lazy evaluation | Value is 0 until an action runs; reading before the action completes is meaningless |
| Failed stage attempts | For ShuffleMapStages that were re-executed, increments may be counted twice |

Use accumulators for **diagnostics/metrics**, not for correctness-critical logic. For exactly-once data-quality counts compute them via DataFrame aggregation (`F.sum(F.when(cond, 1).otherwise(0))`) in the same pass, or in a `foreachBatch` after the write commits.

Named accumulators show up in the Spark UI Stages tab ("Accumulators" table) and, in Scala, in `SQLMetrics` for SQL operators (SQL metrics are accumulators with a different display path: each physical operator's "number of output rows" is an accumulator). PySpark accumulators (`AddingAccumulatorParam`) are updated via a socket from the Python worker to the JVM driver at task completion; custom `AccumulatorParam` supports non-numeric types:

```python
from pyspark.accumulators import AccumulatorParam

class SetParam(AccumulatorParam):
    def zero(self, v): return set()
    def addInPlace(self, a, b): a |= b; return a      # must be associative+commutative

distinct_bad = spark.sparkContext.accumulator(set(), SetParam())
```

Custom Scala accumulator:

```scala
import org.apache.spark.util.AccumulatorV2
class MaxAcc extends AccumulatorV2[Long, Long] {
  private var m = Long.MinValue
  def isZero = m == Long.MinValue
  def copy() = { val c = new MaxAcc; c.m = m; c }
  def reset() = m = Long.MinValue
  def add(v: Long) = m = math.max(m, v)
  def merge(o: AccumulatorV2[Long, Long]) = m = math.max(m, o.value)
  def value = m
}
spark.sparkContext.register(new MaxAcc, "maxLatency")
```

A runnable demonstration of the over-counting (local mode is enough):

```python
acc = spark.sparkContext.accumulator(0)

def tag(x):
    acc.add(1)            # side effect inside a TRANSFORMATION
    return x

rdd = spark.sparkContext.parallelize(range(100), 4).map(tag)
rdd.count()
rdd.count()               # not cached: the map runs again
print(acc.value)

acc2 = spark.sparkContext.accumulator(0)
rdd2 = spark.sparkContext.parallelize(range(100), 4).map(lambda x: x).cache()
rdd2.foreach(lambda x: acc2.add(1))   # update inside an ACTION
rdd2.count()
print(acc2.value)
```

```text
200
100
```

Pitfalls: `CollectionAccumulator` grows driver memory unbounded; accumulators in UDFs with AQE or `cache()` re-execution give surprising counts; accumulator updates are shipped with task results (large accumulator values slow scheduling); in Databricks standard access mode / Spark Connect (no RDD, no `SparkContext`) accumulators are unavailable.

---

## 7. Custom Data Sources (DataSource V2)

### Evolution

| API | Status |
|---|---|
| V1: `RelationProvider`, `BaseRelation`, `TableScan`, `PrunedFilteredScan`, `InsertableRelation` | Still supported, simple, row-based, `FileFormat` for file sources; limited pushdown API |
| **DataSource V2** (Catalog-based, `TableProvider`/`Table`) | Stable since 3.0/3.1 (`org.apache.spark.sql.connector.*`); the target for new connectors (Iceberg, Delta, Cassandra, Kafka source) |
| **Python Data Source API** (`pyspark.sql.datasource`) | Spark 4.0: write batch/streaming sources and sinks in pure Python |

### DSv2 object model (read path)

```
TableProvider / TableCatalog
   └── Table  (name, schema, capabilities: BATCH_READ, BATCH_WRITE, MICRO_BATCH_READ, STREAMING_WRITE, TRUNCATE, ...)
          └── SupportsRead.newScanBuilder(options)  -> ScanBuilder
                  + SupportsPushDownRequiredColumns (column pruning)
                  + SupportsPushDownFilters / SupportsPushDownV2Filters (predicates)
                  + SupportsPushDownLimit / Aggregates / TopN / Offset (3.3-3.5)
                  -> build(): Scan
                       └── toBatch(): Batch
                              ├── planInputPartitions(): Array[InputPartition]     (driver, serializable)
                              └── createReaderFactory(): PartitionReaderFactory    (serializable, sent to executors)
                                       └── createReader(InputPartition): PartitionReader[InternalRow]  (executor)
                                              next(): Boolean / get(): InternalRow / close()
Optional: SupportsReportPartitioning, SupportsReportStatistics, SupportsRuntimeFiltering (DPP), ColumnarBatch readers
```

Write path: `SupportsWrite.newWriteBuilder(info)` -> `WriteBuilder.build()` -> `Write.toBatch(): BatchWrite` -> `createBatchWriterFactory()` -> `DataWriterFactory.createWriter(partitionId, taskId)` -> `DataWriter[InternalRow]` with `write(row)`, `commit(): WriterCommitMessage`, `abort()`; the driver aggregates commit messages and calls `BatchWrite.commit(messages)` or `abort(messages)`. This two-phase protocol (task commit, then job commit) is what sinks use for atomic output: each task writes to a staging location, returns a commit message (file path), and the driver publishes atomically.

### A minimal Scala batch read source with pushdown

```scala
import org.apache.spark.sql.connector.catalog._
import org.apache.spark.sql.connector.read._
import org.apache.spark.sql.sources.{Filter, GreaterThan}
import org.apache.spark.sql.types._
import org.apache.spark.sql.catalyst.InternalRow
import org.apache.spark.sql.util.CaseInsensitiveStringMap
import java.util

class CounterProvider extends TableProvider {                       // referenced by format("...CounterProvider") or META-INF/services
  override def inferSchema(o: CaseInsensitiveStringMap): StructType =
    StructType(Seq(StructField("id", LongType), StructField("square", LongType)))
  override def getTable(schema: StructType, partitioning: Array[org.apache.spark.sql.connector.expressions.Transform],
                        props: util.Map[String, String]): Table = new CounterTable(schema)
}

class CounterTable(schema0: StructType) extends Table with SupportsRead {
  override def name(): String = "counter"
  override def schema(): StructType = schema0
  override def capabilities(): util.Set[TableCapability] = util.EnumSet.of(TableCapability.BATCH_READ)
  override def newScanBuilder(o: CaseInsensitiveStringMap): ScanBuilder = new CounterScanBuilder(schema0, o.getLong("n", 1000L), o.getInt("parts", 4))
}

class CounterScanBuilder(schema: StructType, n: Long, parts: Int)
    extends ScanBuilder with SupportsPushDownFilters with SupportsPushDownRequiredColumns {
  private var lower = 0L
  private var required = schema
  private var pushed: Array[Filter] = Array.empty

  override def pushFilters(filters: Array[Filter]): Array[Filter] = {
    val (mine, others) = filters.partition { case GreaterThan("id", _) => true; case _ => false }
    pushed = mine
    mine.foreach { case GreaterThan(_, v: Long) => lower = math.max(lower, v + 1); case _ => }
    others                         // RETURN the filters Spark must still evaluate (post-scan filters). Returning `mine` too = Spark re-checks (safe)
  }
  override def pushedFilters(): Array[Filter] = pushed
  override def pruneColumns(requiredSchema: StructType): Unit = required = requiredSchema
  override def build(): Scan = new CounterScan(required, n, parts, lower)
}

class CounterScan(schema: StructType, n: Long, parts: Int, lower: Long) extends Scan with Batch {
  override def readSchema(): StructType = schema
  override def toBatch(): Batch = this
  override def planInputPartitions(): Array[InputPartition] = {
    val span = math.max(1L, (n - lower + parts - 1) / parts)
    (0 until parts).map(i => CounterPartition(lower + i * span, math.min(n, lower + (i + 1) * span)): InputPartition).toArray
  }
  override def createReaderFactory(): PartitionReaderFactory = new CounterReaderFactory(schema)
}

case class CounterPartition(start: Long, end: Long) extends InputPartition          // must be Serializable
class CounterReaderFactory(schema: StructType) extends PartitionReaderFactory {
  override def createReader(p: InputPartition): PartitionReader[InternalRow] = {
    val cp = p.asInstanceOf[CounterPartition]
    new PartitionReader[InternalRow] {
      private var cur = cp.start - 1
      override def next(): Boolean = { cur += 1; cur < cp.end }
      override def get(): InternalRow = InternalRow.fromSeq(schema.fieldNames.map {
        case "id" => cur; case "square" => cur * cur })
      override def close(): Unit = ()
    }
  }
}
```

Usage: `spark.read.format("com.example.CounterProvider").option("n", 1000000).load().where("id > 500").select("square")`. `explain()` shows `BatchScan ... PushedFilters: [GreaterThan(id,500)]` and `ReadSchema: struct<square:bigint>`; note that `FilterExec` still appears above the scan for non-pushed filters, and that returning pushed filters from `pushFilters` makes Spark re-apply them (safe for imprecise pushdown such as partition-level pruning).

Rules and gotchas:
- `InputPartition` objects are serialized to executors; `PartitionReaderFactory` is also serialized: no `SparkSession`, JDBC connections, or non-serializable fields. Create connections in `createReader`.
- Row type is `InternalRow` (Catalyst internal): strings must be `UTF8String`, decimals `Decimal`, timestamps microseconds as `Long`, arrays `ArrayData`. A classic bug is returning `java.lang.String` -> `ClassCastException`. (The sample above only uses longs.) Use `UTF8String.fromString`.
- Columnar read: implement `PartitionReaderFactory.supportColumnarReads` and `createColumnarReader` returning `ColumnarBatch` for vectorized scans (and Arrow-backed batches).
- `Scan.description()` appears in `EXPLAIN`; implement it for debuggability. Implement `SupportsReportStatistics` so the optimizer can pick broadcast joins, and `SupportsReportPartitioning` for shuffle elimination.
- Registration: `META-INF/services/org.apache.spark.sql.sources.DataSourceRegister` with `shortName()`, then `spark.read.format("short")`.
- Streaming: `MicroBatchStream` (`latestOffset`, `initialOffset`, `planInputPartitions(start, end)`, `commit(end)`), `ContinuousStream` (experimental), requires capability `MICRO_BATCH_READ`. Streaming write: `StreamingWrite` with `epochId` commit protocol and `STREAMING_WRITE` capability.
- Catalog integration: implement `TableCatalog` (and `SupportsNamespaces`) and set `spark.sql.catalog.myc=com.example.MyCatalog` to expose `myc.db.table` and `CREATE TABLE ... USING`. DML (`DELETE`, `UPDATE`, `MERGE` via `SupportsRowLevelOperations`, 3.5+) is optional.

### Python Data Source API (Spark 4.0)

```python
from pyspark.sql.datasource import DataSource, DataSourceReader, DataSourceWriter, InputPartition, WriterCommitMessage
from pyspark.sql.types import StructType
import requests

class RestPartition(InputPartition):
    def __init__(self, page): self.page = page

class RestReader(DataSourceReader):
    def __init__(self, schema, options):
        self.schema, self.options = schema, options

    def partitions(self):                                   # runs on the driver
        return [RestPartition(p) for p in range(int(self.options.get("pages", "4")))]

    def read(self, partition):                              # runs on executors; yield tuples / Rows / pyarrow RecordBatches
        r = requests.get(self.options["url"], params={"page": partition.page}, timeout=30)
        r.raise_for_status()
        for item in r.json()["items"]:
            yield (item["id"], item["name"])

class RestDataSource(DataSource):
    @classmethod
    def name(cls): return "rest_pages"
    def schema(self): return "id long, name string"         # DDL string or StructType
    def reader(self, schema: StructType): return RestReader(schema, self.options)

spark.dataSource.register(RestDataSource)
df = spark.read.format("rest_pages").option("url", "https://api.example.com/things").option("pages", "8").load()
```

Notes: `DataSourceReader.read` may yield `pyarrow.RecordBatch` for lower conversion cost; Spark 4.0 has no filter pushdown for Python sources (support was added in later releases, so check the docs for your version before relying on it); the writer API (`DataSourceWriter.write(iterator)` returning `WriterCommitMessage`, `commit(messages)`, `abort(messages)`) mirrors DSv2's two-phase protocol; streaming via `DataSourceStreamReader` (`initialOffset`, `latestOffset`, `partitions(start, end)`, `read`, `commit`) and `SimpleDataSourceStreamReader` for sources without partitioned offsets. The class is pickled with cloudpickle: its dependencies must exist on workers. Python sources run in Python workers (pickle/Arrow cost, no JVM-level pushdown): good for REST/SaaS connectors, not for multi-GB file formats.

### Data source pitfalls

- Doing I/O in `planInputPartitions` for millions of files stalls the driver: do listing in parallel or lazily.
- Not honoring `pruneColumns`/required schema leads to schema mismatch at runtime.
- Non-idempotent writers: task retries/speculation call `write` again; writers must be idempotent or use commit protocol (stage to temp, publish in `commit`). Never publish from `DataWriter.commit`, which runs per task attempt.
- `TableCapability.ACCEPT_ANY_SCHEMA`, `TRUNCATE`, `OVERWRITE_BY_FILTER`, `OVERWRITE_DYNAMIC` must be declared or Spark rejects the corresponding mode (`AnalysisException: ... does not support truncate`).

---

## 8. Custom Sinks: ForeachWriter and foreachBatch

### Options for custom streaming output

| Mechanism | Granularity | Semantics | When to use |
|---|---|---|---|
| `foreach(ForeachWriter)` | Per row, per partition per epoch | At-least-once by default; exactly-once if you dedupe on `(partitionId, epochId)` | Row-wise writes to key-value stores, REST |
| `foreachBatch((df, batchId) => ...)` | Per micro-batch DataFrame | At-least-once; idempotent by `batchId` | Reuse batch writers (JDBC, MERGE), multiple sinks, any DataFrame API |
| DSv2 `StreamingWrite` | Per epoch/partition with commit protocol | Exactly-once if sink commit is atomic and idempotent per epoch | Reusable connectors |
| Built-in: Delta, Kafka, file, console, memory | | Delta: exactly-once via txn `(appId, version)`; Kafka: at-least-once; file: exactly-once through the manifest | |

### ForeachWriter contract

```scala
abstract class ForeachWriter[T] extends Serializable {
  def open(partitionId: Long, epochId: Long): Boolean   // return false to SKIP this partition/epoch (use for dedup)
  def process(value: T): Unit                           // per row
  def close(errorOrNull: Throwable): Unit               // always called if open() returned (even on error); null on success
}
```

Lifecycle per (partition, epoch): a **new copy of the writer object is serialized and sent to the executor for each partition and each epoch/trigger**; `open` -> N x `process` -> `close`. The object must be serializable and must create connections in `open`, not in the constructor (which runs on the driver). The `(partitionId, epochId)` tuple uniquely and deterministically identifies the data chunk **only if the source is replayable and the plan deterministic**, which allows idempotent writes: `INSERT ... ON CONFLICT (partition_id, epoch_id) DO NOTHING` or `open` returns `false` if that pair is already committed.

```python
class RedisWriter:
    """PySpark: any object with open/process/close; a plain function f(row) also works."""
    def open(self, partition_id, epoch_id):
        import redis                                       # import on executor
        self.r = redis.Redis(host="redis.internal", port=6379, socket_timeout=5)
        self.pipe = self.r.pipeline(transaction=False)
        self.token = f"done:{partition_id}:{epoch_id}"
        if self.r.exists(self.token):                      # already written in a previous attempt
            return False
        return True

    def process(self, row):
        self.pipe.set(f"user:{row.user_id}", row.score)

    def close(self, error):
        if error is None:
            self.pipe.set(self.token, 1, ex=86400)
            self.pipe.execute()
        # on error: do nothing; Spark will retry the task (open will be called again)

(stream.writeStream
   .foreach(RedisWriter())
   .option("checkpointLocation", "/chk/redis")
   .outputMode("update")
   .start())
```

Caveat in the example: the token is set in the same pipeline as the data and `transaction=False` is not atomic, so a crash between commands leaves partial data without the token (re-run overwrites with same values: idempotent here because `SET` is naturally idempotent). Use `MULTI/EXEC` (`transaction=True`) where atomicity matters.

Limitations: `foreach` writes are per row (no batching beyond what you implement in the writer); all output modes are supported; the continuous trigger supports `foreach` but not `foreachBatch`. The Python `foreach` accepts either a function `f(row)` or an object with `process` (and optional `open`, `close`). With Spark Connect (and therefore Databricks standard access mode and serverless), `foreach` and `foreachBatch` are supported from Spark 3.5: the function is serialized from the client and executed on the server, so everything it imports must be available there.

### foreachBatch for idempotent custom sinks

```python
def upsert_batch(batch_df, batch_id):
    # Idempotency: record batch_id in the target txn so replays are no-ops
    (batch_df.write.format("delta").mode("append")
        .option("txnAppId", "orders_stream_v1")           # Delta idempotent writes: (txnAppId, txnVersion) pair
        .option("txnVersion", batch_id)
        .save("/lake/orders"))
    # A 2nd sink (e.g. JDBC append) is NOT idempotent by itself: dedupe on (batch_id, key) in the target

query = (stream.writeStream.foreachBatch(upsert_batch)
         .option("checkpointLocation", "/chk/orders").start())
```

Exactly-once recipe: the micro-batch is **replayed with the same `batch_id` and the same data** after a failure between sink commit and checkpoint commit (offset log written before the batch, commit log written after). Therefore the sink needs `batch_id`-based dedup (Delta `txnAppId/txnVersion`, or a control table updated in the same transaction as the data). If the batch is rerun but the plan is non-deterministic (random, current_timestamp in the batch computation), replays can differ; persist the batch DataFrame (`batch_df.persist()`) when writing to multiple sinks to avoid recomputation and divergence, and unpersist at the end.

### Writing a reusable streaming sink (DSv2)

Implement `Table with SupportsWrite` declaring `TableCapability.STREAMING_WRITE`; `WriteBuilder.build()` returns a `Write` whose `toStreaming(): StreamingWrite` supplies:
- `createStreamingWriterFactory(info)` -> `StreamingDataWriterFactory.createWriter(partitionId, taskId, epochId)` -> `DataWriter`
- `commit(epochId, messages)` and `abort(epochId, messages)` on the driver.

Exactly-once is achieved by making `commit(epochId, ...)` idempotent: store the last committed epochId transactionally with the data. The legacy V1 `Sink.addBatch(batchId, data)` interface (`StreamSinkProvider`) is the older route: Spark calls `addBatch` with an increasing `batchId`; sinks must skip batchIds `<= latestCommitted`. It is internal-ish and discouraged for new code; wrap in `foreachBatch` or build DSv2.

### Sink pitfalls

- Creating a client in the `ForeachWriter` constructor or as a class field: it is serialized (fail) or duplicated per task attempt.
- Sharing one connection across epochs via a static singleton: needs thread-safety and a lifecycle (use a connection pool per executor JVM, initialised lazily; PySpark workers are separate processes, so a "singleton" is per worker process).
- Long `process` latency back-pressures the micro-batch: monitor `triggerExecution` and `addBatch` durations.
- Treating `epochId` as stable across **checkpoint deletion**: a new checkpoint restarts epoch numbering at 0, so dedup tokens collide with old data. Include a checkpoint/run id in the key.
- `foreachBatch` + `trigger(availableNow=True)` with `batch_df.count()` per batch adds a full extra job on non-persisted data.

---

## 9. Spark Extensions

### SparkSessionExtensions

`SparkSessionExtensions` is the officially supported hook into Catalyst, the parser, and the planner without forking Spark. You provide a function `SparkSessionExtensions => Unit` that registers **injectors**:

| Injector | Purpose | Phase |
|---|---|---|
| `injectParser(builder)` | Wrap/replace the SQL parser (new syntax, e.g. Delta, Iceberg DDL) | Parsing |
| `injectResolutionRule` | Analyzer rule run in the resolution batch (resolve custom plan nodes/functions) | Analysis |
| `injectPostHocResolutionRule` | After resolution (e.g. Hive conversions, ensure invariants) | Analysis |
| `injectCheckRule` | Analysis checks (throw `AnalysisException` on invalid plans) | Analysis |
| `injectFunction(FunctionIdentifier, ExpressionInfo, builder)` | Register built-in-like SQL function | Analysis |
| `injectTableFunction` | Table-valued function (3.4+) | Analysis |
| `injectOptimizerRule` | Logical optimizer rule (appended to the **operator optimization** batch) | Optimization |
| `injectPlannerStrategy` | `SparkStrategy` converting logical to physical plans | Planning |
| `injectColumnar(builder)` | `ColumnarRule` with `preColumnarTransitions` / `postColumnarTransitions` to swap row-based physical operators for columnar/native ones (this is how RAPIDS, Gluten, and Photon-like engines hook in) | Physical prep |
| `injectQueryStagePrepRule`, `injectQueryStageOptimizerRule` | AQE per-stage rules (3.2+) | Runtime re-optimization |

Pipeline context:

```
SQL text --Parser--> unresolved LogicalPlan --Analyzer(resolution rules, checks)--> analyzed plan
   --Optimizer(batches; your injectOptimizerRule)--> optimized plan --Planner(strategies; injectPlannerStrategy)-->
   SparkPlan --preparations(EnsureRequirements, CollapseCodegenStages, your ColumnarRule)--> executed plan
   (AQE wraps stages and re-runs query stage rules at runtime)
```

Activate extensions by **config** (preferred; works for SQL, PySpark, Thrift server) or programmatically:

```bash
--conf spark.sql.extensions=com.example.MyExtensions,io.delta.sql.DeltaSparkSessionExtension
```

```scala
val spark = SparkSession.builder().withExtensions(ext => ext.injectOptimizerRule(MyRule)).getOrCreate()
```

`spark.sql.extensions` accepts a comma-separated list of classes implementing `SparkSessionExtensions => Unit` (`Function1`) with a no-arg constructor. Delta (`io.delta.sql.DeltaSparkSessionExtension`), Iceberg (`IcebergSparkSessionExtensions`) and Hudi use this mechanism; Spark RAPIDS is enabled through `spark.plugins` and injects its rules from the plugin, and OpenLineage hooks in as a listener (`spark.extraListeners`), not as an extension. Note: PySpark with an extension jar needs it on the classpath (`--jars`/`spark.jars`) *before* the session is created because extensions load at `SparkSession` build time (changing `spark.sql.extensions` on a running session has no effect).

### Example: a custom optimizer rule

Rule: rewrite `col = 1 OR col = 2 OR col = 3` into `col IN (1, 2, 3)`-like shapes is already done by Catalyst (`OptimizeIn`/`SimplifyConditionals`), so a more illustrative custom example is enforcing a governance policy: reject full scans on a huge table without a partition filter.

```scala
import org.apache.spark.sql.{SparkSession, SparkSessionExtensions}
import org.apache.spark.sql.catalyst.plans.logical.{Filter, LogicalPlan}
import org.apache.spark.sql.catalyst.rules.Rule
import org.apache.spark.sql.execution.datasources.LogicalRelation
import org.apache.spark.sql.AnalysisException

case class RequirePartitionFilter(spark: SparkSession) extends Rule[LogicalPlan] {
  private val guarded = Set("events")

  override def apply(plan: LogicalPlan): LogicalPlan = {
    plan.foreach {
      case rel: LogicalRelation if rel.catalogTable.exists(t => guarded(t.identifier.table)) =>
        val parts = rel.catalogTable.get.partitionColumnNames.toSet
        val filtered = plan.collect { case f: Filter => f.condition.references.map(_.name) }.flatten.toSet
        if ((parts intersect filtered).isEmpty)
          throw new AnalysisException(s"Table ${rel.catalogTable.get.identifier} requires a filter on one of: ${parts.mkString(", ")}")
      case _ =>
    }
    plan                                     // validation rule: returns plan unchanged
  }
}

class GovernanceExtensions extends (SparkSessionExtensions => Unit) {
  override def apply(ext: SparkSessionExtensions): Unit = {
    ext.injectOptimizerRule(session => RequirePartitionFilter(session))
  }
}
```

(Throwing from an optimizer rule is a blunt tool: `injectCheckRule` (`SparkSession => LogicalPlan => Unit`) is the idiomatic place for validation. Also `AnalysisException`'s constructor is `protected[sql]` in newer Spark versions; use `new AnalysisException(...)` only with the version-appropriate overload or throw `IllegalArgumentException`/`SparkException`. Treat this as a structural sketch.)

A transforming rule uses `plan.transformUp/transformDown/transformAllExpressions` with pattern matching; always make rules **idempotent** (the optimizer runs batches to fixed point, up to `spark.sql.optimizer.maxIterations`, default 100), and prefer `plan.transformUpWithPruning` with `TreePattern` bits (3.2+) to skip subtrees quickly. Rules should preserve output attributes (`ExprId`s) or the plan breaks upward references.

```scala
import org.apache.spark.sql.catalyst.expressions._
object FoldTrivialUdf extends Rule[LogicalPlan] {
  override def apply(plan: LogicalPlan): LogicalPlan = plan.transformAllExpressions {
    case Add(l, Literal(0, _), _) => l          // x + 0 => x (illustrative; ANSI/eval-mode details ignored)
  }
}
```

### Custom functions and parser

```scala
import org.apache.spark.sql.catalyst.FunctionIdentifier
import org.apache.spark.sql.catalyst.expressions.{ExpressionInfo, Expression}

ext.injectFunction((
  new FunctionIdentifier("my_mask"),
  new ExpressionInfo(classOf[MyMask].getName, "my_mask"),
  (children: Seq[Expression]) => MyMask(children.head)))
```

A custom `Expression` can implement `doGenCode` for whole-stage codegen or only `eval` for interpreted fallback (`CodegenFallback`). For ordinary needs, UDFs are simpler; native expressions benefit from codegen, constant folding and optimizer awareness (`nullable`, `foldable`, `deterministic`, `dataType`).

Parser extension: `injectParser((session, delegate) => new MyParser(delegate))` where `MyParser` extends `ParserInterface`, tries custom syntax first and delegates otherwise (Delta's `DeltaSqlParser` parses `OPTIMIZE`, `VACUUM`, `RESTORE`, `GENERATE` and falls back).

### Custom physical strategy

```scala
import org.apache.spark.sql.Strategy
import org.apache.spark.sql.execution.SparkPlan

object MyStrategy extends Strategy {
  def apply(plan: LogicalPlan): Seq[SparkPlan] = plan match {
    case MyLogicalNode(child) => MyExec(planLater(child)) :: Nil     // planLater delegates the subtree
    case _ => Nil                                                    // Nil = "not mine", planner tries next strategy
  }
}
ext.injectPlannerStrategy(_ => MyStrategy)
```

### Columnar rule (native engine integration)

```scala
import org.apache.spark.sql.execution.{ColumnarRule, SparkPlan}
class NativeRule extends ColumnarRule {
  override def preColumnarTransitions: Rule[SparkPlan] = { case p => replaceWithNative(p) }   // swap FilterExec/ProjectExec/... for native ones
  override def postColumnarTransitions: Rule[SparkPlan] = identity                            // transitions (ColumnarToRow / RowToColumnar) inserted between
}
ext.injectColumnar(_ => new NativeRule)
```

This is the hook used by the NVIDIA RAPIDS Accelerator and Apache Gluten (Velox) to replace operators with columnar/native implementations.

### Other extension points (not `SparkSessionExtensions`)

| Mechanism | Config | Purpose |
|---|---|---|
| `SparkListener` | `spark.extraListeners` | React to job/stage/task/app events (metrics, lineage) |
| `QueryExecutionListener` | `spark.sql.queryExecutionListeners` or `spark.listenerManager.register` | Per-query success/failure with `QueryExecution` (lineage, auditing) |
| `StreamingQueryListener` | `spark.streams.addListener` | Streaming progress |
| `ExecutorPlugin` / `SparkPlugin` (3.0+) | `spark.plugins` | Driver and executor plugin lifecycle (init, shutdown, custom metrics, plugin RPC); Spark RAPIDS and Spark 4.0's executor profiler are delivered this way |
| `ExternalCatalog` | `spark.sql.catalogImplementation` / V2 `CatalogPlugin` via `spark.sql.catalog.<name>` | Custom catalogs |
| `ShuffleManager`/`ShuffleDataIO` | `spark.shuffle.manager`, `spark.shuffle.sort.io.plugin.class` | Remote/disaggregated shuffle (e.g. Celeborn, Uniffle, Cosco) |
| `JdbcDialect` | `JdbcDialects.registerDialect` | Type mapping for JDBC sources |
| `Serializer`, `CompressionCodec` | `spark.serializer`, `spark.io.compression.codec` | Wire/disk formats |
| `HiveUDF`, `UserDefinedAggregateFunction`/`Aggregator` | | Typed aggregates via `Aggregator` + `functions.udaf` |

`SparkPlugin` skeleton:

```scala
import org.apache.spark.api.plugin._
class MyPlugin extends SparkPlugin {
  override def driverPlugin(): DriverPlugin = new DriverPlugin { /* init(sc, ctx): java.util.Map[String,String] */ }
  override def executorPlugin(): ExecutorPlugin = new ExecutorPlugin {
    override def init(ctx: PluginContext, extraConf: java.util.Map[String, String]): Unit = { /* register metrics via ctx.metricRegistry() */ }
  }
}
```
`--conf spark.plugins=com.example.MyPlugin`. Plugin-registered metrics flow to the Dropwizard sinks from Module 13 (`plugin.<name>.*`).

### Introspecting Catalyst from PySpark

```python
df = spark.range(10).where("id > 3").selectExpr("id + 0 AS x")
print(df._jdf.queryExecution().optimizedPlan().toString())        # internal API: fine for debugging
df.explain("extended")           # parsed, analyzed, optimized, physical
df.explain("cost")               # with stats
df.explain("codegen")
df.explain("formatted")          # numbered operators + details
spark.sql("SET spark.sql.planChangeLog.level=WARN")               # log which optimizer rules fired and the plan diff
spark.conf.set("spark.sql.optimizer.excludedRules", "org.apache.spark.sql.catalyst.optimizer.ConstantFolding")  # disable a rule
```

`spark.sql.planChangeLog.level` (default `trace`) and `spark.sql.planChangeLog.rules` (filter by rule names) are the best tools for debugging a custom or built-in rule.

### Extension pitfalls

- Extensions are loaded per `SparkSession`/classloader: on Databricks you need the jar as a cluster library (init script or UC volume jar on dedicated clusters); **standard access mode, serverless, and Spark Connect do not allow arbitrary extensions** or custom JVM code.
- Catalyst internals are `@DeveloperApi`/`private[sql]`-ish and change between minor releases (3.3 -> 3.4 -> 3.5 -> 4.0: e.g. `Rule` tree-pattern pruning APIs, `AnalysisException` constructors, `LogicalRelation` changes). Pin and test per version.
- Non-idempotent rules cause oscillation to `maxIterations` (a warning "Max iterations reached for batch").
- Rules that change `ExprId`s or nullability break plan integrity checks (`spark.sql.planChangeValidation`, default false, enable in tests).

---

## 10. JVM Profiling Spark Applications

### Why profile

Spark UI tells you **which stage/operator** is slow; it does not tell you **why** inside the JVM or Python process (serialization, hash map resizing, regex, GC, codegen'd loops, lock contention, native shuffle code). Profilers fill that gap.

### Tool chooser

| Tool | Overhead | Shows | Notes |
|---|---|---|---|
| **async-profiler** | Low (about 1-3% at 100Hz-ish defaults) | CPU, wall-clock, allocation, lock contention; native + Java frames (JIT frames resolved, no safepoint bias) | Linux/macOS; uses `perf_events` + `AsyncGetCallTrace`; outputs flame graph HTML, JFR, collapsed stacks |
| **JFR (Java Flight Recorder)** | Low | CPU samples, allocations, GC, locks, I/O; `jfr` / JDK Mission Control | Built into JDK 11+ (and 8u262+): `-XX:+FlightRecorder` / `-XX:StartFlightRecording` |
| `jstack` / Spark UI thread dump | None | Snapshot of thread stacks | Poor man's profiler: take 5-10 dumps, count frequent frames |
| `jcmd GC.heap_info`, `jmap -histo`, heap dump + MAT | Heap dump pauses | Memory retention | For leaks and OOM |
| **Spark executor profiler plugin** (Spark 4.0, optional `jvm-profiler` module: `spark.plugins=org.apache.spark.executor.profiler.ExecutorProfilerPlugin`, `spark.executor.profiling.enabled=true`) | Low | async-profiler-driven JFR output per executor | Output written to `spark.executor.profiling.dfsDir`; the module must be on the classpath |
| py-spy / Python `cProfile` / Spark's Python profilers (`spark.python.profile`, `spark.python.profile.memory`) | Low (py-spy), high (cProfile) | Python worker CPU | For UDF-heavy jobs; Spark 4.0 adds UDF profilers (`spark.sql.pyspark.udf.profiler=perf|memory`) |
| `perf` / eBPF (bcc `profile`) | Low | System-wide CPU including kernel | Needs privileges |
| Spark UI "SQL" metrics and `EXPLAIN FORMATTED` | None | Operator-level | First step |

### Attaching async-profiler to executors

```bash
# Option A: agent at JVM start (works on YARN/K8s via extraJavaOptions; ship the .so with --files or bake into the image)
spark-submit \
  --files /opt/async-profiler/lib/libasyncProfiler.so \
  --conf "spark.executor.extraJavaOptions=-agentpath:./libasyncProfiler.so=start,event=cpu,interval=10ms,jfr,file=/tmp/prof-%p.jfr" \
  app.py
# %p expands to pid. Collect /tmp/prof-*.jfr from the nodes; convert/render:
#   java -cp async-profiler/lib/converter.jar jfr2flame prof-1234.jfr flame.html
# Option B: attach to a running executor JVM on the node
./profiler.sh -d 60 -e cpu -f /tmp/exec.html <executor-pid>        # 60 s CPU flame graph
./profiler.sh -d 60 -e wall -t -f /tmp/wall.html <pid>              # wall-clock, per thread: finds blocking (I/O, locks, shuffle fetch)
./profiler.sh -d 60 -e alloc -f /tmp/alloc.html <pid>               # allocation flame graph (find object churn / GC pressure)
./profiler.sh -d 30 -e lock -f /tmp/lock.html <pid>                 # monitor contention
```

Find executor pid: `jps -lm | grep CoarseGrainedExecutorBackend` (on K8s: `kubectl exec <pod> -- jps`; need `SYS_PTRACE` capability or `kernel.perf_event_paranoid=1`/`-1`, `kernel.kptr_restrict=0`; containers usually require `securityContext.capabilities.add: ["SYS_ADMIN"]` or running with `--fork`/`perf_events` workarounds; if perf_events are unavailable, use `-e itimer`). Use `-XX:+UnlockDiagnosticVMOptions -XX:+DebugNonSafepoints` for accurate line attribution of inlined JIT code.

JFR alternative with no extra binaries:

```bash
--conf "spark.executor.extraJavaOptions=-XX:StartFlightRecording=duration=300s,filename=/tmp/exec-%p.jfr,settings=profile"
jfr print --events jdk.ExecutionSample exec.jfr | head      # or open in JDK Mission Control
jfr summary exec.jfr
```

### Reading flame graphs

```
 width  = proportion of samples containing this frame (time-on-CPU for cpu mode, any state for wall mode)
 y-axis = stack depth (bottom = root/thread entry, top = leaf function actually running)
 look for: wide plateaus at the TOP (hot leaf functions), not just wide bases

 Typical Spark findings:
 - Wide "GeneratedIterator.processNext / agg_doAggregate" with children in `UnsafeFixedWidthAggregationMap`/`BytesToBytesMap.lookup`: hash aggregation is the hotspot (try more partitions, partial aggregation tuning, fewer group keys)
 - `org.apache.spark.sql.catalyst.expressions.GeneratedClass...` containing `regexp`/`Pattern.matcher`/`UTF8String.toString`: regex or string-conversions in expressions
 - `scala.collection...`, `Tuple2`, `boxed Integer` frames: RDD/UDF object churn; switch to DataFrame built-ins
 - `ObjectInputStream.readObject` / `JavaSerializer`: Java serialization of closures or shuffled objects (use Kryo/DataFrames)
 - `java.util.zip.Inflater`/`Deflater`, `ZstdDecompressStream`, `snappy`: codec cost (compression level, `spark.io.compression.codec`)
 - `sun.nio.ch.EPoll`/`FileChannelImpl.read` (wall mode): waiting on I/O or shuffle fetch
 - `G1ParScanThreadState`/`GC task thread` samples: GC consuming CPU (check alloc profile)
 - `org.apache.hadoop.fs.s3a.*` with `com.amazonaws.*` signing/HTTP: S3 listing/reads dominate (small files)
 - `PythonRunner`/`ArrowEvalPythonExec` with Python process idle in wall-mode: JVM waiting on Python workers (profile Python side with py-spy)
```

Differential flame graphs (`jfrconv --diff`/Brendan Gregg's `difffolded.pl`) compare before/after a change; use the same input and warm JIT (discard the first minutes).

### Python-side profiling

```bash
# On the worker node, find python worker pids (children of the executor JVM)
py-spy top --pid <worker-pid>
py-spy record -o worker.svg -d 60 --pid <worker-pid> --subprocesses
```

```python
spark.conf.set("spark.sql.pyspark.udf.profiler", "perf")      # Spark 4.0: profile Python UDFs (cProfile based)
df.select(my_udf("x")).collect()
spark.profile.show(type="perf")                               # per-UDF cProfile results (Spark 4.0 API)
```

For Spark 3.x: start the application with `spark.python.profile=true`, run the job, then `sc.show_profiles()` (covers Python functions in RDD code and, in later 3.x releases, Python UDFs).

### A profiling methodology

1. Spark UI first: which stage; skew vs uniform slowness; GC time; spill; scheduler delay.
2. Choose mode: CPU-bound (CPU% high) -> `cpu`; mostly waiting (low CPU) -> `wall`; GC heavy -> `alloc` (+GC logs).
3. Profile **one representative executor** for a steady-state window inside the slow stage (stage timeline helps), not startup.
4. Form a hypothesis from the widest top frames; change one thing; re-measure with the same dataset.
5. Confirm with a metric (task time p95, throughput) rather than only a prettier flame graph.

### Profiling: Databricks specifics

- Databricks classic compute: use the Spark UI (thread dumps via Executors tab "Thread Dump", heap histogram), the Query Profile, and an init script that installs async-profiler to `/databricks/...` plus `spark.executor.extraJavaOptions`; unprivileged containers often lack `perf_events`, so use `-e itimer` or `-e wall`. Databricks recommends/offers built-in tools (e.g. "Compute metrics", "Spark UI thread dumps") first; serverless offers none of this; use Query Profile.
- Photon queries show native operators in Query Profile; JVM profilers will show Photon as a native library (`libphoton`) with no Java-level detail: profile with Photon's own operator metrics instead.

### Profiling pitfalls

- Safepoint bias with `jstack`-style and older profilers: hot loops without safepoints appear missing. async-profiler avoids it.
- Profiling the driver when the executors are the problem (and vice versa).
- Enabling `alloc` profiling in production continuously (non-trivial overhead on allocation-heavy jobs).
- Interpreting wall-clock flame graphs of idle thread pools (netty event loops, heartbeat threads) as problems: filter threads (`-t`, grep `Executor task launch worker`).

---

## 11. Native Execution: Arrow and Photon

### Why the JVM row engine hits a ceiling

Spark SQL's whole-stage codegen (Tungsten) produces tight Java loops over `UnsafeRow`s, but remaining limits are: per-row processing and virtual calls at operator boundaries, JIT warmup and 64KB method limit (`spark.sql.codegen.hugeMethodLimit`), JVM object/GC overhead, limited SIMD use, and Java memory model overhead. Modern engines (Velox, DuckDB, ClickHouse, Photon) use **vectorized, columnar, native (C++)** execution: process batches of ~1-4K values per operator call, tight loops over primitive arrays, SIMD, prefetching, and explicit memory control.

### Apache Arrow in Spark

Arrow is a columnar in-memory format (language independent, zero-copy by design). Spark uses it at **boundaries**:

| Use | Config / API | Effect |
|---|---|---|
| JVM <-> Python for UDFs | `pandas_udf`, `mapInPandas`, `mapInArrow`, `applyInPandas` | Batches of Arrow `RecordBatch` instead of pickled rows: 10-100x faster than row-wise Python UDFs |
| `toPandas()` / `createDataFrame(pandas_df)` | `spark.sql.execution.arrow.pyspark.enabled` (default `false` in open-source Spark; Databricks enables it by default) | Arrow-based collection; `spark.sql.execution.arrow.pyspark.fallback.enabled` (true), `spark.sql.execution.arrow.maxRecordsPerBatch` (10000) |
| Arrow-optimized Python UDFs | `spark.sql.execution.pythonUDF.arrow.enabled` (3.5+, default false) or per UDF with `@udf(..., useArrow=True)` | Row-at-a-time UDF API with Arrow transport |
| `DataFrame.toArrow()` / `createDataFrame(pyarrow.Table)` | Spark 4.0 | Direct Arrow tables |
| Spark Connect results | Arrow IPC streams over gRPC | Client receives Arrow batches |
| Columnar reads | Parquet vectorized reader (`spark.sql.parquet.enableVectorizedReader`, true) -> `ColumnarBatch` (`OnHeapColumnVector`/`OffHeapColumnVector` or Arrow-backed `ArrowColumnVector`) | Operators with `supportsColumnar` consume batches |

```python
import pandas as pd
from pyspark.sql.functions import pandas_udf

spark.conf.set("spark.sql.execution.arrow.maxRecordsPerBatch", "20000")

@pandas_udf("double")
def zscore(s: pd.Series) -> pd.Series:           # vectorized: whole batch at once, numpy speed
    return (s - s.mean()) / s.std()               # NB: mean/std are per Arrow batch, not per group or dataset

def apply_model(batches):                         # mapInArrow: iterator of pyarrow.RecordBatch
    import pyarrow as pa, pyarrow.compute as pc
    for b in batches:
        yield pa.RecordBatch.from_arrays([pc.multiply(b.column("x"), 2.0)], names=["x2"])

df.mapInArrow(apply_model, schema="x2 double")
```

Arrow cost model: JVM `ColumnarBatch`/`UnsafeRow` -> Arrow conversion (copy; row-to-columnar if the source was row-based) -> socket/pipe to Python -> `pyarrow` (zero-copy to pandas for numerics without nulls only). Therefore the biggest wins: keep columns narrow (`select` before the UDF), avoid strings/objects that force copies, and size batches to fit cache but amortize overhead.

### Columnar plan nodes and transitions

```
 Scan (FileSourceScanExec supportsColumnar=true) -> ColumnarToRow -> Project (row) -> Filter (row)
 vs with a columnar-capable engine:
 ColumnarScan -> ColumnarProject -> ColumnarFilter -> ColumnarHashAggregate -> ColumnarToRow(final) -> ...
```

`ColumnarToRowExec` / `RowToColumnarExec` transitions are inserted by `ApplyColumnarRulesAndInsertTransitions`; each transition is a copy and a fallback marker: minimize the number of transitions (fallback operators) in a plan. `EXPLAIN` shows them, and engine-specific fallback reports (Photon "not supported" reasons in Query Profile; RAPIDS `spark.rapids.sql.explain=NOT_ON_GPU`; Gluten fallback logs) list why operators did not convert.

### Open-source native accelerators

| Project | Approach |
|---|---|
| **Apache Gluten** (incubating) with **Velox** | Substrait plan from Spark physical plan -> native Velox execution via `injectColumnar`; native columnar shuffle |
| **NVIDIA Spark RAPIDS** | GPU columnar operators (cuDF) via SQL plugin (`spark.plugins=com.nvidia.spark.SQLPlugin`) |
| **Apache DataFusion Comet** | Rust/DataFusion-based native Spark accelerator (Arrow-native) |
| **Blaze**, **Auron** | Rust/DataFusion-based accelerators |
| Photon (Databricks, closed source) | See below |

All of these share the pattern: **keep Spark's driver, planner (Catalyst), scheduler, and shuffle protocol; replace the executor-side operator implementations**, with fallback to JVM operators for unsupported cases.

### Photon internals (what is publicly documented)

Photon is Databricks' vectorized query engine written in C++ (published in "Photon: A Fast Query Engine for Lakehouse Systems", SIGMOD 2022). Key design points from the paper:

- **Integrated into Spark, not a replacement**: Catalyst still parses/optimizes; after physical planning, a Photon rule converts supported **subtrees** of the plan into Photon operators, a JNI bridge calls native code per task, and **unsupported operators fall back** to Spark's JVM execution with conversions at the boundary (the "pipeline" runs Photon from the leaf scan upward until the first unsupported operator).
- **Vectorized, columnar, batch-at-a-time** execution over column batches with **position lists** (selection vectors) to represent filtered rows and avoid compaction, specialized kernels for types/nullability (hand-templated C++ with runtime specialization on "no nulls", "ASCII-only" for strings, etc.) and SIMD where profitable.
- **Interpreted vectorized design rather than JIT codegen** (unlike Spark's whole-stage codegen): operator functions are precompiled kernels selected at runtime; the paper argues this gives better observability/debuggability, faster development, no compile latency, and comparable or better speed for many operators; codegen (Tungsten) vs vectorization trade-offs are discussed in the literature (Sompolski et al., "Vectorization vs. Compilation in Query Execution", DaMoN 2011).
- **Memory management**: native memory is **off-heap**, accounted with Spark's `TaskMemoryManager`, so Photon participates in spilling and per-task fairness; this is why Photon clusters shift memory from the JVM heap to off-heap. Operators spill when memory is denied.
- **Shuffle and exchange**: Photon writes shuffle data in a Photon-native format and reads it vectorized, avoiding row conversions when both sides are Photon; shuffle files still use Spark's shuffle service/protocols.
- **Scans and Delta**: native Parquet reader with vectorized decoding, predicate evaluation on encoded data where possible, and integration with Delta features (deletion vectors, data skipping). I/O optimizations (adaptive prefetching/caching) are described as part of the Databricks runtime and disk cache ("Delta cache"/IO cache).
- **Where Photon helps**: scan/filter/project/aggregate/join/sort-heavy SQL and DataFrame workloads, Delta MERGE/UPDATE (`MERGE` benefits), writes of Parquet/Delta files, wide tables, string/date functions. Speedups vary widely by workload, from negligible to several times faster, so benchmark your own pipelines.
- **Where it does not**: Python/Scala UDFs, RDD code, `foreachBatch` custom logic, unsupported expressions (fallback), tiny data (startup overhead), and I/O-bound jobs dominated by cloud storage latency.
- **Billing**: Photon-enabled compute consumes DBUs at a higher rate (multiplier by SKU) than non-Photon; it pays off if it shortens runtime enough. SQL warehouses always use Photon; jobs clusters opt in via `runtime_engine: PHOTON`.

Detecting Photon use:

```sql
EXPLAIN FORMATTED SELECT region, sum(amount) FROM sales GROUP BY region;
-- Photon plans show operators like PhotonGroupingAgg, PhotonShuffleExchangeSink/Source, PhotonScan parquet, PhotonResultStage
```

In Query Profile, the "Photon" share of task time and a list of non-Photon operators (and reasons) appear; Spark UI SQL tab labels nodes `Photon*`. Fallbacks commonly arise from: Python/Scala UDFs, `from_json` on complex schemas in some versions, certain window frames, `TRANSFORM`/higher-order functions on some types, some date/format patterns, and sources other than Parquet/Delta. The supported-operator list grows with each runtime, so check the Photon limitations page for your runtime version.

### Practical guidance

```python
# Make a Python UDF pipeline cheaper before reaching for native engines
df = (spark.read.table("events")
        .select("id", "payload")                 # project early: fewer bytes through Arrow
        .where("dt = '2025-01-01'"))             # filter early: pushdown to scan

@pandas_udf("long")
def parse_len(s: pd.Series) -> pd.Series:
    return s.str.len().astype("int64")

out = df.withColumn("n", parse_len("payload"))   # Arrow batches; still a JVM -> Python boundary and a Photon fallback
# Better, when possible: express as built-in:  F.length("payload")   (Photon- and codegen-eligible)
```

Rule of thumb for engine choice: if most of the runtime is spent in operators the engine accelerates natively (scans, filters, joins, aggregations, writes) and you are not UDF-bound or I/O-latency-bound, Photon/native engines pay off; otherwise optimize data layout (clustering, file sizes), skew, and UDFs first. Compare cost (DBUs x time), not just wall-clock time.

### Native execution pitfalls

- Assuming `spark.sql.execution.arrow.pyspark.enabled` is on everywhere: it is off by default in open-source Spark; `toPandas()` of a huge DataFrame OOMs the driver either way.
- Arrow batch size too large: Python worker memory spikes (`OOMKilled` with healthy heap).
- Pandas UDF statistics (mean/std) computed per batch rather than per group give wrong results; use `groupBy().applyInPandas` or window aggregates.
- Mixed Photon/non-Photon plans with many transitions can be slower than pure JVM; check the Query Profile.
- Enabling off-heap sizing manually on Photon clusters fights the runtime's own sizing.

---

## Worked examples

### Example 1: Fixing an executor OOM kill

Setting: PySpark job, 10 g executors (`spark.executor.memory=10g`), 5 cores, default overhead, Pandas UDF scoring; 15% of executors OOMKilled on Kubernetes (exit 137) while heap GC looks fine.

Compute the budget:

```
heap 10240 MB, overhead = max(384, 1024) = 1024 MB (JVM default factor 0.10; for PySpark on K8s the factor is 0.40 => 4096 MB)
pod limit = 10240 + overhead
Python workers: 5 concurrent x (model 600 MB + Arrow batch 10000 rows x 200 cols x 8B = 16 MB x several copies ~ 100 MB) ~ 3.5 GB RSS
Netty direct buffers + metaspace + threads ~ 600 MB
=> non-heap demand ~ 4.1 GB vs overhead 1 GB (if factor 0.1 applied) -> kernel OOM kill
```

Fix (config and code):

```python
spark = (SparkSession.builder
    .config("spark.executor.memory", "8g")
    .config("spark.executor.memoryOverhead", "3g")
    .config("spark.executor.pyspark.memory", "3g")          # python workers capped via resource limit => MemoryError instead of container kill
    .config("spark.executor.cores", "4")                    # fewer concurrent python workers and larger per-task execution memory
    .config("spark.sql.execution.arrow.maxRecordsPerBatch", "4000")
    .config("spark.executor.processTreeMetrics.enabled", "true")   # measure Python RSS
    .getOrCreate())

import pandas as pd
from typing import Iterator
from pyspark.sql.functions import pandas_udf

@pandas_udf("double")
def score(batches: Iterator[pd.DataFrame]) -> Iterator[pd.Series]:
    model = load_model_once()              # once per task/python worker, not per batch
    for pdf in batches:
        yield pd.Series(model.predict(pdf))
```

What happens under the hood: with `spark.executor.pyspark.memory` set, PySpark workers call `resource.setrlimit(RLIMIT_AS, ...)` so exceeding it raises `MemoryError` in Python (visible in the Spark UI task failure with a Python stack trace) rather than the kernel killing the container; the pod request becomes `8g + 3g + 3g = 14g`. Reducing cores from 5 to 4 reduces concurrent Python workers and raises per-task JVM execution memory from `(8192-300)*0.6/5 = 947 MB` to `1184 MB` (at 4 cores). Validate with `ProcessTreePythonRSSMemory` peaks from the executor metrics (Module 13) staying below ~80% of the cap.

### Example 2: Priority scheduling with FAIR pools

Requirement: one long-running Spark application serves a nightly rebuild (heavy) and ad-hoc dashboard queries (light); dashboards should keep sub-30s latency during the rebuild.

`fairscheduler.xml`:

```xml
<allocations>
  <pool name="rebuild"><schedulingMode>FAIR</schedulingMode><weight>1</weight><minShare>8</minShare></pool>
  <pool name="interactive"><schedulingMode>FAIR</schedulingMode><weight>4</weight><minShare>16</minShare></pool>
</allocations>
```

```python
spark = (SparkSession.builder
    .config("spark.scheduler.mode", "FAIR")
    .config("spark.scheduler.allocation.file", "/opt/spark/conf/fairscheduler.xml")
    .config("spark.sql.shuffle.partitions", "400")      # smaller tasks: slots turn over quickly
    .config("spark.locality.wait", "0s")                # object-store data: no locality, dont delay launches
    .getOrCreate())

from pyspark import InheritableThread

def rebuild():
    spark.sparkContext.setLocalProperty("spark.scheduler.pool", "rebuild")
    spark.table("raw.events").groupBy("user_id").count().write.mode("overwrite").saveAsTable("agg.user_counts")

def dashboard(q):
    spark.sparkContext.setLocalProperty("spark.scheduler.pool", "interactive")
    return spark.sql(q).collect()

t = InheritableThread(target=rebuild); t.start()
print(dashboard("SELECT count(*) FROM agg.dim_users"))
t.join()
```

Behavior: the scheduler's comparator (`FairSchedulingAlgorithm`) orders pools: those below `minShare` first (by `runningTasks / minShare`), then by `runningTasks / weight`. With 64 total slots, the interactive pool is guaranteed up to 16 slots when it has demand, while the rebuild keeps the rest (and at least 8). Since there is no preemption, a freed slot is given to the interactive pool first, so latency depends on the rebuild's task duration: 400 shuffle partitions and `locality.wait=0` keep tasks short. If the rebuild contains a 10-minute skewed task, FAIR cannot help; then isolate the workloads on separate clusters.

### Example 3: Python data source and idempotent sink

Goal: read paginated REST data in parallel and write a stream to an HTTP API exactly-once-ish.

```python
# reader (Spark 4.0 Python Data Source API)
from pyspark.sql.datasource import DataSource, DataSourceReader, InputPartition
import requests

class PagePart(InputPartition):
    def __init__(self, lo, hi): self.lo, self.hi = lo, hi

class Reader(DataSourceReader):
    def __init__(self, options): self.o = options
    def partitions(self):
        total, size = int(self.o["total_pages"]), int(self.o.get("pages_per_task", "10"))
        return [PagePart(i, min(i + size, total)) for i in range(0, total, size)]
    def read(self, part):
        s = requests.Session()                                   # one session per task
        for page in range(part.lo, part.hi):
            r = s.get(self.o["url"], params={"page": page}, timeout=30)
            r.raise_for_status()
            for it in r.json()["items"]:
                yield (it["id"], it["name"], it["ts"])

class Rest(DataSource):
    @classmethod
    def name(cls): return "rest_paged"
    def schema(self): return "id long, name string, ts timestamp"
    def reader(self, schema): return Reader(self.options)

spark.dataSource.register(Rest)
df = (spark.read.format("rest_paged")
        .option("url", "https://api.example.com/items").option("total_pages", "400").load())

# sink: foreachBatch with deterministic request keys so retried batches are no-ops
def push(batch_df, batch_id):
    batch_df.persist()
    def send(rows):
        import requests
        s = requests.Session()
        for r in rows:
            s.put(f"https://api.example.com/items/{r.id}",
                  json={"name": r.name}, headers={"Idempotency-Key": f"{r.id}:{batch_id}"}, timeout=10)
    batch_df.foreachPartition(send)
    batch_df.unpersist()

q = (stream_df.writeStream.foreachBatch(push)
        .option("checkpointLocation", "/chk/rest_sink").start())
```

Under the hood: `partitions()` runs on the driver creating 40 `InputPartition`s (400 pages / 10), each becoming a task; `read` runs in a Python worker, yielding tuples converted to Arrow batches then to JVM rows (the data source is pickled via cloudpickle, so `requests` must be installed on workers). In `foreachBatch`, Spark may replay the same `batch_id` after a failure, so the idempotency key (stable per record per batch) lets the API dedupe; PUT by id makes the operation naturally idempotent. `persist()` guards against non-deterministic recomputation between the two uses of the DataFrame. For true exactly-once, the downstream API needs transactional dedup keyed on `(id, batch_id)` and the checkpoint must not be deleted (epoch numbering restarts).

---

## Cheat sheet

| Area | Config / API | Default / note |
|---|---|---|
| Memory | `spark.executor.memory` | 1g |
| Memory | `spark.memory.fraction` | 0.6 of (heap - 300MB) |
| Memory | `spark.memory.storageFraction` | 0.5 (eviction-immune part of unified) |
| Memory | `spark.memory.offHeap.enabled` / `.size` | false / 0 |
| Memory | `spark.executor.memoryOverhead` | max(384MB, 10% of executor memory) |
| Memory | `spark.executor.pyspark.memory` | unset |
| Memory | `spark.driver.maxResultSize` | 1g |
| Scheduling | `spark.scheduler.mode` | FIFO |
| Scheduling | `spark.scheduler.allocation.file` | `fairscheduler.xml` |
| Scheduling | pool props | `schedulingMode`=FIFO, `weight`=1, `minShare`=0 |
| Scheduling | `sc.setLocalProperty("spark.scheduler.pool", name)` | thread-local |
| Scheduling | `spark.locality.wait` | 3s |
| Scheduling | `spark.speculation` | false |
| Scheduling | `spark.task.maxFailures` | 4 |
| Barrier | `rdd.barrier().mapPartitions(f)` | gang scheduled; whole-stage retry |
| Barrier | `BarrierTaskContext.barrier()/allGather()` | sync points |
| RDD | `rdd.toDebugString()`, `glom()`, `getNumPartitions()` | lineage and partition inspection |
| RDD | `spark.shuffle.sort.bypassMergeThreshold` | 200 |
| RDD | `spark.shuffle.minNumPartitionsToHighlyCompress` | 2000 |
| Partitioner | `HashPartitioner`, `RangePartitioner`, custom `Partitioner` | implement `equals` |
| Broadcast | `sc.broadcast(v)`, `.value`, `.unpersist()`, `.destroy()` | `spark.broadcast.blockSize` 4m |
| Broadcast | `spark.sql.autoBroadcastJoinThreshold` | 10MB |
| Accumulator | `sc.accumulator`, `sc.longAccumulator(name)` | exactly-once only in actions |
| DSv2 | `TableProvider`, `ScanBuilder`, `Batch`, `PartitionReaderFactory` | `InternalRow`, `UTF8String` |
| DSv2 | write | `WriteBuilder`, `BatchWrite`, `DataWriter` (2-phase commit) |
| Python DS | `pyspark.sql.datasource.DataSource` | Spark 4.0 |
| Streaming sink | `foreach(ForeachWriter)`, `foreachBatch(fn)` | at-least-once; dedup via `(partitionId, epochId)` / `batch_id` |
| Extensions | `spark.sql.extensions` | static; comma-separated classes |
| Extensions | `spark.plugins`, `spark.extraListeners` | plugin / listener hooks |
| Debug | `spark.sql.planChangeLog.level` | trace (set to WARN to print rule changes) |
| Debug | `spark.sql.optimizer.excludedRules` | disable specific rules |
| Profiling | async-profiler `-e cpu|wall|alloc|lock` | `-agentpath:libasyncProfiler.so=start,event=cpu,...` |
| Arrow | `spark.sql.execution.arrow.maxRecordsPerBatch` | 10000 |
| Arrow | `spark.sql.execution.arrow.pyspark.enabled` | false in open-source Spark; true on Databricks |
| Native | `injectColumnar(ColumnarRule)` | Gluten/RAPIDS hook |
| Photon | Query Profile / `EXPLAIN FORMATTED` | `Photon*` operators; fallback list |

---

## Quiz

**1.** With defaults and `spark.executor.memory=4g`, which approximates the unified (execution+storage) region?
A. 4096 MB  B. 2400 MB  C. (4096-300) x 0.6 ~ 2278 MB  D. 4096 x 0.4 ~ 1638 MB

**2.** Storage memory can be evicted by execution only down to:
A. 0  B. `spark.memory.storageFraction` x unified region  C. 300 MB  D. `spark.memory.fraction`

**3.** Which statement about FAIR scheduling is correct?
A. It preempts running tasks to honour weights  B. It decides which pool gets freed slots; no preemption  C. It requires YARN  D. It is the default

**4.** A barrier stage requesting more tasks than total cluster slots:
A. Runs in waves  B. Fails (after scheduling check retries) with a SparkException  C. Is converted into a normal stage  D. Spills to disk

**5.** Which RDD property is NOT one of the five defining properties?
A. List of partitions  B. Compute function  C. Cache size limit  D. Optional preferred locations

**6.** A custom `Partitioner` lacking `equals` will:
A. Fail at compile time  B. Work but trigger unnecessary shuffles in joins/co-partitioning checks  C. Produce wrong results  D. Be ignored

**7.** Accumulator updates inside a `map` transformation are:
A. Exactly-once  B. At-least-once, may be over-counted on re-execution  C. At-most-once  D. Never applied

**8.** In DSv2, which component runs on executors and produces rows?
A. `ScanBuilder`  B. `Batch.planInputPartitions`  C. `PartitionReader`  D. `Table`

**9.** To make a `ForeachWriter` sink idempotent after a micro-batch replay, you should:
A. Open connections in the constructor  B. Use `(partitionId, epochId)` in `open` (return false if already committed) or upsert by key  C. Use `complete` output mode  D. Disable checkpointing

**10.** Which is true of Photon?
A. It replaces Catalyst  B. It runs on the executors, converts supported plan subtrees to native vectorized operators and falls back to JVM execution otherwise  C. It accelerates Python UDFs  D. It uses on-heap memory only

<details markdown="1">
<summary>Answers</summary>

1. **C**: usable = heap - 300 MB, unified = 0.6 of that.
2. **B**: execution can evict only cache above the protected storage portion.
3. **B**: FAIR shares freed slots between pools; Spark never preempts tasks.
4. **B**: the barrier slot check throws SPARK-24819 style exception after retrying.
5. **C**: the five are partitions, compute, dependencies, partitioner, preferred locations.
6. **B**: results stay correct but equality checks fail so Spark reshuffles.
7. **B**: re-execution (retries, speculation, recompute) re-applies updates.
8. **C**: `PartitionReader` is created per partition on executors; the others run on the driver.
9. **B**: `(partitionId, epochId)` identifies replayed data; deduplicate or upsert.
10. **B**: Catalyst remains; Photon replaces operator execution with fallback.

</details>

---

## Scenario-based problems

### Scenario 1 (coding): Skewed RDD join

A legacy RDD job joins 2 TB of `clicks` keyed by `customer_id` with a 20 GB `accounts` RDD keyed identically. Three customers (bots) account for 38% of clicks; the stage has 1,200 tasks, 3 of which run for 50 minutes while the rest finish in 2 minutes. Executors have 16 GB each. Rewrite the join to remove the straggler without moving to DataFrames. Starter code:

```python
clicks = sc.textFile("s3://.../clicks").map(parse_click)       # (customer_id, click)
accounts = sc.textFile("s3://.../accounts").map(parse_acct)    # (customer_id, account)
joined = clicks.join(accounts)                                 # skewed
```

<details markdown="1">
<summary>Solution</summary>

Diagnosis: hash partitioning sends all rows of each hot key to one reducer, a single task with ~250 GB. Increase parallelism does not help since a key is atomic. Solution: split hot keys across multiple reducers on the large side (salting) and replicate the matching small-side rows for those keys; keep the normal path for other keys.

```python
import random
from pyspark import StorageLevel

HOT_SPLIT = 40                                     # salt factor for hot keys

# 1. Find hot keys cheaply with a sample
sample = clicks.sample(False, 0.01, seed=7).map(lambda kv: (kv[0], 1)).reduceByKey(lambda a, b: a + b)
threshold = 0.05 * sample.map(lambda kv: kv[1]).sum()           # keys with >5% of sampled rows
hot = set(k for k, c in sample.filter(lambda kv: kv[1] > threshold).collect())
hot_b = sc.broadcast(hot)

# 2. Split both sides
def is_hot(kv): return kv[0] in hot_b.value
clicks_hot, clicks_norm = clicks.filter(is_hot), clicks.filter(lambda kv: not is_hot(kv))
acct_hot,   acct_norm   = accounts.filter(is_hot), accounts.filter(lambda kv: not is_hot(kv))

# 3. Normal keys: ordinary join
norm_joined = clicks_norm.join(acct_norm, numPartitions=1200)

# 4. Hot keys: salt the big side, replicate the small side across all salts
salted_clicks = clicks_hot.map(lambda kv: ((kv[0], random.randrange(HOT_SPLIT)), kv[1]))
repl_accts = acct_hot.flatMap(lambda kv: (((kv[0], s), kv[1]) for s in range(HOT_SPLIT)))
hot_joined = (salted_clicks.join(repl_accts, numPartitions=HOT_SPLIT * max(1, len(hot)) * 2)
                           .map(lambda kv: (kv[0][0], kv[1])))      # drop salt

result = norm_joined.union(hot_joined)
```

Reasoning and caveats: the random salt is evaluated in a transformation; if a downstream stage recomputes after a failure, the salt can differ and that is acceptable here because the join is a pure function of the key set (each click still lands with exactly one replica of its account row). It would not be acceptable if the salt determined which output file a record lands in with at-least-once side effects. Replicating hot-account rows 40x is trivial for 3 keys. The alternative with a custom `Partitioner` is mapping `(key, salt)` pairs to dedicated partitions (`HotKeyPartitioner` from Section 5) so the hot slices spread across executors predictably. On DataFrames AQE skew join (`spark.sql.adaptive.skewJoin.enabled`) does the same automatically; this manual path is for RDD-only code. Verify with `glom().map(len)` or the Stages tab: the max task time should fall near the median.
</details>

### Scenario 2: Dashboards time out during ETL

A shared 64-core application runs a heavy ETL at 01:00-04:00 and serves dashboards through a Thrift server in the same Spark application. During ETL, dashboard queries take 10 minutes instead of 10 seconds. FAIR mode is already on with default pool. Fix without buying another cluster.

<details markdown="1">
<summary>Solution</summary>

Everything falls in the `default` pool (FIFO weight 1 inside; same pool), so ETL jobs submitted earlier have priority by job id and each dashboard query waits for slots. Steps: (1) define pools `etl` (weight 1, minShare 8) and `dashboards` (weight 3, minShare 24) in `fairscheduler.xml`; (2) route the ETL thread to `etl` via `setLocalProperty`, and the Thrift server to `dashboards` with `spark.sql.thriftserver.scheduler.pool=dashboards`; (3) reduce ETL task duration so freed slots appear quickly: raise `spark.sql.shuffle.partitions`/enable AQE coalescing with a smaller advisory size (`spark.sql.adaptive.advisoryPartitionSizeInBytes` 64MB), set `spark.locality.wait=0` if data is on object storage; (4) if that is still not enough, remember that executor caps such as `spark.dynamicAllocation.maxExecutors` are application-wide and would hurt dashboards too, so bound the ETL itself instead: split it into smaller jobs, run fewer ETL jobs concurrently from the ETL thread, and rely on the dashboards pool's higher weight and `minShare` to win freed slots. (5) Because there is no preemption, check for long tasks (skew) in the ETL stages that hold slots for minutes: fix skew. (6) Long term: separate compute (job cluster for ETL, SQL warehouse for dashboards), which also stops the ETL's driver from being the single point of failure. Validate with the Jobs tab Pool column and dashboard p95 latency.
</details>

### Scenario 3 (coding): Audit listener for a table

Compliance wants every Spark SQL query that scans table `prod.hr.employees` logged with user, duration and output rows to a Delta audit table on both success and failure. Using supported hooks only (no forking, no Catalyst internals), write the listener in PySpark/Scala outline and explain limitations. Starter code:

```python
# TODO: register a listener that fires after each query execution
```

<details markdown="1">
<summary>Solution</summary>

PySpark lacks a first-class `QueryExecutionListener`; implement it in Scala/Java and register by config (`spark.sql.queryExecutionListeners`), so it also fires for SQL from Python.

```scala
package com.example.audit

import org.apache.spark.sql.execution.QueryExecution
import org.apache.spark.sql.util.QueryExecutionListener
import org.apache.spark.sql.SparkSession
import org.apache.spark.sql.execution.datasources.LogicalRelation

class EmployeesAuditListener extends QueryExecutionListener {
  private def touchesEmployees(qe: QueryExecution): Boolean =
    qe.analyzed.collect { case r: LogicalRelation => r.catalogTable.map(_.identifier.unquotedString) }.flatten
      .exists(_.endsWith("hr.employees"))

  private def record(qe: QueryExecution, durationNs: Long, ok: Boolean, err: String): Unit = {
    if (!touchesEmployees(qe)) return
    val spark = SparkSession.active
    val user = spark.sparkContext.sparkUser
    import spark.implicits._
    Seq((java.time.Instant.now.toString, user, qe.sparkSession.sparkContext.getLocalProperty("spark.job.description"),
         durationNs / 1e6, ok, err)).toDF("ts", "user", "desc", "ms", "ok", "error")
      .write.format("delta").mode("append").saveAsTable("audit.employee_access")
  }
  override def onSuccess(f: String, qe: QueryExecution, d: Long): Unit = record(qe, d, true, null)
  override def onFailure(f: String, qe: QueryExecution, e: Exception): Unit = record(qe, 0L, false, e.getMessage)
}
```

`--conf spark.sql.queryExecutionListeners=com.example.audit.EmployeesAuditListener` (jar on the classpath).

Limitations and reasoning: the callbacks run on a listener thread after the action completes; keep them asynchronous/non-blocking (queue the record) because a slow `saveAsTable` inside the callback executes another Spark query that itself triggers the listener (infinite recursion risk: exclude the audit table and use a guard); the listener sees only Dataset-API/SQL executions (not pure RDD actions); it is not a security control (it cannot block queries; use UC privileges or an `injectCheckRule` to deny), and in Databricks standard access mode/serverless you cannot install it, so use `system.access.audit` and `system.query.history` instead. The identity from `sparkUser` is the cluster/process user on classic non-UC clusters; with UC the per-user identity must come from audit tables.
</details>

### Scenario 4: Iterative job ends in StackOverflowError

A GraphX-style PageRank written with RDDs iterates 200 times. Each iteration is 20% slower than the previous until the driver throws `StackOverflowError` during task serialization at iteration ~140. Executors are healthy; data is 80 GB.

<details markdown="1">
<summary>Solution</summary>

Cause: lineage length grows linearly with iterations (each `join`/`map` adds RDD dependencies). The DAGScheduler traverses the lineage to compute missing stages and the task binary serialization recursion walks `Dependency` objects, causing deep recursion (StackOverflow) and slow scheduling (O(lineage) per job). Also all intermediate shuffle files are retained until their RDDs are garbage collected, which grows disk usage.

Fix: truncate lineage periodically, persisting before checkpointing to avoid recomputation:

```python
from operator import add
from pyspark import StorageLevel

sc.setCheckpointDir("s3://bucket/chk/pagerank")
ranks = initial_ranks.persist(StorageLevel.MEMORY_AND_DISK)
for i in range(200):
    contribs = links.join(ranks).flatMap(spread)
    new_ranks = contribs.reduceByKey(add).mapValues(lambda s: 0.15 + 0.85 * s).persist(StorageLevel.MEMORY_AND_DISK)
    if i % 10 == 0:
        new_ranks.checkpoint()          # lineage cut; executed lazily by the next action
    new_ranks.count()                   # action forces materialization each iteration (also triggers checkpoint)
    ranks.unpersist(blocking=False)
    ranks = new_ranks
```

Also: partition `links` once with `partitionBy(P).persist()` so the per-iteration join is narrow on that side; use `localCheckpoint()` if you can tolerate losing fault tolerance; raise driver thread stack (`spark.driver.extraJavaOptions=-Xss16m`) only as a stopgap. With DataFrames use `df.checkpoint()` (eager) or write/read a Delta table each N iterations; in GraphX/GraphFrames the `checkpointInterval` parameter does the same. Verify by watching job submission time and `toDebugString()` depth staying flat.
</details>

### Scenario 5: 40% of CPU in Pattern.matcher

A stage extracting fields with `regexp_extract` over 3 TB of logs runs at a quarter of expected throughput. The Spark UI shows low GC and no spill. You captured a 60 s async-profiler CPU flame graph of one executor: 45% of samples are under `java.util.regex.Pattern$...` called from `GeneratedClass$...regexp_extract`, with `Pattern.compile` visible at 12%. What is wrong and what do you do?

<details markdown="1">
<summary>Solution</summary>

`Pattern.compile` appearing in steady-state samples means the regex is being compiled repeatedly (per row) instead of once. In Spark SQL the `RLike`/`RegExpExtract` expressions cache a compiled pattern only when the pattern argument is a **foldable literal**; here the pattern is probably constructed from a column or a non-literal expression (`concat`, or `expr` with a column reference), or comes through a UDF that recompiles per call. Fix: pass a literal pattern (`F.regexp_extract("line", r"^(\d+)\s+(\w+)", 2)`); if per-row patterns are required, restructure (join to a patterns table) or move to a `mapInPandas` with compiled regexes cached at module level. The remaining time under `Pattern` matching is inherent: reduce it by anchoring the regex, avoiding catastrophic backtracking (nested quantifiers, `.*` prefixes), applying a cheap `LIKE`/`contains` prefilter first so the regex runs on a fraction of rows (`F.when(F.col("line").contains("ERROR"), F.regexp_extract(...))`), or using `split`/`substring_index` for fixed formats. Re-profile: `Pattern.compile` should vanish; throughput should rise by roughly the compile share (12% -> small) plus gains from the prefilter. Confirm via the SQL tab operator metrics and task p95 time rather than only the graph.
</details>

---

## Review questions

Questions mix concept checks and interview-style prompts; difficulty is shown in brackets.

**1. [Intermediate] Given `spark.executor.memory=16g`, default fractions, 4 cores per executor, how much execution memory does one task get, roughly, and what happens when it needs more?**

Usable = 16384 - 300 = 16084 MB; unified = 0.6 x 16084 = 9650 MB; storage-protected = 4825 MB; execution can take 9650 MB if nothing is cached, or as little as 4825 MB when the cache is full and protected. With N = 4 active tasks, each task is guaranteed at least 1/(2N) = 1/8 of the execution pool (~1.2 GB when nothing is cached) and is capped at 1/N = 1/4 (~2.4 GB). N counts *active* tasks, so if fewer tasks are running the cap rises (a lone task could use the whole pool). When a task needs more than it can get, `acquireExecutionMemory` first tries to evict cached blocks above the protected storage amount, then blocks until other tasks free memory, and memory consumers (sorters, hash aggregation maps, shuffle writers) **spill to disk**. OOM happens only if memory outside the managed pool is exhausted or a single unsplittable structure exceeds what is available.

**2. [Intermediate] Why does `spark.memory.offHeap.size` not reduce heap usage and what must you do to the container request?**

Off-heap memory is a separate pool allocated with `Unsafe` outside the JVM heap. The container must accommodate heap + `memoryOverhead` + `offHeap.size` (+ `pyspark.memory`); on YARN/K8s, Spark adds `offHeap.size` to the request automatically in recent versions (the executor container size is computed as `executorMemory + memoryOverhead + offHeapSize + pysparkMemory`), but if you manage limits externally (a fixed K8s limit) you must raise it yourself. It benefits GC (large Tungsten pages are not scanned) but does not shrink the heap.

**3. [Advanced] A job with FAIR scheduling and two pools still lets a 30-minute task block interactive queries. Why, and what are the alternatives?**

Spark has no task preemption: FAIR only decides who receives the next freed slot. If all slots are occupied by long tasks, interactive tasks wait until some finish. Options: smaller tasks (more partitions) so slots turn over quickly, `minShare` for the interactive pool (still only affects allocation of freed slots), reserving capacity via separate clusters/SQL warehouses, or Databricks-style autoscaling warehouses and per-query admission control. Speculation and task killing do not help (speculation duplicates, it does not preempt).

**4. [Intermediate] `sc.setLocalProperty("spark.scheduler.pool", "etl")` in a PySpark thread did not change the pool. Why?**

Local properties are thread-local in the JVM. PySpark's `threading.Thread` may not map to a dedicated JVM thread (before pinned thread mode) so the property set on one Python thread leaks or lands on another JVM thread. Use `pyspark.InheritableThread` (pinned thread mode, `PYSPARK_PIN_THREAD=true`, is the default since Spark 3.2) so each Python thread corresponds to a JVM thread and inherits properties properly; also verify the pool exists in `fairscheduler.xml` and `spark.scheduler.mode=FAIR`. Check the Spark UI Jobs tab "Pool" column.

**5. [Advanced] Describe what happens when a barrier stage with 8 tasks is submitted to a cluster with 6 free slots but 16 total slots.**

The pre-submit check compares the number of tasks with the **total** slots currently registered (16): 8 <= 16 so the check passes. The scheduler launches barrier tasks only when it can launch **all** 8 at once (it holds offers and reserves slots until 8 are available); the stage waits while other tasks finish. If the cluster only had 6 slots total, `SparkException` [SPARK-24819] is thrown (after retries governed by `spark.scheduler.barrier.maxConcurrentTasksCheck.*`, which accommodates dynamic-allocation scale-up). Once launched, all tasks run concurrently, and any failure kills and restarts the entire stage.

**6. [Advanced] How can an accumulator in a `map` give a wrong count even in a successful job?**

Transformations may execute more than once for the same partition: a retried task after fetch failure, a speculative copy completing, a recomputation of an evicted cached partition, or a second action that re-evaluates the lineage when the RDD is not persisted. Each execution applies its accumulator updates (only actions guarantee exactly-once for successful tasks). Also `df.count()` after `df.write` doubles updates. Solution: use accumulators only for approximate diagnostics; compute authoritative counts via aggregations, or update accumulators in `foreach` actions.

**7. [Intermediate] When is a broadcast variable better than a broadcast join, and vice versa?**

Broadcast join is a SQL optimizer feature for joining a DataFrame with a small DataFrame: it integrates with AQE, hints, and avoids shuffling the large side; it collects the small table to the driver then broadcasts it (hash relation). A broadcast variable is for arbitrary read-only objects (a model, a dictionary, config) used in UDF/RDD code. If your "lookup" is relational data, a broadcast join is almost always better (optimizer-aware, columnar, no UDF overhead, Photon-eligible); a Python dict UDF lookup forces Python execution and per-worker deserialization.

**8. [Advanced] You pass a 1.5 GB dictionary to a PySpark UDF via `sc.broadcast`. Executors OOM although the dictionary fits in executor memory. Why?**

Python workers unpickle the broadcast **per Python worker process**: with 8 cores per executor you hold 8 copies (each possibly 3-5x the pickled size as Python objects), all outside the JVM heap and so accounted in `memoryOverhead` / `pyspark.memory`, not in heap. Plus the JVM holds the serialized broadcast block and the driver has its own copy. Fixes: replace with a broadcast join, shrink the dictionary (numpy arrays/`array`/Arrow), reduce cores per executor, raise `memoryOverhead`/set `pyspark.memory`, or use `mapInPandas` with a per-task loaded lightweight structure (e.g. memory-mapped file via `--files`).

**9. [Intermediate] What decides whether two RDD joins avoid a shuffle?**

If both RDDs already have equal partitioners (same class, same `numPartitions`, `equals` true) and were co-partitioned by the join key, `join` uses a narrow `CoGroupedRDD` dependency (`OneToOneDependency` on each parent) so matching keys are already in matching partitions. If only one side has the partitioner, only the other is shuffled to match it. `map` drops the partitioner unless `preservesPartitioning=true`; `mapValues` keeps it. The DataFrame analog is matching `outputPartitioning` (`HashPartitioning` with same expressions/count, or bucketed tables with equal bucket counts) so `EnsureRequirements` does not add `Exchange`.

**10. [Advanced] Why must a custom `Partitioner` implement `equals`?**

`ShuffledRDD`/`CoGroupedRDD` compare partitioners with `==` to decide whether a parent already satisfies the required partitioning (`rdd.partitioner == Some(part)`). Without a structural `equals`, two identical instances are unequal, forcing a redundant shuffle and silently destroying the co-partitioning optimization. `hashCode` should be consistent since partitioners are used as keys in some internal maps and for `partitionBy` caching in PySpark.

**11. [Advanced] In DSv2, what is the contract difference between `DataWriter.commit()` and `BatchWrite.commit()`? Why does it matter for exactly-once?**

`DataWriter.commit()` runs on the executor at the end of one task **attempt** and returns a `WriterCommitMessage` describing staged output (e.g. temp file path). It may happen for multiple attempts of the same partition (retries, speculation). `BatchWrite.commit(messages)` runs once on the driver with the messages from **one successful attempt per partition** (Spark chooses) and publishes atomically (rename, metadata commit). Output of unused attempts is cleaned with `abort`. Exactly-once therefore requires: tasks write only to staging, publishing only in the driver's job commit, which must be atomic/idempotent. Publishing directly from `DataWriter.commit` duplicates data under speculation.

**12. [Advanced] A `ForeachWriter` writes to a database; after a failure and restart you see duplicates. Explain and fix.**

On restart Spark replays the last uncommitted micro-batch with the same offsets (the offset log is written before processing, commit log after). Partitions that had already written in the failed attempt are written again with the same `(partitionId, epochId)`. Duplicates occur unless the sink is idempotent. Fix: in `open(partitionId, epochId)` check/record the pair in the target (return `false` if already committed), or write rows with deterministic primary keys and `UPSERT`, or use `foreachBatch` with `batch_id` dedup/Delta `txnVersion`. Also ensure deterministic partitioning (the same data per partitionId on replay requires deterministic upstream plan; avoid `rand()`/non-deterministic repartitioning in the stream).

**13. [Intermediate] Why can a flame graph from `jstack` samples mislead compared to async-profiler?**

Thread dumps are taken at safepoints; code in tight loops without safepoint polls (counted loops, intrinsics) is attributed to the next safepoint, skewing results (safepoint bias). Also inlined frames and native frames are lost, and the sampling rate is low. async-profiler uses `AsyncGetCallTrace` and `perf_events` signals, sampling anywhere, includes native/kernel frames, and has far lower overhead.

**14. [Advanced] Your Spark job on Photon is slower than on the standard runtime for a particular pipeline. List plausible causes.**

(1) UDF-bound: Python/Scala UDFs cause fallback and repeated row/columnar transitions around them. (2) Unsupported expressions force the Photon pipeline to terminate early, leaving a JVM stage plus conversion costs. (3) Small data (startup and JNI overhead dominate; the job is latency-bound). (4) I/O-bound: object-store latency, small files; Photon cannot speed network. (5) Memory shifts: off-heap sizing leaves less for non-Photon operators, causing spill. (6) Shuffle partitions mis-tuned. Check the Query Profile for non-Photon operator list and "Photon time" share and compare DBU cost/time, not just time.

**15. [Advanced] How does an `Injected ColumnarRule` guarantee correctness when only some operators have native implementations?**

`preColumnarTransitions` replaces supported operators with columnar equivalents (`supportsColumnar = true`, implementing `doExecuteColumnar`). Spark's `ApplyColumnarRulesAndInsertTransitions` inserts `ColumnarToRowExec` or `RowToColumnarExec` at boundaries where a row-based operator consumes columnar output or vice versa, so the plan remains valid. `postColumnarTransitions` can clean up redundant transitions (for example a `ColumnarToRow` followed by `RowToColumnar`). Fallback is per-operator; correctness depends on the native operator matching Spark's semantics (null ordering, overflow/ANSI mode, floating-point NaN comparisons, timezone handling), the main source of bugs in third-party accelerators.

**16. [Intermediate] `spark.sql.extensions` is set in `spark.conf.set` after the session started; your rule never applies. Why?**

Extensions are instantiated when the `SparkSession`'s `SessionState` is built (`SparkSession.Builder.getOrCreate` applies `spark.sql.extensions` to `SparkSessionExtensions` before the session state is created). Setting it later is ignored: it is a static SQL conf. Provide it via `--conf`, `SparkSession.builder.config(...)` on first creation, `spark-defaults.conf`, or cluster Spark config on Databricks.

**17. [Advanced] What is HighlyCompressedMapStatus and why can it hurt skew handling?**

When a shuffle has more than `spark.shuffle.minNumPartitionsToHighlyCompress` (2000) reduce partitions, each map task reports block sizes as a single average of non-empty blocks plus a bitmap of empty blocks (instead of one byte-encoded size per block). The scheduler, fetch logic (`maxSizeInFlight`, deciding remote fetch to disk via `spark.reducer.maxReqSizeShuffleToMem`) and AQE statistics then see averages; large skewed blocks can be underestimated, causing OOM in fetch buffers. Mitigations: fewer shuffle partitions (AQE coalescing), `spark.shuffle.accurateBlockThreshold` (default 100MB; blocks above it are recorded accurately), and `spark.shuffle.accurateBlockSkewedFactor`.

**18. [Advanced] Explain why `rdd.checkpoint()` without `cache()` doubles computation.**

Checkpointing is executed as a **separate job** after the action that first materializes the RDD: it recomputes the RDD from lineage and writes it to reliable storage, because the data was not retained by the first job. Persisting first makes the checkpoint job read from cache blocks. For DataFrames, `df.checkpoint(eager=True)` runs an immediate job; `localCheckpoint` avoids reliable storage but loses fault tolerance (executor loss means failure of the job, not recompute).

**19. [Intermediate] When would you choose `foreachBatch` over `foreach(ForeachWriter)` for a custom streaming sink?**

Choose `foreachBatch` when the target has a batch or bulk API (JDBC batch inserts, Delta `MERGE`, bulk REST endpoints) or when you need several sinks per micro-batch: you get a full DataFrame, can reuse batch writers, and dedupe on one `batch_id`. Choose `foreach` when writes are naturally per row (key-value `SET`/`PUT`), when you need the continuous trigger (which does not support `foreachBatch`), or when you want per-partition connection lifecycle control via `open`/`close`. Both are at-least-once by default; idempotency comes from `batch_id` or `(partitionId, epochId)` dedup in the target.

**20. [Intermediate] When is the Python Data Source API the right tool, and when should you write a Scala DSv2 connector instead?**

The Python API (Spark 4.0) is ideal for REST/SaaS/API sources and sinks where the bottleneck is the remote system and the team works in Python: it needs no JVM build, and partitions map cleanly to pages or ID ranges. It runs inside Python workers, so every row pays Python-to-JVM conversion, and pushdown support is limited. For high-volume file or database formats, or when you need column/filter/aggregate pushdown, statistics for the optimizer, reported partitioning (storage-partitioned joins) or columnar readers, write a Scala/Java DSv2 connector.

**21. [Advanced] Why does Spark refuse to let execution memory be evicted by storage, while allowing the opposite?**

Cached blocks are recomputable or reloadable: dropping them only costs time, and Spark knows how to rebuild them from lineage or disk. Execution memory holds the live state of a running operator (a partially built hash table or sort buffer). Spark cannot take it away from a task safely; the only safe way to release it is for the operator itself to spill. So storage borrows execution memory opportunistically and gives it back by eviction, but execution is never forcibly shrunk, and the `storageFraction` floor exists only to protect a minimum amount of cache from churn.

**22. [Intermediate] A teammate sets `spark.memory.fraction=0.9` to "fix" executor OOMs. What do you tell them?**

It usually makes OOMs worse. A larger unified region shrinks user memory, the unmanaged part of the heap where UDF objects, deserialized broadcasts, and Spark's own metadata live; Spark-managed execution already spills instead of crashing, so the OOMs typically come from the unmanaged side. Diagnose first: heap OOM with a huge record or skewed `collect_list` needs skew fixes or more partitions; container kills (exit 137) need more `memoryOverhead` or `pyspark.memory`; heavy spill needs more memory per task (fewer cores per executor or more partitions).

---

## References

- Spark Tuning guide (memory management, GC, serialization): https://spark.apache.org/docs/latest/tuning.html
- Spark Configuration (memory, scheduling, shuffle, barrier, broadcast): https://spark.apache.org/docs/latest/configuration.html
- Spark Job Scheduling (FIFO/FAIR, pools, dynamic allocation): https://spark.apache.org/docs/latest/job-scheduling.html
- RDD Programming Guide (broadcast, accumulators, partitioning): https://spark.apache.org/docs/latest/rdd-programming-guide.html
- Spark SQL performance tuning and AQE: https://spark.apache.org/docs/latest/sql-performance-tuning.html
- Structured Streaming Programming Guide (foreach, foreachBatch, sinks): https://spark.apache.org/docs/latest/structured-streaming-programming-guide.html
- PySpark API reference (BarrierTaskContext, datasource, pandas UDFs): https://spark.apache.org/docs/latest/api/python/index.html
- PySpark pandas UDF and Arrow guide: https://spark.apache.org/docs/latest/api/python/user_guide/sql/arrow_pandas.html
- Spark Scala API (`org.apache.spark.sql.connector`): https://spark.apache.org/docs/latest/api/scala/org/apache/spark/index.html
- Spark source code and design docs (DataSource V2, SparkSessionExtensions): https://github.com/apache/spark
- Spark JIRA (SPARK-24374 barrier execution SPIP, SPARK-24819 barrier slot check): https://issues.apache.org/jira/browse/SPARK
- async-profiler: https://github.com/async-profiler/async-profiler
- OpenJDK JDK Flight Recorder documentation: https://docs.oracle.com/en/java/javase/17/jfapi/
- py-spy: https://github.com/benfred/py-spy
- Apache Arrow: https://arrow.apache.org/docs/
- Apache Gluten: https://gluten.apache.org/
- NVIDIA Spark RAPIDS: https://nvidia.github.io/spark-rapids/
- Apache DataFusion Comet: https://datafusion.apache.org/comet/
- Databricks documentation: https://docs.databricks.com/
- Databricks Photon documentation: https://docs.databricks.com/aws/en/compute/photon
- Zaharia et al., "Resilient Distributed Datasets: A Fault-Tolerant Abstraction for In-Memory Cluster Computing" (NSDI 2012)
- Armbrust et al., "Spark SQL: Relational Data Processing in Spark" (SIGMOD 2015)
- Behm et al., "Photon: A Fast Query Engine for Lakehouse Systems" (SIGMOD 2022)
- Sompolski, Zukowski, Boncz, "Vectorization vs. Compilation in Query Execution" (DaMoN 2011)
- Chambers and Zaharia, "Spark: The Definitive Guide" (O'Reilly)
- Karau and Warren, "High Performance Spark" (O'Reilly)
- Gregg, "Systems Performance, 2nd Edition" (flame graphs and profiling methodology)
