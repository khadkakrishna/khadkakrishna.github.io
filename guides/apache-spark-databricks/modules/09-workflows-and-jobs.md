# Module 09 — Databricks Workflows and Jobs

> **TLDR:** How Databricks Jobs orchestrate multi-task pipelines (task types, triggers, dependencies, parameters, retries, repair, policies, monitoring, APIs, Airflow and cost) and how to make every run idempotent and recoverable.

## What you'll be able to do

- Model a pipeline as a multi-task Databricks job: choose task types, dependencies, run-if conditions, parameters and compute.
- Select and configure triggers (cron, periodic, file arrival, table update, continuous) and reason about their failure and concurrency semantics.
- Implement retries, timeouts, repair runs and alerting that produce idempotent, recoverable pipelines.
- Enforce governance at scale with cluster policies and budget/cost controls.
- Drive jobs from the CLI, REST API, SDK, Asset Bundles and Apache Airflow.
- Analyse job cost and choose between job compute, all-purpose and serverless.

Prerequisites: [Module 08 (platform, clusters, CLI/REST)](08-databricks-platform.md), [Module 07 (streaming triggers)](07-structured-streaming.md), [Module 06 (Delta Lake)](06-delta-lake.md). Follow-ups: [Module 10 (data engineering patterns)](10-data-engineering-patterns.md), [Module 13 (monitoring and observability)](13-monitoring-and-observability.md).

Naming note: Databricks has been rebranding Workflows and Delta Live Tables under "Lakeflow" (Lakeflow Jobs, Lakeflow Declarative Pipelines). The underlying Jobs API and concepts are unchanged; this page uses "Workflows/Jobs" and "DLT pipeline", and flags where the UI naming may differ. Field names below are from the Jobs API 2.1/2.2 JSON; limits and newer fields change often, so treat any number marked "verify" as a pointer to the docs, not a fact to memorise.

How to read this module: sections 1-6 are the job model (what a job is, how it starts, how tasks depend on each other, how it fails and recovers). Sections 7-8 are governance and operations. Sections 9-12 are engineering practice (idempotency, automation, Airflow, cost). The worked examples and scenarios combine everything; the review questions at the end are interview-style.

---

## The mental model in one picture

Three ideas explain most job behaviour:

1. **The scheduler lives in the control plane, the work runs in the compute plane.** The Jobs service evaluates triggers, creates a run, resolves parameters and dynamic values, and asks for compute (a job cluster, a SQL warehouse, serverless, or a pipeline update). Your code never runs in the control plane; it only reports state back. That is why a job can be "running" (waiting for a cluster) while nothing of yours has executed yet, and why cluster launch failures look different from code failures.
2. **A run is a snapshot.** When a run starts, it freezes the job settings and the resolved parameters. Editing the job afterwards does not change an in-flight run, and a repair run reuses the original snapshot unless you override parameters.
3. **Every task attempt starts from the top.** There is no checkpoint inside a notebook or a wheel entry point. Retries, repairs and duplicate triggers all mean "execute this task body again", so correctness comes from idempotent writes, not from the scheduler.

```mermaid
sequenceDiagram
    participant T as "Trigger (cron, file, table, API)"
    participant J as "Jobs service (control plane)"
    participant C as "Compute (job cluster / serverless / warehouse)"
    participant D as "Delta tables (UC)"
    T->>J: fire
    J->>J: check max_concurrent_runs and queue
    J->>J: create run, resolve parameters
    J->>C: provision compute for ready tasks
    C->>D: task reads and writes data
    C-->>J: task state, task values, output
    J->>J: evaluate depends_on and run_if
    J-->>T: run result, notifications
```

---

## 1. Workflows overview: multi-task jobs

A **job** is the unit of orchestration: a named collection of **tasks** (a DAG), triggers, parameters, compute definitions, notifications, permissions and a `run_as` identity. A **run** is one execution of a job; each task in a run has its own **task run** with its own state, logs, output and (optionally) compute.

```
Job (definition)                       Run (instance)                     Task run
  tasks[] + depends_on     --trigger-->  run_id, state, parameters  --->  run_id per task, attempt number
  job_clusters[]                         start/end, trigger type           own cluster or shared job cluster
  trigger/schedule/queue/notifications   repair history                    output (notebook exit / task values)
```

Why multi-task jobs matter:

- Native DAG orchestration with no external scheduler; dependency edges, conditions (`run_if`), for-each loops and if/else condition tasks.
- **Shared job clusters** amortise start-up across tasks (one cluster per `job_cluster_key`, created at the first task needing it and kept until the last task using it ends).
- **Repair runs**: rerun only failed tasks and their downstream dependants without redoing successful ones (reusing prior outputs).
- Unified monitoring, alerts, permissions, lineage (jobs appear as entities in UC lineage), cost attribution (`usage_metadata.job_id`).

Job-level settings (Jobs API 2.1 JSON names):

| Setting | Meaning | Default / notes |
|---|---|---|
| `name`, `tags` | Identification, cost allocation | tags propagate to compute |
| `tasks[]` | Task definitions | up to a few hundred per job (limit; check docs) |
| `job_clusters[]` | Reusable compute specs referenced by `job_cluster_key` | |
| `environments[]` | Serverless environment (dependencies) specs | for serverless Python tasks |
| `schedule` / `trigger` / `continuous` | How runs start | mutually exclusive styles |
| `max_concurrent_runs` | Parallel runs of this job | default 1 |
| `queue` | `{"enabled": true}` queue runs when concurrency is reached | otherwise the trigger is skipped |
| `timeout_seconds` | Whole-run timeout | none by default |
| `email_notifications`, `webhook_notifications`, `notification_settings`, `health` | Alerts | |
| `parameters[]` | Job parameters with defaults | override at trigger time |
| `run_as` | User or service principal identity | defaults to creator |
| `git_source` | Source tasks from a Git ref | |
| `access_control_list` | Permissions | |
| `format` | `MULTI_TASK` | |
| `edit_mode` | `UI_LOCKED` / `EDITABLE` (bundles lock UI edits) | |
| `performance_target` | Serverless: `STANDARD` or `PERFORMANCE_OPTIMIZED` | newer; verify |
| `budget_policy_id` | Serverless budget policy for cost attribution | newer; verify |

A minimal two-task job definition:

```json
{
  "name": "orders-etl",
  "max_concurrent_runs": 1,
  "queue": {"enabled": true},
  "tags": {"team": "sales", "tier": "prod"},
  "parameters": [{"name": "run_date", "default": "{{job.start_time.iso_date}}"},
                 {"name": "env", "default": "prod"}],
  "job_clusters": [{
    "job_cluster_key": "etl",
    "new_cluster": {"spark_version": "15.4.x-scala2.12", "node_type_id": "i4i.xlarge",
                    "autoscale": {"min_workers": 2, "max_workers": 8},
                    "data_security_mode": "USER_ISOLATION"}}],
  "tasks": [
    {"task_key": "bronze", "job_cluster_key": "etl",
     "notebook_task": {"notebook_path": "/Workspace/etl/bronze",
                       "base_parameters": {"run_date": "{{job.parameters.run_date}}"}}},
    {"task_key": "silver", "job_cluster_key": "etl",
     "depends_on": [{"task_key": "bronze"}],
     "notebook_task": {"notebook_path": "/Workspace/etl/silver"}}
  ],
  "email_notifications": {"on_failure": ["data-oncall@acme.com"]}
}
```

Dynamic value references use `{{ ... }}` templating: `{{job.id}}`, `{{job.run_id}}`, `{{job.start_time.iso_date}}`, `{{job.parameters.name}}`, `{{tasks.<task_key>.values.<key>}}`, `{{tasks.<task_key>.result_state}}`, `{{task.name}}`, `{{task.run_id}}`, `{{job.trigger.type}}`. (Check docs for the current reference list; names are stable but additions occur.)

Dynamic values are resolved by the Jobs service when the task starts, as plain strings. A typo such as `{{job.parameter.run_date}}` is a common source of confusing failures, so check the resolved parameters on the task run page first when a task behaves oddly.

### Workflows vs alternatives

The question to ask is "at what granularity are the dependencies?"

| Tool | Dependency unit | Choose it when |
|---|---|---|
| DLT / Lakeflow declarative pipeline | Tables (datasets) inside one pipeline | The pipeline is mainly SQL/DataFrame transformations and you want the engine to infer order, manage checkpoints and enforce expectations |
| Databricks Jobs | Tasks (notebooks, wheels, SQL, pipelines, dbt, other jobs) | Mixed steps inside Databricks, native triggers, shared compute, repair runs |
| Airflow / ADF / Step Functions | Whole jobs and non-Databricks systems | Cross-system dependencies, an existing org-wide scheduler, or calendar-style backfills (section 11) |

These layer rather than compete: a typical production setup is an Airflow DAG (or a native trigger) starting one Databricks job, whose tasks include a DLT pipeline update, some SQL and a notification step.

---

## 2. Task types

| Task type | Key fields | Where it runs | Parameter passing | Notes |
|---|---|---|---|---|
| **Notebook** | `notebook_task.notebook_path`, `source` (`WORKSPACE`/`GIT`), `base_parameters`, `warehouse_id` (SQL notebooks on warehouse) | Cluster / serverless | Widgets (strings) | Return string via `dbutils.notebook.exit`; task values via `dbutils.jobs.taskValues` |
| **Python script** | `spark_python_task.python_file`, `parameters` (argv list), `source` | Cluster / serverless | `sys.argv` | No notebook widgets; use `argparse` |
| **Python wheel** | `python_wheel_task.package_name`, `entry_point`, `parameters`/`named_parameters` | Cluster / serverless | argv or named args | Preferred for packaged, testable code; library in `libraries` |
| **JAR** (`spark_jar_task`) | `main_class_name`, `parameters`, library JAR | Cluster (not on all serverless modes) | argv | Scala/Java; the JAR must be built against matching Spark/Scala |
| **Spark submit** | `spark_submit_task.parameters` | New job cluster only | argv | Legacy; no UC on standard modes; avoid for new work |
| **SQL** | `sql_task`: `query`, `dashboard`, `alert`, `file`; `warehouse_id` | SQL warehouse | Query parameters | Cheap, serverless warehouse friendly; `file` runs a `.sql` from workspace/Git |
| **DLT / pipeline** | `pipeline_task.pipeline_id`, `full_refresh` | Pipeline compute | Pipeline config | Triggers an update and waits (triggered mode) |
| **dbt** | `dbt_task.commands`, `project_directory`, `warehouse_id`, `schema`, `catalog`, `profiles_directory` | Cluster/warehouse driver runs dbt CLI | dbt vars | Needs `dbt-databricks` library; commands like `["dbt deps","dbt seed","dbt run","dbt test"]` |
| **Run job** | `run_job_task.job_id`, `job_parameters` | n/a | Job params | Compose jobs (job-of-jobs); the child has its own run |
| **If/else condition** | `condition_task`: `op` (`EQUAL_TO`, `NOT_EQUAL`, `GREATER_THAN`, ...), `left`, `right` | No compute | Dynamic values | Branch on values, e.g. row counts; outcomes `true`/`false` used by `depends_on.outcome` |
| **For each** | `for_each_task`: `inputs` (JSON array or dynamic ref), `concurrency`, nested `task` | Per iteration | `{{input}}` | Fan-out over a list (e.g. tables, regions); each iteration is a task run |
| **Clean rooms, Power BI, others** | specialised | | | Check docs for the current list |

Examples:

```python
# Notebook task body: read parameters, publish a task value
dbutils.widgets.text("run_date", "")
dbutils.widgets.text("table", "")
rd, table = dbutils.widgets.get("run_date"), dbutils.widgets.get("table")
n = spark.table(table).where(f"order_date = '{rd}'").count()
dbutils.jobs.taskValues.set(key="n_rows", value=n)
```

```python
# Python script task: argparse
import argparse
from pyspark.sql import SparkSession
p = argparse.ArgumentParser()
p.add_argument("--run-date", required=True)
p.add_argument("--catalog", default="prod")
a = p.parse_args()
spark = SparkSession.builder.getOrCreate()
spark.sql("SELECT :d AS d", args={"d": a.run_date}).show()
```

```json
{"task_key": "etl_wheel", "job_cluster_key": "etl",
 "python_wheel_task": {"package_name": "acme_etl", "entry_point": "main",
                       "named_parameters": {"run_date": "{{job.parameters.run_date}}"}},
 "libraries": [{"whl": "/Volumes/prod/libs/wheels/acme_etl-1.4.2-py3-none-any.whl"}]}
```

```json
{"task_key": "marts", "depends_on": [{"task_key": "silver"}],
 "sql_task": {"warehouse_id": "abc123", "file": {"path": "sql/gold_orders.sql", "source": "GIT"},
              "parameters": {"run_date": "{{job.parameters.run_date}}"}}}
```

