# Apache Spark & Databricks — Complete Study Guide

A comprehensive curriculum covering Apache Spark internals, Databricks platform, and production data engineering patterns.

---

## Study pages

Each module has an in-depth page with core concepts, deep-dive Q&A, worked examples, a cheat sheet, a quiz, scenario-based problems with solutions, and references (intermediate to advanced).

| Module page | Lines |
|---|---|
| [Module 01 — Spark Fundamentals](modules/01-spark-fundamentals.md) | 1149 |
| [Module 02 — DataFrames and Datasets](modules/02-dataframes-and-datasets.md) | 1464 |
| [Module 03 — Spark SQL](modules/03-spark-sql.md) | 1617 |
| [Module 04 — Transformations and Actions](modules/04-transformations-and-actions.md) | 1216 |
| [Module 05 — Performance Tuning](modules/05-performance-tuning.md) | 1626 |
| [Module 06 — Delta Lake](modules/06-delta-lake.md) | 1532 |
| [Module 07 — Structured Streaming](modules/07-structured-streaming.md) | 1517 |
| [Module 08 — Databricks Platform](modules/08-databricks-platform.md) | 1371 |
| [Module 09 — Databricks Workflows and Jobs](modules/09-workflows-and-jobs.md) | 1324 |
| [Module 10 — Data Engineering Patterns](modules/10-data-engineering-patterns.md) | 1646 |
| [Module 11 — Databricks SQL and Analytics](modules/11-databricks-sql-and-analytics.md) | 1094 |
| [Module 12 — Machine Learning with Spark and Databricks](modules/12-machine-learning.md) | 1454 |
| [Module 13 — Monitoring, Observability, and Operations](modules/13-monitoring-and-observability.md) | 1481 |
| [Module 14 — Security and Compliance](modules/14-security-and-compliance.md) | 1259 |
| [Module 15 — Advanced Spark Internals](modules/15-advanced-spark-internals.md) | 1777 |
| [Module 16 — Cloud Integration](modules/16-cloud-integration.md) | 1678 |
| [Module 17 — Interview Preparation and Case Studies](modules/17-interview-prep-and-case-studies.md) | 1515 |
| [Module 18 — Databricks AI and Generative AI](modules/18-databricks-ai-and-genai.md) | 1989 |

> The pages were drafted without executing code or opening links. Items flagged "verify" in the text (fast-moving Databricks product names, config defaults, version availability) should be checked against current docs.

---

## Module 01 — Spark Fundamentals

1. What is Apache Spark — history, use cases, vs Hadoop MapReduce
2. Spark Architecture Overview — driver, executor, cluster manager
3. Resilient Distributed Datasets (RDDs) — creation, transformations, actions
4. Directed Acyclic Graph (DAG) — logical vs physical plan, stages, tasks
5. Lazy Evaluation — why it matters, when computation triggers
6. Spark Execution Model — jobs, stages, tasks, slots
7. Cluster Managers — local, standalone, YARN, Mesos, Kubernetes
8. Spark Context vs Spark Session
9. Deployment Modes — client mode vs cluster mode
10. Spark Web UI — understanding the Stages, Jobs, and SQL tabs

---

## Module 02 — DataFrames and Datasets

1. DataFrame API — creation, schema, column operations
2. Dataset API — typed vs untyped, when to use each
3. Schema Definition — StructType, StructField, inferSchema
4. Column Operations — select, filter, withColumn, drop, rename
5. Row and Column Objects — accessing fields, expressions
6. Reading Data — CSV, JSON, Parquet, ORC, Avro, Delta
7. Writing Data — save modes (overwrite, append, ignore, errorIfExists)
8. Temporary Views and Global Views
9. DataFrame Joins — inner, left, right, full, semi, anti, cross
10. Union, Intersect, Except operations
11. Handling Null Values — isNull, fillna, dropna, coalesce
12. Type Casting and Data Type Conversions
13. Working with Complex Types — arrays, maps, structs
14. Explode, Flatten, and Pivot

---

## Module 03 — Spark SQL

1. Spark SQL Overview — HiveContext, SQLContext, unified SparkSession
2. Writing SQL Queries on DataFrames
3. Built-in Functions — string, numeric, date/time, math
4. Window Functions — rank, dense_rank, row_number, lag, lead, ntile
5. Aggregate Functions — groupBy, agg, count, sum, avg, min, max
6. User-Defined Functions (UDFs) — Python UDFs, Pandas UDFs, Scala UDFs
7. User-Defined Aggregate Functions (UDAFs)
8. Subqueries — correlated and non-correlated
9. CTEs (Common Table Expressions) in Spark SQL
10. Catalog and Metastore — databases, tables, views
11. Managed vs External Tables
12. Partitioned Tables in SQL
13. SQL Query Execution Plan — EXPLAIN, EXPLAIN EXTENDED, EXPLAIN CODEGEN
14. Broadcast joins in SQL — hints and automatic broadcasts

