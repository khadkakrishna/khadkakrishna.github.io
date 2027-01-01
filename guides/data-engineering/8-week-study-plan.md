# Data Engineering — 8-Week Extensive Study Plan for Data Architects

> **Format:** 5 study days per week (Mon–Fri), weekends for review & projects  
> **Daily commitment:** 2–3 hours focused study + hands-on practice  
> **Prerequisites:** SQL proficiency, basic programming (Python), familiarity with databases

---

## Week 1 — Foundations of Data Architecture & Modeling

### Day 1 (Mon) — Role of the Data Architect
- Understand the responsibilities and scope of a Data Architect vs. Data Engineer vs. Analytics Engineer
- Study enterprise data strategy: governance, quality, lineage, and metadata management
- Read: DAMA-DMBOK2 Chapter 1 (Data Management Overview)
- **Hands-on:** Map out a sample organization's data landscape (sources, storage, consumers)

### Day 2 (Tue) — Data Modeling Fundamentals
- Relational data modeling: entities, attributes, relationships, cardinality
- Normal forms (1NF → BCNF) — when and why to normalize
- ER diagrams using Crow's Foot notation
- **Hands-on:** Design an ER model for an e-commerce platform (users, orders, products, reviews)

### Day 3 (Wed) — Dimensional Modeling (Kimball)
- Star schema vs. Snowflake schema
- Fact tables: transactional, periodic snapshot, accumulating snapshot
- Dimension tables: slowly changing dimensions (SCD Types 1–6)
- Conformed dimensions and the enterprise data bus matrix
- **Hands-on:** Design a star schema for a retail sales data warehouse

### Day 4 (Thu) — Data Vault & Inmon Approach
- Inmon's top-down enterprise data warehouse architecture
- Data Vault 2.0: hubs, links, satellites
- When to use Kimball vs. Inmon vs. Data Vault
- **Hands-on:** Convert the retail star schema into a Data Vault model

### Day 5 (Fri) — Advanced Modeling Patterns
- Wide tables and OBT (One Big Table) pattern
- Activity schema and event modeling
- Graph data modeling fundamentals (nodes, edges, properties)
- Temporal data modeling and bi-temporal tables
- **Hands-on:** Design a temporal order tracking model with valid-time and transaction-time

### Weekend — Review & Mini-Project
- Build a complete data model for a ride-sharing application covering OLTP + OLAP schemas
- Document all design decisions and trade-offs

---

## Week 2 — SQL Mastery & Database Internals

### Day 6 (Mon) — Advanced SQL: Window Functions & CTEs
- ROW_NUMBER, RANK, DENSE_RANK, NTILE
- LEAD, LAG, FIRST_VALUE, LAST_VALUE
- Recursive CTEs for hierarchical data
- **Hands-on:** Write queries for running totals, moving averages, and gap analysis on sample datasets

### Day 7 (Tue) — Advanced SQL: Performance & Optimization
- Query execution plans: EXPLAIN / EXPLAIN ANALYZE
- Index types: B-tree, Hash, GIN, GiST, BRIN
- Partitioning strategies: range, list, hash
- Join algorithms: nested loop, hash join, merge join
- **Hands-on:** Optimize 5 slow queries using index tuning and query rewriting

### Day 8 (Wed) — Database Internals
- Storage engines: row-oriented vs. column-oriented
- Write-Ahead Logging (WAL) and MVCC
- Buffer pool management and page structure
- Transaction isolation levels: Read Uncommitted → Serializable
- **Hands-on:** Experiment with isolation levels in PostgreSQL — demonstrate dirty reads, phantom reads

### Day 9 (Thu) — PostgreSQL Deep Dive
- Advanced PostgreSQL features: JSONB, arrays, range types, generated columns
- Table inheritance and declarative partitioning
- Materialized views and incremental refresh strategies
- pg_stat_statements for query performance monitoring
- **Hands-on:** Build a multi-tenant SaaS schema with partitioning by tenant_id

### Day 10 (Fri) — NoSQL Databases: Concepts & Trade-offs
- CAP theorem and PACELC theorem
- Document stores (MongoDB), Key-value stores (Redis/DynamoDB), Wide-column stores (Cassandra)
- When to use relational vs. NoSQL — decision framework
- Data modeling for DynamoDB: single-table design, access patterns, GSI/LSI
- **Hands-on:** Model an e-commerce application in DynamoDB using single-table design