```json
{"task_key": "dbt_build", "dbt_task": {
    "project_directory": "dbt/shop", "commands": ["dbt deps", "dbt build --select tag:daily"],
    "warehouse_id": "abc123", "catalog": "prod", "schema": "gold", "source": "GIT"},
 "libraries": [{"pypi": {"package": "dbt-databricks>=1.8"}}], "job_cluster_key": "dbt_small"}
```

```json
{"task_key": "per_table", "for_each_task": {
    "inputs": "[\"orders\",\"customers\",\"payments\"]", "concurrency": 3,
    "task": {"task_key": "per_table_iter", "job_cluster_key": "etl",
             "notebook_task": {"notebook_path": "/Workspace/etl/load_table",
                               "base_parameters": {"table": "{{input}}"}}}}}
```

Gotchas by type:

- **Notebook** `base_parameters` can be overridden by run-time parameters, and job-level `parameters` flow through only if you reference them (`{{job.parameters.x}}`) or the widget has the same name (job parameters are pushed to tasks as parameters; see section 5).
- **JAR** tasks: do not call `System.exit` in the main (it can kill the driver and mark failure oddly); shared clusters need the library installed; with UC standard access mode, JAR support has historically been limited to dedicated clusters or later runtimes (check docs).
- **DLT task** runs the update in the pipeline's own compute, independent of the job cluster. Retries re-trigger an update; set `full_refresh` carefully.
- **dbt**: dbt's own compute is the warehouse; the job cluster only hosts the CLI. Use a single-node small cluster. Artifacts (`target/`) are not persisted by default.
- **SQL tasks** can only run on SQL warehouses (serverless recommended for latency-sensitive).
- **Run job**: the parent waits; failures propagate; avoid deep nesting for observability.

### Choosing a task type

- **Python wheel** for production business logic: versioned artefact, unit-testable, explicit entry point, no hidden notebook state. The cost is a build step (bundles handle it).
- **Notebook** for exploratory or glue steps and for teams that live in notebooks. Keep them thin: read widgets, call a function from a package, set task values.
- **SQL task on a warehouse** for pure SQL transformations and Gold marts: no cluster start-up, Photon by default, and analysts can own the file.
- **Pipeline task** when the transformations are already a DLT pipeline; the job only schedules and sequences it.
- **dbt task** when the transformation layer is a dbt project; the job adds triggers, retries and alerting around `dbt build`.
- **Condition / for-each / run-job** are control flow, not compute. Use them instead of writing orchestration logic (loops, `if` on counts, calling other jobs via REST) inside a notebook, so that each branch or iteration is visible, retryable and repairable on its own.

A notebook can call another notebook with `dbutils.notebook.run(path, timeout, args)`. That runs the child as an ephemeral job on the same cluster, but the scheduler cannot see, retry or repair it individually. Prefer real tasks with `depends_on`; reserve `dbutils.notebook.run` for small dynamic cases.

---

## 3. Scheduling and triggers

Triggers (choose one style per job):

| Trigger | Definition | Behaviour |
|---|---|---|
| **Scheduled (cron)** | `schedule: {quartz_cron_expression, timezone_id, pause_status}` | Quartz cron syntax; evaluated in the given timezone; DST rules apply |
| **Periodic** | `trigger.periodic: {interval, unit}` (`HOURS`, `DAYS`, `WEEKS`) | Fixed interval since last trigger (not wall-clock aligned) |
| **File arrival** | `trigger.file_arrival: {url, min_time_between_triggers_seconds, wait_after_last_change_seconds}` | Checks a UC external location/volume path for new files |
| **Table update** | `trigger.table_update: {table_names, condition, min_time_between_triggers_seconds, wait_after_last_change_seconds}` | Fires when UC tables change (Delta tables; `ANY_UPDATED`/`ALL_UPDATED`) |
| **Continuous** | `continuous: {pause_status}` | Starts a new run immediately after the previous finishes (or fails) |
| **Manual / API / CLI** | `run-now` | On demand, with parameters |
| **Run job / external** | Airflow, ADF | Orchestrator-driven |

### Cron (Quartz)

```
Quartz: sec min hour day-of-month month day-of-week [year]
"0 30 2 * * ?"       02:30 every day
"0 0/15 * * * ?"     every 15 minutes
"0 0 6 ? * MON-FRI"  06:00 weekdays
```

Quartz requires `?` in exactly one of day-of-month/day-of-week. Timezone matters: with `America/New_York` and a 02:30 schedule, the spring-forward day skips that wall time (Quartz may run at the next valid time) and the fall-back day repeats an hour; use UTC for critical jobs to avoid DST surprises. Scheduled runs that find the job already at `max_concurrent_runs` are **skipped** unless `queue` is enabled.

```json
"schedule": {"quartz_cron_expression": "0 0 2 * * ?", "timezone_id": "UTC", "pause_status": "UNPAUSED"}
```

### File arrival trigger

```json
"trigger": {
  "pause_status": "UNPAUSED",
  "file_arrival": {"url": "s3://acme-landing/orders/",
                   "min_time_between_triggers_seconds": 300,
                   "wait_after_last_change_seconds": 60}
}
```

- The `url` must be in a UC **external location** (or volume) and the job owner/run-as needs `READ FILES`. Uses file events or periodic listing; limits on the number of files in the location apply (check docs); the trigger does **not** pass the list of new files to the job: tasks should discover new data themselves (Auto Loader with `availableNow`, checkpointed) so that processing is idempotent regardless of how many arrivals triggered the run.
- `wait_after_last_change_seconds` debounces bursts; `min_time_between_triggers_seconds` rate-limits.
- Trigger status (last checked, last triggered) is visible in the job UI; permission errors show there.

### Table update trigger

Run a downstream job when upstream UC tables change; for Delta tables, the trigger evaluates new table versions. Same debounce settings; decouples teams (no cross-job cron alignment) and is preferable to "sleep until data lands" logic.

```json
"trigger": {
  "pause_status": "UNPAUSED",
  "table_update": {"table_names": ["prod.silver.orders", "prod.silver.customers"],
                   "condition": "ALL_UPDATED",
                   "wait_after_last_change_seconds": 300}
}
```

`ALL_UPDATED` waits until every listed table has a new version since the last triggered run (a join of two upstreams); `ANY_UPDATED` fires on the first. The run-as identity needs read access to the tables. Like file arrival, the trigger tells you *that* something changed, not *what*: read changes with Delta change data feed or a streaming read of the table with a checkpoint.

### Periodic trigger

```json
"trigger": {"pause_status": "UNPAUSED", "periodic": {"interval": 4, "unit": "HOURS"}}
```

Use it when "every N hours" matters more than wall-clock alignment, and you do not want to reason about cron syntax or DST.

### Choosing a trigger

| Situation | Trigger | Why |
|---|---|---|
| Upstream delivers at a fixed, reliable time; consumers expect a fixed refresh | Cron in UTC | Predictable, easy SLA |
| Files land at unpredictable times in cloud storage | File arrival + Auto Loader `availableNow` | Event-driven, no polling code, cost tracks data volume |
| Another team's Delta table feeds yours | Table update | Removes cross-team time coupling |
| Sub-minute to few-minute latency, data always flowing | Continuous job with a streaming query | One long-lived run; restart with backoff |
| Ad hoc, backfills, external orchestration | `run-now` via API/CLI/Airflow | Caller controls parameters |

The most common design mistake is a cron schedule that silently assumes upstream timing (Scenario 6). If you can name the event that makes the data ready, trigger on that event.

### Continuous jobs

For streaming pipelines: one active run at a time; if it fails, Databricks restarts it with **exponential backoff** (retry delay doubles up to a cap, resets after a period of stable running; exact parameters in docs). `max_concurrent_runs` is fixed at 1 for continuous jobs; task retry settings are not available/applicable as the whole run is restarted (check docs for your mode). Updating a continuous job restarts the run; use rolling-style deployments carefully. Note: a continuous job pins compute 24x7.

### Pausing, backfills and catch-up

Workflows has **no automatic backfill/catch-up** like Airflow's `catchup`; missed schedules (e.g. during an outage of the platform) are not replayed. Design tasks so a run processes "all unprocessed data since last success" (watermark/checkpoint driven) rather than "today's partition", and do explicit backfills with `run-now` and a `run_date` parameter, or a for-each task over dates.

Trigger types are visible in `{{job.trigger.type}}` (`PERIODIC`, `ONE_TIME`, `RETRY`, `FILE_ARRIVAL`, `TABLE`, `CONTINUOUS`...).

---

## 4. Task dependencies and DAGs

Dependencies are declared on the downstream task: `depends_on: [{"task_key": "A"}, ...]`. The graph must be acyclic.

```
Linear:    ingest -> clean -> aggregate

Fan-out:             ┌-> gold_sales
           silver ───┼-> gold_marketing
                     └-> gold_finance

Fan-in:    gold_sales ─┐
           gold_mkt  ──┼-> publish_dashboards
           gold_fin  ──┘

Diamond + branch:
           extract -> validate -> (condition: row_count > 0?)
                                    true -> load -> notify_success
                                    false -> notify_empty
```

A realistic production DAG combines all of these: fan-out after a shared Silver layer, a quality gate implemented as a condition task, and a failure handler and audit step that run regardless of outcome.

```mermaid
flowchart LR
    ingest["ingest (bronze)"] --> silver
    silver --> validate
    validate --> gate{"n_bad == 0?"}
    gate -- "true" --> gold_sales
    gate -- "true" --> gold_finance
    gate -- "false" --> quarantine_alert["alert and quarantine"]
    gold_sales --> publish
    gold_finance --> publish
    publish --> audit["audit (run_if NONE_FAILED)"]
    quarantine_alert --> audit
    silver -.-> on_fail["notify_failure (run_if AT_LEAST_ONE_FAILED)"]
```

The scheduler starts a task as soon as all of its dependencies are in a terminal state and its `run_if` is satisfied; there is no global "stage" barrier. Independent branches therefore run in parallel, limited only by compute.

### `run_if` conditions

Each task's `run_if` decides if it runs once dependencies are *done*:

| `run_if` | Runs when |
|---|---|
| `ALL_SUCCESS` (default) | All dependencies succeeded |
| `AT_LEAST_ONE_SUCCESS` | At least one dependency succeeded |
| `NONE_FAILED` | No dependency failed (skipped/excluded allowed) |
| `ALL_DONE` | All dependencies finished regardless of result (cleanup, notifications) |
| `AT_LEAST_ONE_FAILED` | Any dependency failed (error handlers, alerts) |
| `ALL_FAILED` | All dependencies failed |

```json
{"task_key": "notify_failure", "run_if": "AT_LEAST_ONE_FAILED",
 "depends_on": [{"task_key": "silver"}, {"task_key": "gold"}],
 "notebook_task": {"notebook_path": "/Workspace/ops/notify", "base_parameters": {"run_id": "{{job.run_id}}"}}}
```

Task states relevant to the DAG: `SUCCESS`, `FAILED`, `TIMEDOUT`, `CANCELED`, `UPSTREAM_FAILED`, `UPSTREAM_CANCELED`, `EXCLUDED` (a branch not taken). A task whose dependencies failed and has default `run_if` becomes `UPSTREAM_FAILED` (not run, not retried). At the run level, Databricks also reports a "succeeded with failures" style result when some tasks failed but the run's leaf tasks succeeded (for example, a failure was handled by an `AT_LEAST_ONE_FAILED` task); check the docs for the exact rule, and do not rely on it for alerting without testing.

### Condition (if/else) tasks

```json
{"task_key": "check_rows", "depends_on": [{"task_key": "extract"}],
 "condition_task": {"op": "GREATER_THAN",
                    "left": "{{tasks.extract.values.n_rows}}", "right": "0"}},
{"task_key": "load", "depends_on": [{"task_key": "check_rows", "outcome": "true"}],
 "notebook_task": {"notebook_path": "/Workspace/etl/load"}},
{"task_key": "alert_empty", "depends_on": [{"task_key": "check_rows", "outcome": "false"}],
 "notebook_task": {"notebook_path": "/Workspace/ops/alert_empty"}}
```

Branch not taken becomes `EXCLUDED`; downstream tasks with default `run_if=ALL_SUCCESS` of an excluded dependency are also excluded; a join after branches typically needs `run_if: NONE_FAILED` or `AT_LEAST_ONE_SUCCESS`.

### Passing data between tasks

- **Task values** (`dbutils.jobs.taskValues`): small JSON-serialisable values (size-limited, about 48 KiB; verify) readable in downstream tasks, in templates (`{{tasks.A.values.k}}`) and condition tasks.
- **Notebook exit value** (`dbutils.notebook.exit(str)`) available as `{{tasks.A.output.result}}`-style reference (the exact reference form should be verified for your version; task values are the clearer mechanism).
- **Data contracts through tables/volumes**: large data goes through Delta tables; never through task values.