---

## Module 04 — Transformations and Actions

1. Narrow vs Wide Transformations — shuffle boundary
2. Common Narrow Transformations — map, filter, flatMap, union
3. Common Wide Transformations — groupBy, join, distinct, repartition
4. Actions — collect, count, show, take, first, foreach, save
5. Caching and Persistence — cache(), persist(), storage levels
6. Unpersist and when to evict cached data
7. Checkpointing — reliable checkpointing vs local checkpointing
8. Coalesce vs Repartition — when and why
9. sortBy vs orderBy — global vs local sort
10. Sample and Limit

---

## Module 05 — Performance Tuning

1. Shuffle Overview — what causes shuffles, why they're expensive
2. Partitioning Strategy — optimal partition count, partition size
3. Skew Handling — salting, adaptive query execution, skew join hints
4. Broadcast Join — thresholds, when to use, limitations
5. Sort-Merge Join vs Broadcast Join vs Shuffle Hash Join
6. Predicate Pushdown — how Spark pushes filters to data sources
7. Projection Pushdown — reading only needed columns
8. Catalyst Optimizer — rule-based and cost-based optimization
9. Tungsten Execution Engine — whole-stage code generation, off-heap memory
10. Adaptive Query Execution (AQE) — runtime re-optimization in Spark 3
11. Dynamic Partition Pruning
12. Speculative Execution — handling stragglers
13. Memory Management — execution memory vs storage memory, unified model
14. GC Tuning for Spark — G1GC, off-heap settings
15. Serialization — Java vs Kryo serializer
16. Spark Configuration Reference — key spark.sql.* and spark.driver.* settings

---

## Module 06 — Delta Lake

1. Delta Lake Overview — ACID transactions on object storage
2. Delta Table Format — transaction log (_delta_log), Parquet files
3. Creating and Reading Delta Tables
4. DML Operations — INSERT, UPDATE, DELETE, MERGE (upsert)
5. Schema Evolution — mergeSchema, overwriteSchema
6. Schema Enforcement — why Delta rejects bad writes
7. Time Travel — VERSION AS OF, TIMESTAMP AS OF, history
8. VACUUM — cleaning up old files, retention period
9. OPTIMIZE — file compaction, Z-Order clustering
10. Delta Table Properties and Configuration
11. Delta Live Tables (DLT) — declarative pipelines
12. Change Data Feed (CDF) — tracking row-level changes
13. Deletion Vectors — soft deletes without rewriting files
14. Liquid Clustering — replacing static partitioning
15. Delta Sharing — open protocol for sharing Delta tables externally
16. Delta vs Iceberg vs Hudi — comparison

---

## Module 07 — Structured Streaming

1. Structured Streaming Overview — micro-batch vs continuous processing
2. Streaming Sources — Kafka, file source, socket, Rate source
3. Streaming Sinks — console, memory, file, Kafka, Delta, foreach
4. Output Modes — append, complete, update
5. Watermarking — handling late data, state expiration
6. Stateful Operations — groupBy + aggregation, flatMapGroupsWithState
7. Stream-Static Joins and Stream-Stream Joins
8. Trigger Types — default, once, availableNow, continuous, fixed interval
9. Checkpointing in Streaming — exactly-once semantics
10. Kafka Integration — reading and writing, consumer groups, offsets
11. Monitoring Streaming Queries — StreamingQueryListener, progress
12. Handling Schema Changes in Streaming
13. Streaming with Delta Lake — Delta as source and sink
14. Foreachbatch — arbitrary sinks and transformations

---

## Module 08 — Databricks Platform

1. Databricks Overview — architecture, workspace, control plane vs data plane
2. Databricks on AWS vs Azure vs GCP — differences and parity
3. Unity Catalog — three-level namespace, governance, lineage
4. Workspace UI — notebooks, repos, workflows, clusters
5. Databricks Notebooks — magic commands, widgets, notebook utilities (dbutils)
6. Databricks Repos — Git integration, version control
7. Cluster Types — all-purpose, job clusters, single node
8. Cluster Configuration — instance types, autoscaling, spot instances
9. Databricks Runtime (DBR) — versions, ML runtime, Photon runtime
10. Instance Pools — reducing cluster start time
11. Access Control — workspace ACLs, table ACLs, Unity Catalog permissions
12. Secrets Management — Databricks secrets, Azure Key Vault-backed scopes
13. Databricks Connect — running Spark from local IDE
14. Databricks CLI — automation and scripting
15. REST API — clusters, jobs, notebooks, DBFS endpoints