### Weekend — Review & Mini-Project
- Design and implement a database for a social media analytics platform
- Include both OLTP (PostgreSQL) and cache layer (Redis) with proper indexing

---

## Week 3 — Data Warehousing & Cloud Data Platforms

### Day 11 (Mon) — Data Warehouse Architecture
- Traditional DW architecture: ETL, staging, ODS, presentation layer
- Modern data warehouse vs. data lake vs. data lakehouse
- Lambda architecture vs. Kappa architecture
- **Hands-on:** Draw architecture diagrams for Lambda and Kappa pipelines for a streaming IoT use case

### Day 12 (Tue) — Snowflake Deep Dive
- Snowflake architecture: storage, compute (virtual warehouses), cloud services
- Micro-partitions and automatic clustering
- Time Travel and Fail-safe
- Snowpipe, Streams, and Tasks for continuous ingestion
- Data sharing and the Snowflake Marketplace
- **Hands-on:** Set up a Snowflake trial — load data, create a multi-cluster warehouse, experiment with Time Travel

### Day 13 (Wed) — Databricks & Lakehouse Architecture
- Delta Lake: ACID transactions on data lakes
- Delta Lake features: time travel, schema enforcement, schema evolution, Z-ordering
- Unity Catalog for governance
- Photon engine and performance optimization
- **Hands-on:** Create a Delta Lake table, perform upserts (MERGE), and query history

### Day 14 (Thu) — BigQuery & Redshift
- BigQuery: serverless architecture, slots, nested/repeated fields, partitioned/clustered tables
- Redshift: node types, distribution styles (KEY, EVEN, ALL), sort keys, Spectrum
- Cost optimization strategies for both platforms
- **Hands-on:** Run analytical queries on public datasets in BigQuery, analyze execution plans

### Day 15 (Fri) — Data Lake Design Patterns
- Data lake zones: raw/bronze → curated/silver → consumption/gold (medallion architecture)
- File formats: Parquet, ORC, Avro, Delta, Iceberg, Hudi — when to use each
- Apache Iceberg deep dive: hidden partitioning, schema evolution, time travel
- Storage layout and partitioning strategies for object storage (S3/GCS/ADLS)
- **Hands-on:** Implement a medallion architecture using Delta Lake or Iceberg on local Spark

### Weekend — Review & Mini-Project
- Design a complete data lakehouse architecture for a fintech company
- Include ingestion, storage, transformation, and serving layers with technology choices justified

---

## Week 4 — ETL/ELT & Data Pipeline Engineering

### Day 16 (Mon) — Apache Airflow Fundamentals
- Airflow architecture: scheduler, executor, webserver, metadata DB
- DAGs, operators, sensors, hooks, connections
- Task dependencies and trigger rules
- XCom for inter-task communication
- **Hands-on:** Install Airflow locally (Docker), create a DAG that extracts data from an API and loads to a database

### Day 17 (Tue) — Advanced Airflow Patterns
- Dynamic DAG generation and TaskFlow API (decorated tasks)
- Custom operators and hooks
- Branching, short-circuiting, and error handling patterns
- Pool management and priority weights
- Airflow best practices: idempotency, atomicity, incremental loading
- **Hands-on:** Build a production-grade pipeline with retry logic, SLA monitoring, and alerting

### Day 18 (Wed) — dbt (Data Build Tool) Fundamentals
- dbt philosophy: ELT and analytics engineering
- Models, sources, seeds, snapshots
- ref() and source() functions — building the DAG
- Tests: schema tests, data tests, custom generic tests
- Documentation and lineage graph
- **Hands-on:** Set up a dbt project, create staging and mart models for a sample dataset

### Day 19 (Thu) — Advanced dbt
- Incremental models and strategies (append, delete+insert, merge)
- Materializations: table, view, incremental, ephemeral
- Macros and Jinja templating
- dbt packages (dbt-utils, dbt-expectations)
- CI/CD for dbt: slim builds, state comparison
- **Hands-on:** Convert batch models to incremental, write custom macros, set up dbt test suite

