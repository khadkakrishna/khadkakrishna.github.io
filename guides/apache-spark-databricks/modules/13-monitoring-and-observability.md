# Module 13 — Monitoring, Observability, and Operations

## What you'll be able to do

- Wire Spark's Dropwizard metrics system into Prometheus, Graphite, JMX or StatsD, and know which metrics matter (executor, shuffle, GC, streaming).
- Diagnose a production job from the Spark UI, the History Server, the REST API, and the event log, including reading raw event-log JSON.
- Configure Databricks Lakehouse Monitoring (profile and drift metrics, custom metrics) and read the output tables.
- Use cluster event logs, driver/executor logs, and log delivery to reconstruct a cluster failure after the fact.
- Configure Log4j 2 (and Spark 4 structured logging) for driver and executors.
- Query Unity Catalog audit logs and system tables for security, cost, jobs, and lineage questions.
- Build cost attribution (tags, `system.billing.usage`, budgets) and SLA alerting (job health rules, SQL alerts).
- Trace column-level lineage and integrate OpenTelemetry / OpenLineage with Spark.

**Prerequisites:** Modules 01 (architecture, Web UI), 05 (performance tuning), 07 (Structured Streaming monitoring), 08 (Databricks platform, Unity Catalog), 09 (Workflows).

---

## Table of contents