### Parallelism and compute

Fan-out tasks on one shared job cluster compete for the same executors; use a larger cluster or give heavy branches their own `job_cluster_key`. Each task has a cluster-level concurrency determined by Spark scheduling (tasks of different notebooks use the same SparkContext fairly under FIFO by default; one heavy task can starve others). Serverless tasks each get own compute.

---

## 5. Job parameters and widgets

Three parameter layers (precedence at runtime, highest first):

1. **Run-time overrides** passed at trigger (`run-now` `job_parameters`, UI "Run now with different parameters", Airflow/CLI).
2. **Job parameters** (job-level `parameters[]` with defaults) — recommended, available to all tasks.
3. **Task parameters** (`base_parameters` for notebooks, `parameters` for script/JAR/wheel tasks).

```json
"parameters": [{"name": "run_date", "default": "{{job.start_time.iso_date}}"},
               {"name": "catalog",  "default": "prod"}]
```

- Job parameters are pushed down to tasks: notebook tasks read them with `dbutils.widgets.get("run_date")`; Python script/wheel/JAR tasks receive them when referenced as `{{job.parameters.run_date}}` in the task parameter list (or automatically as named parameters for some task types; confirm in docs for each type).
- All values are **strings**; parse and validate (`datetime.date.fromisoformat`, `int`, JSON loads for lists).
- **Notebook widgets**: define at the top with defaults so the notebook runs interactively; job parameters populate the widget of the same name. `dbutils.widgets.get` for an undefined name raises. Widget values appear in run metadata (not a place for secrets).
- **Dynamic value references** resolve at task start: `{{job.id}}`, `{{job.run_id}}`, `{{job.start_time.iso_datetime}}`, `{{job.trigger.type}}`, `{{task.run_id}}`, `{{tasks.<key>.values.<k>}}`.
- **Legacy**: `notebook_params`, `python_params`, `jar_params` and similar `run-now` arguments belong to the older per-type parameter model; job parameters are the modern approach and cannot be mixed in some cases (a job using job parameters rejects legacy run-time params).
- **Task values vs parameters**: parameters flow down at trigger/start; task values flow downstream during the run.
- **Parameterising environments**: pass `catalog`/`env` as parameters; bundle variables set the defaults per target; never hard-code `prod` in notebooks.

```python
# Notebook entry boilerplate for job + interactive use
import json, datetime as dt
dbutils.widgets.text("run_date", "")
dbutils.widgets.text("tables", '["orders","customers"]')      # JSON list passed as a string
dbutils.widgets.text("catalog", "dev")

run_date = dt.date.fromisoformat(dbutils.widgets.get("run_date") or str(dt.date.today()))
tables = json.loads(dbutils.widgets.get("tables"))
catalog = dbutils.widgets.get("catalog")
```

Retries and repair retain the original parameters unless you override them in the repair request.

---

## 6. Retries, timeouts and error handling

### Run and task lifecycle

Every run and task run has a `life_cycle_state` (where it is in its life) and, once finished, a `result_state` (how it ended). Most confusion about "why didn't my alert fire" or "why did it not retry" comes from mixing them up.

```mermaid
stateDiagram-v2
    [*] --> QUEUED: concurrency limit hit, queue enabled
    [*] --> PENDING: trigger accepted
    QUEUED --> PENDING
    PENDING --> RUNNING: compute ready
    PENDING --> INTERNAL_ERROR: compute or platform failure
    RUNNING --> TERMINATING
    TERMINATING --> TERMINATED
    TERMINATED --> WAITING_FOR_RETRY: failed and retries left
    WAITING_FOR_RETRY --> PENDING
    [*] --> SKIPPED: concurrency limit hit, no queue
    TERMINATED --> [*]
    SKIPPED --> [*]
    INTERNAL_ERROR --> [*]
```

`result_state` is then one of `SUCCESS`, `FAILED`, `TIMEDOUT`, `CANCELED`, `UPSTREAM_FAILED`, `UPSTREAM_CANCELED`, `EXCLUDED` and a few others (check the API reference for the full enum). Polling code should wait for a terminal life-cycle state (`TERMINATED`, `SKIPPED`, `INTERNAL_ERROR`) and then inspect `result_state`; checking only `result_state == "FAILED"` misses timeouts, cancellations and internal errors.

### Task-level retries and timeouts

```json
{"task_key": "silver",
 "max_retries": 2,
 "min_retry_interval_millis": 120000,
 "retry_on_timeout": false,
 "timeout_seconds": 3600}
```

| Setting | Semantics |
|---|---|
| `max_retries` | Number of retry attempts after the initial failure (default 0; -1 = unlimited retries for continuous-like tasks, use with care) |
| `min_retry_interval_millis` | Minimum wait between the end of a failed attempt and the next attempt (default 0) |
| `retry_on_timeout` | Whether a timeout counts as retryable (default false) |
| `timeout_seconds` | Per-task-attempt timeout (0 = none); exceeds -> task `TIMEDOUT`, cluster work cancelled |
| Job `timeout_seconds` | Total run time limit across tasks |
| Duration warning (`health` rules) | `RUN_DURATION_SECONDS`, streaming backlog metrics; send alert without killing |

Behaviour details:

- A retry **re-runs the task on the same cluster** if a job cluster is shared and still alive (cluster start failure, however, is retried with a new cluster). A task retry re-executes the entire notebook; it does not resume mid-notebook. Design for re-execution (idempotency).
- Retries consume the cluster time and appear as attempts (`attempt_number`) of the same task run. Notifications `on_failure` are sent after the final attempt by default (a setting can notify on each failed attempt: `notification_settings.no_alert_for_...` options and `on_start`/`on_success`/`on_failure`/`on_duration_warning_threshold_exceeded`/`on_streaming_backlog_exceeded` event types exist).
- Not everything is retryable cheaply: a deterministic bug fails again; limit retries to transient failure classes (cloud/spot/capacity, network, rate limit) with sufficient interval (spot reclamation or API throttling resolves in minutes). Use exponential retry inside the code for external calls rather than whole-task retries.
- **Run failure policy**: when a task fails (after retries), downstream tasks with `ALL_SUCCESS` become `UPSTREAM_FAILED`; independent branches continue running to completion (the job does not abort other branches). The run normally ends `FAILED`; the exception is the "succeeded with failures" case described in section 4, where handler tasks make the leaf tasks succeed. If you want on-call to be paged, make sure the handler itself raises after notifying, or alert at task level.
- **Repair run**: rerun failed and dependent tasks:

```bash
databricks jobs repair-run --json '{
  "run_id": 456789,
  "rerun_tasks": ["silver", "gold"],
  "job_parameters": {"run_date": "2026-01-01"}
}'
# or rerun_all_failed_tasks: true
```

  Repair keeps successful task results, creates a new repair history entry, and reuses job parameters unless overridden; compute for repaired tasks is newly provisioned. Cost is only for the repaired tasks. Repair is only possible for runs with a defined set of tasks and when the run finished (not while running); run-level `max_retries` do not apply.
- **Cancellation**: `jobs/runs/cancel` sets `CANCELED`; downstream `UPSTREAM_CANCELED`.
- **Max concurrent runs / queueing**: `max_concurrent_runs=1` + `queue.enabled=true` yields a FIFO queue (queue entries have a time-to-live; very old queued runs are dropped; check docs). Without the queue, overlapping scheduled runs are **skipped** (status `SKIPPED`/`MAXIMUM_CONCURRENT_RUNS_REACHED`).

### Error handling patterns inside tasks

```python
import time, random
from pyspark.sql.utils import AnalysisException

def with_retry(fn, attempts=5, base=2.0):
    for i in range(attempts):
        try:
            return fn()
        except (ConnectionError, TimeoutError) as e:        # transient only
            if i == attempts - 1: raise
            time.sleep(base ** i + random.random())
        # AnalysisException, ValueError: deterministic bugs, do not retry

rows = with_retry(lambda: call_api())
```

- Fail loudly: raise exceptions; do not swallow and `exit("OK")`. A notebook that catches an error and exits 'normally' reports SUCCESS and defeats alerts/downstream gating.
- **Quality gates as tasks**: a validation task (row counts, expectations) that raises on violation blocks the downstream publish tasks; pair with `AT_LEAST_ONE_FAILED` handler tasks for notifications or quarantine.
- **Dead-letter and quarantine**: write bad records to a quarantine table with reason and run id; do not fail the whole job on a 0.01% bad-record rate unless contract demands.
- **Cleanup tasks** with `run_if: ALL_DONE` (drop temp tables, release locks, close ServiceNow tickets).
- **Poison inputs**: retries won't fix a malformed file; ensure `maxRetries` doesn't just triple the cost: use failure classification to decide.
- **Idempotent side effects**: retries re-run partial side effects (e.g. emails sent, REST posts). Use idempotency keys (`run_id` + task) for external calls.

### Streaming jobs and failures

Continuous jobs restart with backoff; streaming query failures should surface as task failure (do not catch exceptions around `awaitTermination`). Pair with `health` rules for backlog (`STREAMING_BACKLOG_BYTES`, `STREAMING_BACKLOG_RECORDS`, `STREAMING_BACKLOG_SECONDS`, `STREAMING_BACKLOG_FILES` metrics, supported for certain sources) to alert on lag before failure.

---

## 7. Cluster policies

A **cluster policy** is a JSON document that restricts and prefills compute attributes for users/groups who have `CAN_USE` on it. Applied when creating all-purpose clusters, job clusters, pools, DLT pipelines (policy family for pipelines) and (with policy support) warehouses via other mechanisms; **serverless budget policies** are a separate cost-attribution mechanism.

### Rule types

| `type` | Meaning | Example |
|---|---|---|
| `fixed` | Value is forced (optionally `hidden`) | `{"type":"fixed","value":"USER_ISOLATION"}` |
| `forbidden` | Attribute may not be set | e.g. `init_scripts` |
| `allowlist` | One of listed values; first is default | node types |
| `blocklist` | Values not allowed | |
| `regex` | Value must match | `spark_version` pattern |
| `range` | Numeric bounds with `minValue`/`maxValue` | `autoscale.max_workers` |
| `unlimited` | No restriction, can set defaultValue | |

Attributes include `spark_version`, `node_type_id`, `driver_node_type_id`, `num_workers`, `autoscale.min_workers`/`max_workers`, `autotermination_minutes`, `custom_tags.<name>`, `spark_conf.<key>`, `spark_env_vars.<NAME>`, `aws_attributes.*`, `azure_attributes.*`, `gcp_attributes.*`, `instance_pool_id`, `data_security_mode`, `runtime_engine`, `cluster_type` (`all-purpose`, `job`, `dlt`), `init_scripts.*`, `docker_image.*`, `ssh_public_keys.*`, `enable_elastic_disk`, `cluster_log_conf.*`, `libraries` (separate `libraries` policy field).

```json
{
  "cluster_type": {"type": "fixed", "value": "job"},
  "spark_version": {"type": "regex", "pattern": "1[56]\\.[0-9]+\\.x-scala2\\.1[23]", "defaultValue": "15.4.x-scala2.12"},
  "node_type_id": {"type": "allowlist", "values": ["i4i.xlarge", "i4i.2xlarge", "r6id.xlarge"], "defaultValue": "i4i.xlarge"},
  "driver_node_type_id": {"type": "fixed", "value": "i4i.xlarge", "hidden": true},
  "autoscale.min_workers": {"type": "range", "minValue": 1, "maxValue": 4, "defaultValue": 2},
  "autoscale.max_workers": {"type": "range", "maxValue": 20, "defaultValue": 8},
  "data_security_mode": {"type": "fixed", "value": "USER_ISOLATION"},
  "runtime_engine": {"type": "unlimited", "defaultValue": "PHOTON"},
  "aws_attributes.availability": {"type": "fixed", "value": "SPOT_WITH_FALLBACK"},
  "aws_attributes.first_on_demand": {"type": "fixed", "value": 1},
  "custom_tags.team": {"type": "unlimited", "isOptional": false},
  "custom_tags.cost_center": {"type": "regex", "pattern": "CC-[0-9]{4}"},
  "init_scripts.*.workspace.destination": {"type": "forbidden"},
  "spark_conf.spark.databricks.cluster.profile": {"type": "forbidden"}
}
```

Notes:

