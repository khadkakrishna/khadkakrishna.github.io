# Week 8 — System Design, Architecture Patterns & Capstone

> **Theme:** Synthesize all knowledge into production-grade data platform designs and a portfolio-worthy capstone  
> **Schedule:** 8 hours/day, Monday–Friday | Weekend capstone sprint  
> **Tools needed:** draw.io/Excalidraw (diagrams), all tools from previous weeks, GitHub for portfolio

---

## Day 36 (Mon) — Data Architecture Patterns

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** Event-Driven Architecture (EDA) for data systems — events as first-class citizens. Event types: domain events (OrderPlaced, PaymentProcessed), integration events (cross-service), notification events. Event bus vs. event stream. Benefits: loose coupling, temporal decoupling, scalability. Challenges: eventual consistency, event ordering, debugging complexity. |
| **Hour 2** | 60 min | **Theory:** CQRS (Command Query Responsibility Segregation) — separate write models (optimized for writes, normalized) from read models (optimized for queries, denormalized). Why: different optimization needs for reads vs. writes. Implementation: command service writes to write DB → publishes events → event handler updates read DB. Read service queries the read DB. Eventual consistency trade-off. |
| **Hour 3** | 60 min | **Theory:** Event Sourcing — store every state change as an immutable event, not just the current state. Event store: append-only log of events. Rebuilding state: replay events from the beginning (or from a snapshot). Benefits: complete audit trail, temporal queries, easy debugging. Challenges: event schema evolution, storage growth, complexity. Snapshots for performance. Combining Event Sourcing + CQRS: events → projections (materialized read models). |
| **Hour 4** | 60 min | **Theory:** Microservices data patterns — (1) **Database per service**: each microservice owns its data, no shared databases. (2) **Saga pattern**: distributed transactions across services (choreography vs. orchestration). (3) **Outbox pattern**: reliable event publishing — write to outbox table + business table in one transaction, separate process publishes outbox events to Kafka (Debezium CDC). (4) **Strangler Fig pattern**: incremental migration from monolith to microservices. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Design an event-sourced order management system. Events: OrderCreated, ItemAdded, ItemRemoved, OrderSubmitted, PaymentReceived, OrderShipped, OrderDelivered, OrderCancelled. (1) Define event schemas (JSON or Protobuf). (2) Implement an event store (PostgreSQL table: event_id, aggregate_id, event_type, payload, timestamp, version). (3) Write Python functions to append events and rebuild order state from events. |
| **Hour 6** | 60 min | **Hands-on:** Add CQRS to the order system. (1) Create read-model tables: `order_summary` (order_id, customer_id, total, status, item_count), `customer_order_history` (denormalized). (2) Write event handlers that update read models when events are appended. (3) Build queries against read models: "Get all orders for customer X", "Get orders by status with totals". Compare query complexity: event replay vs. read model. |
| **Hour 7** | 60 min | **Hands-on:** Implement the outbox pattern. (1) Create an `outbox` table (id, aggregate_type, aggregate_id, event_type, payload, created_at, published_at). (2) Modify the order service: when creating an order, insert into both `orders` and `outbox` in one transaction. (3) Write a polling publisher: query unpublished outbox events, publish to Kafka, mark as published. (4) Alternative: explain how Debezium CDC on the outbox table automates this. |
| **Hour 8** | 60 min | **Practice & Review:** Draw a complete architecture diagram for the event-sourced order system with CQRS and outbox pattern. Label all components: command service, event store, event bus (Kafka), event handlers, read models, query service. Identify failure scenarios and how each is handled. Write an ADR (Architecture Decision Record) for choosing event sourcing. |