---

## Module 09 — Databricks Workflows and Jobs

1. Databricks Workflows Overview — multi-task jobs
2. Task Types — notebook, Python script, JAR, SQL, Delta Live Tables, dbt
3. Job Scheduling — cron, continuous, file arrival triggers
4. Task Dependencies — linear, fan-out, fan-in DAGs
5. Job Parameters and Widgets
6. Retries, Timeouts, and Error Handling
7. Cluster Policies — controlling cluster configuration at scale
8. Monitoring Jobs — job run history, email alerts, webhooks
9. Multi-task Job Best Practices — modular notebooks, idempotency
10. Running Jobs via CLI and REST API
11. Orchestration with Apache Airflow + Databricks operator
12. Cost Management — job cluster vs all-purpose cluster trade-offs

---

## Module 10 — Data Engineering Patterns

1. Medallion Architecture — Bronze, Silver, Gold layers
2. Lambda Architecture vs Kappa Architecture
3. Batch Ingestion Patterns — full load, incremental, CDC
4. Change Data Capture (CDC) — Debezium, DMS, log-based CDC into Delta
5. Slowly Changing Dimensions (SCDs) — Type 1, 2, 3 with Delta MERGE
6. Idempotent Pipelines — designing for safe re-runs
7. Data Quality and Expectations — Delta Live Tables expectations
8. Deduplication Strategies — dropDuplicates, MERGE dedup, watermark dedup
9. Schema Registry — Confluent Schema Registry with Spark/Kafka
10. Data Contracts — enforcing structure between producers and consumers
11. Partitioning Strategy in Practice — date partitions, cardinality
12. File Size Optimization — small file problem, OPTIMIZE, auto-optimize
13. Z-Ordering and Bloom Filters for selective reads
14. Handling PII and Data Masking in pipelines

---

## Module 11 — Databricks SQL and Analytics

1. Databricks SQL Overview — serverless SQL endpoints
2. SQL Warehouses — classic vs serverless, sizing, auto-stop
3. Query Editor and Dashboards
4. Photon Engine — vectorized execution, performance vs standard Spark
5. Query History and Performance Insights
6. Materialized Views and Streaming Tables
7. BI Tool Integration — Tableau, Power BI, Looker via JDBC/ODBC
8. Cost Attribution and Usage Monitoring
9. Row-level Security and Column Masking in Unity Catalog
10. Query Federation — querying external data sources

---

## Module 12 — Machine Learning with Spark and Databricks

1. Spark MLlib Overview — pipelines, estimators, transformers
2. Feature Engineering with Spark — VectorAssembler, StringIndexer, Bucketizer
3. ML Pipelines — Pipeline, CrossValidator, TrainValidationSplit
4. Distributed Training — Horovod, TorchDistributor, spark-tensorflow-distributor
5. MLflow Overview — tracking, projects, models, registry
6. MLflow Tracking — logging params, metrics, artifacts, autologging
7. MLflow Model Registry — versioning, staging, production promotion
8. Feature Store — Databricks Feature Store, point-in-time lookups
9. AutoML — automated model selection and hyperparameter tuning
10. Model Serving — Databricks Model Serving endpoints, real-time inference
11. Pandas API on Spark (Koalas) — migrating pandas code to Spark
12. Spark with scikit-learn and XGBoost via Pandas UDFs

---

## Module 13 — Monitoring, Observability, and Operations

1. Spark Metrics System — Dropwizard metrics, sinks
2. Ganglia and Spark UI — cluster-level monitoring
3. Databricks Lakehouse Monitoring — data quality over time
4. Cluster Event Log and Spark Event Log
5. Log4j Logging in Spark — configuring log levels
6. Audit Logs in Databricks — Unity Catalog audit, workspace audit
7. Cost Monitoring — DBU consumption, cluster tags, cost allocation
8. SLA Alerting — job failure notifications, latency alerts
9. Lineage Tracking — Unity Catalog column-level lineage
10. Observability with OpenTelemetry and Databricks

---

## Module 14 — Security and Compliance

1. Network Security — VPC/VNet injection, private link, IP access lists
2. Encryption — in transit (TLS), at rest (KMS)
3. Authentication — SSO, SCIM provisioning, service principals
4. Authorization — Unity Catalog RBAC, attribute-based access
5. Unity Catalog Audit and Compliance
6. Data Masking and Anonymization
7. Compliance Frameworks — HIPAA, SOC 2, GDPR with Databricks
8. Bring Your Own Key (BYOK) and customer-managed keys

---

## Module 15 — Advanced Spark Internals