- Policy attributes of `type: fixed` apply even when the user does not specify them; `hidden: true` hides them in the UI. `isOptional` / required tags enforce cost allocation.
- **Policy families** (Databricks-provided templates such as "Job Compute", "Personal Compute", "Shared Compute", "Power User Compute", "Legacy shared") are starting points and are updated by Databricks; you can extend with `policy_family_id` + `policy_family_definition_overrides`.
- **Permissions**: `CAN_USE` on policy per group; remove "unrestricted cluster creation" entitlement so users can only create via policies. Policies are enforced at creation and on edit; **existing** clusters drift when the policy changes until they are edited/restarted (a policy compliance check flags non-compliant clusters; the "enforce policy compliance" API/job setting can bring them in line).
- Jobs referencing a policy: `policy_id` in the `new_cluster`; the creator/run-as needs `CAN_USE`. Without `apply_policy_default_values: true`, defaults are not auto-filled by API creation; supply required attributes or enable it.
- Common governance set: (1) personal dev (small, auto-terminate 60 min, single user), (2) shared analytics (standard mode, autoscale cap, 60 min), (3) job compute (fixed spot/on-demand rules, required tags), (4) ML/GPU (restricted instance list, approval), (5) streaming (no spot or on-demand workers, fixed size).
- Manage as code (Terraform `databricks_cluster_policy`, bundles) with review. Test as a non-admin because admins bypass nothing but may see more options.

```bash
# the create payload wraps the policy document as a JSON *string* in "definition"
databricks cluster-policies create --json "$(jq -n --arg d "$(cat job_policy.json)" '{name: "job-compute", definition: $d}')"
databricks permissions set cluster-policies <policy-id> --json '{"access_control_list":[{"group_name":"data-eng","permission_level":"CAN_USE"}]}'
```

Cost link: policies are the primary control for cost guardrails: restrict instance types, cap autoscale, force auto-termination, require tags that feed `system.billing.usage` and budgets.

---

## 8. Monitoring and alerting

### Run history and metrics

- **Job runs UI**: matrix view of runs by task, durations, state, trigger type, parameters, attempt counts, repair history, compute links, driver logs, Spark UI (live and after termination via event logs), task output (notebook rendered results).
- **Retention**: run history UI/API retains runs for a limited period (about 60 days for the UI listing; check docs); persist long-term metrics via system tables.
- **System tables** (UC `system` catalog; names are evolving, verify the schema reference): `system.lakeflow.jobs` (definitions), `system.lakeflow.job_run_timeline` (run start/end/result/trigger), `system.lakeflow.job_task_run_timeline`, `system.billing.usage` with `usage_metadata.job_id` / `job_run_id`, `system.compute.node_timeline` (utilisation).

```sql
-- Failure rate and p95 duration per job over 30 days.
-- Long runs are split into several time-sliced rows, so collapse to one row per run first.
WITH runs AS (
  SELECT workspace_id, job_id, run_id,
         min(period_start_time) AS started,
         max(period_end_time)   AS ended,
         max(result_state)      AS result_state      -- only the final slice carries it
  FROM system.lakeflow.job_run_timeline
  WHERE period_start_time >= current_timestamp() - INTERVAL 30 DAYS
  GROUP BY ALL
)
SELECT job_id,
       count(*)                            AS runs,
       count_if(result_state = 'FAILED')   AS failed,
       round(count_if(result_state = 'FAILED') / count(*), 3) AS failure_rate,
       percentile(unix_timestamp(ended) - unix_timestamp(started), 0.95) AS p95_seconds
FROM runs
WHERE result_state IS NOT NULL                     -- finished runs only
GROUP BY job_id
ORDER BY failed DESC;

-- Cost by job
SELECT usage_metadata.job_id, SUM(usage_quantity) AS dbus
FROM system.billing.usage
WHERE usage_date >= current_date() - 30 AND usage_metadata.job_id IS NOT NULL
GROUP BY ALL ORDER BY dbus DESC LIMIT 20;
```

(`job_run_timeline` rows are time-sliced periods, which is why the query aggregates by `run_id` first; a naive per-row percentile measures slices, not runs. Verify column names against the system tables reference for your workspace.)

### Notifications

Job-level and task-level notifications:

| Event | Fires when |
|---|---|
| `on_start` | Run begins |
| `on_success` | Run succeeds |
| `on_failure` | Run (or task) fails after retries |
| `on_duration_warning_threshold_exceeded` | Run duration exceeds `health` rule `RUN_DURATION_SECONDS` |
| `on_streaming_backlog_exceeded` | Backlog metrics exceed thresholds |

Destinations: email addresses (and groups), **notification destinations** (admin-configured workspace-level destinations: Slack, Microsoft Teams, PagerDuty, generic webhook, email) referenced by id in `webhook_notifications`.

```json
"email_notifications": {"on_failure": ["data-oncall@acme.com"], "no_alert_for_skipped_runs": true},
"webhook_notifications": {"on_failure": [{"id": "9c1f5e0e-0000-0000-0000-000000000000"}]},
"notification_settings": {"no_alert_for_skipped_runs": true, "no_alert_for_canceled_runs": true, "alert_on_last_attempt": true},
"health": {"rules": [{"metric": "RUN_DURATION_SECONDS", "op": "GREATER_THAN", "value": 7200}]}
```

- `alert_on_last_attempt: true` suppresses alerts for intermediate retry attempts.
- **Webhook payload** (JSON posted with run info: event type, job id/name, run id, run page URL, task info, state); use a notification destination to avoid putting secrets in URLs. Receivers (PagerDuty/ServiceNow/custom) should verify authenticity per destination type and be idempotent; webhook delivery is best-effort with limited retries.
- **SLA alerting patterns**: (1) duration `health` rule (soft alert before timeout); (2) "freshness" SQL alert on `max(updated_at)` of the Gold table, scheduled on a serverless warehouse, because a job that never started produces no failure event; (3) heartbeat/dead-man check for scheduled jobs: alert if no successful run in the expected window; (4) streaming backlog rules.
- **SQL alerts** run against query results and notify destinations; good for data-level SLOs.
- Alert fatigue: route on-failure of production tier-1 to paging, tier-2 to chat; always include run URL and owner; use `no_alert_for_skipped_runs` for overlapping schedules.

### Debugging checklist

1. Run page -> failed task -> error/stack in output; check "attempts".
2. Cluster events (spot reclaimed, init script failure, quota) vs Spark errors.
3. Spark UI / event log for the attempt (skew, spill, OOM).
4. Compare with last successful run's duration and input volume (system tables).
5. Reproduce with repair run after fix; verify idempotency.

---

## 9. Multi-task best practices and idempotency

Structure and code:

- **Thin tasks, packaged logic**: keep notebooks as orchestration/entry points; place business logic in a versioned Python wheel or modules in a Git folder; unit-test locally, integration-test with Databricks Connect; task = `python_wheel_task` for production.
- **One task, one responsibility**, with a clearly defined input/output table contract: bronze -> silver -> gold tasks, plus validation tasks. Avoid mega-notebooks (long retry blast radius) and over-fragmentation (each task has scheduling overhead of seconds, with shared cluster; with separate clusters minutes).
- **Shared job cluster** for sequential small tasks; separate clusters for heterogeneous needs (e.g. dbt small, heavy Spark big, GPU).
- **Parametrise** with job parameters; no environment-specific constants in code; catalog/schema from parameters.
- **Pin versions**: DBR LTS, library versions, `git_source` tag/commit.
- **`run_as` service principal**; permissions to groups; `max_concurrent_runs=1` with queue where overlap is unsafe.

### Idempotency toolbox

A rerun (retry, repair, manual re-trigger, duplicate trigger) must produce the same final state.

| Technique | Use |
|---|---|
| `MERGE INTO` on business key with deterministic dedupe | Upserts; safe replays |
| `INSERT OVERWRITE` / dynamic partition overwrite | Replace a partition atomically |
| `replaceWhere` (Delta) | Replace slice by predicate (`order_date = '...'`) |
| `COPY INTO` / Auto Loader checkpoints | File ingestion tracked exactly-once |
| Streaming `availableNow` with checkpoint | Incremental, progress-tracking |
| Delta `txnAppId`/`txnVersion` | Idempotent multi-statement/batch writes (see Module 07) |
| Deterministic outputs (no `current_timestamp()` inside the dedupe key) | Replays produce identical rows |
| High-water mark table (read last processed watermark, write after success in same transaction or as the final step) | Incremental batch |
| Staging + atomic swap (`CREATE OR REPLACE TABLE`, Delta `RESTORE`, `ALTER TABLE ... SWAP`-like patterns via views) | Full rebuilds |

Anti-patterns: plain `INSERT INTO` (appends duplicates on retry); `current_date()` instead of a parameter (reruns on a later day process the wrong date); non-deterministic IDs (`uuid()`, `monotonically_increasing_id()`) used as keys; relying on a prior task's temp view (not available across tasks); writing outside Delta without transactionality (files + a downstream list); sending notifications inside a task body that may retry.

```python
# Idempotent partition rebuild for a run_date
(df.write.format("delta")
   .mode("overwrite")
   .option("replaceWhere", f"event_date = '{run_date}'")
   .saveAsTable(f"{catalog}.silver.events"))
```

```sql
-- Idempotent incremental load with watermark control table
MERGE INTO prod.ctl.watermarks w
USING (SELECT 'orders' AS src, max(updated_at) AS wm FROM prod.silver.orders) s
ON w.src = s.src
WHEN MATCHED THEN UPDATE SET w.wm = s.wm
WHEN NOT MATCHED THEN INSERT (src, wm) VALUES (s.src, s.wm);
```

Operational practices: tags on jobs (owner, tier, cost center); documented runbooks per job; dry-run flag parameter; **data quality tasks** (Delta constraints, expectations in DLT, assertion notebooks); **backfill design** (date range parameter + for-each); **CI/CD** via bundles with environment targets and tests; **separate prod from dev** (catalogs, workspaces, service principals); **log run metadata** (run id, parameters, row counts) to an audit table via a final `ALL_DONE` task.

---

## 10. CLI, REST API, SDK and bundles

### CLI (Databricks CLI, Go)

```bash
databricks jobs list --output json
databricks jobs create --json @job.json                       # returns {"job_id": ...}
databricks jobs get 1234
databricks jobs reset --json '{"job_id":1234,"new_settings": {...}}'   # replace full settings
databricks jobs update --json '{"job_id":1234,"new_settings": {"max_concurrent_runs": 2}}'  # patch
databricks jobs run-now 1234 --json '{"job_parameters":{"run_date":"2026-01-01"},"idempotency_token":"orders-2026-01-01"}'
databricks jobs list-runs --job-id 1234 --active-only
databricks jobs get-run 98765
databricks jobs get-run-output 98765          # run_id of a TASK run for notebook output
databricks jobs cancel-run 98765
databricks jobs repair-run --json '{"run_id":98765,"rerun_all_failed_tasks":true}'
databricks jobs submit --json @oneoff.json                 # runs/submit: one-off, no job definition
databricks jobs delete 1234
databricks bundle deploy -t prod && databricks bundle run orders_etl -t prod --params run_date=2026-01-01
```

Flag syntax differs across CLI versions (positional job id vs `--job-id`); run `databricks jobs <cmd> --help`. Add `--wait`/`--no-wait` behaviours: some commands block until completion by default (`run-now` waits unless `--no-wait`).

### REST (Jobs API 2.1)

| Operation | Endpoint |
|---|---|
| Create / reset / update / delete job | `POST /api/2.1/jobs/create`, `/reset`, `/update`, `/delete` |
| List/get job | `GET /api/2.1/jobs/list`, `/jobs/get?job_id=` |
| Trigger | `POST /api/2.1/jobs/run-now` |
| One-time run | `POST /api/2.1/jobs/runs/submit` |
| Run status | `GET /api/2.1/jobs/runs/get?run_id=`; `GET /jobs/runs/list` |
| Task output | `GET /api/2.1/jobs/runs/get-output?run_id=<task run id>` |
| Cancel | `POST /api/2.1/jobs/runs/cancel`, `/cancel-all` |
| Repair | `POST /api/2.1/jobs/runs/repair` |
| Delete run | `POST /api/2.1/jobs/runs/delete` |
| Export run (notebook HTML) | `GET /api/2.1/jobs/runs/export` |

```python
import time, requests, os, uuid

HOST, TOKEN = os.environ["DATABRICKS_HOST"], os.environ["DATABRICKS_TOKEN"]
H = {"Authorization": f"Bearer {TOKEN}"}

def trigger(job_id: int, params: dict, token: str) -> int:
    r = requests.post(f"{HOST}/api/2.1/jobs/run-now", headers=H, timeout=30,
                      json={"job_id": job_id, "job_parameters": params, "idempotency_token": token})
    r.raise_for_status()
    return r.json()["run_id"]

def wait(run_id: int, poll=30, timeout=4 * 3600) -> dict:
    t0 = time.time()
    while time.time() - t0 < timeout:
        r = requests.get(f"{HOST}/api/2.1/jobs/runs/get", headers=H, params={"run_id": run_id}, timeout=30)
        r.raise_for_status()
        st = r.json()["state"]
        if st["life_cycle_state"] in ("TERMINATED", "SKIPPED", "INTERNAL_ERROR"):
            return st
        time.sleep(poll)
    raise TimeoutError(run_id)

st = wait(trigger(1234, {"run_date": "2026-01-01"}, f"orders-{uuid.uuid4()}"))
assert st.get("result_state") == "SUCCESS", st
```

