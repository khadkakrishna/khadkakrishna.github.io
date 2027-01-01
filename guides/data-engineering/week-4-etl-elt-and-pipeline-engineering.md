# Week 4 — ETL/ELT & Data Pipeline Engineering

> **Theme:** Build production-grade data pipelines with modern orchestration and transformation tools  
> **Schedule:** 8 hours/day, Monday–Friday | Weekend project sessions  
> **Tools needed:** Docker, Apache Airflow (Docker Compose), dbt Core + DuckDB (or Snowflake/BigQuery), Python 3.10+, Git

---

## Day 16 (Mon) — Apache Airflow Fundamentals

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** What is orchestration and why it matters. ETL vs. ELT paradigm shift. Push vs. pull orchestration. Orchestration vs. execution — Airflow orchestrates, it doesn't process large data itself. History of Airflow: created at Airbnb, Apache incubation, current state. |
| **Hour 2** | 60 min | **Theory:** Airflow architecture — Webserver (Flask UI), Scheduler (parses DAGs, triggers tasks), Executor (runs tasks: SequentialExecutor, LocalExecutor, CeleryExecutor, KubernetesExecutor), Metadata Database (PostgreSQL/MySQL — stores DAG state, task instances, variables, connections), Workers (execute tasks in Celery/K8s). |
| **Hour 3** | 60 min | **Theory:** Core concepts — DAGs (Directed Acyclic Graphs), Operators (action units: BashOperator, PythonOperator, sensors, transfers), Tasks (operator instances), Task Instances (task + execution_date), DAG Runs. Dependencies: `>>` and `<<` operators, `chain()`, `cross_downstream()`. Trigger rules: all_success, all_failed, one_success, none_failed, etc. |
| **Hour 4** | 60 min | **Theory:** Scheduling & execution — schedule_interval (cron expressions and presets), start_date, end_date, catchup (backfilling), max_active_runs. Execution date vs. logical date (data_interval_start/end in Airflow 2.x). Timetables for complex schedules. XCom for passing data between tasks (small data only!). Variables and Connections for configuration. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Install Airflow using the official Docker Compose. Pull the docker-compose.yaml from Apache Airflow docs. Start the stack: webserver, scheduler, worker, PostgreSQL, Redis. Access the UI at localhost:8080. Explore the example DAGs. |
| **Hour 6** | 60 min | **Hands-on:** Create your first DAG. Build a pipeline that: (1) BashOperator to echo the date, (2) PythonOperator to fetch data from a public API (e.g., Open Weather API), (3) PythonOperator to transform the JSON response, (4) PythonOperator to save results to a CSV file. Set up proper task dependencies. |
| **Hour 7** | 60 min | **Hands-on:** Create a database ingestion DAG. (1) HttpSensor to check if an API is available, (2) SimpleHttpOperator or PythonOperator to extract data, (3) PythonOperator to transform and validate, (4) PostgresOperator or PythonOperator to load into a PostgreSQL table. Configure Connections via the UI for the HTTP endpoint and database. |
| **Hour 8** | 60 min | **Practice & Review:** Explore the Airflow UI thoroughly. Trigger DAGs manually, view tree/graph/Gantt views, check task logs, clear and retry failed tasks. Set up a Variable via UI and reference it in a DAG. Write a summary of Airflow's execution model: how does a DAG go from Python file to running tasks? |

