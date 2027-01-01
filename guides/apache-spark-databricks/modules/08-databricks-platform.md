# Module 08 — Databricks Platform

> **TLDR:** How Databricks is put together (control plane, compute plane, Unity Catalog, compute, runtimes, secrets, Connect, CLI and API) and how to configure each piece for cost, security and reliability.

## What you'll be able to do

- Describe the control plane / data plane split (classic and serverless), what data crosses which boundary, and the networking consequences.
- Compare Databricks on AWS, Azure and GCP and predict where behaviour or features differ.
- Design a Unity Catalog metastore, catalog, schema and storage layout, and reason about privileges, ownership, lineage and managed vs external objects.
- Choose compute (all-purpose, job, serverless, single node, pools, policies), size and configure it, and choose a Databricks Runtime version deliberately.
- Secure a workspace with ACLs, UC grants, secret scopes and service principals.
- Develop locally with Databricks Connect, and automate with the CLI and REST API.

Prerequisites: [Module 01 (Spark architecture)](01-spark-fundamentals.md), [Module 05 (performance)](05-performance-tuning.md), [Module 06 (Delta Lake)](06-delta-lake.md). Follow-ups: [Module 09 (Workflows and Jobs)](09-workflows-and-jobs.md), [Module 14 (Security and compliance)](14-security-and-compliance.md), [Module 16 (Cloud integration)](16-cloud-integration.md).

Target: current Databricks (Unity Catalog, Photon, serverless). Databricks ships changes continuously; wherever a limit or default is volatile, this page says so and points to the docs rather than asserting a number.

How to read this module: sections 1-3 are the mental model (where things run, who may touch what). Sections 4-10 are the compute and developer surface. Sections 11-15 are security and automation. Most interview questions about "the Databricks platform" are really about sections 1, 3, 7 and 11.

---

## 1. Architecture: control plane and compute plane

Databricks is a managed lakehouse platform: Apache Spark (plus Photon, Delta Lake, MLflow, Unity Catalog) delivered as a SaaS control plane that orchestrates compute in your cloud account (classic) or in Databricks' account (serverless).

### Why the split exists

Databricks operates the *brains* (scheduling, UI, metadata, governance) as multi-tenant SaaS, while the *muscle* (VMs that touch your data) runs where your data and network controls already are. Three properties follow, and they drive most architecture discussions:

1. **Data residency**: executors read table bytes directly from S3/ADLS/GCS. Data does not pass through the control plane, so the control plane does not scale with data volume and your bucket policies remain the last line of defence.
2. **Blast radius**: a compromised or misconfigured notebook can reach only what its compute's network and credentials allow. This is why removing instance profiles and relying on UC-vended credentials (section 3) matters.
3. **Operational trade-off**: classic compute gives full control (custom VPC, init scripts, instance types) at the price of slower start and more configuration. Serverless removes the infrastructure work but runs compute in Databricks' account, so you govern its egress with Databricks network policies and network connectivity configurations (NCCs) instead of your own routing.

```mermaid
flowchart LR
  U["User or CI"] --> UI
  subgraph CP["Control plane - Databricks account"]
    UI["Web app and REST API"]
    SCH["Jobs scheduler"]
    CM["Cluster manager"]
    UCS["Unity Catalog service"]
  end
  subgraph CL["Classic compute plane - your account"]
    DRV["Driver VM"] --> EX["Executor VMs"]
  end
  subgraph SL["Serverless compute plane - Databricks account"]
    SV["Serverless compute"]
  end
  CM -- "launch VMs via cloud API" --> DRV
  DRV -- "outbound SCC tunnel" --> UI
  EX -- "direct reads and writes" --> ST[("Your storage: S3, ADLS, GCS")]
  SV -- "NCC or private endpoint" --> ST
  UCS -. "short-lived scoped credentials" .-> DRV
  UCS -. "short-lived scoped credentials" .-> SV
```

The ASCII view below shows the same planes with what each one holds.

```
+----------------------- Databricks control plane (Databricks account) -----------------------+
|  Web app / UI | REST API | Notebooks (source) | Jobs scheduler | Cluster manager | UC service  |
|  Workspace metadata (job defs, notebook commands, ACLs) | Account console | Unity Catalog metastore|
+--------------------------------------------^------------------------------------------------+
                                             | secure cluster connectivity (outbound-only from data plane)
+--------------------------- Classic compute plane (YOUR cloud account) ----------------------+
|  VPC/VNet:  driver + workers (VMs)  |  DBFS root / workspace storage bucket/container       |
|  Your data in S3/ADLS/GCS           |  NAT / firewall / private link endpoints              |
+---------------------------------------------------------------------------------------------+
+------------------------ Serverless compute plane (Databricks account) ----------------------+
|  Serverless notebooks/jobs, serverless SQL warehouses, model serving: isolated, managed VMs |
|  Reaches your storage via network connectivity configurations / private endpoints           |
+---------------------------------------------------------------------------------------------+
```

What lives where:

| Item | Control plane | Classic data plane | Notes |
|---|---|---|---|
| Notebook source and commands, job definitions, cluster configs | Yes | | Encrypted; customer-managed keys can cover notebooks/secrets (managed services CMK) |
| Query results (small, displayed in UI) | Stored/encrypted per workspace config | | Large results stay in data plane storage |
| Table data (Delta/Parquet) | | Your storage (S3/ADLS/GCS) | Never stored in control plane |
| Spark driver/executors, shuffle, local disks | | Yes (classic) | Disk encryption via cloud provider; optional customer-managed keys for volumes |
| DBFS root | | Workspace storage account/bucket in your account | Legacy; do not put production data in DBFS root |
| Unity Catalog metadata (metastore) | Yes (account-level service) | | One metastore per region per account (can be attached to many workspaces) |

Key terms:

- **Account** (account console, `accounts.cloud.databricks.com` or Azure/GCP equivalent): top-level object that owns workspaces, metastores, users/groups/service principals (SCIM), network configs, credentials, billing/usage logs.
- **Workspace**: the working environment (a URL, a set of notebooks, clusters, jobs). A workspace is attached to at most one Unity Catalog metastore. Identity-federated workspaces take their principals from the account.
- **Secure cluster connectivity (SCC / "no public IP")**: classic compute has no public IPs and no inbound ports; clusters open an outbound tunnel to the control plane. Recommended default; required for several compliance profiles.
- **Serverless**: Databricks-managed compute that starts in seconds, scales automatically and bills per use. Includes serverless SQL warehouses, serverless notebooks and jobs ("serverless compute for notebooks/jobs/Workflows"), Delta Live Tables serverless, and model serving. Trade-offs: limited configurability (no custom init scripts, restricted Spark confs, restricted library installation/JVM access depending on mode), network access governed by serverless network policies/NCCs rather than your VPC routing.
- **Compute types**: all-purpose, jobs compute, SQL warehouses, DLT pipelines compute, serverless variants.

Billing in one line: **DBUs** (Databricks Units, priced per SKU/tier and compute type) plus the **cloud VM and storage** costs for classic compute; serverless is bundled into a single DBU rate.

### Data flow of a classic notebook command

```
Browser -> control plane (auth, ACL check) -> cluster manager (start/resize via cloud API into your account)
         -> driver (REPL via control-plane relay over SCC tunnel) -> executors read S3/ADLS/GCS directly
         -> results (small) back through the tunnel; large results written to storage, not returned
```

Practical consequences: the data never traverses the control plane; cluster VMs need egress (or private endpoints) to the control plane, artifact repositories and storage; locked-down environments need allow-lists/private link and a custom (own) PyPI mirror.

Common misconception: "the control plane never sees any data". Small interactive results (what `display()` renders), notebook command text, and query text do reach the control plane. If notebooks print PII, that output is stored as notebook results. That is why workspaces offer controls such as customer-managed keys for managed services and settings that restrict downloading or storing results; for regulated data, treat notebook output as data.

A quick way to see where your code runs from inside a notebook:

```python
import socket, os
print(socket.gethostname())                         # driver hostname: a VM in your account (classic) or a managed one (serverless)
print(spark.conf.get("spark.databricks.clusterUsageTags.clusterId", "n/a"))   # classic: cluster id
print(os.environ.get("DATABRICKS_RUNTIME_VERSION"))  # e.g. "15.4"
```

(The `clusterUsageTags` confs are an internal convention visible on classic clusters; they may be unavailable on serverless, hence the default.)

---

## 2. AWS vs Azure vs GCP

Core Spark/Delta/UC functionality is the same. Differences are in integration, identity, networking and some feature timing.

| Area | AWS | Azure (Azure Databricks) | GCP |
|---|---|---|---|
| Offering | Databricks-sold, billed via Databricks or AWS Marketplace | **First-party Microsoft service** (Azure resource, billed on Azure invoice, Entra ID native, Azure RBAC) | Databricks-sold via GCP Marketplace |
| Storage | S3 (instance profiles / UC storage credentials with IAM roles) | ADLS Gen2 (`abfss://`), managed identity / access connector for UC | GCS (service accounts) |
| Identity | Account-level SCIM / SSO (SAML/OIDC); IAM roles for data access | Microsoft Entra ID (formerly Azure AD) integrated; Entra tokens, managed identities, Key Vault-backed secret scopes | Google Cloud identity / SSO |
| Network isolation | Customer-managed VPC, PrivateLink (front-end and back-end), IP access lists | VNet injection, Private Link, NSGs, IP access lists | Customer-managed VPC, Private Service Connect |
| Key management | KMS (customer-managed keys for managed services, workspace storage, EBS) | Key Vault (CMK for managed services, managed disks, DBFS) | Cloud KMS |
| Native extras | Kinesis, Glue Catalog (legacy HMS), Redshift integrations | Event Hubs, Synapse, ADF, Key Vault-backed secrets | BigQuery, Pub/Sub |
| Serverless compute | Available | Available | Available (feature parity can lag; check docs) |
| Job cluster instance types | AWS EC2 (Graviton `g` types supported) | Azure VM sizes (e.g. `Standard_DS3_v2`, `Standard_E8ds_v5`) | GCE machine types |
| Spot | Spot instances with fallback to on-demand | Spot VMs (`SPOT_WITH_FALLBACK_AZURE`) | Preemptible VMs / Spot (`PREEMPTIBLE_WITH_FALLBACK_GCP`) |
| Terraform provider | `databricks` provider; cloud specific resources differ | same | same |

Gotchas:

- Cluster API attribute blocks are cloud-specific: `aws_attributes` (availability `SPOT_WITH_FALLBACK`, `first_on_demand`, `zone_id`, `ebs_volume_*`, `instance_profile_arn`), `azure_attributes` (`availability`, `first_on_demand`, `spot_bid_max_price`), `gcp_attributes` (`availability`, `google_service_account`, `use_preemptible_executors`). Asset bundles and Terraform need conditional blocks per cloud.
- Azure Databricks has Azure-specific features: ADLS credential passthrough (deprecated; use UC), Azure Key Vault-backed secret scopes, Entra service principals with managed identities, `abfss` OAuth configs.
- Feature availability and regional availability vary by cloud and release; GA/preview status differs. Treat the docs "Availability" notes and the cloud-specific feature matrices as authoritative.
- Identity is where multi-cloud teams get surprised most. On Azure, Entra ID is the identity provider and Azure RBAC governs the workspace resource itself (who can create or delete the workspace), while Databricks permissions govern what happens inside it. On AWS and GCP, the account console plus SCIM from your IdP play that role.
- Portable code avoids cloud URIs in notebooks entirely: reference `catalog.schema.table` and `/Volumes/...` paths, and keep the cloud-specific parts (storage credentials, network, cluster attributes) in Terraform or bundle targets.

---

## 3. Unity Catalog governance

Unity Catalog (UC) is the account-level governance layer for data and AI assets: one place for access control, auditing, lineage, discovery and (for managed tables) storage management.

### Object model

```
Account
 └─ Metastore  (one per cloud region per account; attached to workspaces)
     ├─ Storage credential  ── (IAM role / managed identity / service account)
     │    └─ External location  (credential + cloud path URL)
     ├─ Catalog                       <- first level
     │   └─ Schema (database)         <- second level
     │       ├─ Table (managed | external | foreign), View, Materialized view, Streaming table
     │       ├─ Volume (managed | external)  -> files
     │       ├─ Function (SQL/Python UDF)
     │       └─ Registered model / Model version (MLflow in UC)
     ├─ Connection / Foreign catalog (Lakehouse Federation)
     ├─ Share / Recipient / Provider (Delta Sharing)
     └─ Clean rooms, Credentials (service credentials), etc.
```

Three-level namespace: `catalog.schema.table`. `hive_metastore` appears as a legacy catalog (workspace-local Hive metastore); `main` or a workspace-named catalog may be created by default. `samples` and `system` catalogs exist (system tables, section below).

### Managed vs external

| | Managed table | External table |
|---|---|---|
| Storage | In the metastore/catalog/schema managed location (UC chooses a path like `.../__unitystorage/...`) | Your path under an **external location** |
| Lifecycle | `DROP TABLE` deletes data after a retention period (soft-delete/undrop is available, check the docs for the current window) | `DROP TABLE` keeps data |
| Format | Delta (and Iceberg managed, as of recent releases) | Delta, Parquet, CSV, JSON, Avro, ORC, text... |
| Features | Predictive optimization, automatic maintenance, faster access, best governance | Manual maintenance; other tools can write the path |
| Recommended | Default choice | When other systems must own the files |