Things to know:

- `run-now` returns immediately with `run_id` (the API itself is async); the `idempotency_token` makes retried POSTs return the same run.
- `runs/get-output` needs the **task** run id for multi-task jobs (the top-level job run has no output); output size is limited (about 5 MB for notebook results).
- `runs/submit` creates an anonymous one-off run (not tied to a job; shows in history, with `run_name`); suited to CI integration tests and orchestrators. Retention and permission differ from defined jobs.
- Use SDK waiters (`w.jobs.run_now(...).result()`) instead of hand-rolled polling (see below).
- Auth for automation: OAuth M2M service principal; avoid personal PATs.
- API pagination (`page_token`, `has_more`, `expand_tasks`) for `jobs/list` and `runs/list`.

### Python SDK

The Databricks SDK for Python (`databricks-sdk`) wraps the same REST API with typed request objects, unified authentication (environment variables, config profiles, OAuth) and built-in retries for throttling. It is the better choice than raw `requests` for anything beyond a one-off script.

```python
from datetime import timedelta
from databricks.sdk import WorkspaceClient
from databricks.sdk.service import jobs

w = WorkspaceClient()   # picks up DATABRICKS_HOST + OAuth/PAT from env or ~/.databrickscfg

# Create a two-task job. With no compute spec, notebook tasks run on serverless
# where serverless jobs are enabled; otherwise add job_clusters / job_cluster_key.
created = w.jobs.create(
    name="orders-etl-sdk",
    max_concurrent_runs=1,
    parameters=[jobs.JobParameterDefinition(name="run_date", default="{{job.start_time.iso_date}}")],
    tasks=[
        jobs.Task(task_key="bronze",
                  notebook_task=jobs.NotebookTask(notebook_path="/Workspace/etl/bronze")),
        jobs.Task(task_key="silver",
                  depends_on=[jobs.TaskDependency(task_key="bronze")],
                  notebook_task=jobs.NotebookTask(notebook_path="/Workspace/etl/silver")),
    ],
)

# Trigger and block until a terminal state (raises on timeout).
run = w.jobs.run_now(job_id=created.job_id,
                     job_parameters={"run_date": "2026-01-01"},
                     idempotency_token="orders-2026-01-01").result(timeout=timedelta(hours=2))

print(run.state.result_state)
for t in run.tasks:
    print(t.task_key, t.state.result_state, t.run_id)
```

```text
RunResultState.SUCCESS
bronze RunResultState.SUCCESS 1122334455
silver RunResultState.SUCCESS 1122334466
```

(Run ids are illustrative.) The waiter returns when the run reaches a terminal life-cycle state; a run that ends `FAILED` is returned rather than raised in many SDK versions, so always check `result_state` explicitly.

### Asset Bundles and CI/CD

Jobs created by clicking in the UI drift: nobody knows which version of the DAG is in production or who changed the cluster size. **Databricks Asset Bundles** (`databricks.yml`) keep the job definition, the code it runs and per-environment settings together in Git, and the CLI deploys them:

```bash
databricks bundle validate -t dev          # schema and reference checks
databricks bundle deploy   -t dev          # uploads code, creates/updates the job (dev-prefixed, paused schedules)
databricks bundle run orders_etl -t dev --params run_date=2026-01-01
databricks bundle deploy   -t prod         # from CI, authenticated as a service principal
```

Key behaviours: `mode: development` prefixes resource names with the user and pauses schedules so dev copies never fire on their own; `mode: production` adds checks for production-safe settings (for example around `run_as` and permissions) and marks the deployed job as managed by the bundle so UI edits are discouraged or locked. A typical CI pipeline runs unit tests, `bundle validate`, deploys to a staging target, runs an integration job (`bundle run`), and only then deploys to prod. Example 1 shows a full bundle.

---

## 11. Orchestrating with Apache Airflow

Use Airflow when pipelines span many systems, you already standardise on it, or you need advanced scheduling/backfill semantics. Provider: `apache-airflow-providers-databricks`.

Connection: Airflow Connection `databricks_default` (`Databricks` type) with host and an OAuth M2M client id/secret (provider versions support `client_id`/`client_secret` via extras) or token; or Azure Managed Identity/Entra options.

### Operators

| Operator | Calls | Use |
|---|---|---|
| `DatabricksRunNowOperator` | `jobs/run-now` | Trigger an existing job (preferred: job logic managed in Databricks/bundles) |
| `DatabricksSubmitRunOperator` | `jobs/runs/submit` | One-off run with inline spec |
| `DatabricksWorkflowTaskGroup` + `DatabricksNotebookOperator` | Creates a Databricks job from Airflow tasks | Run Airflow-defined tasks as a single multi-task Databricks job (shared job cluster, repair from Airflow) |
| `DatabricksSqlOperator`, `DatabricksCopyIntoOperator`, `DatabricksSqlSensor`, `DatabricksPartitionSensor` | SQL warehouses | SQL and sensors |
| `DatabricksReposUpdateOperator` etc. | Repos API | |

```python
from datetime import datetime, timedelta
from airflow import DAG
from airflow.providers.databricks.operators.databricks import DatabricksRunNowOperator

default_args = {"retries": 1, "retry_delay": timedelta(minutes=5), "owner": "data-eng"}

with DAG("orders_daily", start_date=datetime(2026, 1, 1), schedule="0 2 * * *",
         catchup=False, default_args=default_args, max_active_runs=1) as dag:

    run_etl = DatabricksRunNowOperator(
        task_id="run_orders_etl",
        databricks_conn_id="databricks_default",
        job_id=1234,
        job_parameters={"run_date": "{{ ds }}"},
        idempotency_token="orders-etl-{{ ds }}-{{ ti.try_number }}",   # one token per Airflow try
        polling_period_seconds=60,
        wait_for_termination=True,
        deferrable=True,              # frees the worker slot while waiting (needs triggerer)
        do_xcom_push=True,
    )
```

Design considerations:

- **Who owns retries?** Avoid double retries: Databricks task retries (transient) + Airflow retry (whole run) multiply. If Airflow retries `run-now`, make it a *new* run with a *new* token or reuse the same token only when you want the same run.
- `deferrable=True` uses the triggerer to poll asynchronously (provider >= 6.x/7.x); otherwise a worker slot polls for the whole job duration.
- **Cancelling**: when the Airflow task is killed, the operator calls `cancel-run` (on_kill); ensure that matches expectations.
- **Data interval templating**: pass `{{ ds }}` / `{{ data_interval_start }}` as job parameters; the Databricks job should accept `run_date`.
- **Backfills**: Airflow `catchup`/`airflow dags backfill` provides date-by-date reruns; each triggers a Databricks run (set `max_active_runs` and job `queue` to avoid overload).
- **Auth/Network**: Airflow needs to reach the workspace; use a service principal with `CAN_MANAGE_RUN` on the job only.
- **Alternatives**: Azure Data Factory `Databricks Job` activity, AWS Step Functions with the Jobs API, Dagster/Prefect integrations, Databricks-native triggers (file arrival, table update) to avoid an external scheduler where the pipeline lives only in Databricks.
- Observability split: Airflow shows DAG-level; Databricks run page shows task-level. Pass `{{ run_id }}` and Airflow run id as job tags/parameters for traceability.
- Prefer one Databricks multi-task job per business pipeline, orchestrated by one Airflow task, rather than mirroring every Databricks task as an Airflow task (less latency, shared clusters, simpler repairs), unless you need the Airflow-level dependency semantics.

---

## 12. Cost management

### Cost model

```
Classic compute cost = DBUs consumed x $/DBU (SKU: Jobs Compute, All-Purpose, SQL, DLT, Serverless...)
                     + cloud VM cost (+ EBS/disks, network, NAT) - instance discounts
Serverless cost      = DBUs consumed x serverless $/DBU (VM cost included)
```

| Dimension | All-purpose | Job compute | Serverless jobs |
|---|---|---|---|
| DBU price | Highest per DBU | Lower | Bundled rate (higher per DBU, no VM bill) |
| Start time | Always-on or minutes | Minutes (seconds with pools) | Seconds |
| Isolation | Shared by users | Per run | Per run |
| Idle cost | Pay while running until auto-terminate | None after run | None |
| Config control | Full | Full | Limited |
| Best for | Interactive dev | Scheduled prod ETL | Short/spiky jobs, simplicity |

### Levers and trade-offs

1. **Use job (or serverless) compute for anything scheduled**; reserve all-purpose for development. Enforce via policy and permissions (job tasks may not target `existing_cluster_id` in prod; a policy cannot forbid this directly, use review/bundles).
2. **Right-size**: use Spark UI/ganglia-like metrics (`system.compute.node_timeline`: CPU, memory utilisation) to downsize idle fleets; autoscale with sensible min/max.
3. **Spot with on-demand driver** for fault-tolerant batch (savings often 50-70% on VM portion; DBU cost is unchanged by spot).
4. **Photon**: DBU multiplier (higher) vs faster runtime; benchmark per job; keep for SQL/DataFrame heavy, remove for Python-UDF heavy.
5. **Shared job clusters** within a job to amortise start-up; avoid tiny jobs on cold clusters (batch them or use serverless/pools).
6. **Pools** reduce start time at cost of idle VMs (no DBUs).
7. **Auto-termination** on all-purpose (<= 30-60 min), `idle` detection caveats (running streams or JDBC sessions prevent idle).
8. **Reserved/committed use**: Databricks commit contracts (discounted DBU) and cloud reserved instances/savings plans for stable base load.
9. **Reduce work**: partition pruning, clustering, incremental processing (`availableNow` streaming vs full recompute), file compaction/predictive optimisation, avoid `SELECT *` on wide tables, compact small files, AQE.
10. **Tag everything**: `custom_tags` propagate to cloud billing and `system.billing.usage.custom_tags`; budgets/serverless budget policies attribute spend by team/job.
11. **Right engine per workload**: SQL transformations on SQL warehouses (serverless) can be cheaper than clusters; DLT for managed streaming.
12. **Retries cost**: each retry re-bills compute; cap `max_retries`; set `timeout_seconds` to prevent runaway jobs (a hung job burns DBUs until killed): a **timeout is a cost control**.
13. **Continuous vs triggered**: a 24x7 stream costs VM+DBU continuously; consider `availableNow` on 15-minute schedule if latency allows.

### Measuring

```sql
-- Cost per job (DBUs and approximate dollars via list prices; verify columns)
SELECT u.usage_metadata.job_id AS job_id,
       u.sku_name,
       SUM(u.usage_quantity) AS dbus,
       SUM(u.usage_quantity * p.pricing.default) AS list_cost_usd
FROM system.billing.usage u
JOIN system.billing.list_prices p
  ON u.sku_name = p.sku_name
 AND u.usage_start_time >= p.price_start_time
 AND (p.price_end_time IS NULL OR u.usage_end_time <= p.price_end_time)
WHERE u.usage_date >= current_date() - 30 AND u.usage_metadata.job_id IS NOT NULL
GROUP BY ALL
ORDER BY list_cost_usd DESC
LIMIT 20;

-- Which jobs still run on all-purpose compute (a red flag)?
SELECT usage_metadata.job_id, SUM(usage_quantity) AS dbus
FROM system.billing.usage
WHERE sku_name LIKE '%ALL_PURPOSE%' AND usage_metadata.job_id IS NOT NULL
  AND usage_date >= current_date() - 30
GROUP BY ALL ORDER BY dbus DESC;
```

Unit economics: track cost per run, cost per TB processed, and cost per output row alongside duration; regressions are detected by alerting on week-over-week deltas. Remember the cloud VM bill is not in `system.billing.usage` (classic compute), so combine with cloud cost data (tags) for total cost of ownership.

---

## Worked examples

### Example 1: medallion job as a bundle with a quality gate