### Day 20 (Fri) — Other Orchestration & Pipeline Tools
- Prefect: task-based orchestration with native Python
- Dagster: software-defined assets and type system
- Mage AI: notebook-style pipeline development
- Comparison: Airflow vs. Prefect vs. Dagster — decision criteria
- **Hands-on:** Rebuild the Airflow pipeline from Day 16 in Dagster or Prefect for comparison

### Weekend — Review & Mini-Project
- Build an end-to-end ELT pipeline: Airflow orchestrates extraction → loads to warehouse → dbt transforms
- Include data quality tests, documentation, and monitoring

---

## Week 5 — Big Data Processing & Distributed Systems

### Day 21 (Mon) — Apache Spark Fundamentals
- Spark architecture: driver, executors, cluster managers
- RDDs → DataFrames → Datasets evolution
- Lazy evaluation and DAG execution
- Transformations vs. Actions
- **Hands-on:** Set up PySpark locally, perform transformations on a large CSV dataset (>1GB)

### Day 22 (Tue) — Advanced Spark & Performance Tuning
- Catalyst optimizer and Tungsten execution engine
- Partitioning, bucketing, and repartitioning
- Broadcast joins vs. shuffle joins
- Handling data skew: salting, adaptive query execution (AQE)
- Spark UI: reading execution plans, stages, and tasks
- **Hands-on:** Tune a skewed join query — measure before/after with Spark UI

### Day 23 (Wed) — Spark SQL & Structured Streaming
- Spark SQL: window functions, UDFs, catalog API
- Structured Streaming: micro-batch and continuous processing
- Watermarks, event-time processing, late data handling
- Output modes: append, complete, update
- **Hands-on:** Build a streaming pipeline that processes JSON events and writes to Delta Lake

### Day 24 (Thu) — Apache Kafka Fundamentals
- Kafka architecture: brokers, topics, partitions, consumer groups
- Producers: partitioning, acknowledgments, idempotency
- Consumers: offsets, rebalancing, exactly-once semantics
- Schema Registry and Avro/Protobuf serialization
- Kafka Connect for source/sink connectors
- **Hands-on:** Set up Kafka locally (Docker), produce and consume messages, set up Schema Registry

### Day 25 (Fri) — Stream Processing Frameworks
- Apache Flink: event-time processing, state management, checkpointing
- Kafka Streams: lightweight stream processing library
- KSQL/ksqlDB: SQL-based stream processing
- Comparison: Spark Streaming vs. Flink vs. Kafka Streams
- **Hands-on:** Build a real-time fraud detection prototype using Kafka + Flink or Kafka Streams

### Weekend — Review & Mini-Project
- Build a complete streaming data pipeline:
  - Kafka ingestion → Spark Structured Streaming processing → Delta Lake storage → SQL serving layer
- Include late data handling, exactly-once guarantees, and monitoring

---

## Week 6 — Cloud Infrastructure & DevOps for Data

### Day 26 (Mon) — Cloud Services for Data Engineering (AWS Focus)
- AWS data services landscape: S3, Glue, EMR, Redshift, Kinesis, Athena, Lake Formation
- GCP equivalents: GCS, Dataflow, Dataproc, BigQuery, Pub/Sub
- Azure equivalents: ADLS, Data Factory, Synapse, Event Hubs
- **Hands-on:** Set up an AWS data pipeline: S3 → Glue Crawler → Athena queries

### Day 27 (Tue) — Infrastructure as Code
- Terraform fundamentals: providers, resources, state, modules
- Terraform for data infrastructure: provisioning databases, warehouses, Kafka clusters
- Pulumi as an alternative (Python-native IaC)
- **Hands-on:** Write Terraform configs to provision a Redshift cluster and S3 buckets with proper IAM roles

### Day 28 (Wed) — Containerization & Kubernetes for Data
- Docker for data applications: multi-stage builds, Python/Spark images
- Kubernetes fundamentals: pods, deployments, services, ConfigMaps, Secrets
- Kubernetes for data workloads: Spark on K8s, Airflow on K8s (KubernetesExecutor)
- Helm charts for data tools
- **Hands-on:** Containerize a PySpark application and deploy on Minikube

### Day 29 (Thu) — CI/CD for Data Pipelines
- Git workflows for data teams: trunk-based development
- Testing data pipelines: unit tests, integration tests, data quality tests
- CI/CD pipelines: GitHub Actions / GitLab CI for dbt, Airflow, Spark
- Blue-green deployments for data pipelines
- **Hands-on:** Set up a GitHub Actions pipeline that runs dbt tests, linting, and deploys on merge