Managed storage location resolution: **schema > catalog > metastore**. A catalog `MANAGED LOCATION` (recommended instead of a metastore-level root) isolates storage per environment or business unit.

### Storage credentials and external locations

```sql
-- Created by metastore admin / user with CREATE STORAGE CREDENTIAL
CREATE STORAGE CREDENTIAL IF NOT EXISTS prod_s3_cred ...;   -- usually via UI/CLI/Terraform with an IAM role ARN

CREATE EXTERNAL LOCATION IF NOT EXISTS landing_loc
  URL 's3://acme-landing/events'
  WITH (STORAGE CREDENTIAL prod_s3_cred);

GRANT READ FILES ON EXTERNAL LOCATION landing_loc TO `data-engineers`;

CREATE EXTERNAL TABLE main.bronze.events_ext
  LOCATION 's3://acme-landing/events/delta/';
```

Rules: external locations must not overlap each other or managed storage locations in conflicting ways (path overlap checks); accessing a path under an external location uses the location's credential only if the principal holds the corresponding privilege (`READ FILES`, `WRITE FILES`, `CREATE EXTERNAL TABLE`, ...). Direct cloud credentials (instance profiles) bypass UC and should be removed on UC-enabled compute where governance matters.

### Privileges and ownership

```sql
-- Hierarchical grants: USE CATALOG and USE SCHEMA are required to traverse
GRANT USE CATALOG ON CATALOG main TO `analysts`;
GRANT USE SCHEMA, SELECT ON SCHEMA main.gold TO `analysts`;            -- inherited by all current and future tables in schema
GRANT SELECT ON TABLE main.silver.orders TO `data-science`;
GRANT MODIFY ON TABLE main.silver.orders TO `etl-service-principal`;
GRANT CREATE TABLE, CREATE VOLUME ON SCHEMA main.bronze TO `etl-service-principal`;
GRANT EXECUTE ON FUNCTION main.util.mask_email TO `analysts`;
GRANT READ VOLUME ON VOLUME main.raw.landing TO `etl-service-principal`;
SHOW GRANTS ON TABLE main.silver.orders;
ALTER TABLE main.silver.orders OWNER TO `data-platform-admins`;
```

- Privilege **inheritance**: a grant on a catalog or schema applies to all existing and future child securables.
- `ALL PRIVILEGES` is a shorthand. `MANAGE` (recent) allows managing grants on an object without ownership.
- **Ownership**: the creator owns an object; owners can grant on it. Set ownership to a **group** (not a person) for production objects. Metastore admin is a role that should be assigned to a group, used sparingly.
- Dynamic views / **row filters and column masks** (preferred over dynamic views) enforce fine-grained access:

```sql
CREATE FUNCTION main.sec.mask_ssn(ssn STRING)
  RETURN CASE WHEN is_account_group_member('pii-readers') THEN ssn ELSE '***-**-****' END;

ALTER TABLE main.silver.customers ALTER COLUMN ssn SET MASK main.sec.mask_ssn;

CREATE FUNCTION main.sec.region_filter(region STRING)
  RETURN is_account_group_member('global') OR region = 'EU';
ALTER TABLE main.silver.orders SET ROW FILTER main.sec.region_filter ON (region);
```

Use `is_account_group_member()` (account groups) in UC policies rather than `is_member()` (workspace groups). Attribute-based access (ABAC) with tags and governed policies is rolling out; verify current availability.

### Compute requirements

UC-enforced access works on: **standard** access mode (formerly shared) and **dedicated** access mode (formerly single user), SQL warehouses, serverless compute. Legacy "no isolation shared" and "custom" modes cannot enforce UC. Dedicated clusters can be assigned to a user or a group and, in recent releases, use **fine-grained access control** through serverless filtering for row filters/masks (check the docs for exact runtime requirements). Standard mode supports multiple users with Spark/SQL/Python/Scala under restricted APIs (no arbitrary RDD access in historical versions; the restrictions have been relaxed over successive DBRs, verify per version).

### How UC enforces a read

Understanding the mechanism explains both the compute restrictions above and why path-based access bypasses governance:

```mermaid
sequenceDiagram
  participant Q as Query on UC compute
  participant UC as Unity Catalog service
  participant S as Cloud storage
  Q->>UC: resolve main.silver.orders as principal P
  UC->>UC: check USE CATALOG, USE SCHEMA, SELECT for P
  UC-->>Q: table metadata, policies, short-lived scoped credential
  Q->>S: read files with vended credential
  S-->>Q: Parquet and Delta log bytes
  Q->>Q: apply row filter and column mask, then return rows
```

Key points:

- Compute does not hold a long-lived credential for governed data. UC *vends* a temporary, down-scoped credential for the table's storage path after the privilege check. The storage credential's IAM role or managed identity is known only to UC.
- Because the trusted part (filter, mask, credential) runs inside the compute process, UC must trust that user code cannot tamper with it. That is the real reason for the access modes. **Standard** mode sandboxes each user's code so it cannot reach another user's credentials or the JVM internals. **Dedicated** mode trusts a single principal, so it can run arbitrary code; when a dedicated cluster reads a table with row filters or masks, the filtering is delegated to serverless compute instead of being done in a process the user controls.
- An instance profile (or service-principal key in Spark conf) attached to a cluster short-circuits all of this: `spark.read.parquet("s3://...")` uses the cloud credential directly, UC never sees the request, and UC audit logs record nothing about it.

Debugging a "permission denied" is therefore a walk up the hierarchy:

```sql
-- What does this principal actually have along the path?
SHOW GRANTS `alice@acme.com` ON CATALOG main;
SHOW GRANTS `alice@acme.com` ON SCHEMA main.silver;
SHOW GRANTS `alice@acme.com` ON TABLE main.silver.orders;

-- Grants made at catalog or schema level show up with inherited_from set
SELECT grantee, privilege_type, inherited_from
FROM main.information_schema.table_privileges
WHERE table_schema = 'silver' AND table_name = 'orders';
```

The usual culprit is a missing `USE CATALOG` or `USE SCHEMA`: `SELECT` alone on a table is useless without the traversal privileges on its parents.

### Lineage, audit and system tables

- **Lineage**: automatic, runtime-captured, table- and column-level, covering notebooks, jobs, DLT, queries and dashboards across supported languages (SQL, Python, Scala, R) when run on UC-enabled compute. Viewable in Catalog Explorer and via the lineage system tables and API. Retention is about one year (confirm in docs).
- **System tables** (`system` catalog): `system.access.audit`, `system.access.table_lineage`, `system.access.column_lineage`, `system.billing.usage`, `system.billing.list_prices`, `system.compute.clusters`, `system.compute.node_timeline`, `system.lakeflow.jobs` / `job_run_timeline` / `job_task_run_timeline` (names evolve; check the schema reference), `system.query.history`, `system.information_schema` views.

```sql
SELECT usage_date, sku_name, SUM(usage_quantity) AS dbus
FROM system.billing.usage
WHERE usage_date >= current_date() - 30
GROUP BY ALL ORDER BY dbus DESC;

SELECT event_time, user_identity.email, action_name, request_params
FROM system.access.audit
WHERE action_name IN ('deleteTable', 'updatePermissions')
  AND event_date >= current_date() - 7;
```

- **Tags**, comments, certification, **discovery** and Catalog Explorer search; **Delta Sharing** and **Lakehouse Federation** are exposed through UC ([Module 06](06-delta-lake.md) and [Module 11](11-databricks-sql-and-analytics.md)).
- **Volumes**: governed file access, `/Volumes/<catalog>/<schema>/<volume>/path`, replacing DBFS mounts for non-tabular data ([Module 16](16-cloud-integration.md)).
- **Models/functions**: registered models live in UC (`models:/catalog.schema.model@alias`), aliases replace stage transitions.

### Workspace-catalog bindings

Catalogs can be bound to specific workspaces (`ALTER CATALOG ... ` with workspace bindings through the API/UI) so that prod data is unreachable from dev workspaces even for permitted principals. Combine with separate catalogs per environment (`dev`, `staging`, `prod`) for promotion, or one catalog per domain with environment-specific schemas; choose and standardise early.

### Migrating from hive_metastore

- `hive_metastore` tables upgrade via `SYNC` (external tables, in-place metadata registration), `CREATE TABLE ... DEEP CLONE` (managed), or UI upgrade wizard; mounts and instance profile based access need replacement by external locations.
- Legacy table ACLs on `hive_metastore` are separate from UC grants.

---

## 4. Workspace UI tour

Navigation (labels change across UI redesigns):

| Area | Purpose |
|---|---|
| Workspace / Home / Shared | Folder tree for notebooks, files, dashboards, libraries; per-object permissions |
| Git folders (Repos) | Git-backed folders |
| Catalog (Catalog Explorer) | Browse UC objects, grants, lineage, tags, sample data, insights |
| Compute | All-purpose clusters, pools, policies, SQL warehouses |
| Jobs & Pipelines (Workflows / Lakeflow) | Jobs, runs, pipelines (DLT/Lakeflow declarative), triggers |
| SQL: Editor, Queries, Dashboards, Alerts, Query history | Databricks SQL |
| Machine Learning: Experiments, Models, Serving, Feature store | MLflow and serving |
| Playground / Genie / Assistant | AI features |

Notes:

- Workspace objects (notebooks, folders) are stored in the control plane; files in Git folders and "workspace files" are arbitrary files accessible at `/Workspace/...` from clusters (supports `.py` modules, `requirements.txt`, config files, relative imports).
- Permission levels for workspace objects: No Permissions, Can Read, Can Run, Can Edit, Can Manage. Folder permissions are inherited.
- The **Admin Settings** page controls workspace-wide flags (e.g. workspace-level feature switches, IP access lists, cluster policy enforcement, "Workspace admins can create ..." toggles). Account console controls metastores, network configs, SCIM, and usage.
- Workspace-wide **search** includes notebooks, tables, queries, and dashboards.
- Notebook revision history is kept, but Git is the system of record for production code.

---

## 5. Notebooks, magics, widgets, dbutils

### Notebook basics

A notebook is bound to a default language (Python, SQL, Scala, R) and attached to compute. A cell can override with a magic command. `spark`, `sc`, `dbutils`, `display`, `displayHTML` and `sqlContext` are preinstalled in the REPL. Python notebooks run in an isolated REPL per notebook (library installs with `%pip` are **notebook-scoped**). The ".py source format" (`# Databricks notebook source`, `# COMMAND ----------`, `# MAGIC` lines) lets notebooks live in Git as plain files.

| Magic | Purpose | Notes |
|---|---|---|
| `%python` `%sql` `%scala` `%r` | Language switch for a cell | `%sql` results are available as `_sqldf` DataFrame (Python) |
| `%md` | Markdown | |
| `%sh` | Shell on the **driver only** | Ephemeral; not on workers |
| `%fs` | `dbutils.fs` shorthand | `%fs ls /Volumes/...` |
| `%pip install ...` | Notebook-scoped libraries | Restarts the Python process; place at top; `%pip` runs on all nodes of the cluster for that notebook |
| `%conda` | Removed/legacy on most runtimes | Avoid |
| `%run ./path/to/notebook` | Inline-execute another notebook in the **same** session, sharing variables/functions | Must be alone in the cell; no parameters except widgets set before; not for dynamic dispatch |
| `%load_ext`, `%autoreload` | IPython magics for development | `%autoreload 2` helps with workspace-file modules |
| `%lsmagic` | List magics | |
| `%restart_python` | Restart Python interpreter (`dbutils.library.restartPython()` equivalent) | Use after `%pip` when needed |

Some `%` commands cannot be mixed with other code in the same cell (`%pip`, `%run`).

### dbutils

```python
dbutils.help()

# --- fs (UC volumes, DBFS, cloud URIs the principal can access) ---
dbutils.fs.ls("/Volumes/main/raw/landing/")
dbutils.fs.cp("/Volumes/main/raw/landing/a.csv", "/Volumes/main/raw/archive/", recurse=False)
dbutils.fs.rm("/Volumes/main/raw/tmp/", recurse=True)
dbutils.fs.head("/Volumes/main/raw/landing/a.csv", 1024)

# --- widgets ---
dbutils.widgets.text("run_date", "2026-01-01", "Run date")
dbutils.widgets.dropdown("env", "dev", ["dev", "staging", "prod"], "Environment")
dbutils.widgets.multiselect("regions", "EU", ["EU", "US", "APAC"])
dbutils.widgets.combobox("mode", "incremental", ["incremental", "full"])
run_date = dbutils.widgets.get("run_date")
dbutils.widgets.remove("run_date"); dbutils.widgets.removeAll()
dbutils.widgets.getAll()         # dict of all widgets (recent runtimes)

# --- secrets (values redacted in output; see section 12) ---
token = dbutils.secrets.get(scope="kv-prod", key="api-token")
dbutils.secrets.listScopes(); dbutils.secrets.list("kv-prod")

# --- notebook workflow ---
result = dbutils.notebook.run("./child_notebook", timeout_seconds=600, arguments={"run_date": "2026-01-01"})
dbutils.notebook.exit("OK")                                   # in child; returns a string to the caller

# --- jobs task values (pass small values between tasks of a job run) ---
dbutils.jobs.taskValues.set(key="row_count", value=12345)
n = dbutils.jobs.taskValues.get(taskKey="ingest", key="row_count", default=0, debugValue=0)

# --- library utility is deprecated; use %pip ---
# --- credentials (cloud IAM role listing), data (summarize), jobs, ...
dbutils.data.summarize(spark.table("main.silver.orders"))
```