```yaml
# databricks.yml (excerpt)
bundle:
  name: orders_pipeline

variables:
  catalog: {default: dev}
  warehouse_id: {description: "SQL warehouse for the gold SQL task"}
  sp_app_id: {description: "Application id of the prod service principal"}

targets:
  dev:
    mode: development
    default: true
    variables: {catalog: dev}
  prod:
    mode: production
    variables: {catalog: prod}
    run_as: {service_principal_name: ${var.sp_app_id}}

resources:
  jobs:
    orders_etl:
      name: orders_etl_${bundle.target}
      max_concurrent_runs: 1
      queue: {enabled: true}
      schedule: {quartz_cron_expression: "0 0 2 * * ?", timezone_id: UTC}
      parameters:
        - {name: run_date, default: "{{job.start_time.iso_date}}"}
        - {name: catalog, default: ${var.catalog}}
      email_notifications: {on_failure: [data-oncall@acme.com]}
      health:
        rules: [{metric: RUN_DURATION_SECONDS, op: GREATER_THAN, value: 5400}]
      job_clusters:
        - job_cluster_key: etl
          new_cluster:
            spark_version: 15.4.x-scala2.12
            node_type_id: i4i.xlarge
            autoscale: {min_workers: 2, max_workers: 10}
            data_security_mode: USER_ISOLATION
            aws_attributes: {availability: SPOT_WITH_FALLBACK, first_on_demand: 1}
            custom_tags: {team: sales, pipeline: orders}
      tasks:
        - task_key: bronze
          job_cluster_key: etl
          max_retries: 2
          min_retry_interval_millis: 120000
          timeout_seconds: 3600
          python_wheel_task: {package_name: acme_etl, entry_point: bronze,
                              named_parameters: {run_date: "{{job.parameters.run_date}}", catalog: "{{job.parameters.catalog}}"}}
          libraries: [{whl: ../dist/*.whl}]
        - task_key: silver
          depends_on: [{task_key: bronze}]
          job_cluster_key: etl
          python_wheel_task: {package_name: acme_etl, entry_point: silver,
                              named_parameters: {run_date: "{{job.parameters.run_date}}", catalog: "{{job.parameters.catalog}}"}}
          libraries: [{whl: ../dist/*.whl}]
        - task_key: validate
          depends_on: [{task_key: silver}]
          job_cluster_key: etl
          notebook_task: {notebook_path: ../src/validate.py}     # sets task value n_bad
        - task_key: gate
          depends_on: [{task_key: validate}]
          condition_task: {op: EQUAL_TO, left: "{{tasks.validate.values.n_bad}}", right: "0"}
        - task_key: gold
          depends_on: [{task_key: gate, outcome: "true"}]
          sql_task: {warehouse_id: ${var.warehouse_id}, file: {path: ../sql/gold.sql}}
        - task_key: alert_bad_data
          depends_on: [{task_key: gate, outcome: "false"}]
          notebook_task: {notebook_path: ../src/alert_bad_data.py}
        - task_key: audit
          depends_on: [{task_key: gold}, {task_key: alert_bad_data}]
          run_if: NONE_FAILED
          job_cluster_key: etl
          notebook_task: {notebook_path: ../src/write_run_audit.py}
```

Under the hood and reasoning:

- `bronze`/`silver` share the `etl` job cluster started by the first task; spot workers with an on-demand driver; retries (2, 2-minute spacing) cover transient spot/network issues, not logic errors.
- The `validate` task counts violations and sets `n_bad` as a task value; the condition task branches. The untaken branch becomes `EXCLUDED`, and the `audit` task with `NONE_FAILED` runs whichever branch ran (it would be excluded under `ALL_SUCCESS`).
- All writes in the wheel are idempotent (`replaceWhere` on `run_date` for silver, MERGE for bronze dedupe), so retries and repair runs are safe.
- The prod target runs as a service principal (`run_as`); the dev target deploys a user-prefixed copy with paused schedules, so developers can iterate without touching production.
- `warehouse_id` and `sp_app_id` have no defaults, so each target (or CI via `--var`) must supply them; `bundle validate` fails fast if they are missing.

```python
# src/validate.py (task)
dbutils.widgets.text("run_date", ""); dbutils.widgets.text("catalog", "dev")
rd, cat = dbutils.widgets.get("run_date"), dbutils.widgets.get("catalog")
bad = spark.sql(f"""
  SELECT count(*) FROM {cat}.silver.orders
  WHERE order_date = :d AND (order_id IS NULL OR amount < 0)""", args={"d": rd}).first()[0]
dbutils.jobs.taskValues.set(key="n_bad", value=int(bad))
```

Condition-task comparison note: values are compared as strings or numbers depending on operator; `EQUAL_TO` on `"0"` works for integer-valued dynamic references (verify with your version, use `GREATER_THAN` with numeric semantics where unsure).

### Example 2: file-arrival ingestion with Auto Loader

```python
# ingest_task.py (Python script / notebook task) - idempotent, drains everything available
from pyspark.sql import functions as F

(spark.readStream.format("cloudFiles")
   .option("cloudFiles.format", "json")
   .option("cloudFiles.schemaLocation", "/Volumes/prod/bronze/_schemas/events")
   .option("cloudFiles.schemaEvolutionMode", "addNewColumns")
   .load("s3://acme-landing/events/")
   .withColumn("_ingest_ts", F.current_timestamp())
   .writeStream
   .option("checkpointLocation", "/Volumes/prod/bronze/_chk/events")
   .option("mergeSchema", "true")
   .trigger(availableNow=True)
   .toTable("prod.bronze.events")
   .awaitTermination())
```

Job trigger:

```json
"trigger": {"pause_status": "UNPAUSED",
            "file_arrival": {"url": "s3://acme-landing/events/",
                             "min_time_between_triggers_seconds": 600,
                             "wait_after_last_change_seconds": 120}},
"max_concurrent_runs": 1
```

How it works: the trigger service detects changes in the external location and starts a run, debounced by 120 s of quiet and at most once per 10 min. The task does not need to know which files arrived: the Auto Loader checkpoint holds ingested-file state (RocksDB under the checkpoint) so even duplicate or overlapping triggers produce exactly-once ingestion. With `availableNow` the query processes the backlog in rate-limited micro-batches, then stops, so the job cluster terminates and cost tracks data volume. With a `NEW COLUMN` event, Auto Loader (`addNewColumns`) fails the stream once with `UnknownFieldException`; set `max_retries=1` on the task so the retry picks up the updated schema file automatically. Alerting: a freshness SQL alert on `max(_ingest_ts)` catches the case of no arrivals.

### Example 3: Airflow DAG with a conditional publish

```python
from datetime import datetime, timedelta
from airflow import DAG
from airflow.operators.python import BranchPythonOperator
from airflow.operators.empty import EmptyOperator
from airflow.providers.databricks.operators.databricks import DatabricksRunNowOperator
from airflow.providers.databricks.hooks.databricks import DatabricksHook

def choose(**ctx):
    # inspect the finished Databricks run to decide the branch (e.g. rows loaded as a task value)
    run_id = ctx["ti"].xcom_pull(task_ids="etl", key="run_id")
    hook = DatabricksHook(databricks_conn_id="databricks_default")
    out = hook.get_run(run_id)
    return "publish" if out["state"]["result_state"] == "SUCCESS" else "skip"

with DAG("orders_nightly", start_date=datetime(2026, 1, 1), schedule="0 2 * * *",
         catchup=True, max_active_runs=1,
         default_args={"retries": 1, "retry_delay": timedelta(minutes=10)}) as dag:

    etl = DatabricksRunNowOperator(
        task_id="etl", job_id=1234,
        job_parameters={"run_date": "{{ ds }}"},
        idempotency_token="orders-{{ ds }}-{{ ti.try_number }}",
        deferrable=True, polling_period_seconds=60)

    # all_done: the branch must run even when the etl task failed, otherwise "skip" is unreachable
    branch = BranchPythonOperator(task_id="branch", python_callable=choose, trigger_rule="all_done")
    publish, skip = EmptyOperator(task_id="publish"), EmptyOperator(task_id="skip")
    etl >> branch >> [publish, skip]
```

Under the hood: the operator POSTs `run-now` with the date parameter, receives a `run_id` and (deferrable) hands polling to the triggerer; it cancels the Databricks run on Airflow task kill. `catchup=True` with `{{ ds }}` gives replayable per-date backfills, each producing a Databricks run for that `run_date` (job must be date-parameterised and idempotent, with `max_active_runs=1` plus job `queue` to serialise). Retry layering: Databricks retries transient task failures inside the run; Airflow retries only whole-run failures; the token includes the try number so a retry creates a new run rather than attaching to the failed one. The branch task uses `trigger_rule="all_done"` so it still runs, and can route to `skip` (or an alerting task), when the Databricks run failed; with the default `all_success` the failure path would be unreachable.

---

## Cheat sheet

| Area | Item | Notes |
|---|---|---|
| Job settings | `tasks`, `job_clusters`, `parameters`, `schedule`/`trigger`/`continuous`, `max_concurrent_runs` (default 1), `queue`, `run_as`, `timeout_seconds`, `tags`, `health`, `git_source`, `environments` | Jobs API 2.1 |
| Task types | notebook, spark_python, python_wheel, spark_jar, spark_submit (legacy), sql, pipeline (DLT), dbt, run_job, condition, for_each | |
| `run_if` | ALL_SUCCESS (default), AT_LEAST_ONE_SUCCESS, NONE_FAILED, ALL_DONE, AT_LEAST_ONE_FAILED, ALL_FAILED | |
| Retry | `max_retries`, `min_retry_interval_millis`, `retry_on_timeout`, `timeout_seconds` | whole task re-executes from the top |
| Lifecycle | `life_cycle_state` (PENDING, QUEUED, RUNNING, TERMINATED, SKIPPED, INTERNAL_ERROR) vs `result_state` | poll the first, judge by the second |
| Triggers | Quartz cron + `timezone_id`, periodic, file_arrival, table_update, continuous | use UTC for critical cron |
| Dynamic values | `{{job.id}}`, `{{job.run_id}}`, `{{job.start_time.iso_date}}`, `{{job.parameters.x}}`, `{{tasks.k.values.v}}`, `{{input}}` | |
| Task values | `dbutils.jobs.taskValues.set/get` | small JSON, ~48 KiB |
| Parameters | job `parameters[]`, notebook `base_parameters`, widgets | strings only |
| Alerts | email, webhook/notification destinations, `health` duration rules, streaming backlog rules, SQL alerts | `alert_on_last_attempt` |
| Repair | `jobs repair-run`, `rerun_tasks`, `rerun_all_failed_tasks` | failed + dependants |
| API | `run-now`, `runs/submit`, `runs/get`, `runs/get-output` (task run id), `runs/cancel`, `runs/repair` | `idempotency_token` |
| CLI | `databricks jobs run-now`, `get-run`, `repair-run`, `list-runs`; `databricks bundle validate`, `deploy`, `run` | |
| Policies | fixed, forbidden, allowlist, blocklist, regex, range, unlimited; `hidden`, `isOptional`; policy families | `CAN_USE` |
| Cost | Job compute < all-purpose per DBU; spot; Photon trade-off; pools; serverless; timeouts; tags | `system.billing.usage` |
| Airflow | `DatabricksRunNowOperator`, `DatabricksSubmitRunOperator`, `DatabricksWorkflowTaskGroup`, `deferrable=True` | |
| Idempotent writes | MERGE, replaceWhere, INSERT OVERWRITE, COPY INTO, Auto Loader checkpoint, `txnAppId/txnVersion` | |

---

## Quiz

1. A task with default settings has an upstream task that failed. The task state is:
   - A. `FAILED`  B. `UPSTREAM_FAILED`  C. `SKIPPED`  D. `RUNNING`

2. Which `run_if` value makes an error-notification task run only when at least one dependency failed?
   - A. `ALL_DONE`  B. `NONE_FAILED`  C. `AT_LEAST_ONE_FAILED`  D. `ALL_SUCCESS`

3. A job at `max_concurrent_runs=1` (queue disabled) is triggered while a run is active. What happens?
   - A. Both run  B. New trigger skipped  C. Active run cancelled  D. Trigger queued indefinitely

4. Which is best for passing a 2 GB intermediate result between tasks?
   - A. Task values  B. Notebook exit string  C. A Delta table/volume  D. Job parameters

5. The file arrival trigger passes the list of new files to the job.
   - A. True  B. False

6. What does a repair run re-execute?
   - A. The entire run  B. Selected/failed tasks and their dependants  C. Only the failed task, never dependants  D. Only tasks on all-purpose clusters

7. Which cluster policy rule type forces a value and can hide it from users?
   - A. `allowlist`  B. `fixed` with `hidden`  C. `range`  D. `unlimited`

8. In Airflow with the Databricks provider, which setting frees a worker slot while waiting for the run?
   - A. `wait_for_termination=False` only  B. `deferrable=True`  C. `do_xcom_push`  D. `polling_period_seconds=0`

9. Which is a valid reason to schedule cron in UTC?
   - A. Cheaper compute  B. Avoid DST skipped/duplicated runs  C. Required by Quartz  D. Faster start

10. What is the primary cost reason to prefer job compute over all-purpose for scheduled ETL?
   - A. Lower DBU rate and automatic termination  B. Faster Spark  C. No VM bill  D. Free Photon

<details markdown="1">
<summary>Answers</summary>