### Day 30 (Fri) — Monitoring, Observability & Alerting
- Data pipeline monitoring: latency, throughput, error rates
- Tools: Datadog, Grafana + Prometheus, CloudWatch
- Logging best practices for data pipelines
- Alerting strategies: PagerDuty, Slack integrations
- SLA management and pipeline SLOs
- **Hands-on:** Set up Grafana dashboards monitoring an Airflow instance with custom metrics

### Weekend — Review & Mini-Project
- Build a fully containerized data stack:
  - Docker Compose: Airflow + PostgreSQL + dbt + Kafka + Spark
- Add CI/CD pipeline and monitoring

---

## Week 7 — Data Governance, Quality & Security

### Day 31 (Mon) — Data Governance Frameworks
- Data governance maturity models
- Data catalog: Apache Atlas, DataHub, Amundsen, OpenMetadata
- Metadata management: technical, business, and operational metadata
- Data lineage: column-level lineage, impact analysis
- **Hands-on:** Deploy OpenMetadata or DataHub locally, ingest metadata from a sample warehouse

### Day 32 (Tue) — Data Quality Engineering
- Data quality dimensions: accuracy, completeness, consistency, timeliness, validity, uniqueness
- Great Expectations: expectations, checkpoints, data docs
- Soda Core: SodaCL checks
- dbt data quality: built-in tests + dbt-expectations package
- **Hands-on:** Set up Great Expectations with a validation suite for a data pipeline

### Day 33 (Wed) — Data Contracts & Schema Management
- Data contracts: producer-consumer agreements
- Schema evolution strategies: backward, forward, full compatibility
- Schema Registry patterns (Confluent, AWS Glue)
- Protobuf vs. Avro vs. JSON Schema for contracts
- **Hands-on:** Implement data contracts using Protobuf with schema evolution testing

### Day 34 (Thu) — Data Security & Privacy
- Data classification: PII, PHI, PCI — identification and handling
- Encryption: at rest (AES-256) and in transit (TLS)
- Access control: RBAC, ABAC, column-level security, row-level security
- Data masking, tokenization, and anonymization techniques
- GDPR, CCPA, HIPAA compliance for data pipelines
- **Hands-on:** Implement column-level masking policies in Snowflake or PostgreSQL

### Day 35 (Fri) — Data Observability
- Data observability pillars: freshness, volume, schema, distribution, lineage
- Tools: Monte Carlo, Elementary, Bigeye, re_data
- Building custom data observability with metadata logging
- Anomaly detection on data pipelines
- **Hands-on:** Set up Elementary for dbt observability — create dashboards for data health

### Weekend — Review & Mini-Project
- Design a complete data governance framework for a healthcare organization
- Include: data catalog, quality checks, security policies, lineage, and compliance documentation

---

## Week 8 — System Design, Architecture Patterns & Capstone

### Day 36 (Mon) — Data Architecture Patterns
- Event-driven architecture (EDA) for data systems
- CQRS (Command Query Responsibility Segregation)
- Event Sourcing with event stores
- Microservices data patterns: database per service, saga pattern, outbox pattern
- **Hands-on:** Design an event-sourced order management system with CQRS

### Day 37 (Tue) — Real-Time Analytics Architecture
- Real-time OLAP engines: Apache Druid, Apache Pinot, ClickHouse
- Materialized views and incremental computation
- Feature stores: Feast, Tecton — bridging data engineering and ML
- Reverse ETL: Census, Hightouch — operational analytics
- **Hands-on:** Set up ClickHouse, load event data, and build real-time dashboards

### Day 38 (Wed) — Data Mesh & Decentralized Architecture
- Data Mesh principles: domain ownership, data as a product, self-serve platform, federated governance
- Implementing Data Mesh: organizational and technical challenges
- Data products: defining SLOs, interfaces, and documentation
- Platform engineering for data: building the self-serve data platform
- **Hands-on:** Design a Data Mesh architecture for a multi-domain enterprise (e-commerce, logistics, finance)

### Day 39 (Thu) — System Design Case Studies
- Design a real-time recommendation engine data platform
- Design a data pipeline for a ride-sharing app (Uber-like)
- Design a log analytics platform (Splunk-like)
- Design a data warehouse for a SaaS metrics platform
- **Hands-on:** Pick 2 case studies — draw architecture diagrams, specify technologies, estimate capacity