1. Spark Memory Model — on-heap vs off-heap, memory regions
2. Task Scheduling — FIFO vs FAIR scheduler, pools
3. Barrier Execution Mode — for ML training coordination
4. RDD Internals — partitions, dependencies, compute()
5. Custom Partitioners — implementing HashPartitioner alternatives
6. Broadcast Variables and Accumulators
7. Custom Data Sources — implementing DataSourceV2
8. Custom Sink — ForeachWriter and custom streaming sinks
9. Spark Extensions — SparkSessionExtensions, custom rules
10. JVM Profiling Spark Applications — async-profiler, flame graphs
11. Native Execution — Arrow-based optimizations, Photon internals

---

## Module 16 — Cloud Integration

1. Reading from and Writing to S3 / ADLS Gen2 / GCS
2. IAM Roles and Service Principals for cloud access
3. DBFS (Databricks File System) — mounts, Unity Catalog volumes
4. Unity Catalog External Locations and Storage Credentials
5. Integrating with Azure Data Factory / AWS Glue / GCP Dataflow
6. Event-driven Pipelines — S3 events, Event Grid, Pub/Sub triggers
7. Databricks on Azure — Azure-specific services (ADLS, Event Hubs, Synapse)
8. Databricks on AWS — AWS-specific services (S3, Kinesis, Glue Catalog)
9. Terraform for Databricks — workspace, cluster, job provisioning
10. CI/CD for Databricks — GitHub Actions, Azure DevOps, Databricks Asset Bundles

---

## Module 17 — Interview Preparation and Case Studies

1. Common Spark Interview Questions — internals, performance, APIs
2. Common Databricks Interview Questions — platform, Unity Catalog, workflows
3. System Design: Real-Time Clickstream Pipeline (Kafka → Spark Streaming → Delta)
4. System Design: Daily Batch ETL at Scale (S3 → Bronze/Silver/Gold)
5. System Design: CDC Pipeline (Debezium → Kafka → Delta MERGE)
6. System Design: Feature Store for ML (batch + streaming features)
7. Debugging a Slow Spark Job — step-by-step methodology
8. Handling Data Skew — diagnosis and remediation patterns
9. Optimizing a Delta Table for Query Performance
10. Cost Optimization Case Study — reducing DBU spend 50%

---

## Module 18 — Databricks AI and Generative AI

1. Databricks AI Overview — Mosaic AI platform, positioning vs SageMaker/Vertex
2. Foundation Models API — DBRX, Meta Llama, Mistral via pay-per-token endpoints
3. Vector Search — Databricks Vector Search index, embedding models, ANN search
4. Mosaic AI Model Serving — real-time endpoints, provisioned throughput, GPU serving
5. AI Playground — interactive prompt testing and model comparison
6. LLM Fine-Tuning on Databricks — instruction tuning, LoRA/QLoRA with Mosaic AI
7. RAG (Retrieval-Augmented Generation) — building end-to-end RAG with Vector Search + LLM
8. AI Agent Framework — Mosaic AI Agent Framework, tool-calling agents
9. Agent Evaluation — Mosaic AI Agent Evaluation, LLM-as-judge metrics
10. MLflow for LLMs — logging prompts, responses, LLM traces, evaluation results
11. Lakehouse AI Pattern — structured data + unstructured data + LLM in one platform
12. Prompt Engineering and Prompt Templates — LangChain, LlamaIndex on Databricks
13. Embedding Models — text-embedding-3, BGE, sentence-transformers on Databricks
14. Batch Inference at Scale — apply LLMs to millions of rows with Spark + ai_query()
15. ai_query() and Built-in AI Functions — SQL interface to LLMs
16. Unity Catalog for AI — registering models, managing embeddings, lineage for AI assets
17. Responsible AI — bias detection, model monitoring, explainability (SHAP on Spark)
18. Cost Management for AI Workloads — DBU vs token pricing, GPU instance selection

## Pick a learning path from an execution trace

Take a small aggregate through ingestion, grouping and publication. Establish the expected totals locally. Later run the same fixture through a Spark DataFrame and a Delta table. This separates mistakes in business logic from changes in physical execution.

```python
from collections import Counter
totals = Counter()
for region, units in [("east", 4), ("west", 2), ("east", -1)]:
    totals[region] += units
print(sorted(totals.items()))
```

```text
[('east', 3), ('west', 2)]
```

## Review questions

**1. Why include a negative quantity?**

A return distinguishes a sum from counting rows or filtering positive transactions.

**2. Which modules explain a correct but slow result?**

Inspect the physical plan and shuffle metrics using the SQL and performance modules. Check for skew before increasing compute.

**3. How do you extend the exercise to streaming?**

Assign event identities, replay one microbatch and compare the persisted totals with the same reference result.