1. B. Dependants of a failed task with `ALL_SUCCESS` are marked `UPSTREAM_FAILED` and not run.
2. C. `AT_LEAST_ONE_FAILED` is the error-handler condition.
3. B. Without queueing the overlapping trigger is skipped.
4. C. Large data goes through tables or volumes; task values are small.
5. B (False). It triggers only; tasks must discover new data themselves.
6. B. Repair re-runs failed tasks plus their downstream dependants.
7. B. `fixed` sets the value; `hidden: true` removes it from the UI.
8. B. Deferrable operators hand polling to the triggerer.
9. B. UTC avoids daylight-saving skipped or repeated local times.
10. A. Job compute has a lower DBU rate and terminates when done.

</details>

---

## Scenario-based problems

### Scenario 1: a "successful" run with missing data

A 6-task job (bronze, silver, gold, publish) shows SUCCESS every night, but on Tuesday the executive dashboard was empty. Investigation shows the bronze notebook caught a `ConnectionError` from the source API, logged it, and called `dbutils.notebook.exit("done")`; silver processed zero rows; gold overwrote yesterday's table with an empty one. The job has no timeouts or alerts on row counts. Fix the design.

<details markdown="1">
<summary>Solution</summary>

Root causes: swallowed exception, destructive overwrite with no gate, no data-quality or freshness alert.

1. Bronze: raise on failure after bounded retries inside code (backoff) so the task fails and `max_retries` plus alerts apply.
2. Add a **validate** task after silver that sets task values (`n_rows`, `n_bad`) and a **condition task** (`n_rows > 0`) gating gold/publish; the false branch alerts and leaves gold untouched.
3. Make gold writes non-destructive on empty input: `replaceWhere` for the run date and refuse when the staging count is zero; or write to staging then swap/MERGE.
4. Add a freshness SQL alert on `max(updated_at)` of gold with a threshold, plus a `health` duration rule.
5. Recovery: `RESTORE TABLE gold TO VERSION AS OF <n>` (or time travel) then repair/re-run once the source is healthy.

```python
# bronze: bounded retry, then raise
import time, random, requests
def fetch(url, attempts=5):
    for i in range(attempts):
        try:
            r = requests.get(url, timeout=30); r.raise_for_status(); return r.json()
        except (requests.ConnectionError, requests.Timeout):
            if i == attempts - 1: raise
            time.sleep(2 ** i + random.random())
```
</details>

### Scenario 2: cost spike from Photon and streaming

FinOps reports that a team's Databricks bill doubled: a nightly 40-minute job on 16 nodes now runs 35 minutes with Photon (DBU multiplier ~2x), and a new stream runs continuously on an all-purpose cluster to deliver 5-minute freshness. The team can accept 15-minute freshness. Analyse and propose actions.

<details markdown="1">
<summary>Solution</summary>

Photon: runtime fell about 12% but the DBU rate per node-hour roughly doubled, so DBU cost rose ~75% (DBU cost per run is proportional to time x rate: 35 x 2 = 70 vs 40 x 1 = 40, assuming a 2x multiplier; check your actual multiplier). VM cost fell 12%. Photon pays off only if runtime falls by more than the multiplier; here it does not. Action: disable Photon for this job (benchmark with `runtime_engine: STANDARD`) or find a workload where it helps (join/scan-heavy SQL), or reduce the node count.

Stream: a continuous stream on all-purpose compute pays the higher all-purpose DBU rate 24x7 plus VM. Options: change to a **job** with a `availableNow` trigger every 15 minutes on a job cluster (or serverless); this runs maybe 5 minutes of each 15 (the rest idle/terminated, but cluster start time of 3-5 minutes eats the benefit: use a pool, or keep a continuous job on job compute with small fixed size, or serverless). Compare:

```
continuous, all-purpose, 4 nodes: 24h x rate_AP x 4
15-min availableNow, serverless/pool-backed job: ~8h billed x rate_jobs x 4 (estimate from run history)
```

Validate with `system.billing.usage` grouped by `sku_name` and `usage_metadata.job_id`; set tags and a budget policy; add a `timeout_seconds` to bound hung runs.
</details>

### Scenario 3: backfill 90 days with for-each

You must reprocess 90 daily partitions of `prod.silver.events` using a notebook `process_day` (accepts `run_date`, writes with `replaceWhere`). A nightly job already exists; backfill must not overload the cluster or run on production's nightly cluster. Starter:

```json
{
  "name": "events_backfill",
  "tasks": [
    {"task_key": "gen_dates", "notebook_task": {"notebook_path": "/Workspace/etl/gen_dates"}},
    {"task_key": "backfill"}
  ]
}
```

Write the job spec and the `gen_dates` notebook.

<details markdown="1">
<summary>Solution</summary>

`gen_dates` notebook:

```python
import datetime as dt, json
dbutils.widgets.text("start", "2026-01-01"); dbutils.widgets.text("days", "90")
start = dt.date.fromisoformat(dbutils.widgets.get("start"))
days = int(dbutils.widgets.get("days"))
dates = [str(start + dt.timedelta(days=i)) for i in range(days)]
dbutils.jobs.taskValues.set(key="dates", value=json.dumps(dates))
```

Job:

```json
{
  "name": "events_backfill",
  "max_concurrent_runs": 1,
  "parameters": [{"name": "start", "default": "2026-01-01"}, {"name": "days", "default": "90"}],
  "job_clusters": [{"job_cluster_key": "bf", "new_cluster": {
      "spark_version": "15.4.x-scala2.12", "node_type_id": "i4i.2xlarge",
      "autoscale": {"min_workers": 4, "max_workers": 16},
      "data_security_mode": "USER_ISOLATION",
      "aws_attributes": {"availability": "SPOT_WITH_FALLBACK", "first_on_demand": 1},
      "custom_tags": {"purpose": "backfill", "team": "sales"}}}],
  "tasks": [
    {"task_key": "gen_dates", "job_cluster_key": "bf",
     "notebook_task": {"notebook_path": "/Workspace/etl/gen_dates",
                       "base_parameters": {"start": "{{job.parameters.start}}", "days": "{{job.parameters.days}}"}}},
    {"task_key": "backfill", "depends_on": [{"task_key": "gen_dates"}],
     "for_each_task": {
       "inputs": "{{tasks.gen_dates.values.dates}}",
       "concurrency": 4,
       "task": {"task_key": "backfill_day", "job_cluster_key": "bf",
                "max_retries": 2, "min_retry_interval_millis": 60000, "timeout_seconds": 7200,
                "notebook_task": {"notebook_path": "/Workspace/etl/process_day",
                                  "base_parameters": {"run_date": "{{input}}"}}}}}
  ]
}
```

Reasoning: a dedicated job (not the nightly job) with its own spot-backed cluster avoids contending with production. `concurrency: 4` bounds simultaneous days; each `process_day` uses `replaceWhere` so retries and re-runs are idempotent and a failed iteration can be repaired alone. Dates flow via a task value (small JSON). Tune concurrency by watching driver memory and executor utilisation; if iterations are small, increase it. Verify the `inputs` JSON string form in your API version.
</details>

### Scenario 4: governance policy for job clusters

Platform wants a policy for data engineers' job clusters: Photon optional; only standard access mode; DBR 15.x/16.x LTS only; node types limited to three i4i sizes; autoscale max 12; spot with on-demand driver; required tags `team` and `cost_center` (format `CC-1234`); no init scripts; auto-termination irrelevant for jobs. Write the policy JSON and the CLI commands to apply it, and explain what happens when a user violates it.

<details markdown="1">
<summary>Solution</summary>

```json
{
  "cluster_type": {"type": "fixed", "value": "job"},
  "spark_version": {"type": "regex", "pattern": "(15|16)\\.[0-9]+\\.x-scala2\\.1[23]", "defaultValue": "15.4.x-scala2.12"},
  "node_type_id": {"type": "allowlist", "values": ["i4i.xlarge", "i4i.2xlarge", "i4i.4xlarge"], "defaultValue": "i4i.xlarge"},
  "driver_node_type_id": {"type": "allowlist", "values": ["i4i.xlarge", "i4i.2xlarge", "i4i.4xlarge"], "defaultValue": "i4i.xlarge"},
  "autoscale.min_workers": {"type": "range", "minValue": 1, "maxValue": 4, "defaultValue": 2},
  "autoscale.max_workers": {"type": "range", "minValue": 1, "maxValue": 12, "defaultValue": 6},
  "data_security_mode": {"type": "fixed", "value": "USER_ISOLATION", "hidden": true},
  "runtime_engine": {"type": "unlimited", "defaultValue": "STANDARD"},
  "aws_attributes.availability": {"type": "fixed", "value": "SPOT_WITH_FALLBACK", "hidden": true},
  "aws_attributes.first_on_demand": {"type": "fixed", "value": 1, "hidden": true},
  "custom_tags.team": {"type": "unlimited", "isOptional": false},
  "custom_tags.cost_center": {"type": "regex", "pattern": "CC-[0-9]{4}"},
  "init_scripts.*.workspace.destination": {"type": "forbidden"},
  "init_scripts.*.volumes.destination": {"type": "forbidden"},
  "init_scripts.*.s3.destination": {"type": "forbidden"}
}
```

```bash
POLICY_ID=$(databricks cluster-policies create --json "$(jq -n --arg d "$(cat job_policy.json)" '{name:"job-compute-standard", definition:$d}')" | jq -r .policy_id)
databricks permissions set cluster-policies "$POLICY_ID" --json '{
  "access_control_list": [{"group_name": "data-engineers", "permission_level": "CAN_USE"}]}'
```

Violation behaviour: creating/editing a cluster (or running a job whose `new_cluster` references the policy) with a disallowed value, e.g. `i3.8xlarge`, `max_workers: 40`, missing `cost_center`, or an init script, is **rejected** at creation/run time with a policy validation error; fixed/hidden attributes are filled or overridden; `defaultValue` fills unspecified fields only when `apply_policy_default_values` is used in API requests (UI applies it automatically). Policy changes do not alter existing clusters until edited, so run a compliance check. Validate attribute paths (`init_scripts.*...`) and the regex escaping against your workspace by creating a test cluster as a non-admin.
</details>

### Scenario 5: duplicate triggers from an orchestrator

An external orchestrator calls `run-now` with a 30-second HTTP timeout; under API latency it retries and you find two concurrent runs of the nightly job loading the same partition, producing duplicate rows in a table that uses plain appends. Fix at both the orchestration and data layers.

<details markdown="1">
<summary>Solution</summary>

Orchestration layer: send an `idempotency_token` derived from the logical run (e.g. `orders-2026-01-01`); a retry with the same token returns the existing run instead of creating a new one. Set `max_concurrent_runs=1` with `queue.enabled=false` so duplicates are skipped, or use `queue` if triggers should serialise (the second then runs after the first, harmless only if idempotent). Raise the HTTP timeout and use SDK retry logic with backoff; poll for completion rather than relying on a single long call.

Data layer: replace plain `append` with idempotent writes: `MERGE` on `(order_id)` (dedupe in source) or `replaceWhere` on the run date. Clean up existing duplicates:

```sql
CREATE OR REPLACE TABLE prod.silver.orders AS
SELECT * EXCEPT (rn) FROM (
  SELECT *, row_number() OVER (PARTITION BY order_id ORDER BY ingested_at DESC) AS rn
  FROM prod.silver.orders) WHERE rn = 1;
```

(Or a MERGE-based delete of rn > 1 to keep history; time travel preserves the pre-fix state.) Add a uniqueness validation task (`count(*) = count(DISTINCT order_id)`) that gates publishing.
</details>

### Scenario 6: failures on the first of the month

A job processes `{{job.start_time.iso_date}}` partitions and fails on the 1st with "Path does not exist: .../dt=2026-02-01" because upstream lands files 30-90 minutes after midnight, but the job is scheduled at 00:15 UTC. Retries (3 x 5 min) all fail. Options?

<details markdown="1">
<summary>Solution</summary>

The job starts before data exists; time-based schedules encode an assumption about upstream timing. Fix, in order of robustness: (1) switch to a **file arrival** or **table update** trigger (event-driven, with debounce); (2) keep a schedule but add a **sensor-like first task** that polls for the landing marker/partition with a bounded timeout (`timeout_seconds`) and fails loudly; (3) make processing watermark-driven ("process all available since last success") rather than date-driven so late data is picked up by the next run; (4) delay the schedule to the 99th percentile arrival plus margin if the upstream SLA is firm. Retries with a few minutes of spacing are the wrong tool unless sized above the arrival gap. Monthly-only failure might hint at upstream monthly batch jobs; add an alert on missing partitions for early detection.

```python
# first-task poller
import time
def wait_for_partition(path, timeout_s=7200, poll_s=60):
    t0 = time.time()
    while time.time() - t0 < timeout_s:
        try:
            if dbutils.fs.ls(path): return
        except Exception:
            pass
        time.sleep(poll_s)
    raise TimeoutError(f"{path} not available after {timeout_s}s")
```
</details>

