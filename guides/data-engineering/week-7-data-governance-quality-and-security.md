# Week 7 — Data Governance, Quality & Security

> **Theme:** Ensure data is trustworthy, discoverable, secure, and compliant  
> **Schedule:** 8 hours/day, Monday–Friday | Weekend project sessions  
> **Tools needed:** Docker, Great Expectations, Soda Core, OpenMetadata or DataHub, dbt (from Week 4), PostgreSQL, Python 3.10+

---

## Day 31 (Mon) — Data Governance Frameworks & Data Catalogs

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** What is data governance? Formal definition: the exercise of authority, control, and shared decision-making over data. Governance vs. management. Governance pillars: data quality, data stewardship, data policies, data standards, data architecture, metadata management, regulatory compliance. Governance maturity models: initial → managed → defined → measured → optimized. |
| **Hour 2** | 60 min | **Theory:** Roles and responsibilities — Data Owner (business accountability), Data Steward (day-to-day quality and standards), Data Custodian (technical management), Data Governance Council (cross-functional oversight), Chief Data Officer. RACI matrix for data governance activities. Organizational models: centralized, federated, hybrid governance. |
| **Hour 3** | 60 min | **Theory:** Metadata management — types of metadata: (1) Technical metadata (schemas, data types, lineage), (2) Business metadata (definitions, owners, classifications), (3) Operational metadata (pipeline runs, freshness, row counts). Metadata standards: Dublin Core, W3C DCAT. Active metadata: using metadata to drive automation (auto-classify PII, auto-tag, trigger alerts). |
| **Hour 4** | 60 min | **Theory:** Data catalogs — purpose: data discovery, understanding, trust. Key features: search, lineage visualization, data profiling, collaboration (comments, ratings), access requests. Tools: (1) OpenMetadata (open-source, API-first), (2) DataHub (LinkedIn, open-source), (3) Amundsen (Lyft, open-source), (4) Apache Atlas (Hadoop ecosystem), (5) Commercial: Alation, Collibra, Atlan. Data lineage: table-level vs. column-level. Impact analysis: "If I change this column, what breaks?" |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Deploy OpenMetadata using Docker Compose (official quick start). Navigate the UI: explore connectors, services, data assets. Configure a PostgreSQL connector — ingest metadata from your Week 2/4 PostgreSQL database. Browse discovered tables, schemas, and columns. |
| **Hour 6** | 60 min | **Hands-on:** Enrich metadata in OpenMetadata. (1) Add descriptions to tables and columns (business definitions). (2) Assign data owners to each table. (3) Add tags: PII, financial, internal. (4) Set up data classification tiers (Tier 1: critical, Tier 2: important, Tier 3: experimental). (5) Explore auto-generated data profiling results. |
| **Hour 7** | 60 min | **Hands-on:** Data lineage exploration. (1) If using dbt, connect the dbt integration to ingest lineage from `manifest.json`. (2) Visualize the lineage graph: source tables → staging → intermediate → mart models. (3) Perform impact analysis: select a source column and trace all downstream dependencies. (4) Document a data glossary: define 10 business terms (customer, revenue, churn, etc.). |
| **Hour 8** | 60 min | **Practice & Review:** Alternative: deploy DataHub using Docker Compose. Compare the UI and features with OpenMetadata. Write a comparison document: OpenMetadata vs. DataHub — ingestion connectors, lineage depth, UI/UX, community, extensibility. Create a data governance implementation roadmap for a mid-size company. |