### Resources
- 📖 *Designing Data-Intensive Applications* — Ch. 11: Stream Processing, Ch. 12: Future of Data Systems ⭐
- 📖 *Building Event-Driven Microservices* — Adam Bellemare (O'Reilly) ⭐
- 📖 *Patterns of Enterprise Application Architecture* — Martin Fowler
- 🎥 [Event Sourcing Explained — Martin Fowler](https://www.youtube.com/results?search_query=event+sourcing+explained+martin+fowler) — YouTube
- 🔗 [CQRS Pattern — Microsoft](https://learn.microsoft.com/en-us/azure/architecture/patterns/cqrs)
- 🔗 [Outbox Pattern — Debezium](https://debezium.io/blog/2019/02/19/reliable-microservices-data-exchange-with-the-outbox-pattern/)
- 📝 [Event Storming](https://www.eventstorming.com/) — Collaborative modeling technique

---

## Day 37 (Tue) — Real-Time Analytics & Specialized Systems

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** Real-time OLAP engines — purpose: sub-second analytical queries on fresh data. (1) **Apache Druid**: column-oriented, pre-aggregation (roll-up), bitmap indexes, real-time ingestion from Kafka. Best for: time-series analytics, high-concurrency dashboards. (2) **Apache Pinot**: LinkedIn-built, star-tree index, upserts, real-time + offline tables. Best for: user-facing analytics (showing analytics to end users). |
| **Hour 2** | 60 min | **Theory:** ClickHouse — column-oriented OLAP database by Yandex. MergeTree engine family: data sorted by primary key, sparse indexing, automatic background merges. Materialized views for real-time aggregation. Extremely fast analytical queries. ClickHouse vs. Druid vs. Pinot comparison: ingestion patterns, query latency, operational complexity, join support. When to use real-time OLAP vs. traditional warehouse. |
| **Hour 3** | 60 min | **Theory:** Feature stores — bridging data engineering and ML. Problem: feature engineering code duplicated across training and serving, training-serving skew. Feature store concept: centralized repository of features with offline store (batch features for training) and online store (low-latency serving for inference). (1) **Feast**: open-source, offline + online stores, feature definitions as code. (2) **Tecton**: commercial, real-time feature engineering. Feature pipelines: batch features, streaming features, on-demand features. |
| **Hour 4** | 60 min | **Theory:** Reverse ETL — moving data from the warehouse back to operational tools (CRM, marketing, support). Why: warehouse has the richest, most complete data. Tools: (1) **Census**: connects warehouse to 100+ SaaS tools. (2) **Hightouch**: similar, strong audience building. (3) **Custom**: Airflow + API calls. Use cases: sync customer segments to marketing tools, enrich CRM with warehouse data, activate ML model scores. Operational analytics: using analytical data for operational decisions. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Set up ClickHouse locally (Docker). Create a database and table for web analytics events (event_id, user_id, event_type, page_url, timestamp, properties). Load 1M+ rows of sample data. Write analytical queries: (1) Page views per minute (time-series), (2) Top pages by unique visitors, (3) User session duration. Benchmark query speed. |
| **Hour 6** | 60 min | **Hands-on:** ClickHouse materialized views. Create a materialized view that auto-aggregates events into hourly summaries (page_views, unique_users, avg_session_duration). Insert new events and verify the materialized view updates automatically. Compare query performance: raw events vs. materialized view. Set up a dashboard using Grafana with ClickHouse data source. |
| **Hour 7** | 60 min | **Hands-on:** Feature store with Feast. Install Feast (`pip install feast`). Initialize a feature repository. Define feature views: (1) `customer_features` (batch): total_orders, avg_order_value, days_since_last_order. (2) `real_time_features` (on-demand): current_cart_value. Materialize features to online store (SQLite for local). Write a serving script that retrieves features for a customer_id for ML inference. |
| **Hour 8** | 60 min | **Practice & Review:** Design a real-time analytics platform for an e-commerce company. Requirements: (1) Real-time dashboard showing live sales, active users, conversion funnel (< 5s delay), (2) Historical analytics for business users (ad-hoc SQL), (3) ML feature serving (< 10ms latency), (4) Reverse ETL to Salesforce CRM (hourly sync). Draw architecture with technology choices at each layer. Justify each choice. |

### Resources
- 📖 *ClickHouse Documentation* — [clickhouse.com/docs](https://clickhouse.com/docs)
- 🔗 [Apache Druid Documentation](https://druid.apache.org/docs/latest/)
- 🔗 [Apache Pinot Documentation](https://docs.pinot.apache.org/)
- 🔗 [Feast Documentation](https://docs.feast.dev/)
- 🎥 [ClickHouse Tutorial](https://www.youtube.com/results?search_query=clickhouse+tutorial+analytics) — YouTube
- 🎥 [Feature Store Explained](https://www.youtube.com/results?search_query=feature+store+explained+feast) — YouTube
- 🔗 [Census Documentation](https://docs.getcensus.com/)
- 📝 [Real-Time OLAP Comparison](https://benchmark.clickhouse.com/)

---

## Day 38 (Wed) — Data Mesh & Decentralized Architecture

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** Data Mesh — Zhamak Dehghani's paradigm shift. The problem with centralized data teams: bottleneck, lack of domain expertise, disconnection from business. Four principles: (1) **Domain ownership**: domains own their data end-to-end (analytical data is a product, not a byproduct). (2) **Data as a product**: treat data with product thinking — discoverability, quality, SLOs, documentation. |
| **Hour 2** | 60 min | **Theory:** Data Mesh principles continued — (3) **Self-serve data platform**: build a platform that empowers domains to create and manage data products without needing a centralized data team. Platform provides: storage, compute, orchestration, governance, monitoring as self-service. (4) **Federated computational governance**: global standards enforced through automation, not manual process. Interoperability through standardized schemas, shared glossaries, automated quality checks. |
| **Hour 3** | 60 min | **Theory:** Implementing Data Mesh — organizational challenges: restructuring teams, changing incentives, upskilling domain teams. Technical challenges: interoperability, avoiding data silos, cross-domain queries. Data product spec: input ports (how data enters), output ports (how data is consumed), control port (SLOs, policies), discovery port (metadata, documentation). Data product types: source-aligned, aggregate, consumer-aligned. |
| **Hour 4** | 60 min | **Theory:** Platform engineering for data — what the self-serve data platform provides: (1) Infrastructure provisioning (Terraform modules), (2) Pipeline templates (Airflow DAG generators, dbt project templates), (3) Data quality frameworks (pre-configured Great Expectations), (4) Data catalog integration (auto-register data products), (5) Monitoring and alerting (pre-built dashboards), (6) Access control (automated IAM, data classification). Platform as a product: the platform team's customers are domain teams. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Design a Data Mesh for a multi-domain enterprise. Company: online marketplace with domains — (1) **Catalog** (products, categories, sellers), (2) **Orders** (transactions, payments, fulfillment), (3) **Customer** (profiles, preferences, segments), (4) **Marketing** (campaigns, impressions, conversions), (5) **Logistics** (shipments, warehouses, delivery). For each domain: define data products, input/output ports, SLOs. |
| **Hour 6** | 60 min | **Hands-on:** Design cross-domain data products. (1) "Customer 360" aggregate data product: combines data from Customer, Orders, and Marketing domains. Define: who owns it? What SLOs? How is cross-domain data integrated? (2) Design the federated governance: global naming standards, mandatory quality checks, shared dimension definitions (conformed dimensions). |
| **Hour 7** | 60 min | **Hands-on:** Design the self-serve data platform. Draw the platform architecture: (1) Infrastructure layer (Kubernetes, Terraform modules), (2) Data product development kit (CLI to scaffold data products, Cookiecutter templates for Airflow DAGs + dbt projects), (3) Data product registry (API to register/discover data products, backed by data catalog), (4) Governance automation (policy-as-code, automated quality gates in CI/CD). |
| **Hour 8** | 60 min | **Practice & Review:** Critical analysis of Data Mesh. Write a balanced evaluation: (1) When Data Mesh works well (large organizations, strong domains, mature engineering culture), (2) When it doesn't (small teams, early-stage companies, weak data literacy), (3) Common pitfalls (creating new silos, governance gaps, platform under-investment), (4) Hybrid approaches (centralized platform + federated ownership). Document your recommendations. |

### Resources
- 📖 *Data Mesh* — Zhamak Dehghani (O'Reilly) ⭐ Essential
- 📖 *Data Mesh in Action* — Jacek Majchrzak et al. (Manning)
- 🎥 [Data Mesh — Zhamak Dehghani](https://www.youtube.com/results?search_query=data+mesh+zhamak+dehghani) — YouTube
- 🔗 [Data Mesh Architecture](https://www.datamesh-architecture.com/) — Community resource
- 🔗 [Thoughtworks Data Mesh Guide](https://www.thoughtworks.com/what-we-do/data-and-ai/data-mesh)
- 📝 [Data Product Canvas](https://www.datamesh-architecture.com/#data-product-canvas)
- 📝 [Martin Fowler on Data Mesh](https://martinfowler.com/articles/data-mesh-principles.html)

---

## Day 39 (Thu) — System Design Case Studies

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Case Study 1: Real-Time Recommendation Engine.** Requirements: personalized product recommendations for 50M users, <100ms latency, updated with latest user behavior within 5 minutes. Design: (1) Ingestion: clickstream events via Kafka, (2) Feature pipeline: Flink computes real-time user features (recent views, category affinity), batch pipeline computes historical features (purchase history, collaborative filtering), (3) Feature store: Feast with Redis online store, (4) Model serving: pre-computed recommendations in Redis, real-time scoring for cold-start users, (5) Storage: user behavior in Delta Lake, model artifacts in S3. |
| **Hour 2** | 60 min | **Case Study 2: Ride-Sharing Data Platform (Uber-like).** Requirements: 10M rides/day, real-time pricing, driver-rider matching, ETAs, post-ride analytics. Design: (1) Real-time path: GPS pings (100/sec/driver) → Kafka → Flink (geospatial processing, surge pricing computation, ETA calculation) → Redis (live driver locations) → rider app, (2) Batch path: completed rides → S3 (raw) → Spark → Delta Lake (Silver) → dbt → Snowflake (Gold) → Tableau dashboards, (3) ML: demand forecasting (Prophet), dynamic pricing model, route optimization. Capacity planning: 1M drivers × 100 pings/sec = 100M events/sec at peak. |
| **Hour 3** | 60 min | **Case Study 3: Log Analytics Platform (Splunk-like).** Requirements: ingest 10TB logs/day from 5000 servers, full-text search within 30 seconds, alerting on patterns, 30-day hot retention, 1-year cold retention. Design: (1) Ingestion: Fluentd/Filebeat → Kafka → (2) Processing: Flink for real-time pattern detection (error rate spikes, specific log patterns) → alerts, (3) Storage: Hot (ClickHouse for fast search, 30 days) → Warm (S3 Parquet, 1 year) → Glacier (archive), (4) Search: ClickHouse full-text indexes + Elasticsearch for complex searches, (5) Visualization: Grafana dashboards. Cost optimization: structured logs are 10x smaller than raw text. |
| **Hour 4** | 60 min | **Case Study 4: SaaS Metrics Data Warehouse.** Requirements: multi-tenant SaaS with 1000 customers, track MRR, ARR, churn, LTV, usage metrics, customer health scores. Design: (1) Sources: billing system (Stripe), product database, support tickets (Zendesk), usage events (Segment), (2) Ingestion: Fivetran for SaaS connectors, custom Airflow for internal DBs, (3) Warehouse: Snowflake with tenant-based access control, (4) Transformation: dbt with staging → intermediate → marts, (5) Key models: `fct_mrr_movements` (new, expansion, contraction, churn), `dim_customers` (health score, segment), (6) Serving: Snowflake → Looker for internal dashboards, Snowflake → Census → Salesforce for customer success team. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Pick Case Study 1 (Recommendation Engine). Draw a detailed architecture diagram with all components. Specify exact technologies at each layer. Add: data flow arrows with volume estimates, latency requirements at each hop, failure modes and mitigations. |
| **Hour 6** | 60 min | **Hands-on:** Pick Case Study 4 (SaaS Metrics). Design the complete dbt project structure. Write the SQL for `fct_mrr_movements` (the hardest SaaS metric to model): track each customer's MRR change month-over-month, classify as new/expansion/contraction/churn/resurrection. Design dim_customers with health score calculation. |
| **Hour 7** | 60 min | **Hands-on:** Capacity planning exercise. For Case Study 2 (Ride-Sharing): (1) Calculate storage requirements: GPS events × size × retention period. (2) Calculate compute requirements: Kafka throughput (partitions, brokers), Flink parallelism, Spark cluster sizing. (3) Estimate cloud costs: compute, storage, data transfer, managed services. Create a cost breakdown spreadsheet. |
| **Hour 8** | 60 min | **Practice & Review:** System design interview practice. Set a 45-minute timer. Design a data platform for a food delivery app (DoorDash-like) from scratch. Cover: requirements gathering, high-level architecture, deep dive into 2 components, trade-offs discussed, capacity planning. Practice explaining your design out loud. Write up the solution. |

### Resources
- 📖 *Designing Data-Intensive Applications* — Full book review ⭐
- 📖 *System Design Interview* — Alex Xu (Vol. 1 & 2) — data-heavy chapters
- 🎥 [Data Engineering System Design](https://www.youtube.com/results?search_query=data+engineering+system+design+interview) — YouTube
- 🔗 [Uber Engineering Blog](https://www.uber.com/blog/engineering/) — Real-world architecture posts
- 🔗 [Netflix Tech Blog](https://netflixtechblog.com/) — Data platform articles
- 🔗 [Airbnb Engineering Blog](https://medium.com/airbnb-engineering) — Data infrastructure posts
- 📝 [System Design Template](https://github.com/donnemartin/system-design-primer)
- 📝 Practice: Design 2 more systems from scratch with a 45-minute timer each

---

## Day 40 (Fri) — Capstone: End-to-End Data Platform Design

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Architecture Design:** Define the complete data platform for a mid-size e-commerce company (100K orders/day, 5M registered users, 50 internal analytics users). Requirements: (1) Real-time inventory and pricing, (2) Daily business reports (revenue, conversion, top products), (3) Customer segmentation for marketing, (4) Fraud detection on payments, (5) Data shared with 3 marketplace partners, (6) GDPR compliance (EU customers). |
| **Hour 2** | 60 min | **Ingestion Layer Design:** (1) **CDC from operational databases**: PostgreSQL → Debezium → Kafka (orders, customers, products, inventory). (2) **Event streaming**: Clickstream → Segment → Kafka (page views, cart actions). (3) **Batch file ingestion**: Partner product feeds (CSV/XML) → Airflow → S3. (4) **SaaS connectors**: Stripe (payments) → Fivetran → warehouse. Define Kafka topic schema, partitioning strategy, retention. |
| **Hour 3** | 60 min | **Processing Layer Design:** (1) **Streaming**: Kafka → Flink — real-time fraud scoring (ML model inference), inventory level computation, clickstream sessionization. (2) **Batch**: Kafka → S3 (raw/bronze) → Spark — daily processing: join orders with clickstream for attribution, compute customer lifetime value, aggregate product metrics. (3) **Transformation**: dbt on Snowflake — staging → intermediate → mart models. Define the complete dbt project structure. |
| **Hour 4** | 60 min | **Storage Layer Design:** (1) **Object storage** (S3): Bronze (raw Parquet from Kafka Sink Connector), Silver (cleaned Delta/Iceberg tables), Gold (aggregated business tables). Partitioning: by date + domain. File sizing: target 256MB. (2) **Data warehouse** (Snowflake): Gold layer replicated from S3 via Snowpipe. Multi-cluster warehouse sizing for different workloads. (3) **Low-latency** (Redis): real-time inventory, user session data, feature store. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Serving & Governance Layer Design:** (1) **Analytics serving**: Snowflake → Looker/Tableau for business dashboards, Snowflake → Jupyter notebooks for data science. (2) **Operational serving**: Snowflake → Census → Salesforce (customer segments), Redis → application (inventory, pricing). (3) **Data sharing**: Snowflake Secure Share with 3 marketplace partners. (4) **Governance**: DataHub for catalog/lineage, Great Expectations for quality (bronze→silver, silver→gold checkpoints), Elementary for observability. |
| **Hour 6** | 60 min | **Security & Compliance Design:** (1) **Network**: VPC with private subnets for data services, VPC endpoints for S3/Kafka. (2) **Encryption**: S3 SSE-KMS, Snowflake encrypted, Kafka TLS, Redis TLS. (3) **Access control**: Snowflake RBAC (roles: analyst, data_engineer, data_scientist, data_admin), column-level masking for PII. (4) **GDPR**: PII identified and tagged in DataHub, erasure pipeline (Airflow DAG to anonymize user data across all layers), consent management integration, DPA with all sub-processors. |
| **Hour 7** | 60 min | **Infrastructure & Operations Design:** (1) **IaC**: Terraform for all AWS resources (VPC, S3, MSK, EKS, IAM), Snowflake provider for warehouse objects. (2) **Container orchestration**: EKS for Airflow (KubernetesExecutor), Flink, and application services. (3) **CI/CD**: GitHub Actions — lint → test → build → deploy (blue-green for streaming, rolling for batch). (4) **Monitoring**: Prometheus + Grafana (infrastructure), Elementary (data), PagerDuty (alerting). SLOs defined for each pipeline. |
| **Hour 8** | 60 min | **Documentation & Presentation:** Create a comprehensive architecture document: (1) Executive summary (1 page), (2) Architecture diagram (full platform), (3) Component deep-dive (each layer with technology justification), (4) Data flow diagrams (batch and real-time paths), (5) Security architecture, (6) Cost estimate (monthly), (7) Team structure (platform team + domain teams), (8) Implementation roadmap (phased rollout over 6 months). Present to a rubber duck or peer — practice explaining the design in 15 minutes. |

### Resources
- All resources from Weeks 1–7 combined
- 📖 *Designing Data-Intensive Applications* — Full review ⭐
- 📖 *Fundamentals of Data Engineering* — Full review ⭐
- 🔗 [AWS Reference Architectures — Analytics](https://aws.amazon.com/architecture/analytics-big-data/)
- 🔗 [Snowflake Architecture Patterns](https://www.snowflake.com/resource/architecture-patterns/)
- 📝 [Architecture Decision Records Template](https://adr.github.io/)

---

## Weekend — Final Capstone Project

### Saturday (6–8 hours) — Implementation Sprint

**Goal: Implement a Working End-to-End Data Platform**

| Time Block | Activity |
|------------|----------|
| **Hours 1–2** | **Infrastructure setup:** Docker Compose with: Kafka (3 brokers) + Schema Registry + Kafka Connect, PostgreSQL (source OLTP database), MinIO (S3-compatible storage), Airflow (scheduler + webserver + worker), DuckDB or PostgreSQL (warehouse), Redis (cache/feature store). Verify all services are running and connected. |
| **Hours 3–4** | **Ingestion pipeline:** (1) Create an OLTP database with tables: customers, products, orders, order_items. Load seed data with a Python script (10K+ rows). (2) Set up Debezium CDC connector: PostgreSQL → Kafka (one topic per table). (3) Write a Kafka consumer that writes raw events to MinIO as Parquet (Bronze layer). (4) Create an Airflow DAG that orchestrates a batch ingestion from a CSV file (partner product feed). |
| **Hours 5–6** | **Processing pipeline:** (1) Write a PySpark job that reads Bronze Parquet files, cleans and transforms them, writes Silver Delta/Parquet tables (with deduplication, type casting, null handling). (2) Set up a dbt project for the Gold layer: `stg_customers`, `stg_orders`, `stg_products` → `int_order_enriched` (joined with products) → `fct_daily_revenue`, `fct_customer_orders`, `dim_customers` (with lifetime value). Add tests and documentation. (3) Create an Airflow DAG that runs: Spark job (Bronze→Silver) → dbt run (Silver→Gold) → dbt test. |
| **Hours 7–8** | **Serving & Quality:** (1) Create Great Expectations checkpoints between Bronze→Silver and Silver→Gold. (2) Set up Elementary for dbt observability (anomaly detection on row counts and freshness). (3) Load Gold layer data into Redis for low-latency access (customer features). (4) Build a simple Streamlit or Jupyter dashboard showing key metrics from Gold tables. (5) Test the full pipeline end-to-end: insert a new order in OLTP → verify it flows through CDC → Bronze → Silver → Gold → Dashboard. |

### Sunday (4–6 hours) — Polish & Portfolio

| Time Block | Activity |
|------------|----------|
| **Hours 1–2** | **GitHub repository:** Create a well-structured repo: `README.md` (project overview, architecture diagram, setup instructions, screenshots), `docker-compose.yml`, `/airflow/dags/`, `/dbt/`, `/spark/`, `/scripts/` (data generation, setup), `/docs/` (architecture document, ADRs). Add a LICENSE and `.gitignore`. |
| **Hours 3–4** | **Architecture documentation:** Final architecture document with: Mermaid diagram in README, component descriptions, design decisions with rationale, known limitations and future improvements, cost estimation for cloud deployment. Record a 5-minute Loom video walking through the architecture and demo. |
| **Hours 5–6** | **Program retrospective:** (1) Review the 8-week journey: What were the hardest topics? What needs more practice? (2) Self-assessment against the checklist below. (3) Create a continued learning plan: certifications to pursue, open-source projects to contribute to, blog posts to write. (4) Update your resume/LinkedIn with new skills. (5) Plan your first data architecture project at work. |

---

## Week 8 Checklist

- [ ] Can design event-driven architectures with CQRS and event sourcing
- [ ] Can implement the outbox pattern for reliable event publishing
- [ ] Understand real-time OLAP engines (ClickHouse, Druid, Pinot) and when to use them
- [ ] Can set up and use a feature store (Feast)
- [ ] Understand Data Mesh principles and can design a decentralized architecture
- [ ] Can design a data platform from scratch (system design interview ready)
- [ ] Can perform capacity planning and cost estimation for data systems
- [ ] Completed at least 2 system design case studies with full diagrams
- [ ] Built and documented the capstone project
- [ ] GitHub portfolio repository is public with README, architecture docs, and working code

---

## Budget freshness across a pipeline

A report must be visible within fifteen minutes of the source event. Include trigger wait and publication in the trace. A green transformation job can still deliver stale data.

```python
stages = {"wait": 6, "ingest": 2, "transform": 5, "publish": 3}
elapsed = sum(stages.values())
print(elapsed, 15 - elapsed)
print(elapsed - stages["wait"] + 3)
```

```text
16 -1
13
```

## Scenario-Based Interview Questions — Week 8

### Q1. You're asked to design a real-time analytics platform for an e-commerce company. Requirements: 50K events/second, sub-second query latency on dashboards, 90-day data retention. Walk through your architecture.

**Answer:**

**Architecture:**

```
Event Sources (Web/Mobile/API)
    │
    ▼
Kafka (50K events/sec ingestion)
    │
    ├──▶ Flink (real-time aggregation)
    │       │
    │       ▼
    │     ClickHouse (real-time OLAP)──▶ Dashboard (Grafana/Superset)
    │
    └──▶ Spark Streaming (batch enrichment)
            │
            ▼
          S3 Delta Lake (raw + enriched) ──▶ Snowflake (ad-hoc analytics)
```

**Component selection rationale:**

1. **Kafka** (ingestion): Handles 50K events/sec easily (Kafka can do 1M+ events/sec per cluster). Provides durability, replay, and decouples producers from consumers.

2. **Flink** (real-time processing): Pre-aggregates events into per-minute/per-hour rollups. Reduces ClickHouse query load by 1000x (querying 1 rollup row vs. 60K raw events for a 1-minute window).

   ```sql
   -- Flink SQL: 1-minute revenue rollup
   INSERT INTO clickhouse_sink
   SELECT 
     TUMBLE_START(event_time, INTERVAL '1' MINUTE) AS window_start,
     product_category,
     COUNT(*) AS event_count,
     SUM(order_amount) AS revenue,
     COUNT(DISTINCT user_id) AS unique_users
   FROM events
   GROUP BY TUMBLE(event_time, INTERVAL '1' MINUTE), product_category;
   ```

3. **ClickHouse** (real-time OLAP): Sub-second queries on pre-aggregated data. Column-oriented, vectorized execution. 90-day TTL:

   ```sql
   CREATE TABLE fct_events_1min (
     window_start DateTime,
     product_category String,
     event_count UInt64,
     revenue Decimal(12,2),
     unique_users UInt64
   ) ENGINE = MergeTree()
   PARTITION BY toYYYYMM(window_start)
   ORDER BY (product_category, window_start)
   TTL window_start + INTERVAL 90 DAY;  -- Auto-delete after 90 days
   ```

4. **S3 Delta Lake** (long-term storage): Raw events for backfill, ML training, ad-hoc analysis. Cheaper than keeping raw data in ClickHouse.

5. **Snowflake** (ad-hoc analytics): For complex analytical queries that don't need sub-second latency.

**Capacity planning:**
- Kafka: 50K events × 1KB avg = 50MB/sec = 4.3TB/day. 3-node cluster with replication factor 3.
- ClickHouse: Aggregated data ~1/1000th of raw = ~4GB/day. 90 days = ~360GB. 3-node cluster with ReplicatedMergeTree.
- S3: 4.3TB/day × 90 days = ~390TB. Use S3 Intelligent-Tiering for cost optimization.

---

### Q2. You're designing a system for a bank that processes loan applications. Each application goes through 12 processing stages over 2-5 days. You need to track the current status, the full history, and provide real-time dashboards. Design the data model and pipeline.

**Answer:**

**Data model — event-sourced with materialized views:**

1. **Events table (immutable, append-only):**

   ```sql
   CREATE TABLE loan_events (
     event_id UUID PRIMARY KEY,
     application_id UUID NOT NULL,
     event_type VARCHAR NOT NULL,  -- 'application_submitted', 'credit_check_completed', 'approved', 'disbursed'
     event_data JSONB,             -- Stage-specific data
     event_timestamp TIMESTAMP WITH TIME ZONE NOT NULL,
     actor VARCHAR,                -- 'system', 'underwriter_john', 'ml_model_v2'
     previous_status VARCHAR,
     new_status VARCHAR
   );
   -- Every state change is an event. Never update or delete.
   ```

2. **Materialized current state (for dashboards):**

   ```sql
   CREATE MATERIALIZED VIEW loan_current_status AS
   SELECT DISTINCT ON (application_id)
     application_id,
     new_status AS current_status,
     event_timestamp AS status_updated_at,
     (SELECT event_timestamp FROM loan_events e2 
      WHERE e2.application_id = e.application_id 
      AND e2.event_type = 'application_submitted') AS submitted_at,
     EXTRACT(EPOCH FROM (event_timestamp - 
       (SELECT event_timestamp FROM loan_events e2 
        WHERE e2.application_id = e.application_id 
        AND e2.event_type = 'application_submitted'))) / 3600 AS processing_hours
   FROM loan_events e
   ORDER BY application_id, event_timestamp DESC;
   ```

3. **Stage duration analytics:**

   ```sql
   -- How long does each stage take on average?
   WITH stage_transitions AS (
     SELECT 
       application_id,
       previous_status,
       new_status,
       event_timestamp,
       LAG(event_timestamp) OVER (PARTITION BY application_id ORDER BY event_timestamp) AS prev_time
     FROM loan_events
   )
   SELECT 
     previous_status || ' → ' || new_status AS transition,
     AVG(EXTRACT(EPOCH FROM (event_timestamp - prev_time)) / 3600) AS avg_hours,
     PERCENTILE_CONT(0.95) WITHIN GROUP (ORDER BY EXTRACT(EPOCH FROM (event_timestamp - prev_time))) / 3600 AS p95_hours
   FROM stage_transitions
   WHERE prev_time IS NOT NULL
   GROUP BY 1;
   ```

**Pipeline architecture:**
```
Loan App (REST API) → Kafka topic: loan-events
                          │
                          ├──▶ PostgreSQL (operational DB, event store)
                          ├──▶ Flink (update materialized view in real-time)
                          └──▶ Spark (daily batch: analytics, reporting, SLA monitoring)
                                  │
                                  ▼
                              Snowflake (historical analytics, regulatory reporting)
```

**SLA monitoring:**
```python
# Alert if application stuck in a stage > SLA threshold
STAGE_SLAS = {
    'credit_check': timedelta(hours=4),
    'document_verification': timedelta(hours=24),
    'underwriting': timedelta(hours=48),
    'approval': timedelta(hours=2),
}

@task(schedule='*/15 * * * *')  # Every 15 minutes
def check_loan_slas():
    stuck_apps = query("""
        SELECT application_id, current_status, status_updated_at,
               NOW() - status_updated_at AS time_in_stage
        FROM loan_current_status
        WHERE current_status NOT IN ('approved', 'rejected', 'disbursed')
    """)
    for app in stuck_apps:
        sla = STAGE_SLAS.get(app['current_status'])
        if sla and app['time_in_stage'] > sla:
            alert(f"Loan {app['application_id']} stuck in {app['current_status']} for {app['time_in_stage']}")
```

---

### Q3. You're migrating from a monolithic PostgreSQL database to a data lakehouse architecture. The database has 500 tables, 2TB of data, and 50 reports running against it. How do you plan the migration?

**Answer:**

**Phase 1 — Assessment (Week 1-2):**

1. **Catalog all 500 tables:**

   ```sql
   -- Table size and activity ranking
   SELECT 
     schemaname || '.' || relname AS table_name,
     pg_size_pretty(pg_total_relation_size(relid)) AS size,
     n_tup_ins + n_tup_upd + n_tup_del AS write_activity,
     seq_scan + idx_scan AS read_activity
   FROM pg_stat_user_tables
   ORDER BY pg_total_relation_size(relid) DESC;
   ```

2. **Map the 50 reports to their source tables:** Build a dependency graph. Identify which tables are used by which reports.

3. **Classify tables:**

   ```
   Tier 1 (migrate first): 20 core tables used by 40+ reports (80% of value)
   Tier 2 (migrate second): 80 supporting tables (lookups, dimensions)
   Tier 3 (migrate last/maybe): 200 legacy tables (rarely queried)
   Tier 4 (don't migrate): 200 unused tables (archive or delete)
   ```

**Phase 2 — Build the lakehouse (Week 3-6):**

4. **Architecture:**

   ```
   PostgreSQL (source) 
       │
       ▼
   CDC (Debezium) → Kafka → S3 (Bronze - Delta Lake)
       │                          │
       │                          ▼
       │                    dbt (Silver/Gold transformations)
       │                          │
       │                          ▼
       │                    Snowflake / Databricks (Gold - reports)
       │
       └── (Read replica continues serving reports during migration)
   ```

5. **Initial full load + ongoing CDC:**

   ```python
   # Full load: pg_dump → Parquet → S3 (one-time)
   # CDC: Debezium captures INSERT/UPDATE/DELETE → Kafka → S3
   
   # Debezium connector config:
   {
     "connector.class": "io.debezium.connector.postgresql.PostgresConnector",
     "database.hostname": "postgres-primary",
     "database.dbname": "production",
     "table.include.list": "public.orders,public.customers,public.products",
     "plugin.name": "pgoutput",
     "slot.name": "lakehouse_cdc"
   }
   ```

**Phase 3 — Migrate reports (Week 7-12):**

6. **Migrate reports in tiers:**
   - Rewrite report SQL as dbt models (Gold layer).
   - Run both old (PostgreSQL) and new (lakehouse) reports in parallel for 2 weeks.
   - Compare outputs: `SELECT ABS(old_revenue - new_revenue) / old_revenue AS pct_diff`
   - If < 0.1% difference, switch over.

7. **Rollback plan:** Keep PostgreSQL running with CDC for 30 days after cutover. If issues arise, reports can switch back immediately.

**Phase 4 — Decommission (Week 13+):**
- Stop CDC after 30 days of successful lakehouse operation.
- Archive PostgreSQL as a read-only snapshot.
- Decommission after 90 days if no issues.

---

### Q4. You're designing a multi-tenant data platform for a SaaS company. Each customer (tenant) should have data isolation, but you also need cross-tenant analytics for internal business intelligence. How do you architect this?

**Answer:**

**Three approaches — choose based on scale:**

| Approach | When to use | Data isolation | Cost |
|----------|-------------|---------------|------|
| **Shared tables + row-level security** | < 100 tenants, simpler ops | Logical (row filter) | $ |
| **Schema-per-tenant** | 100-1000 tenants | Schema-level | $$ |
| **Database-per-tenant** | Strict compliance (healthcare, finance) | Full physical | $$$ |

**Recommended for most SaaS: Shared tables + row-level security:**

1. **Data model:**

   ```sql
   -- Every table has tenant_id
   CREATE TABLE orders (
     order_id UUID PRIMARY KEY,
     tenant_id UUID NOT NULL,  -- Partition key
     customer_id UUID,
     amount DECIMAL(12,2),
     created_at TIMESTAMP
   ) PARTITION BY HASH(tenant_id);  -- Physical partitioning by tenant
   ```

2. **Row-level security (Snowflake):**

   ```sql
   CREATE ROW ACCESS POLICY tenant_isolation AS (tenant_id UUID) RETURNS BOOLEAN ->
     CASE
       WHEN CURRENT_ROLE() = 'INTERNAL_ANALYTICS' THEN TRUE  -- Internal team sees all
       ELSE tenant_id = CURRENT_SESSION()::VARIANT:tenant_id::UUID  -- Tenant sees only their data
     END;
   
   ALTER TABLE orders ADD ROW ACCESS POLICY tenant_isolation ON (tenant_id);
   ```

3. **Tenant-specific pipelines:**

   ```python
   # Airflow: dynamic DAG per tenant
   for tenant in get_active_tenants():
       dag = create_tenant_dag(
           dag_id=f"pipeline_{tenant.id}",
           schedule=tenant.schedule,
           config={
               'tenant_id': tenant.id,
               'source_db': tenant.source_connection,
               'warehouse_size': tenant.tier_warehouse_size,  # Small/Medium/Large based on plan
           }
       )
   ```

4. **Cross-tenant analytics (internal BI):**

   ```sql
   -- Internal analytics role sees all tenants
   GRANT ROLE INTERNAL_ANALYTICS TO USER bi_analyst;
   
   -- Aggregate metrics across tenants
   SELECT 
     tenant_id, 
     COUNT(DISTINCT customer_id) AS customers,
     SUM(amount) AS revenue,
     AVG(amount) AS avg_order_value
   FROM orders
   GROUP BY tenant_id;
   ```

5. **Tenant data export (for enterprise customers):**

   ```python
   # Enterprise customers can export their data
   @api.route('/export')
   def export_tenant_data(tenant_id):
       data = query(f"SELECT * FROM orders WHERE tenant_id = '{tenant_id}'")
       write_to_s3(data, f"exports/{tenant_id}/{date}/orders.parquet")
       return signed_url(f"exports/{tenant_id}/{date}/orders.parquet")
   ```

---

### Q5. Your company's data platform costs $500K/year on Snowflake. The CFO asks you to reduce costs by 40%. How do you approach this?

**Answer:**

**Step 1 — Understand current spend breakdown:**
```sql
-- Credit usage by warehouse
SELECT warehouse_name, 
       SUM(credits_used) AS total_credits,
       SUM(credits_used) * 3.00 AS estimated_cost_usd  -- Enterprise: $3/credit
FROM SNOWFLAKE.ACCOUNT_USAGE.WAREHOUSE_METERING_HISTORY
WHERE start_time > DATEADD(month, -3, CURRENT_TIMESTAMP)
GROUP BY 1 ORDER BY 2 DESC;

-- Storage costs
SELECT ROUND(AVG(storage_bytes + stage_bytes + failsafe_bytes) / POWER(1024, 4), 2) AS avg_tb,
       ROUND(AVG(storage_bytes + stage_bytes + failsafe_bytes) / POWER(1024, 4) * 23, 2) AS monthly_cost_usd
FROM SNOWFLAKE.ACCOUNT_USAGE.STORAGE_USAGE
WHERE usage_date > DATEADD(month, -1, CURRENT_TIMESTAMP);
```

**Step 2 — Quick wins (20-30% reduction):**

1. **Warehouse auto-suspend:**

   ```sql
   -- Set aggressive auto-suspend (1 minute for dev, 5 minutes for prod)
   ALTER WAREHOUSE dev_wh SET AUTO_SUSPEND = 60;
   ALTER WAREHOUSE prod_wh SET AUTO_SUSPEND = 300;
   ALTER WAREHOUSE analyst_wh SET AUTO_SUSPEND = 120;
   ```

2. **Right-size warehouses:**

   ```sql
   -- Find over-provisioned warehouses
   SELECT warehouse_name, warehouse_size,
          AVG(avg_running_queries) AS avg_concurrent_queries,
          AVG(avg_queued_queries) AS avg_queue_depth
   FROM SNOWFLAKE.ACCOUNT_USAGE.WAREHOUSE_LOAD_HISTORY
   WHERE start_time > DATEADD(month, -1, CURRENT_TIMESTAMP)
   GROUP BY 1, 2;
   -- If avg_concurrent_queries < 2 and warehouse is XLARGE, downsize to MEDIUM
   ```

3. **Kill long-running queries:**

   ```sql
   -- Find expensive queries
   SELECT query_id, user_name, warehouse_name, 
          total_elapsed_time/1000 AS seconds,
          credits_used_cloud_services
   FROM SNOWFLAKE.ACCOUNT_USAGE.QUERY_HISTORY
   WHERE start_time > DATEADD(day, -7, CURRENT_TIMESTAMP)
   ORDER BY credits_used_cloud_services DESC LIMIT 20;
   
   -- Set query timeout
   ALTER WAREHOUSE analyst_wh SET STATEMENT_TIMEOUT_IN_SECONDS = 900;
   ```

4. **Use resource monitors:**

   ```sql
   CREATE RESOURCE MONITOR monthly_limit WITH
     CREDIT_QUOTA = 10000
     FREQUENCY = MONTHLY
     START_TIMESTAMP = IMMEDIATELY
     TRIGGERS 
       ON 75 PERCENT DO NOTIFY
       ON 90 PERCENT DO NOTIFY
       ON 100 PERCENT DO SUSPEND;
   ```

**Step 3 — Medium-term optimization (additional 10-15%):**

5. **Clustering optimization:** Cluster large tables on frequently filtered columns to reduce scan volume.

6. **Materialized views** for expensive repeated queries.

7. **Switch to dbt incremental models** instead of full refreshes:

   ```sql
   {{ config(materialized='incremental', unique_key='order_id') }}
   SELECT * FROM source WHERE updated_at > (SELECT MAX(updated_at) FROM {{ this }})
   ```

8. **Delete unused data:** Based on usage analysis (see Week 7 Q28), delete tables nobody queries.

9. **Negotiate contract:** At $500K/year, you have leverage. Negotiate a committed-use discount (typically 20-30% off on-demand pricing).

---

### Q6. You need to design a data platform that handles both real-time and batch processing. Instead of maintaining separate Lambda architecture stacks, how do you implement a Kappa or unified architecture?

**Answer:**

**Lambda architecture problems:**
- Two codepaths (batch + stream) for the same logic → bugs, drift, double maintenance.
- Batch layer rewrites same data that streaming already processed.
- Complex operations.

**Kappa architecture — single processing layer:**

```
Sources → Kafka (unified ingestion) → Flink (single processing engine) → Sink (data warehouse + serving layer)
```

**Implementation:**

1. **Kafka as the unified source of truth:**

   ```python
   # All data enters through Kafka — batch and real-time
   # Batch files: use Kafka Connect to ingest from S3/databases
   # Real-time events: applications produce directly to Kafka
   
   # Kafka topic with long retention (reprocessing capability)
   kafka-topics --create --topic orders \
     --replication-factor 3 \
     --partitions 24 \
     --config retention.ms=604800000  # 7 days (or longer for reprocessing)
   ```

2. **Flink processes everything:**

   ```sql
   -- Real-time aggregation (same code handles both real-time and historical)
   CREATE TABLE order_metrics (
     window_start TIMESTAMP,
     category STRING,
     order_count BIGINT,
     revenue DECIMAL(12,2)
   ) WITH ('connector' = 'jdbc', 'url' = 'jdbc:postgresql://...');
   
   INSERT INTO order_metrics
   SELECT 
     TUMBLE_START(event_time, INTERVAL '1' MINUTE) AS window_start,
     category,
     COUNT(*) AS order_count,
     SUM(amount) AS revenue
   FROM kafka_orders
   GROUP BY TUMBLE(event_time, INTERVAL '1' MINUTE), category;
   ```

3. **Reprocessing = replay Kafka topic:**

   ```python
   # Need to reprocess with new logic? Reset consumer offset to the beginning.
   # Flink reprocesses all events through the new code.
   # No separate batch job needed.
   
   # Or use Flink savepoints for version upgrades:
   flink savepoint <job-id>  # Save processing state
   flink run --fromSavepoint <path> new-job.jar  # Resume with new code
   ```

**Practical hybrid (most companies use):**

```
Real-time path: Kafka → Flink → ClickHouse (sub-second queries, last 24h)
Batch path:     Kafka → S3 (Delta Lake) → dbt → Snowflake (historical analytics)
```

Why not pure Kappa? Because:
- Complex transformations (multi-table joins, ML features) are easier in batch (dbt/Spark).
- Snowflake/BigQuery are better for ad-hoc analytics than streaming sinks.
- Cost: Flink running 24/7 for historical analysis is more expensive than a batch job.

**Key insight:** Use streaming for time-sensitive metrics (last hour, real-time dashboards). Use batch for complex analytics (month-over-month, cohort analysis, ML). Share the same Kafka source.

---

### Q7. A startup asks you to design their data platform from scratch. They have 3 engineers, 10GB of data, and expect to grow to 1TB within 2 years. They're currently using CSV files and Python scripts. What do you recommend?

**Answer:**

**Principle: Start simple, scale incrementally. Don't over-engineer.**

**Phase 1 — Now (3 engineers, 10GB):**
```
Sources (PostgreSQL, APIs) 
    │
    ▼
Fivetran / Airbyte (managed ingestion) — $0-300/month
    │
    ▼
BigQuery or Snowflake (warehouse) — ~$50/month at this scale
    │
    ▼
dbt Cloud (transformations) — free tier for 1 developer seat
    │
    ▼
Metabase or Preset (dashboards) — free/open-source
```

**Why this stack:**
- **No infrastructure to manage.** 3 engineers should write SQL, not manage Airflow clusters.
- **Fivetran/Airbyte** handles 80% of common data sources out-of-the-box.
- **dbt Cloud** provides orchestration (no Airflow needed yet), version control, testing.
- **Total cost:** ~$500-1000/month.

**What NOT to do:**
- Don't deploy Airflow, Spark, Kafka, Kubernetes. You don't need them at 10GB.
- Don't build a data lake. A warehouse handles 10GB-1TB easily.
- Don't build custom ETL scripts. Use managed connectors.

**Phase 2 — Growth to 100GB (6-12 months):**
```
Add:
+ Airflow Cloud or Dagster Cloud (for custom pipelines beyond Fivetran)
+ dbt tests and CI/CD (automated quality)
+ Data catalog (dbt docs)
+ Monitoring (dbt Cloud alerts or Elementary)
```

**Phase 3 — Growth to 1TB (12-24 months):**
```
Add (only if needed):
+ S3/GCS data lake (for unstructured data, ML, raw event storage)
+ Spark (if warehouse can't handle processing volume)
+ Kafka (only if real-time streaming is a business requirement)
+ Infrastructure-as-code (Terraform)
```

**Key principle:** Every tool you add has operational cost. At 3 engineers, operational overhead is your biggest enemy. Use managed services until the cost of managed services exceeds the cost of self-hosting + engineering time.

---

### Q8. You're designing an event-driven architecture using the Outbox Pattern. Why not just publish events directly to Kafka from your application? What problem does the Outbox Pattern solve?

**Answer:**

**The problem — dual write inconsistency:**
```python
# Dangerous: dual write
def create_order(order_data):
    db.insert(order_data)     # Step 1: Write to database
    kafka.publish(order_event) # Step 2: Publish to Kafka
    # What if Step 1 succeeds but Step 2 fails?
    # Database has the order, but downstream systems never know about it.
    # What if Step 2 succeeds but Step 1 fails (crash between steps)?
    # Kafka has an event for an order that doesn't exist.
```

**Neither step can be rolled back atomically.** Database transactions don't span Kafka.

**Outbox Pattern solution:**

```python
def create_order(order_data):
    with db.transaction():  # Single atomic transaction
        db.insert("orders", order_data)
        db.insert("outbox", {  # Write event to outbox TABLE (same database!)
            "id": uuid4(),
            "aggregate_type": "order",
            "aggregate_id": order_data["id"],
            "event_type": "OrderCreated",
            "payload": json.dumps(order_data),
            "created_at": now()
        })
    # Both writes succeed or both fail — ACID guarantees
```

```python
# Separate process: Debezium CDC reads the outbox table and publishes to Kafka
# Debezium connector config:
{
    "connector.class": "io.debezium.connector.postgresql.PostgresConnector",
    "table.include.list": "public.outbox",
    "transforms": "outbox",
    "transforms.outbox.type": "io.debezium.transforms.outbox.EventRouter",
    "transforms.outbox.route.topic.replacement": "${routedByValue}",
    "transforms.outbox.table.field.event.key": "aggregate_id",
    "transforms.outbox.table.field.event.type": "event_type"
}
```

**How it works:**
1. Application writes data + event to the same database (atomic).
2. Debezium captures changes from the database WAL (Change Data Capture).
3. Debezium publishes events to Kafka.
4. If Debezium crashes, it resumes from the last WAL position — no events lost.

**Result:** Exactly-once semantics (database write + event publish are atomic). No data inconsistency.

---

### Q9. You're designing a feature store for a machine learning team. They need real-time features (< 10ms latency) for online inference and batch features for training. How do you design this?

**Answer:**

**Architecture — Dual-serving feature store:**

```
Batch Features:                    Real-time Features:
Spark/dbt → Feature Store          Kafka → Flink → Feature Store
(daily computation)                (streaming computation)
    │                                   │
    ├──▶ Offline Store (S3/Delta)       ├──▶ Online Store (Redis/DynamoDB)
    │    (training data)                │    (serving, <10ms)
    │                                   │
    ▼                                   ▼
ML Training (read from offline)    ML Inference API (read from online)
```

**Implementation with Feast:**

1. **Define features:**

   ```python
   # feature_store/features.py
   from feast import Entity, Feature, FeatureView, FileSource
   
   customer = Entity(name="customer_id", value_type=ValueType.STRING)
   
   # Batch features (computed daily by dbt/Spark)
   customer_features = FeatureView(
       name="customer_features",
       entities=[customer],
       ttl=timedelta(days=1),
       schema=[
           Field(name="total_orders_30d", dtype=Int64),
           Field(name="avg_order_value", dtype=Float64),
           Field(name="days_since_last_order", dtype=Int64),
           Field(name="customer_lifetime_value", dtype=Float64),
       ],
       source=SnowflakeSource(
           query="SELECT * FROM gold.ml_customer_features",
           timestamp_field="feature_timestamp"
       ),
   )
   
   # Real-time features (computed by Flink, pushed to online store)
   realtime_features = FeatureView(
       name="customer_realtime",
       entities=[customer],
       ttl=timedelta(minutes=5),
       schema=[
           Field(name="cart_value", dtype=Float64),
           Field(name="page_views_last_5min", dtype=Int64),
           Field(name="items_in_cart", dtype=Int64),
       ],
       source=PushSource(name="realtime_push"),
   )
   ```

2. **Materialize features to online store:**

   ```bash
   # Load batch features from Snowflake → Redis
   feast materialize 2024-03-01 2024-03-15
   ```

3. **Serve features at inference time:**

   ```python
   # ML inference API — <10ms feature retrieval
   @app.route('/predict')
   def predict(customer_id):
       # Get features from online store (Redis)
       features = store.get_online_features(
           features=["customer_features:total_orders_30d", 
                     "customer_features:avg_order_value",
                     "customer_realtime:cart_value"],
           entity_rows=[{"customer_id": customer_id}]
       ).to_dict()
       
       prediction = model.predict(features)
       return {"score": prediction}
   ```

4. **Training with point-in-time correctness:**

   ```python
   # Get historical features for training (prevents data leakage)
   training_data = store.get_historical_features(
       entity_df=training_events,  # DataFrame with customer_id + event_timestamp
       features=["customer_features:total_orders_30d", "customer_features:avg_order_value"],
   ).to_df()
   
   # Feast ensures features are as of event_timestamp — no future data leak
   ```

**Online store comparison:**
- **Redis:** <1ms latency, expensive at scale ($$$), great for <10M entities.
- **DynamoDB:** <5ms latency, auto-scales, cost-effective for 10M-1B entities.
- **Bigtable:** <5ms latency, best for massive scale (Google ecosystem).

---

### Q10. Your data platform has grown organically. You have 20 Airflow DAGs, 300 dbt models, 50 Spark jobs, and 100 Python scripts in various repos. It's become unmaintainable. How do you refactor into a clean architecture?

**Answer:**

**Step 1 — Audit the current state:**
```python
# Map all data flows
audit = {
    'airflow_dags': list_dags(),         # 20 DAGs
    'dbt_models': list_dbt_models(),     # 300 models
    'spark_jobs': list_spark_scripts(),   # 50 jobs
    'python_scripts': find_scripts(),    # 100 scripts
    'data_flows': trace_all_lineage(),   # Source → Sink mappings
    'duplicates': find_duplicate_logic(), # Same transformation in multiple places
    'unused': find_unused_assets(),       # Scripts/models nobody uses
}
```

**Step 2 — Consolidate into a monorepo (or well-organized multi-repo):**
```
data-platform/
├── dbt/                          # ALL SQL transformations here
│   ├── models/
│   │   ├── staging/              # Source-aligned (1:1 with sources)
│   │   ├── intermediate/         # Business logic
│   │   └── marts/                # Consumer-facing
│   ├── macros/                   # Shared SQL logic
│   └── tests/
├── airflow/
│   ├── dags/                     # Orchestration ONLY (no transformation logic)
│   └── plugins/
├── spark/
│   ├── jobs/                     # Only for what dbt can't do (ML, unstructured data)
│   └── tests/
├── terraform/                    # Infrastructure
├── .github/workflows/            # CI/CD
├── docs/                         # Architecture docs
└── Makefile                      # Common commands
```

**Step 3 — Migration rules:**

1. **SQL transformations → dbt (not Python/Spark):**

   ```
   Before: 50 Python scripts doing SQL transformations
   After: 50 dbt models (testable, documented, lineage-tracked)
   ```

2. **Airflow = orchestration only:**

   ```python
   # Bad: transformation logic in Airflow
   @task
   def transform_orders():
       df = pd.read_sql("SELECT * FROM raw_orders")
       df['amount_usd'] = df['amount'] * df['exchange_rate']
       df.to_sql("silver_orders", engine)
   
   # Good: Airflow triggers dbt
   @task
   def transform_orders():
       subprocess.run(["dbt", "run", "--select", "stg_orders+"])
   ```

3. **Spark = big data only:**
   Only use Spark for:
   - Data > 100GB that dbt/warehouse can't handle performantly.
   - Unstructured data (images, logs, text).
   - ML feature engineering that requires Python libraries.

**Step 4 — Gradual migration:**
- Migrate 5-10 scripts per sprint.
- Run old and new in parallel, compare outputs.
- Delete old scripts after validation.
- Target: 80% reduction in code surface area within 6 months.

---

### Q11. You need to implement Change Data Capture (CDC) for 50 PostgreSQL tables feeding into your data lakehouse. Debezium captures changes, but some tables have 100K updates/minute. How do you handle this at scale?

**Answer:**

**Architecture for high-volume CDC:**

```
PostgreSQL → Debezium → Kafka → Spark Streaming → S3 (Delta Lake)
```

**Challenges and solutions:**

1. **WAL growth on PostgreSQL:**

   ```
   100K updates/min × 50 tables = 5M WAL events/minute
   This can cause:
   - WAL disk space exhaustion
   - Replication slot lag
   ```
   
   **Solution:**

   ```sql
   -- Monitor replication slot lag
   SELECT slot_name, pg_wal_lsn_diff(pg_current_wal_lsn(), restart_lsn) AS lag_bytes
   FROM pg_replication_slots;
   
   -- Set maximum WAL senders and replication slots
   max_wal_senders = 10
   max_replication_slots = 10
   wal_keep_size = '10GB'
   ```

2. **Kafka topic partitioning:**

   ```python
   # Partition by primary key to maintain ordering per entity
   # 50 tables × 24 partitions = 1200 partitions total
   
   # High-volume tables get more partitions
   kafka-topics --create --topic cdc.public.orders --partitions 48
   kafka-topics --create --topic cdc.public.order_items --partitions 48
   kafka-topics --create --topic cdc.public.users --partitions 12  # Lower volume
   ```

3. **Spark Structured Streaming — micro-batch CDC merge:**

   ```python
   # Read from Kafka
   cdc_stream = spark.readStream \
       .format("kafka") \
       .option("kafka.bootstrap.servers", "broker:9092") \
       .option("subscribe", "cdc.public.orders") \
       .option("maxOffsetsPerTrigger", 100000)  # Process 100K events per batch
   
   # Parse Debezium envelope
   parsed = cdc_stream.select(
       from_json(col("value"), debezium_schema).alias("data")
   ).select(
       col("data.after.*"),  # New row values
       col("data.op").alias("operation"),  # c=create, u=update, d=delete
       col("data.source.ts_ms").alias("event_timestamp")
   )
   
   # MERGE into Delta Lake
   def merge_cdc_batch(batch_df, batch_id):
       delta_table = DeltaTable.forPath(spark, "s3://lake/bronze/orders")
       delta_table.alias("target").merge(
           batch_df.alias("source"),
           "target.order_id = source.order_id"
       ).whenMatchedUpdateAll(
           condition="source.operation = 'u'"
       ).whenNotMatchedInsertAll(
           condition="source.operation = 'c'"
       ).whenMatchedDelete(
           condition="source.operation = 'd'"
       ).execute()
   
   parsed.writeStream \
       .foreachBatch(merge_cdc_batch) \
       .option("checkpointLocation", "s3://lake/checkpoints/orders") \
       .trigger(processingTime="30 seconds") \
       .start()
   ```

4. **Handle schema evolution:**

   ```python
   # Debezium + Schema Registry: schemas evolve without breaking consumers
   # Delta Lake: autoMerge handles new columns
   spark.conf.set("spark.databricks.delta.schema.autoMerge.enabled", "true")
   ```

5. **Monitoring:**
   - Debezium lag: `debezium_milliseconds_since_last_event` metric
   - Kafka consumer lag: `kafka_consumer_group_lag`
   - Delta Lake: file compaction (`OPTIMIZE`) to prevent small file problem from frequent writes.

---

### Q12. You're asked in a system design interview: "Design a data platform for Uber that handles ride data — 10 million rides/day, real-time pricing, driver matching, and historical analytics." Walk through your design.

**Answer:**

**Requirements clarification:**
- 10M rides/day = ~115 rides/sec average, ~500 rides/sec peak.
- Real-time: Dynamic pricing, driver matching (< 100ms latency).
- Near-real-time: Operational dashboards (< 5 second latency).
- Batch: Historical analytics, ML model training, financial reporting (minutes to hours).

**Architecture:**

```
                    ┌─────────────────────────────────────────┐
                    │         Event Sources                     │
                    │  Rider App  Driver App  Payment Service   │
                    └────────────┬──────────────────────────────┘
                                 │
                                 ▼
                    ┌────────────────────────┐
                    │  Apache Kafka           │
                    │  Topics: rides, pricing,│
                    │  locations, payments    │
                    │  (500+ events/sec)      │
                    └───────┬────────┬────────┘
                            │        │
                ┌───────────┘        └───────────┐
                ▼                                ▼
    ┌─────────────────────┐        ┌─────────────────────┐
    │  Flink (Real-time)   │        │  Spark (Batch)       │
    │  - Dynamic pricing   │        │  - Daily aggregation │
    │  - Surge detection   │        │  - ML feature comp   │
    │  - ETA calculation   │        │  - Financial reports │
    └────────┬────────────┘        └────────┬────────────┘
             │                               │
    ┌────────┴─────┐              ┌──────────┴──────────┐
    │ Redis        │              │ S3 (Delta Lake)      │
    │ (Online      │              │ (Data Lakehouse)     │
    │  serving)    │              │ Bronze/Silver/Gold   │
    └──────────────┘              └──────────┬──────────┘
                                             │
                                    ┌────────┴─────────┐
                                    │ Snowflake/Presto  │
                                    │ (Ad-hoc analytics)│
                                    └──────────────────┘
```

**Real-time pricing pipeline:**
```python
# Flink job: compute dynamic pricing
class SurgePricingFunction(ProcessWindowFunction):
    def process(self, key, context, elements):
        zone_id = key
        ride_requests = len(elements)
        available_drivers = get_driver_count(zone_id)  # From Redis
        
        supply_demand_ratio = available_drivers / max(ride_requests, 1)
        
        if supply_demand_ratio < 0.3:
            surge_multiplier = 2.5
        elif supply_demand_ratio < 0.6:
            surge_multiplier = 1.5
        else:
            surge_multiplier = 1.0
        
        # Write to Redis for <10ms serving
        redis.set(f"surge:{zone_id}", surge_multiplier, ex=300)
```

**Data lakehouse layers:**
```
Bronze: Raw events (rides, locations, payments) — Parquet, partitioned by date
Silver: Cleaned + enriched (join ride with payment, geocode locations)
Gold: Business metrics (daily rides by city, revenue by product, driver utilization)
```

**Scale considerations:**
- Kafka: 24+ partitions per topic, 3-node cluster minimum, rack-aware replication.
- Flink: Checkpoint to S3 every 30 seconds, exactly-once processing.
- S3: ~1TB/day raw events. Partition by date + city. OPTIMIZE hourly.
- Redis: Cluster mode, 3 primaries + 3 replicas, ~50GB for real-time features.

---

### Q13. Your data team wants to implement CQRS (Command Query Responsibility Segregation) for the analytics platform. Explain when this makes sense and how you'd implement it.

**Answer:**

**When CQRS makes sense:**
- Write patterns and read patterns are fundamentally different.
- Writes are transactional (OLTP), reads are analytical (OLAP).
- You need different data models for different query patterns.
- Read scale and write scale need to scale independently.

**Implementation:**

```
Command Side (Write):                Query Side (Read):
┌─────────────────┐                  ┌─────────────────────┐
│ Application      │                  │ Analytics Queries    │
│ (Create Order)   │                  │ (Dashboard, Reports) │
└────────┬────────┘                  └──────────┬──────────┘
         │                                      │
         ▼                                      ▼
┌─────────────────┐    CDC/Events    ┌─────────────────────┐
│ PostgreSQL       │ ──────────────▶ │ Snowflake            │
│ (Normalized,     │                  │ (Denormalized,       │
│  3NF, OLTP)      │                  │  Star Schema, OLAP)  │
│                   │                  │                      │
│ tables: orders,   │                  │ tables: fct_orders,  │
│ order_items,      │                  │ dim_customers,       │
│ customers,        │                  │ dim_products         │
│ products          │                  │                      │
└─────────────────┘                  └─────────────────────┘
```

**Data flow:**
1. **Commands (writes)** go to PostgreSQL (normalized, optimized for transactions).
2. **CDC (Debezium)** captures changes and publishes to Kafka.
3. **dbt** transforms normalized data into denormalized analytical models.
4. **Queries (reads)** hit Snowflake (denormalized, optimized for analytics).

**Benefits:**
- Write model: 3NF, minimal redundancy, fast transactions.
- Read model: star schema, pre-joined, fast analytical queries.
- Each side scales independently.
- Read model can have multiple versions (one for dashboards, one for ML, one for compliance).

**Eventual consistency trade-off:**
The read model is eventually consistent with the write model (typically seconds to minutes lag). This is acceptable for analytics but NOT for real-time transactional reads (e.g., "show me my order status" → read from PostgreSQL, not Snowflake).

---

### Q14. You're building a data platform for a healthcare company. Besides HIPAA compliance, you need to handle data from 50 different hospital systems, each with different EMR formats (Epic, Cerner, Allscripts). How do you standardize this?

**Answer:**

**Architecture — canonical data model with adapters:**

```
Hospital A (Epic HL7) ─┐
Hospital B (Cerner FHIR)┼──▶ Source Adapters ──▶ Canonical Model ──▶ Analytics
Hospital C (CSV exports)─┘         │
                                   ▼
                           ┌──────────────┐
                           │  Bronze: Raw  │
                           │  (as-is from  │
                           │   each source)│
                           └──────┬───────┘
                                  ▼
                           ┌──────────────┐
                           │ Silver:       │
                           │ Standardized  │
                           │ (FHIR R4      │
                           │  canonical)   │
                           └──────┬───────┘
                                  ▼
                           ┌──────────────┐
                           │ Gold:         │
                           │ Analytics     │
                           │ (Star schema) │
                           └──────────────┘
```

**Source adapters (one per EMR format):**

```python
# adapters/epic_adapter.py
class EpicAdapter:
    def standardize_patient(self, raw_record):
        return {
            'patient_id': generate_master_id(raw_record['MRN'], source='epic_hospital_a'),
            'first_name': raw_record['PatientName']['Given'],
            'last_name': raw_record['PatientName']['Family'],
            'date_of_birth': parse_date(raw_record['BirthDate'], format='YYYYMMDD'),
            'gender': map_gender(raw_record['Sex'], source='epic'),
            'source_system': 'epic_hospital_a',
            'source_id': raw_record['MRN']
        }

# adapters/cerner_adapter.py
class CernerAdapter:
    def standardize_patient(self, raw_record):
        return {
            'patient_id': generate_master_id(raw_record['person_id'], source='cerner_hospital_b'),
            'first_name': raw_record['name_first'],
            'last_name': raw_record['name_last'],
            'date_of_birth': parse_date(raw_record['birth_dt_tm'], format='MM/DD/YYYY'),
            'gender': map_gender(raw_record['sex_cd'], source='cerner'),
            'source_system': 'cerner_hospital_b',
            'source_id': raw_record['person_id']
        }
```

**Canonical model (FHIR R4-based):**
```sql
-- Silver layer: standardized patient table
CREATE TABLE silver.patients (
    patient_id UUID,          -- Master Patient Index (MPI)
    source_system VARCHAR,    -- Which hospital/EMR
    source_patient_id VARCHAR,-- Original ID in source system
    first_name VARCHAR,
    last_name VARCHAR,
    date_of_birth DATE,
    gender VARCHAR,           -- 'male', 'female', 'other', 'unknown' (FHIR standard)
    race VARCHAR,             -- OMB race categories
    ethnicity VARCHAR,
    primary_language VARCHAR,
    address VARIANT,          -- Structured address (FHIR Address type)
    loaded_at TIMESTAMP,
    source_hash VARCHAR       -- For CDC/change detection
);
```

**Master Patient Index (MPI) — cross-hospital patient matching:**
```python
# Match patients across hospitals (same person, different MRNs)
def match_patients(patient_a, patient_b):
    score = 0
    if patient_a['last_name'] == patient_b['last_name']: score += 30
    if patient_a['date_of_birth'] == patient_b['date_of_birth']: score += 30
    if patient_a['ssn_last4'] == patient_b['ssn_last4']: score += 25
    if fuzzy_match(patient_a['first_name'], patient_b['first_name']) > 0.8: score += 15
    return score >= 80  # Threshold for match
```

**HIPAA compliance:**
- All data encrypted at rest (KMS) and in transit (TLS).
- Row-level security by hospital (Hospital A staff can only see Hospital A patients).
- PHI access logging (who accessed what patient data, when).
- BAA (Business Associate Agreement) with every cloud provider.

---

### Q15. You need to implement capacity planning for your data platform. How do you forecast future resource needs and prevent outages?

**Answer:**

**Data collection — track resource usage over time:**

```sql
-- Snowflake: weekly credit trend
SELECT 
    DATE_TRUNC('week', start_time) AS week,
    SUM(credits_used) AS credits,
    SUM(credits_used) * 3.0 AS cost_usd
FROM SNOWFLAKE.ACCOUNT_USAGE.WAREHOUSE_METERING_HISTORY
WHERE start_time > DATEADD(month, -6, CURRENT_TIMESTAMP)
GROUP BY 1 ORDER BY 1;

-- S3: monthly storage growth
SELECT 
    DATE_TRUNC('month', usage_date) AS month,
    MAX(storage_bytes) / POWER(1024, 4) AS storage_tb
FROM SNOWFLAKE.ACCOUNT_USAGE.STORAGE_USAGE
WHERE usage_date > DATEADD(month, -6, CURRENT_TIMESTAMP)
GROUP BY 1 ORDER BY 1;

-- Kafka: partition lag trend
# prometheus query: kafka_consumer_group_lag{group="data-platform"}
```

**Forecasting model:**

```python
import numpy as np
from sklearn.linear_model import LinearRegression

# Simple linear growth forecast
def forecast_resource(historical_data, months_ahead=6):
    X = np.arange(len(historical_data)).reshape(-1, 1)
    y = np.array(historical_data)
    
    model = LinearRegression().fit(X, y)
    future_X = np.arange(len(historical_data), len(historical_data) + months_ahead).reshape(-1, 1)
    forecast = model.predict(future_X)
    
    return forecast

# Example: Storage growing 2TB/month
# Current: 20TB, Forecast in 6 months: 32TB
# If storage limit is 50TB, we have ~15 months before capacity issue
```

**Capacity planning dashboard:**

| Resource | Current | Monthly Growth | 80% Capacity | Time to 80% |
|----------|---------|---------------|--------------|-------------|
| S3 Storage | 20TB | +2TB/month | 50TB limit | 15 months |
| Snowflake Credits | 8K/month | +500/month | 15K budget | 14 months |
| Kafka Throughput | 50K/sec | +5K/month | 100K/sec | 10 months |
| Airflow Tasks | 500/day | +50/month | 1000/day | 10 months |
| RDS Storage | 200GB | +20GB/month | 500GB | 15 months |

**Proactive actions:**
1. **Alert at 70% capacity** — start planning upgrades.
2. **Alert at 85% capacity** — implement upgrades.
3. **Budget planning:** Include 6-month forecast in quarterly budget reviews.
4. **Architecture reviews:** When a resource approaches 80% capacity, evaluate if the current architecture is the right fit or if a redesign is more cost-effective than scaling.

---

### Q16. Your data platform serves 200 analysts. Query performance has degraded significantly — queries that took 5 seconds now take 2 minutes. How do you diagnose and fix this?

**Answer:**

**Diagnosis framework:**

1. **Is it affecting all users or specific ones?**

   ```sql
   -- Query performance by user
   SELECT user_name, 
          AVG(total_elapsed_time)/1000 AS avg_seconds,
          COUNT(*) AS query_count
   FROM SNOWFLAKE.ACCOUNT_USAGE.QUERY_HISTORY
   WHERE start_time > DATEADD(hour, -4, CURRENT_TIMESTAMP)
   GROUP BY 1 ORDER BY 2 DESC;
   ```

2. **Is the warehouse queuing queries?**

   ```sql
   -- Check if queries are waiting for compute
   SELECT warehouse_name,
          AVG(queued_provisioning_time)/1000 AS avg_queue_seconds,
          AVG(queued_overload_time)/1000 AS avg_overload_queue_seconds
   FROM SNOWFLAKE.ACCOUNT_USAGE.QUERY_HISTORY
   WHERE start_time > DATEADD(hour, -4, CURRENT_TIMESTAMP)
   GROUP BY 1;
   -- If avg_overload_queue_seconds > 0: warehouse is overloaded
   ```

3. **Are specific queries causing the issue?**

   ```sql
   -- Top 10 most expensive queries
   SELECT query_id, user_name, query_text, 
          total_elapsed_time/1000 AS seconds,
          bytes_scanned/POWER(1024,3) AS gb_scanned,
          partitions_scanned, partitions_total
   FROM SNOWFLAKE.ACCOUNT_USAGE.QUERY_HISTORY
   WHERE start_time > DATEADD(hour, -4, CURRENT_TIMESTAMP)
   ORDER BY bytes_scanned DESC LIMIT 10;
   ```

**Common causes and fixes:**

| Cause | Symptom | Fix |
|-------|---------|-----|
| Warehouse overloaded | High queue time | Scale up warehouse OR use multi-cluster warehouse |
| Full table scans | High partitions_scanned/total ratio | Add clustering keys, optimize WHERE clauses |
| One bad query consuming all resources | One query running for hours | Kill it: `SELECT SYSTEM$CANCEL_ALL_QUERIES()` |
| Concurrent query explosion | 200 analysts running at 9 AM | Separate warehouses by team: `analyst_wh`, `etl_wh` |
| Table not clustered after data growth | Scan 100% partitions | `ALTER TABLE orders CLUSTER BY (order_date)` |
| Missing materialized views | Repeated expensive aggregations | Create materialized view for common queries |

**Quick fix for the acute issue:**
```sql
-- 1. Scale up the warehouse temporarily
ALTER WAREHOUSE analyst_wh SET WAREHOUSE_SIZE = 'XLARGE';

-- 2. Enable multi-cluster (auto-scale)
ALTER WAREHOUSE analyst_wh SET MIN_CLUSTER_COUNT = 1 MAX_CLUSTER_COUNT = 5
    SCALING_POLICY = 'ECONOMY';

-- 3. Kill any runaway queries
SELECT SYSTEM$CANCEL_ALL_QUERIES('analyst_wh');
```

---

### Q17. You're designing a data archival strategy. You have 500TB of data, but only 50TB is "hot" (queried regularly). How do you architect tiered storage?

**Answer:**

**Storage tiers:**

| Tier | Data Age | Access Pattern | Storage | Cost/TB/month |
|------|----------|---------------|---------|---------------|
| Hot | 0-30 days | Frequent queries | Snowflake / S3 Standard | $23 (S3) + compute |
| Warm | 30-180 days | Occasional queries | S3 Standard-IA | $12.50 |
| Cold | 180 days-3 years | Rare (compliance) | S3 Glacier Instant | $4 |
| Archive | 3+ years | Almost never (legal hold) | S3 Glacier Deep Archive | $1 |

**Implementation:**

1. **S3 Lifecycle policies (automatic):**

   ```hcl
   resource "aws_s3_bucket_lifecycle_configuration" "data_lake" {
     bucket = aws_s3_bucket.data_lake.id
     
     rule {
       id     = "hot-to-warm"
       status = "Enabled"
       filter { prefix = "silver/" }
       transition {
         days          = 30
         storage_class = "STANDARD_IA"
       }
     }
     
     rule {
       id     = "warm-to-cold"
       status = "Enabled"
       filter { prefix = "silver/" }
       transition {
         days          = 180
         storage_class = "GLACIER_IR"  # Instant retrieval
       }
     }
     
     rule {
       id     = "cold-to-archive"
       status = "Enabled"
       filter { prefix = "bronze/" }
       transition {
         days          = 365
         storage_class = "DEEP_ARCHIVE"
       }
     }
   }
   ```

2. **Snowflake data lifecycle:**

   ```sql
   -- Move old data out of Snowflake to external tables (S3)
   -- Keep last 90 days in native Snowflake tables (fast queries)
   -- Older data: external tables on S3 (slower but much cheaper)
   
   CREATE EXTERNAL TABLE archive_orders
     WITH LOCATION = @s3_archive_stage/orders/
     FILE_FORMAT = (TYPE = PARQUET);
   
   -- Union view for seamless access
   CREATE VIEW all_orders AS
   SELECT * FROM native_orders  -- Last 90 days (fast)
   UNION ALL
   SELECT * FROM archive_orders WHERE order_date < DATEADD(day, -90, CURRENT_DATE);
   ```

3. **Automated archival pipeline:**

   ```python
   @dag(schedule='0 2 1 * *')  # Monthly
   def archive_old_data():
       @task
       def move_to_archive(table_name, retention_days):
           cutoff = datetime.now() - timedelta(days=retention_days)
           
           # Export from Snowflake to S3
           snowflake.execute(f"""
               COPY INTO @s3_archive_stage/{table_name}/
               FROM (SELECT * FROM {table_name} WHERE created_at < '{cutoff}')
               FILE_FORMAT = (TYPE = PARQUET)
           """)
           
           # Delete from Snowflake
           snowflake.execute(f"DELETE FROM {table_name} WHERE created_at < '{cutoff}'")
           
           log(f"Archived {table_name} data older than {cutoff}")
   ```

**Cost savings calculation:**
- 450TB on S3 Standard: $10,350/month
- With lifecycle: 50TB Standard ($1,150) + 150TB Standard-IA ($1,875) + 200TB Glacier IR ($800) + 50TB Deep Archive ($50) = **$3,875/month**
- **Savings: $6,475/month (~63% reduction)**

---

### Q18. Your company wants to implement Data Mesh. The CEO is excited, but the CTO is skeptical. Present the case for and against, and your recommendation.

**Answer:**

**Case FOR Data Mesh:**

1. **Current pain:** Centralized data team is a bottleneck. 50 data requests in the backlog. Domain teams wait weeks for data pipelines. The centralized team doesn't understand domain-specific business logic.

2. **Data Mesh principles:**
   - **Domain ownership:** Sales team owns sales data, knows the business rules.
   - **Data as a product:** Each domain publishes data products with SLAs, documentation, quality guarantees.
   - **Self-serve platform:** Platform team builds tools; domain teams use them independently.
   - **Federated governance:** Common standards, decentralized execution.

3. **Benefits:**
   - Faster time to value (domain teams build their own pipelines).
   - Better data quality (domain experts understand the data).
   - Scalable organization (add domains without growing central team).

**Case AGAINST Data Mesh:**

1. **Organizational readiness:** Requires each domain team to have data engineering skills. If your domains have 0 data engineers, you're asking business analysts to build pipelines → disaster.

2. **Duplication:** Without strong governance, teams rebuild the same tools independently.

3. **Complexity:** Instead of 1 data platform, you now have 10 mini-platforms. Cross-domain queries become harder.

4. **Cost:** Each domain needs its own infrastructure, tooling, and data engineering headcount. Total cost is higher than centralized.

5. **"You need to be this tall to ride":** Data Mesh works for companies with 50+ data engineers. With 5-10, the overhead of decentralization exceeds the benefit.

**My recommendation:**

| Company Size | Data Team | Recommendation |
|--------------|-----------|---------------|
| < 50 employees | 1-3 engineers | Centralized. One team, one platform. |
| 50-500 | 5-15 engineers | **Hybrid.** Centralized platform, federated domain ownership of models. |
| 500+ | 20+ engineers | Data Mesh (if organizational culture supports it). |

**Hybrid approach (most practical):**
- **Platform team:** Owns infrastructure (Snowflake, Airflow, dbt, CI/CD). Builds self-serve tools.
- **Domain teams:** Own their dbt models and data quality. Use the platform team's tools.
- **Central governance:** Naming conventions, data quality standards, access control policies.
- This gives 80% of Data Mesh benefits with 20% of the organizational complexity.

---

### Q19. You need to design a cost-effective data pipeline for a company that processes 10TB of log data daily but only needs to query the last 7 days for debugging and the last 90 days for trends. How do you optimize costs?

**Answer:**

**Architecture — tiered processing and storage:**

```
Log Sources (10TB/day)
    │
    ▼
Kafka (7-day retention) ──▶ Flink (real-time alerts: error rate, latency spikes)
    │                               │
    ▼                               ▼
S3 Bronze (raw logs)         PagerDuty/Slack (alerts)
    │
    ├──▶ [Hot] Last 7 days: S3 Standard + Athena/Presto (ad-hoc debugging)
    │     ~70TB
    │
    ├──▶ [Warm] 7-90 days: S3 Standard-IA + daily aggregated tables in Snowflake
    │     ~100TB aggregated (10x compression from raw)
    │
    └──▶ [Cold] 90+ days: S3 Glacier + aggregated summaries only
          Delete raw logs after 90 days (unless compliance requires longer)
```

**Cost optimization strategies:**

1. **Don't load raw logs into Snowflake:**

   ```
   Bad: 10TB/day × $23/TB (Snowflake storage) + massive compute = $$$$
   Good: Query raw logs with Athena ($5/TB scanned) — pay only when querying
   ```

2. **Pre-aggregate before storing long-term:**

   ```sql
   -- Daily aggregate: 10TB raw → ~10GB summary
   INSERT INTO log_summaries
   SELECT 
     DATE(timestamp) AS log_date,
     service_name,
     log_level,
     error_code,
     COUNT(*) AS event_count,
     COUNT(DISTINCT user_id) AS affected_users,
     AVG(response_time_ms) AS avg_response_time,
     PERCENTILE_CONT(0.99) WITHIN GROUP (ORDER BY response_time_ms) AS p99_response_time
   FROM raw_logs
   WHERE DATE(timestamp) = CURRENT_DATE - 1
   GROUP BY 1, 2, 3, 4;
   ```

3. **Partition and compress raw logs:**

   ```python
   # Partition by date + service (efficient queries)
   # Use Parquet (10x compression vs JSON)
   # 10TB JSON logs → ~1TB Parquet
   
   df.write \
     .partitionBy("date", "service") \
     .format("parquet") \
     .option("compression", "zstd") \
     .save("s3://logs/bronze/")
   ```

4. **Athena for ad-hoc queries (pay-per-query):**

   ```sql
   -- Only scans the partitions you need
   SELECT * FROM raw_logs 
   WHERE date = '2024-03-15' AND service = 'checkout'
   AND error_code = '500';
   -- Scans ~2GB instead of 10TB → costs $0.01 instead of $50
   ```

**Cost estimate:**
- S3 storage (70TB hot + 100TB warm + Glacier): ~$2,000/month
- Athena queries (20 queries/day × 2GB average): ~$3/month
- Snowflake (aggregated data only): ~$500/month
- Flink (real-time alerting): ~$1,000/month
- **Total: ~$3,500/month** vs. loading everything into Snowflake: ~$30,000/month

---

### Q20. You're building a data pipeline that needs exactly-once semantics — every record must be processed exactly once, no duplicates, no data loss. How do you achieve this across Kafka → Spark → Snowflake?

**Answer:**

**Exactly-once is achieved through the combination of three guarantees:**

1. **Kafka → Spark: At-least-once delivery + idempotent processing:**

   ```python
   # Spark Structured Streaming with checkpointing
   df = spark.readStream \
       .format("kafka") \
       .option("kafka.bootstrap.servers", "broker:9092") \
       .option("subscribe", "orders") \
       .option("startingOffsets", "earliest") \
       .load()
   
   # Checkpoint: tracks exactly which Kafka offsets have been processed
   query = df.writeStream \
       .option("checkpointLocation", "s3://checkpoints/orders/") \
       .foreachBatch(process_batch) \
       .start()
   
   # If Spark crashes and restarts, it resumes from the checkpoint
   # → processes from the last committed offset
   # → may re-process some records (at-least-once)
   ```

2. **Deduplication in processing (at-least-once → exactly-once):**

   ```python
   def process_batch(batch_df, batch_id):
       # Dedup within the batch
       deduped = batch_df.dropDuplicates(["order_id"])
       
       # MERGE into Delta Lake (upsert = idempotent)
       delta_table = DeltaTable.forPath(spark, "s3://lake/silver/orders")
       delta_table.alias("target").merge(
           deduped.alias("source"),
           "target.order_id = source.order_id"
       ).whenMatchedUpdateAll() \
        .whenNotMatchedInsertAll() \
        .execute()
       
       # MERGE is idempotent: processing the same record twice
       # doesn't create duplicates — it just updates the existing row
   ```

3. **Delta Lake → Snowflake: Idempotent loading:**

   ```sql
   -- Snowflake MERGE (idempotent)
   MERGE INTO snowflake.orders AS target
   USING staging_orders AS source
   ON target.order_id = source.order_id
   WHEN MATCHED THEN UPDATE SET *
   WHEN NOT MATCHED THEN INSERT *;
   
   -- Or use Snowpipe with deduplication:
   -- Snowpipe tracks loaded files → won't reload the same file
   ```

**End-to-end exactly-once guarantee:**

```
Kafka (at-least-once delivery)
    │
    ▼
Spark (checkpoint + MERGE = idempotent processing)
    │
    ▼  
Delta Lake (ACID transactions, MERGE = dedup)
    │
    ▼
Snowflake (MERGE = idempotent load)
```

**Key insight:** True exactly-once is impossible in distributed systems. What we implement is **effectively exactly-once** = at-least-once delivery + idempotent processing. Records may be delivered multiple times, but the final result is the same as if each record was processed exactly once.

---

### Q21. Design a real-time recommendation engine's data pipeline. The system needs to serve personalized product recommendations with < 50ms latency, updated with the user's last click within 5 seconds.

**Answer:**

**Architecture:**

```
User Events (clicks, views, purchases)
    │
    ▼
Kafka (user-events topic)
    │
    ├──▶ Flink (real-time feature update)
    │       │
    │       ├──▶ Redis (user feature vectors, <1ms read)
    │       │     {user:123: {last_click: "shoes", clicks_1h: ["shoe_1", "bag_2"], category_affinity: {...}}}
    │       │
    │       └──▶ Feature Store (Feast) online store
    │
    ├──▶ Spark (batch: retrain ML model daily)
    │       │
    │       └──▶ ML Model Registry (MLflow)
    │             │
    │             └──▶ Model Serving (TensorFlow Serving / Triton)
    │
    └──▶ S3 Delta Lake (historical events for training data)

Recommendation API:
1. User requests recommendations (GET /recommend?user_id=123)
2. API reads user features from Redis (<1ms)
3. API calls ML model server with features (<10ms)
4. Model returns ranked product IDs (<20ms)
5. API reads product metadata from cache (<5ms)
6. Return recommendations (<50ms total)
```

**Real-time feature computation (Flink):**
```python
class UserFeatureUpdater(KeyedProcessFunction):
    def process_element(self, event, ctx):
        user_id = event['user_id']
        
        # Update real-time features
        state = self.get_state(user_id)
        state['last_click'] = event['product_id']
        state['last_click_time'] = event['timestamp']
        state['clicks_1h'].append(event['product_id'])
        state['category_counts'][event['category']] += 1
        
        # Compute derived features
        features = {
            'last_click_product': state['last_click'],
            'seconds_since_last_click': (now() - state['last_click_time']).seconds,
            'clicks_last_1h': len(state['clicks_1h']),
            'top_category': max(state['category_counts'], key=state['category_counts'].get),
            'category_diversity': len(set(state['clicks_1h'])) / max(len(state['clicks_1h']), 1),
        }
        
        # Write to Redis (online serving store)
        redis.hset(f"user_features:{user_id}", mapping=features)
        redis.expire(f"user_features:{user_id}", 86400)  # 24h TTL
```

**Batch model retraining (daily):**
```python
# Spark job: prepare training data
training_data = spark.sql("""
    SELECT 
        user_id,
        product_id,
        label,  -- 1=purchased, 0=viewed but not purchased
        -- User features at the time of the event (point-in-time)
        user_features.*,
        -- Product features
        product_features.*
    FROM events e
    JOIN feature_store.user_features_historical uf 
        ON e.user_id = uf.user_id AND e.timestamp BETWEEN uf.valid_from AND uf.valid_to
    JOIN feature_store.product_features pf ON e.product_id = pf.product_id
    WHERE e.date BETWEEN CURRENT_DATE - 30 AND CURRENT_DATE - 1
""")

# Train model
model = train_recommendation_model(training_data)
mlflow.log_model(model, "recommendation-v2")
```

**Latency budget:**
| Component | Latency |
|-----------|---------|
| Redis feature lookup | 1ms |
| Network to model server | 5ms |
| Model inference | 15ms |
| Product metadata lookup | 5ms |
| API overhead | 5ms |
| **Total** | **31ms** (within 50ms budget) |

---

### Q22. You're asked: "How would you migrate from Airflow to Dagster (or Prefect)?" The company has 200 Airflow DAGs in production. What's your migration plan?

**Answer:**

**Phase 0 — Evaluate if migration is justified (2 weeks):**

Before migrating, quantify the pain:
- How many hours/month are spent on Airflow-specific issues?
- What features does Dagster/Prefect offer that Airflow doesn't?
- What's the migration cost vs. living with Airflow?

**Common migration motivations:**
- Better local development experience (Dagster)
- Software-defined assets vs. task-based DAGs (Dagster)
- Better UI for debugging (Dagster/Prefect)
- Native data quality / asset lineage (Dagster)

**Phase 1 — Run both systems in parallel (4-8 weeks):**

1. **Deploy Dagster alongside Airflow:**

   ```
   Airflow (200 DAGs, production) ← continues running
   Dagster (new DAGs, staging) ← new development goes here
   ```

2. **Migrate 5-10 DAGs as a pilot:**

   ```python
   # Airflow DAG
   @dag(schedule='0 6 * * *')
   def daily_orders():
       extract = PythonOperator(task_id='extract', python_callable=extract_orders)
       transform = PythonOperator(task_id='transform', python_callable=transform_orders)
       load = PythonOperator(task_id='load', python_callable=load_orders)
       extract >> transform >> load
   
   # Equivalent Dagster asset
   @asset(
       partitions_def=DailyPartitionsDefinition(start_date="2024-01-01"),
       group_name="orders"
   )
   def orders(context):
       partition_date = context.partition_key
       raw_data = extract_orders(partition_date)
       transformed = transform_orders(raw_data)
       load_orders(transformed)
       return MaterializeResult(metadata={"row_count": len(transformed)})
   ```

3. **Run both in parallel:** Same pipeline runs on both Airflow and Dagster. Compare outputs. If Dagster output matches Airflow, the migration is correct.

**Phase 2 — Migrate in batches (8-16 weeks):**

4. **Priority order:**
   - Batch 1: New development → Dagster (easy, no migration risk).
   - Batch 2: Simple ETL DAGs → Dagster (low complexity).
   - Batch 3: Complex DAGs with sensors, XComs, custom operators → Dagster (high complexity, needs careful testing).
   - Batch 4: Critical production DAGs → Dagster (highest risk, migrate last).

**Phase 3 — Decommission Airflow (4 weeks):**
- After all 200 DAGs are migrated and running on Dagster for 2+ weeks without issues.
- Keep Airflow available (read-only) for 30 days for reference.
- Decommission Airflow infrastructure.

**Risk mitigation:**
- Each migrated DAG runs on both systems for 1 week before switching.
- Rollback: if Dagster has issues, re-enable the Airflow DAG (it's still there).
- Never migrate more than 20% of DAGs per sprint.

---

### Q23. You have a data lakehouse with Delta Lake. Over time, small files have accumulated (100K files of 1MB each instead of 1K files of 100MB). Query performance has degraded 10x. How do you fix this?

**Answer:**

**The small file problem:**
- Delta Lake stores data as Parquet files on S3.
- Each `INSERT` or streaming micro-batch creates new small files.
- S3 has high per-request latency (~50ms per file). Reading 100K files = 5000 seconds of metadata overhead.
- Spark creates 1 task per file. 100K tasks = massive scheduling overhead.

**Fix 1 — OPTIMIZE (compaction):**
```sql
-- Compact small files into larger ones (target: 1GB per file)
OPTIMIZE delta.`s3://lake/silver/orders`;

-- With Z-ordering (also improves query performance for filtered columns)
OPTIMIZE delta.`s3://lake/silver/orders` ZORDER BY (order_date, customer_id);

-- Only compact recent partitions (faster)
OPTIMIZE delta.`s3://lake/silver/orders` WHERE order_date >= '2024-01-01';
```

**Fix 2 — Auto-compaction (prevent future small files):**
```python
# Delta Lake table properties
spark.conf.set("spark.databricks.delta.autoCompact.enabled", "true")
spark.conf.set("spark.databricks.delta.autoCompact.minNumFiles", 50)  # Compact when 50+ small files
spark.conf.set("spark.databricks.delta.optimizeWrite.enabled", "true")  # Coalesce before writing
```

**Fix 3 — VACUUM (clean up old files):**
```sql
-- Remove files no longer referenced by the Delta log
VACUUM delta.`s3://lake/silver/orders` RETAIN 168 HOURS;  -- Keep 7 days for time travel
```

**Fix 4 — Coalesce writes (prevent small files at source):**
```python
# Instead of writing one file per micro-batch:
df.coalesce(10).write.format("delta").save(...)  # Write 10 files instead of 1000

# For streaming:
spark.conf.set("spark.sql.shuffle.partitions", 10)  # Reduce output files
```

**Fix 5 — Partition strategy review:**
```python
# Over-partitioning creates many tiny directories
# Bad: partitioned by customer_id (1M customers = 1M directories)
# Good: partitioned by date (365 directories per year)

# If already over-partitioned, repartition:
df.repartition("order_date").write.format("delta").mode("overwrite").save(...)
```

**Automated maintenance schedule:**
```python
@dag(schedule='0 4 * * *')  # Daily at 4 AM
def delta_maintenance():
    @task
    def optimize_tables():
        for table in ['silver.orders', 'silver.events', 'gold.fct_revenue']:
            spark.sql(f"OPTIMIZE delta.`s3://lake/{table}` WHERE date >= current_date - 7")
    
    @task
    def vacuum_tables():
        for table in ['silver.orders', 'silver.events', 'gold.fct_revenue']:
            spark.sql(f"VACUUM delta.`s3://lake/{table}` RETAIN 168 HOURS")
```

---

### Q24. Your company is evaluating three data lakehouse formats: Delta Lake, Apache Iceberg, and Apache Hudi. When do you choose each?

**Answer:**

| Feature | Delta Lake | Apache Iceberg | Apache Hudi |
|---------|-----------|---------------|-------------|
| **Origin** | Databricks | Netflix → Apache | Uber → Apache |
| **Best for** | Databricks ecosystem | Multi-engine, cloud-agnostic | Streaming upserts, CDC |
| **Engine support** | Spark (native), Flink (limited), Trino (connector) | Spark, Flink, Trino, Dremio, Snowflake (native) | Spark (native), Flink (good), Presto |
| **ACID transactions** | ✅ | ✅ | ✅ |
| **Time travel** | ✅ (via Delta log) | ✅ (via snapshot metadata) | ✅ (via timeline) |
| **Schema evolution** | ✅ | ✅ (best) | ✅ |
| **Partition evolution** | Manual repartition | ✅ Hidden partitions (change partitioning without rewriting data) | Manual |
| **Compaction** | OPTIMIZE command | Rewrite data files | Inline compaction |
| **Streaming** | Structured Streaming | Flink (native support) | Best (designed for streaming CDC) |
| **Cloud catalog** | Unity Catalog (Databricks) | AWS Glue, Nessie, Polaris (Snowflake) | AWS Glue |
| **Vendor lock-in** | Tied to Databricks for best experience | Most vendor-neutral | Moderate |

**My recommendation:**

| Scenario | Choice | Why |
|----------|--------|-----|
| Databricks shop | **Delta Lake** | Native integration, best performance, Unity Catalog |
| Multi-engine (Spark + Trino + Flink) | **Apache Iceberg** | Best cross-engine support, hidden partitioning |
| Heavy CDC / streaming upserts | **Apache Hudi** | Designed for incremental upserts, MOR tables |
| Snowflake + data lake | **Apache Iceberg** | Snowflake has native Iceberg support |
| Uncertain / future-proofing | **Apache Iceberg** | Widest ecosystem adoption, most vendor-neutral |

**Industry trend (2024):** Iceberg is winning adoption. Snowflake, AWS, Google, Databricks (with UniForm) all support Iceberg. If starting fresh, Iceberg is the safest bet.

---

### Q25. You're building a data platform for a fintech that processes payments. You need to handle idempotency — the same payment request might be sent multiple times due to network retries. How do you ensure each payment is processed exactly once?

**Answer:**

**Idempotency key pattern:**

1. **Client sends an idempotency key with each request:**

   ```python
   # Client sends:
   POST /api/payments
   {
     "idempotency_key": "pay_abc123",  # Client-generated unique key
     "amount": 50.00,
     "from_account": "ACC001",
     "to_account": "ACC002"
   }
   ```

2. **Server checks before processing:**

   ```python
   def process_payment(request):
       idempotency_key = request['idempotency_key']
       
       # Check if we've already processed this payment
       existing = db.query(
           "SELECT * FROM processed_payments WHERE idempotency_key = :key",
           key=idempotency_key
       )
       
       if existing:
           # Already processed — return the same response (idempotent)
           return existing.response
       
       # Process the payment
       with db.transaction():
           result = execute_transfer(request)
           
           # Record the idempotency key + result
           db.insert("processed_payments", {
               "idempotency_key": idempotency_key,
               "response": result,
               "created_at": now(),
               "expires_at": now() + timedelta(days=7)  # Clean up after 7 days
           })
       
       return result
   ```

3. **Database constraint ensures uniqueness:**

   ```sql
   CREATE TABLE processed_payments (
     idempotency_key VARCHAR PRIMARY KEY,  -- Unique constraint prevents duplicates
     payment_id UUID,
     response JSONB,
     created_at TIMESTAMP,
     expires_at TIMESTAMP
   );
   ```

4. **Race condition handling (concurrent retries):**

   ```sql
   -- Use INSERT ... ON CONFLICT (PostgreSQL)
   INSERT INTO processed_payments (idempotency_key, payment_id, response)
   VALUES (:key, :payment_id, :response)
   ON CONFLICT (idempotency_key) DO NOTHING
   RETURNING *;
   
   -- If RETURNING is empty → concurrent request already inserted → fetch and return that result
   ```

5. **In the data pipeline:**

   ```sql
   -- dbt: dedup payments by idempotency_key
   SELECT DISTINCT ON (idempotency_key)
     payment_id, amount, from_account, to_account, created_at
   FROM bronze.raw_payments
   ORDER BY idempotency_key, created_at ASC  -- Take the first occurrence
   ```

**Kafka + downstream deduplication:**
```python
# Kafka producer: include idempotency_key in the message
producer.send('payments', key=idempotency_key.encode(), value=payment_data)

# Consumer: dedup using Delta Lake MERGE
delta_table.alias("t").merge(
    new_payments.alias("s"),
    "t.idempotency_key = s.idempotency_key"
).whenNotMatchedInsertAll().execute()
# MERGE is idempotent: re-processing the same payment is a no-op
```

---

### Q26. Design a data pipeline for a ride-sharing company that calculates driver earnings in real-time. Drivers should see their earnings update within 30 seconds of completing a ride. The system processes 100K rides/hour.

**Answer:**

**Architecture:**

```
Ride Completed Event → Kafka → Flink → PostgreSQL + Redis → Driver App API
                                          │
                                          └──▶ Daily batch → Snowflake (finance reconciliation)
```

**Flink real-time earnings calculation:**
```python
class DriverEarningsProcessor(KeyedProcessFunction):
    def process_element(self, ride_event, ctx):
        driver_id = ride_event['driver_id']
        
        # Calculate earnings
        base_fare = ride_event['base_fare']
        distance_fare = ride_event['distance_km'] * ride_event['per_km_rate']
        time_fare = ride_event['duration_min'] * ride_event['per_min_rate']
        surge = ride_event.get('surge_multiplier', 1.0)
        tip = ride_event.get('tip', 0)
        
        gross_earning = (base_fare + distance_fare + time_fare) * surge + tip
        platform_fee = gross_earning * 0.25  # 25% platform commission
        net_earning = gross_earning - platform_fee
        
        # Update driver's running total
        earnings_state = self.get_state(driver_id)
        earnings_state['today_total'] += net_earning
        earnings_state['today_rides'] += 1
        earnings_state['last_ride_earning'] = net_earning
        
        # Write to PostgreSQL (source of truth)
        db.execute("""
            INSERT INTO driver_earnings (driver_id, ride_id, gross, net, tip, timestamp)
            VALUES (:driver_id, :ride_id, :gross, :net, :tip, :ts)
        """, driver_id=driver_id, ride_id=ride_event['ride_id'],
             gross=gross_earning, net=net_earning, tip=tip, ts=now())
        
        # Write to Redis (fast serving for driver app)
        redis.hset(f"driver:{driver_id}:today", mapping={
            'total_earnings': earnings_state['today_total'],
            'total_rides': earnings_state['today_rides'],
            'last_ride': net_earning,
            'last_updated': now().isoformat()
        })
        redis.expire(f"driver:{driver_id}:today", 86400)  # Reset daily
```

**Driver App API:**
```python
@app.route('/driver/<driver_id>/earnings')
def get_earnings(driver_id):
    # Read from Redis (<5ms)
    today = redis.hgetall(f"driver:{driver_id}:today")
    weekly = redis.hgetall(f"driver:{driver_id}:weekly")
    
    return {
        'today': {'earnings': today['total_earnings'], 'rides': today['total_rides']},
        'this_week': {'earnings': weekly['total_earnings'], 'rides': weekly['total_rides']},
        'last_ride': {'earning': today['last_ride'], 'updated_at': today['last_updated']}
    }
```

**Daily reconciliation (batch):**
```sql
-- Spark job: reconcile real-time calculations with payment system
SELECT 
    d.driver_id,
    d.date,
    SUM(d.net_earning) AS calculated_total,
    p.payout_amount AS payment_total,
    ABS(SUM(d.net_earning) - p.payout_amount) AS discrepancy
FROM driver_earnings d
JOIN driver_payouts p ON d.driver_id = p.driver_id AND d.date = p.date
GROUP BY d.driver_id, d.date, p.payout_amount
HAVING discrepancy > 0.01;  -- Flag any discrepancy > $0.01
```

**Scale: 100K rides/hour = ~28 events/second.** Flink handles this easily on a 3-node cluster.

---

### Q27. Your data platform has grown to have 1000+ dbt models. CI/CD pipeline takes 2 hours to run. How do you optimize it?

**Answer:**

1. **Slim CI — only build modified models:**

   ```bash
   # Instead of building all 1000 models:
   dbt build --select state:modified+ --defer --state prod-artifacts/
   ```
   `state:modified+` builds only changed models and their downstream dependents.
   `--defer` uses production for unmodified upstream models.
   **Result:** Build 10-50 models instead of 1000.

2. **Cache dbt artifacts:**

   ```yaml
   # GitHub Actions: cache prod artifacts for --defer
   - name: Download production artifacts
     run: aws s3 cp s3://dbt-artifacts/prod/ target/prod-artifacts/ --recursive
   
   - name: dbt build (slim CI)
     run: dbt build --select state:modified+ --defer --state target/prod-artifacts/
   
   - name: Upload artifacts (on main branch merge)
     if: github.ref == 'refs/heads/main'
     run: aws s3 cp target/ s3://dbt-artifacts/prod/ --recursive
   ```

3. **Parallel execution:**

   ```bash
   # dbt runs models in parallel based on the DAG
   dbt run --threads 8  # Run 8 models concurrently (default: 4)
   ```

4. **Split CI into stages:**

   ```yaml
   # Fast checks (2 minutes): lint + compile
   - name: SQL lint
     run: sqlfluff lint dbt/models/ --select state:modified
   
   - name: dbt compile
     run: dbt compile --select state:modified+
   
   # Medium checks (10 minutes): build + test modified models
   - name: dbt build
     run: dbt build --select state:modified+ --defer --state prod-artifacts/
   
   # Slow checks (nightly, not in CI): full build + all tests
   # Run as a scheduled job, not in PR pipeline
   ```

5. **Optimize expensive models:**

   ```sql
   -- Identify slow models
   SELECT model_name, execution_time FROM dbt_results ORDER BY execution_time DESC;
   
   -- Common fixes:
   -- 1. Switch full-refresh to incremental
   {{ config(materialized='incremental', unique_key='id') }}
   
   -- 2. Reduce complexity (break into intermediate models)
   -- 3. Add clustering/partitioning
   -- 4. Use ephemeral models for CTEs that don't need materialization
   {{ config(materialized='ephemeral') }}
   ```

6. **Use Snowflake's XSMALL warehouse for CI** (cheaper) and LARGE for production builds.

---

### Q28. Design a data quality framework that can detect data drift — when the statistical properties of incoming data change significantly from historical patterns.

**Answer:**

**Data drift detection system:**

```python
from scipy import stats
import numpy as np

class DataDriftDetector:
    def __init__(self, reference_window_days=30, significance_level=0.05):
        self.reference_window = reference_window_days
        self.alpha = significance_level
    
    def detect_drift(self, table_name, column_name):
        # Get reference distribution (last 30 days)
        reference = query(f"""
            SELECT {column_name} FROM {table_name}
            WHERE date BETWEEN CURRENT_DATE - {self.reference_window} AND CURRENT_DATE - 1
            TABLESAMPLE (100000 ROWS)
        """)
        
        # Get current distribution (today)
        current = query(f"""
            SELECT {column_name} FROM {table_name}
            WHERE date = CURRENT_DATE
            TABLESAMPLE (100000 ROWS)
        """)
        
        results = {}
        
        # Test 1: Kolmogorov-Smirnov test (distribution shape)
        ks_stat, ks_pvalue = stats.ks_2samp(reference, current)
        results['ks_test'] = {
            'statistic': ks_stat,
            'p_value': ks_pvalue,
            'drifted': ks_pvalue < self.alpha
        }
        
        # Test 2: Population Stability Index (PSI)
        psi = self.calculate_psi(reference, current, bins=10)
        results['psi'] = {
            'value': psi,
            'drifted': psi > 0.2  # PSI > 0.2 = significant drift
        }
        
        # Test 3: Mean shift
        ref_mean, cur_mean = np.mean(reference), np.mean(current)
        mean_shift = abs(cur_mean - ref_mean) / max(np.std(reference), 1e-10)
        results['mean_shift'] = {
            'reference_mean': ref_mean,
            'current_mean': cur_mean,
            'z_score': mean_shift,
            'drifted': mean_shift > 3
        }
        
        # Test 4: Null rate change
        ref_null_rate = sum(1 for x in reference if x is None) / len(reference)
        cur_null_rate = sum(1 for x in current if x is None) / len(current)
        results['null_rate'] = {
            'reference': ref_null_rate,
            'current': cur_null_rate,
            'drifted': abs(cur_null_rate - ref_null_rate) > 0.05
        }
        
        return results
    
    def calculate_psi(self, reference, current, bins=10):
        """Population Stability Index"""
        ref_hist, bin_edges = np.histogram(reference, bins=bins)
        cur_hist, _ = np.histogram(current, bins=bin_edges)
        
        ref_pct = ref_hist / len(reference) + 1e-6
        cur_pct = cur_hist / len(current) + 1e-6
        
        psi = np.sum((cur_pct - ref_pct) * np.log(cur_pct / ref_pct))
        return psi
```

**Categorical drift detection:**
```python
def detect_categorical_drift(table, column):
    ref_dist = query(f"""
        SELECT {column}, COUNT(*) * 1.0 / SUM(COUNT(*)) OVER() AS pct
        FROM {table} WHERE date BETWEEN CURRENT_DATE - 30 AND CURRENT_DATE - 1
        GROUP BY 1
    """)
    
    cur_dist = query(f"""
        SELECT {column}, COUNT(*) * 1.0 / SUM(COUNT(*)) OVER() AS pct
        FROM {table} WHERE date = CURRENT_DATE
        GROUP BY 1
    """)
    
    # Chi-squared test
    chi2, p_value = stats.chisquare(cur_dist['pct'], ref_dist['pct'])
    
    # New categories appearing?
    new_categories = set(cur_dist[column]) - set(ref_dist[column])
    
    return {
        'chi2_test': {'p_value': p_value, 'drifted': p_value < 0.05},
        'new_categories': list(new_categories),
        'disappeared_categories': list(set(ref_dist[column]) - set(cur_dist[column]))
    }
```

**Integration with dbt/Airflow:**
```python
@dag(schedule='0 7 * * *')
def data_drift_monitoring():
    @task
    def check_drift():
        detector = DataDriftDetector()
        
        monitors = [
            ('gold.fct_orders', 'amount'),
            ('gold.fct_orders', 'discount_rate'),
            ('gold.dim_customers', 'age'),
            ('gold.fct_events', 'session_duration'),
        ]
        
        for table, column in monitors:
            results = detector.detect_drift(table, column)
            if any(r['drifted'] for r in results.values()):
                alert(f"Data drift detected: {table}.{column}\n{json.dumps(results, indent=2)}")
```

---

### Q29. You're in a system design interview. "Design a system that processes 1 billion log events per day, with the ability to search any log within 5 seconds." Walk through your design.

**Answer:**

**Scale analysis:**
- 1B events/day = ~11,500 events/sec average, ~50K/sec peak.
- Average log line: 500 bytes → 500GB/day raw, ~50GB compressed.
- Search within 5 seconds across potentially 30 days of data (15TB compressed).

**Architecture:**

```
Log Sources (apps, servers, services)
    │
    ▼
Kafka (ingestion buffer, 50K events/sec)
    │
    ├──▶ Elasticsearch (search engine, last 7 days)
    │       └── 350GB compressed, 3-node cluster
    │
    ├──▶ S3 (long-term storage, 30+ days)
    │       └── Parquet, partitioned by date + service
    │
    └──▶ Flink (real-time aggregation → metrics)
            └── Error rates, latency percentiles → Prometheus/Grafana
```

**Component design:**

1. **Kafka ingestion:**

   ```
   Topics: logs-{service} (one topic per service)
   Partitions: 48 per topic (handle 50K/sec)
   Retention: 3 days (buffer for downstream catch-up)
   Compression: lz4 (fast, good ratio for logs)
   ```

2. **Elasticsearch (hot search, last 7 days):**

   ```json
   // Index template
   {
     "index_patterns": ["logs-*"],
     "settings": {
       "number_of_shards": 12,
       "number_of_replicas": 1,
       "index.codec": "best_compression",
       "index.refresh_interval": "5s"
     },
     "mappings": {
       "properties": {
         "timestamp": {"type": "date"},
         "service": {"type": "keyword"},
         "level": {"type": "keyword"},
         "message": {"type": "text"},
         "trace_id": {"type": "keyword"},
         "user_id": {"type": "keyword"}
       }
     }
   }
   ```
   
   Index lifecycle:

   ```
   Hot (0-1 day): Primary shards on SSD nodes, full indexing
   Warm (1-7 days): Force merge, read-only, cheaper storage
   Delete (7+ days): Data is in S3, remove from ES
   ```

3. **S3 long-term storage (7-30 days):**

   ```python
   # Kafka → Spark Streaming → S3 Parquet
   df.write \
     .partitionBy("date", "service", "hour") \
     .format("parquet") \
     .option("compression", "zstd") \
     .save("s3://logs/")
   
   # Query with Athena (for older logs):
   SELECT * FROM logs 
   WHERE date = '2024-03-01' AND service = 'checkout' AND level = 'ERROR'
   -- Partition pruning: scans ~1GB instead of 500GB
   ```

4. **Search API (unified):**

   ```python
   @app.route('/search')
   def search_logs(query, start_date, end_date, service):
       if (now() - end_date).days <= 7:
           # Search Elasticsearch (fast, <2 seconds)
           return elasticsearch.search(query, start_date, end_date, service)
       else:
           # Search S3 via Athena (slower, <30 seconds)
           return athena.query(query, start_date, end_date, service)
   ```

**Cost estimate (30 days):**
- Kafka (3 brokers, r6g.xlarge): $1,200/month
- Elasticsearch (3 data + 2 master, r6g.2xlarge): $3,000/month
- S3 (1.5TB compressed × 30 days = 45TB): $1,035/month
- Flink (2 task managers): $800/month
- **Total: ~$6,000/month** for 1B events/day with 5-second search

---

### Q30. You're the lead data architect for a company going through a digital transformation. The board asks: "What does a modern data platform look like, and what's the 12-month roadmap to get there?" Present your vision.

**Answer:**

**Target state architecture:**

```
┌──────────────────────────────────────────────────────────────────┐
│                    MODERN DATA PLATFORM                          │
│                                                                  │
│  ┌─────────────────────────────────────────────────────────────┐ │
│  │ Data Sources                                                 │ │
│  │ SaaS APIs │ Databases │ Event Streams │ Files │ IoT         │ │
│  └──────┬──────────┬──────────┬───────────┬────────────────────┘ │
│         │          │          │           │                       │
│  ┌──────▼──────────▼──────────▼───────────▼────────────────────┐ │
│  │ Ingestion Layer                                              │ │
│  │ Fivetran/Airbyte (SaaS) │ Debezium (CDC) │ Kafka (events)  │ │
│  └──────────────────────────┬──────────────────────────────────┘ │
│                             │                                    │
│  ┌──────────────────────────▼──────────────────────────────────┐ │
│  │ Storage Layer (Data Lakehouse)                               │ │
│  │ S3 + Apache Iceberg                                          │ │
│  │ Bronze (raw) → Silver (cleaned) → Gold (business-ready)     │ │
│  └──────────────────────────┬──────────────────────────────────┘ │
│                             │                                    │
│  ┌──────────────────────────▼──────────────────────────────────┐ │
│  │ Transformation Layer                                         │ │
│  │ dbt (SQL) │ Spark (big data) │ Flink (streaming)            │ │
│  └──────────────────────────┬──────────────────────────────────┘ │
│                             │                                    │
│  ┌──────────────────────────▼──────────────────────────────────┐ │
│  │ Serving Layer                                                │ │
│  │ Snowflake (analytics) │ Redis (real-time) │ Feast (ML)      │ │
│  └──────────────────────────┬──────────────────────────────────┘ │
│                             │                                    │
│  ┌──────────────────────────▼──────────────────────────────────┐ │
│  │ Consumption Layer                                            │ │
│  │ Dashboards │ Self-serve │ ML Models │ Data Products │ APIs  │ │
│  └─────────────────────────────────────────────────────────────┘ │
│                                                                  │
│  ┌─────────────────────────────────────────────────────────────┐ │
│  │ Cross-cutting: Governance │ Quality │ Security │ Observability│
│  └─────────────────────────────────────────────────────────────┘ │
└──────────────────────────────────────────────────────────────────┘
```

**12-Month Roadmap:**

**Quarter 1 — Foundation (Months 1-3):**
- Month 1: Deploy Snowflake + dbt + Fivetran. Migrate top 5 dashboards from spreadsheets.
- Month 2: Set up CI/CD pipeline for dbt. Implement testing (uniqueness, not_null, freshness).
- Month 3: Deploy Airflow for orchestration. Onboard 2 more data sources. Data catalog with dbt docs.
- **Deliverable:** 10 automated dashboards, 50 dbt models, CI/CD pipeline.

**Quarter 2 — Scale (Months 4-6):**
- Month 4: Implement data quality monitoring (Elementary). Set up alerting.
- Month 5: CDC with Debezium for real-time data from operational databases.
- Month 6: Data lake on S3 (Iceberg) for raw event storage. Implement Bronze/Silver/Gold.
- **Deliverable:** Real-time data freshness, data quality scores, data lake.

**Quarter 3 — Advanced (Months 7-9):**
- Month 7: Infrastructure-as-code (Terraform). DR plan. Environment strategy (dev/staging/prod).
- Month 8: Data governance: access controls, PII classification, masking policies.
- Month 9: Self-serve analytics: train analysts on dbt, set up Lightdash/Preset for self-serve dashboards.
- **Deliverable:** Governed, secure, self-serve platform.

**Quarter 4 — Optimization (Months 10-12):**
- Month 10: Performance optimization: clustering, incremental models, query tuning.
- Month 11: ML feature store (if ML team exists). Advanced streaming (Kafka + Flink) if needed.
- Month 12: Platform maturity assessment. Document architecture. Plan Year 2 roadmap.
- **Deliverable:** Optimized, documented, production-hardened platform.

**Success metrics for the board:**
- Report delivery time: days → minutes.
- Data freshness: daily → hourly (or real-time).
- Self-serve analytics adoption: 0% → 60% of analysts.
- Data quality score: unmeasured → >95%.
- Infrastructure cost efficiency: tracked and optimized monthly.
- Time to onboard new data source: weeks → days.

---

## 8-Week Program Completion Checklist

### Core Competencies Mastered

| # | Competency | Week | Confidence (1-5) |
|---|-----------|------|-------------------|
| 1 | Data modeling (ER, star schema, Data Vault, temporal) | 1 | ⬜ |
| 2 | Advanced SQL (window functions, CTEs, optimization) | 2 | ⬜ |
| 3 | Database internals (MVCC, WAL, indexing, partitioning) | 2 | ⬜ |
| 4 | Cloud data warehouses (Snowflake, BigQuery, Redshift) | 3 | ⬜ |
| 5 | Data lakehouse (Delta Lake, Iceberg, medallion architecture) | 3 | ⬜ |
| 6 | Pipeline orchestration (Airflow, Dagster, Prefect) | 4 | ⬜ |
| 7 | dbt (models, tests, incremental, macros, CI/CD) | 4 | ⬜ |
| 8 | Apache Spark (DataFrames, tuning, Structured Streaming) | 5 | ⬜ |
| 9 | Apache Kafka (producers, consumers, Schema Registry) | 5 | ⬜ |
| 10 | Stream processing (Flink, Kafka Streams) | 5 | ⬜ |
| 11 | Cloud services (AWS/GCP/Azure data stack) | 6 | ⬜ |
| 12 | Infrastructure as Code (Terraform) | 6 | ⬜ |
| 13 | Docker & Kubernetes for data | 6 | ⬜ |
| 14 | CI/CD for data pipelines | 6 | ⬜ |
| 15 | Monitoring & observability (Prometheus, Grafana) | 6 | ⬜ |
| 16 | Data governance & catalogs | 7 | ⬜ |
| 17 | Data quality (Great Expectations, Soda, dbt tests) | 7 | ⬜ |
| 18 | Data security (encryption, RBAC, masking, GDPR) | 7 | ⬜ |
| 19 | Data contracts & schema evolution | 7 | ⬜ |
| 20 | System design for data platforms | 8 | ⬜ |

### Next Steps After the Program
1. **Certifications**: Snowflake SnowPro Core, Databricks Data Engineer, AWS Data Engineer Associate
2. **Open source**: Contribute to dbt packages, Apache projects, or data quality tools
3. **Blog**: Write about your capstone project, share architecture decisions
4. **Community**: Join dbt Slack, Data Engineering Weekly, attend Data Council
5. **Practice**: Design 2 new systems per month, solve SQL challenges weekly
6. **Specialize**: Pick a depth area — streaming, governance, or platform engineering

---

*Congratulations on completing the 8-week Data Engineering program! 🎓*

## Review questions

**1. What did the shorter polling interval buy?**

Reducing the worst wait by three minutes brings this sequential trace to thirteen minutes at the expense of more triggers.

**2. Can you sum stage p99s for an end-to-end p99?**

No. Join timings by run and compute the percentile over complete paths.

**3. How do parallel branches change the budget?**

Use the slowest prerequisite path at each join and include queueing and retries.