1. [Spark Metrics System](#1-spark-metrics-system)
2. [Ganglia and Spark UI](#2-ganglia-and-spark-ui)
3. [Databricks Lakehouse Monitoring](#3-databricks-lakehouse-monitoring)
4. [Cluster Event Log and Spark Event Log](#4-cluster-event-log-and-spark-event-log)
5. [Log4j Logging in Spark](#5-log4j-logging-in-spark)
6. [Audit Logs in Databricks](#6-audit-logs-in-databricks)
7. [Cost Monitoring](#7-cost-monitoring)
8. [SLA Alerting](#8-sla-alerting)
9. [Lineage Tracking](#9-lineage-tracking)
10. [Observability with OpenTelemetry and Databricks](#10-observability-with-opentelemetry-and-databricks)
11. [Deep-dive Q&A](#deep-dive-qa)
12. [Worked examples](#worked-examples)
13. [Cheat sheet](#cheat-sheet)
14. [Quiz](#quiz)
15. [Scenario-based problems](#scenario-based-problems)
16. [References](#references)

---

## Core concepts

### 1. Spark Metrics System

Spark's metrics system is built on the Dropwizard (Codahale) Metrics library. It is configured by `metrics.properties` (or `spark.metrics.conf.*` properties) and is independent of the Web UI: the UI reads from the in-memory `AppStatusStore`, while the metrics system pushes or exposes registries through **sinks**.

#### Instances, sources, sinks

```
 +------------------------------------------------------------------+
 |  Instance (a JVM role):  master | worker | driver | executor |     |
 |                          applications | shuffleService            |
 |                                                                   |
 |   Sources (what is measured)            Sinks (where it goes)     |
 |   - JvmSource (heap, GC, threads)  -->  ConsoleSink  (debug)      |
 |   - DAGScheduler / BlockManager         CsvSink      (files)      |
 |   - ExecutorSource (tasks, bytes)       JmxSink      (JMX/MBeans) |
 |   - CodegenMetrics                      MetricsServlet (JSON)     |
 |   - Streaming sources                   PrometheusServlet         |
 |   - ExecutorMetricsSource (3.0+)        GraphiteSink / StatsdSink |
 |   - Custom Source implementations       Slf4jSink                 |
 |                                         GangliaSink (LGPL build)  |
 +------------------------------------------------------------------+
```

Config syntax: `[instance].sink.[sink-name].[option]` and `[instance].source.[source-name].class`. `*` matches all instances.

```properties
# $SPARK_HOME/conf/metrics.properties
# Prometheus-format endpoint on the driver UI port (Spark 3.0+)
*.sink.prometheusServlet.class=org.apache.spark.metrics.sink.PrometheusServlet
*.sink.prometheusServlet.path=/metrics/prometheus
master.sink.prometheusServlet.path=/metrics/master/prometheus
applications.sink.prometheusServlet.path=/metrics/applications/prometheus

# Graphite push from driver and executors
*.sink.graphite.class=org.apache.spark.metrics.sink.GraphiteSink
*.sink.graphite.host=graphite.internal
*.sink.graphite.port=2003
*.sink.graphite.period=10
*.sink.graphite.unit=seconds
*.sink.graphite.prefix=spark

# JVM metrics from every instance
*.source.jvm.class=org.apache.spark.metrics.source.JvmSource
```

The same can be set without a file: `--conf spark.metrics.conf.*.sink.graphite.class=...`. Key related configs:

| Config | Default | Notes |
|---|---|---|
| `spark.metrics.conf` | `metrics.properties` on classpath / `conf/` | Path to metrics config file |
| `spark.metrics.namespace` | `${spark.app.id}` | Prefix for metric names. Default changes every run, which explodes Graphite/Prometheus cardinality; set to a stable name (e.g. `${spark.app.name}`) |
| `spark.metrics.staticSources.enabled` | `true` | Static sources (CodegenMetrics, HiveExternalCatalog) |
| `spark.metrics.executorMetricsSource.enabled` | `true` | Executor memory metrics source (3.0+) |
| `spark.ui.prometheus.enabled` | `false` (3.x), `true` (4.0) | Exposes executor metrics at `/metrics/executors/prometheus` on the driver UI |
| `spark.sql.streaming.metricsEnabled` | `false` | Publish Structured Streaming metrics (`inputRate-total`, `latency`, ...) to Dropwizard |
| `spark.metrics.appStatusSource.enabled` | `false` | Job/stage/task counters as a metrics source |

#### Which metrics matter

**Driver instance**: `DAGScheduler.stage.failedStages`, `DAGScheduler.job.activeJobs`, `BlockManager.memory.memUsed_MB`, `LiveListenerBus.queue.*.size` and `numEventsPosted` / dropped events (dropped events mean the UI and metrics are lying), `jvm.heap.used`, `jvm.G1-Young-Generation.time`.

**Executor instance** (per-executor, so cardinality scales with executor count): `executor.threadpool.activeTasks`, `executor.bytesRead`, `executor.shuffleBytesWritten`, `executor.jvmGCTime`, `executor.cpuTime`, `executor.diskBytesSpilled`, `executor.memoryBytesSpilled`.

**ExecutorMetrics (3.0+, `ExecutorMetricsSource`)**: `JVMHeapMemory`, `JVMOffHeapMemory`, `OnHeapExecutionMemory`, `OffHeapExecutionMemory`, `OnHeapStorageMemory`, `ProcessTreeJVMRSSMemory`, `ProcessTreePythonRSSMemory`, `MinorGCCount`, `MajorGCTime`, `DirectPoolMemory`, `MappedPoolMemory`. The Python RSS metric is valuable for diagnosing `memoryOverhead` kills with Pandas UDFs. Process-tree metrics require `spark.executor.processTreeMetrics.enabled=true` (default false) and Linux `/proc`.

**Streaming** (with `spark.sql.streaming.metricsEnabled=true`): `spark.streaming.<queryName>.inputRate-total`, `processingRate-total`, `latency`, `states-rowsTotal`, `states-usedBytes`.

#### Peak executor memory in the event log

`spark.eventLog.logStageExecutorMetrics=true` (default false) writes per-stage peak executor metrics to the event log, so the History Server shows peak JVM heap and off-heap for each stage after the fact. Polling interval: `spark.executor.metrics.pollingInterval` (default `0`, meaning only on heartbeat; `spark.executor.heartbeatInterval` default 10s).

#### Custom metrics source

```scala
import com.codahale.metrics.{Counter, MetricRegistry}
import org.apache.spark.metrics.source.Source
import org.apache.spark.SparkEnv

class PipelineSource extends Source {
  override val sourceName = "pipeline"
  override val metricRegistry = new MetricRegistry
  val badRecords: Counter = metricRegistry.counter(MetricRegistry.name("badRecords"))
}

object PipelineMetrics {
  lazy val source: PipelineSource = {
    val s = new PipelineSource
    SparkEnv.get.metricsSystem.registerSource(s) // per JVM, driver or executor
    s
  }
}
// In a mapPartitions on executors: PipelineMetrics.source.badRecords.inc()
```

Note `SparkEnv.get.metricsSystem` is `private[spark]` in some versions, so teams typically place the helper in a package `org.apache.spark.metrics.custom` (a common but hacky approach) or use a listener-driven approach instead. For PySpark, prefer accumulators (Module 15, topic 6) or a `StreamingQueryListener`/`SparkListener` published from the driver; executor-side Python code cannot register Dropwizard sources.

#### Prometheus scraping patterns

Three options, in order of operational simplicity:

1. **Driver `PrometheusServlet`** (`/metrics/prometheus`): driver-side metrics only, same port as the UI (4040). Works for long-running streaming apps; discovery on Kubernetes through pod annotations.
2. **`spark.ui.prometheus.enabled=true`** gives `/metrics/executors/prometheus` on the driver: one endpoint with per-executor gauges (`metrics_executor_*`). Good for Spark on Kubernetes since you only scrape the driver.
3. **JMX exporter** java agent on every JVM (`-javaagent:jmx_prometheus_javaagent.jar=9404:config.yaml` through `spark.driver.extraJavaOptions` / `spark.executor.extraJavaOptions`) when you need JVM and custom MBeans per executor.

```yaml
# Kubernetes: scrape annotations on the driver pod via spark-submit
--conf spark.kubernetes.driver.annotation.prometheus.io/scrape=true
--conf spark.kubernetes.driver.annotation.prometheus.io/path=/metrics/executors/prometheus
--conf spark.kubernetes.driver.annotation.prometheus.io/port=4040
--conf spark.ui.prometheus.enabled=true
```

#### Databricks specifics

- Databricks does not expose `metrics.properties` as a first-class knob for all sinks; you can set `spark.metrics.conf.*` entries in cluster Spark config, or use an init script that drops a `metrics.properties` (for example, to push to Graphite or install a Datadog/Prometheus agent). Classic compute only; serverless compute does not allow this.
- The built-in **Metrics** tab on the compute page (CPU, memory, network, filesystem per node, plus Spark-level views) replaces Ganglia (see Section 2). System metrics for compute are also surfaced in `system.compute.node_timeline` (minute-level CPU, memory, network per node), which is queryable in SQL and the right source for right-sizing analytics.
- For third-party APM (Datadog, New Relic, Dynatrace), the standard pattern is a cluster-scoped init script installing the agent; verify the agent's Spark integration matches your DBR.

#### Pitfalls

- Default `spark.metrics.namespace=${spark.app.id}` creates a new Graphite metric tree for every application; dashboards cannot aggregate across runs.
- `ConsoleSink` and `CsvSink` are for debugging; `CsvSink` on executors writes to local disk of each node.
- Executor metrics are per-executor; with dynamic allocation and 1000+ executors, a Graphite sink at 10 s period is a lot of series. Use longer periods (60 s) or aggregate at an agent.
- The metrics system does not persist after the app ends. For postmortem use event logs (Section 4).
- `GangliaSink` is not included in the default binary due to LGPL (needs `-Pspark-ganglia-lgpl` build).

---

### 2. Ganglia and Spark UI

#### Ganglia (legacy)

Ganglia is a pull-based, hierarchical cluster monitoring system (gmond on each node, gmetad aggregating, RRD storage). Databricks historically shipped Ganglia on classic clusters: the **Metrics** tab showed an embedded Ganglia UI with cluster, host, and GPU views, with snapshots saved hourly to DBFS for terminated clusters.

Current state (verify against your DBR version's release notes): Databricks deprecated Ganglia and replaced it with the **compute metrics UI** (built on a different collection path) from Databricks Runtime 13.x onward; new runtimes do not include Ganglia. Treat Ganglia knowledge as legacy: understand what it measured (load, CPU user/system/idle/wait, memory cached/free, network, per-node), but plan for the compute Metrics tab, `system.compute.node_timeline`, and agent-based tooling instead.

What to look at in cluster-level metrics when diagnosing:

| Symptom in node metrics | Likely cause |
|---|---|
| One node at 100% CPU, rest idle | Data skew or a single large task (driver-side collect also shows up as driver CPU) |
| All CPUs low, high `iowait` | Cloud storage latency / small files / spill to slow disk |
| Memory near 100% with no spill | Python worker memory (Pandas UDF), off-heap, or `memoryOverhead` too low (OOMKilled by container) |
| Driver memory climbing over hours | `collect()` results, large broadcast, UI/listener retention (`spark.ui.retained*`), or streaming query progress history |
| Network saturated on few nodes | Shuffle fetch hot spots, skewed shuffle partitions |
| Sawtooth CPU with idle gaps | Stage barriers, driver-bound work (many small jobs, Python loops over `spark.sql` calls) |

#### Spark UI tabs (internals)

The UI is a Jetty server in the driver (port `spark.ui.port`, default 4040, increments if busy). Data comes from `AppStatusStore`, populated by `AppStatusListener` on the listener bus into a `KVStore` (in memory by default; disk-backed for History Server).

| Tab | What to read |
|---|---|
| Jobs | Timeline (executor add/remove, job spans), job failures, stage counts. Event timeline reveals dynamic-allocation churn |
| Stages | Task-level: Summary Metrics quantiles (Min/25th/Median/75th/Max) for Duration, GC Time, Spill, Shuffle Read, Scheduler Delay, Task Deserialization Time. **Max >> Median = skew** |
| Storage | Cached RDD/DataFrame sizes, fraction cached, memory vs disk |
| Environment | Effective Spark config (including defaults), JVM properties, classpath |
| Executors | Per-executor tasks, GC time (red when > 10% of task time), input, shuffle, peak memory; thread dump and heap histogram links; stdout/stderr |
| SQL / DataFrame | Query plan DAG with metrics per node (rows output, spill size, `number of files read`, `scan time`, AQE final plan). Details: physical plan text |
| Structured Streaming | Per-query input rate, process rate, batch duration, operation durations, state rows/memory |
| JDBC/ODBC Server | Thrift server sessions and statements |
| Connect (4.x) | Spark Connect sessions and executions |

#### Reading the Stages tab: key columns

- **Scheduler Delay**: time from task submission to start; high means the driver or executor slots are the bottleneck.
- **Task Deserialization Time**: large closures or many tiny tasks.
- **Shuffle Read Blocked Time** / **Fetch Wait Time**: network or remote disk issues.
- **GC Time**: if >10% of Duration, memory pressure.
- **Spill (Memory)** vs **Spill (Disk)**: Memory spill is the deserialized size; Disk is serialized/compressed on disk. Compare to judge compression ratio.
- **Peak Execution Memory**: per-task execution memory high watermark.
- **Shuffle Spill** appearing in aggregation or sort stages signals too few partitions (partition too large) or `spark.memory.fraction` pressure.

#### SQL tab and AQE

With AQE (default on since 3.2), the SQL tab shows the **initial** plan and then updates to the **final** plan. Nodes such as `AQEShuffleRead` (3.3+, formerly `CustomShuffleReader`) show `coalesced`, `skewed`, or `local` annotations. Metrics there ("number of partitions", "partition data size") reveal whether coalescing and skew handling fired.

#### History Server

The History Server reconstructs the UI from event logs.

```properties
# Application side
spark.eventLog.enabled                true
spark.eventLog.dir                    s3a://my-bucket/spark-events
spark.eventLog.rolling.enabled        true      # rolling event logs (3.0+); default true in Spark 4.0
spark.eventLog.rolling.maxFileSize    128m
spark.eventLog.compress               true      # default false in 3.x (check 4.0 default)
spark.eventLog.logStageExecutorMetrics true

# History Server side
spark.history.fs.logDirectory                s3a://my-bucket/spark-events
spark.history.fs.update.interval             10s
spark.history.retainedApplications           50     # apps kept in memory
spark.history.store.path                     /var/spark/history-kv   # disk-backed KVStore
spark.history.store.hybridStore.enabled      true   # in-memory write, then flush to disk
spark.history.fs.cleaner.enabled             true
spark.history.fs.cleaner.maxAge              7d
spark.history.fs.cleaner.maxNum              Int.MaxValue
```

Start: `$SPARK_HOME/sbin/start-history-server.sh`. Rolling logs matter for long-running streaming apps: a single non-rolling file would only become readable on completion and could be tens of GB. Enable `spark.history.fs.eventLog.rolling.maxFilesToRetain` to compact old rolled files (compaction drops events for finished jobs/executors).

#### REST API (monitoring automation)

The driver UI port and the History Server both serve `/api/v1`.

```bash
APP=$(curl -s http://driver:4040/api/v1/applications | jq -r '.[0].id')
curl -s "http://driver:4040/api/v1/applications/$APP/stages?status=active"
curl -s "http://driver:4040/api/v1/applications/$APP/stages/12/0/taskSummary?quantiles=0.5,0.95,1.0"
curl -s "http://driver:4040/api/v1/applications/$APP/executors"
curl -s "http://driver:4040/api/v1/applications/$APP/sql?details=true"
curl -s "http://driver:4040/api/v1/applications/$APP/streaming/statistics"   # DStreams only
```

`taskSummary` returns quantiles of task metrics for a stage; scripting `max/median` ratios from it is a cheap skew detector across all stages in CI or nightly checks.

#### Databricks specifics

- The Spark UI is accessible from the compute page and from job run pages. After a cluster terminates, Spark UI and driver logs remain available for a retention period (documented as 30 days at time of writing; verify) provided the event logs were persisted.
- Databricks adds a **Spark UI "Query Profile"** for SQL (graph with time spent per operator, rows, memory, spill, Photon coverage) and "Query History" for SQL warehouses. The Query Profile exposes Photon vs non-Photon operator coverage; non-Photon fallbacks (for example Python UDFs, some `RDD` ops) show as normal Spark nodes.
- The Spark UI "Executors" tab on Databricks loses executors that were terminated by autoscaling; the History view keeps their data.

#### Pitfalls

- `spark.ui.retainedJobs/Stages` (default 1000) and `spark.ui.retainedTasks` (default 100000), `spark.sql.ui.retainedExecutions` (default 1000), `spark.ui.dagGraph.retainedRootRDDs`: reduce on drivers with many small jobs to avoid driver heap pressure.
- If the `LiveListenerBus` queue overflows (`spark.scheduler.listenerbus.eventqueue.capacity`, default 10000), events are dropped and you will see "Dropping event from queue appStatus" in the driver log: the UI becomes inconsistent, and dynamic allocation can misbehave (it uses `executorManagement` queue).
- Cached DataFrame size in the Storage tab is updated lazily and shows only after first materialization.

---

### 3. Databricks Lakehouse Monitoring

Lakehouse Monitoring attaches a **monitor** to a Unity Catalog Delta table (managed or external table, view, materialized view, streaming table) and computes statistical profile and drift metrics on a schedule, writing them to Delta tables and generating a dashboard. (Databricks has been rebranding parts of this under "data quality monitoring / data profiling"; the API concepts below are stable but verify naming in current docs.)

```
 Monitored table  --(serverless job, refresh)-->  profile_metrics table
 (UC Delta)                                  \->  drift_metrics  table
                                              \-> auto-generated dashboard
                                              \-> (InferenceLog) model quality metrics
```

#### Monitor types

| Type | Use | Requirements |
|---|---|---|
| **Snapshot** | Whole-table statistics on each refresh; no time dimension | Any table. Each refresh scans the full table |
| **TimeSeries** | Time-windowed stats on data with a timestamp column | `timestamp_col`, `granularities` (e.g. `5 minutes`, `1 hour`, `1 day`, `1 week`, `1 month`, `1 year`). Incremental by window |
| **InferenceLog** | ML inference table: model quality (accuracy, F1, RMSE) and drift | `timestamp_col`, `model_id_col`, `prediction_col`, `problem_type` (classification/regression), optional `label_col` |

#### Output tables

Created in the specified output schema (`output_schema_name`):

- `{table}_profile_metrics`: per-column, per-window (and per-slice) statistics: count, null count, distinct count, min/max/avg/stddev/median, percentiles, data type, zero count, NaN count, string length stats, plus custom metrics. Key columns: `window`, `granularity`, `log_type` (`INPUT`/`BASELINE`), `slice_key`, `slice_value`, `column_name`.
- `{table}_drift_metrics`: window-over-window (`drift_type = CONSECUTIVE`) and baseline comparison (`drift_type = BASELINE`): `count_delta`, `avg_delta`, `percent_null_delta`, `percent_distinct_delta`, Chi-squared, KS-test, Jensen-Shannon distance, Wasserstein distance, and population stability index (check exact column names against the docs; they changed across releases).

#### Creating a monitor (Python SDK)

```python
from databricks.sdk import WorkspaceClient
from databricks.sdk.service.catalog import (
    MonitorTimeSeries, MonitorMetric, MonitorMetricType,
    MonitorCronSchedule, MonitorNotifications, MonitorDestination,
)
from pyspark.sql import types as T

w = WorkspaceClient()

custom = [
    MonitorMetric(
        type=MonitorMetricType.CUSTOM_METRIC_TYPE_AGGREGATE,
        name="revenue_per_order",
        input_columns=[":table"],            # table-level metric
        definition="SUM(revenue) / NULLIF(COUNT(DISTINCT order_id), 0)",
        output_data_type=T.StructField("o", T.DoubleType()).json(),
    ),
]

w.quality_monitors.create(
    table_name="prod.sales.orders_silver",
    assets_dir="/Workspace/Shared/lhm/orders_silver",
    output_schema_name="prod.monitoring",
    time_series=MonitorTimeSeries(timestamp_col="order_ts", granularities=["1 day"]),
    slicing_exprs=["region", "channel"],          # one slice per distinct value
    custom_metrics=custom,
    schedule=MonitorCronSchedule(
        quartz_cron_expression="0 0 3 * * ?", timezone_id="UTC"),
    notifications=MonitorNotifications(
        on_failure=MonitorDestination(email_addresses=["data-oncall@example.com"])),
)
w.quality_monitors.run_refresh(table_name="prod.sales.orders_silver")
```

Older SDK versions call this `w.lakehouse_monitors`; older Python API `databricks.lakehouse_monitoring`. Check your installed SDK.

#### Custom metric types

| Type | Computed | Example |
|---|---|---|
| `AGGREGATE` | From columns of the monitored table, per window/slice | `AVG(price * qty)` |
| `DERIVED` | From other (aggregate) metrics already in the profile table | `revenue_sum / order_count` |
| `DRIFT` | Compares aggregate/derived metric across windows or against baseline | `{{current_df}}.x - {{base_df}}.x` |

#### Querying the output

```sql
-- Null-rate spike detection on a key column, last 7 days
SELECT window.start AS day, column_name, null_count / count AS null_rate
FROM prod.monitoring.orders_silver_profile_metrics
WHERE column_name = 'customer_id'
  AND slice_key IS NULL                       -- unsliced aggregate row
  AND log_type = 'INPUT'
  AND window.start >= current_date() - INTERVAL 7 DAYS
ORDER BY day;

-- Drift vs previous window
SELECT window.start, column_name, js_distance, ks_test, percent_null_delta
FROM prod.monitoring.orders_silver_drift_metrics
WHERE drift_type = 'CONSECUTIVE' AND column_name = 'order_total'
ORDER BY window.start DESC;
```

#### Operational facts and gotchas

- Runs on serverless compute (jobs compute) and bills as serverless usage; cost scales with table size and slices x columns. Narrow with `skip_builtin_dashboard`, fewer slicing expressions, and monitoring only gold/serving tables rather than every bronze table.
- **Change Data Feed** is recommended on the monitored table so the refresh can process incrementally (for TimeSeries/InferenceLog); without it, the engine reprocesses affected windows by reading data.
- Late-arriving data into past windows: windows are recomputed when new data touches them (with CDF) or on full refresh.
- Slicing: each slice expression produces one row group per distinct value; high-cardinality slice columns multiply output size. Cap with expressions like `CASE WHEN country IN ('US','GB') THEN country ELSE 'other' END`.
- A **baseline table** (same schema, representative good period) enables `drift_type = BASELINE`.
- Alerts: build Databricks SQL Alerts on the metrics tables (Section 8) rather than relying on monitor notifications alone, which only report refresh failures.
- Not a substitute for pipeline-level expectations (DLT `EXPECT`, Delta `CHECK` constraints). Monitoring is observational, after the fact; expectations are enforcing.
- Related: **Anomaly detection / data quality monitoring** at the schema level (freshness and completeness learned from history) is a newer feature, Preview/GA status varies by release; check current docs.

---

### 4. Cluster Event Log and Spark Event Log

These are two unrelated logs with similar names.

| | Cluster event log (Databricks) | Spark event log |
|---|---|---|
| Scope | Compute resource lifecycle | One Spark application |
| Content | CREATING, RUNNING, RESIZING, NODES_LOST, ... | `SparkListenerEvent` JSON lines (jobs, stages, tasks, SQL executions) |
| Location | Compute UI "Event log" tab; REST API | `spark.eventLog.dir`; Databricks delivers to cluster log destination |
| Used for | Why did my cluster die / scale / fail to start | Reconstruct Spark UI; offline analysis of task metrics |

#### Cluster event log

Visible in the compute **Event log** tab and via `POST /api/2.1/clusters/events`. Common event types:

| Event | Meaning / debugging value |
|---|---|
| `CREATING`, `STARTING`, `RUNNING` | Lifecycle; time between `STARTING` and `RUNNING` is cold-start cost |
| `UPSIZE_COMPLETED` / `RESIZING` | Autoscaling activity, with `current_num_workers` and `target_num_workers` |
| `NODES_LOST` | Spot reclaim or instance failure; payload includes reason and instance ids |
| `DRIVER_NOT_RESPONDING`, `DRIVER_UNAVAILABLE`, `DRIVER_HEALTHY` | Driver overloaded (often GC or OOM) |
| `INIT_SCRIPTS_STARTED` / `INIT_SCRIPTS_FINISHED` | Init-script duration and failures (a common cause of start failures) |
| `SPARK_EXCEPTION` | Uncaught Spark exception during start |
| `AUTOSCALING_STATS_REPORT` | Autoscaling decision detail |
| `NODE_BLACKLISTED` / `NODE_EXCLUDED_DECOMMISSIONED` | Node excluded by Spark/Databricks health logic |
| `EDITED`, `PINNED`, `UNPINNED`, `TERMINATING` | Configuration changes and termination reason (`termination_reason.code`, e.g. `INSTANCE_UNREACHABLE`, `CLOUD_PROVIDER_LAUNCH_FAILURE`, `INACTIVITY`) |

```python
from databricks.sdk import WorkspaceClient
from databricks.sdk.service.compute import EventType
w = WorkspaceClient()

for ev in w.clusters.events(
        cluster_id="0123-456789-abcdefgh",
        event_types=[EventType.NODES_LOST, EventType.DRIVER_NOT_RESPONDING,
                     EventType.INIT_SCRIPTS_FINISHED],
        limit=50):
    print(ev.timestamp, ev.type, ev.details)
```

`system.compute.clusters` (SCD-style table of cluster configs over time) and `system.compute.node_timeline` complement the event log for fleet-level analysis.

#### Compute log delivery

Configure `cluster_log_conf` (destination `dbfs`, `s3`, or a Unity Catalog volume on supported runtimes) to persist:

```
<dest>/<cluster-id>/driver/        stdout, stderr, log4j-active.log (rolled hourly into log4j-<ts>.log.gz)
<dest>/<cluster-id>/executor/<app-id>/<executor-id>/   stderr, stdout
<dest>/<cluster-id>/eventlog/<cluster-id>/<spark-context-id>/eventlog*   Spark event log
<dest>/<cluster-id>/init_scripts/  per-node init script logs
```

Delivery is periodic (every ~5 minutes, per docs) and best-effort, so the last minutes before a hard crash can be missing. For job clusters, set it in the job's cluster spec; the path includes the cluster id which for job runs is unique per run.

#### Spark event log format

One JSON object per line. Selected events:

```
SparkListenerLogStart, SparkListenerApplicationStart/End,
SparkListenerExecutorAdded/Removed, SparkListenerJobStart/End,
SparkListenerStageSubmitted/Completed, SparkListenerTaskStart/End,
SparkListenerSQLExecutionStart/End (org.apache.spark.sql.execution.ui.*),
SparkListenerSQLAdaptiveExecutionUpdate, SparkListenerEnvironmentUpdate,
SparkListenerStageExecutorMetrics (if logStageExecutorMetrics), SparkListenerBlockManagerAdded
```

Analyse offline with Spark itself:

```python
ev = spark.read.json("s3://my-bucket/spark-events/application_1700000000000_0042*")

# Top 10 slowest tasks and their spill
(ev.where("Event = 'SparkListenerTaskEnd'")
   .select("`Stage ID`",
           F.col("`Task Info`.`Task ID`").alias("task_id"),
           (F.col("`Task Info`.`Finish Time`") - F.col("`Task Info`.`Launch Time`")).alias("dur_ms"),
           F.col("`Task Metrics`.`Disk Bytes Spilled`").alias("disk_spill"),
           F.col("`Task Metrics`.`Shuffle Read Metrics`.`Remote Bytes Read`").alias("remote_read"))
   .orderBy(F.desc("dur_ms")).limit(10).show())
```

(`from pyspark.sql import functions as F` assumed.) Event names and field spellings contain spaces, hence the backticks. The format is an internal-but-stable-in-practice contract; projects like Spark's own History Server, Sparklens, DataFlint, and Dr. Elephant rely on it.

#### Pitfalls

- `spark.eventLog.enabled=true` with an unreachable `eventLog.dir` fails app start in plain Spark.
- Event logs for streaming queries grow without bound unless rolling is enabled (and, on Databricks, long-lived streaming clusters can fill log destinations; set lifecycle rules on the bucket).
- `spark.eventLog.erasureCoding.enabled`, `spark.eventLog.overwrite`, `spark.eventLog.buffer.kb` (default 100k) are rarely needed.
- Cluster events are retained for a limited period (about 60 days per docs, verify) and the API pages results (`offset`, `limit`, `next_page`).

---

### 5. Log4j Logging in Spark

Spark 3.3+ uses **Log4j 2** (earlier: Log4j 1.x with `log4j.properties`). Spark 4.0 keeps Log4j 2 and adds optional **structured logging** (JSON).

#### Where configuration lives

| Spark version | File | Template |
|---|---|---|
| <= 3.2 | `conf/log4j.properties` | `log4j.properties.template` |
| >= 3.3 | `conf/log4j2.properties` | `log4j2.properties.template` |

```properties
# conf/log4j2.properties (Spark 3.3+)
rootLogger.level = warn
rootLogger.appenderRef.stdout.ref = console

appender.console.type = Console
appender.console.name = console
appender.console.target = SYSTEM_ERR
appender.console.layout.type = PatternLayout
appender.console.layout.pattern = %d{yy/MM/dd HH:mm:ss} %p %c{1}: %m%n%ex

# Per-package overrides
logger.myapp.name = com.mycompany.pipeline
logger.myapp.level = debug

logger.kafka.name = org.apache.kafka
logger.kafka.level = warn

# Useful targeted debug loggers
logger.shuffle.name = org.apache.spark.shuffle
logger.shuffle.level = info
logger.sched.name = org.apache.spark.scheduler.TaskSetManager
logger.sched.level = info
```

#### Passing config to driver and executors

```bash
spark-submit \
  --files log4j2-exec.properties \
  --conf "spark.driver.extraJavaOptions=-Dlog4j.configurationFile=file:/opt/conf/log4j2-driver.properties" \
  --conf "spark.executor.extraJavaOptions=-Dlog4j.configurationFile=log4j2-exec.properties" \
  app.py
```

`--files` ships the file into each executor's working directory (YARN/K8s), so the executor refers to it by bare name. In Spark 3.2 and below the property was `-Dlog4j.configuration`. This is a classic migration bug: after upgrading to 3.3+, a legacy `log4j.properties` is silently ignored.

#### Changing levels at runtime

```python
spark.sparkContext.setLogLevel("INFO")   # driver-side root logger only; resets to WARN etc. per context
# Per-logger at runtime via the JVM gateway (driver only):
log4j = spark._jvm.org.apache.logging.log4j
LogManager = log4j.LogManager
Configurator = spark._jvm.org.apache.logging.log4j.core.config.Configurator
Configurator.setLevel("org.apache.spark.sql.delta", log4j.Level.DEBUG)
```

`setLogLevel` affects only the driver JVM. Executors need configuration at launch (or code in `mapPartitions` calling `Configurator`, which is hacky). `spark.sparkContext.setLogLevel` overrides `log4j2.properties` root level for the rest of the session.

#### Application logging from PySpark

- Driver code: use Python `logging`; stdout/stderr go to the driver log. To merge with the JVM log use the log4j gateway: `logger = spark._jvm.org.apache.logging.log4j.LogManager.getLogger("my.app")`.
- Executor-side Python (UDFs, `mapInPandas`): Python `logging` writes to the Python worker's stderr, which the JVM executor forwards to its stderr file. These appear in the executor stderr in Spark UI / delivered logs, not in the driver log. Python worker logs are not captured through log4j.
- Spark 4.0 adds a Python worker logging facility for UDFs in some configurations (check docs; not universal).

#### Spark 4.0 structured logging

```properties
# Spark 4.0: JSON layout using the bundled template
# cp conf/log4j2-json-layout.properties.template conf/log4j2.properties
spark.log.structuredLogging.enabled=true   # default true in 4.0 when using the JSON template; false uses classic patterns
```

With structured logging, each line is a JSON object with `ts`, `level`, `msg`, `context` (MDC keys such as `task_name`, `app_id`, `executor_id`, `query_id`), `logger`, and `exception` fields. Query them with Spark: `spark.read.json("driver-logs/*.json")`. Mind: the exact property names and template files are 4.0-specific; verify in the 4.0 docs for your build.

#### Databricks specifics

- You cannot edit log4j files on serverless compute. On classic compute, an init script can overwrite `/databricks/spark/dbconf/log4j/driver/log4j.properties` and `.../executor/log4j.properties` (DBR 11 and earlier, Log4j 1.x format; DBR 12+/13+ moved to Log4j 2 at `log4j2.xml`/`log4j2.properties`; verify path for your DBR).
- Custom appenders (e.g. Log Analytics, Datadog, Splunk) are the standard way to push to a SIEM. Azure: the `spark-monitoring` library (Log Analytics) is legacy and not supported on DBR 11.0+; use Azure Monitor agent or OpenTelemetry-based exporters instead.
- `dbutils.notebook` / `print` output goes to the notebook; driver stdout goes to the driver log tab. Use log delivery for persistence.
- Always keep PII out of logs: `df.show()` or exception messages with row values land in logs and event logs (SQL text and plan descriptions are in the event log too). Set `spark.sql.redaction.string.regex` / `spark.redaction.regex` (default `(?i)secret|password|token|access[.]key` for config values) to redact in UI/logs; `spark.sql.redaction.options.regex` for data source options.

#### Pitfalls

- `rootLogger.level = debug` in production on the driver creates GBs of logs and measurably slows scheduling.
- Log4j 1.x configs (`log4j.rootCategory`) do nothing on Spark 3.3+.
- Executor logs on YARN/K8s vanish with the container unless log aggregation / log shipping is configured.
- Logging inside a `map` over billions of rows is a throughput killer; log aggregated counters instead.

---

### 6. Audit Logs in Databricks

Two audit surfaces exist: the legacy workspace/account **audit log delivery** (JSON to cloud storage) and the **`system.access.audit`** system table (the recommended query path).

#### Audit log service and event model

Each event has a `serviceName` and `actionName`, plus identity, request, and response information. Common services:

| serviceName | Examples of actionName |
|---|---|
| `unityCatalog` | `getTable`, `createTable`, `deleteTable`, `generateTemporaryTableCredential`, `getPermissions`, `updatePermissions`, `getCatalog`, `createVolume` |
| `accounts` | `login`, `logout`, `createUser`, `addPrincipalToGroup`, `changeAccountOwner` |
| `clusters` | `create`, `edit`, `delete`, `permanentDelete`, `changeClusterAcl` |
| `jobs` | `create`, `runNow`, `runFailed`, `delete`, `changeJobAcl` |
| `notebook` | `runCommand`, `attachNotebook`, `downloadResult`, `exportNotebook` |
| `secrets` | `getSecret`, `putSecret`, `listSecrets` |
| `sqlPermissions` | legacy table ACL `grantPermission`, `denyPermission` |
| `deltaSharing` | `deltaSharingQueryTable`, `deltaSharingListShares` |
| `databrickssql` | `commandSubmit`, `commandFinish` |
| `filesystem`, `dbfs`, `repos`, `workspace`, `mlflowAcledArtifact`, `serverlessRealTimeInference` ... | ... |

#### `system.access.audit`

Account-level, retained for a documented period (365 days at time of writing; verify). Requires a metastore admin or account admin to grant `SELECT` on the `system.access` schema (system schemas must be **enabled** per metastore via the system schemas API: `PUT /api/2.0/unity-catalog/metastores/{id}/systemschemas/access`).

Key columns: `event_time`, `event_date`, `workspace_id`, `service_name`, `action_name`, `user_identity` (struct: `email`, `subject_name`), `source_ip_address`, `user_agent`, `request_params` (map<string,string>), `response` (struct: `status_code`, `error_message`, `result`), `audit_level` (`WORKSPACE_LEVEL` or `ACCOUNT_LEVEL`), `account_id`, `event_id`, `request_id`, `session_id`, `identity_metadata` (`run_by`, `run_as`).

```sql
-- Who read a sensitive table in the last 30 days?
SELECT event_time, user_identity.email, action_name,
       request_params['full_name_arg'] AS table_name, source_ip_address
FROM system.access.audit
WHERE event_date >= current_date() - INTERVAL 30 DAYS
  AND service_name = 'unityCatalog'
  AND action_name IN ('getTable', 'generateTemporaryTableCredential')
  AND request_params['full_name_arg'] = 'prod.hr.salaries'
ORDER BY event_time DESC;

-- Failed authorization attempts (potential probing)
SELECT user_identity.email, action_name, response.error_message, count(*) AS n
FROM system.access.audit
WHERE event_date >= current_date() - INTERVAL 7 DAYS
  AND response.status_code IN (401, 403)
GROUP BY ALL
ORDER BY n DESC;

-- Permission changes (who granted what)
SELECT event_time, user_identity.email, request_params
FROM system.access.audit
WHERE service_name = 'unityCatalog' AND action_name = 'updatePermissions'
ORDER BY event_time DESC LIMIT 100;
```

Related system tables for forensics: `system.access.table_lineage`, `system.access.column_lineage`, `system.access.workspaces_latest`, `system.access.outbound_network` (denials of serverless egress, where available), `system.access.clean_room_events`, `system.query.history` (statement text, user, duration; may be restricted).

#### Verbose audit logs

Workspace setting **Verbose audit logs** (off by default) adds `notebook.runCommand` events with command text and `databrickssql.commandSubmit` with SQL text. Needed for many compliance regimes but means sensitive literals in SQL land in the audit log, so restrict access to the audit data.

#### Audit log delivery (legacy path, still used)

Configured per account via the Log Delivery API: JSON files delivered to an S3 bucket (AWS) or via diagnostic settings (Azure: Azure Monitor diagnostic logs to Log Analytics / Storage / Event Hub). Delivery latency is typically up to ~15 minutes with files partitioned by date. Ingest with Auto Loader:

```python
audit_raw = (spark.readStream.format("cloudFiles")
    .option("cloudFiles.format", "json")
    .option("cloudFiles.inferColumnTypes", "true")
    .load("s3://audit-delivery/audit-logs/"))
(audit_raw.writeStream
    .option("checkpointLocation", "s3://lake/_chk/audit_bronze")
    .trigger(availableNow=True)
    .toTable("security.audit.bronze"))
```

#### Pitfalls

- `request_params` is a string map: nested payloads are JSON strings; parse with `from_json`.
- Table access events are recorded when credentials are vended or metadata is read (`getTable`, `generateTemporaryTableCredential`), not per query row. For query-level detail join with `system.query.history` using `statement_id` / session identifiers.
- Event latency: system tables are updated with minutes-to-hours latency; do not build real-time alerting only from them (use the delivery path to a SIEM for near-real-time).
- Audit tables are account-wide: a workspace admin cannot see them unless granted.
- Retention beyond the system-table window needs your own copy: schedule an incremental `INSERT INTO ... SELECT` into an archive table with `event_time > max(event_time)`.

---

### 7. Cost Monitoring

#### Cost model recap

```
Total cost  =  Databricks cost (DBUs x $/DBU by SKU)  +  Cloud cost (VMs, disks, IPs, storage, egress)
Serverless  =  Databricks bills a bundled DBU rate (cloud cost included)
```

DBU rate depends on workload SKU (Jobs Compute, All-Purpose, SQL Classic/Pro/Serverless, DLT tiers, Model Serving, Serverless Jobs, ...), plan/tier and Photon (Photon-enabled instances consume DBUs at a higher multiplier but typically reduce runtime).

#### Tags and attribution

Tag hierarchy (later wins on conflicts for the same key in some contexts; check precedence in docs): **default tags** (`Vendor`, `Creator`, `ClusterName`, `ClusterId`, `JobId`, `RunName`, `PipelineId`...), **workspace tags**, **compute-policy tags**, **cluster/pool custom tags**. Tags propagate to cloud resources (VMs, disks) so they appear in AWS Cost Explorer / Azure Cost Management, and to `system.billing.usage.custom_tags`.

Enforce tags with a compute policy:

```json
{
  "custom_tags.cost_center": { "type": "regex", "pattern": "^CC-[0-9]{4}$" },
  "custom_tags.team":        { "type": "allowlist", "values": ["ingest", "analytics", "ml"] }
}
```

Serverless uses **budget policies** (serverless budget policies assign tags to serverless usage by principal) because there are no clusters to tag; verify availability for your workload types.

#### `system.billing`

| Table | Purpose |
|---|---|
| `system.billing.usage` | One row per usage record (hourly granularity per resource): `usage_quantity` (DBUs), `sku_name`, `usage_unit`, `usage_metadata` (struct: `cluster_id`, `job_id`, `job_run_id`, `warehouse_id`, `notebook_id`, `dlt_pipeline_id`, `endpoint_name`, ...), `custom_tags`, `identity_metadata`, `billing_origin_product`, `usage_date`, `record_type` (`ORIGINAL`, `RETRACTION`, `RESTATEMENT`) |
| `system.billing.list_prices` | List price per SKU over time (`pricing.default`), join on `sku_name` and validity window |

```sql
-- Daily list-price cost by team and product, last 30 days
SELECT u.usage_date,
       u.custom_tags['team']                              AS team,
       u.billing_origin_product                           AS product,
       SUM(u.usage_quantity * p.pricing.default)          AS list_cost_usd
FROM system.billing.usage u
JOIN system.billing.list_prices p
  ON u.sku_name = p.sku_name
 AND u.usage_start_time >= p.price_start_time
 AND (p.price_end_time IS NULL OR u.usage_end_time <= p.price_end_time)
WHERE u.usage_date >= current_date() - INTERVAL 30 DAYS
GROUP BY ALL
ORDER BY list_cost_usd DESC;

-- Cost per job (top 20), correctly netting corrections
SELECT usage_metadata.job_id,
       SUM(usage_quantity) AS dbus   -- RETRACTION rows carry negative quantities, so a plain SUM nets them
FROM system.billing.usage
WHERE usage_date >= current_date() - INTERVAL 30 DAYS
  AND usage_metadata.job_id IS NOT NULL
GROUP BY 1 ORDER BY dbus DESC LIMIT 20;
```

List price is not your negotiated rate. For actual cloud VM costs, combine with cloud billing exports (AWS CUR, Azure cost export) joined on tags (`ClusterId`).

#### Anomaly and efficiency detection

```sql
-- Day-over-day DBU anomaly: >50% above trailing 14-day mean for a job
WITH d AS (
  SELECT usage_date, usage_metadata.job_id AS job_id, SUM(usage_quantity) AS dbus
  FROM system.billing.usage
  WHERE usage_metadata.job_id IS NOT NULL AND usage_date >= current_date() - INTERVAL 30 DAYS
  GROUP BY 1, 2),
w AS (
  SELECT *, AVG(dbus) OVER (PARTITION BY job_id ORDER BY usage_date
                            ROWS BETWEEN 14 PRECEDING AND 1 PRECEDING) AS trailing_avg
  FROM d)
SELECT * FROM w WHERE trailing_avg IS NOT NULL AND dbus > 1.5 * trailing_avg
ORDER BY usage_date DESC;
```

Right-sizing: `system.compute.node_timeline` gives per-node CPU/memory utilization; clusters with p95 CPU < 30% and memory < 40% are downsizing candidates. The "Budgets" feature (account console) alerts when spend crosses thresholds (budget scoped by tags/workspace).

#### Levers (what actually reduces spend)

1. Jobs compute instead of all-purpose for scheduled work (large price difference per DBU).
2. Auto-termination on all-purpose (`autotermination_minutes`, enforce with policy); SQL warehouse `auto_stop_mins`.
3. Spot / fleet instances for workers (not driver); instance pools to cut start time.
4. Photon where >~2x speedup on SQL/DataFrame-heavy workloads (measure; Python UDF-heavy jobs gain nothing).
5. Fix skew/spill; cut data scanned (liquid clustering, partition pruning, predictive optimization).
6. Autoscaling bounds (min workers not too high; for streaming consider Lakeflow/DLT enhanced autoscaling).
7. Shut down idle serverless/streaming endpoints; scale-to-zero for model serving.

#### Pitfalls

- Records of `RETRACTION` type must be aggregated, not filtered out; filtering `record_type = 'ORIGINAL'` overstates cost.
- Untagged usage: report a "tag coverage" metric and fail policy compliance.
- Pool-backed clusters: idle pool instances cost cloud VM money without DBUs; tag the pool.
- `usage_date` is UTC.

---

### 8. SLA Alerting

#### Layers of alerting

```
 Task-level:    retries, timeout, on_failure / on_duration_warning notifications
 Job-level:     health rules (RUN_DURATION_SECONDS, STREAMING_BACKLOG_*), notifications
 Data-level:    DLT/Delta expectations, Lakehouse Monitoring, SQL alerts on freshness
 Platform-level: system tables + SQL alerts, cloud monitors (CloudWatch / Azure Monitor)
```

#### Job notifications and health rules (Jobs API 2.1)

```json
{
  "name": "orders_gold_daily",
  "email_notifications": {
    "on_failure": ["oncall@example.com"],
    "on_duration_warning_threshold_exceeded": ["oncall@example.com"],
    "no_alert_for_skipped_runs": true
  },
  "webhook_notifications": {
    "on_failure": [{ "id": "<notification-destination-id>" }]
  },
  "health": {
    "rules": [
      { "metric": "RUN_DURATION_SECONDS", "op": "GREATER_THAN", "value": 3600 }
    ]
  },
  "timeout_seconds": 7200,
  "max_concurrent_runs": 1
}
```

- `RUN_DURATION_SECONDS` rule triggers the "duration warning" notification without killing the run; `timeout_seconds` is the hard kill. Use both: warning at SLA, timeout at 2x.
- Streaming health metrics: `STREAMING_BACKLOG_BYTES`, `STREAMING_BACKLOG_RECORDS`, `STREAMING_BACKLOG_SECONDS`, `STREAMING_BACKLOG_FILES` (supported for specific sources such as Kafka, Auto Loader, Delta; verify support matrix).
- Notification destinations (Slack, Teams, PagerDuty, generic webhook) are workspace-admin-defined; reference them by id.
- Per-task notifications override job-level; `on_start`, `on_success`, `on_failure`, `on_streaming_backlog_exceeded`.
- A job with `max_concurrent_runs=1` whose previous run overruns will **skip** the next scheduled run: set `no_alert_for_skipped_runs=false` if skipped runs breach SLA.

#### Freshness / latency alerts as SQL

Databricks SQL Alerts run a query on a schedule and compare the first row's value against a threshold; notify via email or destinations.

```sql
-- Alert: gold table stale for more than 2 hours (threshold: stale_minutes > 120)
SELECT timestampdiff(MINUTE, max(order_ts), current_timestamp()) AS stale_minutes
FROM prod.sales.orders_gold;

-- Alert: any job with failed runs in last hour
SELECT count(*) AS failures
FROM system.lakeflow.job_run_timeline
WHERE result_state IN ('FAILED', 'ERROR', 'TIMED_OUT')
  AND period_end_time >= current_timestamp() - INTERVAL 1 HOUR;
```

Freshness based on `max(event_ts)` is data-time; for arrival-time use `DESCRIBE HISTORY` / `_metadata.file_modification_time` or the Delta log commit timestamp (`DESCRIBE HISTORY t LIMIT 1` -> `timestamp`). Choose according to the SLA wording ("data complete through 06:00" vs "pipeline finished by 06:00").

Job observability system tables (names under `system.lakeflow`; Databricks renamed Workflows to Lakeflow Jobs): `jobs`, `job_tasks`, `job_run_timeline`, `job_task_run_timeline`, `pipelines`, `pipeline_update_timeline`. Use `job_run_timeline` for p50/p95 duration trend and SLA breach reports.

```sql
SELECT job_id,
       percentile(unix_timestamp(period_end_time) - unix_timestamp(period_start_time), 0.95) AS p95_sec
FROM system.lakeflow.job_run_timeline
WHERE period_start_time >= current_date() - INTERVAL 30 DAYS AND result_state = 'SUCCEEDED'
GROUP BY job_id;
```

(`job_run_timeline` rows are time slices per run, possibly split at hourly boundaries; aggregate per `run_id` first for exact run durations.)

#### Streaming alerting via listener

```python
from pyspark.sql.streaming import StreamingQueryListener
import json, requests

class SlaListener(StreamingQueryListener):
    def onQueryStarted(self, event): pass
    def onQueryIdle(self, event): pass
    def onQueryProgress(self, event):
        p = event.progress
        # inputRowsPerSecond / processedRowsPerSecond may be None on empty batches
        lag_ratio = (p.inputRowsPerSecond or 0) / max(p.processedRowsPerSecond or 1e-9, 1e-9)
        if lag_ratio > 1.2 or p.batchId and p.durationMs.get("triggerExecution", 0) > 60_000:
            requests.post("https://hooks.example.com/alert", timeout=5,
                          data=json.dumps({"query": p.name, "batch": p.batchId, "lag_ratio": lag_ratio}))
    def onQueryTerminated(self, event):
        if event.exception:
            requests.post("https://hooks.example.com/alert", timeout=5,
                          data=json.dumps({"query_id": str(event.id), "error": event.exception}))

spark.streams.addListener(SlaListener())
```

PySpark listeners (3.4+; `onQueryIdle` required from 3.5) run on the driver in a separate thread; keep handlers fast and non-blocking.

#### Pitfalls

- Alerts that only fire on "failed" miss a job that hangs: always configure duration warnings and timeouts.
- Email-only paging does not wake anyone; route to PagerDuty/Opsgenie via destinations.
- An alert query using `current_timestamp()` against a stopped warehouse wakes it (cost) and may fail on cold start; use serverless warehouses for alerts.
- Silenced retries: an on_failure fires only after retries exhaust; for flapping detection, track retry count from `job_run_timeline` or `on_failure` at task level with `retry_on_timeout`.

---

### 9. Lineage Tracking

Unity Catalog captures **runtime lineage** automatically from queries run on UC-enabled compute (SQL warehouses, clusters in standard/dedicated access mode, DLT, serverless). No instrumentation required.

#### What is captured

- **Table-level** and **column-level** lineage for operations in SQL, DataFrame APIs (Python, Scala, R), including `CREATE TABLE AS`, `INSERT`, `MERGE`, `COPY INTO`, DLT/Lakeflow pipelines.
- **Non-table entities**: notebooks, jobs, workflows, dashboards, queries, pipelines, ML models, and **external locations/paths** (for reading from cloud paths). Table to model lineage appears when registered with UC and logged via MLflow with feature/table inputs.
- **Granularity limits**: lineage is about 1 year of retention (check docs), visible in Catalog Explorer lineage graph; permissions apply: you see only objects you can access (others shown as "hidden").
- Not captured: operations through non-UC compute (e.g. no-isolation shared clusters, legacy), RDD-level operations that bypass the DataFrame/SQL plan, reads via JDBC federation sources (shown as external), lineage across metastores in different regions (limited), some functions/UDF internals, and column lineage through opaque operations (UDF output columns often link to all input columns or only the table level).

#### Querying lineage via system tables

```sql
-- Downstream impact of dropping a column: which tables derive from raw.orders.customer_email?
SELECT target_table_full_name, target_column_name, event_time, entity_type, entity_id
FROM system.access.column_lineage
WHERE source_table_full_name = 'prod.raw.orders'
  AND source_column_name = 'customer_email'
  AND target_table_full_name IS NOT NULL
ORDER BY event_time DESC;

-- Upstream sources of a gold table (table-level)
SELECT DISTINCT source_table_full_name, source_type
FROM system.access.table_lineage
WHERE target_table_full_name = 'prod.sales.orders_gold'
  AND event_date >= current_date() - INTERVAL 90 DAYS;
```

Key columns in `table_lineage`/`column_lineage`: `source_table_full_name`, `source_type` (TABLE, VIEW, PATH, STREAMING_TABLE, ...), `target_*`, `entity_type` (NOTEBOOK, JOB, PIPELINE, DBSQL_QUERY, ...), `entity_id`, `entity_run_id`, `created_by`, `event_time`, `event_date`.

REST: `GET /api/2.0/lineage-tracking/table-lineage` and `.../column-lineage` (public preview/GA depending on release; verify).

#### Practical uses

1. **Impact analysis** before schema changes (column-lineage query above).
2. **PII propagation**: tag source columns (`ALTER TABLE ... ALTER COLUMN ... SET TAGS ('pii'='email')`), then walk column lineage to find derived columns that need the same masking.
3. **Root-cause**: when a gold metric is wrong, walk upstream to find which job last wrote each source (via `entity_id` + `system.lakeflow.jobs`).
4. **Deprecation**: find tables with no downstream readers in 90 days and no queries in `system.query.history`.
5. **Compliance**: DSAR/erasure requests; locate where an identifier column flows.

#### External lineage and OpenLineage

Spark itself has no built-in lineage, but the **OpenLineage Spark integration** (`io.openlineage:openlineage-spark`, a `SparkListener`) emits dataset-level and column-level lineage events to Marquez/DataHub/Atlan/Purview-type consumers. Databricks also supports **external lineage metadata** (registering external systems and relationships in UC, in Preview) so that non-Databricks upstream/downstream assets appear in the graph. For Spark outside UC use OpenLineage:

```bash
spark-submit \
  --packages io.openlineage:openlineage-spark_2.12:<version> \
  --conf spark.extraListeners=io.openlineage.spark.agent.OpenLineageSparkListener \
  --conf spark.openlineage.transport.type=http \
  --conf spark.openlineage.transport.url=http://marquez:5000 \
  --conf spark.openlineage.namespace=prod-batch \
  app.py
```

(Property names for the OpenLineage transport have changed across versions, e.g. `spark.openlineage.transport.*` in 1.x vs older `spark.openlineage.url`; consult its docs for your pinned version.)

#### Pitfalls

- Lineage reflects what **ran**, not what is declared: a table with a quarterly job shows lineage only after the job has run within the retention window.
- Views: lineage goes through the view to underlying tables for column lineage in most cases; dynamic views with masking functions can obscure it.
- `INSERT OVERWRITE`/`MERGE` column lineage links the columns used in the expression; a MERGE condition's columns are not "data lineage" but may be shown as dependencies depending on version.
- Lineage visibility is permission-filtered; a data steward needs `BROWSE`/`SELECT` on objects to see the full graph.

---

### 10. Observability with OpenTelemetry and Databricks

#### Three pillars mapped to Spark

| Signal | Spark/Databricks source | Standard export path |
|---|---|---|
| Metrics | Dropwizard registry, `ExecutorMetrics`, StreamingQueryListener, system tables | Prometheus scrape / JMX exporter -> OTel Collector `prometheus` receiver; or Dropwizard->OTel bridge |
| Logs | Log4j 2 (driver/executor), stdout/stderr of Python workers | Log4j2 OTel appender (`opentelemetry-log4j-appender-2.17`), or file-tail via Collector `filelog` receiver |
| Traces | No native distributed tracing in Spark; application-level spans around jobs/batches; Spark Connect and Databricks Jobs `run_id` as correlation key | OTel SDK in driver code, OTLP exporter to Collector |

Spark does not emit OTel natively as of 3.5/4.0. Approaches:

1. **Java agent auto-instrumentation** (`-javaagent:opentelemetry-javaagent.jar`) via `spark.driver.extraJavaOptions` / `spark.executor.extraJavaOptions`: instruments JDBC, HTTP clients, Kafka clients, and can export JVM metrics. It does not understand Spark stages as spans; use it for downstream calls (Kafka, JDBC, REST) rather than Spark internals. Check agent compatibility with your Java version and ensure it does not break Spark's classloading (test).
2. **Listener-based spans**: implement a `SparkListener` / `QueryExecutionListener` / `StreamingQueryListener` to convert job, stage, and batch events into spans and metrics.
3. **Collector sidecar/daemon per node** via init script: scrape JMX/Prometheus ports and tail log files, ship to the backend (Grafana Tempo/Loki/Mimir, Datadog, Honeycomb, New Relic, Azure Monitor).

```python
# Driver-side tracing around pipeline stages with trace context propagated to a run_id attribute
from opentelemetry import trace
from opentelemetry.sdk.resources import Resource
from opentelemetry.sdk.trace import TracerProvider
from opentelemetry.sdk.trace.export import BatchSpanProcessor
from opentelemetry.exporter.otlp.proto.grpc.trace_exporter import OTLPSpanExporter

resource = Resource.create({
    "service.name": "orders-pipeline",
    "deployment.environment": "prod",
    "databricks.job_id": dbutils.widgets.get("job_id"),
    "databricks.run_id": dbutils.widgets.get("run_id"),
})
provider = TracerProvider(resource=resource)
provider.add_span_processor(BatchSpanProcessor(OTLPSpanExporter(endpoint="http://otel-collector:4317")))
trace.set_tracer_provider(provider)
tracer = trace.get_tracer(__name__)

with tracer.start_as_current_span("silver_merge") as span:
    n = spark.table("bronze.orders").count()
    span.set_attribute("rows.in", n)
    # ... MERGE ...
```

Pass `{{job.id}}` and `{{job.run_id}}` (dynamic value references) into job parameters to correlate spans with Databricks runs. Always `provider.shutdown()` / `force_flush()` at the end, otherwise batch exporters lose the final spans when a job cluster terminates.

#### SparkListener-to-OTel metrics sketch

```python
from pyspark.sql.streaming import StreamingQueryListener
from opentelemetry import metrics
meter = metrics.get_meter("spark.streaming")
rows = meter.create_counter("stream.input_rows")
lat  = meter.create_histogram("stream.batch_duration_ms")

class OtelListener(StreamingQueryListener):
    def onQueryStarted(self, e): pass
    def onQueryIdle(self, e): pass
    def onQueryTerminated(self, e): pass
    def onQueryProgress(self, e):
        p = e.progress
        attrs = {"query": p.name or "unnamed"}
        rows.add(p.numInputRows, attrs)
        lat.record(p.batchDuration, attrs)
spark.streams.addListener(OtelListener())
```

#### Databricks specifics

- Serverless compute: no init scripts, no javaagents, no custom log4j. Observability is via system tables, query history, jobs run output, and `StreamingQueryListener`/Python in your code. Egress controls (network policies) may block your OTLP endpoint; allow-list it.
- Classic compute: init scripts install collectors/agents; secrets pulled from secret scopes into environment variables for API keys. Use cluster-scoped, not global, init scripts; store scripts in UC volumes or workspace files (DBFS init scripts are deprecated).
- Built-in options often suffice: **Query Profile**, **Spark UI**, **system tables**, **job run pages**, **SQL alerts**; reach for OTel when you need cross-system traces (Kafka producer -> Spark -> API) or one vendor backend.
- Delta Live Tables / Lakeflow pipelines expose an **event log** table (`event_log(TABLE(...))` or the pipeline's event log) with `flow_progress`, `data_quality`, `update_progress`, and cluster resources events: another native observability source you can query via SQL.

```sql
SELECT timestamp, details:flow_progress.metrics.num_output_rows AS rows_out,
       details:flow_progress.data_quality.expectations AS expectations
FROM event_log(TABLE(prod.etl.orders_silver))
WHERE event_type = 'flow_progress'
ORDER BY timestamp DESC;
```

#### Pitfalls

- High-cardinality attributes (task id, partition id, file path) as metric labels destroy backends; keep them in traces/logs only.
- Per-row tracing is wrong for Spark; trace at batch/stage/job granularity.
- Executors are distributed JVMs/Python workers: context propagation via closures is not automatic; send the trace id as a broadcast variable or column value if you must correlate.
- Clock skew across nodes confuses trace ordering; rely on the Collector's timestamping where possible.

---

## Deep-dive Q&A

**Q1 (Intermediate). Why is the default `spark.metrics.namespace` a problem for Graphite/Prometheus dashboards, and what do you set instead?**

The default is `${spark.app.id}`, e.g. `application_1700000000000_0042` or `app-20240101120000-0001`. Every run prefixes metrics with a new id, so each run creates a brand-new series tree, and dashboards keyed on a fixed name break. Set `spark.metrics.namespace=${spark.app.name}` (or a literal), and keep a distinct `spark.app.name` per pipeline. For executors, the executor id is still part of the name; aggregate in the backend. Note that `spark.metrics.namespace` accepts a Spark config reference.

**Q2 (Intermediate). Where do you look first to distinguish data skew from under-provisioning in the Stages tab?**

Task Summary Metrics quantiles. Skew: Max Duration/Shuffle Read Size is far above the 75th percentile (for example Median 2 s, Max 8 min; Max shuffle read 5 GB vs median 80 MB). Under-provisioning: all quantiles are uniformly high, with high GC time and spill across all tasks. Also check the "Scheduler Delay" (slot starvation) and the number of tasks versus total cores (`spark.default.parallelism`, `spark.sql.shuffle.partitions`). Programmatically: `GET /api/v1/applications/<app>/stages/<id>/<attempt>/taskSummary?quantiles=0.5,1.0` and compute max/median.

**Q3 (Advanced). The Spark UI shows 0 running tasks while the driver log says "Dropping event from queue appStatus". What happened and what are the consequences?**

`LiveListenerBus` has bounded per-listener queues (`spark.scheduler.listenerbus.eventqueue.capacity`, default 10000; queue-specific `spark.scheduler.listenerbus.eventqueue.appStatus.capacity`). When the listener processing the `appStatus` queue (UI store) is slower than event production (many tiny tasks, huge task counts, heavy SQL plans), events are dropped. Consequences: UI shows stale or inconsistent state (tasks "running" forever, missing stages), event logs miss events (History Server shows wrong data), and the `executorManagement` queue dropping events can confuse dynamic allocation. Does not affect actual job correctness. Mitigations: raise capacity (costs driver heap), reduce task counts (coalesce partitions, larger input splits), reduce `spark.ui.retained*`, remove slow custom listeners, and fix the heavy listener (offload work to another thread).

**Q4 (Intermediate). What is the difference between `spark.eventLog.enabled` and the Databricks cluster log delivery, and how do you inspect a job after the cluster is terminated?**

`spark.eventLog.*` writes the Spark event log (used to reconstruct the Spark UI); Databricks always manages this for the Spark UI of job runs (viewable for terminated clusters for a retention period). Cluster log delivery (`cluster_log_conf`) copies driver logs (stdout/stderr/log4j), executor logs, init-script logs and event logs to your own storage on an interval, for retention beyond Databricks' window and for ingestion into SIEM. For a terminated cluster: Spark UI link on the job run page (event log replay), driver logs tab, the cluster event log (lifecycle events), then delivered logs for anything older.

**Q5 (Advanced). A streaming job on a long-lived cluster slowly leaks driver memory. Which monitoring signals help, and what are common causes?**

Signals: driver `jvm.heap.used` trend (metrics sink/Metrics tab), old-gen GC time rising, `LiveListenerBus` queue sizes, Spark UI retained objects. Common causes: (1) `spark.ui.retained*` / `spark.sql.ui.retainedExecutions` / `spark.sql.streaming.numRecentProgressUpdates` (default 100) / `spark.sql.streaming.ui.retainedProgressUpdates` (default 100) combined with huge plans; (2) a non-rolling event log buffer; (3) the `StreamingQueryListener` accumulating data; (4) driver-side `collect()`/`toPandas` in `foreachBatch`; (5) many short-lived `spark.sql` temp views or cached DataFrames never unpersisted (check Storage tab); (6) Python-side leaks in the driver notebook. Diagnose with `jmap -histo`, heap dump (Executors tab > Driver > Heap Histogram link in some builds), or async-profiler allocation mode (Module 15).

**Q6 (Intermediate). Why can an executor's `jvmGCTime` be low while the container is OOM-killed?**

Container (YARN/K8s/cgroup) limit = heap + `spark.executor.memoryOverhead` (default `max(384MB, 0.10 * executorMemory)`; 0.10 for JVM, 0.40 for PySpark/non-JVM jobs on K8s by `spark.kubernetes.memoryOverheadFactor`) + `spark.executor.pyspark.memory` + off-heap. The kill is triggered by RSS growth outside the heap: Python workers (Pandas UDF/Arrow batches), direct buffers (Netty shuffle), off-heap Tungsten, native libraries. GC metrics only cover the heap. Use `ProcessTreeJVMRSSMemory`, `ProcessTreePythonRSSMemory` (needs `spark.executor.processTreeMetrics.enabled=true`) and `DirectPoolMemory` metrics; raise `memoryOverhead`, shrink `spark.sql.execution.arrow.maxRecordsPerBatch` (default 10000), or set `spark.executor.pyspark.memory`.

**Q7 (Advanced). How would you detect schema/volume drift on a Gold table automatically, and why is Lakehouse Monitoring not a replacement for expectations?**

Lakehouse Monitoring computes post-hoc statistics (null rate, distinct count, quantiles, distribution distance metrics) per window/slice and compares to previous window or baseline, writing to `_profile_metrics` and `_drift_metrics`. Add a SQL Alert on `percent_null_delta`, `js_distance`, row-count `count_delta`. It is detective and statistical: data already landed and may have been consumed. Expectations (`CONSTRAINT ... EXPECT ... ON VIOLATION DROP ROW | FAIL UPDATE`, Delta `CHECK` constraints) are preventive and row-level deterministic. Use expectations for invariants (non-null keys, ranges), monitoring for distributional change you cannot enumerate in advance.

**Q8 (Intermediate). Write a query to find the top 10 most expensive jobs this month, and explain what can make it wrong.**

```sql
SELECT usage_metadata.job_id, sum(u.usage_quantity * p.pricing.default) AS usd
FROM system.billing.usage u
JOIN system.billing.list_prices p
  ON u.sku_name = p.sku_name AND u.usage_start_time >= p.price_start_time
 AND (p.price_end_time IS NULL OR u.usage_end_time <= p.price_end_time)
WHERE u.usage_date >= date_trunc('month', current_date())
  AND usage_metadata.job_id IS NOT NULL
GROUP BY 1 ORDER BY usd DESC LIMIT 10;
```

Wrong when: you filter out `RETRACTION`/`RESTATEMENT` records (must net them); you use list price instead of your contract; job runs on all-purpose clusters (job_id null; usage attributes to the cluster, not the job); cloud VM costs are excluded; pool/idle cost not attributed; price validity window joins double count if `price_end_time` boundaries straddle a usage hour (use `usage_end_time <=` carefully).

**Q9 (Advanced). Explain what shows up in `system.access.audit` when a user runs `SELECT * FROM prod.hr.salaries` in a SQL warehouse, and what does not.**

You see `unityCatalog` events: `getTable` (metadata, with `full_name_arg`), possibly `getCatalog`/`getSchema`, and `generateTemporaryTableCredential` (the engine fetching scoped storage credentials, with `table_full_name` and `operation` READ). Also `databrickssql.commandSubmit/commandFinish` (SQL text only with verbose audit logs). You do not get rows read, row counts, or per-file reads. For query text, duration, rows read, join with `system.query.history` by `statement_id`/ user/time. For column-level access, `system.access.column_lineage` records reads only when data flows into a target; read-only queries are recorded with entity type (e.g. `DBSQL_QUERY`) in lineage in some cases.

**Q10 (Intermediate). `sc.setLogLevel("DEBUG")` worked on the driver but executor logs remain at WARN. Why?**

`setLogLevel` mutates the driver JVM's logger context only. Executors load their log config at JVM start from `-Dlog4j.configurationFile` (3.3+) or the default `log4j2.properties` in their classpath. Provide a file via `--files` and `spark.executor.extraJavaOptions`. On Databricks use an init script for classic compute.

**Q11 (Advanced). The History Server takes ten minutes to open a 40 GB event log and sometimes OOMs. What do you do?**

Enable rolling event logs (`spark.eventLog.rolling.enabled=true`, `maxFileSize`) so the History Server compacts (`spark.history.fs.eventLog.rolling.maxFilesToRetain`); enable disk-backed store (`spark.history.store.path`) and hybrid store (`spark.history.store.hybridStore.enabled`); raise History Server heap (`SPARK_DAEMON_MEMORY`); reduce events at the source (fewer, larger tasks; `spark.eventLog.logBlockUpdates.enabled=false`, the default; disable `logStageExecutorMetrics` if not needed); consider `spark.eventLog.compress=true` (zstd/lz4 via `spark.eventLog.compression.codec`). Alternative: analyze with Spark directly on the JSON (Section 4).

**Q12 (Intermediate). What is the difference between `RUN_DURATION_SECONDS` health rule and `timeout_seconds` on a Databricks job?**

The health rule only emits a notification/alert (duration warning) when exceeded; the run continues. `timeout_seconds` cancels the run when exceeded (run ends `TIMED_OUT`). Use health rule at the SLA threshold for early warning and timeout at a hard ceiling to bound cost and unblock the schedule (`max_concurrent_runs=1` would skip subsequent triggers otherwise).

**Q13 (Advanced). How would you build an alert for "Auto Loader ingestion is falling behind"?**

Options: (1) job health rules on streaming backlog (`STREAMING_BACKLOG_FILES`/`BYTES`/`SECONDS`) with a threshold; (2) a listener on `onQueryProgress` reading `p.sources[i].metrics` (for cloudFiles: `numFilesOutstanding`, `numBytesOutstanding`) and alerting when outstanding bytes grows monotonically; (3) the DLT event log `flow_progress.metrics.backlog_bytes`. Combined with `inputRowsPerSecond > processedRowsPerSecond` for N consecutive batches. Beware that file-notification mode backlog counts only discovered files; if notifications are lost, backlog reads 0 yet data is missing, so also run a periodic directory listing (`cloudFiles.backfillInterval`) and a freshness SQL alert.

**Q14 (Intermediate). Why might column lineage be missing for a transformation done with a Python UDF or RDD operations?**

Lineage is derived from the logical plan analyzed by Catalyst. A UDF is opaque: output columns map conservatively to input columns or only table-level lineage is recorded. RDD APIs bypass Catalyst (no plan), so no lineage at all. Also non-UC-enabled compute emits no lineage. Remedy: prefer built-in expressions / SQL for lineage-critical paths; register lineage manually via external lineage metadata or OpenLineage where needed.

**Q15 (Advanced). You enable `spark.sql.streaming.metricsEnabled` and see metrics but only on the driver sink; why, and how would you get per-executor state-store memory?**

Streaming progress metrics are computed on the driver from `StreamingQueryProgress` and registered in the driver's `MetricsSystem` (`StreamingQueryStatusListener` source). State store metrics inside progress (`stateOperators[].memoryUsedBytes`, `numRowsTotal`, `customMetrics` like RocksDB `rocksdbTotalBytesOnLocalDisk`) come from executors aggregated per operator. For per-executor memory, rely on executor metrics (`JVMHeapMemory`, `OffHeapExecutionMemory`) plus RocksDB native memory via `ProcessTree` RSS; on Databricks, use the Structured Streaming tab and the state metrics in the progress JSON.

**Q16 (Advanced). Design the minimum observability for a fleet of 300 production jobs on Databricks.**

(1) Mandatory tags via policy (`team`, `cost_center`, `pipeline`, `env`); (2) job notification defaults (failure + duration warning to PagerDuty destination), enforced with a job-template/Asset Bundle; (3) `system.lakeflow` tables -> a daily job-health dashboard (p95 duration, failure rate, retries, skipped runs); (4) `system.billing` cost dashboard with anomaly alert; (5) freshness SQL alerts on gold tables; (6) Lakehouse Monitoring on serving tables; (7) audit archive and SIEM forwarding; (8) cluster log delivery for classic job clusters; (9) streaming listeners or backlog health rules; (10) runbook link in each job's description. Keep alert noise low: each alert needs an owner and an action.

**Q17 (Intermediate). What do `Spill (Memory)` and `Spill (Disk)` mean, and why do they differ?**

Memory spill is the size of the data in deserialized in-memory form before it was spilled; Disk spill is the size of what was written to disk, serialized and compressed (`spark.shuffle.spill.compress`, default true). The ratio indicates compression and object overhead (often 3-10x). Any spill signals insufficient execution memory per task: increase partitions, reduce per-task memory (fewer cores per executor), or enlarge executor memory.

---

## Worked examples

### Example 1: Prometheus + Grafana monitoring for a long-running streaming job on Kubernetes

Goal: executor memory, GC, streaming rate and state size dashboards with an alert when processing lags input.

```bash
spark-submit \
  --master k8s://https://k8s.example:6443 --deploy-mode cluster \
  --name orders-stream \
  --conf spark.metrics.namespace=orders-stream \
  --conf spark.ui.prometheus.enabled=true \
  --conf spark.executor.processTreeMetrics.enabled=true \
  --conf spark.sql.streaming.metricsEnabled=true \
  --conf spark.metrics.conf.*.sink.prometheusServlet.class=org.apache.spark.metrics.sink.PrometheusServlet \
  --conf spark.metrics.conf.*.sink.prometheusServlet.path=/metrics/prometheus \
  --conf spark.kubernetes.driver.annotation.prometheus.io/scrape=true \
  --conf spark.kubernetes.driver.annotation.prometheus.io/port=4040 \
  --conf spark.kubernetes.driver.annotation.prometheus.io/path=/metrics/executors/prometheus \
  local:///opt/app/orders_stream.py
```

What happens under the hood:

1. `PrometheusServlet` registers a Jetty servlet on the driver UI; it renders the driver's `MetricRegistry` in Prometheus text format. Executors send `ExecutorMetrics` to the driver on heartbeat (`spark.executor.heartbeatInterval`, 10 s), where `ExecutorMetricsSource` and the `/metrics/executors/prometheus` handler expose them with labels `application_id`, `application_name`, `executor_id`. Hence scraping only the driver is enough.
2. Streaming metrics (`spark.sql.streaming.metricsEnabled`) are updated at each `ProgressReporter.finishTrigger`; gauges like `inputRate-total` are the last batch value, so a 15 s scrape of a 5-minute trigger sees stale values: set Prometheus `scrape_interval` consistent with trigger, or push via a listener.
3. Alert rule (PromQL, names approximate; inspect `/metrics/prometheus` for exact names):

```yaml
- alert: StreamFallingBehind
  expr: |
    avg_over_time(metrics_orders_stream_driver_spark_streaming_orders_inputRate_total[10m])
      > 1.2 * avg_over_time(metrics_orders_stream_driver_spark_streaming_orders_processingRate_total[10m])
  for: 20m
  labels: { severity: page }
```

4. Memory: plot `metrics_executor_JVMHeapMemory`, `ProcessTreePythonRSSMemory` vs container limit; alert when RSS > 90% of `memory + memoryOverhead`, which catches pending OOMKills before they happen.

Gotchas: metric names are sanitized (dots to underscores), contain the namespace, and are version-dependent; always `curl` the endpoint and build queries from the real names. Each executor id label has churn with dynamic allocation.

### Example 2: Cost attribution and anomaly report on Databricks system tables

Goal: weekly cost per team, with a "mystery spend" report for untagged usage, and a DBU spike alert.

```sql
-- 1) Daily cost by team with coverage
CREATE OR REPLACE VIEW ops.finops.daily_cost AS
SELECT u.usage_date,
       coalesce(u.custom_tags['team'], '__untagged__') AS team,
       u.billing_origin_product,
       u.sku_name,
       SUM(u.usage_quantity)                          AS dbus,
       SUM(u.usage_quantity * p.pricing.default)      AS list_usd
FROM system.billing.usage u
JOIN system.billing.list_prices p
  ON u.sku_name = p.sku_name
 AND u.usage_start_time >= p.price_start_time
 AND (p.price_end_time IS NULL OR u.usage_end_time <= p.price_end_time)
WHERE u.usage_unit = 'DBU'
GROUP BY ALL;

-- 2) Untagged share (alert if > 5%)
SELECT SUM(CASE WHEN team = '__untagged__' THEN list_usd END) / SUM(list_usd) AS untagged_share
FROM ops.finops.daily_cost
WHERE usage_date >= current_date() - INTERVAL 7 DAYS;

-- 3) Spike: yesterday vs trailing 14-day average per team
WITH base AS (
  SELECT team, usage_date, SUM(list_usd) AS usd FROM ops.finops.daily_cost
  WHERE usage_date >= current_date() - INTERVAL 15 DAYS GROUP BY team, usage_date)
SELECT team,
       max(CASE WHEN usage_date = current_date() - INTERVAL 1 DAY THEN usd END) AS yday,
       avg(CASE WHEN usage_date < current_date() - INTERVAL 1 DAY THEN usd END) AS trailing_avg
FROM base GROUP BY team
HAVING yday > 1.5 * trailing_avg AND yday > 100;
```

Under the hood: `system.billing.usage` is append-only with correction records; it is written by the account-level billing pipeline, so recent hours may lag. Because `list_prices` is validity-ranged, the join is a range join; at scale materialize `daily_cost` as a table via a scheduled job instead of a view (range joins on billing data are cheap for monthly scale but get slow over years). Enforce tag presence with a cluster policy (`custom_tags.team` regex, `fixed` or `required`) and budget policies for serverless; alert (SQL alert) on the untagged share query and the spike query, routing to the FinOps channel.

### Example 3: Reconstructing a failed job from event logs and cluster events

Symptom: nightly job failed at stage 41 with `ExecutorLostFailure`; the job cluster is already gone.

Step 1: cluster events.

```python
from databricks.sdk import WorkspaceClient
w = WorkspaceClient()
run = w.jobs.get_run(run_id=987654)
cid = run.tasks[0].cluster_instance.cluster_id
for e in w.clusters.events(cluster_id=cid, limit=200):
    if e.type.value in ("NODES_LOST", "UPSIZE_COMPLETED", "DRIVER_NOT_RESPONDING", "TERMINATING"):
        print(e.timestamp, e.type.value, e.details)
```

Finding: `NODES_LOST` with reason `INSTANCE_RECLAIMED` (spot reclaim) at 02:14, three workers.

Step 2: delivered Spark event log for stage 41 task metrics.

```python
from pyspark.sql import functions as F
ev = spark.read.json(f"s3://ops-logs/cluster-logs/{cid}/eventlog/*/*/eventlog*")
(ev.where("Event = 'SparkListenerTaskEnd' and `Stage ID` = 41")
   .groupBy("`Task End Reason`.`Reason`").count().show(truncate=False))
(ev.where("Event = 'SparkListenerExecutorRemoved'")
   .select("`Executor ID`", "`Removed Reason`", "Timestamp").show(truncate=False))
```

Finding: 62 tasks failed with `ExecutorLostFailure` and `FetchFailed` (shuffle files lost with the reclaimed nodes), causing stage resubmission; after `spark.stage.maxConsecutiveAttempts` (default 4) the job failed.

Remediation: enable `spark.decommission.enabled`/`spark.storage.decommission.enabled` (graceful shuffle block migration on spot warning; Databricks enables decommissioning on spot nodes where supported), use on-demand for a minimum number of workers (`first_on_demand`, `availability: SPOT_WITH_FALLBACK`), and on Databricks enable the "reliable shuffle" options where available. Alert on `NODES_LOST` counts via cluster events. Verify with a re-run that cluster events show decommission handling rather than lost shuffle outputs.

---

## Cheat sheet

| Area | Item | Default / value |
|---|---|---|
| Metrics | `spark.metrics.conf` | `metrics.properties` |
| Metrics | `spark.metrics.namespace` | `${spark.app.id}` |
| Metrics | `spark.ui.prometheus.enabled` | false (3.x), true (4.0) |
| Metrics | `spark.sql.streaming.metricsEnabled` | false |
| Metrics | `spark.executor.processTreeMetrics.enabled` | false |
| Metrics | `spark.executor.heartbeatInterval` | 10s |
| Event log | `spark.eventLog.enabled` / `.dir` | false / `/tmp/spark-events` |
| Event log | `spark.eventLog.rolling.enabled` | true in 4.0, false in 3.x |
| Event log | `spark.eventLog.logStageExecutorMetrics` | false |
| UI | `spark.ui.port` | 4040 |
| UI | `spark.ui.retainedJobs` / `Stages` / `Tasks` | 1000 / 1000 / 100000 |
| UI | `spark.sql.ui.retainedExecutions` | 1000 |
| Listener bus | `spark.scheduler.listenerbus.eventqueue.capacity` | 10000 |
| History | `spark.history.fs.logDirectory` | `file:/tmp/spark-events` |
| History | `spark.history.store.path` | none (in-memory) |
| History | `spark.history.fs.cleaner.maxAge` | 7d |
| Logging | Log4j2 config file | `conf/log4j2.properties` (3.3+) |
| Logging | JVM option | `-Dlog4j.configurationFile=...` |
| Logging | Redaction | `spark.redaction.regex`, `spark.sql.redaction.string.regex` |
| Databricks | Cluster events API | `POST /api/2.1/clusters/events` |
| Databricks | Audit | `system.access.audit` |
| Databricks | Lineage | `system.access.table_lineage`, `column_lineage` |
| Databricks | Billing | `system.billing.usage`, `list_prices` |
| Databricks | Jobs history | `system.lakeflow.job_run_timeline` |
| Databricks | Node utilization | `system.compute.node_timeline` |
| Databricks | Query history | `system.query.history` |
| Monitoring | SDK | `w.quality_monitors.create/run_refresh` |
| Alerting | Job health | `health.rules[].metric = RUN_DURATION_SECONDS` |
| Alerting | Streaming listener | `StreamingQueryListener` (`onQueryIdle` needed 3.5+) |
| Lineage | OpenLineage listener | `spark.extraListeners=io.openlineage.spark.agent.OpenLineageSparkListener` |

---

## Quiz

**1.** Which setting stops Graphite metrics from creating a new metric tree for every application run?
A. `spark.metrics.conf=none`  B. `spark.metrics.namespace=<stable name>`  C. `spark.metrics.staticSources.enabled=false`  D. `spark.app.id=fixed`

**2.** In a stage's task summary, the median task takes 3 s and the max takes 9 min with Max shuffle read 50x median. Most likely cause?
A. Too many executors  B. Data skew  C. Driver overloaded  D. Kryo disabled

**3.** `sc.setLogLevel("DEBUG")` affects:
A. All executors  B. Driver JVM only  C. Only Python workers  D. Only the History Server

**4.** On Spark 3.5, a legacy `conf/log4j.properties` file is:
A. Used as before  B. Ignored; Log4j 2 expects `log4j2.properties`  C. Converted automatically  D. Used for executors only

**5.** Which Databricks table records permission changes and logins across the account?
A. `system.billing.usage`  B. `system.access.audit`  C. `system.compute.clusters`  D. `system.query.history`

**6.** Summing `usage_quantity` in `system.billing.usage` without filtering `record_type`:
A. Overcounts because of duplicates  B. Is correct because retractions have negative quantities  C. Fails  D. Excludes serverless

**7.** Lakehouse Monitoring writes results to:
A. Spark event log  B. Delta metrics tables (profile and drift) in an output schema  C. MLflow only  D. DBFS CSV files

**8.** Which is true about a job's `RUN_DURATION_SECONDS` health rule?
A. Kills the run  B. Triggers a duration warning notification without cancelling  C. Retries the run  D. Only applies to SQL tasks

**9.** An executor is OOMKilled on Kubernetes yet GC metrics look healthy. The first thing to check:
A. Driver heap  B. Non-heap memory (Python RSS, direct buffers) vs `memoryOverhead`  C. Event log size  D. `spark.ui.port`

**10.** Which statement about column lineage in Unity Catalog is correct?
A. Captured for RDD operations  B. Captured automatically for supported UC compute from query plans, and can be coarse for UDFs  C. Requires OpenLineage always  D. Includes row-level lineage

<details markdown="1">
<summary>Answers</summary>

1. **B**: the default namespace is the app id, which changes each run.
2. **B**: max >> median plus a much larger shuffle read is the skew signature.
3. **B**: it changes the driver JVM's log level only; executors need launch-time config.
4. **B**: Spark 3.3+ moved to Log4j 2; the 1.x file is ignored.
5. **B**: `system.access.audit` has account and workspace audit events.
6. **B**: retraction/restatement rows have negative quantities that net out originals; filtering them is what breaks totals.
7. **B**: profile and drift Delta tables in the output schema, plus a dashboard.
8. **B**: it warns; `timeout_seconds` is what cancels.
9. **B**: container kills are driven by total RSS, not heap GC.
10. **B**: lineage derives from plans on UC compute; opaque UDFs reduce granularity; no row-level lineage.

</details>

---

## Scenario-based problems

### Scenario 1: Silent staleness (SLA alerting, coding)

A gold table `prod.sales.orders_gold` is refreshed hourly by a Workflow. Last week the job "succeeded" but wrote zero rows for 9 hours because the upstream Kafka topic was misconfigured. Job-failure alerts never fired. The SLA: data must be at most 90 minutes behind. About 2M rows/hour normally.

Starter code:

```python
# TODO: write a SQL alert query and a Python guard to add to the job
alert_sql = """
SELECT 1 AS stale_minutes  -- replace
"""
def guard(spark, table: str) -> None:
    pass  # TODO
```

<details markdown="1">
<summary>Solution</summary>

Two layers: (1) fail the job when output is anomalous (detect at write time, fail loudly), (2) independent freshness alert (detect even if the job did not run).

```python
alert_sql = """
SELECT timestampdiff(MINUTE, max(order_ts), current_timestamp()) AS stale_minutes
FROM prod.sales.orders_gold
"""
# SQL Alert: trigger when stale_minutes > 90, scheduled every 15 min on a serverless warehouse.

from pyspark.sql import functions as F

def guard(spark, table: str, min_rows: int = 500_000, window_hours: int = 2) -> None:
    last = spark.sql(f"DESCRIBE HISTORY {table} LIMIT 20")
    ops = (last.where("operation IN ('MERGE','WRITE','STREAMING UPDATE')")
               .orderBy(F.desc("version")).limit(1).collect())
    if not ops:
        raise RuntimeError(f"No write commits in history of {table}")
    m = ops[0]["operationMetrics"]
    written = int(m.get("numOutputRows", 0)) if m else 0
    if written < min_rows:
        raise RuntimeError(f"{table}: last commit wrote {written} rows < {min_rows}; failing run")
```

Reasoning: the root issue is that "no data" is a valid-looking success. The freshness SQL alert measures data-time, independent of orchestration, so it also catches a job that did not run or was skipped (`max_concurrent_runs=1` with an overrunning prior run). The guard converts a silent zero into a failure so on_failure notifications fire, and the threshold should be relative (for example, less than 20% of the trailing 7-day median for the hour) to avoid false alarms on quiet hours. Additionally set a DLT/Delta expectation `numOutputRows > 0` for the source read, and a Lakehouse Monitoring row-count drift alert. Note that `operationMetrics` key names differ per operation (MERGE: `numTargetRowsInserted`, `numOutputRows`; verify in your DBR).
</details>

### Scenario 2: Executors killed, no GC problem (diagnosis)

A Pandas-UDF scoring job on 300 GB runs on K8s with executors 8 GB heap / 1 GB overhead. About 20% of executors die with exit code 137 (OOMKilled) after 15-30 minutes. Heap GC time is < 3%. Spark UI shows nothing unusual. What do you do?

<details markdown="1">
<summary>Solution</summary>

Exit 137 means the kernel/cgroup killed the container: total RSS exceeded `memory + memoryOverhead` (9 GB). Heap is fine, so growth is outside the JVM: the Python worker holding Arrow batches (`spark.sql.execution.arrow.maxRecordsPerBatch` default 10000 rows; wide rows -> huge batches), model loaded per worker (each Python worker process loads its own copy; with 8 cores = 8 copies), and Netty direct buffers.

Steps: enable `spark.executor.processTreeMetrics.enabled=true` and `spark.eventLog.logStageExecutorMetrics=true`; inspect `ProcessTreePythonRSSMemory` peaks per stage; compute copies of model x cores. Fixes: set `spark.executor.memoryOverhead=4g` (or `spark.kubernetes.memoryOverheadFactor=0.4`) and `spark.executor.pyspark.memory=3g` (which makes Python enforce a limit with a clean error rather than a container kill, on Linux), reduce `maxRecordsPerBatch` to 2000, reduce cores per executor (fewer concurrent workers), load the model once per task via `mapInPandas` with an iterator UDF (`Iterator[pd.Series]` pandas UDF initializes once per task), and broadcast model weights rather than loading from storage per batch.

```python
import pandas as pd
from typing import Iterator
from pyspark.sql.functions import pandas_udf

@pandas_udf("double")
def score(it: Iterator[pd.DataFrame]) -> Iterator[pd.Series]:
    model = load_model()                # once per Python worker task, not per batch
    for pdf in it:
        yield pd.Series(model.predict(pdf))
```

Validate by watching Python RSS peak below ~80% of the container limit and zero 137 exits in the cluster/pod events.
</details>

### Scenario 3: Unexplained DBU growth (cost monitoring, coding)

Cloud bill jumped 40% month over month. Finance wants a ranked list of workspaces/products/owners and an explanation. 60% of usage rows have no `team` tag. Constraint: only SQL on system tables is allowed; no cluster changes this week.

Starter code:

```sql
SELECT usage_date, SUM(usage_quantity) AS dbus
FROM system.billing.usage
GROUP BY usage_date;
-- TODO: attribute and explain the delta
```

<details markdown="1">
<summary>Solution</summary>

```sql
-- Month-over-month delta by product and workspace
WITH m AS (
  SELECT date_trunc('month', usage_date) AS mth, workspace_id, billing_origin_product AS product,
         SUM(usage_quantity) AS dbus
  FROM system.billing.usage
  WHERE usage_date >= add_months(date_trunc('month', current_date()), -1)
  GROUP BY ALL),
pv AS (
  SELECT workspace_id, product,
         SUM(CASE WHEN mth = date_trunc('month', current_date()) THEN dbus END) AS cur,
         SUM(CASE WHEN mth < date_trunc('month', current_date()) THEN dbus END) AS prev
  FROM m GROUP BY ALL)
SELECT *, cur - coalesce(prev, 0) AS delta FROM pv ORDER BY delta DESC LIMIT 20;

-- Drill into the top contributor: who and what created it?
SELECT usage_metadata.cluster_id, usage_metadata.job_id, identity_metadata.run_as,
       SUM(usage_quantity) AS dbus
FROM system.billing.usage
WHERE workspace_id = <ws> AND billing_origin_product = 'ALL_PURPOSE'
  AND usage_date >= date_trunc('month', current_date())
GROUP BY ALL ORDER BY dbus DESC LIMIT 20;

-- Untagged owners: attribute via cluster creator/owner from compute tables
SELECT c.owned_by, SUM(u.usage_quantity) AS dbus
FROM system.billing.usage u
JOIN (SELECT cluster_id, max_by(owned_by, change_time) AS owned_by
      FROM system.compute.clusters GROUP BY cluster_id) c
  ON u.usage_metadata.cluster_id = c.cluster_id
WHERE u.custom_tags['team'] IS NULL AND u.usage_date >= date_trunc('month', current_date())
GROUP BY 1 ORDER BY dbus DESC;
```

Reasoning: partition the delta by dimension to find the dominant mover (commonly all-purpose clusters used for scheduled work, auto-termination off, a new streaming job running 24/7, Photon enabled on UDF-heavy jobs, or a retried failed job loop). `system.compute.clusters` gives owner and config history when tags are missing. Longer term, enforce tags through policies with `required` regex tags, set auto-termination, and move scheduled notebooks to jobs compute. Net `RETRACTION` rows by summing all `record_type`s (the sum above does).
</details>

### Scenario 4: Compliance asks "who touched customer PII last quarter" (audit)

Auditors need all principals that read `prod.crm.customers` (contains email, SSN) in the last 90 days, including service principals and downstream copies. Table has 500M rows; hundreds of queries/day.

<details markdown="1">
<summary>Solution</summary>

1. Direct access: query `system.access.audit` for `service_name='unityCatalog'` and `action_name IN ('getTable','generateTemporaryTableCredential')` with `request_params['full_name_arg']` or `table_full_name` equal to the table (key names differ by action; inspect `request_params` for a sample row first). Group by `user_identity.email`, and resolve service principals via `identity_metadata.run_as`.
2. Statement-level detail: join `system.query.history` on time window and user to get statement text and rows read for the SQL path.
3. Downstream copies: `system.access.column_lineage` where `source_table_full_name='prod.crm.customers'` and `source_column_name IN ('email','ssn')` recursively (iterate until no new targets) to find derived tables, then repeat step 1 for each derived table. A recursive CTE is not generally available; do a loop in Python:

```python
frontier, seen = {"prod.crm.customers"}, set()
while frontier:
    seen |= frontier
    rows = spark.sql(f"""
      SELECT DISTINCT target_table_full_name t FROM system.access.column_lineage
      WHERE source_table_full_name IN ({",".join(repr(x) for x in frontier)})
        AND source_column_name IN ('email','ssn') AND target_table_full_name IS NOT NULL
        AND event_date >= current_date() - INTERVAL 365 DAYS""").collect()
    frontier = {r.t for r in rows} - seen
```

4. Caveat statements: access via non-UC paths (direct cloud storage reads using external credentials) are not in Databricks audit logs; check cloud storage logs (CloudTrail data events / Azure Storage logs) for the external location. Archive results immutably and document the query used.
</details>

### Scenario 5: History Server and driver instability on a 6-month-old streaming cluster

A streaming cluster with 12 queries has been running since the last deploy. Symptoms: Spark UI slow, driver heap climbs 2 GB/week, occasional `Dropping event` log lines, driver restart every ~6 weeks. Data volume is modest (30 MB/s). Propose changes.

<details markdown="1">
<summary>Solution</summary>

Diagnosis: 12 queries x small triggers (say 5 s) = hundreds of thousands of batches/jobs; UI listeners retain objects (jobs, stages, SQL executions, progress), and the listener bus saturates. Remedies:
- Lower retention: `spark.ui.retainedJobs=200`, `spark.ui.retainedStages=200`, `spark.sql.ui.retainedExecutions=100`, `spark.sql.streaming.numRecentProgressUpdates=50`.
- Increase trigger intervals where latency permits (fewer batches); use `availableNow` scheduled micro-jobs for non-latency-critical queries.
- Event logs: enable rolling and compaction so logs do not grow unbounded.
- Raise `spark.scheduler.listenerbus.eventqueue.capacity` modestly only after reducing event rates.
- Split queries across multiple clusters or jobs (blast radius, independent restarts).
- Track `jvm.heap.used` and old-gen after full GC; alert on slope. Schedule rolling restarts (a job with periodic restart via a Workflow `continuous` trigger and a graceful stop) if leaks cannot be eliminated.
- Check for driver-side accumulation in `foreachBatch` (lists, collected DataFrames).
Validate by a two-week heap trend flattening.
</details>

---

## Diagnose a long Spark stage

Two stages have the same longest task. Compare the median and the slowest task before assuming a cluster-wide issue. Link each outlier to its input size, host and spill metrics.

```python
from statistics import median
for times in ([3, 4, 4, 80], [72, 74, 78, 80]):
    print(median(times), max(times))
```

```text
4.0 80
76.0 80
```

## Review questions

**1. Which stage suggests skew?**

The first has a single extreme duration. Confirm it read unusually many bytes or rows before changing the partition key.

**2. What if the task is slow only on one host?**

Compare retries on other executors and inspect host health. Salting the data cannot repair a bad disk.

**3. Why retain task attempts?**

A successful retry can hide the cost of a failed attempt in a report limited to completed partitions.

## References

- Apache Spark Monitoring and Instrumentation: https://spark.apache.org/docs/latest/monitoring.html
- Apache Spark Configuration: https://spark.apache.org/docs/latest/configuration.html
- Spark Web UI guide: https://spark.apache.org/docs/latest/web-ui.html
- Spark REST API (within monitoring page): https://spark.apache.org/docs/latest/monitoring.html#rest-api
- Databricks documentation home: https://docs.databricks.com/
- Databricks system tables: https://docs.databricks.com/aws/en/admin/system-tables/
- Databricks Lakehouse Monitoring: https://docs.databricks.com/aws/en/lakehouse-monitoring/
- Unity Catalog lineage: https://docs.databricks.com/aws/en/data-governance/unity-catalog/data-lineage
- Databricks audit logs: https://docs.databricks.com/aws/en/admin/account-settings/audit-logs
- Databricks Jobs: https://docs.databricks.com/aws/en/jobs/
- OpenTelemetry documentation: https://opentelemetry.io/docs/
- OpenLineage: https://openlineage.io/docs/
- Prometheus documentation: https://prometheus.io/docs/
- Apache Log4j 2: https://logging.apache.org/log4j/2.x/
- Dropwizard Metrics: https://metrics.dropwizard.io/
- Zaharia et al., "Resilient Distributed Datasets: A Fault-Tolerant Abstraction for In-Memory Cluster Computing" (NSDI 2012)
- Armbrust et al., "Spark SQL: Relational Data Processing in Spark" (SIGMOD 2015)
- Chambers and Zaharia, "Spark: The Definitive Guide" (O'Reilly), chapters on monitoring and debugging
- Damji et al., "Learning Spark, 2nd Edition" (O'Reilly)
- Karau and Warren, "High Performance Spark" (O'Reilly)