### Resources
- 📖 *DAMA-DMBOK2* — Data Management Body of Knowledge ⭐
- 📖 *Data Governance: How to Design, Deploy, and Sustain an Effective Data Governance Program* — John Ladley
- 🔗 [OpenMetadata Documentation](https://docs.open-metadata.org/)
- 🔗 [DataHub Documentation](https://datahubproject.io/docs/)
- 🔗 [Amundsen Documentation](https://www.amundsen.io/amundsen/)
- 🎥 [Data Governance Explained](https://www.youtube.com/results?search_query=data+governance+explained+for+data+engineers) — YouTube
- 📝 [OpenMetadata Docker Quick Start](https://docs.open-metadata.org/quick-start/local-docker-deployment)
- 📝 [DataHub Quick Start](https://datahubproject.io/docs/quickstart/)

---

## Day 32 (Tue) — Data Quality Engineering

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** Data quality dimensions — (1) **Accuracy**: does data reflect reality? (2) **Completeness**: are required values present? (3) **Consistency**: is data uniform across systems? (4) **Timeliness**: is data available when needed? (5) **Validity**: does data conform to rules/formats? (6) **Uniqueness**: no duplicate records. Data quality metrics and KPIs. Cost of poor data quality (IBM estimates 15–25% of revenue). |
| **Hour 2** | 60 min | **Theory:** Data quality patterns — (1) **Prevention**: schema validation, data contracts, input validation. (2) **Detection**: quality checks in pipelines, profiling, anomaly detection. (3) **Correction**: cleansing, deduplication, enrichment. Where to check quality: at ingestion (bronze), after transformation (silver), before serving (gold). Testing philosophy: fail fast vs. quarantine bad data. Circuit breaker pattern: halt pipeline if quality drops below threshold. |
| **Hour 3** | 60 min | **Theory:** Great Expectations — open-source data quality framework. Core concepts: Expectations (declarative assertions about data), Expectation Suites (collection of expectations), Checkpoints (run validations against batches), Data Docs (auto-generated HTML reports), Stores (where results and expectations are saved). Architecture: Data Context → Data Sources → Batch Requests → Validators → Checkpoints → Actions. |
| **Hour 4** | 60 min | **Theory:** Soda Core and alternatives — Soda: YAML-based data quality checks (SodaCL language). Check types: row count, freshness, missing/invalid values, schema changes, anomaly detection. Soda Cloud for orchestration. dbt tests as data quality: built-in tests + dbt-expectations + elementary. Comparison: Great Expectations vs. Soda vs. dbt tests — complexity, flexibility, integration. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Install Great Expectations (`pip install great_expectations`). Initialize a project (`great_expectations init`). Configure a PostgreSQL data source. Create your first Expectation Suite interactively using the CLI. Add expectations: `expect_column_values_to_not_be_null`, `expect_column_values_to_be_between`, `expect_column_distinct_count_to_be_between`. |
| **Hour 6** | 60 min | **Hands-on:** Build a comprehensive validation suite. For the orders table, add expectations: (1) `order_id` is unique and not null, (2) `amount` is between 0 and 100000, (3) `status` is in ['pending', 'completed', 'cancelled'], (4) `created_at` is not in the future, (5) Row count is between 1000 and 1000000 (sanity check), (6) Foreign key `customer_id` exists in customers table. Create a Checkpoint and run it. View Data Docs. |
| **Hour 7** | 60 min | **Hands-on:** Soda Core setup. Install (`pip install soda-core-postgres`). Create `configuration.yml` (database connection). Create `checks.yml` with SodaCL checks: `row_count > 0`, `missing_count(email) = 0`, `invalid_count(status) = 0` with valid values, `freshness(updated_at) < 1d`, `duplicate_count(order_id) = 0`, `schema` check for expected columns. Run `soda scan`. |
| **Hour 8** | 60 min | **Practice & Review:** Integrate data quality into a pipeline. (1) Add Great Expectations checkpoint as an Airflow task (after loading, before transforming). (2) Configure: if validation fails → quarantine bad data to a separate table + send alert, don't halt the entire pipeline. (3) Add dbt-expectations tests to your dbt project from Week 4. Run `dbt test`. Document your data quality strategy. |

### Resources
- 📖 *Data Quality Fundamentals* — Barr Moses et al. (O'Reilly) ⭐
- 🔗 [Great Expectations Documentation](https://docs.greatexpectations.io/)
- 🔗 [Soda Core Documentation](https://docs.soda.io/soda-core/overview-main.html)
- 🔗 [dbt-expectations Package](https://hub.getdbt.com/calogica/dbt_expectations/latest/)
- 🎥 [Great Expectations Tutorial](https://www.youtube.com/results?search_query=great+expectations+data+quality+tutorial) — YouTube
- 📝 [SodaCL Reference](https://docs.soda.io/soda-cl/soda-cl-overview.html)
- 📝 [Data Quality Best Practices](https://www.montecarlodata.com/blog-data-quality-best-practices/)

---

## Day 33 (Wed) — Data Contracts & Schema Management

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** What are data contracts? Formal agreements between data producers and consumers. Contents of a data contract: schema definition, data quality guarantees (SLOs), freshness guarantees, ownership, semantics (business definitions), access patterns, change notification process. Why they matter: prevent breaking changes, establish trust, enable decentralized ownership. |
| **Hour 2** | 60 min | **Theory:** Schema evolution strategies — (1) **Backward compatible**: new schema can read old data (safe for consumers — add optional fields, widen types). (2) **Forward compatible**: old schema can read new data (safe for producers — remove optional fields). (3) **Full compatible**: both backward and forward. Breaking changes: removing required fields, renaming, changing types. Versioning strategies: URL versioning, header versioning, embedded version field. |
| **Hour 3** | 60 min | **Theory:** Schema Registry patterns — Confluent Schema Registry: subject naming strategies (TopicNameStrategy, RecordNameStrategy), compatibility enforcement per subject. AWS Glue Schema Registry. Serialization formats: (1) **Avro**: compact binary, schema in header, excellent evolution support. (2) **Protobuf**: Google's format, strong typing, code generation, backward/forward compatible. (3) **JSON Schema**: human-readable, widely supported, verbose. Format comparison for data pipelines. |
| **Hour 4** | 60 min | **Theory:** Implementing data contracts in practice — contract-first design: define the contract before writing code. Tools: (1) Protobuf `.proto` files as contracts, (2) JSON Schema for REST APIs, (3) dbt contracts (model-level constraints), (4) Soda data contracts. Contract testing: producer tests (does my output match the contract?), consumer tests (can I handle the contract?). Contract versioning and migration strategies. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Define data contracts with Protobuf. Install `protoc` and `grpcio-tools`. Write `.proto` files for: (1) `UserEvent` (user_id, event_type, timestamp, properties), (2) `OrderEvent` (order_id, customer_id, items, total_amount, status). Generate Python classes. Write a producer that serializes events and a consumer that deserializes them. |
| **Hour 6** | 60 min | **Hands-on:** Schema evolution testing. (1) Add an optional field to `UserEvent` (e.g., `device_type`). Re-generate code. Verify old consumers can still read new messages (forward compatible). (2) Remove an optional field — verify old messages can still be read (backward compatible). (3) Try a breaking change (rename a required field) — observe the failure. Document compatibility rules. |
| **Hour 7** | 60 min | **Hands-on:** Kafka Schema Registry integration. Using the Schema Registry from Week 5 (or deploy via Docker). (1) Register an Avro schema for `OrderEvent`. (2) Set compatibility to BACKWARD. (3) Evolve the schema: add an optional field — registration succeeds. (4) Try a breaking change — registration fails with compatibility error. (5) Write a producer/consumer pair using schema-aware serializers. |
| **Hour 8** | 60 min | **Practice & Review:** dbt model contracts. In your dbt project, add `contract: {enforced: true}` to a model. Define column types and constraints in the YAML. Run `dbt run` — verify that schema violations cause failures. Write a comprehensive data contract template document that could be used as a standard across a data organization. |

### Resources
- 📖 *Data Contracts* — Andrew Jones (O'Reilly)
- 📖 *Designing Data-Intensive Applications* — Ch. 4: Encoding and Evolution ⭐
- 🔗 [Protobuf Language Guide](https://protobuf.dev/programming-guides/proto3/)
- 🔗 [Confluent Schema Registry Docs](https://docs.confluent.io/platform/current/schema-registry/)
- 🔗 [dbt Model Contracts](https://docs.getdbt.com/docs/collaborate/govern/model-contracts)
- 🎥 [Data Contracts Explained](https://www.youtube.com/results?search_query=data+contracts+explained+data+engineering) — YouTube
- 📝 [JSON Schema](https://json-schema.org/)
- 📝 [Schema Evolution Best Practices](https://docs.confluent.io/platform/current/schema-registry/fundamentals/schema-evolution.html)

---

## Day 34 (Thu) — Data Security & Privacy

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** Data classification — sensitivity levels: Public, Internal, Confidential, Restricted. Data types requiring protection: PII (Personally Identifiable Information: name, email, SSN, IP), PHI (Protected Health Information: medical records, insurance), PCI (Payment Card Industry: credit card numbers, CVVs). Classification frameworks: manual tagging, automated discovery (regex patterns, ML-based classifiers). |
| **Hour 2** | 60 min | **Theory:** Encryption — **At rest**: AES-256 encryption for storage (S3 SSE, database TDE — Transparent Data Encryption, disk encryption). **In transit**: TLS 1.2+ for all network communication (HTTPS, database connections, Kafka SSL). Key management: AWS KMS, GCP Cloud KMS, Azure Key Vault, HashiCorp Vault. Key rotation policies. Envelope encryption (data key encrypted by master key). |
| **Hour 3** | 60 min | **Theory:** Access control — **RBAC** (Role-Based Access Control): define roles (data_reader, data_writer, data_admin), assign permissions to roles, assign roles to users. **ABAC** (Attribute-Based Access Control): policies based on user attributes, resource attributes, and environmental conditions. Fine-grained access: column-level security (hide sensitive columns from certain roles), row-level security (users see only their department's data). Dynamic data masking vs. static data masking. |
| **Hour 4** | 60 min | **Theory:** Privacy engineering — data minimization (collect only what's needed). Anonymization techniques: (1) Masking: replace with fake data (email → j***@***.com), (2) Tokenization: replace with random token, maintain mapping table, reversible, (3) Hashing: one-way transformation (SHA-256), irreversible but deterministic, (4) Generalization: reduce precision (exact age → age range), (5) k-anonymity, l-diversity, t-closeness for dataset-level privacy. Regulations: GDPR (EU — right to erasure, data portability, consent), CCPA (California — opt-out of sale), HIPAA (US healthcare — minimum necessary, BAAs). |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Implement column-level security in PostgreSQL. (1) Create a table with PII columns (name, email, ssn, phone). (2) Create roles: `analyst` (no PII access), `data_steward` (full access). (3) Use column-level GRANT: `GRANT SELECT (id, order_date, amount) ON orders TO analyst`. (4) Create a view that masks PII: `LEFT(email, 2) || '***@***' AS masked_email`. (5) Test: connect as `analyst` — verify PII is hidden. |
| **Hour 6** | 60 min | **Hands-on:** Row-level security in PostgreSQL. (1) Enable RLS on a multi-tenant table: `ALTER TABLE orders ENABLE ROW LEVEL SECURITY`. (2) Create a policy: `CREATE POLICY tenant_isolation ON orders USING (tenant_id = current_setting('app.tenant_id'))`. (3) Set tenant context: `SET app.tenant_id = 'tenant_a'`. (4) Query the table — verify only tenant_a's data is visible. (5) Test with different tenant contexts. |
| **Hour 7** | 60 min | **Hands-on:** Data masking implementation. Write Python functions for: (1) Email masking: `mask_email("john@example.com") → "j***@e***.com"`, (2) Phone masking: last 4 digits only, (3) SSN tokenization: generate UUID token, store mapping, (4) Name generalization: full name → initials. Apply these functions in a PySpark/dbt transformation pipeline. Create a masked Silver layer that analysts can safely query. |
| **Hour 8** | 60 min | **Practice & Review:** GDPR compliance exercise. For a user database: (1) Implement "right to erasure": write a stored procedure that anonymizes all PII for a given user_id across all tables. (2) Implement "data portability": export all data for a user in JSON format. (3) Implement audit logging: log all access to PII tables (who, when, what columns). Document your data security architecture. |

### Resources
- 📖 *Data Privacy: A Runbook for Engineers* — Nishant Bhajaria (Manning)
- 📖 *DAMA-DMBOK2* — Ch. 7: Data Security
- 🔗 [GDPR Official Text](https://gdpr-info.eu/)
- 🔗 [CCPA Overview](https://oag.ca.gov/privacy/ccpa)
- 🔗 [PostgreSQL RLS Documentation](https://www.postgresql.org/docs/current/ddl-rowsecurity.html)
- 🎥 [Data Security for Data Engineers](https://www.youtube.com/results?search_query=data+security+data+engineers+encryption+masking) — YouTube
- 🔗 [AWS KMS Documentation](https://docs.aws.amazon.com/kms/)
- 📝 [OWASP Top 10 for Data](https://owasp.org/www-project-top-ten/)

---

## Day 35 (Fri) — Data Observability

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** What is data observability? Applying software observability to data systems. The 5 pillars: (1) **Freshness**: is data up to date? (2) **Volume**: is the expected amount of data present? (3) **Schema**: have columns changed unexpectedly? (4) **Distribution**: are data values within expected ranges? (5) **Lineage**: where did the data come from, what depends on it? Difference from data quality: observability is continuous monitoring, quality is point-in-time validation. |
| **Hour 2** | 60 min | **Theory:** Data observability tools — (1) **Monte Carlo**: commercial, ML-based anomaly detection, incident management, root cause analysis. (2) **Elementary**: open-source, dbt-native observability (dbt package + dashboard). (3) **Bigeye**: commercial, automated monitoring. (4) **re_data**: open-source dbt package for data profiling. (5) **Soda**: bridges quality and observability. Build vs. buy decision criteria. Custom observability: metadata tables + scheduled checks + Grafana dashboards. |
| **Hour 3** | 60 min | **Theory:** Anomaly detection on data — statistical methods: z-score (values beyond 3σ), IQR (interquartile range), moving average comparison. Time-series anomaly detection: seasonal decomposition, Prophet for forecasting expected values. What to monitor: row counts over time, null rates, distinct counts, value distributions, data freshness timestamps, schema changes. Alert design: avoid false positives with multi-factor checks. |
| **Hour 4** | 60 min | **Theory:** Incident management for data — data incident lifecycle: detect → triage → investigate → resolve → postmortem. Severity levels: S1 (customer-facing data wrong), S2 (internal reports affected), S3 (minor data issue). Communication: data status page, Slack channels, stakeholder notifications. Root cause analysis: trace lineage backwards from impacted table. Postmortem template: timeline, impact, root cause, action items. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Set up Elementary for dbt. Install `dbt-elementary` package (add to `packages.yml`, run `dbt deps`). Add Elementary models to your dbt project. Configure anomaly detection tests: `elementary.volume_anomalies`, `elementary.freshness_anomalies`, `elementary.column_anomalies`. Run `dbt test` and check results. |
| **Hour 6** | 60 min | **Hands-on:** Elementary dashboard. Install `edr` CLI (`pip install elementary-data`). Generate the Elementary report: `edr report`. Open the HTML dashboard. Explore: test results over time, model run times, data quality scores. Simulate a data issue (insert bad data) and verify Elementary detects it on the next run. |
| **Hour 7** | 60 min | **Hands-on:** Build custom data observability. Create a metadata logging framework: (1) After each pipeline run, log to a `pipeline_metadata` table: pipeline_name, run_timestamp, row_count, null_counts, min/max values for key columns, schema_hash. (2) Write SQL checks that compare current run metrics with historical averages. (3) Alert if row_count deviates > 50% from 7-day average or if null_rate increases > 10%. |
| **Hour 8** | 60 min | **Practice & Review:** Design a comprehensive data observability strategy. For a production data platform with 200+ tables: (1) Which tables get what level of monitoring (Tier 1/2/3)? (2) What anomaly detection methods for each metric type? (3) Alerting rules and escalation paths. (4) Dashboard layout for the data team. (5) Incident response playbook. Review the entire Week 7 material. |

### Resources
- 📖 *Data Quality Fundamentals* — Barr Moses et al. (O'Reilly) ⭐
- 🔗 [Elementary Documentation](https://docs.elementary-data.com/)
- 🔗 [Monte Carlo Documentation](https://docs.getmontecarlo.com/)
- 🔗 [re_data Documentation](https://docs.getre.io/)
- 🎥 [Data Observability Explained](https://www.youtube.com/results?search_query=data+observability+explained+monte+carlo) — YouTube
- 📝 [Data Incident Management](https://www.montecarlodata.com/blog-data-incident-management/)
- 📝 [Elementary dbt Package](https://hub.getdbt.com/elementary-data/elementary/latest/)

---

## Weekend — Review & Capstone Mini-Project

### Saturday (4–6 hours) — Build

**Project: Data Governance Framework for a Healthcare Organization**

| Time Block | Activity |
|------------|----------|
| **Hours 1–2** | **Data catalog and classification:** Deploy OpenMetadata. Ingest metadata from a healthcare database (patients, diagnoses, medications, lab_results, billing). Classify all columns: PII (patient name, DOB, SSN), PHI (diagnoses, medications), financial (billing). Assign data owners and stewards. Create a data glossary with healthcare-specific terms. |
| **Hours 3–4** | **Quality and security:** Implement data quality checks with Great Expectations on all tables. Add expectations for: completeness (required fields), validity (diagnosis codes match ICD-10 format), referential integrity (patient_id exists). Implement column-level security: mask PII for analysts, full access for care coordinators. Implement audit logging for all PHI access. |
| **Hours 5–6** | **Observability and compliance:** Set up Elementary for ongoing monitoring. Add anomaly detection on patient volume, lab result distributions, and billing amounts. Write a HIPAA compliance checklist: encryption at rest (✓/✗), encryption in transit (✓/✗), access controls (✓/✗), audit logs (✓/✗), BAA in place (✓/✗), minimum necessary (✓/✗). Document the complete governance framework. |

### Sunday (3–4 hours) — Document & Review

| Time Block | Activity |
|------------|----------|
| **Hours 1–2** | Write the governance framework document: (1) Data governance charter, (2) Roles and responsibilities (RACI), (3) Data classification policy, (4) Data quality SLOs per data tier, (5) Security and access control policies, (6) Incident response playbook, (7) Compliance checklist (HIPAA). |
| **Hours 3–4** | Week 7 retrospective. Can you: set up a data catalog? Write data quality checks in 3 frameworks? Implement column-level and row-level security? Design data contracts? Explain GDPR implications for a data pipeline? Prepare for Week 8: review system design fundamentals, prepare for the capstone. |

---

## Week 7 Checklist

- [ ] Understand data governance pillars, roles, and maturity models
- [ ] Can deploy and use a data catalog (OpenMetadata or DataHub)
- [ ] Can write data quality checks with Great Expectations and Soda Core
- [ ] Understand data quality dimensions and testing patterns
- [ ] Can define and enforce data contracts (Protobuf, JSON Schema, dbt contracts)
- [ ] Understand schema evolution strategies (backward, forward, full compatibility)
- [ ] Can implement column-level and row-level security in PostgreSQL
- [ ] Understand data masking, tokenization, and anonymization techniques
- [ ] Familiar with GDPR, CCPA, HIPAA requirements for data pipelines
- [ ] Can set up data observability with Elementary or custom monitoring
- [ ] Completed the healthcare governance framework capstone

---

## Distinguish late data from missing data

A source supplies a manifest with expected partitions. Classify missing and incomplete deliveries before computing quality scores. Missing keys and present keys with zero records have different operational meanings.

```python
expected = {"A": 5, "B": 7, "C": 0}
actual = {"A": 4, "C": 0}
for key, n in expected.items():
    print(key, "missing" if key not in actual else actual[key] - n)
```

```text
A -1
B missing
C 0
```

## Scenario-Based Interview Questions — Week 7

### Q1. A GDPR data subject access request (DSAR) comes in: a user wants to know all data your company stores about them and wants it deleted. Your data exists across PostgreSQL, Snowflake, S3 data lake, Redis cache, and Elasticsearch. How do you handle this?

**Answer:**

**Step 1 — Data discovery (what data do we have?):**
You need a **data catalog** that maps PII to storage locations. Without one, this is a manual nightmare.

```
User: john.doe@email.com (user_id: U12345)

Data inventory:
├── PostgreSQL (OLTP): users, orders, payments, addresses
├── Snowflake: dim_customers, fct_orders, fct_payments (analytical copies)
├── S3 data lake: bronze/raw_events/, silver/cleaned_events/ (Parquet files)
├── Redis: session cache (session:U12345), rate limiting
├── Elasticsearch: search index (user profiles, order history)
└── Backups: RDS snapshots, S3 versioned objects
```

**Step 2 — Access request (provide all data):**
```python
def generate_dsar_report(user_id):
    report = {}
    report['profile'] = query_postgres("SELECT * FROM users WHERE id = :id", id=user_id)
    report['orders'] = query_postgres("SELECT * FROM orders WHERE user_id = :id", id=user_id)
    report['payments'] = query_postgres("SELECT * FROM payments WHERE user_id = :id", id=user_id)
    report['analytics'] = query_snowflake("SELECT * FROM dim_customers WHERE user_id = :id", id=user_id)
    report['events'] = query_s3_data_lake(f"SELECT * FROM bronze.events WHERE user_id = '{user_id}'")
    
    # Generate downloadable file (GDPR-required format)
    return export_as_json_or_csv(report)
```

**Step 3 — Erasure (right to be forgotten):**
```python
def execute_erasure(user_id):
    # 1. Transactional databases (immediate)
    postgres.execute("DELETE FROM users WHERE id = :id", id=user_id)
    postgres.execute("DELETE FROM orders WHERE user_id = :id", id=user_id)
    
    # 2. Data warehouse
    snowflake.execute("DELETE FROM dim_customers WHERE user_id = :user_id")
    snowflake.execute("DELETE FROM fct_orders WHERE user_id = :user_id")
    
    # 3. Data lake (Delta Lake/Iceberg)
    spark.sql(f"DELETE FROM delta.`s3://lake/bronze/events` WHERE user_id = '{user_id}'")
    spark.sql("VACUUM delta.`s3://lake/bronze/events` RETAIN 0 HOURS")  # Physically remove
    
    # 4. Caches
    redis.delete(f"session:{user_id}")
    redis.delete(f"cache:user:{user_id}")
    
    # 5. Search index
    elasticsearch.delete_by_query(index="users", body={"query": {"term": {"user_id": user_id}}})
    
    # 6. Audit log (keep: user_id + erasure_date, but NOT the deleted PII)
    audit.log(action="ERASURE", user_id=user_id, systems=["postgres", "snowflake", "s3", "redis", "elasticsearch"],
              timestamp=datetime.utcnow())
```

**GDPR timeline:** Must respond within 30 days. Build automation — manual DSARs don't scale.

**Prevention:** Implement a PII registry in your data catalog that maps every column containing PII to its storage location. Tag PII columns in dbt: `meta: {pii: true, pii_type: "email"}`.

---

### Q2. Your data team uses dbt and discovers that a column marked as "not containing PII" actually contains customer email addresses embedded in a free-text notes field. How do you handle this?

**Answer:**

**Immediate actions:**

1. **Assess the exposure:**
   - Who has access to this column? (Snowflake role permissions)
   - How long has PII been in this column? (check dbt model history)
   - Has this data been shared externally? (check Snowflake data sharing)
   - Is this data replicated to other systems? (dashboards, exports, ML training data)

2. **Mask the PII immediately:**

   ```sql
   -- Create a masking policy in Snowflake
   CREATE MASKING POLICY email_mask AS (val STRING) RETURNS STRING ->
     CASE 
       WHEN CURRENT_ROLE() IN ('DATA_ADMIN', 'COMPLIANCE') THEN val
       ELSE REGEXP_REPLACE(val, '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}', '***@***.***')
     END;
   
   ALTER TABLE silver.support_tickets MODIFY COLUMN notes SET MASKING POLICY email_mask;
   ```

3. **Notify the compliance/legal team:** If this violates GDPR/CCPA, it may need to be reported.

**Long-term fixes:**

4. **PII detection scanning:**

   ```python
   # Automated PII scanner (run weekly)
   import re
   
   PII_PATTERNS = {
       'email': r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}',
       'phone': r'\b\d{3}[-.]?\d{3}[-.]?\d{4}\b',
       'ssn': r'\b\d{3}-\d{2}-\d{4}\b',
       'credit_card': r'\b\d{4}[\s-]?\d{4}[\s-]?\d{4}[\s-]?\d{4}\b',
   }
   
   def scan_column_for_pii(table, column, sample_size=10000):
       sample = query(f"SELECT {column} FROM {table} TABLESAMPLE (ROWS => {sample_size})")
       for pii_type, pattern in PII_PATTERNS.items():
           matches = sum(1 for val in sample if val and re.search(pattern, str(val)))
           if matches > 0:
               alert(f"PII detected: {pii_type} in {table}.{column} ({matches}/{sample_size} rows)")
   ```

5. **dbt meta tags for PII classification:**

   ```yaml
   models:
     - name: support_tickets
       columns:
         - name: notes
           meta:
             pii: true
             pii_type: "free_text_with_embedded_pii"
             classification: "confidential"
           tests:
             - no_pii_in_column  # Custom test that scans for PII patterns
   ```

6. **Automated masking in the Silver layer:** Strip PII from free-text fields before they reach the analytical layer.

---

### Q3. Your company needs to implement column-level access control in Snowflake. Different teams should see different columns: the marketing team shouldn't see payment details, and the finance team shouldn't see marketing attribution data. How do you implement this?

**Answer:**

**Approach 1 — Dynamic Data Masking (recommended):**

```sql
-- Create masking policies
CREATE MASKING POLICY mask_credit_card AS (val STRING) RETURNS STRING ->
  CASE
    WHEN CURRENT_ROLE() IN ('FINANCE_ROLE', 'DATA_ADMIN') THEN val
    ELSE 'XXXX-XXXX-XXXX-' || RIGHT(val, 4)
  END;

CREATE MASKING POLICY mask_attribution AS (val STRING) RETURNS STRING ->
  CASE
    WHEN CURRENT_ROLE() IN ('MARKETING_ROLE', 'DATA_ADMIN') THEN val
    ELSE '***MASKED***'
  END;

-- Apply policies to columns
ALTER TABLE gold.fct_orders MODIFY COLUMN credit_card SET MASKING POLICY mask_credit_card;
ALTER TABLE gold.fct_orders MODIFY COLUMN utm_source SET MASKING POLICY mask_attribution;
ALTER TABLE gold.fct_orders MODIFY COLUMN utm_campaign SET MASKING POLICY mask_attribution;
```

**Approach 2 — Tag-based masking (scalable for many columns):**

```sql
-- Create tags
CREATE TAG pii_level ALLOWED_VALUES 'public', 'internal', 'confidential', 'restricted';

-- Tag columns
ALTER TABLE gold.fct_orders MODIFY COLUMN credit_card SET TAG pii_level = 'restricted';
ALTER TABLE gold.fct_orders MODIFY COLUMN email SET TAG pii_level = 'confidential';
ALTER TABLE gold.fct_orders MODIFY COLUMN city SET TAG pii_level = 'internal';

-- Create tag-based masking policy
CREATE MASKING POLICY tag_based_mask AS (val STRING) RETURNS STRING ->
  CASE
    WHEN SYSTEM$GET_TAG_ON_CURRENT_COLUMN('pii_level') = 'restricted' 
         AND CURRENT_ROLE() NOT IN ('FINANCE_ROLE', 'DATA_ADMIN') THEN '***'
    WHEN SYSTEM$GET_TAG_ON_CURRENT_COLUMN('pii_level') = 'confidential'
         AND CURRENT_ROLE() NOT IN ('DATA_ADMIN') THEN '***'
    ELSE val
  END;
```

**Approach 3 — Secure Views (simpler but less flexible):**
```sql
CREATE SECURE VIEW marketing_orders AS
SELECT order_id, customer_id, amount, utm_source, utm_campaign
FROM gold.fct_orders;  -- No credit_card column

CREATE SECURE VIEW finance_orders AS
SELECT order_id, customer_id, amount, credit_card, payment_method
FROM gold.fct_orders;  -- No marketing columns

GRANT SELECT ON VIEW marketing_orders TO ROLE MARKETING_ROLE;
GRANT SELECT ON VIEW finance_orders TO ROLE FINANCE_ROLE;
```

**My recommendation:** Tag-based masking for large organizations (scales across hundreds of tables). Secure views for smaller teams with clear data boundaries.

---

### Q4. Your data pipeline processes healthcare data (HIPAA-regulated). An engineer accidentally loads unencrypted PHI (Protected Health Information) into a non-compliant S3 bucket. What's the incident response?

**Answer:**

**Immediate response (first 2 hours):**

1. **Contain the exposure:**

   ```bash
   # Block all access to the non-compliant bucket immediately
   aws s3api put-bucket-policy --bucket non-compliant-bucket --policy '{
     "Statement": [{"Effect": "Deny", "Principal": "*", "Action": "s3:*", 
                    "Resource": ["arn:aws:s3:::non-compliant-bucket/*"]}]
   }'
   ```

2. **Assess the scope:**
   - What PHI was exposed? (patient names, SSNs, diagnoses, medical records?)
   - How long was it exposed? (check S3 access logs and CloudTrail)
   - Who accessed it? (CloudTrail data events on the bucket)
   - Was the bucket public? (check bucket ACL and policy)

3. **Document everything:** Start an incident timeline. HIPAA requires detailed breach documentation.

**Within 24 hours:**

4. **Move data to compliant storage:**

   ```bash
   # Copy to encrypted, compliant bucket
   aws s3 cp s3://non-compliant-bucket/phi-data/ s3://hipaa-compliant-bucket/phi-data/ \
     --sse aws:kms --sse-kms-key-id <hipaa-kms-key>
   
   # Delete from non-compliant bucket
   aws s3 rm s3://non-compliant-bucket/phi-data/ --recursive
   # Also delete any S3 versioned copies
   ```

5. **Notify compliance officer and legal team.** If the breach affected >500 individuals, HIPAA requires:
   - Notification to HHS (Department of Health and Human Services) within 60 days.
   - Notification to affected individuals.
   - Media notification (if >500 individuals in a state/jurisdiction).

**Prevention:**

6. **S3 bucket compliance enforcement:**

   ```hcl
   # Terraform: all buckets in the healthcare environment MUST have encryption
   resource "aws_s3_bucket" "hipaa_bucket" {
     bucket = "healthcare-data"
     
     server_side_encryption_configuration {
       rule {
         apply_server_side_encryption_by_default {
           sse_algorithm     = "aws:kms"
           kms_master_key_id = aws_kms_key.hipaa_key.arn
         }
       }
     }
   }
   ```

7. **AWS Config rules to detect non-compliant buckets:**

   ```hcl
   resource "aws_config_config_rule" "s3_encryption" {
     name = "s3-bucket-server-side-encryption-enabled"
     source {
       owner             = "AWS"
       source_identifier = "S3_BUCKET_SERVER_SIDE_ENCRYPTION_ENABLED"
     }
   }
   ```

8. **IAM policies preventing PHI writes to non-compliant buckets:**
   Restrict the ETL role to only write to approved HIPAA-compliant buckets.

---

### Q5. Your data catalog has 2,000 tables but only 200 have documentation. Data consumers can't find what they need and duplicate tables keep being created. How do you fix this?

**Answer:**

**Phase 1 — Automated documentation (quick wins):**

1. **dbt auto-documentation:**

   ```yaml
   # dbt schema.yml — document models
   models:
     - name: fct_orders
       description: "Daily order facts, grain: one row per order. Refreshed at 6 AM UTC."
       columns:
         - name: order_id
           description: "Unique order identifier (UUID from checkout service)"
           tests: [unique, not_null]
         - name: amount
           description: "Order total in USD, after discounts, before tax"
           tests:
             - not_null
             - dbt_utils.accepted_range: {min_value: 0}
   ```

   ```bash
   dbt docs generate && dbt docs serve  # Auto-generates a searchable data catalog
   ```

2. **Automated profiling for undocumented tables:**

   ```python
   # Generate basic documentation from metadata
   for table in undocumented_tables:
       profile = {
           'row_count': query(f"SELECT COUNT(*) FROM {table}"),
           'columns': query(f"DESCRIBE TABLE {table}"),
           'sample_data': query(f"SELECT * FROM {table} LIMIT 5"),
           'last_updated': query(f"SELECT MAX(loaded_at) FROM {table}"),
           'unique_values': {col: query(f"SELECT COUNT(DISTINCT {col}) FROM {table}") for col in key_columns}
       }
       update_catalog(table, profile)
   ```

**Phase 2 — Governance process:**

3. **Documentation-as-code (enforce in CI):**

   ```yaml
   # CI check: every new dbt model must have documentation
   - name: Check documentation
     run: |
       # Fail if any model lacks a description
       dbt ls --select state:modified --output json | \
         jq '.[] | select(.description == null or .description == "")' | \
         if [ -s /dev/stdin ]; then echo "FAIL: Undocumented models"; exit 1; fi
   ```

4. **Data stewardship — assign owners:**

   ```yaml
   models:
     - name: fct_orders
       meta:
         owner: "orders-team@company.com"
         domain: "commerce"
         tier: "gold"  # gold = production quality, silver = intermediate, bronze = raw
   ```

5. **Deprecation process for duplicate tables:**

   ```sql
   -- Tag duplicates
   COMMENT ON TABLE old_orders IS 'DEPRECATED: Use gold.fct_orders instead. Will be dropped on 2024-06-01.';
   -- Restrict access
   REVOKE SELECT ON old_orders FROM ROLE analyst;
   -- Drop after grace period
   ```

6. **Data discovery tool:** Deploy OpenMetadata, DataHub, or Atlan for a searchable catalog with lineage visualization.

---

### Q6. Your dbt project has 300 data tests, but they all run on every pipeline execution, adding 45 minutes to the pipeline. How do you optimize data testing?

**Answer:**

1. **Tier the tests by criticality:**

   ```yaml
   models:
     - name: fct_orders
       columns:
         - name: order_id
           tests:
             - unique:
                 severity: error   # Blocks pipeline — critical
                 tags: ['critical']
             - not_null:
                 severity: error
                 tags: ['critical']
         - name: amount
           tests:
             - dbt_utils.accepted_range:
                 min_value: 0
                 max_value: 1000000
                 severity: warn    # Warning only — non-blocking
                 tags: ['warning']
   ```

2. **Run critical tests in CI, warning tests separately:**

   ```bash
   # Pipeline: only critical tests (fast, blocks deployment)
   dbt test --select tag:critical  # 5 minutes instead of 45
   
   # Separate scheduled job: all tests (daily at midnight)
   dbt test  # Full 45-minute suite, alerting only
   ```

3. **Test only modified models:**

   ```bash
   dbt test --select state:modified+ --defer --state prod-artifacts/
   ```

4. **Use dbt's `store_failures` for faster diagnosis:**

   ```yaml
   tests:
     +store_failures: true  # Store failing rows in a separate table
     +schema: dbt_test_audit
   ```
   Instead of re-running the test to see failures, query the stored results.

5. **Sample-based testing for large tables:**

   ```sql
   -- Custom test: check null rate on a sample (not full table scan)
   {% test null_rate_sample(model, column_name, max_rate=0.05) %}
   SELECT COUNT(*) AS failures
   FROM (SELECT {{ column_name }} FROM {{ model }} TABLESAMPLE (10000 ROWS))
   WHERE {{ column_name }} IS NULL
   HAVING COUNT(*) > {{ max_rate }} * 10000
   {% endtest %}
   ```

6. **Great Expectations / Soda for complex validations:**
   Run outside dbt for cross-system checks (source vs. warehouse reconciliation) that are expensive and should run on a separate schedule.

---

### Q7. A data analyst reports that two dashboard metrics for "total revenue" show different numbers. One dashboard uses a Looker view, the other uses a Tableau connection. Both query the same Snowflake table. What's happening?

**Answer:**

**Common causes of metric discrepancy:**

1. **Different filter logic:**

   ```sql
   -- Looker view: includes all orders
   SELECT SUM(amount) FROM fct_orders WHERE date = '2024-03-15'
   
   -- Tableau: excludes cancelled orders
   SELECT SUM(amount) FROM fct_orders WHERE date = '2024-03-15' AND status != 'cancelled'
   ```
   The analyst sees "total revenue" in both but the underlying logic differs.

2. **Different time zones:**

   ```sql
   -- Looker: uses UTC
   WHERE date = '2024-03-15'  -- UTC midnight to midnight
   
   -- Tableau: uses America/New_York
   WHERE date = '2024-03-15'  -- ET midnight to midnight (different range)
   ```

3. **Different aggregation granularity:**

   ```sql
   -- Looker: sums at the order level
   SELECT SUM(order_total) FROM fct_orders
   
   -- Tableau: sums at the line-item level (double-counting order-level fields)
   SELECT SUM(o.order_total) FROM fct_orders o JOIN fct_order_items i ON o.order_id = i.order_id
   -- This sums order_total once per line item!
   ```

4. **Different data freshness:** Looker might query a materialized view refreshed at 6 AM; Tableau queries the live table updated at 8 AM.

**Solution — Semantic Layer / Metrics Layer:**

```yaml
# dbt Metrics (single source of truth for metric definitions)
metrics:
  - name: total_revenue
    label: "Total Revenue"
    model: ref('fct_orders')
    calculation_method: sum
    expression: amount
    timestamp: order_date
    time_grains: [day, week, month]
    filters:
      - field: status
        operator: '!='
        value: "'cancelled'"
    meta:
      owner: finance-team
      definition: "Sum of order amounts excluding cancelled orders, in USD, UTC timezone"
```

Both Looker and Tableau should reference this metric definition — not write their own SQL. Tools like dbt Metrics, Looker's LookML, or a dedicated semantic layer (Cube.js, MetricFlow) enforce consistent metric definitions.

---

### Q8. Your company implements a Data Mesh architecture. Each domain team (Sales, Marketing, Product) owns their data products. How do you ensure data quality across domains without a centralized data team controlling everything?

**Answer:**

**Data Mesh governance model:**

1. **Federated governance with centralized standards:**
   - **Centralized:** Data platform team sets standards (naming conventions, data formats, quality thresholds, SLAs). They build the self-serve infrastructure.
   - **Federated:** Each domain team owns their data products and is responsible for quality, documentation, and SLAs.

2. **Data product interface contract:**

   ```yaml
   # Each domain publishes a data product spec
   data_product:
     name: "orders"
     domain: "sales"
     owner: "sales-data-team@company.com"
     
     schema:
       version: "2.1"
       fields:
         - name: order_id
           type: string
           required: true
         - name: amount
           type: decimal(12,2)
           required: true
     
     quality_sla:
       freshness: "< 1 hour"
       completeness: "> 99.5%"
       accuracy: "> 99.9%"
     
     access:
       classification: "internal"
       approved_consumers: ["marketing-domain", "finance-domain"]
   ```

3. **Self-serve data infrastructure (platform team provides):**
   - Standardized data publishing pipeline (template: ingest → transform → publish → monitor).
   - Shared data catalog with lineage.
   - Automated quality monitoring (each domain configures their thresholds).
   - Self-serve schema registry.

4. **Cross-domain quality enforcement:**

   ```python
   # Automated contract validation (runs on every data product publish)
   def validate_data_product(product_name):
       contract = load_contract(product_name)
       data = read_data_product(product_name)
       
       # Schema validation
       assert_schema_matches(data, contract.schema)
       
       # Quality SLA validation
       freshness = check_freshness(data)
       assert freshness < contract.quality_sla.freshness
       
       completeness = check_completeness(data, contract.schema)
       assert completeness > contract.quality_sla.completeness
       
       # If validation fails, the data product is NOT published
       publish_data_product(product_name)
   ```

5. **Interoperability standards:**
   - All domains use the same table format (Delta Lake or Iceberg).
   - All domains use the same id formats (UUID for entity IDs).
   - All timestamps in UTC.
   - All monetary amounts in cents (integer) or DECIMAL(12,2).

---

### Q9. You discover that a Snowflake role has been granted ACCOUNTADMIN privileges. The role belongs to an ETL service account that runs automated pipelines. What's the risk and how do you fix it?

**Answer:**

**Risk:** ACCOUNTADMIN is the super-admin role in Snowflake. The ETL service account can:
- Read ALL data in the account (including PII, financial data, HR records).
- Drop any database or table.
- Create or modify users and roles.
- View billing and account settings.
- If the service account credentials are compromised, the attacker has full control.

**Immediate fix:**
```sql
-- Revoke ACCOUNTADMIN from the service account
REVOKE ROLE ACCOUNTADMIN FROM USER etl_service;

-- Create a properly scoped role
CREATE ROLE ETL_ROLE;

-- Grant only what's needed
GRANT USAGE ON WAREHOUSE ETL_WH TO ROLE ETL_ROLE;
GRANT USAGE ON DATABASE analytics TO ROLE ETL_ROLE;
GRANT USAGE ON SCHEMA analytics.bronze TO ROLE ETL_ROLE;
GRANT USAGE ON SCHEMA analytics.silver TO ROLE ETL_ROLE;
GRANT SELECT ON ALL TABLES IN SCHEMA analytics.bronze TO ROLE ETL_ROLE;
GRANT INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA analytics.silver TO ROLE ETL_ROLE;
-- Grant CREATE TABLE for new table creation during pipeline runs
GRANT CREATE TABLE ON SCHEMA analytics.silver TO ROLE ETL_ROLE;

-- Assign to the service user
GRANT ROLE ETL_ROLE TO USER etl_service;
ALTER USER etl_service SET DEFAULT_ROLE = ETL_ROLE;
```

**Audit who else has ACCOUNTADMIN:**
```sql
-- List all users with ACCOUNTADMIN
SELECT grantee_name, role, created_on 
FROM SNOWFLAKE.ACCOUNT_USAGE.GRANTS_TO_USERS
WHERE role = 'ACCOUNTADMIN';
```

**Best practices:**
1. **Principle of least privilege:** Service accounts get only the minimum permissions needed.
2. **ACCOUNTADMIN should be held by 2-3 named individuals** (not service accounts), with MFA enabled.
3. **Use SECURITYADMIN for role management** (separate from ACCOUNTADMIN).
4. **Regular access reviews:** Monthly audit of role assignments.
5. **Rotate service account credentials** after revoking excessive privileges (the credentials may have been exposed).

---

### Q10. Your data team needs to implement data lineage tracking. You have dbt models, Airflow DAGs, Spark jobs, and Snowflake views. How do you build end-to-end lineage?

**Answer:**

**Lineage sources and integration:**

1. **dbt lineage (SQL transformation layer):**
   dbt automatically tracks model-to-model dependencies via `ref()` and `source()` functions.

   ```bash
   dbt docs generate  # Produces manifest.json with full lineage graph
   ```
   Lineage: `source('postgres', 'orders')` → `stg_orders` → `fct_orders` → `dim_customers`

2. **Airflow lineage (orchestration layer):**

   ```python
   # Airflow Datasets (2.4+) provide data-aware lineage
   orders_dataset = Dataset("snowflake://analytics/silver/orders")
   
   @task(outlets=[orders_dataset])
   def load_orders():
       # Airflow tracks that this task produces the orders dataset
       ...
   
   @dag(schedule=[orders_dataset])
   def transform_orders():
       # Airflow tracks that this DAG consumes the orders dataset
       ...
   ```

3. **Spark lineage (via OpenLineage):**

   ```python
   # Add OpenLineage listener to Spark
   spark.conf.set("spark.extraListeners", "io.openlineage.spark.agent.OpenLineageSparkListener")
   spark.conf.set("spark.openlineage.transport.type", "http")
   spark.conf.set("spark.openlineage.transport.url", "http://marquez:5000/api/v1/lineage")
   ```
   OpenLineage automatically captures input/output datasets for every Spark job.

4. **Centralized lineage platform:**

   ```
   dbt manifest.json ──┐
   Airflow Datasets ────┼── OpenMetadata / DataHub / Marquez → Lineage UI
   Spark OpenLineage ───┘
   ```

   **Setup with OpenMetadata:**

   ```yaml
   # Ingest dbt lineage
   - type: dbt
     serviceName: analytics
     sourceConfig:
       config:
         dbtManifestFilePath: /artifacts/manifest.json
         dbtCatalogFilePath: /artifacts/catalog.json
   
   # Ingest Snowflake query lineage
   - type: snowflake
     serviceName: snowflake_prod
     sourceConfig:
       config:
         includeQueryLineage: true
   ```

5. **Use cases for lineage:**
   - **Impact analysis:** "If I change `stg_orders`, what dashboards break?" → Follow lineage downstream.
   - **Root cause analysis:** "Why is `fct_revenue` wrong?" → Trace lineage upstream to find the broken source.
   - **GDPR:** "Which tables contain data from the `users` source?" → Follow lineage to find all downstream tables.
   - **Data freshness:** Track when each node in the lineage was last refreshed.

---

### Q11. Your data quality tool reports that 5% of rows in the `fct_orders` table have NULL values in the `customer_id` column. The source system never has NULL customer_ids. Where is the data quality issue?

**Answer:**

**Systematic debugging — trace through the pipeline:**

1. **Check the source (Bronze layer):**

   ```sql
   SELECT COUNT(*) AS total, 
          SUM(CASE WHEN customer_id IS NULL THEN 1 ELSE 0 END) AS null_count
   FROM bronze.raw_orders WHERE date = '2024-03-15';
   -- Result: total=100000, null_count=0 → Source is clean
   ```

2. **Check the Silver layer (transformations):**

   ```sql
   SELECT COUNT(*) AS total,
          SUM(CASE WHEN customer_id IS NULL THEN 1 ELSE 0 END) AS null_count  
   FROM silver.stg_orders WHERE date = '2024-03-15';
   -- Result: total=100000, null_count=5000 → NULLs appear here!
   ```

3. **Inspect the Silver model (dbt SQL):**

   ```sql
   -- stg_orders.sql
   SELECT
     o.order_id,
     c.customer_id,  -- LEFT JOIN: NULLs when no match!
     o.amount
   FROM bronze.raw_orders o
   LEFT JOIN bronze.raw_customers c ON o.customer_id = c.customer_id
   ```
   **Root cause:** The `LEFT JOIN` with `raw_customers` produces NULL `customer_id` when the customer doesn't exist in the customers table. 5% of orders reference customers that haven't been loaded yet (timing issue: orders load before customers).

4. **Fix options:**
   - **Option A:** Change load order — load customers before orders.
   - **Option B:** Use `COALESCE(c.customer_id, o.customer_id)` to preserve the original customer_id when the join doesn't match.
   - **Option C:** Add a data quality test that alerts on this specific issue:

     ```yaml
     - name: customer_id
       tests:
         - not_null:
             config:
               where: "date = current_date"
               severity: error
     ```

5. **Prevention:** Add a source freshness check before the join:

   ```sql
   {% if check_source_freshness('raw_customers') < minutes(30) %}
     -- Safe to proceed
   {% else %}
     {{ exceptions.raise_compiler_error("Customers source is stale!") }}
   {% endif %}
   ```

---

### Q12. Your company acquires another company. You need to merge their data into your data platform. They use different naming conventions, different data types, and have overlapping customer records. How do you approach this?

**Answer:**

**Phase 1 — Discovery and mapping (2-4 weeks):**

1. **Schema comparison:**

   ```
   Your system:                    Acquired company:
   customers.customer_id (UUID)    clients.client_no (INTEGER)
   customers.email (VARCHAR)       clients.email_address (VARCHAR)
   customers.created_at (TIMESTAMP WITH TZ)  clients.registration_date (DATE)
   orders.amount (DECIMAL(12,2))   transactions.total (FLOAT)  ← Problem!
   ```

2. **Data profiling:**

   ```python
   # Profile both systems to understand data distribution
   for table in acquired_tables:
       profile = {
           'row_count': count_rows(table),
           'null_rates': check_nulls(table),
           'unique_counts': check_cardinality(table),
           'date_ranges': check_date_ranges(table),
           'value_distributions': check_distributions(table)
       }
   ```

3. **Create a mapping document:**

   ```yaml
   column_mappings:
     - source: acquired.clients.client_no
       target: customers.customer_id
       transformation: "CAST(client_no AS VARCHAR) || '-ACQ'"  # Prefix to avoid ID collisions
     - source: acquired.clients.email_address
       target: customers.email
       transformation: "LOWER(TRIM(email_address))"
     - source: acquired.transactions.total
       target: orders.amount
       transformation: "CAST(total AS DECIMAL(12,2))"  # Fix FLOAT → DECIMAL
   ```

**Phase 2 — Entity resolution (2-4 weeks):**

4. **Customer deduplication:**

   ```sql
   -- Find overlapping customers (same email in both systems)
   SELECT a.customer_id AS our_id, b.client_no AS their_id, a.email
   FROM our.customers a
   JOIN acquired.clients b ON LOWER(TRIM(a.email)) = LOWER(TRIM(b.email_address));
   ```
   Use fuzzy matching for name-based deduplication (see Week 4 Q10 on entity resolution).

5. **Create a master customer ID mapping table:**

   ```sql
   CREATE TABLE customer_id_mapping (
     master_id UUID,
     our_customer_id UUID,
     acquired_client_no INT,
     match_confidence DECIMAL(3,2),  -- 0.95 = high confidence match
     match_method VARCHAR  -- 'email_exact', 'name_fuzzy', 'phone_exact'
   );
   ```

**Phase 3 — Integration (4-8 weeks):**

6. **Build integration dbt models:**

   ```sql
   -- int_merged_customers.sql
   SELECT master_id, COALESCE(our.email, acq.email) AS email, ...
   FROM customer_id_mapping m
   LEFT JOIN our.customers our ON m.our_customer_id = our.customer_id
   LEFT JOIN acquired.clients acq ON m.acquired_client_no = acq.client_no
   ```

7. **Run both systems in parallel** for 30 days. Compare outputs. Fix discrepancies.

---

### Q13. Your data observability tool (Monte Carlo / Elementary) fires 50 alerts per day. The team is experiencing alert fatigue and ignoring all alerts. How do you fix this?

**Answer:**

1. **Triage existing alerts — classify by impact:**

   ```
   Critical (page immediately): Revenue/finance data quality failures, pipeline SLA breaches
   Warning (Slack channel): Volume anomalies, freshness delays, schema changes
   Info (daily digest): Minor quality variations, expected null rate changes
   Noise (suppress): Known patterns, maintenance windows, expected seasonality
   ```

2. **Reduce noise:**

   ```yaml
   # Adjust sensitivity for noisy monitors
   monitors:
     - table: fct_orders
       column: amount
       test: anomaly_detection
       sensitivity: low        # Was: medium (too many false positives)
       notification: slack_warning  # Not PagerDuty
       
     - table: dim_customers
       column: row_count
       test: volume_anomaly
       expected_change: 0.05   # Allow 5% daily variation (was 1% — too tight)
   ```

3. **Alert routing by severity:**

   ```python
   def route_alert(alert):
       if alert.severity == 'critical' and alert.table in REVENUE_TABLES:
           send_pagerduty(alert)  # Page on-call engineer
       elif alert.severity == 'warning':
           send_slack('#data-quality-warnings', alert)
       elif alert.severity == 'info':
           log_to_dashboard(alert)  # Visible in daily standup, not pushed
   ```

4. **Suppress known patterns:**

   ```yaml
   # Weekend drop in transaction volume is expected
   suppress_rules:
     - table: fct_orders
       metric: row_count
       condition: "day_of_week IN ('Saturday', 'Sunday')"
       expected_change: -0.6  # 60% drop on weekends is normal
   ```

5. **Weekly alert review:**
   - Review all alerts from the past week.
   - For each false positive: tune the threshold, add a suppress rule, or remove the monitor.
   - Target: < 5 actionable alerts per day.

6. **Metrics on alerting effectiveness:**
   - Track: total alerts, false positive rate, time-to-acknowledge, time-to-resolve.
   - If false positive rate > 30%, the alerting system needs tuning.

---

### Q14. Your data pipeline stores PII (emails, phone numbers, addresses) in the Silver layer. A regulatory audit asks you to prove that PII is properly controlled. What evidence do you provide?

**Answer:**

**Evidence package for the auditor:**

1. **Data classification inventory:**

   ```
   Table: silver.stg_customers
   ├── customer_id: Classification = Internal (non-PII)
   ├── email: Classification = Confidential (PII)
   ├── phone: Classification = Confidential (PII)  
   ├── address: Classification = Confidential (PII)
   └── total_orders: Classification = Internal (non-PII)
   
   Applied protections: Column-level masking, encryption at rest (KMS), access limited to 3 roles
   ```

2. **Access control evidence:**

   ```sql
   -- Who can access PII columns?
   SELECT grantee, privilege, table_name, column_name
   FROM SNOWFLAKE.ACCOUNT_USAGE.GRANTS_TO_ROLES 
   WHERE table_name = 'STG_CUSTOMERS';
   
   -- Show masking policies
   SELECT * FROM SNOWFLAKE.ACCOUNT_USAGE.MASKING_POLICIES;
   
   -- Show who actually accessed PII (audit trail)
   SELECT user_name, query_text, start_time
   FROM SNOWFLAKE.ACCOUNT_USAGE.QUERY_HISTORY
   WHERE query_text ILIKE '%stg_customers%email%'
   ORDER BY start_time DESC;
   ```

3. **Encryption evidence:**

   ```bash
   # S3 encryption verification
   aws s3api head-object --bucket data-lake --key silver/customers/data.parquet
   # Shows: "ServerSideEncryption": "aws:kms", "SSEKMSKeyId": "arn:aws:kms:..."
   
   # All objects encrypted?
   aws s3api list-objects-v2 --bucket data-lake --prefix silver/ | \
     jq '.Contents[] | select(.ServerSideEncryption == null)'  # Should return nothing
   ```

4. **Data retention policies:**

   ```
   - Raw PII: Retained for 3 years (regulatory requirement), then deleted.
   - Analytical PII: Masked/pseudonymized in Silver/Gold layers.
   - Backups: Encrypted, retained for 90 days, auto-deleted.
   - Logs: No PII in logs (verified by PII scanner).
   ```

5. **DSAR capability demonstration:**
   - Show the automated DSAR process (from Q1).
   - Demonstrate that a data subject request can be fulfilled within 30 days.

6. **Training records:** Evidence that all data team members completed data privacy training (GDPR/CCPA/HIPAA as applicable).

---

### Q15. Your organization wants to implement data contracts between the engineering team (data producers) and the analytics team (data consumers). The engineering team pushes back, saying it slows them down. How do you convince them?

**Answer:**

**The pitch to engineering:**

1. **Without contracts, you break things unknowingly:**
   "Last month, you renamed a column from `user_id` to `userId`. This broke 3 dashboards, the ML recommendation pipeline, and the finance report. The data team spent 6 hours debugging. If we had a contract, our CI would have flagged this in your PR before it was merged."

2. **Contracts make YOUR life easier:**

   ```yaml
   # Instead of: "Can the data team use our users table?"
   # Answer: "Here's the contract. Anything in the contract is stable. Anything NOT in the contract can change freely."
   
   contract:
     stable_columns:  # These are guaranteed — changing them requires migration notice
       - user_id
       - email
       - created_at
     internal_columns:  # These can change without notice
       - internal_score
       - _debug_flag
   ```
   The engineering team has **more freedom** with internal columns because the contract clearly separates what's stable from what's not.

3. **Contracts prevent "can you add this column?" tickets:**
   Currently, the data team files requests to add columns to the source system. With contracts and a self-serve schema, both teams agree on the interface upfront. Less back-and-forth.

4. **Lightweight implementation:**

   ```yaml
   # It's just a YAML file in their repo
   # CI validates that the database schema matches the contract
   # If they change a stable column, CI blocks the PR
   # If they add a new column, CI auto-updates the contract (no action needed)
   ```

5. **Business impact:** "When data pipelines break, revenue reports are wrong. Last quarter, a schema change caused a $50K overcount in the financial dashboard, which went into a board report. Contracts prevent this."

**Implementation strategy:** Start with one high-impact table (e.g., `users` or `orders`). Prove the value, then expand.

---

### Q16. Your Snowflake account is being audited for SOC 2 compliance. The auditor asks: "How do you ensure that only authorized personnel can access production data?" Walk through your access control architecture.

**Answer:**

**Snowflake access control architecture:**

1. **Role hierarchy (RBAC):**

   ```
   ACCOUNTADMIN (2 named admins with MFA)
   ├── SECURITYADMIN (manages roles and grants)
   ├── SYSADMIN (manages databases and warehouses)
   │   ├── DATA_ADMIN (full access to all data for platform team)
   │   ├── ETL_ROLE (read bronze, write silver/gold)
   │   ├── ANALYST_ROLE (read silver/gold only)
   │   ├── FINANCE_ROLE (read finance-specific views)
   │   └── MARKETING_ROLE (read marketing-specific views)
   └── USERADMIN (manages users)
   ```

2. **Demonstrate access grants:**

   ```sql
   -- Show role grants
   SHOW GRANTS TO ROLE ANALYST_ROLE;
   -- Output: USAGE on warehouse ANALYST_WH, SELECT on gold.*, etc.
   
   -- Show users assigned to roles
   SHOW GRANTS OF ROLE ANALYST_ROLE;
   -- Output: granted to user jane.analyst, john.analyst
   
   -- Prove no excessive privileges
   SHOW GRANTS TO ROLE ETL_ROLE;
   -- Verify: no ACCOUNTADMIN, no access to HR data, etc.
   ```

3. **Authentication controls:**

   ```sql
   -- MFA required for privileged roles
   ALTER USER admin_user SET MINS_TO_BYPASS_MFA = 0;
   
   -- SSO integration (Okta/Azure AD)
   ALTER ACCOUNT SET SAML_IDENTITY_PROVIDER = '{...}';
   
   -- Service accounts use key-pair authentication (no passwords)
   ALTER USER etl_service SET RSA_PUBLIC_KEY = '...';
   ```

4. **Network policies (IP restriction):**

   ```sql
   CREATE NETWORK POLICY prod_access 
     ALLOWED_IP_LIST = ('10.0.0.0/8', '172.16.0.0/12')  -- VPN/office IPs only
     BLOCKED_IP_LIST = ('0.0.0.0/0');
   ALTER ACCOUNT SET NETWORK_POLICY = prod_access;
   ```

5. **Audit trail:**

   ```sql
   -- All logins
   SELECT * FROM SNOWFLAKE.ACCOUNT_USAGE.LOGIN_HISTORY ORDER BY event_timestamp DESC;
   
   -- All data access
   SELECT user_name, role_name, query_text, start_time
   FROM SNOWFLAKE.ACCOUNT_USAGE.QUERY_HISTORY
   WHERE query_text ILIKE '%SELECT%FROM%'
   ORDER BY start_time DESC;
   
   -- All privilege changes
   SELECT * FROM SNOWFLAKE.ACCOUNT_USAGE.GRANTS_TO_ROLES
   WHERE created_on > DATEADD(day, -90, CURRENT_TIMESTAMP);
   ```

6. **Regular access reviews:** Quarterly review of all role assignments. Remove inactive users, revoke unnecessary privileges.

---

### Q17. Your data pipeline processes data from the EU and US. EU data must be processed and stored in the EU (GDPR data residency). You discover that EU customer data is being replicated to a US-region Snowflake account for analytics. How do you fix this?

**Answer:**

**Immediate containment:**
1. Stop the replication pipeline.
2. Delete the EU customer PII data from the US Snowflake account:

   ```sql
   DELETE FROM us_account.analytics.customers WHERE country IN ('DE', 'FR', 'IT', ...);
   -- Or truncate if all data in the table is EU-origin
   ```
3. Verify deletion: `SELECT COUNT(*) FROM customers WHERE country IN (EU countries)` → should be 0.

**Architecture fix — multi-region data platform:**

1. **Separate Snowflake accounts per region:**

   ```
   EU Snowflake (aws-eu-west-1):
   ├── bronze.eu_customers (PII)
   ├── silver.eu_orders (PII)
   └── gold.eu_analytics (PII)
   
   US Snowflake (aws-us-east-1):
   ├── bronze.us_customers
   ├── silver.us_orders
   └── gold.us_analytics
   └── gold.global_aggregates (NO PII — aggregated/anonymized)
   ```

2. **Share aggregated (non-PII) data cross-region:**

   ```sql
   -- EU account: create anonymized aggregate
   CREATE VIEW global_analytics AS
   SELECT country, DATE_TRUNC('month', order_date) AS month,
          COUNT(*) AS order_count, SUM(amount) AS revenue
   FROM gold.eu_analytics
   GROUP BY 1, 2;
   -- No customer_id, no email, no PII
   
   -- Share this view with US account
   CREATE SHARE eu_aggregates;
   GRANT SELECT ON VIEW global_analytics TO SHARE eu_aggregates;
   ```

3. **Pipeline routing by data residency:**

   ```python
   def route_data(record):
       if record['country'] in EU_COUNTRIES:
           target = 'snowflake_eu'
       else:
           target = 'snowflake_us'
       load_to_target(record, target)
   ```

4. **Enforcement:**
   - Tag all tables: `ALTER TABLE customers SET TAG data_residency = 'EU';`
   - IAM policies prevent cross-region S3 access.
   - Automated scanner checks for PII in non-compliant regions weekly.

5. **Report the incident** to the Data Protection Officer (DPO). Depending on severity, may need to notify the relevant supervisory authority.

---

### Q18. You need to implement data anonymization for a development/testing environment. The dev environment should have realistic data but no real PII. How do you approach this?

**Answer:**

**Approach — data masking pipeline:**

```python
# Masking functions
import hashlib
from faker import Faker
fake = Faker()

MASKING_RULES = {
    'email': lambda v: fake.email(),
    'phone': lambda v: fake.phone_number(),
    'name': lambda v: fake.name(),
    'address': lambda v: fake.address(),
    'ssn': lambda v: 'XXX-XX-' + v[-4:] if v else None,
    'credit_card': lambda v: fake.credit_card_number(),
    'date_of_birth': lambda v: fake.date_of_birth(minimum_age=18, maximum_age=90),
    # Consistent masking: same input always produces same output (referential integrity)
    'customer_id': lambda v: hashlib.sha256(v.encode()).hexdigest()[:12],
}
```

**Implementation with dbt:**
```sql
-- models/dev/masked_customers.sql
{{ config(materialized='table', schema='dev') }}

SELECT
    {{ mask_value('customer_id', 'hash') }} AS customer_id,
    {{ mask_value('name', 'fake_name') }} AS name,
    {{ mask_value('email', 'fake_email') }} AS email,
    {{ mask_value('phone', 'fake_phone') }} AS phone,
    -- Non-PII columns: keep as-is
    tier,
    signup_date,
    total_orders
FROM {{ ref('stg_customers') }}
```

**Macro for consistent masking:**
```sql
-- macros/mask_value.sql
{% macro mask_value(column, method) %}
  {% if method == 'hash' %}
    MD5({{ column }} || '{{ var("mask_salt") }}')
  {% elif method == 'fake_email' %}
    CONCAT(MD5({{ column }}), '@masked.dev')
  {% elif method == 'fake_name' %}
    CONCAT('User_', SUBSTR(MD5({{ column }}), 1, 8))
  {% endif %}
{% endmacro %}
```

**Key requirements:**
1. **Referential integrity:** If customer_id "C001" appears in both `customers` and `orders`, the masked value must be the same in both tables. Use hash-based masking (deterministic) not random masking.

2. **Realistic data distribution:** Masked data should have the same statistical properties (number of orders per customer, amount distribution). Only mask the PII values, not the metrics.

3. **Never copy production to dev directly.** Always run through the masking pipeline.

4. **Automated refresh:** Schedule weekly masking job to keep dev data fresh.

5. **Validation:** Scan the dev environment for any PII that leaked through:

   ```python
   scan_for_pii(database='dev')  # Check for email patterns, SSN patterns, etc.
   ```

---

### Q19. Your Great Expectations suite has 200 expectations but takes 3 hours to run because it validates against full production tables (billions of rows). How do you optimize it?

**Answer:**

1. **Sample-based validation:**

   ```python
   # Instead of validating all 2B rows, sample 100K
   batch = context.get_batch(
       batch_kwargs={
           "datasource": "snowflake",
           "query": "SELECT * FROM fct_orders TABLESAMPLE (100000 ROWS)"
       }
   )
   ```
   Statistical properties (null rates, value distributions, ranges) are well-represented with 100K rows. Full-table scans are only needed for uniqueness/completeness checks.

2. **Partition-based validation:**

   ```python
   # Only validate today's partition
   batch = context.get_batch(
       batch_kwargs={
           "datasource": "snowflake",
           "query": "SELECT * FROM fct_orders WHERE date = CURRENT_DATE"
       }
   )
   ```

3. **Tier expectations by frequency:**

   ```python
   # Critical (every pipeline run): schema, not_null, uniqueness
   critical_suite = context.get_expectation_suite("orders_critical")
   critical_suite.add_expectation(ExpectColumnValuesToNotBeNull(column="order_id"))
   
   # Standard (daily): value ranges, distribution
   daily_suite = context.get_expectation_suite("orders_daily")
   
   # Comprehensive (weekly): cross-table reconciliation, full-table uniqueness
   weekly_suite = context.get_expectation_suite("orders_weekly")
   ```

4. **Push computation to the database:**

   ```python
   # Use SQL-based expectations (run as SQL queries in Snowflake, not Python)
   ExpectColumnValuesToBeBetween(column="amount", min_value=0, max_value=1000000)
   # GE translates this to: SELECT COUNT(*) FROM table WHERE amount NOT BETWEEN 0 AND 1000000
   # The database does the work, not Python
   ```

5. **Parallel execution:**

   ```python
   # Run expectation suites in parallel across tables
   from concurrent.futures import ThreadPoolExecutor
   
   with ThreadPoolExecutor(max_workers=10) as executor:
       futures = [executor.submit(validate_table, table) for table in tables]
   ```

6. **Cache results:** Store validation results in a database. Only re-validate if the source data has changed since the last validation (check table modification timestamp).

---

### Q20. A machine learning team trains a model on historical data from your warehouse. They discover the model performs poorly because the training data has quality issues: duplicate records, inconsistent categories, and missing values that weren't caught. How do you prevent this?

**Answer:**

**The ML team's data quality needs are different from BI's:**

1. **Data quality profile for ML features:**

   ```python
   # Generate a data quality report specifically for ML consumption
   ml_profile = {
       'completeness': {col: null_rate(col) for col in feature_columns},
       'uniqueness': {col: duplicate_rate(col) for col in id_columns},
       'consistency': check_category_consistency(category_columns),
       'distribution': {col: describe_distribution(col) for col in numeric_columns},
       'temporal_stability': check_for_distribution_drift(feature_columns, window='30d'),
       'outlier_rate': {col: outlier_percentage(col, method='iqr') for col in numeric_columns}
   }
   ```

2. **Dedicated ML feature store with quality gates:**

   ```sql
   -- dbt model: ml_features_customers
   {{ config(
       materialized='table',
       tags=['ml_feature_store'],
       meta={'quality_tier': 'ml_ready'}
   ) }}
   
   WITH deduped AS (
       SELECT *, ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY updated_at DESC) AS rn
       FROM {{ ref('stg_customers') }}
   ),
   cleaned AS (
       SELECT
           customer_id,
           COALESCE(tier, 'unknown') AS tier,  -- Handle nulls explicitly
           CASE 
               WHEN tier IN ('Gold', 'GOLD', 'gold') THEN 'gold'
               WHEN tier IN ('Silver', 'SILVER', 'silver') THEN 'silver'
               ELSE LOWER(TRIM(tier))
           END AS tier_normalized,  -- Consistent categories
           COALESCE(total_orders, 0) AS total_orders,
           CASE WHEN total_spend < 0 OR total_spend > 1000000 THEN NULL 
                ELSE total_spend END AS total_spend  -- Clip outliers
       FROM deduped WHERE rn = 1  -- Remove duplicates
   )
   SELECT * FROM cleaned
   ```

3. **dbt tests for ML feature tables:**

   ```yaml
   models:
     - name: ml_features_customers
       tests:
         - dbt_utils.equal_rowcount:
             compare_model: ref('stg_customers')  # No rows lost in dedup? Investigate!
       columns:
         - name: customer_id
           tests: [unique, not_null]  # ML can't handle duplicate IDs
         - name: tier_normalized
           tests:
             - accepted_values:
                 values: ['gold', 'silver', 'bronze', 'unknown']
                 # Catches new categories that ML model wasn't trained on
         - name: total_spend
           tests:
             - dbt_utils.accepted_range:
                 min_value: 0
                 max_value: 1000000
   ```

4. **Data drift monitoring:**

   ```python
   # Compare current feature distributions with training data distributions
   from evidently import ColumnMapping, Report
   from evidently.metrics import DataDriftTable
   
   report = Report(metrics=[DataDriftTable()])
   report.run(reference_data=training_data, current_data=current_data)
   # If significant drift detected → alert ML team, retrain model
   ```

5. **Feature store with versioning:** Serve ML features from a versioned feature store (Feast, Tecton). Each model version pins to a specific feature version — when features change, the ML team explicitly upgrades.

---

### Q21. Your data pipeline processes financial transactions and must maintain an audit trail showing every transformation applied to each record. How do you implement this?

**Answer:**

**Approach — Immutable Bronze layer + transformation metadata:**

1. **Bronze layer is immutable (never modified):**

   ```
   s3://data-lake/bronze/transactions/2024-03-15/raw_data.parquet
   ```
   Raw data is write-once, append-only. Every record can be traced back to its original source file.

2. **Each transformation adds metadata columns:**

   ```sql
   -- Silver model: add transformation tracking
   SELECT
     transaction_id,
     amount,
     currency,
     -- Transformation metadata
     '{{ invocation_id }}' AS dbt_run_id,         -- Which dbt run processed this
     '{{ run_started_at }}' AS processed_at,       -- When it was processed
     '{{ this.name }}' AS source_model,            -- Which model produced this
     MD5(CONCAT(transaction_id, amount, currency)) AS record_hash,  -- For change detection
     'bronze.raw_transactions' AS source_table     -- Where the data came from
   FROM {{ source('banking', 'raw_transactions') }}
   ```

3. **Delta Lake / Iceberg versioning:**

   ```sql
   -- Every change is versioned (time travel)
   SELECT * FROM silver.transactions VERSION AS OF 5;  -- Version 5
   SELECT * FROM silver.transactions AT(TIMESTAMP => '2024-03-15 10:00:00');
   
   -- See the full history of changes
   DESCRIBE HISTORY silver.transactions;
   ```

4. **Audit log table:**

   ```sql
   CREATE TABLE audit.transformation_log (
     run_id VARCHAR,
     model_name VARCHAR,
     run_started_at TIMESTAMP,
     rows_inserted INT,
     rows_updated INT,
     rows_deleted INT,
     source_tables ARRAY,
     sql_hash VARCHAR,  -- Hash of the SQL that produced the data
     run_status VARCHAR
   );
   ```

5. **For individual record auditing (financial compliance):**

   ```sql
   -- Trace a single transaction through all pipeline stages
   SELECT 'bronze' AS layer, * FROM bronze.raw_transactions WHERE transaction_id = 'TX001'
   UNION ALL
   SELECT 'silver', * FROM silver.transactions WHERE transaction_id = 'TX001'
   UNION ALL
   SELECT 'gold', * FROM gold.fct_daily_settlements WHERE transaction_id = 'TX001';
   ```

---

### Q22. Your data team debates whether to use Snowflake's row access policies or secure views for multi-tenant data isolation. What are the trade-offs?

**Answer:**

| Feature | Row Access Policies | Secure Views |
|---------|-------------------|--------------|
| **Implementation** | Policy attached to base table. Filters applied automatically to ALL queries. | Separate view per tenant/role. Users query the view. |
| **Risk of bypass** | Low — policy enforced by Snowflake engine, can't be bypassed even by table owner | Higher — users might query base table directly if permissions aren't locked down |
| **Maintenance** | One policy, one table. Scales to 1000+ tenants without new views. | One view per tenant or complex view with `CURRENT_ROLE()` logic. |
| **Performance** | Slight overhead per query (policy evaluation) | No overhead if simple filter, but secure views prevent some optimizations |
| **Visibility** | Transparent — users query the table and see only their rows. Don't even know about other tenants' data. | Explicit — users know they're querying a view |
| **Complexity** | Requires Enterprise Edition ($$) | Available on all Snowflake editions |

**Row Access Policy example:**
```sql
CREATE ROW ACCESS POLICY tenant_isolation AS (tenant_id VARCHAR) RETURNS BOOLEAN ->
  EXISTS (
    SELECT 1 FROM tenant_role_mapping 
    WHERE role_name = CURRENT_ROLE() AND tenant_id = tenant_id
  );

ALTER TABLE fct_orders ADD ROW ACCESS POLICY tenant_isolation ON (tenant_id);

-- Now: SELECT * FROM fct_orders automatically filters by tenant
-- User with ACME_ROLE sees only ACME data, without any WHERE clause
```

**Secure View example:**
```sql
CREATE SECURE VIEW tenant_orders AS
SELECT * FROM fct_orders 
WHERE tenant_id IN (SELECT tenant_id FROM tenant_role_mapping WHERE role_name = CURRENT_ROLE());

-- Users query the view
SELECT * FROM tenant_orders;
```

**My recommendation:**
- **Enterprise Edition:** Use Row Access Policies. Cleaner, more secure, scales better.
- **Standard Edition:** Use Secure Views. Lock down base table access with `REVOKE SELECT ON fct_orders FROM ROLE analyst`.
- **Critical requirement:** Whichever you use, **revoke direct access to base tables** from non-admin roles. Only DATA_ADMIN should access base tables directly.

---

### Q23. Your pipeline uses dbt snapshots (SCD Type 2) for tracking customer changes. After 2 years, the snapshot table has grown to 500M rows (vs. 10M current customers). Query performance is degrading. How do you manage this?

**Answer:**

**Problem:** SCD Type 2 keeps every historical version. 10M customers × ~50 changes each over 2 years = 500M rows. Queries for "current state" scan all 500M rows.

**Solutions:**

1. **Separate current and historical views:**

   ```sql
   -- Current customers (fast)
   CREATE VIEW current_customers AS
   SELECT * FROM {{ ref('scd_customers') }} WHERE dbt_valid_to IS NULL;
   -- This is what 95% of queries should use
   
   -- Historical queries (when needed)
   SELECT * FROM {{ ref('scd_customers') }}
   WHERE customer_id = 'C001' 
   AND '2023-06-15' BETWEEN dbt_valid_from AND COALESCE(dbt_valid_to, '9999-12-31');
   ```

2. **Cluster the snapshot table:**

   ```sql
   ALTER TABLE scd_customers CLUSTER BY (dbt_valid_to, customer_id);
   ```
   Clustering by `dbt_valid_to` puts all current records (NULL) together — queries for current state skip historical partitions.

3. **Partition the snapshot table:**

   ```sql
   -- In Snowflake, clustering achieves similar effect
   -- In Delta Lake/Spark:
   df.write.partitionBy("is_current").format("delta").save(...)
   -- Where is_current = (dbt_valid_to IS NULL)
   ```

4. **Archive old history:**

   ```sql
   -- Move changes older than 1 year to an archive table
   INSERT INTO scd_customers_archive
   SELECT * FROM scd_customers 
   WHERE dbt_valid_to IS NOT NULL AND dbt_valid_to < DATEADD(year, -1, CURRENT_DATE);
   
   DELETE FROM scd_customers 
   WHERE dbt_valid_to IS NOT NULL AND dbt_valid_to < DATEADD(year, -1, CURRENT_DATE);
   ```

5. **Materialized view for current state:**

   ```sql
   CREATE MATERIALIZED VIEW mv_current_customers AS
   SELECT * FROM scd_customers WHERE dbt_valid_to IS NULL;
   ```
   Most queries use the materialized view — fast, pre-filtered.

---

### Q24. Your company's data retention policy says: "Delete personal data after 3 years." How do you implement automated data retention across your data platform?

**Answer:**

**Implementation — retention pipeline:**

1. **Tag tables with retention policy:**

   ```yaml
   # dbt meta tags
   models:
     - name: stg_customers
       meta:
         retention_days: 1095  # 3 years
         retention_column: created_at
         contains_pii: true
     - name: fct_page_views
       meta:
         retention_days: 365  # 1 year (non-PII, shorter retention)
         retention_column: event_date
         contains_pii: false
   ```

2. **Automated retention DAG:**

   ```python
   @dag(schedule='0 3 * * 0')  # Weekly on Sunday at 3 AM
   def data_retention():
       
       @task
       def get_retention_policies():
           # Read from dbt manifest or a retention config table
           return query("""
               SELECT table_name, retention_days, retention_column 
               FROM data_governance.retention_policies
               WHERE is_active = true
           """)
       
       @task
       def apply_retention(table_name, retention_days, retention_column):
           cutoff_date = datetime.now() - timedelta(days=retention_days)
           
           # For Delta Lake tables: DELETE + VACUUM
           spark.sql(f"""
               DELETE FROM {table_name} 
               WHERE {retention_column} < '{cutoff_date.isoformat()}'
           """)
           spark.sql(f"VACUUM {table_name} RETAIN 0 HOURS")
           
           # Log the retention action
           log_retention_action(table_name, cutoff_date, rows_deleted)
       
       policies = get_retention_policies()
       for policy in policies:
           apply_retention(policy['table_name'], policy['retention_days'], policy['retention_column'])
   ```

3. **For partitioned tables (most efficient):**

   ```sql
   -- Drop entire partitions instead of row-level deletes
   ALTER TABLE fct_page_views DROP PARTITION (event_date < '2023-03-15');
   ```
   Partition drops are instant (metadata operation), while row-level deletes require rewriting files.

4. **For Snowflake:**

   ```sql
   -- Use Snowflake task for automated retention
   CREATE TASK retention_cleanup
     WAREHOUSE = ops_wh
     SCHEDULE = 'USING CRON 0 3 * * 0 UTC'
   AS
     DELETE FROM customers WHERE created_at < DATEADD(year, -3, CURRENT_DATE);
   ```

5. **Audit trail for compliance:**

   ```sql
   CREATE TABLE retention_audit_log (
       execution_date TIMESTAMP,
       table_name VARCHAR,
       retention_policy VARCHAR,
       rows_deleted INT,
       cutoff_date DATE,
       executed_by VARCHAR DEFAULT CURRENT_USER
   );
   ```

6. **Backup considerations:** Retention must also apply to backups. S3 lifecycle policies expire old backups:

   ```hcl
   resource "aws_s3_bucket_lifecycle_configuration" "backup_retention" {
     rule {
       id     = "expire-old-backups"
       status = "Enabled"
       expiration { days = 1095 }  # 3 years
       filter { prefix = "backups/" }
     }
   }
   ```

---

### Q25. Your organization wants to adopt a data quality scoring system. Each table should have a "quality score" that stakeholders can see on the data catalog. How do you design this?

**Answer:**

**Quality score framework:**

```python
QUALITY_DIMENSIONS = {
    'completeness': {
        'weight': 0.25,
        'metric': 'percentage of non-null values in required columns',
    },
    'uniqueness': {
        'weight': 0.20,
        'metric': 'percentage of unique values in primary key columns',
    },
    'freshness': {
        'weight': 0.20,
        'metric': 'time since last data update vs SLA',
    },
    'accuracy': {
        'weight': 0.20,
        'metric': 'percentage of rows passing business rule validations',
    },
    'consistency': {
        'weight': 0.15,
        'metric': 'referential integrity pass rate (FK relationships valid)',
    },
}

def compute_quality_score(table_name):
    scores = {}
    
    # Completeness: % of non-null values in required columns
    required_cols = get_required_columns(table_name)
    null_rates = [null_rate(table_name, col) for col in required_cols]
    scores['completeness'] = 1 - (sum(null_rates) / len(null_rates))
    
    # Uniqueness: primary key uniqueness
    pk = get_primary_key(table_name)
    total = row_count(table_name)
    unique = distinct_count(table_name, pk)
    scores['uniqueness'] = unique / total
    
    # Freshness: is data current?
    last_update = get_last_update(table_name)
    sla_hours = get_freshness_sla(table_name)
    hours_since_update = (now() - last_update).total_seconds() / 3600
    scores['freshness'] = min(1.0, sla_hours / max(hours_since_update, 1))
    
    # Accuracy: dbt test pass rate
    test_results = get_dbt_test_results(table_name)
    scores['accuracy'] = test_results['passed'] / test_results['total']
    
    # Consistency: FK integrity
    fk_checks = check_referential_integrity(table_name)
    scores['consistency'] = fk_checks['valid'] / fk_checks['total']
    
    # Weighted total
    total_score = sum(scores[dim] * QUALITY_DIMENSIONS[dim]['weight'] for dim in scores)
    return round(total_score * 100, 1)  # 0-100 scale
```

**Display in data catalog:**
```
Table: gold.fct_orders
Quality Score: 94.2 / 100 ✅
├── Completeness: 99.1% ✅
├── Uniqueness: 100.0% ✅
├── Freshness: 97.5% ✅ (updated 45 min ago, SLA: 1 hour)
├── Accuracy: 98.3% ⚠️ (2 dbt tests with warnings)
└── Consistency: 96.2% ⚠️ (3.8% orders reference missing customers)
```

**Implementation:**
- Compute scores daily via an Airflow DAG.
- Store in a `data_quality_scores` table.
- Display in the data catalog (OpenMetadata/DataHub dashboard).
- Alert if score drops below threshold (e.g., <90%).

---

### Q26. Your team uses Elementary (dbt-native data observability). It detects a volume anomaly: the `fct_orders` table received 0 rows today instead of the usual 100K. But the pipeline shows as "succeeded." What happened?

**Answer:**

**The pipeline "succeeded" because no task failed** — but the source had no data. The pipeline correctly processed zero records.

**Diagnosis:**

1. **Check the source:**

   ```sql
   -- Is the source empty for today?
   SELECT COUNT(*) FROM bronze.raw_orders WHERE date = CURRENT_DATE;
   -- Result: 0 → No source data arrived
   ```

2. **Why no source data?**
   - Source system outage (check with the source team).
   - File delivery delayed (SFTP file hasn't arrived yet).
   - Timezone issue (source delivers in a different timezone, data will arrive later).
   - Source schema changed (data is flowing but to a different table/path).

3. **Why didn't the pipeline catch this?**
   The pipeline has no **source freshness check** or **row count validation**.

**Fix — add volume guardrails:**

```yaml
# dbt source freshness check
sources:
  - name: orders_system
    tables:
      - name: raw_orders
        loaded_at_field: _loaded_at
        freshness:
          warn_after: {count: 6, period: hour}
          error_after: {count: 12, period: hour}

# dbt test: minimum row count
tests:
  - dbt_utils.recency:
      model: ref('fct_orders')
      datepart: hour
      field: order_date
      interval: 12  # Fail if no data in 12 hours
```

```python
# Airflow: check source data before processing
@task
def validate_source_data():
    count = query("SELECT COUNT(*) FROM bronze.raw_orders WHERE date = CURRENT_DATE")
    if count == 0:
        raise AirflowSkipException("No source data for today — skipping pipeline")
    if count < expected_minimum * 0.5:
        raise AirflowException(f"Source data volume too low: {count} rows (expected ~{expected_minimum})")
```

**Elementary configuration for volume anomaly:**
```yaml
# Elementary: configure volume monitoring
models:
  - name: fct_orders
    tests:
      - elementary.volume_anomalies:
          timestamp_column: order_date
          sensitivity: 3  # Standard deviations
```

---

### Q27. Your company needs to implement "data contracts" between microservices (producers) and the data platform (consumer). A microservice changes its event schema, breaking your Kafka consumers. How do you prevent this?

**Answer:**

**Schema Registry with compatibility enforcement:**

1. **Confluent Schema Registry setup:**

   ```bash
   # Set compatibility mode to BACKWARD (consumer-first safety)
   curl -X PUT http://schema-registry:8081/config/orders-value \
     -H "Content-Type: application/json" \
     -d '{"compatibility": "BACKWARD"}'
   ```

2. **Compatibility modes explained:**
   | Mode | Rule | Example |
   |------|------|---------|
   | BACKWARD | New schema can read old data | Add optional field, remove field with default |
   | FORWARD | Old schema can read new data | Remove optional field, add field with default |
   | FULL | Both BACKWARD and FORWARD | Only add/remove optional fields with defaults |
   | NONE | No compatibility checking | Any change allowed (dangerous) |

3. **Producer-side enforcement:**

   ```python
   from confluent_kafka.avro import AvroProducer
   
   # Producer registers schema automatically
   # If schema is incompatible with the configured mode, registration FAILS
   producer = AvroProducer({
       'bootstrap.servers': 'broker:9092',
       'schema.registry.url': 'http://schema-registry:8081'
   }, default_value_schema=new_schema)
   
   # If the microservice tries to remove a required field (breaking BACKWARD compat):
   # Schema Registry rejects the registration → producer can't start → deploy blocked
   ```

4. **CI/CD integration:**

   ```yaml
   # In the microservice CI pipeline:
   - name: Validate schema compatibility
     run: |
       # Test new schema against Schema Registry
       curl -X POST http://schema-registry:8081/compatibility/subjects/orders-value/versions/latest \
         -H "Content-Type: application/json" \
         -d '{"schema": "$(cat new_schema.avsc)"}'
       # Returns: {"is_compatible": true/false}
       # If false → CI fails → PR can't merge
   ```

5. **Consumer resilience (defense in depth):**

   ```python
   # Consumer uses schema-aware deserializer
   # Automatically handles schema evolution (new fields get defaults)
   consumer = AvroConsumer({
       'group.id': 'data-platform',
       'schema.registry.url': 'http://schema-registry:8081'
   })
   ```

6. **Breaking change process:**
   If a breaking change IS needed:
   1. Create a new topic version: `orders-v2`.
   2. Producer publishes to both `orders-v1` and `orders-v2` during transition.
   3. Consumer migrates to `orders-v2`.
   4. Decommission `orders-v1` after all consumers have migrated.

---

### Q28. Your data platform stores 100TB of data. The CTO asks: "How much of our data is actually used?" How do you find out?

**Answer:**

**Data usage analysis:**

1. **Snowflake query history analysis:**

   ```sql
   -- Which tables are queried (and how often)?
   SELECT 
       accessed_objects.value:objectName::STRING AS table_name,
       COUNT(DISTINCT query_id) AS query_count,
       COUNT(DISTINCT user_name) AS unique_users,
       MAX(start_time) AS last_accessed
   FROM SNOWFLAKE.ACCOUNT_USAGE.ACCESS_HISTORY,
        LATERAL FLATTEN(input => base_objects_accessed) accessed_objects
   WHERE start_time > DATEADD(month, -3, CURRENT_TIMESTAMP)
   GROUP BY 1
   ORDER BY query_count DESC;
   ```

2. **Find unused tables:**

   ```sql
   -- Tables never queried in the last 90 days
   SELECT t.table_catalog, t.table_schema, t.table_name, 
          t.bytes / (1024*1024*1024) AS size_gb,
          t.row_count
   FROM SNOWFLAKE.ACCOUNT_USAGE.TABLES t
   LEFT JOIN (
       SELECT DISTINCT accessed_objects.value:objectName::STRING AS table_name
       FROM SNOWFLAKE.ACCOUNT_USAGE.ACCESS_HISTORY,
            LATERAL FLATTEN(input => base_objects_accessed) accessed_objects
       WHERE start_time > DATEADD(day, -90, CURRENT_TIMESTAMP)
   ) used ON t.table_name = used.table_name
   WHERE used.table_name IS NULL AND t.bytes > 0
   ORDER BY t.bytes DESC;
   ```

3. **S3 data lake usage:**

   ```bash
   # S3 access logs: which prefixes are accessed?
   aws s3api get-bucket-logging --bucket data-lake
   # Parse access logs to find unaccessed prefixes
   
   # S3 Storage Lens: visual breakdown of storage by prefix
   ```

4. **Typical findings:**
   - 60-70% of data is in "staging/temp" tables that were never cleaned up.
   - 20% is in tables that were queried once (by the person who created them).
   - 10-15% is actively used by dashboards and pipelines.
   - Cost savings: deleting unused data at $23/TB/month (S3) + Snowflake storage → significant.

5. **Action plan:**

   ```
   Tier 1 (< 90 days unused, no owner): Archive to S3 Glacier, notify team, delete after 30 days if no objection.
   Tier 2 (90-180 days unused): Tag as "candidate for deletion," require owner to justify retention.
   Tier 3 (> 180 days unused): Delete (with backup).
   ```

6. **Prevention:** Implement table lifecycle policies — staging tables auto-delete after 7 days, dev schemas auto-delete after 30 days.

---

### Q29. Your data pipeline handles credit card transactions. PCI DSS requires that card numbers are never stored in plaintext. But analysts need to query transactions by card. How do you implement this?

**Answer:**

**Tokenization — replace card numbers with non-reversible tokens:**

1. **Tokenization at ingestion:**

   ```python
   import hashlib
   
   def tokenize_card(card_number, salt):
       """One-way hash — can't reverse to get the card number."""
       return hashlib.sha256(f"{card_number}{salt}".encode()).hexdigest()
   
   # Or use a tokenization service (AWS Payment Cryptography, Vault Transit)
   def tokenize_card_vault(card_number):
       response = vault_client.write('transit/encrypt/payment-key', 
                                      plaintext=base64.b64encode(card_number.encode()))
       return response['data']['ciphertext']  # tok_v1:xxxxxxxxxxxxx
   ```

2. **Storage structure:**

   ```sql
   -- Tokenized transaction table (analysts can query)
   transactions (
     transaction_id UUID,
     card_token VARCHAR,          -- 'tok_abc123def456' (not the real card number)
     card_last_four VARCHAR(4),   -- '4242' (for display purposes)
     card_brand VARCHAR,          -- 'visa' (for analytics)
     amount DECIMAL(12,2),
     merchant_name VARCHAR,
     transaction_date TIMESTAMP
   )
   
   -- Token vault (restricted access, separate system)
   card_tokens (
     token VARCHAR PRIMARY KEY,
     encrypted_card_number BYTEA,  -- Encrypted with HSM/KMS
     created_at TIMESTAMP
   )
   ```

3. **Analyst queries work on tokens:**

   ```sql
   -- "Show all transactions for a specific card"
   -- Step 1: Analyst provides card number to a secure API
   -- Step 2: API returns the token
   -- Step 3: Analyst queries with the token
   SELECT * FROM transactions WHERE card_token = 'tok_abc123def456';
   
   -- "Group transactions by card" (token is unique per card — works for aggregation)
   SELECT card_token, COUNT(*) AS tx_count, SUM(amount) AS total_spend
   FROM transactions GROUP BY card_token;
   ```

4. **Column-level masking for card_last_four:**

   ```sql
   CREATE MASKING POLICY mask_card_last_four AS (val VARCHAR) RETURNS VARCHAR ->
     CASE
       WHEN CURRENT_ROLE() IN ('PCI_ADMIN') THEN val
       ELSE '****'
     END;
   ```

5. **PCI DSS compliance checklist:**
   - [ ] Card numbers never stored in plaintext (tokenized or encrypted)
   - [ ] Token vault is in a separate, restricted network segment
   - [ ] Encryption keys managed by HSM/KMS (not in application code)
   - [ ] Access to card data limited to PCI-scoped roles
   - [ ] All access to card data is logged and auditable
   - [ ] Card data in transit is always encrypted (TLS 1.2+)
   - [ ] Regular penetration testing of the tokenization system

---

### Q30. Your data observability platform detects a "silent failure" — the pipeline ran successfully but produced incorrect results (revenue is 2x higher than expected). How do you build systems to catch this type of issue?

**Answer:**

**Silent failures are the hardest to detect** because no technical error occurs — the pipeline completes successfully but the output is wrong.

**Detection strategies:**

1. **Statistical anomaly detection (automated):**

   ```yaml
   # Elementary or Monte Carlo configuration
   monitors:
     - table: gold.fct_daily_revenue
       column: total_revenue
       test: column_anomalies
       method: z_score
       sensitivity: 3  # Alert if value is > 3 standard deviations from mean
       
     - table: gold.fct_daily_revenue
       column: row_count
       test: volume_anomalies
       sensitivity: 3
   ```

2. **Business rule validations:**

   ```sql
   -- Custom dbt test: revenue sanity checks
   -- tests/assert_revenue_sanity.sql
   WITH daily_revenue AS (
       SELECT date, SUM(revenue) AS total
       FROM {{ ref('fct_daily_revenue') }}
       WHERE date = CURRENT_DATE
       GROUP BY date
   ),
   historical_avg AS (
       SELECT AVG(total) AS avg_revenue, STDDEV(total) AS std_revenue
       FROM (
           SELECT date, SUM(revenue) AS total
           FROM {{ ref('fct_daily_revenue') }}
           WHERE date BETWEEN CURRENT_DATE - 30 AND CURRENT_DATE - 1
           GROUP BY date
       )
   )
   SELECT d.date, d.total, h.avg_revenue
   FROM daily_revenue d, historical_avg h
   WHERE d.total > h.avg_revenue + (3 * h.std_revenue)  -- Revenue is 3σ above normal
      OR d.total < h.avg_revenue - (3 * h.std_revenue)  -- Or 3σ below normal
   ```

3. **Cross-system reconciliation:**

   ```python
   @task
   def reconcile_revenue():
       # Compare multiple independent calculations of the same metric
       warehouse_revenue = query("SELECT SUM(amount) FROM gold.fct_orders WHERE date = CURRENT_DATE")
       source_revenue = query_source("SELECT SUM(amount) FROM production.orders WHERE date = CURRENT_DATE")
       payment_revenue = query("SELECT SUM(amount) FROM gold.fct_payments WHERE date = CURRENT_DATE")
       
       discrepancies = []
       if abs(warehouse_revenue - source_revenue) / source_revenue > 0.01:
           discrepancies.append(f"Warehouse vs Source: {warehouse_revenue} vs {source_revenue}")
       if abs(warehouse_revenue - payment_revenue) / warehouse_revenue > 0.05:
           discrepancies.append(f"Orders vs Payments: {warehouse_revenue} vs {payment_revenue}")
       
       if discrepancies:
           alert_critical(f"Revenue reconciliation failures: {discrepancies}")
   ```

4. **Trend-based monitoring:**

   ```python
   # Day-over-day, week-over-week comparisons
   today = query("SELECT SUM(revenue) FROM fct_daily_revenue WHERE date = CURRENT_DATE")
   yesterday = query("SELECT SUM(revenue) FROM fct_daily_revenue WHERE date = CURRENT_DATE - 1")
   last_week = query("SELECT SUM(revenue) FROM fct_daily_revenue WHERE date = CURRENT_DATE - 7")
   
   dod_change = (today - yesterday) / yesterday
   wow_change = (today - last_week) / last_week
   
   if dod_change > 0.5:  # 50% day-over-day increase
       alert(f"Revenue increased {dod_change:.0%} vs yesterday — verify!")
   ```

5. **Root cause of the 2x revenue scenario:**
   Common causes: duplicate records from a faulty join (fanout), a `UNION ALL` that should be `UNION`, a missing deduplication step, or a changed data source that now includes test/demo data.

**Key principle:** Data observability must validate the DATA (not just the pipeline). A pipeline can succeed technically while producing garbage data. Build checks that validate business meaning, not just execution status.

## Review questions

**1. Why accept the empty C partition?**

Its owner explicitly declared zero rows and delivered evidence of completion.

**2. What does the deficit for A prove?**

Only a count mismatch. Reconcile keys and rejected records before blaming the producer.

**3. Who decides when to publish?**

The data contract should state the deadline, escalation owner and whether consumers may receive partial results.