Key behaviours:

- `dbutils.notebook.run` starts a **new, separate** ephemeral notebook run on the same cluster (own Spark session context for variables, shared cluster resources); `%run` shares the session. `run` returns only a **string** (max size limited, around a few MB; use tables/files for real data) and is the programmatic way to branch/loop, but for production orchestration prefer Workflows tasks (observability, retries, repair runs). Calling `dbutils.notebook.run` inside a thread pool gives limited parallelism on one cluster.
- Widgets are the notebook-level parameter mechanism. In Jobs, **job/task parameters** populate widgets of the same name (strings only). `dbutils.widgets.get` raises if the widget does not exist; define widgets with defaults at the top so notebooks run interactively and in jobs.
- `dbutils` is not available in plain Python scripts outside a notebook unless you import it: `from databricks.sdk.runtime import dbutils` (or `from pyspark.dbutils import DBUtils; DBUtils(spark)`); with Databricks Connect use `WorkspaceClient().dbutils` / SDK.
- `dbutils.fs` on classic standard mode clusters requires access permissions (UC volumes, external locations); DBFS root and mounts are legacy.
- Display: `display(df)` renders tables and charts; `displayHTML`. `display` caps rows (the UI limit; do not use it as an export mechanism).
- Notebook "Run all" semantic: cells run sequentially; widgets values captured at run start.

```python
# Notebook parameter pattern that works interactively and as a job task
dbutils.widgets.text("run_date", "")
dbutils.widgets.text("env", "dev")
run_date = dbutils.widgets.get("run_date") or str(__import__("datetime").date.today())
catalog = {"dev": "dev", "staging": "stg", "prod": "prod"}[dbutils.widgets.get("env")]
spark.sql(f"USE CATALOG {catalog}")
```

(SQL-injection hygiene: never interpolate untrusted widget values into SQL; use `spark.sql(query, args={...})` parameter markers on DBR/Spark 3.4+: `spark.sql("SELECT * FROM t WHERE d = :d", args={"d": run_date})`.)

### Notebook-scoped vs cluster-scoped libraries

| Mechanism | Scope | Notes |
|---|---|---|
| `%pip install` | Notebook (REPL) | Reproducible and isolated; affects only that notebook (serverless uses environment specs/`Environment` in job tasks) |
| Cluster library (UI/API/Terraform) | All notebooks on the cluster | Use for JARs and Python wheels shared; UC-governed locations (volumes) for allowlisting on standard clusters |
| Init scripts | Cluster | Governed on UC: store in volumes/workspace; run as root on nodes; avoid for application deps |
| Serverless environments | Notebook/job | Base environment version + `dependencies` list |

---

## 6. Git folders (Repos)

Repos were renamed **Git folders**; same feature. A Git folder is a workspace folder cloned from a remote (GitHub, GitLab, Bitbucket, Azure DevOps, and others via PAT/OAuth/app credentials).

Capabilities: clone, pull, push, commit, create/switch branch, merge/rebase in the UI (limited vs full Git), sparse checkout (partial clone of directories), files and notebooks in source format, `.gitignore`, importing Python modules from the folder root (the root is on `sys.path` for notebooks in that Git folder).

Production practice:

- **Do not develop in the prod Git folder**. CI/CD (or a Databricks Asset Bundle) deploys code; or a job task points to a **Git source** directly (a task type setting: `git_source` with branch/tag/commit), so jobs run exactly a pinned ref with no workspace copy to drift.
- Developers: each has a personal Git folder (`/Workspace/Users/<me>/repo`), work on feature branches, open PRs.
- Automate pulls (`databricks repos update`) in CI for "prod" Git folders if you must use them; prefer pinning tags.
- Credentials: store Git credentials as a PAT or OAuth app; for service principals, a Git credential object (`/api/2.0/git-credentials`) is configured per principal.
- Size limits: Git folder content is limited per repo (check docs; very large repos need sparse checkout; individual files have size limits, e.g. notebooks are limited in size).
- Notebook outputs: committed notebooks in `.ipynb` format may include outputs; Databricks supports clearing outputs via workspace admin settings so that outputs are not pushed.

```bash
databricks repos create https://github.com/acme/etl.git gitHub --path /Repos/prod/etl
databricks repos update /Repos/prod/etl --tag v1.4.2
```

```python
# Job task referencing Git directly (excerpt of a job settings payload)
{
  "git_source": {"git_url": "https://github.com/acme/etl", "git_provider": "gitHub", "git_tag": "v1.4.2"},
  "tasks": [{"task_key": "silver",
             "notebook_task": {"notebook_path": "notebooks/silver_orders", "source": "GIT"}}]
}
```

Merge conflicts: resolve in the UI or locally; notebooks in source format conflict on metadata lines `# COMMAND ----------`, keep consistent.

---

## 7. Compute types and access modes

| Type | Created by | Lifecycle | Billing (DBU rate) | Typical use |
|---|---|---|---|---|
| **All-purpose compute** | User/API | Persistent, auto-terminate after idle (default 120 minutes in UI; configurable) | Higher "All-Purpose Compute" rate | Interactive development, exploration, notebooks |
| **Job compute** | Job run | Created at run start, terminated at end | Lower "Jobs Compute" rate | Production ETL, scheduled pipelines |
| **SQL warehouse** | User | Serverless / pro / classic, auto-stop | SQL rates | BI/SQL ([Module 11](11-databricks-sql-and-analytics.md)) |
| **Serverless compute** (notebooks, jobs, DLT) | Platform | No cluster to manage; auto scale, quick start | Single bundled rate | Fast iteration, spiky jobs |
| **DLT/pipeline compute** | Pipeline | Managed by pipeline | DLT rate by edition | Declarative pipelines |
| **Single node** | Config | Driver only, no workers (`spark.master local[*]`) | Pay for one VM | Small data, ML with pandas/sklearn, dev |

Cluster **access modes** (UC-relevant; names recently changed):

| Access mode | Old name | UC support | Languages | Notes |
|---|---|---|---|---|
| Standard | Shared | Yes | Python, SQL, Scala (with restrictions that have relaxed in recent DBRs), R limited | Multi-user, user isolation, row/column security enforced; init scripts, library, and some Spark APIs restricted |
| Dedicated | Single user (or group) | Yes | All | Single principal (or group) assigned; supports R, ML runtimes, full APIs; fine-grained access control through serverless (check availability) |
| No isolation shared | No isolation shared | No UC | All | Legacy; HMS only; do not use for governance |
| Custom (legacy) | | No | | Legacy |

Single node specifics: set `num_workers: 0`, `spark.databricks.cluster.profile: singleNode`, `custom_tags: {ResourceClass: SingleNode}`, `spark.master: local[*, 4]`. Executors run in the driver JVM: no shuffle service, no cross-node parallelism; `spark.driver.maxResultSize` and memory apply to everything. Good for pandas/sklearn/small Delta.

**Cluster modes of operation**: Interactive clusters can be configured for **autoscaling**; job clusters can also **auto-scale** (and Databricks enhanced autoscaling for DLT). Cluster **policies** ([Module 09](09-workflows-and-jobs.md)) limit what users can create.

Choosing:

```
Interactive dev/exploration?            -> all-purpose (or serverless notebooks) with auto-termination 20-60 min
Scheduled / production pipeline?        -> job compute (or serverless jobs)
Small data/ML single-machine workload?  -> single node
BI / SQL?                               -> SQL warehouse (serverless if available)
Many short jobs, startup-sensitive?     -> pools, or serverless
```

Gotcha: running production jobs on all-purpose clusters costs more per DBU, shares resources (noisy neighbours), and is a recurring audit finding. Another: all-purpose clusters running a streaming job never go idle, so auto-termination does not fire.

Why the price difference exists: all-purpose compute is priced for interactive use, where the cluster idles between commands, many users share it, and Databricks keeps a long-lived REPL per notebook. Job compute has a known start and end, one workload, and no idle tail, so it is sold at a lower DBU rate. The engine is the same; you are paying for the usage pattern. The same logic explains why "just reuse the dev cluster for the nightly job" is the most common cost leak in a workspace.

Serverless versus classic is a different axis. Serverless has no VM bill and no idle tail, and starts in seconds, but its DBU rate bundles the infrastructure. It tends to win for spiky, short or interactive workloads and can lose for long, steady, well-sized jobs where classic spot capacity is cheap. Measure both with `system.billing.usage` before standardising:

```sql
-- DBUs and list cost per job over 30 days, by SKU (serverless vs jobs compute)
SELECT u.usage_metadata.job_id,
       u.sku_name,
       SUM(u.usage_quantity)                        AS dbus,
       SUM(u.usage_quantity * p.pricing.default)    AS list_cost
FROM system.billing.usage u
JOIN system.billing.list_prices p
  ON u.sku_name = p.sku_name
 AND u.usage_start_time >= p.price_start_time
 AND (p.price_end_time IS NULL OR u.usage_start_time < p.price_end_time)
WHERE u.usage_date >= current_date() - 30
  AND u.usage_metadata.job_id IS NOT NULL
GROUP BY ALL
ORDER BY list_cost DESC;
```

This is list price for DBUs only; for classic compute add the cloud VM cost (join on the custom tags in your cloud bill).

---

## 8. Cluster configuration

### Cluster spec (API/Terraform/bundle shape)

```json
{
  "cluster_name": "etl-nightly",
  "spark_version": "15.4.x-scala2.12",
  "node_type_id": "i4i.xlarge",
  "driver_node_type_id": "i4i.xlarge",
  "autoscale": {"min_workers": 2, "max_workers": 12},
  "autotermination_minutes": 30,
  "data_security_mode": "USER_ISOLATION",
  "runtime_engine": "PHOTON",
  "aws_attributes": {
    "first_on_demand": 1,
    "availability": "SPOT_WITH_FALLBACK",
    "zone_id": "auto",
    "spot_bid_price_percent": 100,
    "ebs_volume_type": "GENERAL_PURPOSE_SSD",
    "ebs_volume_count": 0
  },
  "spark_conf": {"spark.sql.shuffle.partitions": "auto", "spark.databricks.delta.optimizeWrite.enabled": "true"},
  "custom_tags": {"team": "data-eng", "cost_center": "1234"},
  "init_scripts": [],
  "enable_elastic_disk": true
}
```

`data_security_mode`: `USER_ISOLATION` = standard (shared), `SINGLE_USER` = dedicated, `NONE` = no isolation; newer API also accepts `DATA_SECURITY_MODE_STANDARD`/`DATA_SECURITY_MODE_DEDICATED`/`DATA_SECURITY_MODE_AUTO` (check the API docs for your version). `kind`/`is_single_node` flags exist in newer API for simplified single-node creation.

### Instance type selection

| Workload | Family guidance (AWS example) | Why |
|---|---|---|
| Shuffle-heavy ETL, joins, window functions | Storage-optimised with local NVMe (`i3`, `i4i`, `m5d`/`m6id`, `r5d`) | Shuffle/spill and Delta cache (disk cache) need fast local SSD |
| Memory-intensive caching, wide aggregations | Memory-optimised (`r5/r6`, `r6id`) | More heap per core |
| CPU-bound UDF/transform, Photon-friendly scans | Compute-optimised (`c5/c6`) or general (`m`) | Cores per dollar |
| ML/DL | GPU (`g5`, `p4d`) with ML runtime GPU | Training |
| Driver | Same family as workers, or larger if many small files, `collect`, broadcast, heavy `toPandas`, many concurrent streams | Driver is a single point of failure/bottleneck |

Heuristics: fewer larger nodes reduce shuffle network overhead and give each executor more memory; too large a node with huge executors can raise GC and data-locality contention (Databricks runs one executor per worker VM). Photon is priced at a higher DBU multiplier; it typically pays for itself on scan/join/aggregation heavy SQL and DataFrame workloads (measure).

**Delta/disk cache** (`spark.databricks.io.cache.enabled`, on by default for supported instance types with local SSD): caches remote Parquet/Delta files on local disks; unlike `df.cache()` it is transparent and survives query changes. Prefer it over Spark cache for repeated reads.

### Autoscaling

- **Standard autoscaling** (all-purpose and jobs): adds nodes when pending tasks exceed capacity, removes idle ones, bounded by min/max workers. Scale down only happens when nodes hold no shuffle data in use (with shuffle-aware decommissioning, resources are released more gradually). Caveats: scale-up takes minutes (VM provisioning); frequent scale events harm short jobs; Structured Streaming is not well served by classic autoscaling (use DLT enhanced autoscaling, or fixed size).
- **Enhanced autoscaling** (DLT): scales based on backlog and utilisation predictions, with proactive scale-down of idle workers; designed for streaming.
- **Serverless** removes sizing: automatic vertical/horizontal behaviour with a performance mode setting (performance optimised vs standard for serverless jobs).
- Autoscale min should be high enough that tasks are not starved at the start; max protects budget. Don't set `max_workers` huge as "free insurance": a skewed stage then burns money, not time.