---

## Review questions

Interview-style questions; try answering before reading the answer.

**1. What is the difference between `jobs/run-now` and `jobs/runs/submit`?**

`run-now` triggers a run of an existing, persisted job definition: it has permissions, schedule, notifications, history under the job and repair support. `runs/submit` creates a one-time anonymous run from an inline spec with no job object; it appears in the runs list (with a `run_name`), but has no reusable definition. Use `run-now` for production pipelines; `submit` for CI smoke tests or orchestrators that own the full spec. Both accept idempotency tokens.

**2. A task fails after its second retry. What happens to downstream tasks and to independent branches?**

Downstream tasks with the default `run_if=ALL_SUCCESS` are not run and end `UPSTREAM_FAILED`. Independent branches continue and finish; the job run is marked `FAILED`. Tasks with `run_if` of `ALL_DONE` or `AT_LEAST_ONE_FAILED` do run (cleanup/alerting). To rerun, use **repair run** for the failed task; it re-executes it and its dependants only, reusing outputs of successful tasks.

**3. Why can a retry produce duplicate data and how do you design against it?**

A retry re-executes the entire task from the start. If the first attempt committed some output (an append, an API call, a file drop) before failing, the retry repeats it. Design tasks as idempotent: write with `MERGE` on a key, `replaceWhere`/partition overwrite for the run's slice, or `txnAppId/txnVersion`; use checkpointed ingestion (Auto Loader/`COPY INTO`); key external calls with idempotency keys derived from `{{job.run_id}}`/parameters, not wall-clock. Also parameterise the date; `current_date()` makes a retry after midnight process the wrong day.

**4. Compare file arrival and table update triggers.**

File arrival monitors a UC external location/volume path for new files and starts a run (debounced via `wait_after_last_change_seconds`, rate-limited via `min_time_between_triggers_seconds`); the run is not told which files arrived, so use checkpointed ingestion. Table update triggers on new versions of specified UC tables (any or all updated), suited to chaining pipelines owned by different teams without time-based coupling. Both require UC and appropriate privileges for the run-as principal; neither replays missed events beyond what the current state shows.

**5. Your cron job scheduled at `0 30 2 * * ?` in `America/New_York` did not run on one March Sunday and ran twice on one November Sunday. Why?**

DST: on spring-forward 02:30 local does not exist; on fall-back 01:00-02:00 repeats. Depending on scheduler semantics the job was skipped/shifted or ran in both instances of an hour. Mitigation: schedule in UTC for pipeline jobs; ensure tasks are idempotent and date-parameterised so a duplicate run is harmless, and `max_concurrent_runs=1` prevents overlap. Add a freshness alert so a skipped run is detected.

**6. When would you use a for-each task instead of generating tasks programmatically?**

For-each handles a dynamic list (from a parameter or a previous task's value) with a bounded `concurrency` and a single nested task template, giving per-iteration run status, retries and repair without redefining the job. Programmatic generation (bundle templating, Python/Jinja) produces a static DAG visible at deploy time, with per-table custom dependencies. Use for-each for homogeneous work over a dynamic set (loading N tables); static tasks when each unit has distinct dependencies or compute.

**7. Explain how a shared job cluster behaves across tasks and what can go wrong.**

The first task that references `job_cluster_key` starts the cluster; subsequent tasks reuse it concurrently or sequentially; it terminates after the last dependent task completes. Pitfalls: concurrent tasks compete for the same executors (one heavy notebook can starve others); library installs and Spark conf are cluster-wide, so a notebook-scoped `%pip` is safer than cluster libs when tasks need conflicting versions; a cluster failure fails all in-flight tasks; temp views and cached data are per-notebook and are not a data-passing mechanism; memory leaks accumulate across tasks in the same driver JVM; autoscaling reacts to aggregate load. If isolation matters, give heavy tasks their own cluster keys.

**8. What is `max_concurrent_runs` and what happens when the limit is hit?**

It caps simultaneously active runs of one job (default 1). Without queueing, a new trigger (e.g. scheduled) is skipped, creating a `SKIPPED` run; with `queue.enabled=true` runs wait FIFO (with a limit/TTL on queue time per docs). Choose `1` + queue when overlap would corrupt state (non-idempotent writes) but you must not lose triggers; `>1` for independent parameterised runs (backfills).

**9. How do cluster policies interact with jobs, and why might a job break after a policy change?**

A job's `new_cluster` references `policy_id`; at run time the cluster spec is validated against the policy (forbidden attributes, ranges, allowlists, regexes, required tags) and the run-as/creator must have `CAN_USE`. If the policy later changes (e.g. removes an instance type or narrows `spark_version` regex) existing job definitions become non-compliant and cluster creation fails at the next run: "policy violation" errors. Mitigate by versioning policies, rolling out via test jobs, using policy compliance APIs to enforce/identify non-compliant definitions ahead of time, and defining policies in code with reviews.

**10. Why is `dbutils.notebook.exit("OK")` inside a `try/except` that swallows exceptions harmful?**

It turns failures into SUCCESS: downstream tasks run on bad/missing data, no alert fires, and retries do not trigger. Fail loudly (raise), and use `exit` only to return a value on success.

**11. You pass a list of 500 table names to a for-each task with concurrency 20 on a shared 8-node cluster; the job is slow and some iterations fail with OOM. Diagnose and fix.**

Twenty concurrent iterations compete for 8 nodes' resources inside one driver: the driver hosts all notebook REPLs and all query planning (JVM heap pressure, `maxResultSize`, many Python REPL processes), executors are shared with FIFO scheduling and contention. Fix: lower `concurrency` (e.g. 4-6) to what the driver and cluster can support; use a bigger driver; run iterations on serverless or per-iteration job clusters if isolation is needed; batch small tables into a single notebook that loops with a thread pool; set `spark.scheduler.mode=FAIR` where appropriate; and examine skewed iterations to pick the cut.

**12. How can a downstream task consume a count computed upstream?**

Upstream: `dbutils.jobs.taskValues.set(key="n_rows", value=n)`. Downstream: `dbutils.jobs.taskValues.get(taskKey="extract", key="n_rows", default=0, debugValue=0)` or template `{{tasks.extract.values.n_rows}}` in task parameters or in a condition task. Values are small JSON; large data should move through tables.

**13. Describe how repair runs interact with parameters, compute and idempotency.**

Repair creates a new repair attempt within the same run: selected tasks (failed + dependants, or an explicit list) execute again with the original job parameters unless overridden in the repair request; tasks that succeeded are not re-run and their outputs/task values remain available to dependents. Compute: job clusters are provisioned anew for repaired tasks. Idempotency matters because repaired tasks re-execute from scratch and may overlap with partial writes from the failed attempt. Watch for date-dependent logic (use parameters) and for external side effects. Repair history is visible and billed per attempt.

**14. What are the pros and cons of using Airflow to orchestrate Databricks vs Databricks Workflows alone?**

Airflow: cross-system dependency graph, mature backfill/catch-up, existing org standard, rich operators/sensors, custom Python scheduling logic. Cons: another system to run, secrets/network between Airflow and Databricks, double retry semantics, shallower visibility of tasks inside a Databricks job, polling overhead (mitigated with deferrable operators). Workflows alone: native DAG, shared job clusters, repair runs, file/table triggers, UC lineage, no extra infra. Typical split: Airflow triggers one Databricks job per business pipeline; internal task DAG stays in Databricks.

**15. A job has a `timeout_seconds` of 0 and sometimes hangs on a flaky upstream API for 18 hours. What changes do you make?**

Set per-task `timeout_seconds` sized at ~2-3x the P99 runtime; consider `retry_on_timeout` only if safe; set the job-level timeout; add a `health` rule `RUN_DURATION_SECONDS` to alert before timeout; add client-side timeouts and bounded retries inside the code (`requests` timeouts; circuit breakers); add alerting on cost anomalies. A timeout is both an SLA and a cost control, since a hung cluster bills continuously.

**16. How should secrets and credentials be passed to job tasks?**

Never as job parameters or widgets (visible in run metadata). Use secret scopes read inside the task (`dbutils.secrets.get`), UC service credentials/storage credentials, managed identities, and the job's `run_as` service principal. For `{{secrets/...}}` in cluster Spark conf, ensure the run-as identity can read the scope.

**17. The job for a file-arrival trigger fires 40 times in an hour because small files drip in. How do you tame it?**

Increase `wait_after_last_change_seconds` to debounce bursts and `min_time_between_triggers_seconds` to cap the frequency (e.g. 15 minutes); make the job drain *everything* currently available (Auto Loader `availableNow`) so many triggers collapse into effectively one batch of work; set `max_concurrent_runs=1` with the queue disabled so extra triggers are skipped rather than stacked (safe because each run processes all new data); and consider moving to a continuous or periodic schedule if arrival is constant.

**18. What is the effect of making a notebook task fail via an `assert` after writing data?**

The data stays written (no automatic rollback), the task fails, and downstream tasks do not run. For atomicity either validate before publishing (write to staging, validate, then swap/merge) or implement quarantine. Delta time travel/`RESTORE` can roll back if needed.

**19. A scheduled job on a classic job cluster started failing with "Cloud provider launch failure / insufficient capacity" at 02:00 daily. Options?**

Capacity for the node type in the AZ is exhausted at that time. Use fleet instance types (flexible node types) or an allowlist plus `zone_id: auto` so Databricks picks an AZ with capacity; add on-demand fallback; use pools with pre-warmed nodes during the window; stagger schedules; configure `max_retries` with `min_retry_interval_millis` of several minutes (cluster start failures are retried); or move to serverless jobs. Also check cloud quotas (vCPU limits).

**20. When would you choose serverless job compute over a classic job cluster?**

Serverless starts in seconds and has no VM bill or idle cost, which suits short, spiky or frequent jobs where a multi-minute cluster start would dominate runtime, and teams that do not want to manage node types, spot settings or runtimes. A classic job cluster wins when you need control (specific instance types or GPUs, init scripts, custom Spark conf, JARs on modes that serverless does not support), when long steady jobs benefit from spot pricing and cloud discounts, or when a feature you need is not yet available on serverless. Decide per job using measured cost per run from `system.billing.usage`, not list prices alone.

**21. A colleague implements a 30-table load as one notebook with a Python `for` loop. What do you lose compared to a for-each task, and when is the loop still reasonable?**

With a loop, one failing table fails the whole task, the retry reloads all 30 tables, there is no per-table status or duration in the run UI, and repair cannot target the single failed table. A for-each task gives each table its own task run, attempts, logs and repair, with a `concurrency` bound. The loop is still reasonable for many tiny, fast items where per-iteration scheduling overhead would dominate, ideally with per-item error collection and an explicit raise at the end so the task still fails if any item failed.

**22. Why is `current_date()` inside a task a bug, but `{{job.start_time.iso_date}}` as a job parameter default is fine?**

`current_date()` is evaluated when the code runs, so a retry or repair after midnight, or a delayed queued run, processes a different day than the original attempt. A job parameter default is resolved once when the run starts and is frozen in the run snapshot; retries and repairs reuse it, and a backfill can override it explicitly. The parameter makes the date an input of the run rather than a side effect of wall-clock time.

---

## References

- Databricks Jobs (Workflows) documentation: https://docs.databricks.com/en/jobs/index.html
- Jobs API reference: https://docs.databricks.com/api/workspace/jobs
- Compute policies: https://docs.databricks.com/en/admin/clusters/policies.html
- Databricks Asset Bundles: https://docs.databricks.com/en/dev-tools/bundles/index.html
- Databricks CLI: https://docs.databricks.com/en/dev-tools/cli/index.html
- Databricks SDK for Python: https://docs.databricks.com/en/dev-tools/sdk-python.html
- System tables: https://docs.databricks.com/en/admin/system-tables/index.html
- Auto Loader: https://docs.databricks.com/en/ingestion/auto-loader/index.html
- Airflow Databricks provider: https://airflow.apache.org/docs/apache-airflow-providers-databricks/stable/index.html
- Apache Airflow documentation: https://airflow.apache.org/docs/
- Quartz cron reference (CronTrigger tutorial): http://www.quartz-scheduler.org/documentation/
- Delta Lake documentation: https://docs.delta.io/latest/index.html
- Apache Spark documentation: https://spark.apache.org/docs/latest/
- Armbrust et al., "Delta Lake: High-Performance ACID Table Storage over Cloud Object Stores", PVLDB 2020.
- Books: Reis & Housley, "Fundamentals of Data Engineering" (O'Reilly); Kleppmann, "Designing Data-Intensive Applications" (O'Reilly); Chambers & Zaharia, "Spark: The Definitive Guide".
