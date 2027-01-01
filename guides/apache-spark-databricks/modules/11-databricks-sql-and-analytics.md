# Module 11 — Databricks SQL and Analytics

> The SQL-first side of the lakehouse: warehouses, Photon, dashboards, query tuning, materialized views and streaming tables, BI connectivity, cost attribution, fine-grained security, and federation.

## What you'll be able to do

- Explain the Databricks SQL architecture (control plane vs. compute plane) and choose between Classic, Pro and Serverless SQL warehouses.
- Size a warehouse (cluster size, min/max clusters, auto-stop) from workload characteristics, and reason about queueing vs. scale-out.
- Build parameterised queries, dashboards, alerts, and schedule them without burning credits.
- Explain what Photon accelerates (and what it does not), read Photon operators in query plans, and spot fallbacks.
- Diagnose slow queries using Query History, the Query Profile, and system tables.
- Create and operate streaming tables and materialized views, understanding incremental refresh vs. full recompute.
- Connect Tableau, Power BI, Looker and custom apps via JDBC/ODBC/SQL connectors with correct auth and tuning.
- Attribute cost with tags, `system.billing.usage`, and budget policies.
- Implement row filters, column masks, dynamic views and ABAC in Unity Catalog.
- Use Lakehouse Federation to query external systems and understand pushdown limits.

**Prerequisites:** Modules 03 (Spark SQL), 05 (performance), 06 (Delta), 08 (Databricks platform / Unity Catalog).

---

## Table of contents