### Spot instances

```json
"aws_attributes": {"first_on_demand": 1, "availability": "SPOT_WITH_FALLBACK"}
```

- `first_on_demand: N` makes the first N nodes (driver counts as the first) on-demand; keep the **driver on-demand**, workers on spot. Losing a worker costs recomputation; losing the driver costs the whole run.
- `SPOT_WITH_FALLBACK` replaces reclaimed spot nodes with on-demand when spot capacity is unavailable; pure `SPOT` risks capacity failures.
- Lost executors cause task retries and **shuffle data loss** → stage re-computation (FetchFailed). Mitigate with Spark decommissioning (`spark.decommission.enabled`, and Databricks' graceful handling), retries, checkpoints, less shuffle, and by not using spot for long, shuffle-heavy streaming or latency-critical jobs.
- Azure: `SPOT_WITH_FALLBACK_AZURE`, `spot_bid_max_price: -1` (pay up to on-demand price). GCP: `PREEMPTIBLE_WITH_FALLBACK_GCP`.
- Diversify instance types via **fleet instance types** (AWS fleet node types such as `m-fleet.xlarge`, `r-fleet.2xlarge`) to improve spot availability.

### Other configuration

- **Spark config** and **environment variables** in cluster config; **init scripts** (workspace files, UC volumes; cloud storage on dedicated); **tags** propagate to cloud billing and `system.billing.usage` (custom tags are the foundation of cost allocation).
- **Local storage/EBS**: autoscaling local storage (`enable_elastic_disk`), or explicit EBS for non-NVMe types.
- **Termination**: `autotermination_minutes` (set for all-purpose; jobs terminate automatically). A common governance rule: policy forces auto-termination <= 60 minutes.
- **Spark UI / logs**: cluster log delivery (`cluster_log_conf` to a volume/S3/DBFS) retains driver/executor logs and event logs after termination (needed for post-mortems).
- `spark.sql.shuffle.partitions = auto` (Databricks auto-optimised shuffle) lets AQE-based tuning pick partitions on supported runtimes; for streaming stateful queries pick a fixed number ([Module 07](07-structured-streaming.md)).

---

## 9. Databricks Runtime and Photon

DBR bundles Spark, Delta Lake, Scala/Python/Java/R, libraries, Databricks optimisations and (on compatible instance types) the Photon engine. Version strings look like `15.4.x-scala2.12`, `16.4.x-scala2.13` (recent releases dropped Scala 2.12 for Spark 4-based runtimes; verify), ML: `15.4.x-cpu-ml-scala2.12`, GPU: `15.4.x-gpu-ml-scala2.12`, Photon is selected by `runtime_engine: PHOTON` (older: `-photon-` in name).

| Concept | Meaning |
|---|---|
| **LTS** (long-term support) | Runtimes designated LTS get extended support (about three years, check the "Databricks support lifecycles" page); recommended for production jobs |
| Non-LTS | Shorter support windows (months); newest features first |
| **Beta/Preview** | Not for production |
| Databricks Runtime ML | Adds MLflow, scikit-learn, XGBoost, PyTorch, TensorFlow, Hugging Face, Horovod, etc.; version pinned compatible stacks |
| GPU variants | CUDA/cuDNN with ML libraries; requires GPU instance types |
| Light | Minimal runtime for jobs not needing Delta/Python extras (legacy; mostly obsolete) |
| Standard | Default; Spark + Delta + libs |
| **Photon** | Native C++ vectorised engine behind the same API; accelerates scans, filters, joins, aggregations, Delta writes |
| Serverless "environment version" | Versioned client environment (similar to DBR, "base environment") rather than a DBR you choose |

**Photon** specifics: it implements a subset of operators; unsupported operators (e.g. many Python UDFs, RDD ops, some complex-type functions) fall back to the JVM engine in the same plan (visible in the Spark UI/plan as `Photon*` operators). Benefits: scan/join/aggregation/Delta write heavy queries; limited benefit for Python-UDF-bound or tiny queries. Cost: higher DBU rate multiplier; net saving appears when runtime falls by more than the multiplier. Photon works on SQL warehouses (always on), jobs and all-purpose clusters on supported instance types. Check `EXPLAIN` for `PhotonResultStage`, `PhotonGroupingAgg`, etc.

Version mapping (illustrative, verify against release notes): DBR 13.3 LTS = Spark 3.4, 14.3 LTS = Spark 3.5, 15.4 LTS = Spark 3.5, 16.x = Spark 3.5 plus later features, 17.x = Spark 4.0 (Scala 2.13). Always confirm using the "Databricks Runtime release notes versions and compatibility" page before upgrading.

Upgrade practice: pin DBR in job definitions (`spark_version`), test on the next LTS in staging, watch for behaviour changes (ANSI mode defaults in Spark 4, `spark.sql.ansi.enabled` default `true` in Spark 4.0; Python version bumps; Scala 2.13), re-run integration tests. Streaming checkpoints are generally forward-compatible across DBR minor versions but state format changes can occur; read release notes. Libraries: keep wheels compiled for the new Python.

Selecting runtimes by workload: ETL/SQL → latest LTS with Photon; ML training → ML runtime (GPU for DL); streaming production → LTS, fixed-size or DLT; UDF-heavy Python → consider Pandas/Arrow UDFs, not Photon; Spark Connect / Databricks Connect version must match the server runtime line (see section 13).

---

## 10. Instance pools

A pool holds idle, pre-provisioned VMs; clusters attached to a pool draw nodes from it, avoiding cloud VM provisioning time (several minutes) and, with preloaded runtime versions, also reducing image bootstrap.

```json
{
  "instance_pool_name": "etl-pool-i4i",
  "node_type_id": "i4i.xlarge",
  "min_idle_instances": 4,
  "max_capacity": 40,
  "idle_instance_autotermination_minutes": 30,
  "preloaded_spark_versions": ["15.4.x-scala2.12"],
  "aws_attributes": {"availability": "SPOT", "spot_bid_price_percent": 100},
  "enable_elastic_disk": true,
  "custom_tags": {"team": "data-eng"}
}
```

Behaviour and trade-offs:

- Idle instances cost cloud VM fees (but **no DBUs** while idle; DBUs are charged only when instances are in a running cluster). Budget `min_idle_instances` against start-time benefits.
- A cluster takes `instance_pool_id` and `driver_instance_pool_id` (the driver can use a different pool) and drops `node_type_id`. Node type is determined by the pool; a cluster cannot mix pool/non-pool nodes.
- `max_capacity` caps total instances (idle + in-use) in the pool; cluster creation fails/queues if exceeded.
- Pools are per node type and availability setting (a spot pool and an on-demand pool are different). Pool availability is either spot or on-demand; the `*_WITH_FALLBACK` modes are a cluster setting and do not apply to pools. The usual pattern is an on-demand pool for drivers (`driver_instance_pool_id`) and a spot pool for workers. Tags: pool tags, plus cluster tags, merge for cost attribution.
- Classic pools are less central now that **serverless compute** starts in seconds and manages capacity; still valuable for classic job compute with strict start-time requirements and for many small jobs. Pools can also be used with DLT and jobs.
- Preloaded runtimes reduce start time further, but only for listed versions. Changing a cluster's DBR to a non-preloaded version still works but slower.
- Cloud quotas still apply (vCPU limits per region/family).

Start-time anatomy:

```
without pool: request VMs (1-5 min) + boot + install runtime + start Spark   ~ 4-8 min typical
with pool:    take idle VM + start Spark (runtime preloaded)                 ~ 30 sec - 1.5 min
serverless:   warm capacity in Databricks' account                            ~ seconds
```

---

## 11. Access control layers

Layers (defence in depth; each answers a different question):

| Layer | Question answered | Mechanism |
|---|---|---|
| Identity | Who are you? | Account-level SSO, SCIM, service principals, PATs/OAuth (section 14/15) |
| Workspace entitlements | May you create clusters, use SQL, etc.? | Entitlements per user/group: workspace access, Databricks SQL access, allow-cluster-create, allow-instance-pool-create |
| Workspace object ACLs | May you read/run/edit/manage this notebook, job, cluster, pool, warehouse, secret scope? | Per-object permission levels |
| Cluster policies | What can you configure? | Policy definitions + permission to use policies |
| Data access (UC) | May you read this table, path, volume? | GRANT/REVOKE, ownership, row filters, masks |
| Network | Where can you connect from/to? | IP access lists, private link, serverless network policies |
| Legacy table ACLs | Same for `hive_metastore` | `GRANT` on Hive objects, requires table-ACL-enabled cluster |

### Workspace object permission levels

| Object | Levels (lowest to highest) |
|---|---|
| Notebook/folder | Can Read, Can Run, Can Edit, Can Manage |
| Cluster | Can Attach To, Can Restart, Can Manage |
| Job | Can View, Can Manage Run, Is Owner (or Run As), Can Manage |
| Pipeline (DLT) | Can View, Can Run, Can Manage, Is Owner |
| SQL warehouse | Can Use, Can Monitor, Can Manage |
| Secret scope | READ, WRITE, MANAGE |
| Cluster policy | Can Use |
| Model/experiment | Can Read, Can Edit, Can Manage |

Best practices:

- Assign permissions to **groups**, synchronised from the IdP via SCIM; never to individuals in production.
- Jobs should **run as a service principal** (`run_as`) rather than a person; permissions of the run-as identity determine data access (the job owner may differ). Grant UC privileges to the service principal.
- Separate admin identities; limit **workspace admins** (they can manage all workspace objects, not automatically data) and **metastore admins**; account admins manage the account.
- Use **cluster policies** plus "Can Use" instead of "Allow unrestricted cluster creation" (policy design is covered in [Module 09](09-workflows-and-jobs.md)).
- Prefer UC over legacy table ACLs/instance profile based access. Disable DBFS root mounts for data and the legacy credential passthrough (deprecated).
- Auditing: `system.access.audit`, account-level audit log delivery for the whole account (to a bucket) for compliance.

```bash
# Set permissions via CLI (JSON body)
databricks permissions update jobs 1234 --json '{
  "access_control_list": [
    {"group_name": "data-eng", "permission_level": "CAN_MANAGE_RUN"},
    {"service_principal_name": "<application-id>", "permission_level": "IS_OWNER"}
  ]}'
```

```sql
-- UC: grants for a pipeline service principal and an analyst group
GRANT USE CATALOG ON CATALOG prod TO `etl-sp`;
GRANT USE SCHEMA, CREATE TABLE, SELECT, MODIFY ON SCHEMA prod.silver TO `etl-sp`;
GRANT USE CATALOG ON CATALOG prod TO `analysts`;
GRANT USE SCHEMA, SELECT ON SCHEMA prod.gold TO `analysts`;
```

### Cluster policy as a guardrail

A policy is a JSON document of attribute rules. Users with `Can Use` on the policy can create compute only within those rules, and the policy fills in defaults. This is how you make the secure, tagged, auto-terminating cluster the path of least resistance:

```json
{
  "spark_version":            {"type": "unlimited", "defaultValue": "auto:latest-lts"},
  "data_security_mode":       {"type": "allowlist", "values": ["USER_ISOLATION", "SINGLE_USER"]},
  "node_type_id":             {"type": "allowlist", "values": ["i4i.xlarge", "i4i.2xlarge"], "defaultValue": "i4i.xlarge"},
  "autoscale.max_workers":    {"type": "range", "maxValue": 10, "defaultValue": 4},
  "autotermination_minutes":  {"type": "range", "minValue": 10, "maxValue": 60, "defaultValue": 30},
  "aws_attributes.availability":     {"type": "fixed", "value": "SPOT_WITH_FALLBACK", "hidden": true},
  "aws_attributes.first_on_demand":  {"type": "fixed", "value": 1, "hidden": true},
  "aws_attributes.instance_profile_arn": {"type": "forbidden", "hidden": true},
  "custom_tags.cost_center":  {"type": "unlimited", "isOptional": false}
}
```

Read it as: LTS runtime by default, only UC-capable access modes, two approved node sizes, a hard cap on scale and idle time, spot workers with an on-demand driver, no instance profiles, and a mandatory cost tag. Policies constrain *configuration*; they do not grant data access. Data access is still UC grants.

### UC grants and the view-owner rule

Gotcha: `SELECT` on a view does not require `SELECT` on underlying tables **if the view owner has it** (view-owner semantics; the owner's privileges apply), but the reader needs `USE CATALOG/SCHEMA` on the view's path. Cross-catalog views leak intent if the owner is over-privileged.

---

## 12. Secrets management

Secrets are stored in **secret scopes**; access via `dbutils.secrets` or the Secrets API; values are redacted in notebook output (`[REDACTED]`) but redaction is a display mask, not a security boundary (a user with access can print characters one by one or exfiltrate through code), so grant scope READ to the narrowest set.

| Scope type | Backing | Managed by | Notes |
|---|---|---|---|
| Databricks-backed | Encrypted store in the control plane | `databricks secrets` CLI / API | Write via CLI/API; can't read values via API (only through dbutils in compute) |
| Azure Key Vault-backed | Azure Key Vault | Key Vault (Azure) | Read-only mirror in Databricks; create via UI/API with the Key Vault resource ID and DNS name; manage secrets in Key Vault; ACLs on the scope still apply |
| AWS Secrets Manager / GCP Secret Manager | Not natively backed scope types | Use the cloud SDK on the cluster with instance profile / UC service credentials | Recent UC "service credentials" allow access to cloud services (e.g. Secrets Manager) governed by UC |

```bash
databricks secrets create-scope prod-secrets
databricks secrets put-secret prod-secrets api-token --string-value "s3cr3t"
databricks secrets list-secrets prod-secrets
databricks secrets put-acl prod-secrets data-eng READ

# Azure Key Vault-backed scope (Azure)
# (must be called with a Microsoft Entra ID token, not a PAT)
databricks secrets create-scope --json '{
  "scope": "kv-prod",
  "scope_backend_type": "AZURE_KEYVAULT",
  "backend_azure_keyvault": {
    "resource_id": "/subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.KeyVault/vaults/<vault>",
    "dns_name": "https://<vault>.vault.azure.net/"
  }
}'
```

(CLI flag names vary by CLI version; the new CLI accepts `--json` bodies, which is the safest form.)

```python
password = dbutils.secrets.get("prod-secrets", "db-password")
jdbc = (spark.read.format("jdbc")
        .option("url", "jdbc:postgresql://host:5432/db")
        .option("dbtable", "public.orders")
        .option("user", dbutils.secrets.get("prod-secrets", "db-user"))
        .option("password", password)
        .load())
```

Referencing secrets in Spark config / env vars: `{{secrets/<scope>/<key>}}` in cluster Spark conf and environment variables (resolved at cluster start by the platform; requires the cluster creator to have READ). Example: `spark.hadoop.fs.azure.account.oauth2.client.secret {{secrets/prod/sp-secret}}`. Init scripts and SQL: SQL has `secret('scope','key')` function.

Gotchas:

- Secret value limit around 128 KB; scope names limited characters; max scopes per workspace (check docs).
- Key Vault-backed scopes: the Databricks service needs a Key Vault access policy/RBAC; Key Vault firewall restricted networks require private connectivity or "allow trusted Microsoft services" and may break access; secret rotation propagates only when a new `dbutils.secrets.get` call occurs (not for already-started clusters that used `{{secrets/..}}` Spark conf).
- Do not print secrets; do not pass them as notebook widgets/job parameters (logged in run metadata).
- Prefer **OAuth / managed identity / UC service credentials** over long-lived static secrets whenever the target supports it.

---

## 13. Databricks Connect

Databricks Connect (DBR 13+ "v2", built on Spark Connect) lets you run PySpark/Scala code from an IDE, a CI runner or an application against Databricks compute: DataFrame operations are encoded as unresolved logical plans, sent over gRPC to the cluster/serverless, executed remotely, and results are streamed back (Arrow batches).

```
Local Python (client)  --Spark Connect (gRPC, plan protobuf)-->  Databricks compute (Spark Connect server)
 pyspark API only, no JVM locally                                optimise, execute, stream Arrow results
```

Setup:

```bash
pip install "databricks-connect==15.4.*"      # match the cluster's DBR major.minor line (server >= client)
databricks auth login --host https://<workspace>.cloud.databricks.com --profile dev   # OAuth U2M
```

```python
from databricks.connect import DatabricksSession

# 1) via profile in ~/.databrickscfg or env vars DATABRICKS_HOST, DATABRICKS_TOKEN / OAuth
spark = DatabricksSession.builder.profile("dev").getOrCreate()
# 2) explicit cluster
spark = DatabricksSession.builder.remote(host="https://...", token="...", cluster_id="0123-456789-abcd").getOrCreate()
# 3) serverless
spark = DatabricksSession.builder.serverless(True).getOrCreate()

df = spark.read.table("main.silver.orders").groupBy("region").count()
df.show()
```

Things to know:

- **Version coupling**: client minor version should match the server runtime (client version <= server DBR is the supported direction; use the table on the Databricks Connect page). Mismatch produces protocol errors.
- Supported compute: standard and dedicated UC clusters on supported DBR versions, and serverless. Not supported on no-isolation clusters.
- **What runs where**: the DataFrame/SQL API runs on the server; **Python UDFs** are serialised (cloudpickle) and run on the cluster, so the client's Python minor version must match the server's for UDFs; local library code outside UDFs is not shipped automatically (use `spark.addArtifacts(...)` to upload files/wheels/ZIPs or declare dependencies on the compute).
- **No RDD API, no `SparkContext`** (`spark.sparkContext` unavailable), no direct JVM access (`spark._jvm`), limited `spark.conf` settable keys on serverless, `dbutils` via `WorkspaceClient().dbutils` (SDK) with partial support.
- Debugging: IDE breakpoints work in client code, but not in code executing on the cluster (UDF bodies); `df.explain()`, `df.toPandas()`, `collect()` pull data to the client; guard large results.
- Testing pattern: unit-test pure logic with local PySpark (`pyspark` plain session or the Spark Connect local mode) and integration-test with Databricks Connect against a dev workspace, selecting the session by env var:

```python
import os
def get_spark():
    if os.getenv("USE_DBCONNECT") == "1":
        from databricks.connect import DatabricksSession
        return DatabricksSession.builder.getOrCreate()
    from pyspark.sql import SparkSession
    return SparkSession.builder.master("local[2]").getOrCreate()
```

- Alternatives: the **Databricks extension for VS Code** (sync, run file on cluster, bundle integration, notebook cells via Connect), JetBrains plugin, `databricks bundle` for deployment, and remote notebooks in the workspace.
- Scala: `com.databricks:databricks-connect` dependency and `DatabricksSession.builder().getOrCreate()`.
- Older "Databricks Connect v1" (DBR <= 12) used a patched local Spark and is retired; do not follow old tutorials with `databricks-connect configure`.

---

## 14. Databricks CLI

The current CLI is a Go binary ("new CLI", v0.2xx+), replacing the legacy Python `databricks-cli` (deprecated; installed via `pip install databricks-cli`, different syntax). Install via Homebrew (`brew tap databricks/tap && brew install databricks`), `curl` install script, or winget.

Authentication (unified auth, shared with SDKs and Terraform):

| Method | Use |
|---|---|
| OAuth user-to-machine (U2M) | `databricks auth login --host ...`; interactive, short-lived tokens |
| OAuth machine-to-machine (M2M) | Service principal client id/secret: `DATABRICKS_CLIENT_ID`, `DATABRICKS_CLIENT_SECRET`, `DATABRICKS_HOST`; use for CI |
| Personal access token (PAT) | `DATABRICKS_TOKEN`; legacy but still supported; restrict lifetime |
| Azure: Entra ID service principal, managed identity, Azure CLI | `DATABRICKS_AZURE_*`; `azure-cli` auth |
| GitHub/Azure DevOps OIDC federation | Token federation to avoid secrets in CI (where supported) |

Config profiles live in `~/.databrickscfg`:

```ini
[DEFAULT]
host      = https://dbc-1234.cloud.databricks.com
auth_type = databricks-cli

[ci]
host          = https://dbc-1234.cloud.databricks.com
client_id     = <sp-application-id>
client_secret = <secret>
```

Command groups: `clusters`, `jobs`, `runs` (older; `jobs run-now`, `jobs get-run`), `pipelines`, `workspace` (import/export), `fs` (DBFS and volumes), `repos`, `secrets`, `catalogs`, `schemas`, `tables`, `volumes`, `warehouses`, `sql`, `pools`, `cluster-policies`, `permissions`, `service-principals`, `users`, `groups`, `bundle` (Asset Bundles), `api` (raw REST), `auth`, `configure`, `sync`, `unity-catalog` groups.

```bash
databricks clusters list --output json | jq '.[].cluster_name'
databricks jobs list
databricks jobs run-now --json '{"job_id": 1234, "job_parameters": {"run_date": "2026-01-01"}}'
databricks jobs get-run 98765 --output json
databricks fs cp ./data.csv dbfs:/Volumes/main/raw/landing/data.csv
databricks workspace export /Users/me/etl --format SOURCE --file etl.py
databricks workspace import /Shared/etl --file etl.py --language PYTHON --overwrite
databricks api get "/api/2.1/clusters/get?cluster_id=0123-456789-abcd"
databricks catalogs list
databricks bundle validate && databricks bundle deploy -t prod && databricks bundle run nightly_etl -t prod
databricks sync . /Workspace/Users/me/project --watch
```

Tips:

- `--output json` plus `jq` for scripting; exit codes are non-zero on API errors.
- `--profile` or `DATABRICKS_CONFIG_PROFILE` selects a profile; env vars override.
- `databricks bundle` (Asset Bundles) is the supported IaC-style deployment for jobs, pipelines, notebooks, UC resources and more; see [Module 16](16-cloud-integration.md).
- SDKs (Python `databricks-sdk`, Java, Go, R) wrap the same API with unified auth; prefer SDK over raw HTTP in code.
- Pin the CLI version in CI. Command flags have changed between releases (legacy `--json-file` vs new `--json @file`).

---

## 15. REST API and Python SDK

Base URL: `https://<workspace-host>/api/<version>/<resource>`. Account-level APIs live under `https://accounts.cloud.databricks.com/api/2.0/accounts/<account-id>/...` (host differs on Azure/GCP). Authentication: `Authorization: Bearer <token>` (OAuth access token or PAT).

| Area | Endpoint (common) | Notes |
|---|---|---|
| Clusters | `POST /api/2.1/clusters/create`, `/edit`, `/start`, `/restart`, `/delete` (terminate), `/permanent-delete`, `GET /clusters/list`, `/get` | `create` returns `cluster_id`; `delete` terminates, not permanent |
| Jobs | `POST /api/2.1/jobs/create`, `/reset`, `/update`, `/run-now`, `/runs/submit`, `/runs/get`, `/runs/list`, `/runs/cancel`, `/runs/repair`, `GET /jobs/list`, `/jobs/get` | 2.1 introduced multi-task jobs; use 2.1 (2.0 is single-task legacy) |
| Workspace | `GET /api/2.0/workspace/list`, `/get-status`, `/export`; `POST /workspace/import`, `/mkdirs`, `/delete` | Content base64 encoded |
| DBFS | `/api/2.0/dbfs/list`, `/put` (small, base64 up to 1 MB), `/create`+`/add-block`+`/close` (streaming upload), `/read`, `/delete`, `/mkdirs` | Prefer Files API for UC volumes |
| Files API | `PUT/GET/DELETE /api/2.0/fs/files/Volumes/...` | UC volume files |
| SQL | `POST /api/2.0/sql/statements` (Statement Execution API), `/sql/warehouses` | Async/sync statements; result chunks |
| Unity Catalog | `/api/2.1/unity-catalog/catalogs|schemas|tables|volumes|grants` (or `permissions`) | |
| Secrets | `/api/2.0/secrets/scopes/create`, `/put`, `/list`, `/acls/put` | |
| Permissions | `GET/PATCH/PUT /api/2.0/permissions/{object_type}/{object_id}` | PATCH merges, PUT replaces |
| Pipelines | `/api/2.0/pipelines` | DLT |
| SCIM | `/api/2.0/preview/scim/v2/Users|Groups|ServicePrincipals` | |
| Git | `/api/2.0/repos`, `/git-credentials` | |
| Token | `/api/2.0/token/create` (PAT), OAuth at `/oidc/v1/token` | |

```bash
# OAuth M2M token
curl -s -X POST "$HOST/oidc/v1/token" \
  -u "$CLIENT_ID:$CLIENT_SECRET" \
  -d 'grant_type=client_credentials&scope=all-apis'

# Create a job (multi-task)
curl -s -X POST "$HOST/api/2.1/jobs/create" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' -d '{
  "name": "nightly-etl",
  "tasks": [
    {"task_key": "ingest", "notebook_task": {"notebook_path": "/Workspace/etl/ingest"},
     "job_cluster_key": "etl"},
    {"task_key": "transform", "depends_on": [{"task_key": "ingest"}],
     "notebook_task": {"notebook_path": "/Workspace/etl/transform"}, "job_cluster_key": "etl"}
  ],
  "job_clusters": [{"job_cluster_key": "etl", "new_cluster": {"spark_version": "15.4.x-scala2.12",
      "node_type_id": "i4i.xlarge", "num_workers": 4}}]
}'

# Trigger it with parameters and poll
RUN_ID=$(curl -s -X POST "$HOST/api/2.1/jobs/run-now" -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' \
  -d '{"job_id": 1234, "job_parameters": {"run_date": "2026-01-01"},
       "idempotency_token": "nightly-etl-2026-01-01"}' | jq -r .run_id)
curl -s -H "Authorization: Bearer $TOKEN" "$HOST/api/2.1/jobs/runs/get?run_id=$RUN_ID" | jq '.state'
```

Python SDK equivalent:

```python
from databricks.sdk import WorkspaceClient
from databricks.sdk.service import jobs

w = WorkspaceClient()                           # unified auth: env vars, profile, OAuth
run = w.jobs.run_now(job_id=1234, job_parameters={"run_date": "2026-01-01"}).result()   # waits for completion
print(run.state.result_state)

for c in w.clusters.list():
    print(c.cluster_id, c.cluster_name, c.state)
```

Engineering notes:

- **Idempotency**: `jobs/run-now` and `runs/submit` accept an `idempotency_token` so retries do not start duplicate runs; always set it in automation.
- **Rate limits**: per-workspace and per-endpoint limits return `429` with `Retry-After`; use exponential backoff (SDK handles retries).
- **Pagination**: list endpoints return `next_page_token` / `has_more`; SDK iterators page automatically; `jobs/list` and `runs/list` default to limited page sizes.
- `jobs/reset` replaces the whole job definition; `jobs/update` patches fields; careless `reset` drops tasks/permissions-related settings.
- **Terminated vs deleted** cluster semantics: `clusters/delete` = terminate (config retained for 30 days for non-pinned clusters; pin to retain forever); `permanent-delete` removes.
- API versions: prefer the latest stable listed in the docs (`2.1` for jobs and clusters, `2.0` for most others); the OpenAPI spec and SDK are canonical references.
- Run state fields: `life_cycle_state` (`PENDING`, `RUNNING`, `TERMINATING`, `TERMINATED`, `SKIPPED`, `INTERNAL_ERROR`, `BLOCKED`, `WAITING_FOR_RETRY`), `result_state` (`SUCCESS`, `FAILED`, `TIMEDOUT`, `CANCELED`, `MAXIMUM_CONCURRENT_RUNS_REACHED`, `EXCLUDED`, `SUCCESS_WITH_FAILURES`, `UPSTREAM_FAILED`, `UPSTREAM_CANCELED`).

---

## Worked examples

### Example 1: governed UC domain as code

Goal: a `sales` domain with bronze/silver/gold schemas, an external landing location, an ETL service principal that owns pipelines, and analysts with read access to gold.

```sql
-- 0. (admin) storage credential and external location were created via UI/Terraform
CREATE CATALOG IF NOT EXISTS sales
  MANAGED LOCATION 's3://acme-uc-managed/sales';

CREATE SCHEMA IF NOT EXISTS sales.bronze COMMENT 'raw ingested data';
CREATE SCHEMA IF NOT EXISTS sales.silver;
CREATE SCHEMA IF NOT EXISTS sales.gold;

CREATE EXTERNAL VOLUME IF NOT EXISTS sales.bronze.landing
  LOCATION 's3://acme-landing/sales/';

-- 1. Ownership to groups
ALTER CATALOG sales OWNER TO `sales-platform-admins`;

-- 2. Service principal (ETL): create/modify within bronze and silver, write gold
GRANT USE CATALOG ON CATALOG sales TO `sp-sales-etl`;
GRANT USE SCHEMA, CREATE TABLE, CREATE VOLUME, SELECT, MODIFY ON SCHEMA sales.bronze TO `sp-sales-etl`;
GRANT USE SCHEMA, CREATE TABLE, SELECT, MODIFY ON SCHEMA sales.silver TO `sp-sales-etl`;
GRANT USE SCHEMA, CREATE TABLE, SELECT, MODIFY ON SCHEMA sales.gold TO `sp-sales-etl`;
GRANT READ VOLUME, WRITE VOLUME ON VOLUME sales.bronze.landing TO `sp-sales-etl`;

-- 3. Analysts: read-only on gold, nothing on bronze/silver
GRANT USE CATALOG ON CATALOG sales TO `sales-analysts`;
GRANT USE SCHEMA, SELECT ON SCHEMA sales.gold TO `sales-analysts`;

-- 4. Column mask for PII on a gold table
CREATE OR REPLACE FUNCTION sales.gold.mask_email(e STRING)
  RETURN CASE WHEN is_account_group_member('pii-readers') THEN e
              ELSE regexp_replace(e, '(^.).*(@.*$)', '$1***$2') END;
ALTER TABLE sales.gold.customers ALTER COLUMN email SET MASK sales.gold.mask_email;
```

Verification:

```sql
SHOW GRANTS ON SCHEMA sales.gold;
SELECT * FROM system.information_schema.table_privileges WHERE table_catalog = 'sales';
-- audit
SELECT event_time, user_identity.email, action_name
FROM system.access.audit WHERE service_name = 'unityCatalog' AND event_date >= current_date() - 1;
```

Under the hood: `USE CATALOG`/`USE SCHEMA` gate name resolution; `SELECT` on a schema grants on all current/future tables; managed tables are created under `s3://acme-uc-managed/sales/...` and only the UC service (via the storage credential) accesses that path, so users cannot bypass governance by reading paths directly. The mask function is evaluated at query time on the cluster (or serverless filter service for dedicated clusters) using the invoker's group membership. Lineage and audit events are recorded automatically.

### Example 2: pool and job via the SDK

```python
import uuid
from databricks.sdk import WorkspaceClient
from databricks.sdk.service import compute, jobs

w = WorkspaceClient()

pool = w.instance_pools.create(
    instance_pool_name="etl-pool",
    node_type_id="i4i.xlarge",
    min_idle_instances=2,
    max_capacity=30,
    idle_instance_autotermination_minutes=20,
    preloaded_spark_versions=["15.4.x-scala2.12"],
    aws_attributes=compute.InstancePoolAwsAttributes(
        availability=compute.InstancePoolAwsAttributesAvailability.SPOT))   # pools: SPOT or ON_DEMAND

job = w.jobs.create(
    name="orders-nightly",
    max_concurrent_runs=1,
    run_as=jobs.JobRunAs(service_principal_name="<sp-application-id>"),
    job_clusters=[jobs.JobCluster(
        job_cluster_key="etl",
        new_cluster=compute.ClusterSpec(
            spark_version="15.4.x-scala2.12",
            instance_pool_id=pool.instance_pool_id,
            autoscale=compute.AutoScale(min_workers=2, max_workers=10),
            data_security_mode=compute.DataSecurityMode.USER_ISOLATION,
            custom_tags={"team": "sales", "pipeline": "orders"}))],
    tasks=[
        jobs.Task(task_key="bronze",
                  job_cluster_key="etl",
                  notebook_task=jobs.NotebookTask(notebook_path="/Workspace/Shared/orders/bronze",
                                                  base_parameters={"env": "prod"})),
        jobs.Task(task_key="silver", depends_on=[jobs.TaskDependency(task_key="bronze")],
                  job_cluster_key="etl",
                  notebook_task=jobs.NotebookTask(notebook_path="/Workspace/Shared/orders/silver"),
                  max_retries=2, min_retry_interval_millis=60_000, timeout_seconds=3600),
    ],
    queue=jobs.QueueSettings(enabled=True),
)

run = w.jobs.run_now(job_id=job.job_id,
                     job_parameters={"run_date": "2026-01-01"},
                     idempotency_token=str(uuid.uuid5(uuid.NAMESPACE_URL, "orders-nightly-2026-01-01")))
print(run.response.run_id)          # run_now returns a waiter; .response holds the run id, .result() would block
```

Under the hood: the job cluster is created from the pool at run start (fast; spot workers from the pool, and in production you would add `driver_instance_pool_id` pointing at an on-demand pool), both tasks share the cluster (a job cluster can be reused by multiple tasks), `run_as` determines UC privileges, `queue.enabled` queues a trigger that arrives while another run is active, and a deterministic `idempotency_token` makes the trigger safe to retry (the same token returns the same run).

### Example 3: Databricks Connect in local dev and CI

```python
# src/etl/session.py
import os
from pyspark.sql import SparkSession

def get_spark() -> SparkSession:
    mode = os.getenv("SPARK_MODE", "local")
    if mode == "databricks":
        from databricks.connect import DatabricksSession
        return DatabricksSession.builder.getOrCreate()      # picks up DATABRICKS_* env vars / profile
    return (SparkSession.builder.master("local[2]")
            .config("spark.sql.shuffle.partitions", "2").getOrCreate())

# src/etl/transform.py
from pyspark.sql import DataFrame, functions as F

def daily_revenue(orders: DataFrame) -> DataFrame:
    return (orders.where(F.col("status") == "COMPLETE")
                  .groupBy(F.to_date("order_ts").alias("d"), "region")
                  .agg(F.sum("amount").alias("revenue")))

# tests/test_transform.py  (unit, local)
def test_daily_revenue(spark):
    df = spark.createDataFrame([("COMPLETE", "2026-01-01 10:00:00", "EU", 10.0),
                                ("CANCELLED", "2026-01-01 11:00:00", "EU", 99.0)],
                               "status string, order_ts string, region string, amount double") \
              .withColumn("order_ts", F.col("order_ts").cast("timestamp"))
    out = daily_revenue(df).collect()
    assert len(out) == 1 and out[0]["revenue"] == 10.0
```

CI: unit tests run with `SPARK_MODE=local`; an integration stage sets `SPARK_MODE=databricks` with M2M OAuth variables (`DATABRICKS_HOST`, `DATABRICKS_CLIENT_ID`, `DATABRICKS_CLIENT_SECRET`) and runs the same function against a dev UC table, then `databricks bundle deploy -t staging`. Under the hood, Databricks Connect serialises plans to the remote server; the same `daily_revenue` function is plain DataFrame code so it is portable between a local session and Spark Connect.

---

## Cheat sheet

| Topic | Item | Notes |
|---|---|---|
| Namespace | `catalog.schema.table`, `/Volumes/cat/schema/vol/path` | `hive_metastore` is legacy |
| UC privileges | `USE CATALOG`, `USE SCHEMA`, `SELECT`, `MODIFY`, `CREATE TABLE`, `CREATE VOLUME`, `READ VOLUME`, `WRITE VOLUME`, `EXECUTE`, `READ FILES`, `WRITE FILES`, `CREATE EXTERNAL TABLE`, `MANAGE`, `ALL PRIVILEGES` | inherited downward |
| Managed location | schema > catalog > metastore | |
| Access modes | `USER_ISOLATION` (standard), `SINGLE_USER` (dedicated), `NONE` | UC requires standard or dedicated |
| Cluster spec keys | `spark_version`, `node_type_id`, `autoscale`, `num_workers`, `autotermination_minutes`, `runtime_engine`, `data_security_mode`, `instance_pool_id`, `custom_tags`, `spark_conf`, `init_scripts`, `cluster_log_conf` | |
| Spot | `aws_attributes.availability=SPOT_WITH_FALLBACK`, `first_on_demand` | Azure `SPOT_WITH_FALLBACK_AZURE`, GCP `PREEMPTIBLE_WITH_FALLBACK_GCP` |
| Pool | `min_idle_instances`, `max_capacity`, `idle_instance_autotermination_minutes`, `preloaded_spark_versions` | idle VMs: no DBU |
| Runtime | LTS for prod, `runtime_engine: PHOTON`, ML runtime for MLflow/DL libs | pin versions |
| dbutils | `fs`, `widgets`, `secrets`, `notebook.run/exit`, `jobs.taskValues`, `data.summarize` | `dbutils.library` deprecated |
| Magics | `%python %sql %scala %r %md %sh %fs %pip %run` | `%run` and `%pip` alone in cell |
| Secrets | `dbutils.secrets.get(scope,key)`, `{{secrets/scope/key}}` in conf, `secret()` in SQL | redaction is display-only |
| Databricks Connect | `pip install databricks-connect==X.Y.*`, `DatabricksSession.builder.getOrCreate()` | match DBR line; no RDD/SparkContext |
| CLI | `databricks auth login`, `jobs run-now`, `bundle deploy -t`, `api get|post`, `fs cp`, `workspace export|import`, `sync` | Go CLI replaces legacy Python CLI |
| Auth | OAuth U2M, OAuth M2M (SP), PAT, Azure MSI/Entra, `~/.databrickscfg` | prefer OAuth |
| REST | `/api/2.1/jobs/*`, `/api/2.1/clusters/*`, `/api/2.0/workspace/*`, `/api/2.0/fs/files/*`, `/api/2.0/sql/statements` | `idempotency_token` on run-now |
| System tables | `system.access.audit`, `system.billing.usage`, `system.access.table_lineage`, `system.compute.*`, `system.lakeflow.*`, `system.query.history` | enable schemas per metastore |
| Permissions (workspace) | CAN_VIEW, CAN_MANAGE_RUN, CAN_MANAGE, IS_OWNER, CAN_ATTACH_TO, CAN_RESTART, CAN_USE | via `/permissions` API |

---

## Quiz

1. Where does Delta table data reside for a classic compute workspace?
   - A. Control plane  B. Your cloud storage  C. Databricks' account storage always  D. The driver local disk

2. Which UC object is the first level of the three-level namespace?
   - A. Schema  B. Table  C. Catalog  D. Metastore

3. What does `DROP TABLE` do to an external UC table's data?
   - A. Deletes files  B. Leaves files in place  C. Moves to trash for 30 days  D. Archives to a volume

4. Which access mode can NOT enforce Unity Catalog permissions?
   - A. Standard  B. Dedicated  C. No isolation shared  D. Serverless

5. In `SPOT_WITH_FALLBACK` with `first_on_demand=1`, where does the driver run?
   - A. Spot  B. On-demand  C. Either, randomly  D. In the control plane

6. Which is true about `%run`?
   - A. It starts an isolated notebook run  B. It shares the session and must be alone in its cell  C. It returns a string  D. It supports a timeout argument

7. Idle instances in an instance pool incur:
   - A. DBU and VM cost  B. VM cost, no DBUs  C. DBU only  D. Nothing

8. Why must the Databricks Connect client version match the server runtime line?
   - A. Licensing  B. Spark Connect protocol and UDF serialisation compatibility  C. Photon requirement  D. Only for Scala

9. What does `idempotency_token` on `jobs/run-now` achieve?
   - A. Faster start  B. Prevents duplicate runs on retries  C. Retries failed tasks  D. Locks the job

10. Which is the recommended way to give a production job data access?
   - A. Run as the job creator's user  B. Run as a service principal with UC grants  C. Embed an IAM key in notebook  D. Use DBFS mounts with root credentials

<details markdown="1">
<summary>Answers</summary>

1. B. Table data stays in your cloud storage; the control plane holds metadata and UI state.
2. C. The hierarchy is catalog.schema.table inside a metastore.
3. B. External tables keep data; only the UC metadata is removed.
4. C. No-isolation shared (legacy) cannot enforce UC.
5. B. `first_on_demand` counts the driver; it runs on-demand.
6. B. `%run` inlines into the same session and cannot share a cell with other code.
7. B. Idle pool VMs cost cloud VM fees but no DBUs until used by a cluster.
8. B. Plan encoding and Python UDF serialisation need compatible versions.
9. B. The same token returns the same run, so retries do not duplicate.
10. B. Service principal ownership decouples jobs from people and uses UC grants.

</details>

---

## Scenario-based problems

### Scenario 1: job costs doubled after UC migration

A 3 AM ETL (2 TB processed, 40 minutes) moved from a job cluster to an "existing all-purpose cluster" ID during a UC migration because the job task referenced `existing_cluster_id`. Cost per run doubled and runs now occasionally slow when analysts attach. Fix it and describe how you will prove the savings.

<details markdown="1">
<summary>Solution</summary>

Cause: task uses `existing_cluster_id`, billed at the all-purpose DBU rate and sharing resources with interactive users. Fix: define a `job_cluster_key` cluster in the job (standard access mode, Photon if profiled beneficial, policy-compliant, autoscale 4-16, spot workers with on-demand driver, tags `team`, `pipeline`), reference it from tasks, and `run_as` a service principal with UC grants.

```yaml
# databricks.yml (excerpt)
resources:
  jobs:
    nightly_etl:
      name: nightly_etl
      run_as: {service_principal_name: ${var.sp_app_id}}
      job_clusters:
        - job_cluster_key: etl
          new_cluster:
            spark_version: 15.4.x-scala2.12
            node_type_id: i4i.xlarge
            autoscale: {min_workers: 4, max_workers: 16}
            data_security_mode: USER_ISOLATION
            runtime_engine: PHOTON
            aws_attributes: {availability: SPOT_WITH_FALLBACK, first_on_demand: 1}
            custom_tags: {team: sales, pipeline: nightly_etl}
      tasks:
        - task_key: run
          job_cluster_key: etl
          notebook_task: {notebook_path: ../src/etl/run.py}
```

Prove savings with `system.billing.usage` filtered by `usage_metadata.job_id` and `sku_name` (JOBS_COMPUTE vs ALL_PURPOSE), compare 2 weeks before/after, include VM costs from cloud billing by tags. Note that Photon changes the DBU multiplier; compare cost per run, not just DBU rate.
</details>

### Scenario 2: analysts bypass UC grants

After enabling UC, auditors find analysts running notebooks that read `s3://prod-data/...` directly and export PII. UC grants look correct. Investigate and remediate.

<details markdown="1">
<summary>Solution</summary>

Likely cause: legacy clusters with instance profiles (no-isolation or dedicated clusters with an instance profile attached) can reach the bucket directly, bypassing UC. Steps:

1. Identify the access path: direct S3 reads do not appear in UC audit events, so use cloud-side logs (S3 server access logs, CloudTrail data events) filtered by the instance profile role, and Databricks audit events for cluster creation/edit that attach an `instance_profile_arn`.
2. Remove instance profiles from user-facing clusters; create a **cluster policy** that marks `aws_attributes.instance_profile_arn` as `forbidden` and requires `data_security_mode` of `USER_ISOLATION` or `SINGLE_USER`; disable "unrestricted cluster creation" for analysts.
3. Tighten the bucket policy/IAM: only the UC storage credential role (and break-glass admins) may read; deny the old instance profile roles.
4. Register the data as external locations and tables/volumes; grant `READ FILES` only where needed.
5. Add masks/row filters for PII columns and monitor with audit queries.

```json
{
  "data_security_mode": {"type": "allowlist", "values": ["USER_ISOLATION", "SINGLE_USER"]},
  "aws_attributes.instance_profile_arn": {"type": "forbidden", "hidden": true}
}
```

(Validate policy attribute paths in your workspace and test with a non-admin user; admins are not constrained by policies in the same way.)
</details>

### Scenario 3: tag-compliance report with the SDK

Finance needs a list of all clusters (all-purpose and job) missing a `cost_center` tag, and to terminate idle all-purpose clusters running more than 8 hours without activity. Starter code:

```python
from databricks.sdk import WorkspaceClient
w = WorkspaceClient()

def noncompliant_clusters():
    # TODO: return list of (cluster_id, name, creator, state) lacking 'cost_center'
    ...

def terminate_stale_all_purpose(max_hours=8):
    # TODO: terminate RUNNING all-purpose clusters with autotermination_minutes == 0 (never)
    #       or running longer than max_hours; skip clusters tagged 'keep_alive'='true'
    ...
```

<details markdown="1">
<summary>Solution</summary>

```python
import time
from databricks.sdk import WorkspaceClient
from databricks.sdk.service.compute import State, ClusterSource

w = WorkspaceClient()

def noncompliant_clusters():
    out = []
    for c in w.clusters.list():
        tags = c.custom_tags or {}
        if "cost_center" not in tags:
            out.append((c.cluster_id, c.cluster_name, c.creator_user_name, c.state.value if c.state else None))
    return out

def terminate_stale_all_purpose(max_hours=8, dry_run=True):
    now_ms = int(time.time() * 1000)
    actions = []
    for c in w.clusters.list():
        if c.state != State.RUNNING:
            continue
        if c.cluster_source not in (ClusterSource.UI, ClusterSource.API):   # skip JOB / PIPELINE / SQL clusters
            continue
        tags = c.custom_tags or {}
        if tags.get("keep_alive") == "true":
            continue
        never_auto_terminates = not c.autotermination_minutes
        running_hours = (now_ms - (c.start_time or now_ms)) / 3_600_000
        if never_auto_terminates or running_hours > max_hours:
            actions.append((c.cluster_id, c.cluster_name, round(running_hours, 1)))
            if not dry_run:
                w.clusters.delete(cluster_id=c.cluster_id)        # terminate (not permanent delete)
    return actions

if __name__ == "__main__":
    print("Missing tag:", noncompliant_clusters())
    print("Stale:", terminate_stale_all_purpose(dry_run=True))
```

Reasoning: `clusters.list()` returns all clusters visible to the caller (include `filter_by` in recent SDKs to reduce volume); `cluster_source` distinguishes interactive clusters from job/pipeline clusters (job clusters must not be touched). `clusters.delete` terminates. A cluster running a streaming query is "active" for hours by design, so use a keep-alive tag convention and prefer job compute for streaming. A long-term fix is a cluster policy enforcing `autotermination_minutes` (max 60) and `custom_tags.cost_center` as required, so the report becomes a backstop.
</details>

### Scenario 4: safe parametrised notebook

A notebook builds a daily table. In jobs, `run_date` and `env` come as parameters; interactively the developer sets widgets. Currently `dbutils.widgets.get("run_date")` fails in the job's first run, SQL uses string formatting, and `env=prod` is accidentally used by developers. Starter:

```python
run_date = dbutils.widgets.get("run_date")
env = dbutils.widgets.get("env")
df = spark.sql(f"SELECT * FROM {env}.silver.orders WHERE order_date = '{run_date}'")
df.write.mode("overwrite").saveAsTable(f"{env}.gold.daily_orders")
```

Rewrite to be robust.

<details markdown="1">
<summary>Solution</summary>

```python
import datetime as dt

# 1) Define widgets with defaults so interactive and job runs both work.
dbutils.widgets.text("run_date", "")
dbutils.widgets.dropdown("env", "dev", ["dev", "staging", "prod"])

run_date_s = dbutils.widgets.get("run_date") or str(dt.date.today() - dt.timedelta(days=1))
run_date = dt.date.fromisoformat(run_date_s)                 # validates; raises on bad input
env = dbutils.widgets.get("env")

# 2) Guard: prod writes only from the job's service principal
user = spark.sql("SELECT current_user()").first()[0]
if env == "prod" and "@" in user:                             # human principals contain '@'; SPs are UUIDs
    raise PermissionError("prod writes must run as the service principal via the job")

# 3) Identifier from allowlist, value via parameter marker
catalog = {"dev": "dev", "staging": "stg", "prod": "prod"}[env]
src = f"{catalog}.silver.orders"
tgt = f"{catalog}.gold.daily_orders"

df = spark.sql(f"SELECT * FROM {src} WHERE order_date = :d", args={"d": run_date})

# 4) Idempotent write: replace only this partition's data
(df.write.format("delta").mode("overwrite")
   .option("replaceWhere", f"order_date = '{run_date}'")
   .saveAsTable(tgt))
```

Reasoning: widgets declared with defaults avoid "InputWidgetNotDefined"; job parameters override the same-named widgets. Identifiers cannot be bound as parameters, so allowlist them; values use parameter markers to avoid injection. `replaceWhere` makes the write idempotent per date, so re-runs and repair runs are safe. The service-principal guard prevents accidental prod writes from interactive sessions (one practical convention; true protection is UC grants: developers should lack `MODIFY` on prod).
</details>

### Scenario 5: Databricks Connect UDFs fail

A developer's Databricks Connect script (Python 3.11 locally, cluster on DBR 15.4 with Python 3.11) runs DataFrame code fine, but a `pandas_udf` importing an internal package `acme_utils` fails with `ModuleNotFoundError` on the cluster, and another script fails with "Python versions in client and worker differ". Diagnose and fix.

<details markdown="1">
<summary>Solution</summary>

UDF bodies run on cluster workers; the cloudpickle'd function references `acme_utils` which exists only on the developer's laptop. And Python minor versions must match for pickled code objects.

Fixes:

1. Install `acme_utils` on the compute: build a wheel, upload to a UC volume, install as a cluster library (standard clusters require the volume path to be allow-listed) or use serverless environment dependencies; for quick iteration use `spark.addArtifacts("dist/acme_utils.whl", pyfile=True)` (or `.zip` of the package) in the session.
2. Use a local virtual environment with the same Python minor as the server (check the DBR release notes for the Python version), and pin `databricks-connect` to the DBR line.
3. Reduce UDF dependencies: prefer built-in functions; keep imports inside the UDF function body when the package is only on the server.

```python
spark.addArtifacts("dist/acme_utils-0.3.0-py3-none-any.whl", pyfile=True)
```
</details>

### Scenario 6: start time breaks a 5-minute SLA

Hundreds of small jobs (30-90 seconds of compute each) are triggered by events throughout the day; each job cluster takes ~5 minutes to start, breaching a 5-minute end-to-end SLA. Budget is limited. Options?

<details markdown="1">
<summary>Solution</summary>

Compute start dominates. Options in order of fit:

1. **Serverless jobs compute**: seconds to start, pay per use; ideal for spiky small jobs. Check library/Spark config compatibility and network policy for data sources.
2. **Instance pool** with `min_idle_instances` of a few nodes and preloaded runtime: start about a minute; cost is idle VM only (no DBUs). Use spot with fallback for workers, on-demand for the driver; keep a small min idle count and scale `max_capacity` for bursts.
3. **Run on a shared job cluster across tasks** (multi-task job amortises start) or batch events into fewer jobs (micro-batch triggers via file arrival or a streaming `availableNow` job every N minutes).
4. If everything must be warm: an always-on small all-purpose/standard cluster (cost) or a single streaming job that consumes events continuously.

Pick serverless first; if unavailable (network or library constraints), pool + job clusters. Prove with run history: `system.lakeflow` job timeline tables show queue/setup duration versus execution.
</details>

---

## Review questions

**1. What data actually flows through the Databricks control plane, and what stays in your cloud account? (Intermediate)**

Control plane: UI, job scheduler, cluster manager, notebook source and command text, workspace metadata/ACLs, Unity Catalog metadata, and small interactive query results (rendered in the UI). Data plane (classic): VMs, Spark execution, shuffle, local disks, DBFS root, and all table/file data in your S3/ADLS/GCS. Executors read storage directly; table data does not traverse the control plane. Large results are written to storage rather than returned. In the serverless plane, compute runs in Databricks' account but still reads your storage using credentials governed by UC and the network policy you configure. Consequence: for compliance you secure the control-plane connection (SCC, private link, IP access lists) and data-plane storage separately.

**2. Explain managed vs external tables in UC and what `DROP TABLE` does to each. (Intermediate)**

Managed table: data lives in UC-managed storage (schema/catalog/metastore managed location); UC controls lifecycle, so dropping deletes the data after a recovery window (UNDROP is available within a limited period; check docs for the duration). External table: data lives in a path under an external location you own; dropping removes only metadata. Use managed by default for automatic maintenance and predictive optimisation; use external when other engines write/own the files or data must outlive UC objects. Both can be Delta; external also supports non-Delta formats.

**3. A user has `SELECT` on `prod.gold.orders_v` (a view over `prod.silver.orders`) but no privileges on the silver table. The query succeeds. Why, and what are the traps? (Advanced)**

UC uses the **view owner's** privileges to access underlying objects; the caller needs only `SELECT` on the view (plus `USE CATALOG`/`USE SCHEMA`). That is the basis of governed views (aggregations, filters, masking). Traps: if the owner is a person with broad access, the view leaks more than intended and breaks if they leave; ownership should be a group/service principal; views referencing tables in other metastores or with legacy HMS differ; and dynamic views require `is_account_group_member` (not `is_member`). Row filters and column masks on the table itself are generally cleaner and apply regardless of which view/path reads the table.

**4. Why do Databricks recommend job compute over all-purpose compute for production? (Intermediate)**

Lower DBU rate (jobs vs all-purpose), isolated per run (no noisy neighbours, no leftover state or library drift), automatic termination at completion, per-run logs and cost attribution via tags, and clean separation of access modes. All-purpose compute exists for interactive work; running scheduled workloads there can cost substantially more and risks contention. Serverless jobs add faster startup and no sizing at a bundled price; evaluate cost with `system.billing.usage` for your workloads.

**5. A job on `SPOT_WITH_FALLBACK` workers intermittently fails with `FetchFailedException` and long retry delays. What is happening and what do you do? (Advanced)**

When the cloud reclaims a spot node, its shuffle files disappear; reducers fetching map outputs from that node fail with `FetchFailedException`, forcing the map stage (or part of it) to be recomputed. Heavy shuffles plus frequent reclaim lead to cascades. Options: keep more `first_on_demand` nodes (the driver is mandatory on-demand; consider a few on-demand workers), reduce shuffle volume (broadcast joins, pre-aggregation, AQE), use fleet instance types to diversify pools, turn on graceful decommissioning (`spark.decommission.enabled` and related migration settings), use instance pools with on-demand for critical stages, or make the job idempotent and retry-friendly with task retries at the Workflow level. For SLA-critical long shuffles, use on-demand or serverless.

**6. `%run` vs `dbutils.notebook.run`: differences and when to use which? (Intermediate)**

`%run` inlines the other notebook into the caller's session: variables, functions and imports are shared; it must be in its own cell; failures propagate as in-line errors. `dbutils.notebook.run` launches a separate notebook run (new REPL, optional timeout, arguments passed as widgets, return value is a single string via `dbutils.notebook.exit`); it appears as an ephemeral run in the UI, and variables are not shared. Use `%run` for shared helper code (better: Python modules in workspace files/Git folders imported normally); use `notebook.run` for isolated sub-steps or small fan-out; prefer Workflow tasks for production orchestration because they give retries, repair runs, dependency graphs and alerts.

**7. Describe how a Databricks Connect call like `spark.read.table(...).filter(...).show()` executes and what breaks if the client and server versions drift. (Advanced)**

The client builds an unresolved logical plan protobuf (Spark Connect), sends it over gRPC (authenticated, TLS) to the cluster's Spark Connect endpoint, where the server analyses/optimises/executes it using the cluster's Spark/Photon, and streams Arrow-encoded result batches back. No JVM is used locally. Version drift can cause missing relation/expression messages ("unsupported plan"), failed UDF deserialisation (cloudpickle and Python minor mismatch), or API behaviour differences. Keep the client package on the same DBR major.minor line as the server (client not newer than the server), and the local Python minor version compatible with the server's Python for UDFs.

**8. How does Databricks handle secrets in notebooks, and why is redaction not a security control? (Intermediate)**

`dbutils.secrets.get` returns the real value to the code; the notebook UI replaces printed occurrences with `[REDACTED]`. A user who can read the secret can still transform it (e.g. print with separators, base64, or send it over the network) so redaction only prevents accidental display. Real controls: scope ACLs (READ/WRITE/MANAGE) to groups/service principals, Key Vault-backed scopes for centralised audit and rotation, short-lived OAuth credentials/managed identities, and restricting who can run arbitrary code on clusters that can read the scope.

**9. You enabled UC but a legacy job still reads `s3://...` paths directly using an instance profile and bypasses UC grants. How do you close the gap? (Advanced)**

Direct path access with the cluster's instance profile does not go through UC permission checks. Fix: create storage credentials and external locations for the buckets; register tables/volumes; migrate jobs to read through `catalog.schema.table` or `/Volumes/...`; remove broad instance profiles from clusters (or restrict via cluster policies to a small set) and tighten the IAM role so only UC storage credentials can access the buckets; enforce standard/dedicated access mode via policies; verify with `system.access.audit` that path-based access events stop. Also block creation of clusters with no-isolation mode.

**10. What is the difference between standard (shared) and dedicated (single user) access mode? (Intermediate)**

Standard allows multiple users concurrently, with isolation between their code (sandboxed Python/Scala, restrictions on APIs, library/init-script governance) and enforces UC row filters/masks directly. Dedicated is assigned to one user or a group and runs arbitrary code with the assigned principal's permissions; historically needed for features like RDDs, R, ML runtimes, JVM-level access, and fine-grained access control is done through serverless filtering on newer runtimes. Pick standard for most SQL/Python data engineering and analytics sharing; dedicated for ML/GPU or legacy API needs.

**11. A cluster policy forces `spark_version` to an LTS but a team needs a newer runtime for a bug fix. How can this be handled without removing the policy? (Advanced)**

Use policy attribute types such as `allowlist` (multiple permitted versions) or `regex` on `spark_version`, or use policy-defined `"auto:latest-lts"` style selectors (the `auto:` aliases such as `auto:latest-lts`, `auto:latest-ml`). Create a second policy ("preview-runtime") with limited `Can Use` for the team, plus tag requirements so costs are attributed. Avoid giving unrestricted creation permission.

**12. Compare an instance pool with serverless compute for reducing start time. (Intermediate)**

Pools keep idle VMs and (optionally) preloaded runtimes; clusters attach and start in about a minute, but you pay cloud VM costs for idle capacity and manage sizing/quotas. Serverless compute is warm capacity operated by Databricks, starts in seconds, auto-scales and needs no sizing; but has restricted configuration (no init scripts, limited Spark confs, library restrictions, network via NCC) and bundled pricing. Choose pools for classic compute needing custom images/network/instances; serverless for general ETL/notebooks when the restrictions are acceptable.

**13. Explain `first_on_demand` and how the driver and workers are placed under `SPOT_WITH_FALLBACK`. (Advanced)**

`first_on_demand: N` makes the first N nodes of the cluster on-demand; the driver counts as one of them. With `N=1` the driver is on-demand and all workers are spot with on-demand fallback when spot capacity is unavailable (replacement uses on-demand to maintain size). With `N=0` on AWS the driver itself can land on spot, and losing the driver kills the whole cluster and the job run, which is why `first_on_demand >= 1` is the standard rule (enforce it in a policy). `N>1` places the first N-1 workers on-demand too, which stabilises shuffle files and driver-adjacent stages.

**14. How do job parameters reach a notebook, and what types do they arrive as? (Intermediate)**

Job-level parameters and task parameters (`base_parameters` for notebook tasks) are delivered as widgets; `dbutils.widgets.get` always returns strings, so parse types explicitly. A widget must be defined (or the parameter name must match an existing widget name) for `get` to succeed; defining defaults at the top of the notebook supports interactive runs. For other task types parameters are passed as CLI args (Python scripts, JARs) or SQL parameters. Use `dbutils.jobs.taskValues` to pass computed values between tasks.

**15. What is the safest way to deploy production jobs across dev/staging/prod workspaces? (Advanced)**

Use Databricks Asset Bundles (`databricks.yml`) with targets per environment: bundle defines jobs, pipelines, clusters/policies, permissions, UC resources; CI runs `bundle validate`, `deploy -t <target>`, and `bundle run` for smoke tests; `run_as` a service principal; code pinned by Git ref or deployed as a wheel; variables for catalog names and storage paths; no hand edits in the UI (drift detection through redeploy). Alternative: Terraform for platform resources plus bundles for workloads.

**16. Why is the DBFS root discouraged for production, and what replaces mounts? (Intermediate)**

DBFS root is a workspace-level, loosely governed storage location accessible to all workspace users by default (public root), and mounts embed credentials for all users of the workspace and bypass UC. Replacement: UC volumes (governed non-tabular files) and tables for data; external locations plus storage credentials for existing cloud paths. Mounts and credential passthrough are legacy and incompatible with newer security features; new workspaces may even disable DBFS root/public access.

**17. The `jobs/run-now` call times out client-side; you retry and now two runs exist. How do you prevent this? (Advanced)**

Send an `idempotency_token` (unique per logical trigger, up to 64 chars) with `run-now`/`runs/submit`; subsequent calls with the same token return the existing run. Also configure `max_concurrent_runs: 1` on the job to skip or queue overlapping runs (`queue.enabled`), and use run names/tags. SDKs retry on 429/5xx automatically but non-idempotent POSTs are only safe with tokens.

**18. Describe lineage capture in UC and its limits. (Advanced)**

Lineage is captured at runtime from query plans on UC-enabled compute, recording table and column-level edges between UC securables plus the entity that performed the operation (notebook, job, pipeline, query, dashboard). Gaps: data processed outside Databricks, non-UC (DBFS/Hive) paths, operations via unsupported APIs (e.g. some RDD or JVM-level manipulations), while dynamic SQL built from strings is still captured because capture is plan based, and temp views are resolved through to their source tables. Retention is time-limited (about one year, check docs). Access through `system.access.table_lineage`/`column_lineage` and Catalog Explorer; permissions: you see lineage only for objects you can access.

**19. Why does a standard (shared) access mode cluster restrict some APIs while a dedicated cluster does not? (Advanced)**

UC enforces row filters, column masks and credential scoping inside the compute process. On a multi-user cluster, unrestricted code (JVM access, arbitrary RDD internals, unmanaged init scripts) could read another user's vended credentials or skip the filter, so standard mode sandboxes user code and limits those surfaces. A dedicated cluster trusts a single principal, so it can expose full APIs; for tables with fine-grained policies, the filtering is pushed to serverless compute rather than trusting the user-controlled process.

**20. How does UC give compute access to a table's files without giving users the storage credential? (Intermediate)**

The storage credential (IAM role, managed identity or service account) is registered with UC, not with clusters. When a query resolves a table and the privilege check passes, UC issues a short-lived, path-scoped credential to the compute, which then reads the files directly. Users never see the role, and a revoked grant takes effect on the next resolution. A cluster that also carries its own cloud credential (instance profile) can bypass this, which is why those are removed.

**21. When is serverless jobs compute the wrong choice? (Intermediate)**

When the workload needs what serverless restricts: custom init scripts, arbitrary Spark confs, specific instance types or GPUs not offered, JVM-level libraries, or network paths that NCCs and private endpoints cannot reach. Also for long, steady, well-sized batch jobs where classic spot capacity is cheaper than the bundled serverless rate. Measure with `system.billing.usage` and the cloud bill rather than assuming.

**22. A user gets `PERMISSION_DENIED` selecting a table they have `SELECT` on. What do you check first? (Intermediate)**

Traversal privileges: `USE CATALOG` on the catalog and `USE SCHEMA` on the schema. Then the compute: it must be UC-capable (standard, dedicated, SQL warehouse or serverless) and, for catalogs with workspace bindings, the catalog must be bound to this workspace. Finally, check whether the grant went to a workspace-local group instead of an account group. `SHOW GRANTS <principal> ON ...` at each level answers most cases.

---

## References

- Databricks documentation home: https://docs.databricks.com/
- Databricks architecture and control/compute planes (docs home navigation): https://docs.databricks.com/en/getting-started/overview.html
- Unity Catalog: https://docs.databricks.com/en/data-governance/unity-catalog/index.html
- Compute: https://docs.databricks.com/en/compute/index.html
- Databricks Runtime release notes: https://docs.databricks.com/en/release-notes/runtime/index.html
- Databricks Connect: https://docs.databricks.com/en/dev-tools/databricks-connect/index.html
- Databricks CLI: https://docs.databricks.com/en/dev-tools/cli/index.html
- Databricks REST API reference: https://docs.databricks.com/api/
- Databricks SDK for Python: https://docs.databricks.com/en/dev-tools/sdk-python.html
- Databricks Asset Bundles: https://docs.databricks.com/en/dev-tools/bundles/index.html
- Secrets: https://docs.databricks.com/en/security/secrets/index.html
- Azure Databricks documentation: https://learn.microsoft.com/en-us/azure/databricks/
- Delta Lake: https://docs.delta.io/latest/index.html
- Apache Spark documentation: https://spark.apache.org/docs/latest/
- Spark Connect overview: https://spark.apache.org/docs/latest/spark-connect-overview.html
- Armbrust et al., "Delta Lake: High-Performance ACID Table Storage over Cloud Object Stores", PVLDB 2020.
- Armbrust et al., "Lakehouse: A New Generation of Open Platforms that Unify Data Warehousing and Advanced Analytics", CIDR 2021.
- Behm et al., "Photon: A Fast Query Engine for Lakehouse Systems", SIGMOD 2022.
- Books: Chambers & Zaharia, "Spark: The Definitive Guide"; Damji et al., "Learning Spark, 2nd Edition"; Bill Inmon, "Building the Data Lakehouse" (concepts).