### Resources
- 📖 *Data Pipelines with Apache Airflow* — Bas Harenslak & Julian de Ruiter (Manning) ⭐
- 🔗 [Apache Airflow Documentation](https://airflow.apache.org/docs/)
- 🔗 [Airflow Docker Compose Quick Start](https://airflow.apache.org/docs/apache-airflow/stable/howto/docker-compose/index.html)
- 🎥 [Airflow Tutorial for Beginners](https://www.youtube.com/results?search_query=apache+airflow+tutorial+for+beginners) — YouTube
- 🔗 [Astronomer Guides](https://docs.astronomer.io/learn) — Excellent Airflow tutorials
- 📝 [Crontab Guru](https://crontab.guru/) — Cron expression helper

---

## Day 17 (Tue) — Advanced Airflow Patterns

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** TaskFlow API (Airflow 2.0+) — `@dag` and `@task` decorators. Automatic XCom passing between decorated tasks. Benefits over traditional operators: cleaner Python code, automatic dependency inference. When to use TaskFlow vs. traditional operators. |
| **Hour 2** | 60 min | **Theory:** Dynamic DAG generation — creating DAGs programmatically from config files (YAML/JSON). `expand()` and `partial()` for dynamic task mapping (Airflow 2.3+). Use cases: one DAG per data source, parameterized pipelines. Dynamic task groups with `TaskGroup`. |
| **Hour 3** | 60 min | **Theory:** Error handling and reliability — retries and retry_delay, exponential backoff. `on_failure_callback`, `on_success_callback`, `sla_miss_callback`. SLA monitoring. Email/Slack alerting on failures. Timeouts: `execution_timeout`, `dagrun_timeout`. Idempotency principle: running a task twice should produce the same result. |
| **Hour 4** | 60 min | **Theory:** Best practices for production Airflow — (1) Keep DAG files small and fast to parse, (2) Avoid top-level code execution in DAG files, (3) Use Pools to limit concurrency, (4) Use priority_weight for task prioritization, (5) Atomic and idempotent tasks, (6) Incremental loading patterns (execution_date-based WHERE clauses), (7) Testing DAGs (dag.test(), pytest), (8) Airflow CLI commands for management. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Rewrite the Day 16 pipeline using TaskFlow API. Use `@task` decorators for all Python functions. Demonstrate automatic XCom passing. Add `@task.branch` for conditional logic (e.g., skip processing if API returns empty data). |
| **Hour 6** | 60 min | **Hands-on:** Build a dynamic pipeline. Create a YAML config file listing 5 data sources (each with URL, table name, schema). Write a DAG that reads the config and dynamically generates extract-transform-load task groups for each source using `expand()` or TaskGroup loops. |
| **Hour 7** | 60 min | **Hands-on:** Production-grade patterns. Add to your pipeline: (1) Retry logic with exponential backoff (3 retries, 5-min base delay), (2) SLA of 30 minutes, (3) Slack notification on failure (use a webhook or just log it), (4) Execution timeout of 10 minutes per task, (5) Pool limiting database tasks to 3 concurrent. |
| **Hour 8** | 60 min | **Practice & Review:** Write unit tests for your DAGs using pytest. Test: (1) DAG loads without errors, (2) Correct number of tasks, (3) Task dependencies are correct, (4) No import errors. Run `airflow dags test` for integration testing. Document your Airflow best practices checklist. |

### Resources
- 📖 *Data Pipelines with Apache Airflow* — Ch. 7–10 (advanced patterns)
- 🔗 [Airflow TaskFlow API Docs](https://airflow.apache.org/docs/apache-airflow/stable/tutorial/taskflow.html)
- 🔗 [Dynamic Task Mapping](https://airflow.apache.org/docs/apache-airflow/stable/authoring-and-scheduling/dynamic-task-mapping.html)
- 🎥 [Airflow Best Practices — Astronomer](https://www.youtube.com/results?search_query=airflow+best+practices+astronomer) — YouTube
- 🔗 [Astronomer Registry](https://registry.astronomer.io/) — Providers and DAG examples
- 📝 Practice: Build a DAG that processes 10 different CSV files in parallel with error handling

---

## Day 18 (Wed) — dbt Fundamentals

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** dbt philosophy — "Analytics is a team sport." ELT workflow: extract and load first (Fivetran/Airbyte/custom), then transform in the warehouse with dbt. dbt as the "T" in ELT. Software engineering practices for analytics: version control, testing, documentation, modularity, CI/CD. |
| **Hour 2** | 60 min | **Theory:** dbt project structure — `dbt_project.yml`, models directory (staging, intermediate, marts), sources, seeds, snapshots, macros, tests, analyses. The `ref()` function and how dbt builds the DAG. The `source()` function for declaring external tables. Model naming conventions: `stg_`, `int_`, `fct_`, `dim_`. |
| **Hour 3** | 60 min | **Theory:** Materializations — `view` (lightweight, always fresh), `table` (persisted, faster queries), `incremental` (append or merge new data only), `ephemeral` (CTE injected into downstream models). Choosing the right materialization: frequency of use, data volume, freshness requirements. Sources and source freshness monitoring. |
| **Hour 4** | 60 min | **Theory:** Testing and documentation — Schema tests (built-in): `unique`, `not_null`, `accepted_values`, `relationships`. Data tests: custom SQL queries that fail if they return rows. `dbt docs generate` and `dbt docs serve` — auto-generated documentation with lineage graph. Description fields in YAML for columns and models. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Set up a dbt project with DuckDB (dbt-duckdb adapter — free, no cloud account needed). Initialize with `dbt init`. Configure `profiles.yml`. Load sample data as seeds (CSV files): customers.csv, orders.csv, payments.csv (use the jaffle_shop example data). Run `dbt seed`. |
| **Hour 6** | 60 min | **Hands-on:** Build the staging layer. Create `models/staging/stg_customers.sql` (rename columns, cast types, add computed fields), `stg_orders.sql`, `stg_payments.sql`. Add a `schema.yml` file with source definitions and column-level tests (unique, not_null). Run `dbt run` and `dbt test`. |
| **Hour 7** | 60 min | **Hands-on:** Build the marts layer. Create `models/marts/fct_orders.sql` (join orders with payments, calculate order total, add payment status). Create `models/marts/dim_customers.sql` (first order date, most recent order, number of orders, lifetime value). Add tests and descriptions. Run `dbt run` and `dbt test`. |
| **Hour 8** | 60 min | **Hands-on:** Generate documentation. Run `dbt docs generate` and `dbt docs serve`. Explore the auto-generated lineage graph. Add descriptions to all models and columns in YAML. Explore the dbt project structure and understand how everything connects. Write a brief tutorial on setting up dbt from scratch. |

### Resources
- 📖 [dbt Official Tutorial — Jaffle Shop](https://docs.getdbt.com/tutorial/setting-up) ⭐
- 📖 *Analytics Engineering with dbt* — Rui Machado & Hélder Russa (Packt)
- 🔗 [dbt Documentation](https://docs.getdbt.com/)
- 🔗 [dbt Best Practices Guide](https://docs.getdbt.com/best-practices)
- 🎥 [dbt Fundamentals Course](https://courses.getdbt.com/courses/fundamentals) — Free on dbt Learn
- 🔗 [dbt-duckdb Adapter](https://github.com/duckdb/dbt-duckdb)
- 📝 [Jaffle Shop Sample Data](https://github.com/dbt-labs/jaffle_shop)

---

## Day 19 (Thu) — Advanced dbt

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** Incremental models deep dive — the `is_incremental()` macro. Strategies: `append` (simple insert), `delete+insert` (delete matching partition then insert), `merge` (upsert based on unique key), `insert_overwrite` (for partitioned tables). Configuring `unique_key`, `incremental_strategy`, `on_schema_change`. Full refresh with `--full-refresh` flag. |
| **Hour 2** | 60 min | **Theory:** Jinja templating and macros — Jinja basics in dbt: `{{ }}` for expressions, `{% %}` for logic, `{# #}` for comments. Built-in macros: `ref()`, `source()`, `config()`, `this`, `run_query()`. Custom macros: DRY SQL patterns. The `macros/` directory. Dispatch for cross-database compatibility. |
| **Hour 3** | 60 min | **Theory:** dbt packages — `packages.yml` and `dbt deps`. Essential packages: `dbt-utils` (surrogate_key, pivot, unpivot, date_spine, get_column_values), `dbt-expectations` (Great Expectations-style tests), `dbt-date`, `audit-helper` (comparing model versions), `codegen` (generate YAML, base models). |
| **Hour 4** | 60 min | **Theory:** dbt CI/CD and deployment — `dbt build` (run + test in DAG order). Slim CI: `dbt build --select state:modified+` (only build changed models and downstream). State comparison with `manifest.json`. GitHub Actions / GitLab CI workflows for dbt. dbt Cloud vs. dbt Core deployment. Environments: dev, staging, prod with target-based logic. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Convert the `fct_orders` model to incremental. Add `{{ config(materialized='incremental', unique_key='order_id', incremental_strategy='merge') }}`. Add the `{% if is_incremental() %}` filter. Test: initial run (full load), add new seed data, re-run (incremental). Verify only new rows were processed. |
| **Hour 6** | 60 min | **Hands-on:** Write custom macros. (1) `generate_schema_name` macro to customize schema naming. (2) `cents_to_dollars` macro for currency conversion. (3) `limit_data_in_dev` macro to limit rows in development. (4) A `union_tables` macro that unions multiple source tables dynamically. |
| **Hour 7** | 60 min | **Hands-on:** Install and use packages. Add `dbt-utils` and `dbt-expectations` to `packages.yml`. Run `dbt deps`. Use `dbt_utils.generate_surrogate_key()` in dimension models. Add `dbt_expectations.expect_column_values_to_be_between` tests. Use `dbt_utils.date_spine` to generate a date dimension. |
| **Hour 8** | 60 min | **Practice & Review:** Set up a CI pipeline (GitHub Actions or local script). Steps: (1) `dbt deps`, (2) `dbt build --select state:modified+` with state from production manifest, (3) Run `dbt source freshness`, (4) Generate and deploy docs. Test by modifying a model and running the CI pipeline. Document the full dbt development workflow. |

### Resources
- 📖 *Analytics Engineering with dbt* — Advanced chapters (Packt)
- 🔗 [dbt Incremental Models Docs](https://docs.getdbt.com/docs/build/incremental-models)
- 🔗 [dbt Jinja Docs](https://docs.getdbt.com/docs/build/jinja-macros)
- 🔗 [dbt-utils Package](https://hub.getdbt.com/dbt-labs/dbt_utils/latest/)
- 🔗 [dbt-expectations Package](https://hub.getdbt.com/calogica/dbt_expectations/latest/)
- 🎥 [Advanced dbt Course](https://courses.getdbt.com/courses/advanced-materializations) — Free on dbt Learn
- 📝 Practice: Build an incremental pipeline that handles late-arriving data (lookback window pattern)

---

## Day 20 (Fri) — Other Orchestration & Pipeline Tools

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** Prefect — modern orchestration with Pythonic API. Key concepts: flows, tasks, deployments, work pools, blocks (infrastructure/storage configuration). Advantages over Airflow: native Python (no DAG file parsing), dynamic workflows, hybrid execution model. Prefect Cloud vs. Prefect Server. |
| **Hour 2** | 60 min | **Theory:** Dagster — software-defined assets paradigm. Assets vs. tasks: defining what data should exist rather than how to compute it. Key concepts: assets, ops, jobs, resources, IO managers, partitions. Dagit UI for lineage and materialization history. Type system and data validation. Freshness policies and auto-materialization. |
| **Hour 3** | 60 min | **Theory:** Mage AI — notebook-style pipeline development. Blocks: data loaders, transformers, data exporters. Built-in templates and integrations. Real-time pipelines. When Mage fits: rapid prototyping, data science teams, smaller organizations. Comparison matrix: Airflow vs. Prefect vs. Dagster vs. Mage — learning curve, scalability, community, features. |
| **Hour 4** | 60 min | **Theory:** Data ingestion tools — Fivetran (managed EL connectors), Airbyte (open-source EL connectors), Singer (tap/target protocol), dlt (data load tool — Python library for EL). CDC tools: Debezium (Kafka-based CDC from databases). Comparison and decision criteria. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Install Prefect (`pip install prefect`). Rebuild the API extraction pipeline from Day 16 using Prefect. Use `@flow` and `@task` decorators. Add retries, caching, and logging. Run the flow locally and view results in the Prefect UI. |
| **Hour 6** | 60 min | **Hands-on:** Install Dagster (`pip install dagster dagit`). Define the same pipeline as software-defined assets. Create: `raw_api_data` asset (extract), `cleaned_data` asset (transform), `loaded_data` asset (load). Use `Definitions` to register. Launch Dagit and materialize assets. Explore the asset lineage graph. |
| **Hour 7** | 60 min | **Hands-on:** Compare the three implementations side by side. For the same pipeline (API → transform → load), document: (1) Lines of code, (2) Ease of testing, (3) Error handling approach, (4) UI/observability, (5) Deployment complexity. Write your recommendation for different team sizes and use cases. |
| **Hour 8** | 60 min | **Practice & Review:** Set up Airbyte locally (Docker). Configure a source connector (e.g., sample data generator or a public API). Configure a destination (local JSON/CSV or PostgreSQL). Run a sync. Explore the Airbyte UI. Review the full Week 4 material. Create a "pipeline tool selection guide." |

### Resources
- 📖 [Prefect Documentation](https://docs.prefect.io/)
- 📖 [Dagster Documentation](https://docs.dagster.io/)
- 📖 [Mage AI Documentation](https://docs.mage.ai/)
- 🔗 [Airbyte Quick Start](https://docs.airbyte.com/quickstart/)
- 🎥 [Prefect vs. Airflow](https://www.youtube.com/results?search_query=prefect+vs+airflow+comparison) — YouTube
- 🎥 [Dagster Tutorial](https://www.youtube.com/results?search_query=dagster+software+defined+assets+tutorial) — YouTube
- 🔗 [Debezium Documentation](https://debezium.io/documentation/)
- 📝 [dlt — Data Load Tool](https://dlthub.com/)

---

## Weekend — Review & Capstone Mini-Project

### Saturday (4–6 hours) — Build

**Project: End-to-End ELT Pipeline**

| Time Block | Activity |
|------------|----------|
| **Hours 1–2** | **Extraction & Loading:** Build an Airflow DAG that extracts data from 3 sources: (1) REST API (GitHub API — repos, commits), (2) CSV file drop (simulated), (3) PostgreSQL source database. Load all raw data into a DuckDB or PostgreSQL warehouse (bronze layer). Include error handling, retries, and SLA monitoring. |
| **Hours 3–4** | **Transformation with dbt:** Build a dbt project on top of the loaded data. Staging models: clean, cast, rename. Intermediate models: join GitHub repos with commits, aggregate metrics. Mart models: `fct_daily_commits`, `dim_repositories`, `dim_contributors`. Add incremental models, tests (unique, not_null, relationships, custom), and full documentation. |
| **Hours 5–6** | **Integration:** Connect Airflow and dbt. Use the `BashOperator` or `dbt Cloud` operator to trigger dbt runs from Airflow after extraction completes. Add a `dbt test` task that fails the DAG if data quality checks fail. Add a final notification task. Test the full pipeline end-to-end. |

### Sunday (3–4 hours) — Document & Review

| Time Block | Activity |
|------------|----------|
| **Hours 1–2** | Write a technical design document: pipeline architecture, data flow diagram, dbt lineage graph screenshot, error handling strategy, monitoring approach, deployment plan. |
| **Hours 3–4** | Week 4 retrospective. Self-assessment: Can you write an Airflow DAG from memory? Explain dbt incremental strategies? Compare orchestration tools? Prepare for Week 5: install PySpark, Docker (Kafka), review distributed systems basics. |

---

## Week 4 Checklist

- [ ] Can explain Airflow architecture (scheduler, executor, metadata DB)
- [ ] Can build Airflow DAGs with proper dependencies, error handling, and testing
- [ ] Understand TaskFlow API and dynamic task mapping
- [ ] Can set up a dbt project with staging/intermediate/mart layers
- [ ] Can implement incremental models with merge strategy
- [ ] Can write custom Jinja macros and use dbt packages
- [ ] Understand dbt CI/CD with slim builds
- [ ] Have compared Airflow, Prefect, and Dagster hands-on
- [ ] Completed the end-to-end ELT pipeline capstone
- [ ] Created pipeline tool selection guide

---

## Catch late rows at a watermark boundary

A poller checkpoints the largest update timestamp. A later commit with the same timestamp falls outside a strict greater-than query. Read a bounded overlap and deduplicate by stable source identity and revision.

```python
rows = [(8, "x"), (9, "y"), (10, "z")]
seen = {(9, "old")}
print([k for t, k in rows if t > 9])
print([k for t, k in rows if t >= 9 and (t, k) not in seen])
```

```text
['z']
['y', 'z']
```

## Scenario-Based Interview Questions — Week 4

### Q1. Your Airflow DAG has 50 tasks. One task in the middle fails every day, causing all downstream tasks to be skipped. The team spends 30 minutes each morning manually re-running. How do you make this more resilient?

**Answer:** Multiple layers of resilience:

1. **Add retries with exponential backoff:**

   ```python
   default_args = {
       'retries': 3,
       'retry_delay': timedelta(minutes=2),
       'retry_exponential_backoff': True,
       'max_retry_delay': timedelta(minutes=30),
   }
   ```
   Transient failures (network timeouts, API rate limits) resolve themselves with retries.

2. **Add alerting for persistent failures:**

   ```python
   def alert_on_failure(context):
       task_id = context['task_instance'].task_id
       dag_id = context['dag'].dag_id
       send_slack_alert(f"Task {task_id} in {dag_id} failed after all retries")

   default_args = {'on_failure_callback': alert_on_failure}
   ```

3. **Isolate the flaky task with a soft fail:**
   If the failing task produces optional/non-critical data, use `trigger_rule='all_done'` on downstream tasks so they run regardless:

   ```python
   flaky_task = PythonOperator(task_id='flaky', ...)
   downstream = PythonOperator(task_id='downstream', trigger_rule='all_done', ...)
   flaky_task >> downstream
   ```

4. **Add a circuit breaker pattern:**
   If the task fails due to a degraded external API, implement a check: if the API health endpoint returns unhealthy, skip the task with a warning instead of failing.

5. **Root cause analysis:** If the task fails daily, it's not a transient issue. Investigate: timeout? data quality? resource exhaustion? Fix the underlying problem rather than just retrying.

---

### Q2. You need to decide between Airflow, Prefect, and Dagster for a new data platform. Your team has 5 data engineers. What factors drive your decision?

**Answer:**

| Factor | Airflow | Prefect | Dagster |
|--------|---------|---------|---------|
| **Maturity** | Most mature, largest community (10+ years). Battle-tested at scale. | Newer, growing. Python-native, less boilerplate. | Newest, growing fast. Software engineering-first. |
| **DAG definition** | Python files + decorators. DAGs are code but feel config-heavy. | Pure Python, feels like writing normal functions with `@flow/@task`. | Python + assets-first approach. Defines data dependencies, not task dependencies. |
| **Testing** | Hard to unit test. Requires mocking Airflow context. | Easy — flows/tasks are regular Python functions. | Best testability — built-in `materialize_to_memory()` for unit tests. |
| **UI** | Functional but dated. Good for operations (logs, retries, Gantt chart). | Modern, clean UI. Good observability. | Excellent UI with data lineage, asset health, and run history. |
| **Asset-centric** | No — task-centric (define execution order). | Partially (results, artifacts). | Yes — first-class assets. "What data exists" vs. "what tasks ran." |
| **Deployment** | Complex (scheduler, webserver, worker, database, message broker). | Simpler (Prefect server or Prefect Cloud). | Moderate (dagit, daemon, code location). |

**My recommendation for 5 engineers:**
- **If building a traditional ETL platform:** Airflow (MWAA or Astronomer managed). Largest ecosystem, most tutorials, easiest to hire for.
- **If the team is Python-strong and wants modern DX:** Prefect. Less boilerplate, easier testing.
- **If building a data mesh / asset-centric platform:** Dagster. The asset model aligns with modern data architecture thinking.

---

### Q3. Your incremental dbt model processes new orders by filtering `WHERE updated_at > (SELECT MAX(updated_at) FROM {{ this }})`. An order was updated with an `updated_at` timestamp *before* the current max. How do you handle this?

**Answer:** This is the **late-arriving data** problem. Using `MAX(updated_at)` as the watermark misses any records with timestamps older than the current max.

**Why it happens:** Batch processing systems, time zone issues, retroactive corrections, or source systems that allow backdating timestamps.

**Solutions:**

1. **Lookback window:**

   ```sql
   -- dbt incremental model
   {% if is_incremental() %}
   WHERE updated_at > (SELECT MAX(updated_at) - INTERVAL '3 days' FROM {{ this }})
   {% endif %}
   ```
   Overlap the window by 3 days. Combined with `MERGE`/`unique_key`, duplicates are handled — existing rows are updated, new rows are inserted.

2. **Use an incremental_strategy that handles updates:**

   ```yaml
   # dbt model config
   {{ config(
     materialized='incremental',
     unique_key='order_id',
     incremental_strategy='merge',
     merge_update_columns=['amount', 'status', 'updated_at']
   ) }}
   ```
   The `merge` strategy uses `MERGE INTO` — if the `order_id` exists, update it; otherwise insert. This handles late-arriving updates correctly.

3. **CDC-based incremental instead of timestamp:**
   Instead of relying on `updated_at`, use a CDC stream (Debezium → Kafka → raw table). Every change is captured regardless of timestamp. The dbt model processes the CDC log:

   ```sql
   SELECT * FROM {{ source('cdc', 'orders_changes') }}
   WHERE _cdc_sequence > (SELECT MAX(_cdc_sequence) FROM {{ this }})
   ```

4. **Full refresh on a schedule:** If data volume allows, run a full refresh weekly to catch any missed late-arriving records. Use incremental daily for speed.

---

### Q4. Your Airflow pipeline loads data from 20 different API sources. Each API has different rate limits, authentication methods, and data formats. How do you architect this?

**Answer:**

**Architecture: Configuration-driven pipeline with shared patterns:**

1. **Source configuration table/YAML:**

   ```yaml
   sources:
     - name: stripe
       type: rest_api
       auth: bearer_token
       rate_limit: 100/sec
       base_url: https://api.stripe.com/v1
       endpoints:
         - path: /charges
           schedule: "0 * * * *"  # hourly
           incremental_key: created
     - name: salesforce
       type: rest_api
       auth: oauth2
       rate_limit: 10/sec
       base_url: https://instance.salesforce.com
       endpoints:
         - path: /services/data/v58.0/query
           schedule: "0 */4 * * *"  # every 4 hours
   ```

2. **Reusable task factory:**

   ```python
   def create_api_extract_task(source_config, endpoint_config):
       @task(
           retries=3,
           retry_delay=timedelta(seconds=30),
           pool=f"pool_{source_config['name']}",  # Airflow pool limits concurrency
       )
       def extract(source, endpoint):
           client = APIClient(
               base_url=source['base_url'],
               auth=get_auth(source['auth']),
               rate_limiter=RateLimiter(source['rate_limit'])
           )
           data = client.paginated_fetch(endpoint['path'])
           write_to_raw(source['name'], endpoint['path'], data)
       return extract(source_config, endpoint_config)
   ```

3. **Airflow pools for rate limiting:**

   ```python
   # Create a pool per API source to limit concurrent tasks
   # Stripe: pool size 5 (5 concurrent requests max)
   # Salesforce: pool size 2 (2 concurrent requests max)
   ```

4. **Secret management:**
   - Store API keys/tokens in Airflow Connections or a secrets backend (AWS Secrets Manager, HashiCorp Vault).
   - Never hardcode credentials in DAG files.

5. **Standard landing format:**
   All APIs land data as JSON files in a standardized structure: `s3://raw/{source}/{endpoint}/{date}/data.json`. Downstream transformation handles format differences.

---

### Q5. Your dbt project has 200 models. `dbt run` takes 2 hours. You need to deploy a fix to a single Gold-layer model that affects a dashboard. How do you deploy quickly without running everything?

**Answer:**

```bash
# Run only the specific model
dbt run --select gold.fct_daily_revenue

# If the fix also affects downstream models (dashboards depend on):
dbt run --select gold.fct_daily_revenue+  # + means downstream dependencies

# If upstream data also needs refreshing:
dbt run --select +gold.fct_daily_revenue+  # + on both sides = upstream + model + downstream
```

**For CI/CD integration (slim CI):**
```bash
# Only run models that changed vs. production
dbt run --select state:modified+ --defer --state ./prod-artifacts/
```
- `state:modified+` — only models modified in this PR + their downstream.
- `--defer` — for unmodified upstream models, reference the production versions instead of rebuilding.
- `--state` — path to production `manifest.json` for comparison.

**Emergency deployment process:**
1. Test the fix: `dbt run --select gold.fct_daily_revenue --target dev`
2. Validate: `dbt test --select gold.fct_daily_revenue`
3. Deploy to production: `dbt run --select gold.fct_daily_revenue --target prod`
4. Verify the dashboard shows correct data.
5. Open a PR for the fix to go through normal review process (post-deploy for emergencies).

---

### Q6. Your pipeline uses Airflow's `PythonOperator` to run a heavy Pandas transformation (processing 50GB of data in memory). The Airflow worker runs out of memory. How do you fix this?

**Answer:** The Airflow worker is NOT the place to run heavy data processing. Workers should orchestrate, not execute.

**Fixes (in order of preference):**

1. **Offload to a distributed engine (best):**

   ```python
   # Instead of PythonOperator with pandas:
   from airflow.providers.apache.spark.operators.spark_submit import SparkSubmitOperator

   process_data = SparkSubmitOperator(
       task_id='process_data',
       application='s3://scripts/transform.py',
       conn_id='spark_default',
       conf={'spark.executor.memory': '8g', 'spark.executor.instances': '10'},
   )
   ```
   Spark distributes the 50GB across cluster nodes. Each executor handles a manageable portion.

2. **Use dbt with a warehouse:**
   Push the transformation to Snowflake/BigQuery:

   ```python
   from airflow.operators.bash import BashOperator
   
   dbt_run = BashOperator(
       task_id='dbt_transform',
       bash_command='dbt run --select my_heavy_model',
   )
   ```
   The warehouse handles the heavy computation, not the worker.

3. **Use KubernetesPodOperator (if processing must be Python):**

   ```python
   from airflow.providers.cncf.kubernetes.operators.kubernetes_pod import KubernetesPodOperator

   transform = KubernetesPodOperator(
       task_id='transform',
       image='my-transform:latest',
       cmds=['python', 'transform.py'],
       resources={'request_memory': '64Gi', 'request_cpu': '8'},
       is_delete_worker_pod=True,
   )
   ```
   Runs in a dedicated pod with 64GB memory, isolated from the worker.

4. **Chunk processing (if must stay on worker):**

   ```python
   import pandas as pd
   for chunk in pd.read_csv('s3://data/large.csv', chunksize=1_000_000):
       process_and_write(chunk)
   ```
   Never load the full 50GB into memory at once.

**Key principle:** Airflow is an **orchestrator**, not a computation engine. It should tell other systems what to run, not run the computation itself.

---

### Q7. You need to implement exactly-once delivery in your data pipeline. Source: PostgreSQL → Airflow → Snowflake. How do you ensure no duplicates and no data loss?

**Answer:** True exactly-once is hard. The practical approach is **at-least-once delivery + idempotent writes:**

1. **At-least-once extraction:**

   ```python
   # Use a watermark with overlap (lookback window)
   last_loaded = get_watermark('orders')  # e.g., '2024-03-15 10:00:00'
   query = f"""
       SELECT * FROM orders 
       WHERE updated_at >= '{last_loaded}' - INTERVAL '1 hour'  -- 1 hour overlap
       ORDER BY updated_at
   """
   data = extract_from_postgres(query)
   ```
   The 1-hour overlap ensures late-arriving data is captured. This means some rows are extracted twice (at-least-once).

2. **Idempotent loading (deduplication on write):**

   ```sql
   -- Snowflake MERGE (upsert) based on primary key
   MERGE INTO target_orders t
   USING staging_orders s ON t.order_id = s.order_id
   WHEN MATCHED AND s.updated_at > t.updated_at THEN
       UPDATE SET t.amount = s.amount, t.status = s.status, t.updated_at = s.updated_at
   WHEN NOT MATCHED THEN
       INSERT (order_id, amount, status, updated_at) VALUES (s.order_id, s.amount, s.status, s.updated_at);
   ```
   Duplicates from the overlap window are handled: matching order_ids update in place, not duplicated.

3. **Atomic watermark update:**

   ```python
   # Only update the watermark AFTER successful load
   load_to_snowflake(data)
   update_watermark('orders', max_updated_at)
   ```
   If the load fails, the watermark isn't updated → next run re-extracts the same data → idempotent load handles it.

4. **Pipeline-level idempotency:**

   ```python
   # Airflow task with idempotent file naming
   output_file = f"s3://staging/orders/{execution_date}/{task_id}.parquet"
   if not file_exists(output_file):
       extract_and_write(output_file)
   # Retries/re-runs don't produce duplicates
   ```

---

### Q8. Your dbt project has a complex dependency graph. A Silver-layer model has a bug that produces incorrect data. 15 Gold models depend on it. How do you identify and fix the impact?

**Answer:**

**Step 1 — Identify all affected models:**
```bash
# Show everything downstream of the broken model
dbt ls --select silver.stg_orders+ --output list
```
This lists all models that directly or transitively depend on `stg_orders`. If 15 Gold models are downstream, they all show up.

**Step 2 — Assess the damage:**
```bash
# Run tests on the broken model to understand the bug
dbt test --select silver.stg_orders
```
Also query the model directly to understand the incorrect output.

**Step 3 — Fix and rebuild:**
```bash
# Fix the bug in the Silver model
# Then rebuild the Silver model + all 15 downstream Gold models
dbt run --select silver.stg_orders+
# Run tests on everything
dbt test --select silver.stg_orders+
```

**Step 4 — Validate Gold layer:**
Compare Gold model outputs before and after the fix using dbt audit helpers or manual queries:
```sql
-- Compare row counts, totals, etc.
SELECT 'before' AS version, COUNT(*), SUM(revenue) FROM gold.fct_revenue_backup
UNION ALL
SELECT 'after', COUNT(*), SUM(revenue) FROM gold.fct_revenue;
```

**Prevention:**
1. **Data tests on Silver models:** Add dbt tests that catch the bug early:

   ```yaml
   models:
     - name: stg_orders
       columns:
         - name: amount
           tests:
             - not_null
             - dbt_utils.accepted_range: {min_value: 0, max_value: 1000000}
   ```
2. **CI pipeline:** `dbt run + dbt test` on every PR. Catch bugs before they reach production.
3. **Exposure tracking:** Tag Gold models with `exposure` definitions (which dashboards use them) to know the business impact.

---

### Q9. Your pipeline needs to handle schema changes from a source system. Last week, the source added a new column and renamed an existing one, breaking your pipeline. How do you make this resilient?

**Answer:**

**Short-term fix — handle the current breakage:**
```python
# Detect and handle schema differences
def resilient_load(df, expected_columns):
    # Handle renamed columns
    column_mappings = {'old_name': 'new_name'}
    df = df.rename(columns={k: v for k, v in column_mappings.items() if k in df.columns})
    
    # Handle new columns (add with defaults if missing)
    for col in expected_columns:
        if col not in df.columns:
            df[col] = None
    
    # Drop unexpected columns
    df = df[expected_columns]
    return df
```

**Long-term — schema evolution strategy:**

1. **Schema detection at ingestion:**

   ```python
   def extract_with_schema_check(source):
       current_schema = get_source_schema(source)
       expected_schema = load_expected_schema(source)
       
       diff = compare_schemas(current_schema, expected_schema)
       if diff.has_breaking_changes:  # renames, type changes, dropped columns
           alert_team(f"Breaking schema change detected: {diff}")
           raise SchemaBreakingChange(diff)
       elif diff.has_additions:  # new columns
           log.info(f"New columns detected: {diff.new_columns}")
           update_expected_schema(source, current_schema)
       
       extract_data(source)
   ```

2. **Bronze layer absorbs all changes:**
   - Store raw data as-is (JSON or schema-flexible format). Never enforce schema at Bronze.
   - The Silver layer handles schema mapping/transformation.

3. **Data contracts with the source team:**
   - Define a formal contract: "These columns will exist, with these types. Breaking changes require 2-week notice."
   - Validate contracts in CI: source provides a JSON Schema or Avro schema; your pipeline validates against it.

4. **Schema Registry (for streaming):**
   - Use Confluent Schema Registry with Avro. Schema evolution rules (BACKWARD, FORWARD, FULL) prevent incompatible changes.

5. **dbt source freshness + schema tests:**

   ```yaml
   sources:
     - name: crm
       tables:
         - name: contacts
           columns:
             - name: email
               tests: [not_null, unique]
           loaded_at_field: updated_at
           freshness:
             warn_after: {count: 12, period: hour}
   ```

---

### Q10. You're building a pipeline that loads data from 5 different source systems into a unified customer table. Customer "John Smith" might exist in all 5 systems with different IDs, slightly different names, and different addresses. How do you handle this?

**Answer:** This is the **entity resolution / master data management** problem:

**Approach — Staged matching pipeline:**

1. **Stage 1 — Standardize:**

   ```sql
   -- Normalize names, addresses, emails across all sources
   SELECT 
     source_system,
     source_id,
     UPPER(TRIM(REGEXP_REPLACE(first_name, '[^A-Za-z]', ''))) AS clean_first_name,
     UPPER(TRIM(REGEXP_REPLACE(last_name, '[^A-Za-z]', ''))) AS clean_last_name,
     LOWER(TRIM(email)) AS clean_email,
     REGEXP_REPLACE(phone, '[^0-9]', '') AS clean_phone
   FROM raw_customers;
   ```

2. **Stage 2 — Deterministic matching (exact matches):**

   ```sql
   -- Match on email (highest confidence)
   SELECT a.source_id, b.source_id, 'email_match' AS match_type
   FROM customers_clean a JOIN customers_clean b 
   ON a.clean_email = b.clean_email AND a.source_system < b.source_system;
   
   -- Match on phone
   SELECT ... ON a.clean_phone = b.clean_phone AND a.source_system < b.source_system;
   ```

3. **Stage 3 — Probabilistic matching (fuzzy):**

   ```python
   from recordlinkage import Index, Compare
   
   indexer = Index()
   indexer.block('clean_last_name')  # Only compare records with same last name
   candidate_pairs = indexer.index(customers)
   
   compare = Compare()
   compare.string('clean_first_name', 'clean_first_name', method='jarowinkler', threshold=0.85)
   compare.string('address', 'address', method='levenshtein', threshold=0.8)
   scores = compare.compute(candidate_pairs, customers)
   matches = scores[scores.sum(axis=1) > 1.5]  # Threshold for match
   ```

4. **Stage 4 — Create a golden record:**

   ```sql
   -- Assign a master customer ID to each match group
   -- Survivorship rules: pick the best attribute from each source
   SELECT 
     master_customer_id,
     COALESCE(crm.email, erp.email, web.email) AS email,  -- CRM email is most reliable
     COALESCE(erp.address, crm.address) AS address,  -- ERP address is most current
     MAX(last_purchase_date) AS last_purchase_date  -- Most recent across all systems
   FROM matched_customers
   GROUP BY master_customer_id;
   ```

**Tools:** Zingg (open-source ML-based entity resolution), Splink (probabilistic linking), or cloud services like AWS Entity Resolution.

---

### Q11. Your Airflow DAG runs a dbt model, then sends the results to an API, then updates a dashboard. The dbt step takes 5-45 minutes depending on data volume. How do you handle this variability?

**Answer:**

1. **Use Airflow sensors/deferrable operators instead of fixed timeouts:**

   ```python
   from airflow.providers.dbt.cloud.operators.dbt import DbtCloudRunJobOperator

   dbt_run = DbtCloudRunJobOperator(
       task_id='dbt_run',
       job_id=12345,
       wait_for_completion=True,
       timeout=3600,  # 1 hour max
       check_interval=30,  # Poll every 30 seconds
       deferrable=True,  # Free up worker slot while waiting
   )
   ```
   `deferrable=True` releases the Airflow worker while the dbt job runs — the task is "deferred" to the triggerer process and resumes when complete.

2. **For self-hosted dbt (not dbt Cloud):**

   ```python
   from airflow.operators.bash import BashOperator

   dbt_run = BashOperator(
       task_id='dbt_run',
       bash_command='dbt run --select my_model',
       execution_timeout=timedelta(hours=1),
       pool='dbt_pool',  # Limit concurrent dbt runs
   )
   ```

3. **SLA alerting:**

   ```python
   dag = DAG(
       'daily_pipeline',
       sla_miss_callback=alert_on_sla_miss,
   )
   
   dbt_run = BashOperator(
       task_id='dbt_run',
       sla=timedelta(minutes=60),  # Alert if takes > 60 min
       ...
   )
   ```

4. **Dynamic resource allocation:** If dbt variability is due to data volume, dynamically select the warehouse size:

   ```python
   @task
   def set_warehouse_size():
       row_count = get_row_count('staging_table')
       if row_count > 10_000_000:
           return 'XLARGE'
       return 'SMALL'
   
   @task
   def run_dbt(warehouse_size):
       run_query(f"ALTER WAREHOUSE dbt_wh SET SIZE = '{warehouse_size}'")
       subprocess.run(['dbt', 'run', '--select', 'my_model'])
   ```

---

### Q12. You inherit a pipeline where all data flows through a single massive Airflow DAG with 200 tasks and a spaghetti dependency graph. How do you refactor it?

**Answer:**

**Step 1 — Map the current state:**
- Export the DAG graph and identify logical groups (ingestion tasks, transformation tasks, export tasks).
- Identify independent sub-flows that don't share dependencies.

**Step 2 — Break into domain-based DAGs:**
```python
# Before: one mega DAG
# After: separate DAGs by domain

# DAG 1: Ingestion
dag_ingest = DAG('ingest_sources', schedule='0 1 * * *')
# Tasks: extract_crm, extract_erp, extract_web, ...

# DAG 2: Transformation (dbt)
dag_transform = DAG('transform_silver_gold', schedule='0 3 * * *')
# Tasks: dbt_run_silver, dbt_run_gold, dbt_test

# DAG 3: Export/Serving
dag_export = DAG('export_to_downstream', schedule='0 5 * * *')
# Tasks: export_to_api, refresh_dashboard, send_reports
```

**Step 3 — Use cross-DAG dependencies:**
```python
# Option A: Datasets (Airflow 2.4+)
orders_dataset = Dataset("s3://warehouse/silver/orders")

# Ingestion DAG produces the dataset
@dag(schedule='@daily')
def ingest():
    @task(outlets=[orders_dataset])
    def load_orders():
        ...

# Transform DAG is triggered when the dataset is updated
@dag(schedule=[orders_dataset])
def transform():
    ...
```

```python
# Option B: TriggerDagRunOperator
trigger_transform = TriggerDagRunOperator(
    task_id='trigger_transform',
    trigger_dag_id='transform_silver_gold',
    wait_for_completion=True,
)
```

**Step 4 — Migrate incrementally:**
- Don't refactor all 200 tasks at once. Extract one domain at a time.
- Run the old and new DAGs in parallel for 1 week, comparing outputs.
- Decommission the old section once validated.

---

### Q13. Your pipeline processes financial data and must produce results that match to the penny. A rounding discrepancy of $0.01 was found between the source system and your warehouse. How do you diagnose and fix this?

**Answer:**

**Common causes of penny discrepancies:**

1. **Floating-point arithmetic:**

   ```python
   # Python float
   0.1 + 0.2  # = 0.30000000000000004 (NOT 0.3!)
   
   # Fix: use Decimal
   from decimal import Decimal
   Decimal('0.1') + Decimal('0.2')  # = Decimal('0.3')
   ```

2. **Column type mismatch:**

   ```sql
   -- Source: DECIMAL(12,2) — exact
   -- Warehouse: FLOAT — approximate
   -- Fix: ensure warehouse uses DECIMAL/NUMERIC, not FLOAT/DOUBLE
   CREATE TABLE orders (amount DECIMAL(12,2));  -- NOT FLOAT
   ```

3. **Rounding at different stages:**

   ```sql
   -- Rounding THEN summing vs. summing THEN rounding gives different results
   SELECT SUM(ROUND(unit_price * quantity, 2)) FROM line_items;  -- Source does this
   SELECT ROUND(SUM(unit_price * quantity), 2) FROM line_items;  -- Your pipeline does this
   -- These can differ by pennies! Match the source's approach.
   ```

4. **Currency conversion precision:**

   ```sql
   -- Bad: rate stored as FLOAT
   amount * exchange_rate  -- accumulated floating-point error
   -- Fix: store rates as DECIMAL(18,10)
   ```

5. **Intermediate rounding in dbt:**

   ```sql
   -- dbt model with implicit rounding
   SELECT CAST(amount * tax_rate AS DECIMAL(10,2)) AS tax_amount  -- rounds here
   -- Then another model sums the rounded values
   -- Fix: keep full precision through intermediate models, round only at the final output
   ```

**Diagnosis approach:**
1. Start with one specific record that's off by $0.01.
2. Trace it through every pipeline stage (Bronze → Silver → Gold).
3. At each stage, compare the value to the source. The stage where it diverges reveals the bug.
4. Check data types at each stage: `SELECT typeof(amount) FROM silver.orders LIMIT 1;`

---

### Q14. You need to backfill 2 years of historical data through your Airflow pipeline that normally processes one day at a time. How do you approach this?

**Answer:**

**Airflow has built-in backfill support:**

```bash
# Backfill a specific date range
airflow dags backfill \
  --start-date 2022-01-01 \
  --end-date 2024-01-01 \
  --dag-id daily_pipeline \
  --reset-dagruns
```

**But naive backfill has problems at scale:**

1. **Resource exhaustion:** 730 DAG runs executing simultaneously overwhelms the scheduler and warehouse.

2. **Rate limiting / API quotas:** Source systems may throttle historical data requests.

**Better approach — controlled backfill:**

1. **Limit parallelism:**

   ```python
   dag = DAG(
       'daily_pipeline',
       max_active_runs=5,  # Only 5 concurrent backfill runs
       catchup=True,  # Enable backfill mode
   )
   ```

2. **Batch the backfill:**

   ```bash
   # Backfill one month at a time
   for month in $(seq -w 01 24); do
     start_date="2022-${month}-01"
     end_date=$(date -d "$start_date + 1 month" +%Y-%m-%d)
     airflow dags backfill --start-date $start_date --end-date $end_date --dag-id daily_pipeline
     echo "Completed month $month, sleeping 10 minutes"
     sleep 600
   done
   ```

3. **Separate backfill DAG (recommended for large backfills):**

   ```python
   @dag(schedule=None)  # Manual trigger only
   def backfill_pipeline():
       @task
       def bulk_extract(start_date, end_date):
           # Use bulk export API instead of daily API
           # Process in monthly chunks, not daily
           for month in date_range(start_date, end_date, freq='MS'):
               data = source.bulk_export(month, month + relativedelta(months=1))
               write_to_staging(data, month)
   ```
   A dedicated backfill DAG can use bulk extraction (more efficient than 730 individual daily extracts).

4. **Validate after backfill:** Compare row counts and aggregates between source and warehouse for each month.

---

### Q15. Your pipeline uses Airflow XComs to pass a 500MB DataFrame between tasks. This is causing performance issues. Why, and how do you fix it?

**Answer:** **XComs are stored in the Airflow metadata database** (PostgreSQL/MySQL). Pushing 500MB into the metadata DB causes:
- Database bloat and slow queries on the Airflow UI.
- Serialization/deserialization overhead.
- Metadata DB is not designed for large data — it's for small messages (IDs, file paths, status flags).

**Fix — use external storage for data transfer between tasks:**

1. **Pass file references via XCom (not data):**

   ```python
   @task
   def extract():
       df = extract_data()
       path = f"s3://staging/orders/{execution_date}.parquet"
       df.to_parquet(path)
       return path  # XCom stores only the path string (50 bytes, not 500MB)

   @task
   def transform(file_path):
       df = pd.read_parquet(file_path)
       transformed = process(df)
       output_path = f"s3://staging/orders_transformed/{execution_date}.parquet"
       transformed.to_parquet(output_path)
       return output_path
   ```

2. **Use a custom XCom backend (for larger but not huge data):**

   ```python
   # airflow.cfg
   [core]
   xcom_backend = airflow.providers.amazon.aws.xcom.s3.S3XComBackend
   ```
   XCom data is automatically stored in S3 instead of the metadata DB. Transparent to task code.

3. **Use intermediate tables (for SQL workflows):**

   ```python
   @task
   def extract():
       # Write to staging table, not XCom
       run_query("CREATE TABLE staging.orders_daily AS SELECT * FROM source.orders WHERE ...")
   
   @task
   def transform():
       # Read from staging table
       run_query("CREATE TABLE silver.orders AS SELECT ... FROM staging.orders_daily")
   ```

**Key principle:** XCom is for **metadata** (file paths, record counts, status strings). Never for data payloads.

---

### Q16. You need to implement a slowly changing dimension (SCD Type 2) for a customer table using dbt. Walk through your implementation.

**Answer:**

**Using dbt's built-in snapshot feature:**

```sql
-- dbt snapshot file: snapshots/scd_customers.sql
{% snapshot scd_customers %}
{{
    config(
        target_database='analytics',
        target_schema='snapshots',
        unique_key='customer_id',
        strategy='timestamp',
        updated_at='updated_at',
        invalidate_hard_deletes=True,
    )
}}

SELECT
    customer_id,
    name,
    email,
    address,
    tier,
    updated_at
FROM {{ source('crm', 'customers') }}

{% endsnapshot %}
```

**What dbt generates:**
```
| customer_id | name | address | tier | dbt_valid_from | dbt_valid_to | dbt_scd_id |
|---|---|---|---|---|---|---|
| C001 | John Smith | 123 Main St | Gold | 2023-01-01 | 2024-03-15 | abc123 |
| C001 | John Smith | 456 Oak Ave | Platinum | 2024-03-15 | NULL | def456 |
```

When the customer's address or tier changes, dbt:
1. Sets `dbt_valid_to` on the old record to the change timestamp.
2. Inserts a new record with `dbt_valid_from = change_timestamp` and `dbt_valid_to = NULL`.
3. The current record always has `dbt_valid_to IS NULL`.

**Running snapshots:**
```bash
dbt snapshot  # Run separately from dbt run (snapshots have their own command)
```

**Using the snapshot in downstream models:**
```sql
-- Current customer view
SELECT * FROM {{ ref('scd_customers') }} WHERE dbt_valid_to IS NULL;

-- Point-in-time query (what was the customer's tier on a specific date?)
SELECT * FROM {{ ref('scd_customers') }}
WHERE customer_id = 'C001'
  AND dbt_valid_from <= '2024-01-15'
  AND (dbt_valid_to > '2024-01-15' OR dbt_valid_to IS NULL);
```

---

### Q17. Your Airflow scheduler suddenly stops scheduling new DAG runs. Tasks that should have started 30 minutes ago haven't been picked up. What do you diagnose?

**Answer:**

**Immediate checks:**

1. **Is the scheduler running?**

   ```bash
   # Check scheduler process
   ps aux | grep "airflow scheduler"
   # Check scheduler logs
   tail -100 /logs/scheduler/latest/scheduler.log
   ```

2. **Is the scheduler healthy?** Check the health endpoint:

   ```bash
   curl http://airflow:8080/health
   # Returns: {"metadatabase": {"status": "healthy"}, "scheduler": {"status": "healthy", "latest_scheduler_heartbeat": "..."}}
   ```
   If `latest_scheduler_heartbeat` is old (> 5 minutes), the scheduler is stuck.

3. **Metadata database health:**

   ```sql
   -- Check for long-running transactions blocking the scheduler
   SELECT pid, state, query, now() - query_start AS duration FROM pg_stat_activity WHERE datname = 'airflow' ORDER BY duration DESC;
   -- Check database size (XCom bloat?)
   SELECT pg_size_pretty(pg_database_size('airflow'));
   ```

4. **DAG parsing errors:**

   ```bash
   # Check for syntax errors in DAG files
   airflow dags list-import-errors
   ```
   A single Python syntax error in any DAG file can block the DAG processor.

5. **Pool/slot exhaustion:**

   ```sql
   -- All pool slots occupied?
   SELECT pool, slots, running_slots, queued_slots FROM pool;
   ```

6. **Too many DAGs:** If you have 500+ DAGs, the scheduler may be spending all its time parsing DAG files and never getting to scheduling. Check `scheduler_heartbeat_sec` and `min_file_process_interval`.

**Common fixes:**
- Restart the scheduler: `airflow scheduler restart`
- Clear the DAG processor manager cache: delete `__pycache__` in the DAGs folder.
- Increase scheduler resources (CPU/memory) if parsing is the bottleneck.
- Reduce `dag_dir_list_interval` and `min_file_process_interval` for faster pickup.
- Enable `.airflowignore` to skip non-DAG files in the DAGs directory.

---

### Q18. You need to implement a data quality framework for your pipelines. What checks do you implement and where in the pipeline?

**Answer:**

**Quality checks by pipeline stage:**

1. **At ingestion (Bronze → Silver boundary):**

   ```python
   # Schema validation
   def validate_schema(df, expected_schema):
       missing = set(expected_schema) - set(df.columns)
       extra = set(df.columns) - set(expected_schema)
       if missing:
           raise SchemaError(f"Missing columns: {missing}")
       if extra:
           log.warning(f"Unexpected columns: {extra}")  # Warn, don't fail

   # Freshness check
   max_timestamp = df['updated_at'].max()
   if max_timestamp < datetime.now() - timedelta(hours=24):
       alert("Source data is stale — last update was > 24 hours ago")

   # Volume check
   row_count = len(df)
   yesterday_count = get_yesterday_count(table)
   if row_count < yesterday_count * 0.5:
       raise VolumeAnomaly(f"Row count dropped 50%: {row_count} vs {yesterday_count}")
   ```

2. **In transformation (Silver layer) — dbt tests:**

   ```yaml
   models:
     - name: stg_orders
       columns:
         - name: order_id
           tests: [unique, not_null]
         - name: amount
           tests:
             - not_null
             - dbt_utils.accepted_range: {min_value: 0}
         - name: customer_id
           tests:
             - relationships:
                 to: ref('stg_customers')
                 field: customer_id
   ```

3. **Custom dbt tests (business rules):**

   ```sql
   -- tests/assert_revenue_positive.sql
   SELECT date, SUM(revenue) AS total_revenue
   FROM {{ ref('fct_daily_revenue') }}
   GROUP BY date
   HAVING SUM(revenue) < 0  -- Revenue should never be negative
   ```

4. **At the Gold layer (before serving to BI):**

   ```python
   # Cross-system reconciliation
   warehouse_total = query("SELECT SUM(amount) FROM gold.fct_orders WHERE date = '2024-03-15'")
   source_total = query_source("SELECT SUM(amount) FROM orders WHERE date = '2024-03-15'")
   
   diff_pct = abs(warehouse_total - source_total) / source_total * 100
   if diff_pct > 0.1:  # More than 0.1% difference
       alert(f"Reconciliation failure: warehouse={warehouse_total}, source={source_total}")
   ```

5. **Use Great Expectations or Soda for comprehensive checks:**

   ```yaml
   # Soda check
   checks for orders:
     - row_count > 0
     - missing_count(amount) = 0
     - duplicate_count(order_id) = 0
     - avg(amount) between 50 and 500
     - freshness(created_at) < 1d
   ```

---

### Q19. Your team runs `dbt run` in production, and a model fails halfway through. Some models have been updated, others haven't. The Gold layer now has inconsistent data. How do you recover?

**Answer:**

**Immediate recovery:**

1. **Identify what ran and what didn't:**

   ```bash
   # Check the run results
   cat target/run_results.json | jq '.results[] | {model: .unique_id, status: .status}'
   ```
   Models with status `success` were updated; `error` or `skipped` were not.

2. **Fix the failing model**, then re-run only the failed model and its downstream dependencies:

   ```bash
   dbt run --select result:error+ --state ./target
   ```
   This picks up where the run left off — only re-runs failed models and their unapplied downstream dependencies.

3. **If data consistency is critical (financial reporting):**

   ```bash
   # Full re-run of all Gold models to ensure consistency
   dbt run --select tag:gold
   ```

**Prevention strategies:**

1. **Use transactions (Snowflake):**
   dbt models materialized as `table` in Snowflake use `CREATE TABLE AS` which is atomic — a model either fully succeeds or the old version remains. This means partial updates aren't as bad as they sound — each model is individually consistent.

2. **Blue-green deployment pattern:**

   ```yaml
   # dbt_project.yml
   models:
     +schema: "{{ 'staging' if target.name == 'ci' else 'production' }}"
   ```
   - Run dbt against a staging schema.
   - If all models succeed and tests pass, swap staging with production:

     ```sql
     ALTER SCHEMA production RENAME TO production_backup;
     ALTER SCHEMA staging RENAME TO production;
     ```

3. **dbt run with `--fail-fast`:**

   ```bash
   dbt run --fail-fast  # Stop immediately on first failure
   ```
   Reduces the inconsistency window — fewer downstream models run with stale upstream data.

---

### Q20. You need to migrate a legacy stored procedure-based ETL pipeline to dbt. The procedures have complex logic: loops, cursors, temporary tables, and conditional branching. How do you approach this?

**Answer:**

**Step 1 — Document the current state:**
- Map each stored procedure: inputs, outputs, business logic, dependencies.
- Identify the data lineage: which procedure feeds which downstream process.
- Categorize logic: what's SQL-translatable vs. what needs procedural handling.

**Step 2 — Translate patterns:**

| Stored Procedure Pattern | dbt Equivalent |
|--------------------------|----------------|
| Temp table + INSERT + SELECT | CTE or subquery in a dbt model |
| Cursor looping over rows | Set-based SQL (rewrite the logic) |
| IF/ELSE conditional logic | `CASE WHEN` or Jinja `{% if %}` |
| Dynamic SQL | Jinja macros with `{% set %}` |
| MERGE/UPSERT | dbt incremental model with `merge` strategy |
| Loop: process each partition | dbt model per partition or Jinja loop generating SQL |
| Error handling (TRY/CATCH) | dbt tests (validate after, not during) |

**Step 3 — Example translation:**
```sql
-- Stored procedure (pseudo-code):
-- FOR each customer_tier IN ('Gold', 'Silver', 'Bronze'):
--   INSERT INTO summary SELECT ... WHERE tier = customer_tier
--   IF count > 1000 THEN UPDATE pricing ...

-- dbt model equivalent:
WITH tier_summaries AS (
    SELECT
        tier,
        COUNT(*) AS customer_count,
        SUM(revenue) AS total_revenue
    FROM {{ ref('stg_customers') }}
    GROUP BY tier
)
SELECT
    tier,
    customer_count,
    total_revenue,
    CASE 
        WHEN customer_count > 1000 THEN 'volume_pricing'
        ELSE 'standard_pricing'
    END AS pricing_model
FROM tier_summaries
```

**Step 4 — Incremental migration:**
1. Don't rewrite everything at once. Start with the simplest procedures.
2. Run old and new in parallel. Compare outputs daily.
3. Once validated, redirect consumers to the dbt model, decommission the stored procedure.
4. Repeat for the next procedure.

---

### Q21. Your Airflow cluster has 10 workers, but tasks are queuing for hours. The workers show low CPU usage. What's the bottleneck?

**Answer:** If workers have low CPU but tasks are queuing, the bottleneck is **not compute** — it's likely one of:

1. **Worker slots fully occupied by long-running tasks:**

   ```python
   # Check: Each worker has a fixed number of task slots (default: 16 for CeleryExecutor)
   # 10 workers × 16 slots = 160 concurrent tasks
   # If 160 long-running tasks are occupying all slots, new tasks queue
   ```
   **Fix:** Increase `worker_concurrency` if workers have spare CPU/memory. Or use `KubernetesExecutor` which scales dynamically.

2. **Pool limits:**

   ```sql
   -- Check if a pool is the bottleneck
   SELECT pool, slots, running_slots, queued_slots FROM pool;
   -- If running_slots = slots and queued_slots > 0, the pool is full
   ```
   **Fix:** Increase pool slot count or create separate pools for different workload types.

3. **Priority weights:** Low-priority tasks may be starved if high-priority tasks continuously fill slots:

   ```python
   task = PythonOperator(task_id='important', priority_weight=10, ...)
   ```

4. **DAG concurrency limits:**

   ```python
   dag = DAG('my_dag', max_active_tasks=5)  # Only 5 tasks from this DAG can run at once
   ```
   If `max_active_tasks` is low, tasks queue within the DAG even when workers are free.

5. **Celery broker congestion:** If using CeleryExecutor with Redis/RabbitMQ, the broker may be a bottleneck. Check broker health and queue length.

**Diagnosis:**
```bash
# Check celery worker status
airflow celery worker status
# Check queued tasks
airflow tasks list --state queued
# Check pool usage
airflow pools list
```

---

### Q22. You need to build a pipeline that processes data from Kafka (streaming) and also loads historical data from S3 (batch). Both should produce the same output table. How do you unify streaming and batch?

**Answer:** This is the **Lambda/Kappa architecture** decision:

**Option 1 — Kappa Architecture (streaming-only, recommended):**
Replay Kafka from the beginning for historical data:
```python
# Spark Structured Streaming reads from Kafka
df_stream = spark.readStream \
    .format("kafka") \
    .option("kafka.bootstrap.servers", "broker:9092") \
    .option("subscribe", "orders") \
    .option("startingOffsets", "earliest")  # Replay from beginning for historical
    .load()

# Write to Delta Lake (handles both historical backfill and ongoing streaming)
df_stream.writeStream \
    .format("delta") \
    .outputMode("append") \
    .option("checkpointLocation", "s3://checkpoints/orders") \
    .trigger(processingTime="1 minute") \
    .toTable("silver.orders")
```
**Pros:** Single codebase, no batch/stream discrepancy. **Cons:** Kafka retention must cover historical period (can be expensive).

**Option 2 — Unified batch + stream with shared logic:**
```python
# Shared transformation logic
def transform_orders(df):
    return df.select(
        col("order_id"),
        col("amount").cast("decimal(12,2)"),
        to_timestamp("event_time").alias("order_time")
    ).filter(col("amount") > 0)

# Batch path (historical S3 data)
df_batch = spark.read.parquet("s3://historical/orders/")
transform_orders(df_batch).write.format("delta").mode("append").saveAsTable("silver.orders")

# Stream path (ongoing Kafka data)
df_stream = spark.readStream.format("kafka").load()
transform_orders(df_stream).writeStream.format("delta").toTable("silver.orders")
```

**Key principles:**
- The transformation logic is **identical** for batch and stream — write it once, apply to both.
- Output to the same Delta/Iceberg table — downstream consumers don't know or care whether data came from batch or stream.
- Use idempotent writes (MERGE on primary key) to handle overlaps between batch backfill and streaming.

---

### Q23. Your pipeline needs to call an external API to enrich customer data (e.g., add company information from Clearbit). The API has a rate limit of 50 requests/second and you have 1M customers to enrich. How do you design this?

**Answer:**

**Calculation:** 1M customers ÷ 50 req/sec = 20,000 seconds ≈ 5.5 hours at max rate.

**Design:**

1. **Batch processing with rate limiting:**

   ```python
   import asyncio
   import aiohttp
   from asyncio import Semaphore

   RATE_LIMIT = 45  # Stay under 50/sec limit with buffer
   semaphore = Semaphore(RATE_LIMIT)

   async def enrich_customer(session, customer):
       async with semaphore:
           async with session.get(f"https://api.clearbit.com/v2/companies/find?domain={customer['domain']}") as resp:
               return await resp.json()
           await asyncio.sleep(1 / RATE_LIMIT)  # Rate control

   async def enrich_batch(customers):
       async with aiohttp.ClientSession() as session:
           tasks = [enrich_customer(session, c) for c in customers]
           return await asyncio.gather(*tasks)
   ```

2. **Incremental enrichment (don't re-enrich unchanged customers):**

   ```sql
   -- Only enrich new/changed customers
   SELECT customer_id, domain FROM customers
   WHERE customer_id NOT IN (SELECT customer_id FROM enriched_customers)
      OR updated_at > (SELECT MAX(enriched_at) FROM enriched_customers WHERE enriched_customers.customer_id = customers.customer_id);
   ```
   First run: 1M customers (5.5 hours). Subsequent runs: only new/changed customers (minutes).

3. **Cache API responses:**

   ```python
   # Cache by domain (multiple customers at same company)
   cache_key = f"clearbit:{domain}"
   cached = redis.get(cache_key)
   if cached:
       return json.loads(cached)
   result = call_api(domain)
   redis.setex(cache_key, 86400 * 7, json.dumps(result))  # Cache 7 days
   ```
   If 1M customers have 200K unique domains, caching reduces API calls by 80%.

4. **Resilience:**
   - Retry with exponential backoff on 429 (rate limited) and 5xx errors.
   - Save progress — if the job crashes at customer 500K, resume from there.
   - Dead letter queue for permanently failing requests (invalid domains, 404s).

5. **Airflow orchestration:**

   ```python
   # Run as a KubernetesPodOperator with dedicated resources
   enrich_task = KubernetesPodOperator(
       task_id='enrich_customers',
       image='enrichment-service:latest',
       resources={'memory': '4Gi'},
       execution_timeout=timedelta(hours=8),
   )
   ```

---

### Q24. Your company uses both Airflow for orchestration and dbt for transformation. How do you integrate them, and what's the correct responsibility boundary?

**Answer:**

**Responsibility boundary:**
- **Airflow:** Orchestration layer — schedules runs, manages dependencies between systems (extract, load, test, alert, export), handles retries and alerting.
- **dbt:** Transformation layer — SQL-based data transformations within the warehouse. Owns the Silver → Gold transformation logic.

**Integration pattern:**

```python
from airflow.decorators import dag, task
from airflow.operators.bash import BashOperator

@dag(schedule='0 6 * * *', catchup=False)
def daily_pipeline():
    
    # Step 1: Extract from sources (Airflow's job)
    @task
    def extract_from_api():
        data = fetch_api_data()
        load_to_staging(data)
    
    # Step 2: Run dbt (Airflow triggers dbt)
    dbt_run = BashOperator(
        task_id='dbt_run',
        bash_command='cd /dbt && dbt run --select tag:daily',
    )
    
    # Step 3: Test data quality (dbt tests)
    dbt_test = BashOperator(
        task_id='dbt_test',
        bash_command='cd /dbt && dbt test --select tag:daily',
    )
    
    # Step 4: Export/notify (Airflow's job)
    @task
    def refresh_dashboard():
        trigger_tableau_refresh()
    
    @task
    def send_report():
        send_daily_email_report()
    
    extract = extract_from_api()
    extract >> dbt_run >> dbt_test >> [refresh_dashboard(), send_report()]

daily_pipeline()
```

**Best practices:**
1. **Don't duplicate scheduling:** dbt has its own scheduler (`dbt Cloud`), but if using Airflow, let Airflow handle all scheduling. Don't run both.
2. **Granular dbt tasks (optional):** Instead of one `dbt run` task, use the `cosmos` library to generate one Airflow task per dbt model — better visibility and retry granularity.
3. **Artifacts:** Store dbt `manifest.json` and `run_results.json` as Airflow artifacts for debugging.
4. **Don't call APIs from dbt:** dbt is pure SQL transformations. Any Python/API work belongs in Airflow tasks.

---

### Q25. You have a dbt model that takes 45 minutes to run because it does a full rebuild of a 2B-row table daily. How do you optimize it?

**Answer:**

1. **Switch to incremental materialization:**

   ```sql
   {{ config(
       materialized='incremental',
       unique_key='order_id',
       incremental_strategy='merge',
       on_schema_change='sync_all_columns'
   ) }}
   
   SELECT * FROM {{ ref('stg_orders') }}
   
   {% if is_incremental() %}
   WHERE updated_at > (SELECT MAX(updated_at) FROM {{ this }})
   {% endif %}
   ```
   Instead of rebuilding 2B rows, only process today's new/changed rows (maybe 5M). 45 minutes → 2 minutes.

2. **Optimize the merge strategy:**
   - `delete+insert` (Snowflake): faster than `merge` for large batches — deletes matching keys, then inserts all new rows.
   - `insert_overwrite` (BigQuery/Spark): replaces entire partitions, best for time-partitioned data.

   ```sql
   {{ config(
       materialized='incremental',
       incremental_strategy='insert_overwrite',
       partition_by={'field': 'order_date', 'data_type': 'date'}
   ) }}
   ```

3. **Add clustering/sort keys:**

   ```sql
   {{ config(
       materialized='incremental',
       cluster_by=['customer_id'],  # Snowflake clustering
   ) }}
   ```

4. **Pre-aggregate in upstream models:** If the 2B-row model feeds dashboards that only need daily aggregates, compute aggregates in a separate model:

   ```sql
   -- fct_daily_orders (much smaller, fast to build)
   SELECT order_date, customer_segment, COUNT(*) AS orders, SUM(amount) AS revenue
   FROM {{ ref('fct_orders') }}
   GROUP BY 1, 2
   ```

5. **Use table materializations for rarely-changing reference data** and incremental for large, frequently-updated fact tables.

---

### Q26. Your pipeline needs to load data from a SFTP server. Files arrive at random times throughout the day. How do you build a reliable ingestion pipeline?

**Answer:**

**Architecture: File sensor + processing pipeline:**

1. **Airflow SFTP sensor (polling approach):**

   ```python
   from airflow.providers.sftp.sensors.sftp import SFTPSensor

   wait_for_file = SFTPSensor(
       task_id='wait_for_file',
       sftp_conn_id='sftp_source',
       path='/data/exports/orders_*.csv',
       poke_interval=300,  # Check every 5 minutes
       timeout=86400,  # Wait up to 24 hours
       mode='reschedule',  # Release worker slot between pokes
   )
   ```
   `mode='reschedule'` is critical — it frees the worker slot between pokes. Without it, the sensor occupies a worker for up to 24 hours doing nothing.

2. **Event-driven approach (better):**

   ```
   SFTP → File watcher script → S3 upload → S3 Event → Lambda/Airflow trigger
   ```
   - A lightweight service monitors the SFTP directory and uploads new files to S3.
   - S3 event triggers an Airflow DAG via API: `airflow dags trigger daily_pipeline --conf '{"file": "s3://raw/orders_20240315.csv"}'`

3. **File processing with idempotency:**

   ```python
   @task
   def process_file(file_path):
       # Track processed files to avoid reprocessing
       if is_already_processed(file_path):
           log.info(f"Skipping already processed: {file_path}")
           return
       
       df = pd.read_csv(file_path)
       validate_schema(df)
       validate_row_count(df)
       load_to_staging(df)
       mark_as_processed(file_path)
   ```

4. **File archival after processing:**

   ```python
   @task
   def archive_file(file_path):
       # Move processed file to archive directory
       archive_path = file_path.replace('/incoming/', '/archive/')
       sftp.rename(file_path, archive_path)
   ```

---

### Q27. You're implementing change data capture (CDC) from PostgreSQL to your data lake using Debezium. The initial snapshot of a 500GB table is overwhelming the target. How do you handle this?

**Answer:**

**Problem:** Debezium's initial snapshot reads the entire table and sends all 500GB as INSERT events through Kafka. This can overwhelm Kafka, the consumer, and the target storage.

**Solutions:**

1. **Incremental snapshot (Debezium 1.6+):**

   ```json
   {
     "connector.class": "io.debezium.connector.postgresql.PostgresConnector",
     "snapshot.mode": "initial",
     "incremental.snapshot.chunk.size": 10000,
     "signal.data.collection": "public.debezium_signals"
   }
   ```
   - Reads the table in chunks of 10,000 rows instead of one massive query.
   - Interleaves with real-time CDC events — streaming continues during the snapshot.
   - Doesn't hold a single long-running transaction.

2. **Skip the initial snapshot entirely:**

   ```json
   {"snapshot.mode": "no_data"}
   ```
   - Only captures changes going forward.
   - Separately bulk-load historical data using `COPY` or Spark.
   - Merge the bulk load with CDC events in the target.

3. **Throttle Kafka producer:**

   ```json
   {
     "max.batch.size": 2048,
     "max.queue.size": 8192,
     "poll.interval.ms": 1000
   }
   ```

4. **Use parallel consumers for the snapshot topic:**
   - Partition the Kafka topic (e.g., by primary key hash).
   - Run multiple consumers to process the snapshot in parallel.

5. **Optimize PostgreSQL for the snapshot:**

   ```sql
   -- Create a replica specifically for CDC to avoid impacting production
   -- Set work_mem and maintenance_work_mem high for the snapshot query
   SET work_mem = '1GB';
   ```

**After initial sync:** The ongoing CDC stream is lightweight (only changes), so the initial snapshot bottleneck is a one-time issue.

---

### Q28. Your company wants to implement data contracts between data producers (backend teams) and data consumers (data team). How do you design this?

**Answer:**

**Data contract components:**

1. **Schema contract (the core):**

   ```yaml
   # contracts/orders.yaml
   contract:
     name: orders
     version: "2.1.0"
     owner: backend-team
     description: "Order events from the checkout service"
     
     schema:
       fields:
         - name: order_id
           type: string
           required: true
           description: "UUID, globally unique"
         - name: amount
           type: decimal(12,2)
           required: true
           constraints:
             - min: 0
         - name: status
           type: string
           required: true
           enum: [pending, confirmed, shipped, delivered, cancelled]
         - name: customer_id
           type: string
           required: true
     
     sla:
       freshness: 5 minutes
       availability: 99.9%
       
     breaking_change_policy:
       notification: 2 weeks before
       channel: "#data-contracts"
   ```

2. **Validation in the producer pipeline:**

   ```python
   # Backend service validates outgoing events against the contract
   from jsonschema import validate
   
   def publish_order_event(order):
       contract = load_contract('orders')
       validate(order, contract.json_schema)  # Fails fast if contract violated
       kafka.produce('orders', order)
   ```

3. **Validation in the consumer pipeline:**

   ```python
   # Data team validates incoming data against the contract
   def consume_orders():
       for event in kafka.consume('orders'):
           violations = validate_against_contract(event, 'orders')
           if violations:
               send_to_dead_letter_queue(event, violations)
               alert_producer(violations)
           else:
               write_to_bronze(event)
   ```

4. **Contract testing in CI/CD:**

   ```yaml
   # Producer CI pipeline
   - name: Validate data contract
     run: |
       python validate_contract.py --contract contracts/orders.yaml --against-schema db_schema.sql
       # Fails the build if the database schema violates the contract
   ```

5. **Versioning strategy:**
   - **Additive changes** (new optional field): minor version bump (2.1 → 2.2). No consumer impact.
   - **Breaking changes** (remove field, change type): major version bump (2.x → 3.0). Requires consumer migration window.

**Tools:** Schemata, DataContract CLI, or custom YAML schemas with CI validation.

---

### Q29. Your Airflow pipeline generates CSV exports for a partner. The partner reports that some exports have missing data or arrive late. They want an SLA of "file delivered by 8 AM with 100% of yesterday's data." How do you guarantee this?

**Answer:**

**End-to-end reliability framework:**

1. **Data completeness check before export:**

   ```python
   @task
   def validate_completeness():
       # Check that all source data for yesterday has arrived
       yesterday = date.today() - timedelta(days=1)
       
       source_count = query("SELECT COUNT(*) FROM source.orders WHERE date = :date", date=yesterday)
       warehouse_count = query("SELECT COUNT(*) FROM gold.orders WHERE date = :date", date=yesterday)
       
       if warehouse_count < source_count * 0.99:
           raise DataIncompleteError(f"Only {warehouse_count}/{source_count} rows loaded")
       
       # Check critical metrics
       revenue = query("SELECT SUM(amount) FROM gold.orders WHERE date = :date", date=yesterday)
       if revenue == 0:
           raise DataQualityError("Zero revenue — likely data issue")
   ```

2. **Export with validation:**

   ```python
   @task
   def generate_export():
       df = query_warehouse("SELECT ... FROM gold.orders WHERE date = yesterday")
       
       # Validate before writing
       assert len(df) > 0, "Empty export"
       assert df['order_id'].nunique() == len(df), "Duplicate order IDs"
       
       # Write with checksum
       output_path = f"/exports/orders_{yesterday}.csv"
       df.to_csv(output_path, index=False)
       checksum = hashlib.md5(open(output_path, 'rb').read()).hexdigest()
       
       # Write manifest
       write_manifest(output_path, row_count=len(df), checksum=checksum)
       return output_path
   ```

3. **Delivery with confirmation:**

   ```python
   @task
   def deliver_to_partner(file_path):
       sftp.upload(file_path, f"/partner/inbox/{filename}")
       # Verify upload
       remote_size = sftp.stat(remote_path).st_size
       local_size = os.path.getsize(file_path)
       assert remote_size == local_size, "Upload size mismatch"
   ```

4. **SLA monitoring:**

   ```python
   dag = DAG('partner_export', schedule='0 6 * * *',  # Start at 6 AM
             sla_miss_callback=escalate_to_oncall)
   
   deliver_task = PythonOperator(
       task_id='deliver',
       sla=timedelta(hours=2),  # Must complete by 8 AM (start 6 AM + 2 hours)
   )
   ```

5. **Alerting:** If any step fails, send PagerDuty alert to on-call engineer and Slack notification to the partner channel.

---

### Q30. You're evaluating whether to use ELT (extract-load-transform) or ETL (extract-transform-load) for a new data platform. What are the decision criteria?

**Answer:**

| Criteria | ETL | ELT |
|----------|-----|-----|
| **Where transformations run** | In the pipeline (Spark, Python, custom code) before loading | In the warehouse (SQL, dbt) after loading |
| **Raw data preservation** | Raw data may not be stored (transformed before loading) | Raw data always preserved in the data lake/warehouse |
| **Transformation language** | Python, Spark, Java (code-heavy) | SQL (accessible to analysts and engineers) |
| **Compute cost** | Separate compute cluster (Spark, etc.) | Warehouse compute (Snowflake credits, BigQuery slots) |
| **Schema-on-read vs write** | Schema-on-write (define schema before loading) | Schema-on-read (load raw, define schema during transformation) |
| **Iteration speed** | Slow (change code, redeploy pipeline, re-extract) | Fast (change SQL, re-run dbt model, raw data already exists) |
| **Best for** | Complex transformations (ML feature engineering, image processing, API calls) | Analytical transformations (aggregations, joins, business logic) |

**My decision framework:**

**Choose ELT when:**
- Cloud data warehouse (Snowflake, BigQuery, Databricks) — the warehouse has cheap, powerful compute for SQL transformations.
- Team is SQL-strong. dbt enables version-controlled, tested SQL transformations.
- You want to preserve raw data (medallion architecture: Bronze = raw → Silver = cleaned → Gold = business-ready).
- Need fast iteration — analysts can modify transformations without redeploying pipelines.

**Choose ETL when:**
- Complex transformations that aren't expressible in SQL (NLP, image processing, ML inference).
- Data must be cleaned/masked before loading (PII removal for compliance — can't even store raw PII in the warehouse).
- Source data is too large/messy for the warehouse (clean first, load a subset).
- On-premise warehouse with limited compute — cheaper to transform in Spark than in the warehouse.

**Modern practice:** Most companies use **ELT** as the default for analytics pipelines, with **ETL** for specific use cases (ML feature engineering, PII masking). The "E" and "L" are handled by tools like Fivetran/Airbyte, the "T" by dbt.

## Review questions

**1. Which event still slips through?**

An unobserved row at eight lies outside the overlap. Use a change log or reconciliation for longer delays.

**2. When should the watermark advance?**

After publication succeeds, with a durable recovery path for uncertain commits.

**3. How should an update to y be represented?**

Keep its source revision so that a legitimate change survives retry deduplication.