1. [Databricks SQL Overview](#1-databricks-sql-overview)
2. [SQL Warehouses](#2-sql-warehouses)
3. [Query Editor and Dashboards](#3-query-editor-and-dashboards)
4. [Photon Engine](#4-photon-engine)
5. [Query History and Performance Insights](#5-query-history-and-performance-insights)
6. [Materialized Views and Streaming Tables](#6-materialized-views-and-streaming-tables)
7. [BI Tool Integration](#7-bi-tool-integration)
8. [Cost Attribution and Usage Monitoring](#8-cost-attribution-and-usage-monitoring)
9. [Row-level Security and Column Masking](#9-row-level-security-and-column-masking)
10. [Query Federation](#10-query-federation)
11. [Deep-dive Q&A](#deep-dive-qa)
12. [Worked examples](#worked-examples)
13. [Cheat sheet](#cheat-sheet)
14. [Quiz](#quiz)
15. [Scenario-based problems](#scenario-based-problems)
16. [References](#references)

> Feature-maturity caveat: Databricks SQL evolves quickly. Items marked (verify) have changed names, defaults or GA status in the last few releases; confirm in the current release notes before relying on them for an exam or production design.

---

## Core concepts

### 1. Databricks SQL Overview

Databricks SQL (DBSQL) is the data-warehousing product on the lakehouse: ANSI-oriented SQL, SQL warehouses (compute), a query editor, dashboards, alerts, JDBC/ODBC/REST/connector endpoints, and governance via Unity Catalog. Data stays in open formats (Delta/Parquet, Iceberg via UC) in your cloud storage.

```
 ┌──────────────── Databricks control plane ─────────────────────┐
 │  Web app (editor, dashboards, alerts)   Query planning/queue  │
 │  SQL warehouse manager / autoscaler     Unity Catalog         │
 └───────────────▲───────────────────────────────▲───────────────┘
                 │ REST / SQL Statement API      │ JDBC/ODBC/connectors
 ┌───────────────┴──────────────┐         ┌──────┴────────────────────┐
 │ Serverless compute plane     │   OR    │ Classic compute plane     │
 │ (Databricks account, managed │         │ (your cloud account/VPC)  │
 │  VMs, ~seconds start)        │         │ Pro/Classic, ~minutes     │
 └───────────────┬──────────────┘         └──────┬────────────────────┘
                 └──────────► your object storage (Delta/Parquet) ◄──┘
```

#### What is different from running SQL on an all-purpose cluster?

| Aspect | All-purpose / job cluster | SQL warehouse |
|---|---|---|
| Engine config | You control Spark confs, libraries, init scripts | Managed; only a limited set of session configs (`SET` allow-list) |
| Concurrency | Spark scheduler on one cluster | Query queue + multi-cluster load balancing (autoscale) |
| Languages | Python/Scala/R/SQL | SQL only (Python UDFs via Unity Catalog SQL-registered functions) |
| Photon | Optional (runtime/Photon toggle) | Always on |
| Pricing | DBU/hour per cluster (instance-based) | DBU/hour by warehouse size (serverless includes the VM cost) |
| Caching | Disk/Delta cache | Disk cache + result cache + (serverless) additional caching layers |
| Typical user | Engineer | Analyst, BI tools |

#### Key features to know

- **SQL Statement Execution API** (`/api/2.0/sql/statements`): submit SQL over REST, poll or wait up to `wait_timeout` (5-50 s), fetch results in `INLINE` or `EXTERNAL_LINKS` (presigned URLs, up to 100 GiB per result, arrow/csv/json formats, suitable for large extracts).
- **Databricks SQL connectors**: Python (`databricks-sql-connector`), Node.js, Go, JDBC, ODBC, plus SQLAlchemy and dbt (`dbt-databricks`).
- **Parameter markers**: named `:param` parameters in queries (preferred over `{{ }}` mustache-style templates in the legacy editor), also in `spark.sql(..., args=...)`.
- **SQL scripting** (compound statements, `BEGIN ... END`, variables, `IF`, `WHILE`) and **session variables** (`DECLARE VARIABLE`) are available in recent runtimes (Spark 4.0 / DBR 16+ / DBSQL) (verify exact GA state).
- **Pipe syntax** (`|>`) landed in Spark 4.0 and DBSQL (verify).
- **AI functions** (`ai_query`, `ai_classify`, `ai_extract`, ...) call model serving from SQL (see Module 18).

```sql
-- Named parameters in a query (editor/dashboards/API)
SELECT order_id, amount
FROM main.gold.orders
WHERE order_date BETWEEN :start_date AND :end_date
  AND region = :region;
```

```python
# Python connector with parameters
from databricks import sql
import os

with sql.connect(server_hostname=os.environ["DBX_HOST"],
                 http_path=os.environ["DBX_HTTP_PATH"],
                 access_token=os.environ["DBX_TOKEN"]) as conn:
    with conn.cursor() as cur:
        cur.execute("SELECT * FROM main.gold.orders WHERE region = :region LIMIT 10", {"region": "EMEA"})
        rows = cur.fetchall()
```

Prefer OAuth (U2M for people, M2M with service principals for automation) over personal access tokens in production.

#### ANSI mode

DBSQL runs with ANSI SQL semantics enabled by default (`spark.sql.ansi.enabled = true`): invalid casts and arithmetic overflow raise errors rather than returning NULL. Use `try_cast`, `try_divide`, `try_to_timestamp` for tolerant behaviour. Note that open-source Spark 3.5 defaults ANSI **off**; Spark 4.0 defaults it **on**.

---

### 2. SQL Warehouses

#### Types

| Type | Compute location | Start time | Photon | Intelligent features | Typical use |
|---|---|---|---|---|---|
| Classic | Your cloud account | Minutes | Yes | Basic | Cost-sensitive, steady workloads, network constraints preventing serverless |
| Pro | Your cloud account | Minutes | Yes | + query federation, Python UDFs, advanced features (verify) | Mixed workloads needing Pro features without serverless |
| **Serverless** | Databricks-managed in the serverless compute plane | Seconds (typically 2-6 s, pre-warmed pool) | Yes | + Intelligent Workload Management (IWM), predictive IO, fast autoscaling | Default recommendation: BI, ad hoc, dashboards |

Serverless pricing bundles infrastructure into the DBU rate (no separate cloud VM bill), so compare total cost, not DBU price alone. Serverless requires the workspace region to support it and may require network configuration (Network Connectivity Configurations / private endpoints) for accessing storage and databases behind firewalls.

#### Sizing: T-shirt sizes

Sizes from 2X-Small to 4X-Large (and larger in some regions). Each step roughly **doubles** the compute (and DBU rate). Cluster size = vertical scale (how fast one query runs, how big a working set / shuffle fits). Min/max clusters = horizontal scale (how many concurrent queries run).

| Size | DBU/hour (approx., per cluster) |
|---|---|
| 2X-Small | 4 |
| X-Small | 6 |
| Small | 12 |
| Medium | 24 |
| Large | 40 |
| X-Large | 80 |
| 2X-Large | 144 |
| 3X-Large | 272 |
| 4X-Large | 528 |

(Figures from public pricing/sizing documentation as I recall them; check the current table, they vary by cloud and warehouse type.)

#### Scale up vs. scale out

- **Slow single query** (large scans, big joins/shuffles, spilling): scale **up** (bigger size). Query runtime scales sub-linearly but often near-linear for scan-bound work.
- **Queueing / many concurrent users**: scale **out** (increase max clusters). Each cluster handles a fixed number of concurrent queries (about 10 per cluster as a long-standing figure; serverless IWM adapts dynamically; verify).
- **Cost rule of thumb:** doubling the size doubles the DBU rate; if the query then finishes in half the time or less, cost is equal while latency improves. So for scan-bound queries, bigger can be *free or cheaper* than smaller.

#### Autoscaling and queueing

Scaling decisions are based on queue depth and query load. When all clusters are saturated queries wait in the queue (visible in Query History as "Waiting in queue" / "Scheduling" time). Scale-out adds a cluster when queries wait; scale-in removes clusters after sustained low load. With serverless, Intelligent Workload Management predicts query cost to admit and scale faster and can run small queries alongside heavy ones.

Configuration (UI/API/Terraform): `min_num_clusters` (default 1), `max_num_clusters` (default 1), `auto_stop_mins`, `enable_photon`, `enable_serverless_compute`, `warehouse_type` (`CLASSIC`|`PRO`), `spot_instance_policy` (classic/pro: `COST_OPTIMIZED` default or `RELIABILITY_OPTIMIZED`), `channel` (`CHANNEL_NAME_CURRENT` vs `PREVIEW`), `tags`.

#### Auto-stop

`auto_stop_mins`: default 10 minutes for classic/pro (UI default), serverless can go as low as 1 minute (UI default 10; API accepts 0 to disable on non-serverless). Because serverless starts in seconds, aggressive auto-stop (1-5 min) is cost-optimal; for classic, restart latency of several minutes pushes you to a longer idle window or a dedicated always-on warehouse for latency-sensitive dashboards.

#### Caches

1. **Result cache**: identical query text + same underlying data version + same user permissions returns instantly (local per-cluster cache; serverless extends with a remote result cache that survives restarts for a period). Invalidated when underlying tables change. Disable for benchmarking: `SET use_cached_result = false;`.
2. **Disk (Delta/IO) cache**: caches Parquet data on local NVMe SSDs on workers; helps repeated scans. Lost when the cluster stops.
3. Photon/Spark in-memory caching is not typically used by DBSQL users directly.

#### Programmatic creation

```python
# Databricks SDK for Python
from databricks.sdk import WorkspaceClient
from databricks.sdk.service.sql import (
    CreateWarehouseRequestWarehouseType, EndpointTags, EndpointTagPair)

w = WorkspaceClient()
wh = w.warehouses.create_and_wait(
    name="bi-serverless",
    cluster_size="Medium",
    min_num_clusters=1,
    max_num_clusters=4,
    auto_stop_mins=5,
    enable_serverless_compute=True,
    warehouse_type=CreateWarehouseRequestWarehouseType.PRO,   # serverless requires PRO type
    tags=EndpointTags(custom_tags=[EndpointTagPair(key="team", value="analytics"),
                                   EndpointTagPair(key="cost_center", value="CC-1042")]),
)
print(wh.id, wh.state)
```

```hcl
# Terraform
resource "databricks_sql_endpoint" "bi" {
  name                      = "bi-serverless"
  cluster_size              = "Medium"
  min_num_clusters          = 1
  max_num_clusters          = 4
  auto_stop_mins            = 5
  enable_serverless_compute = true
  warehouse_type            = "PRO"
  tags { custom_tags { key = "team" value = "analytics" } }
}
```

#### Warehouse design guidance

- Separate warehouses by **workload class and cost owner**: BI/dashboards (scale-out, short queries), ETL/ELT SQL (scale-up, long queries, no queueing tolerance), ad-hoc exploration (small, tight limits). Mixing makes one heavy query evict latency-sensitive ones and destroys cost attribution.
- **Serverless for interactive**; classic/pro only if serverless is unavailable or for steady 24x7 loads where reserved capacity pricing wins (compare).
- **Warehouse for jobs**: SQL tasks in Workflows can target a warehouse; for big transformation pipelines prefer serverless jobs/pipelines or job clusters with Photon, since a warehouse is billed at its size while running regardless of per-query utilisation.
- Permissions: `CAN USE` (run queries), `CAN MONITOR`, `CAN MANAGE`. Use groups.
- **Query timeout**: set `STATEMENT_TIMEOUT` (SQL config parameter; default 172800 s = 2 days) at warehouse level (SQL configuration parameters in admin settings) to kill runaway queries.
- Other allowed warehouse-level configs: `ANSI_MODE`, `READ_ONLY_EXTERNAL_METASTORE`, `TIMEZONE`, `MAX_FILE_PARTITION_BYTES`, `LEGACY_TIME_PARSER_POLICY`.

---

### 3. Query Editor and Dashboards

#### Editor features

- Multi-tab editor with autocomplete from Unity Catalog metadata, AI assistant (Databricks Assistant) for explain/fix/generate (verify exact features), query snippets, formatting, version history, `EXPLAIN` and profile links.
- **Parameters**: `:name` markers produce widgets; types include text, number, date, date range, dropdown (static or query-based), multi-select. Typed parameters (date) avoid injection and quoting issues. Use `IDENTIFIER(:table_name)` for parameterised object names:

```sql
SELECT * FROM IDENTIFIER(:catalog || '.' || :schema || '.orders') WHERE order_date >= :since;
```

- Saved queries are workspace objects (in the workspace file tree, ACL'd), exportable as `.dbsql` files and manageable via Git folders and Databricks Asset Bundles (bundles support dashboards as `.lvdash.json`, queries, alerts, warehouses).

#### Dashboards

Two generations:

| | Legacy SQL dashboards | AI/BI dashboards (Lakeview) |
|---|---|---|
| Model | Each widget = a saved query visualisation | Datasets (SQL) + canvas widgets; cross-filtering; AI-assisted authoring |
| Parameters | Per query | Dataset parameters + global filters |
| Sharing | Run-as owner or viewer | **Embedded credentials** (publish with owner's credentials) or viewer credentials |
| Export/DevOps | API / limited | `.lvdash.json`, Dashboards API, bundles |
| Status | Legacy; migration tooling exists | Current direction; Genie spaces for natural-language Q&A |

**Publish credentials matter:** with *embedded credentials* viewers see data as the publisher (viewers need no table access, but row/column-level policies evaluate for the publisher: a common data-leak vector). With *viewer credentials* each viewer's own permissions (and row filters/masks) apply, and each viewer needs warehouse + data access. For sensitive data use viewer credentials.

#### Dashboard performance patterns

- One dataset query per widget with heavy joins re-executes per refresh: precompute with **materialized views**/Gold tables; keep dashboard datasets simple selects with filters pushed to the warehouse.
- Use a **dedicated warehouse** with auto-stop tuned to schedule; scheduled refresh on a cron keeps the result cache warm: viewers then hit the cache.
- Beware of "SELECT *" datasets with Cartesian-looking filters; use date range defaults.
- Parameters change the query text and therefore bypass result cache unless the same values are used again.
- Row limit: query results displayed are capped (about 64,000 rows in the UI for display; the engine can return more via API/export, verify).

#### Alerts

SQL alerts evaluate a query on a schedule and trigger when a value crosses a threshold; notify email/Slack/webhook/PagerDuty destinations (notification destinations managed by admin). Design: alert queries should return one row/one metric; set a "when triggered, send" frequency to avoid alert fatigue; use the cheapest warehouse (serverless 2X-Small) since alert queries are tiny.

#### Scheduling

Schedule refresh at query, dashboard (AI/BI: schedule with subscriptions), or via a Workflow SQL task (preferred for dependency on pipeline completion: refresh dashboards *after* the Gold job rather than at a fixed clock time).

---

### 4. Photon Engine

Photon is a native vectorised query engine written in C++, plugged into Spark's planner/executor as a drop-in replacement for parts of physical plans. It is the engine of SQL warehouses and is available on clusters via Photon runtime/`runtime_engine = PHOTON`.

#### How it integrates

```
 SQL/DataFrame -> Catalyst (logical opt) -> physical plan (JVM Spark operators)
                                              │ Photon plan conversion rule
                                              ▼
              [Photon scan][Photon filter][Photon hash join][Photon agg] ... [ColumnarToRow] -> JVM operators (fallback)
```

- Photon replaces Spark **physical operators** with Photon operators where supported; unsupported operators run in the JVM Spark engine, with transitions (columnar to row conversion) at the boundary. In `EXPLAIN` you see `PhotonScan`, `PhotonFilter`, `PhotonGroupingAgg`, `PhotonBroadcastHashJoin`, `PhotonShuffleExchangeSink/Source`, `PhotonProject`, `PhotonTopK`, etc. Seeing a non-Photon node (e.g., `SortMergeJoin` without `Photon` prefix, `Scan` with `ColumnarToRow`, Python UDF `BatchEvalPython`) marks a fallback point.
- Vectorised, columnar batches processed with SIMD-friendly loops, runtime-adaptive (e.g., adapts to data sparsity, type specialisation), designed to avoid JVM GC overhead (memory is off-heap, managed natively).
- Query planning, optimisation (Catalyst, AQE), scheduling remain Spark; Photon changes *execution* of tasks.

#### Where Photon helps most

| Workload | Typical gain | Notes |
|---|---|---|
| Scan + filter + aggregation on wide tables | Large (2-5x+) | Vectorised Parquet/Delta reader, predicate evaluation |
| Joins (hash join), large aggregations | Large | Native hash tables, no JVM objects |
| Delta `MERGE`, `UPDATE`, `DELETE`, `OPTIMIZE`, writes | Significant | Photon writes + merges are accelerated; also Z-order |
| String-heavy ops, regex, `LIKE`, decimals, timestamps | Moderate-large | |
| Many small tables / tiny queries | Small | Fixed overhead dominates |
| Python/Scala UDFs, RDD code, `foreach` | **None** | Run in JVM/Python workers; may even force fallback |
| Heavy shuffle with network bound | Limited | I/O bound, not CPU bound |
| Reading non-Parquet/Delta sources | Some formats unsupported (verify) | e.g. JSON/CSV scans have partial/no Photon support historically |

Photon bills at a higher DBU multiplier on clusters (~2x DBU rate on jobs/all-purpose compute), so it pays off when the speedup exceeds the multiplier (typical for SQL/ETL). SQL warehouses always use Photon with pricing built in.

#### Practical checks

```sql
EXPLAIN FORMATTED
SELECT customer_id, sum(amount)
FROM main.gold.orders
WHERE order_date >= '2025-01-01'
GROUP BY customer_id;
-- Expect: PhotonGroupingAgg, PhotonShuffleExchangeSink, PhotonScan parquet ...
```

In the Query Profile, Photon operators are marked and the top bar shows "Photon" task time percentage. If most task time is outside Photon, look for UDFs, unsupported expressions or data sources. The profile exposes "Photon explanation" (a summary of why a query/operator was not fully Photon-accelerated).

Engine-level notes:

- Photon memory is off-heap; `spark.memory.offHeap.size` is managed by Databricks on Photon runtimes. OOMs show as native allocation failures; remedies: bigger instance (memory-optimised), fewer concurrent tasks per node, reduce partition skew.
- Behavioural nuances: Photon aims for semantic parity but a few functions differ in edge-case behaviour; floating-point summation order can produce tiny differences across runs.
- For ML/Python-heavy pipelines Photon gives no benefit; use standard runtime to save the multiplier.
- Spark 4.x/OSS: Photon is proprietary. OSS alternatives (Velox via Gluten, DataFusion Comet, RAPIDS for GPUs) exist but are not Databricks features.

#### Photon vs. standard Spark engine (mental model)

| | Standard Spark (JVM, Tungsten whole-stage codegen) | Photon |
|---|---|---|
| Execution | Row-at-a-time generated Java code (WSCG) with some columnar scan | Vectorised column batches, hand-optimised C++ kernels |
| Memory | JVM heap (+ off-heap Tungsten) | Native, off-heap |
| GC | Yes | No JVM GC for Photon operators |
| Extensibility | UDFs, any Spark API | Fixed operator/expression set; fallback otherwise |
| Planner | Catalyst/AQE | Same Catalyst/AQE |

---

### 5. Query History and Performance Insights

#### Query History

UI and API (`/api/2.0/sql/history/queries`) listing queries run on SQL warehouses (and, with the unified view, serverless notebook/jobs queries; verify), with filters by user, warehouse, status, duration, statement type. Per query: text, duration breakdown (scheduling/queue, compilation/planning, execution, result fetch), rows read/returned, bytes read, spill, **cache hit**, Photon %, and a link to the **Query Profile**.

System tables (Unity Catalog, require enabling system schemas):

```sql
-- Slowest queries last 24h on a warehouse
SELECT statement_id, executed_by, total_duration_ms, waiting_for_compute_duration_ms,
       waiting_at_capacity_duration_ms, execution_duration_ms, read_bytes, spilled_local_bytes
FROM system.query.history
WHERE start_time >= current_timestamp() - INTERVAL 1 DAY
  AND compute.warehouse_id = '<id>'
ORDER BY total_duration_ms DESC
LIMIT 50;
```

(`system.query.history` columns evolve; names above reflect the public schema as I know it, verify in your workspace with `DESCRIBE system.query.history`.)

Interpreting the breakdown:

| Component high | Meaning | Fix |
|---|---|---|
| Waiting for compute | Warehouse starting | Serverless; keep warm; auto-stop tuning |
| Waiting at capacity (queue) | Too many concurrent queries | Raise max clusters / split warehouses |
| Compilation/planning | Huge metadata, many files/partitions, view explosion | OPTIMIZE, fewer small files, simplify views; `ANALYZE TABLE` |
| Execution | Real work | Look at profile |
| Result fetch | Huge result to client | Reduce rows; use external links / CTAS |

#### Query Profile

A DAG of operators with per-node metrics: time spent, rows, memory peak, spill (`spill size`), files/bytes read and pruned, "cloud storage request count", join types, and "top operators by time". What to look for:

1. **Scan nodes**: `files pruned` vs `files read` (data skipping effectiveness); `bytes read` vs table size; whether predicates are pushed (`Filters`), partition filters, dynamic file pruning (join-driven). Poor pruning means a layout problem (cluster/Z-order), not a warehouse-size problem.
2. **Join nodes**: type (broadcast / shuffled hash / sort-merge), rows in vs out (row explosion from duplicate keys), skew shown by max vs median task time.
3. **Exchange (shuffle)**: size of shuffle write, spill.
4. **Spill**: any `spilled to disk` in aggregations/joins/sorts; a sign to scale up or reduce cardinality.
5. **Photon coverage**.
6. **Cache hits** and "remote result cache".
7. Many tiny tasks / small files read: "number of files" high with small bytes.

#### Performance Insights patterns

- **Low cache, high bytes read** repeated queries: result/disk cache not leveraged; use stable query text; dashboards on schedule.
- **Full scans on selective filters**: add clustering on the filter column; check statistics columns (first 32 columns) and data types (filters on `STRING` dates with functions defeat stats).
- **Non-sargable predicates**: `WHERE date_format(ts,'yyyy-MM') = '2025-01'`, `WHERE lower(email) = ...` prevent file skipping. Rewrite `ts >= '2025-01-01' AND ts < '2025-02-01'`.
- **Join on mismatched types** (`int` vs `string`) forces casts on the key and disables pushdown/pruning.
- **SELECT \*** on wide tables: columnar format benefits from projection pushdown, a wide select reads everything.
- **Stale statistics**: run `ANALYZE TABLE t COMPUTE STATISTICS FOR ALL COLUMNS` (or rely on predictive optimization automatic stats) so the optimizer picks the right join strategy; Databricks also keeps file-level stats from Delta writes. Join reordering/broadcast decisions depend on table-level stats (`spark.sql.cbo.enabled`, `spark.sql.cbo.joinReorder.enabled` are CBO flags; AQE handles broadcast switching at runtime).
- **Too many concurrent heavy queries** leading to queueing: IWM/serverless or separate warehouses.

#### Programmatic access

```python
import requests, os
host, token = os.environ["DBX_HOST"], os.environ["DBX_TOKEN"]
r = requests.get(f"https://{host}/api/2.0/sql/history/queries",
                 headers={"Authorization": f"Bearer {token}"},
                 params={"max_results": 50, "include_metrics": "true"})
for q in r.json().get("res", []):
    print(q["query_id"], q["status"], q.get("duration"), q["query_text"][:80])
```

Parameter names above follow the public API (`max_results`, `include_metrics`, `filter_by`); verify against the REST reference.

---

### 6. Materialized Views and Streaming Tables

Both are **Unity Catalog managed objects whose refresh is run by a serverless Lakeflow Declarative Pipeline** (an automatically created pipeline per object when created from DBSQL). They are the SQL-first interface to declarative pipelines.

| | Streaming table (ST) | Materialized view (MV) |
|---|---|---|
| Source | Append-only streaming sources (Auto Loader, Kafka, Delta tables via `STREAM`) | Any query over tables/views (batch semantics) |
| Processing | Incremental: processes each input row **once** | Incremental *when possible*, else full recompute |
| Semantics | Stateful in sense of checkpoint; no retroactive change when source data is corrected | Always equals the query result as of last refresh |
| Updates to source | Updates/deletes in source break the stream (need `skipChangeCommits`) | Handled (change-aware incremental refresh) |
| Use case | Ingestion, append-heavy ETL, Bronze/Silver | Aggregations, joins, Gold, BI acceleration |
| Joins | Stream-static (static side snapshot at update time) | Full joins (inner/outer), re-evaluated incrementally |

#### Streaming table

```sql
CREATE OR REFRESH STREAMING TABLE main.bronze.orders_raw
SCHEDULE EVERY 1 HOUR      -- or CRON '0 0 * * * ?' AT TIME ZONE 'UTC'; omit to refresh manually
AS SELECT *, current_timestamp() AS _ingest_ts, _metadata.file_path AS _file
FROM STREAM read_files(
  's3://acme-landing/orders/',
  format => 'json',
  inferColumnTypes => true);   -- Auto Loader under the hood

REFRESH STREAMING TABLE main.bronze.orders_raw;               -- manual trigger
REFRESH STREAMING TABLE main.bronze.orders_raw FULL;          -- reprocess everything (DANGER on non-replayable sources)
```

Notes:

- `read_files` is the table-valued function (Auto Loader semantics when used inside `STREAM`). Kafka: `read_kafka(bootstrapServers => ..., subscribe => ...)`.
- Data is processed once. Fixing a bug in the query affects only **new** data unless you do a `FULL` refresh. For sources like Kafka with expired offsets or files deleted from landing, FULL refresh **truncates and cannot recover** data: protect with `pipelines.reset.allowed = false` table property.
- Source must be append-only for Delta sources; otherwise use `skipChangeCommits` or CDF.
- Each ST can include expectations: `CONSTRAINT valid EXPECT (id IS NOT NULL) ON VIOLATION DROP ROW`.
- Ownership: the creator owns it; refresh runs as the owner. Query it with any warehouse. Only the owner/MANAGE users refresh (grant `REFRESH` privilege via UC, verify).
- Outside DBSQL: streaming tables defined in pipelines (Python/SQL) have the same semantics; DBSQL gives each its own hidden pipeline.

#### Materialized view

```sql
CREATE MATERIALIZED VIEW main.gold.daily_revenue
  COMMENT 'Revenue by day and region'
  CLUSTER BY (order_date)
  SCHEDULE CRON '0 0 */2 * * ?' AT TIME ZONE 'UTC'
AS SELECT order_date, region, sum(amount) AS revenue, count(*) AS orders
FROM main.silver.orders
WHERE NOT _deleted
GROUP BY order_date, region;

REFRESH MATERIALIZED VIEW main.gold.daily_revenue;
```

**Incremental refresh:** an MV refresh chooses a refresh technique ("enzyme" is the engine's internal name) among: `NO_OP` (no source change), incremental techniques (e.g., append-only, partition overwrite, row-based/aggregate incremental) or `FULL_RECOMPUTE`. It requires source Delta tables with **row tracking** and **deletion vectors/change data** enabled for fine-grained incremental on serverless; non-deterministic functions (`current_timestamp()`, `rand()`), some operators and unsupported expressions force full recompute. Inspect which technique ran in the pipeline event log:

```sql
SELECT timestamp, details:planning_information.technique_information
FROM event_log(TABLE(main.gold.daily_revenue))
WHERE event_type = 'planning_information'
ORDER BY timestamp DESC LIMIT 5;
```

(Event-log field names are as documented at the time of writing; verify.)

Rules of thumb:

- Keep MV definitions deterministic and based on Delta sources with row tracking enabled (`delta.enableRowTracking = true`) and DVs (`delta.enableDeletionVectors`) for the best incremental behaviour; when unsure, run a refresh and read the technique from the event log.
- The MV result is a Delta table; **cluster/partition it** (`CLUSTER BY`/`PARTITIONED BY`) like any other, and `COMMENT`/tags and constraints are supported.
- MVs and STs on **row-filtered or column-masked** source tables have restrictions (verify per release).
- MV **query rewriting** (automatic substitution of MVs for equivalent queries) exists in some systems; not something to rely on in Databricks.
- Compute for refresh: **serverless**. Cost shows in billing with `billing_origin_product = 'DLT'` (pipelines) and `usage_metadata.dlt_pipeline_id` (verify the exact attribution columns).
- `SCHEDULE` vs. orchestrating refresh from a Workflow task (`REFRESH` as a SQL task) so refresh happens right after upstream ingestion.

#### ST vs MV decision

| Need | Choose |
|---|---|
| Ingest files/Kafka incrementally exactly once | Streaming table |
| Aggregate/transform a Delta table for BI, source can have updates/deletes | Materialized view |
| Fast dashboards over expensive joins | Materialized view |
| Low-latency (seconds) streaming | Pipelines/Structured Streaming with continuous mode; ST scheduled refresh is micro-batch-on-demand |
| Full control, merge semantics | Plain Delta table + `MERGE` job |

#### Metric views and views

Plain **views** are logical (query expanded at read time; security via UC). **Dynamic views** add security logic. **Metric views** (UC metric views, YAML-defined measures/dimensions, verify GA status) provide governed semantic-layer definitions for BI. Prefer MVs when you need to *pay compute once* and read many times.

---

### 7. BI Tool Integration

#### Connectivity options

| Method | Notes |
|---|---|
| Partner Connect | One-click setup for Tableau, Power BI, Fivetran, dbt, etc.: creates service principal/token, downloads connection file |
| JDBC (Databricks driver) | `jdbc:databricks://<host>:443/default;transportMode=http;ssl=1;AuthMech=3;httpPath=<path>` (legacy `jdbc:spark://` URLs still seen) |
| ODBC (Simba-based Databricks driver) | Desktop/server BI tools; DSN config |
| Native connectors | Power BI "Databricks" connector, Tableau native connector, Looker (JDBC dialect `Databricks`), Qlik, Sigma, etc. |
| SQL connectors/REST | Python/Go/Node.js, SQL Statement API |
| Delta Sharing | Cross-org BI sharing (Power BI Delta Sharing connector) |

#### Authentication

| Method | Use |
|---|---|
| OAuth U2M (SSO) | Interactive users: per-user identity so UC row filters/masks apply per user |
| OAuth M2M (service principal) | Scheduled refresh/embedded apps: client-id/secret |
| PAT | Legacy/simple; avoid for production, expire them |
| Azure Entra ID passthrough / Power BI SSO | On Azure, "Microsoft Entra ID" auth in Power BI |

**Identity propagation matters for security**: if every dashboard uses a shared service principal, Unity Catalog row filters and masks see only that principal. Use SSO (user-level identity) where per-user security is required, and check each tool's "run as" / data-source credential semantics (e.g., Power BI gateway or Service credentials, Tableau Server embedded credentials).

#### Import vs. DirectQuery / Live

| | Import / Extract | DirectQuery / Live |
|---|---|---|
| Latency for users | Fast (in-memory in BI engine) | Query to warehouse each interaction |
| Data freshness | Scheduled | Real-time |
| Warehouse load | Burst at refresh | Constant, many small queries |
| Governance | Data copied to BI tool (row-level security must be re-implemented) | UC policies enforced per query (with SSO) |
| Cost | Cheaper | Warehouse on during business hours |

Mixed: **Power BI composite models/aggregations**, Tableau extracts for big dashboards plus live for drill-through. For DirectQuery/Live to be pleasant: serve from **Gold star schemas or MVs**, define primary/foreign key constraints (informational, `RELY`) so BI tools and the optimiser can use them, keep result sets small, cluster on the dashboard filter columns, use a dedicated serverless warehouse with `max_clusters` for concurrency.

#### Tuning tips

- Cloud fetch (large result transfer via cloud storage links) is enabled in Databricks drivers by default for large results: network egress rules must permit access to the storage URLs from the BI server.
- Set `UseNativeQuery=1` (ODBC/JDBC option, driver-specific; verify) when generating custom SQL to avoid driver rewrites, or use "Initial SQL"/`SET` statements for session settings.
- Avoid BI-tool-generated Cartesian queries by modelling relationships correctly. Set row limits.
- Power BI: use the *Databricks* connector (not generic ODBC), enable "Native query" with parameters carefully, set `Catalog`/`Database` in the navigation; for big imports use incremental refresh.
- Tableau: initial SQL, custom SQL vs. views; prefer UC views/MVs so logic is governed and reusable.
- Looker: Databricks dialect; PDT (persistent derived tables) create tables in a scratch schema: grant `CREATE` on only that schema.
- Primary/foreign key constraints (`PRIMARY KEY`, `FOREIGN KEY ... RELY`) are informational (not enforced) but used for optimisation (e.g. join elimination) and BI modelling (verify optimisation coverage).

```sql
ALTER TABLE main.gold.dim_customer ADD CONSTRAINT dim_customer_pk PRIMARY KEY (customer_id) RELY;
ALTER TABLE main.gold.fact_orders ADD CONSTRAINT fact_customer_fk
  FOREIGN KEY (customer_id) REFERENCES main.gold.dim_customer (customer_id);
```

PK columns must be `NOT NULL`. `RELY` tells the optimiser it may trust the constraint without verification: if the data violates it, results can be wrong.

---

### 8. Cost Attribution and Usage Monitoring

#### Cost model recap

- **DBU** (Databricks Unit): normalised unit of processing per hour; price/DBU depends on SKU (SQL Classic/Pro/Serverless, Jobs, All-purpose, DLT tiers, Model Serving, etc.), cloud, region and plan.
- Classic/Pro warehouses: DBUs (Databricks) + cloud VM/storage/network (cloud provider).
- Serverless: single bill (DBUs include infrastructure).
- Storage and egress are billed by the cloud provider.

#### Tagging

Tag hierarchy: **custom tags** on warehouses/clusters/pools/jobs, **budget policies** (serverless attribution; policy tags are applied to serverless usage), and **default tags** (`Vendor`, `Creator`, `ClusterName`, `ClusterId`, `RunName`, `JobId` etc.). Tags flow into `system.billing.usage.custom_tags` and to the cloud bill for classic compute (cloud tags on VMs). Enforce tags with **cluster policies** (fixed/required tag values) and with budget policies for serverless.

#### System tables

```sql
-- DBU consumption by warehouse and day, with list-price cost estimate
SELECT u.usage_date,
       u.usage_metadata.warehouse_id,
       u.sku_name,
       sum(u.usage_quantity)                          AS dbus,
       sum(u.usage_quantity * p.pricing.default)      AS list_cost_usd
FROM system.billing.usage u
JOIN system.billing.list_prices p
  ON u.sku_name = p.sku_name
 AND u.usage_end_time >= p.price_start_time
 AND (p.price_end_time IS NULL OR u.usage_end_time < p.price_end_time)
WHERE u.usage_date >= current_date() - INTERVAL 30 DAYS
  AND u.billing_origin_product = 'SQL'
GROUP BY ALL
ORDER BY list_cost_usd DESC;

-- Attribution by tag
SELECT custom_tags['team'] AS team, sum(usage_quantity) AS dbus
FROM system.billing.usage
WHERE usage_date >= date_trunc('month', current_date())
GROUP BY 1 ORDER BY 2 DESC;
```

Relevant system tables (names as documented; availability varies, enable via the `system` schemas): `system.billing.usage`, `system.billing.list_prices`, `system.compute.clusters`, `system.compute.warehouses`, `system.compute.node_timeline`, `system.query.history`, `system.lakeflow.jobs` / `job_run_timeline`, `system.access.audit`, `system.access.table_lineage`, `system.serving.endpoint_usage`.

Caveats: list price != your negotiated price; usage records for some products lag several hours; classic compute cloud costs are not in `system.billing` (join with cloud cost exports via tags).

#### Query-level attribution

Combine `system.query.history` (duration, user, warehouse) with warehouse DBU/hour to allocate warehouse cost to users/queries proportionally to execution time (approximation; idle time and shared scale-out cost need an allocation policy such as proportional or "idle goes to the owner team").

#### Controls

- **Budgets** (account console) with alerts at thresholds; budget policies for serverless.
- Auto-stop, statement timeouts, max clusters caps, restrict warehouse creation (entitlement `allow-sql-analytics-access`, `CAN_MANAGE` limited).
- **Usage dashboards**: Databricks provides account-level usage dashboards; build your own on system tables with AI/BI dashboards and SQL alerts for anomaly detection (e.g., day-over-day DBU spike > 2x).
- Right-size using: percent of time with queued queries, peak concurrency, spill, average utilisation (system compute tables).

---

### 9. Row-level Security and Column Masking

Unity Catalog fine-grained access control, in increasing order of power and maintenance cost:

| Mechanism | How | Enforced where | Notes |
|---|---|---|---|
| Table/column privileges | `GRANT SELECT ON TABLE`; no column-level grant in UC | UC | Coarse: all or nothing per table |
| Dynamic views | View uses `is_account_group_member()` / `current_user()` | In the view | Works everywhere; consumers query the view, not the table |
| **Row filters** | `ALTER TABLE ... SET ROW FILTER fn ON (cols)` | On the table, all readers | Function returns BOOLEAN |
| **Column masks** | `ALTER TABLE ... ALTER COLUMN c SET MASK fn [USING COLUMNS (...)]` | On the table | Function returns same type as column |
| **ABAC policies** | Tag-driven policies (e.g., all columns tagged `pii=ssn` masked for group X) (verify GA) | Catalog/schema/table scope | Central policy, no per-table DDL |

#### Row filter

```sql
-- mapping table: which user/group sees which region
CREATE TABLE main.gov.region_access (group_name STRING, region STRING);

CREATE OR REPLACE FUNCTION main.gov.rf_region(region STRING)
RETURNS BOOLEAN
RETURN
  is_account_group_member('admins')
  OR EXISTS (SELECT 1 FROM main.gov.region_access a
             WHERE a.region = rf_region.region
               AND is_account_group_member(a.group_name));

ALTER TABLE main.silver.sales SET ROW FILTER main.gov.rf_region ON (region);
ALTER TABLE main.silver.sales DROP ROW FILTER;
```

#### Column mask

```sql
CREATE OR REPLACE FUNCTION main.gov.mask_ssn(ssn STRING)
RETURNS STRING
RETURN CASE WHEN is_account_group_member('hr') THEN ssn
            ELSE concat('***-**-', right(ssn, 4)) END;

ALTER TABLE main.silver.employees ALTER COLUMN ssn SET MASK main.gov.mask_ssn;

-- Mask depending on another column
CREATE OR REPLACE FUNCTION main.gov.mask_salary(salary DECIMAL(12,2), dept STRING)
RETURNS DECIMAL(12,2)
RETURN CASE WHEN is_account_group_member('hr') OR dept = 'public' THEN salary ELSE NULL END;
ALTER TABLE main.silver.employees ALTER COLUMN salary SET MASK main.gov.mask_salary USING COLUMNS (dept);
```

#### Dynamic view

```sql
CREATE OR REPLACE VIEW main.gold.sales_v AS
SELECT order_id,
       CASE WHEN is_account_group_member('finance') THEN amount ELSE NULL END AS amount,
       region
FROM main.silver.sales
WHERE is_account_group_member('global') OR region = 'EMEA';
```

#### Behaviour and caveats

- Filters and masks are evaluated **at query time using the invoking user's identity** (`current_user()`, `is_account_group_member()`; avoid `is_member()` which is workspace-group scoped). They are applied to every query on the table, including MVs/views built on top (the definer vs. invoker semantics differ; the view owner's privileges apply to the base table for views, but a row filter on the base table still evaluates for the *querying* user in current UC behaviour; verify for your scenario and test with a test principal).
- Performance: the function is inlined into the plan. Avoid expensive subqueries (join to a small mapping table is OK, ensure it is small/broadcastable). Masks that call external functions or Python UDFs are slow. Row filters can inhibit some optimisations (e.g., data skipping works if the function reduces to simple predicates; complex logic leads to full scans).
- Information leakage via side channels: filters hide rows, but `COUNT(*)` on a column with a mask, error messages, or timing might leak; masked columns can still be used in `WHERE`/join conditions in some configurations on the *unmasked* value in older behaviour (the mask applies on read; predicates see masked values in current behaviour); test.
- **Compute requirements**: tables with row filters/masks are readable from SQL warehouses and standard (shared) access mode clusters; dedicated (single-user) clusters historically needed to go through serverless fine-grained access control and now support it on newer runtimes; Delta Sharing of tables with filters/masks and some features (shallow clone, streaming reads of filtered tables) have restrictions (verify per release).
- Row filters and masks on a table that is a source of a materialized view: MV refresh uses the owner's view of data (owner must be exempt or the MV will contain masked/filtered data).
- Combine with **tags** (`SET TAGS ('pii' = 'ssn')`) and governed tags for ABAC. Test with `EXECUTE AS`-like approach: use a test group/service principal rather than assuming.
- Mask functions must be deterministic SQL UDFs and the owner of the function needs `EXECUTE`; the table owner manages binding; `APPLY TAG`/`MANAGE` privileges as per docs.

---

### 10. Query Federation

**Lakehouse Federation** lets you query external databases and catalogs from Unity Catalog without ETL, via a **connection** (credentials + host) and a **foreign catalog** (mirrors the external database as a UC catalog).

```
 SELECT ... FROM pg_catalog.public.customers c JOIN main.silver.orders o ...
        │
        ▼ UC resolves foreign catalog -> connection
 Spark/Photon plan:  [JDBC-like scan with pushed-down filters/projection/limit/aggregate...] ──► Postgres
                       joined locally with Delta scan
```

Supported (verify current list): MySQL, PostgreSQL, Microsoft SQL Server, Azure SQL, Oracle, Amazon Redshift, Snowflake, Google BigQuery, Teradata, Azure Synapse, Salesforce Data Cloud, Databricks (another workspace), and **catalog federation** to Hive Metastore, AWS Glue, Iceberg REST catalogs (reading files directly in cloud storage rather than via the remote engine).

#### Setup

```sql
CREATE CONNECTION pg_conn TYPE postgresql
OPTIONS (host 'pg.internal.example.com', port '5432',
         user secret('fed', 'pg_user'), password secret('fed', 'pg_password'));

CREATE FOREIGN CATALOG pg_sales USING CONNECTION pg_conn
OPTIONS (database 'sales');

SELECT c.customer_id, c.segment, sum(o.amount)
FROM pg_sales.public.customers c
JOIN main.silver.orders o ON o.customer_id = c.customer_id
WHERE c.segment = 'enterprise'
GROUP BY ALL;
```

Privileges: `CREATE CONNECTION` on the metastore, `USE CONNECTION`, `CREATE FOREIGN CATALOG` on the connection, then normal UC grants on the foreign catalog (governance, lineage, audit apply). Compute: SQL warehouses Pro/Serverless and UC-enabled clusters on recent DBR (classic SQL warehouse is not supported for federation in many docs: verify). Network: the compute plane must reach the database (serverless needs NCC/private connectivity).

#### Pushdown

The connector pushes **filters, projections, limits, and in newer versions aggregates, joins (same-source), sorts, and some functions** down to the source as generated SQL; what is pushed depends on the connector. View it in `EXPLAIN` (the scan node shows `PushedFilters`, `RemoteSql`). Not pushed items run in Databricks after transferring rows. Practical consequences:

- Always filter on federated tables; unfiltered joins pull full tables across the network.
- Cross-source joins (federated x Delta) execute in Databricks: the planner broadcast-joins the smaller side when statistics allow; stats on foreign tables come from the source (often missing), so use hints (`/*+ BROADCAST(c) */`) or pre-aggregate in a remote view.
- Parallelism: JDBC-based reads may be single-partition by default (a connector-dependent detail); some connectors support partitioning options; for large, repeated use **ingest** (snapshot/CDC) instead of federating.
- Federation is **read-only** (no INSERT/UPDATE to foreign catalogs, except via specific connectors; generally read-only).
- Source load: BI dashboards hitting a federated OLTP database in DirectQuery mode can overload it: use read replicas, materialised snapshots (`CREATE MATERIALIZED VIEW ... AS SELECT * FROM pg_sales.public.customers`) or Gold tables.
- Type mapping: unsupported source types may be surfaced as strings or excluded; check column mapping docs.
- Case sensitivity and identifier quoting differ by source; `SHOW SCHEMAS IN pg_sales`.

When to federate vs. ingest:

| Federate | Ingest |
|---|---|
| Ad hoc exploration, migration discovery, small reference lookups | Large tables, repeated queries, joins at scale |
| Data must stay in place (residency/policy) | Need performance isolation from the source |
| One-off analysis | Need history/CDC, Delta features (time travel, Z-order) |

Also related: **Delta Sharing** (open protocol for sharing Delta tables to other organisations/platforms; Module 06 topic 15) and **Lakeflow Connect** managed ingestion connectors.

---

## Deep-dive Q&A

**Q1. (Intermediate) A dashboard query takes 40 s on a Small warehouse. Should you move to a Large? Walk through the decision.**
Do not guess; read the Query Profile first. If time is dominated by scan with large `bytes read`, no spill, and good parallelism, scaling up usually shortens runtime near-linearly (for example Small at about 12 DBU/h to Large at about 40 DBU/h is roughly 3.3x the cost rate for about 3.3x the compute) so cost per query can stay flat or drop. If the profile shows poor file pruning (reading 95% of files for a selective filter), fix layout (clustering/Z-order, non-sargable predicate) instead: the bytes shouldn't be read at all. If time is waiting in queue, scale out (max clusters), not up. If it spills in a join/aggregation, scale up (more memory per cluster) or reduce cardinality. Test with `SET use_cached_result = false` to avoid cache distortion.

**Q2. (Intermediate) What is the difference between min/max clusters and cluster size on a SQL warehouse?**
Size is the per-cluster capacity (vertical): each query executes on one cluster, so size determines single-query speed and memory. Min/max clusters (horizontal) add identical clusters to serve more *concurrent* queries; a single query never spreads across clusters. Autoscaling responds to queued queries; a max of 1 means no scale-out (queries queue at capacity).

**Q3. (Intermediate) Why is serverless often cheaper than classic even with a higher DBU rate?**
Classic bills DBUs plus separate cloud VM costs, and takes minutes to start so you leave a longer auto-stop (idle paid time) or run it always-on. Serverless starts in seconds, so auto-stop can be 1-5 minutes, it autoscales faster (less over-provisioning), includes infrastructure in one rate, and pools capacity across customers. Break-even depends on utilisation: a warehouse that is busy 24x7 at high utilisation may be cheaper classic (especially with committed-use discounts and spot); bursty BI/ad hoc loads favour serverless. Always compare total cost from billing data.

**Q4. (Advanced) Explain what happens when a query contains a Python UDF on a Photon warehouse.**
Photon cannot execute arbitrary Python. The plan has a fallback boundary: Photon operators below produce columnar batches, a `ColumnarToRow`/Arrow transition feeds a `ArrowEvalPython`/`BatchEvalPython` node that ships data to Python worker processes, and the output feeds JVM (or Photon again, after a row-to-columnar transition) operators. Costs: serialisation, Python interpretation, loss of whole-stage fusion. Mitigations: replace with built-in SQL functions, Pandas/Arrow UDFs (vectorised), or SQL UDFs (Unity Catalog SQL functions are inlined and stay in Photon). On SQL warehouses, Python UDFs are Unity Catalog-registered functions running in an isolated sandbox with additional overhead.

**Q5. (Advanced) How do you tell from a query profile that Photon did not fully accelerate a query, and what are common causes?**
The Photon percentage of task time in the profile summary is low, and the plan shows non-`Photon*` physical nodes (e.g., `SortMergeJoin`, `HashAggregate`, `ColumnarToRow`, `BatchEvalPython`). Causes: UDFs, unsupported expressions/data types or data sources, certain `LATERAL VIEW`/generator patterns, RDD-based operations, some complex window or sort configurations, and operations on tables read via connectors that produce row-based scans. The "Photon explanation" text in the profile (and `EXPLAIN` annotations) lists the reason per node. Fix by rewriting the expression, or pre-materialising the problematic part into a table.

**Q6. (Intermediate) A streaming table is defined as `SELECT * FROM STREAM(bronze)`. You fix a bug in the SELECT and refresh. Why are historical rows still wrong?**
Streaming tables process each input row once; they have no retroactive recompute. A normal refresh only handles new data using the new definition (for some definition changes it may require a full refresh; changing logic in ways Spark can't reconcile with existing checkpoint state may error). To reprocess, run `REFRESH STREAMING TABLE ... FULL`, which truncates and re-reads all source data, which is only safe if the source retains all history (Delta Bronze, files still present; not a Kafka topic with expired retention). Protect irrecoverable sources with `pipelines.reset.allowed = false`.

**Q7. (Advanced) When does a materialized view refresh incrementally vs. fully, and how do you find out which happened?**
The engine analyses the MV query and the source change information. Incremental refresh is possible for supported operator patterns (filters, projections, inner/outer joins, aggregations with supported functions, unions...) when the sources expose row-level changes (Delta with row tracking/CDF-like info, deletion vectors on serverless) and the query is deterministic. Non-deterministic functions, unsupported expressions, `LIMIT`/non-supported window patterns, or too many changed rows (a cost model decides recompute is cheaper) lead to full recompute. Check the pipeline event log's `planning_information` event for the chosen technique (e.g. `NO_OP`, incremental variants, `FULL_RECOMPUTE`) and any reason it was not incremental. To improve: enable row tracking and DVs on sources, remove non-deterministic expressions, avoid unsupported operators in the MV (push them to a downstream view).

**Q8. (Intermediate) Embedded vs. viewer credentials in an AI/BI dashboard: which one for a table with row filters?**
Viewer (individual) credentials, because with embedded credentials all viewers see data as the publisher (a privileged user, whose row filter result applies to everyone). Viewer credentials evaluate each viewer's identity so row filters/masks differ per user, at the cost of requiring each viewer to have warehouse access and table privileges and losing shared result caching across users (cache is per-user-permission context).

**Q9. (Advanced) A Power BI DirectQuery report on Databricks is slow and costly. What do you change?**
(1) Point it at Gold star schemas/materialized views, not Silver/raw tables; (2) cluster the tables on the typical slicer columns; (3) add informational PK/FK constraints with `RELY` and model proper relationships to avoid cross joins; (4) use a dedicated serverless warehouse with max clusters sized for peak concurrency and auto-stop 5-10 min so business hours are warm; (5) reduce visuals per page (each visual = one query; each slicer change = N queries); (6) use Power BI aggregation tables or composite model (Import aggregates + DirectQuery detail), or Import mode if freshness allows; (7) use the Databricks connector with SSO only if per-user policies are required, because shared credentials allow better caching; (8) check for non-sargable predicates in generated SQL (`CAST(date AS text)`); (9) ensure statistics/predictive optimization are on.

**Q10. (Intermediate) How would you find the top 10 most expensive users on a shared warehouse last month?**
Join `system.query.history` (per-query `total_duration_ms`/`execution_duration_ms`, `executed_by`, warehouse id) with the warehouse DBU spend from `system.billing.usage` (filtered by `usage_metadata.warehouse_id`) and allocate warehouse cost proportionally to execution time per user. State assumptions: idle cluster time is spread proportionally or assigned to a team; concurrent queries share a cluster, so duration-weighting overstates heavy-concurrency periods; use `read_bytes` or task time (`total_task_duration_ms`) as an alternative weighting where available.

```sql
WITH wh_cost AS (
  SELECT usage_metadata.warehouse_id AS wid, sum(usage_quantity) AS dbus
  FROM system.billing.usage
  WHERE usage_date >= date_trunc('month', add_months(current_date(), -1))
    AND usage_date <  date_trunc('month', current_date())
    AND billing_origin_product = 'SQL'
  GROUP BY 1),
q AS (
  SELECT compute.warehouse_id AS wid, executed_by, sum(execution_duration_ms) AS ms
  FROM system.query.history
  WHERE start_time >= date_trunc('month', add_months(current_date(), -1))
    AND start_time <  date_trunc('month', current_date())
  GROUP BY 1, 2)
SELECT q.executed_by,
       sum(w.dbus * q.ms / sum(q.ms) OVER (PARTITION BY q.wid)) AS allocated_dbus
FROM q JOIN wh_cost w USING (wid)
GROUP BY 1 ORDER BY 2 DESC LIMIT 10;
```

(Column paths such as `compute.warehouse_id` reflect the documented schema at the time of writing; verify with `DESCRIBE`.)

**Q11. (Intermediate) What is the difference between a dynamic view and a row filter/column mask? When do you still use dynamic views?**
Dynamic views embed security logic in a *view*; users must query the view and be denied access to the base table, otherwise they bypass the logic. Row filters/masks attach to the *table* and apply to every reader, so there is no unprotected path, and no duplicated logic across views. Dynamic views are still useful for cross-table projections, computed security outputs, and on compute/features where filters/masks have limitations, or when you want different policies per consumer-facing view.

**Q12. (Advanced) A row-filter function with a subquery against a mapping table makes queries 10x slower. Diagnose.**
The function body is inlined into every query on the table. A correlated `EXISTS` against a large/unclustered mapping table becomes a join (or worse, a nested-loop/ per-row evaluation) at the base-table scan; it can block file skipping, partition pruning, or push-down because the filter isn't a simple predicate. Fixes: keep the mapping table tiny and make sure it broadcasts (statistics, `ANALYZE`), reduce the logic to simple predicates on partition/cluster columns (`region IN (SELECT ...)` semi join), resolve group membership once via `is_account_group_member` conditions rather than table lookups, or denormalise an `owner_group` column into the data and filter `is_account_group_member(owner_group)`. Verify in the profile that the filter is applied before the scan metrics (and pruning still occurs).

**Q13. (Intermediate) What can and can't Lakehouse Federation push down, and why does it matter?**
It generates SQL for the source, pushing filters, projections, limits and (connector dependent) aggregates, sorts, simple functions and sometimes joins. Anything not pushed is executed in Databricks after fetching rows over the network. Joining a federated table with a Delta table without a filter pulls the entire remote table. Always check the scan node in `EXPLAIN` for pushed predicates, add selective filters, and use a remote view or materialised snapshot for heavy repeated queries.

**Q14. (Advanced) You enabled `SET use_cached_result = false` and benchmark A vs B. B is 3x faster in the first run, equal in the second. What happened?**
Disk (IO) cache warm-up: the first execution populated local SSD caches (and OS page cache), so the second query benefited regardless of its plan. Always compare cold vs. cold (restart warehouse or use different tables/predicates) and warm vs. warm, run multiple iterations, and check "bytes read from cache" in the profile. Result cache must be disabled, otherwise the second run may return instantly.

**Q15. (Intermediate) Why can a seemingly selective query on a Delta table scan every file?**
Because file skipping uses min/max statistics for the first 32 columns, and data isn't clustered on the filter column (each file's min/max spans the whole domain), or the predicate isn't sargable (function on the column, implicit cast, `LIKE '%x'`), or the column falls outside the stats columns, or stats are missing on files written by external engines. Fix with `CLUSTER BY`/Z-order, rewrite predicates, set `delta.dataSkippingStatsColumns`, run `ANALYZE TABLE ... COMPUTE DELTA STATISTICS` where needed (or let predictive optimization manage it).

**Q16. (Advanced) How do primary and foreign key constraints affect Databricks SQL, given that they aren't enforced?**
They are informational metadata for tools and the optimiser. With `RELY`, the optimiser can use them to eliminate redundant joins/aggregations (e.g., join elimination when a dimension's PK guarantees no row multiplication and no columns are selected from it). BI tools read them to auto-model relationships. Risk: Databricks does not validate them; if data violates a `RELY` constraint, optimised plans can return wrong results. Enforce via DQ checks (expectations) in the pipeline.

**Q17. (Intermediate) What privilege and ownership issues arise when scheduling a materialized view refresh?**
The MV/ST is owned by its creator; its backing pipeline runs as the owner, so the owner needs `SELECT` on all sources (and exemption from row filters/masks if the MV should hold complete data). Consumers need `SELECT` on the MV only. If the owner leaves the company or the identity is deactivated, refreshes fail; transfer ownership to a service principal or group. Use `GRANT REFRESH` for others to trigger refreshes (verify privilege name), and prefer service-principal-owned objects created by deployment pipelines.

**Q18. (Advanced) Why does the SQL warehouse show high "waiting at capacity" yet CPU utilisation looks low?**
Admission limits concurrent queries per cluster independent of CPU (classic: fixed slot-like limit; serverless IWM: predicted cost based). Many small/medium queries can saturate admission while CPU is idle (e.g., I/O-bound queries waiting on cloud storage or federation). Increase `max_num_clusters` or use serverless IWM, break out heavy ad hoc users to a separate warehouse, and reduce I/O latency (disk cache, fewer files).

---

## Worked examples

### Example A — Designing the serving layer for a sales dashboard (MV + clustering + serverless)

Problem: A dashboard on `main.silver.orders` (6 B rows, 4 TB) joins to customers and aggregates revenue by day/region/segment; 200 users hit it at 09:00. Each load runs 25-60 s on a Medium warehouse and queues.

Solution:

```sql
-- 1. Enable incremental-refresh friendliness on the sources
ALTER TABLE main.silver.orders SET TBLPROPERTIES (
  'delta.enableRowTracking' = 'true',
  'delta.enableDeletionVectors' = 'true');

-- 2. Precompute the dashboard dataset
CREATE MATERIALIZED VIEW main.gold.revenue_by_day
  CLUSTER BY (order_date, region)
  SCHEDULE CRON '0 15 * * * ?' AT TIME ZONE 'UTC'
AS
SELECT o.order_date, o.region, c.segment,
       sum(o.amount) AS revenue, count(*) AS orders, count(DISTINCT o.customer_id) AS customers
FROM main.silver.orders o
JOIN main.gold.dim_customer c ON o.customer_id = c.customer_id AND c.is_current
WHERE NOT o._deleted
GROUP BY o.order_date, o.region, c.segment;
```

Dashboard dataset: `SELECT * FROM main.gold.revenue_by_day WHERE order_date BETWEEN :start AND :end AND region IN (:regions)`. Warehouse: serverless Small, `max_num_clusters = 3`, auto-stop 5 min, tag `team=analytics`.

What happens under the hood:

1. The MV is created by a serverless pipeline; the first refresh is a full computation (scan 4 TB, shuffle for aggregation) once; later refreshes read only changed source files/rows (via row-tracking/change info), merge the changed groups into the stored result (technique shown in event log `planning_information`).
2. Dashboard queries now scan a ~50 MB clustered Delta table: data skipping on `(order_date, region)` prunes to a handful of files; Photon vectorised scan returns in sub-second.
3. A 09:00 stampede with 200 viewers issues ~1000 small queries; result cache serves repeats with identical parameters; scale-out to 3 clusters absorbs concurrency.
4. `COUNT(DISTINCT customer_id)` limits incremental refresh capability (distinct aggregates are not additive across groups, often forcing recompute for affected groups or fully); if refresh falls back to `FULL_RECOMPUTE`, replace by `approx_count_distinct` or compute customers in a separate MV. Verify technique after a refresh.

### Example B — Cost attribution report and anomaly alert

```sql
-- Daily DBU by team tag with 7-day trailing average and anomaly flag
CREATE OR REPLACE VIEW main.ops.team_dbu_daily AS
WITH d AS (
  SELECT usage_date, coalesce(custom_tags['team'], 'UNTAGGED') AS team,
         sum(usage_quantity) AS dbus
  FROM system.billing.usage
  WHERE usage_date >= current_date() - INTERVAL 60 DAYS
  GROUP BY 1, 2)
SELECT *,
       avg(dbus) OVER (PARTITION BY team ORDER BY usage_date ROWS BETWEEN 7 PRECEDING AND 1 PRECEDING) AS trailing_avg,
       dbus > 2 * avg(dbus) OVER (PARTITION BY team ORDER BY usage_date ROWS BETWEEN 7 PRECEDING AND 1 PRECEDING) AS is_spike
FROM d;

-- Alert query (returns the count of spiking teams yesterday)
SELECT count(*) AS spiking_teams
FROM main.ops.team_dbu_daily
WHERE usage_date = current_date() - INTERVAL 1 DAY AND is_spike AND dbus > 100;
```

Configure a SQL Alert on `spiking_teams > 0`, evaluated daily at 09:00 on a serverless 2X-Small warehouse, notifying the FinOps channel. Under the hood: system tables are Delta tables managed by Databricks; usage rows appear with a few hours of latency, hence evaluating *yesterday* in the morning; `UNTAGGED` surfaces policy gaps, which should be closed with cluster policies (mandatory `team` tag) and budget policies for serverless.

### Example C — Row filter + column mask with a governed mapping table

```sql
CREATE TABLE main.gov.user_region (user_group STRING, region STRING);
INSERT INTO main.gov.user_region VALUES ('sales_emea','EMEA'), ('sales_amer','AMER');

CREATE OR REPLACE FUNCTION main.gov.rf_sales(region STRING)
RETURN is_account_group_member('sales_admins')
    OR EXISTS (SELECT 1 FROM main.gov.user_region m
               WHERE m.region = rf_sales.region AND is_account_group_member(m.user_group));

CREATE OR REPLACE FUNCTION main.gov.mask_email(e STRING)
RETURN CASE WHEN is_account_group_member('pii_readers') THEN e
            ELSE regexp_replace(e, '(^.)[^@]*(@.*$)', '$1***$2') END;

ALTER TABLE main.silver.customers SET ROW FILTER main.gov.rf_sales ON (region);
ALTER TABLE main.silver.customers ALTER COLUMN email SET MASK main.gov.mask_email;
```

Testing: run as a member of `sales_emea` only: `SELECT region, email FROM main.silver.customers` returns EMEA rows with masked emails. Verify using a test service principal rather than impersonation assumptions. Under the hood: at analysis time the analyser wraps the table scan in a `Filter(rf_sales(region))` and projects `mask_email(email)` in place of `email`; the SQL UDF body is inlined, `is_account_group_member` evaluates for the invoking identity, and the `EXISTS` becomes a semi join with the small mapping table (broadcast). The MV pitfall: a materialized view created by an owner not in `sales_admins` would contain only that owner's rows and masked emails for everyone.

---

## Cheat sheet

| Area | Item | Detail |
|---|---|---|
| Warehouse | Types | Classic, Pro, Serverless |
| Warehouse | Sizes | 2X-Small ... 4X-Large; each step ~2x compute and DBU rate |
| Warehouse | Scale-out | `min_num_clusters`, `max_num_clusters` (default 1/1) |
| Warehouse | Idle | `auto_stop_mins` (serverless can be 1) |
| Session | Disable result cache | `SET use_cached_result = false;` |
| Session | Timeout | `STATEMENT_TIMEOUT` (default 172800 s) |
| Session | ANSI | `ANSI_MODE` default true on DBSQL |
| Photon | Plan nodes | `PhotonScan`, `PhotonGroupingAgg`, `PhotonBroadcastHashJoin`, ... |
| Photon | Not accelerated | Python/Scala UDFs, RDD ops |
| Profile | Look at | files pruned vs read, spill, join type, Photon %, queue time |
| MV | Create | `CREATE MATERIALIZED VIEW ... [CLUSTER BY] [SCHEDULE ...] AS SELECT` |
| MV | Refresh | `REFRESH MATERIALIZED VIEW name` |
| ST | Create | `CREATE OR REFRESH STREAMING TABLE ... AS SELECT ... FROM STREAM ...` |
| ST | Full reprocess | `REFRESH STREAMING TABLE name FULL` (protect with `pipelines.reset.allowed=false`) |
| Ingest | Files | `read_files(path, format => ...)`, `read_kafka(...)` |
| Constraints | Informational | `PRIMARY KEY`, `FOREIGN KEY`, `RELY` |
| Security | Row filter | `ALTER TABLE t SET ROW FILTER fn ON (col)` / `DROP ROW FILTER` |
| Security | Mask | `ALTER TABLE t ALTER COLUMN c SET MASK fn [USING COLUMNS (...)]` / `DROP MASK` |
| Identity fns | `is_account_group_member()`, `current_user()` | Prefer account-level group check |
| Federation | Setup | `CREATE CONNECTION`, `CREATE FOREIGN CATALOG` |
| System tables | Billing | `system.billing.usage`, `system.billing.list_prices` |
| System tables | Queries | `system.query.history` |
| System tables | Audit/lineage | `system.access.audit`, `system.access.table_lineage` |
| API | Statements | `POST /api/2.0/sql/statements` (`EXTERNAL_LINKS` for large results) |
| API | History | `GET /api/2.0/sql/history/queries` |
| Params | Named | `:param`, `IDENTIFIER(:name)` for objects |

---

## Quiz

**1.** A single large aggregation query spills to disk on a Medium warehouse and nothing is queued. Best first action?
A. Increase max clusters. B. Increase warehouse size. C. Decrease auto-stop. D. Enable result cache.

**2.** What does Photon NOT accelerate?
A. Hash joins. B. Delta MERGE. C. Python UDF logic. D. Parquet scans.

**3.** A streaming table's query logic was fixed. To correct historical rows you must:
A. Run a normal refresh. B. Run a full refresh (if the source retains history). C. Nothing; it self-heals. D. Drop the checkpoint folder manually in storage.

**4.** Which publishing mode in AI/BI dashboards makes row filters apply per viewer?
A. Embedded credentials. B. Viewer (individual) credentials. C. Public link. D. Both equally.

**5.** Which is true of primary key constraints in Unity Catalog?
A. They are enforced on write. B. They are informational; `RELY` lets the optimiser trust them. C. They create an index. D. They're only for Hive tables.

**6.** Which table is the best source for DBU attribution per tag?
A. `system.query.history` B. `system.billing.usage` C. `system.access.audit` D. `information_schema.tables`

**7.** A federated query joining a remote table with a Delta table is slow because:
A. Federation is always slow. B. Missing filter pushdown pulls too many rows across the network. C. Delta is slow on joins. D. Unity Catalog blocks joins.

**8.** A column mask function should use which identity check for account-level groups?
A. `is_member()` B. `is_account_group_member()` C. `current_database()` D. `session_user()` only

**9.** A dashboard query with identical text/params run twice returns instantly the second time. This is due to:
A. Photon. B. Result cache. C. Z-order. D. Auto-stop.

**10.** A materialized view keeps doing full recomputes. Likely cause?
A. It has a `CLUSTER BY` clause. B. It uses a non-deterministic function or an unsupported operator. C. It's on serverless. D. It has a COMMENT.

<details markdown="1">
<summary>Answers</summary>

1. **B** - Spill is a per-query memory issue; scale up (size), not out.
2. **C** - Python UDFs run outside Photon.
3. **B** - ST processes rows once; only a full refresh reprocesses, and only if the source still has the data.
4. **B** - Viewer credentials evaluate each viewer's identity against filters/masks.
5. **B** - PK/FK are informational; `RELY` allows optimisation use.
6. **B** - `system.billing.usage` holds DBU records with `custom_tags`.
7. **B** - Unpushed filters mean the remote table is transferred and processed in Databricks.
8. **B** - `is_account_group_member()` checks account-level groups.
9. **B** - Result cache returns the stored result for identical query and data version.
10. **B** - Non-determinism/unsupported operators force `FULL_RECOMPUTE`.

</details>

---

## Scenario-based problems

### Scenario 1 — Monday-morning dashboard stampede (Design)

**Symptoms:** At 08:55-09:15 on weekdays, 300 analysts open an executive dashboard on a classic Pro warehouse (Medium, min 1, max 2, auto-stop 30 min but weekends idle). The warehouse restarts Monday (4-5 minutes), queries queue for up to 3 minutes, and the CFO's first view fails with a timeout. Costs: ~$9k/month.

<details markdown="1">
<summary>Solution</summary>

Root causes: cold start on Monday, insufficient scale-out at peak, and each user computing heavy queries. Actions:

1. Move to **serverless** (starts in seconds), auto-stop 5 minutes; no need to leave it on all weekend. Max clusters 4-6 (cap cost), size Small/Medium based on profile.
2. **Precompute** dataset queries into materialized views/Gold tables refreshed at 08:30 by a Workflow (so the SQL task refreshes MVs then touches dashboards), cutting per-query time from tens of seconds to sub-second.
3. **Warm cache**: scheduled dashboard refresh at 08:45 (publishes results and fills result/disk cache).
4. Use *embedded credentials* if all viewers see the same data (shared cache hits) and no row-level security applies; otherwise viewer credentials and accept lower cache sharing.
5. Alert if p95 queue time > 10 s via `system.query.history`.

Cost effect: idle weekend/overnight spend disappears; precomputation reduces peak DBUs; expected savings 30-60% (verify with billing data after change).
</details>

### Scenario 2 — Selective query reads the whole table (Coding)

**Symptoms:** `SELECT * FROM main.silver.events WHERE date_format(event_ts, 'yyyy-MM-dd') = '2025-03-14' AND user_id = 'u-9921'` takes 90 s and reads 4.2 TB (the whole table, 30,000 files). Table has no partitioning; `user_id` is a UUID string, 40 B rows/day over 2 years. Starter:

```sql
SELECT * FROM main.silver.events
WHERE date_format(event_ts, 'yyyy-MM-dd') = '2025-03-14'
  AND user_id = 'u-9921';
```

<details markdown="1">
<summary>Solution</summary>

Problems: (1) predicate on `date_format(event_ts)` is non-sargable: no min/max skipping; (2) table is not clustered on `event_ts`/`user_id`; (3) `SELECT *` on wide table.

```sql
-- Rewrite predicate
SELECT event_id, event_ts, user_id, event_type
FROM main.silver.events
WHERE event_ts >= TIMESTAMP '2025-03-14' AND event_ts < TIMESTAMP '2025-03-15'
  AND user_id = 'u-9921';

-- Layout: liquid clustering (new/existing Delta tables on supported runtimes)
ALTER TABLE main.silver.events CLUSTER BY (event_ts, user_id);
OPTIMIZE main.silver.events;       -- clustering applied incrementally; first run on a 4 TB table is heavy: run on a larger warehouse/job
```

If clustering isn't available: `CREATE TABLE ... PARTITIONED BY (event_date)` using a generated column `event_date DATE GENERATED ALWAYS AS (CAST(event_ts AS DATE))` and `OPTIMIZE ... ZORDER BY (user_id)`. Reasoning: with the sargable timestamp range, file min/max on `event_ts` prunes to ~1/730 of files if data was ingested roughly in time order (which is common, so even before clustering the range predicate alone helps); clustering on `user_id` within the day cuts the 1/730 slice further by 10-100x. Verify in the profile: files pruned should rise from ~0% to >99%. Do not rely on bloom filters here; clustering is simpler and well supported.
</details>

### Scenario 3 — Leaked rows through an MV (Security)

**Symptoms:** A new materialized view `main.gold.sales_summary` is built over `main.silver.sales`, which has a row filter by region. Analysts in the EMEA group can see AMER numbers in the MV. Owner of the MV is a data engineer in the `global_admins` group.

<details markdown="1">
<summary>Solution</summary>

The MV refresh runs as its owner, who is exempt from the row filter (member of `global_admins`), so the stored result contains all regions. Row filters on the *source* do not re-apply to the MV's stored data for other readers; the MV is its own table. Options:

1. Apply the same row filter to the MV: `ALTER MATERIALIZED VIEW main.gold.sales_summary SET ROW FILTER ... ON (region)` (supported on MVs: verify for your release) and ensure the MV exposes `region` as a column (not aggregated away).
2. Or create per-region MVs / expose via a dynamic view with `is_account_group_member` logic.
3. Or make the MV owner a service principal that is *not* exempt, producing only restricted data (fits only single-audience cases).
4. Add a governance test: a CI job that queries gold objects as a test principal per group and asserts allowed regions.

Lesson: security does not propagate transitively through materialised copies; always re-attach policies (or use tag-based ABAC) on derived tables.
</details>

### Scenario 4 — Runaway federation queries hammer production Postgres (Operations)

**Symptoms:** Analysts query `pg_prod.public.orders` (1.8 B rows) via Lakehouse Federation, joining to Delta. The OLTP primary shows CPU saturation 09:00-11:00 and replication lag. Constraint: analysts need near-real-time (< 15 min) order data; DBA refuses direct heavy reads on primary.

<details markdown="1">
<summary>Solution</summary>

1. Immediate: revoke `USE CONNECTION`/`SELECT` on the foreign catalog for broad groups; point the connection at a read replica.
2. Check `EXPLAIN` for the offending queries: missing pushed filters or aggregates cause full table pulls.
3. Replace federation for this workload with ingestion: Debezium or managed CDC (Lakeflow Connect) from the replica into Bronze, `AUTO CDC` to Silver (see Module 10), and expose a materialized view for analysts. Freshness 1-5 min for CDC, meeting the 15 min requirement with zero analyst load on OLTP.
4. Keep federation only for small reference lookups and discovery, with a guardrail: a dedicated small warehouse with `STATEMENT_TIMEOUT = 300` for the federated catalog users.
5. Document the policy: "federate to explore, ingest to operate."
</details>

### Scenario 5 — Query history reconciliation (Coding)

**Symptoms:** FinOps wants a weekly table listing, per warehouse, p50/p95 queue time, p95 total duration, % of queries fully cached, and total bytes read, to decide right-sizing. Write a query against `system.query.history`. Starter:

```sql
-- TODO: aggregate per warehouse per week
SELECT * FROM system.query.history LIMIT 10;
```

<details markdown="1">
<summary>Solution</summary>

```sql
SELECT
  compute.warehouse_id                                           AS warehouse_id,
  date_trunc('week', start_time)                                 AS week,
  count(*)                                                       AS queries,
  percentile_approx(waiting_at_capacity_duration_ms, 0.5)        AS p50_queue_ms,
  percentile_approx(waiting_at_capacity_duration_ms, 0.95)       AS p95_queue_ms,
  percentile_approx(total_duration_ms, 0.95)                     AS p95_total_ms,
  avg(CASE WHEN from_result_cache THEN 1.0 ELSE 0.0 END)         AS result_cache_hit_rate,
  sum(read_bytes) / pow(1024, 4)                                 AS tb_read
FROM system.query.history
WHERE start_time >= current_date() - INTERVAL 90 DAYS
  AND execution_status = 'FINISHED'
  AND compute.warehouse_id IS NOT NULL
GROUP BY 1, 2
ORDER BY 2 DESC, 1;
```

Interpretation: high p95 queue with low CPU means scale out/ IWM; high p95 total with low queue and high bytes means scale up or fix layout; high cache-hit rate means dashboards are well-served and the warehouse could be smaller/stop sooner. Column names (`from_result_cache`, `execution_status`, `waiting_at_capacity_duration_ms`) reflect the documented schema as I recall it: check `DESCRIBE system.query.history` and adapt. Schedule as a Workflow SQL task writing to a Delta table via `CREATE OR REPLACE TABLE ... AS` or `INSERT OVERWRITE` for idempotency.
</details>

---

## Separate warehouse queue time from execution

A dashboard takes 12 seconds twice. Compare timestamps for submission, execution start and completion before changing compute. This trace ignores client rendering and assumes synchronized clocks.

```python
for submitted, started, finished in [(0, 10, 12), (20, 21, 32)]:
    print("queued", started - submitted, "running", finished - started)
```

```text
queued 10 running 2
queued 1 running 11
```

## Review questions

**1. Which query points toward a concurrency problem?**

The first spends ten seconds waiting. Check overlapping dashboard refreshes and warehouse startup before tuning SQL.

**2. What do you inspect for the second?**

Compare bytes scanned, partition pruning and join cardinalities in the query profile.

**3. How can caching distort this comparison?**

A warm result may skip the expensive execution. Label cache hits and compare equivalent inputs.

## References

- Databricks documentation home (Databricks SQL, SQL warehouses, Unity Catalog, system tables, Lakehouse Federation, materialized views, SQL language reference; use the cloud selector for AWS/Azure/GCP): https://docs.databricks.com/
- Photon paper: Behm et al., "Photon: A Fast Query Engine for Lakehouse Systems", SIGMOD 2022.
- Armbrust et al., "Lakehouse: A New Generation of Open Platforms that Unify Data Warehousing and Advanced Analytics", CIDR 2021.
- Armbrust et al., "Delta Lake: High-Performance ACID Table Storage over Cloud Object Stores", PVLDB 2020.
- Delta Lake: https://delta.io/ and https://docs.delta.io/
- Apache Spark SQL guide: https://spark.apache.org/docs/latest/sql-programming-guide.html
- Databricks SDK for Python: https://databricks-sdk-py.readthedocs.io/
- Databricks Terraform provider: https://registry.terraform.io/providers/databricks/databricks/latest/docs
- Databricks SQL connector for Python: https://pypi.org/project/databricks-sql-connector/
- Kimball & Ross, *The Data Warehouse Toolkit* (dimensional modelling for BI).
- Databricks release notes: reachable from the docs home page above (navigate to Release notes; deep link intentionally omitted).