### Day 40 (Fri) — Capstone: End-to-End Data Platform Design
- Combine everything into a comprehensive architecture:
  - **Ingestion:** Kafka + CDC (Debezium) from operational databases
  - **Processing:** Spark for batch, Flink for streaming
  - **Storage:** Delta Lake / Iceberg on object storage (medallion architecture)
  - **Transformation:** dbt for SQL transformations
  - **Orchestration:** Airflow for pipeline management
  - **Serving:** Snowflake/BigQuery for analytics, Redis for low-latency
  - **Governance:** DataHub for catalog/lineage, Great Expectations for quality
  - **Security:** Column-level encryption, RBAC, audit logging
  - **Monitoring:** Grafana + Prometheus, Elementary for data observability
  - **Infrastructure:** Terraform + Kubernetes + CI/CD
- **Hands-on:** Create a detailed architecture document with diagrams, technology justifications, and capacity planning

### Weekend — Final Capstone Project
- Implement as much of the Day 40 architecture as possible:
  - Minimum viable: Kafka → Spark → Delta Lake → dbt → Airflow → Dashboard
  - Stretch goals: add CDC, streaming, governance, monitoring
- Create a portfolio-ready GitHub repository with documentation

---

## Supplementary Resources

### Books
| Book | Author | Focus |
|------|--------|-------|
| *Designing Data-Intensive Applications* | Martin Kleppmann | Distributed systems & data architecture |
| *Fundamentals of Data Engineering* | Joe Reis & Matt Housley | End-to-end data engineering lifecycle |
| *The Data Warehouse Toolkit* | Ralph Kimball | Dimensional modeling |
| *Data Mesh* | Zhamak Dehghani | Decentralized data architecture |
| *Streaming Systems* | Tyler Akidau et al. | Stream processing theory |
| *Building Evolutionary Architectures* | Ford, Parsons, Kua | Architecture patterns |

### Certifications to Pursue
- **Snowflake SnowPro Core / Advanced Data Engineer**
- **Databricks Data Engineer Associate / Professional**
- **AWS Data Engineer Associate (DEA-C01)**
- **Google Cloud Professional Data Engineer**
- **dbt Analytics Engineering Certification**

### Communities & Newsletters
- Data Engineering Weekly (newsletter)
- Seattle Data Guy (YouTube + blog)
- Data Council (conferences)
- dbt Community Slack
- r/dataengineering (Reddit)

### Practice Platforms
- **Leetcode** — SQL problems (Medium/Hard)
- **DataExpert.io** — Data engineering bootcamp
- **Zach Wilson's Free Data Engineering Course** (YouTube)
- **Kaggle** — Datasets for pipeline projects

---

## Progress Tracker

| Week | Theme | Status |
|------|-------|--------|
| 1 | Data Architecture & Modeling | ⬜ |
| 2 | SQL Mastery & Database Internals | ⬜ |
| 3 | Data Warehousing & Cloud Platforms | ⬜ |
| 4 | ETL/ELT & Pipeline Engineering | ⬜ |
| 5 | Big Data & Distributed Systems | ⬜ |
| 6 | Cloud Infrastructure & DevOps | ⬜ |
| 7 | Data Governance, Quality & Security | ⬜ |
| 8 | System Design & Capstone | ⬜ |

---

*Total: 40 study days + 8 weekend project sessions across 8 weeks*

## Build one acceptance test across eight weeks

Carry a tiny order ledger from schema design through orchestration and monitoring. Declare the grain as one row per order line. Require a rerun to preserve both line count and net value, including a return.

```python
lines = [("a", 1, 500), ("a", 2, -100), ("b", 1, 200)]
ledger = {}
for order, line, cents in lines * 2:
    assert ledger.setdefault((order, line), cents) == cents
print(len(ledger), sum(ledger.values()))
```

```text
3 600
```

## Review questions

**1. Why check two measures?**

Losing equal positive and negative amounts leaves the total unchanged but changes line count.

**2. How do you extend the fixture for distribution?**

Split duplicate deliveries across partitions and verify the same global result.

**3. What belongs in the capstone demonstration?**

Show the input contract, a failed run, its recovery, reconciled outputs and the operational cost.
