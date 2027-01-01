# Module 16 — Cloud Integration

## What you'll be able to do

- Configure Spark and Databricks to read/write S3, ADLS Gen2 and GCS with the correct connector, credential model and committer, and explain why each choice matters for correctness and cost.
- Choose between instance profiles, service principals, storage credentials and external locations, and explain the Unity Catalog credential-vending model.
- Migrate legacy DBFS mounts to Unity Catalog volumes and external locations.
- Design event-driven ingestion with Auto Loader notification mode, file-arrival triggers and cloud-native queues.
- Integrate Databricks with ADF, Glue, Dataflow, Event Hubs, Kinesis, Synapse and the Glue catalog.
- Provision workspaces, UC objects, clusters and jobs with Terraform, and ship code with Databricks Asset Bundles through GitHub Actions / Azure DevOps.

## Prerequisites

- Modules 01, 05, 06 (Delta), 07 (Streaming), 08 (Databricks platform), 09 (Workflows), 10 (patterns).
- Working familiarity with IAM (AWS), Entra ID / RBAC (Azure) and IAM / service accounts (GCP).

## Table of contents

1. [Reading from and writing to S3 / ADLS Gen2 / GCS](#1-reading-from-and-writing-to-s3--adls-gen2--gcs)
2. [IAM roles and service principals for cloud access](#2-iam-roles-and-service-principals-for-cloud-access)
3. [DBFS — mounts and Unity Catalog volumes](#3-dbfs--mounts-and-unity-catalog-volumes)
4. [Unity Catalog external locations and storage credentials](#4-unity-catalog-external-locations-and-storage-credentials)
5. [Integrating with Azure Data Factory / AWS Glue / GCP Dataflow](#5-integrating-with-azure-data-factory--aws-glue--gcp-dataflow)
6. [Event-driven pipelines](#6-event-driven-pipelines)
7. [Databricks on Azure — Azure-specific services](#7-databricks-on-azure--azure-specific-services)
8. [Databricks on AWS — AWS-specific services](#8-databricks-on-aws--aws-specific-services)
9. [Terraform for Databricks](#9-terraform-for-databricks)
10. [CI/CD for Databricks](#10-cicd-for-databricks)
11. [Deep-dive Q&A](#deep-dive-qa)
12. [Worked examples](#worked-examples)
13. [Cheat sheet](#cheat-sheet)
14. [Quiz](#quiz)
15. [Scenario-based problems](#scenario-based-problems)
16. [References](#references)

---

## Core concepts

### 1. Reading from and writing to S3 / ADLS Gen2 / GCS

#### 1.1 Object stores are not file systems

Everything in this module rests on one fact: S3, ADLS Gen2 and GCS are object stores (ADLS Gen2 with a hierarchical-namespace overlay). Spark was designed around HDFS semantics, and the Hadoop `FileSystem` connectors emulate those semantics on top of object APIs. The gaps show up as performance and correctness issues.

| Property | HDFS | S3 | ADLS Gen2 (HNS on) | GCS |
|---|---|---|---|---|
| Atomic directory rename | Yes, O(1) metadata | No - copy + delete per object | Yes, O(1) metadata | No - copy + delete per object |
| Listing | Fast, consistent | Paged LIST (1000 keys/page), prefix-based | Paged, directory-aware | Paged, prefix-based |
| Read-after-write consistency | Yes | Strong since Dec 2020 | Strong | Strong |
| Append | Yes | No (objects immutable) | Yes (append blobs / flush) | No (compose only) |
| Conditional create (put-if-absent) | Yes (via create-no-overwrite) | Added 2024 (`If-None-Match`); historically absent | Yes | Yes (`ifGenerationMatch`) |
| Hadoop scheme | `hdfs://` | `s3a://` | `abfss://` | `gs://` |

Consequences:

- The classic `FileOutputCommitter` (v1/v2) commits a job by renaming task output into the final directory. On S3/GCS a "rename" is copy + delete, so job commit is slow and non-atomic. v2 algorithm can leave partial output on failure. This is why Delta (transaction log) and cloud-optimised committers matter.
- Directory listing cost scales with number of objects. Partition discovery on millions of small files is dominated by LIST calls.
- Request rate limits: S3 supports ~3,500 PUT/COPY/POST/DELETE and ~5,500 GET/HEAD per second *per prefix*; ADLS has account-level ingress/egress and request limits; GCS has per-bucket scaling behaviour that grows with traffic (start-up ramp can return 429/503).

#### 1.2 Scheme and connector matrix

| Cloud | Use this scheme | Connector (OSS Spark) | On Databricks |
|---|---|---|---|
| AWS | `s3a://bucket/key` | `hadoop-aws` + `aws-java-sdk-bundle` (S3A) | `s3://`, `s3a://`, `s3n://` all resolve to the Databricks-optimised S3 client; prefer `s3://` or `s3a://` |
| Azure | `abfss://container@account.dfs.core.windows.net/path` | `hadoop-azure` (ABFS driver) | Built in |
| GCP | `gs://bucket/path` | `gcs-connector-hadoop3` | Built in |

Legacy: `wasbs://` (Blob driver) and `adl://` (ADLS Gen1, retired) should not be used for new work. `s3n://` is long deprecated.

#### 1.3 OSS Spark configuration

**S3A** (OSS Spark 3.5 ships against Hadoop 3.3.4; align `hadoop-aws` exactly with your Hadoop version or you get `NoSuchMethodError`/`ClassNotFoundException` for SDK classes).

```python
from pyspark.sql import SparkSession

spark = (
    SparkSession.builder
    .appName("s3a-demo")
    .config("spark.jars.packages", "org.apache.hadoop:hadoop-aws:3.3.4")
    # Credential chain: env vars, instance profile, web identity (IRSA)
    .config("spark.hadoop.fs.s3a.aws.credentials.provider",
            "com.amazonaws.auth.DefaultAWSCredentialsProviderChain")
    # Throughput tuning
    .config("spark.hadoop.fs.s3a.connection.maximum", "200")
    .config("spark.hadoop.fs.s3a.threads.max", "64")
    .config("spark.hadoop.fs.s3a.fast.upload", "true")   # default true in 3.3+
    # Committer: "magic" avoids rename; requires S3A committers + Spark cloud module
    .config("spark.hadoop.fs.s3a.committer.name", "magic")
    .config("spark.hadoop.fs.s3a.committer.magic.enabled", "true")
    .config("spark.sql.sources.commitProtocolClass",
            "org.apache.spark.internal.io.cloud.PathOutputCommitProtocol")
    .config("spark.sql.parquet.output.committer.class",
            "org.apache.spark.internal.io.cloud.BindingParquetOutputCommitter")
    .getOrCreate()
)

df = spark.read.parquet("s3a://my-bucket/raw/events/dt=2026-01-01/")
df.write.mode("overwrite").parquet("s3a://my-bucket/curated/events/")
```

Notes:

- The `spark-hadoop-cloud` module is required for `PathOutputCommitProtocol` / `BindingParquetOutputCommitter`.
- Magic committer writes multipart uploads that are only completed at job commit, so no rename and no visible partial output. Staging committers (`directory`, `partitioned`) use local FS/HDFS staging.
- Delta Lake does not use these committers for data files in the same way: it writes files directly under their final names and "commits" by writing a JSON log entry. The atomicity problem moves to the log (see below).

**ABFS (ADLS Gen2)** with a service principal (OAuth client credentials):

```python
acct = "mystorageacct"
suffix = f"{acct}.dfs.core.windows.net"

spark.conf.set(f"fs.azure.account.auth.type.{suffix}", "OAuth")
spark.conf.set(f"fs.azure.account.oauth.provider.type.{suffix}",
               "org.apache.hadoop.fs.azurebfs.oauth2.ClientCredsTokenProvider")
spark.conf.set(f"fs.azure.account.oauth2.client.id.{suffix}", client_id)
spark.conf.set(f"fs.azure.account.oauth2.client.secret.{suffix}", client_secret)
spark.conf.set(f"fs.azure.account.oauth2.client.endpoint.{suffix}",
               f"https://login.microsoftonline.com/{tenant_id}/oauth2/token")

df = spark.read.format("delta").load(f"abfss://lake@{suffix}/silver/orders")
```

On Databricks, never hard-code the secret; use `dbutils.secrets.get("scope", "key")` (or `{{secrets/scope/key}}` syntax inside cluster Spark config).

**GCS**: on Dataproc/GKE the connector uses the node service account via metadata server. Off-GCP or for impersonation use `fs.gs.auth.type` / `google.cloud.auth.service.account.json.keyfile` (names vary by connector version, check the connector's CONFIGURATION.md).

#### 1.4 Delta on object stores: the log atomicity problem

Delta commits by writing `_delta_log/<version>.json` and requires *mutual exclusion*: exactly one writer may create version N.

- ADLS Gen2, GCS, HDFS: atomic create-if-not-exists is available; OSS Delta uses it.
- S3 (OSS Delta): historically no put-if-absent. Single-cluster writers are safe with the default `S3SingleDriverLogStore`; **multi-cluster writes need `S3DynamoDBLogStore`** (a DynamoDB table provides the lock):

```properties
spark.delta.logStore.s3.impl=io.delta.storage.S3DynamoDBLogStore
spark.io.delta.storage.S3DynamoDBLogStore.ddb.tableName=delta_log
spark.io.delta.storage.S3DynamoDBLogStore.ddb.region=us-east-1
```

- S3 now supports conditional writes (`If-None-Match`); newer Delta/Databricks versions can use this. Verify your Delta version's release notes before dropping DynamoDB in OSS.
- On Databricks, multi-cluster concurrent writes to S3-backed Delta tables are supported out of the box (the platform coordinates commits); do not apply the OSS DynamoDB setup there.

#### 1.5 Performance and cost practices

| Concern | Practice |
|---|---|
| Small files | Target 128 MB-1 GB Parquet files; use `OPTIMIZE`, auto compaction and optimised writes (`delta.autoOptimize.optimizeWrite`, `delta.autoOptimize.autoCompact`). |
| LIST cost | Avoid deep date/hour/minute partition trees over raw data; prefer Delta (log-based listing, no LIST) or Auto Loader with file notifications. |
| Request throttling (S3 503 SlowDown, ADLS 503 ServerBusy, GCS 429) | Spread keys across prefixes (hash prefix is no longer mandatory on S3 but helps at extreme rates); lower write parallelism (`spark.sql.shuffle.partitions`, `maxRecordsPerFile`); enable retries (`fs.s3a.retry.limit`, `fs.azure.io.retry.max.retries`). |
| Cross-region egress | Co-locate compute and storage in the same region; use VPC gateway endpoints (S3) / service endpoints or private endpoints (Azure) / Private Google Access (GCS) to avoid NAT gateway per-GB charges. |
| Versioned buckets | Delta `VACUUM` deletes create delete markers; add lifecycle rules for noncurrent versions or storage balloons. |
| Lifecycle to cold tiers | Never transition `_delta_log` or live data files to Glacier/Archive; Delta cannot read them. Use lifecycle rules only on `vacuum`-ed paths or raw landing data you have finished with. |
| Read throughput | Columnar formats with predicate pushdown; `spark.sql.files.maxPartitionBytes` (default 128 MB) and `spark.sql.files.openCostInBytes` (default 4 MB) govern split sizing. |

#### 1.6 Reading with Databricks conveniences

```python
# Auto Loader over cloud storage (works on all three clouds)
(spark.readStream.format("cloudFiles")
    .option("cloudFiles.format", "json")
    .option("cloudFiles.schemaLocation", "s3://bucket/_schemas/events")
    .load("s3://bucket/landing/events/")
    .writeStream
    .option("checkpointLocation", "s3://bucket/_chk/events")
    .trigger(availableNow=True)
    .toTable("main.bronze.events"))
```

Gotcha: path-based access to a location governed by Unity Catalog requires an external location grant (`READ FILES` / `WRITE FILES`), or the read fails with a permission error even though the underlying IAM would allow it (when the cluster is not using legacy instance-profile access).

---

### 2. IAM roles and service principals for cloud access

#### 2.1 The credential hierarchy (from worst to best)

1. Static keys in code or Spark conf (leaks, rotation pain, no audit by principal). Avoid.
2. Static keys in secret scopes referenced from cluster config. Better, still long-lived.
3. Cluster-attached identity (AWS instance profile; Azure SP credentials in cluster conf; GCP cluster service account). Every user on that cluster inherits the same data access - coarse.
4. **Unity Catalog storage credentials** (IAM role / managed identity / GCP service account) with external locations and grants. Credentials are vended per request, scoped to the path and privilege; this is the target state.
5. Short-lived federated identity for CI/CD (OIDC, workload identity federation) - no stored secrets at all.

#### 2.2 AWS

**Instance profile (legacy cluster-level access)**

```
Databricks EC2 role (cross-account role created for workspace)
        |  iam:PassRole
        v
Instance profile role  -- s3:GetObject/PutObject/ListBucket --> bucket
```

The instance profile role must be registered in the workspace and the workspace cross-account role must have `iam:PassRole` on it. Anyone allowed to use that instance profile in a cluster gets the S3 permissions.

**Unity Catalog storage credential (AWS)** - an IAM role that Databricks assumes. Trust policy must trust the Databricks UC master role *and* include an `sts:ExternalId` condition, and (since 2023) the role must also trust itself (self-assuming) so the trust policy lists its own ARN:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": { "AWS": [
        "arn:aws:iam::<databricks-uc-master-account>:role/unity-catalog-prod-UCMasterRole-XXXX",
        "arn:aws:iam::<your-account>:role/my-uc-storage-role"
      ]},
      "Action": "sts:AssumeRole",
      "Condition": { "StringEquals": { "sts:ExternalId": "<storage-credential-external-id>" } }
    }
  ]
}
```

(Take the exact UC master role ARN from the Databricks docs / credential creation UI - do not copy from memory.) The external ID defends against the confused-deputy problem: another Databricks customer cannot trick the UC service into assuming your role because they would not know your credential's external ID.

Permission policy: `s3:GetObject`, `s3:PutObject`, `s3:DeleteObject`, `s3:ListBucket`, `s3:GetBucketLocation` on the bucket/prefix; plus `kms:Decrypt`, `kms:GenerateDataKey` if the bucket uses SSE-KMS.

**IRSA / EKS**: for OSS Spark on EKS, use IAM Roles for Service Accounts; S3A's `WebIdentityTokenCredentialsProvider` (via the default chain) picks up the projected token.

#### 2.3 Azure

| Mechanism | Scope | Notes |
|---|---|---|
| Storage account key / SAS | Account / container | Avoid. Keys are root-equivalent. |
| Service principal (OAuth) in Spark conf | Per storage account in conf | Secrets via Key Vault-backed scope. |
| Entra ID passthrough | User | Retired / deprecated for new designs. |
| **Access connector for Azure Databricks** (managed identity) used by a UC storage credential | UC | No secret to rotate; grant `Storage Blob Data Contributor` to the connector's identity on the account/container. |

RBAC specifics: ADLS data-plane access needs a *data* role (`Storage Blob Data Reader/Contributor/Owner`). `Contributor`/`Owner` at the management plane alone do **not** grant data access - a very common 403.

```bash
# Grant an access connector's managed identity access to a container
az role assignment create \
  --assignee-object-id "$CONNECTOR_PRINCIPAL_ID" \
  --assignee-principal-type ServicePrincipal \
  --role "Storage Blob Data Contributor" \
  --scope "/subscriptions/$SUB/resourceGroups/$RG/providers/Microsoft.Storage/storageAccounts/$ACCT/blobServices/default/containers/lake"
```

If the storage firewall is on, the Databricks subnets need service endpoints or private endpoints, and (for serverless compute) the NCC (network connectivity configuration) private endpoint rules or firewall allow-listing must be set up.

#### 2.4 GCP

- Cluster-level: the cluster runs as a Google service account (set in cluster config); grants on buckets apply to everyone on that cluster.
- Unity Catalog: a storage credential is backed by a Databricks-generated Google service account; you grant it `roles/storage.legacyBucketReader` and `roles/storage.objectAdmin` (verify role names against current docs) on the bucket.

#### 2.5 Service principals in Databricks vs cloud

Two different things share the name:

| Term | Defined in | Used for |
|---|---|---|
| Cloud service principal (Entra app registration, AWS role, GCP SA) | Cloud IAM | Access to storage, queues, KMS |
| Databricks service principal | Databricks account/workspace (SCIM) | Run jobs, call REST APIs, own objects, CI/CD; authenticated with OAuth M2M (client ID/secret) or OIDC federation |

Best practice: production jobs run **as** a Databricks service principal (`run_as`), not a person; the SP owns UC objects it creates; data access comes from UC grants, not cloud credentials on the cluster.

```python
# OAuth M2M (databricks-sdk) - unified auth picks up env vars
# DATABRICKS_HOST, DATABRICKS_CLIENT_ID, DATABRICKS_CLIENT_SECRET
from databricks.sdk import WorkspaceClient
w = WorkspaceClient()
print(w.current_user.me().user_name)   # the SP's application id
```

#### 2.6 Pitfalls

- **Mixing credential models**: a cluster with an instance profile plus UC. In UC-enabled modes the cluster's instance profile may be ignored for UC-governed paths, while still used for non-UC paths on single-user/no-isolation clusters; the resulting "works on cluster A, not B" bugs are access-mode related.
- **Missing KMS permissions** on SSE-KMS buckets: reads succeed on metadata, fail on data with `AccessDenied` from KMS.
- **Cross-account buckets** need both an IAM policy on the role and a bucket policy in the owner account (and `bucket-owner-full-control` ACL or `BucketOwnerEnforced` ownership for writes).
- **Token lifetime**: OAuth tokens to ADLS are refreshed by the ABFS driver; long-running streaming queries are fine, but SAS tokens embedded in conf expire and kill the stream.

---

### 3. DBFS — mounts and Unity Catalog volumes

#### 3.1 What DBFS is

DBFS is a Databricks abstraction layer mapping `dbfs:/` paths onto cloud storage:

```
dbfs:/                      -> DBFS root (workspace-provisioned bucket/container)
dbfs:/mnt/<name>            -> legacy mount of an external bucket/container
dbfs:/Volumes/...           -> (alias) UC volumes; canonical path is /Volumes/cat/schema/vol/...
/dbfs/...                   -> FUSE mount on driver/worker local FS (POSIX-style access)
file:/...                   -> local disk of the driver
```

Current guidance (verify against docs for your workspace date):

- DBFS root and mounts are **legacy** and not recommended; they bypass Unity Catalog governance (anyone with workspace access to a mount gets the mount's credential's reach).
- New workspaces have the public DBFS root disabled/restricted; UC-enabled shared compute and serverless do not support FUSE `/dbfs` access to mounts the same way.
- Replace with **external locations** (governed paths) and **volumes** (governed non-tabular files).

#### 3.2 Legacy mounts (know them for migration and interviews)

```python
configs = {
  "fs.azure.account.auth.type": "OAuth",
  "fs.azure.account.oauth.provider.type":
      "org.apache.hadoop.fs.azurebfs.oauth2.ClientCredsTokenProvider",
  "fs.azure.account.oauth2.client.id": dbutils.secrets.get("kv", "sp-id"),
  "fs.azure.account.oauth2.client.secret": dbutils.secrets.get("kv", "sp-secret"),
  "fs.azure.account.oauth2.client.endpoint":
      f"https://login.microsoftonline.com/{tenant}/oauth2/token",
}
dbutils.fs.mount(
    source="abfss://raw@mystorageacct.dfs.core.windows.net/",
    mount_point="/mnt/raw",
    extra_configs=configs,
)
dbutils.fs.mounts()          # list
dbutils.fs.unmount("/mnt/raw")
```

Problems: mount credentials are workspace-global; mounts are cached per cluster and go stale on credential rotation (`dbutils.fs.refreshMounts()`); no per-user audit trail on storage; not portable across workspaces; Terraform support is awkward (`databricks_mount`).

#### 3.3 Unity Catalog volumes

A volume is a UC securable (`catalog.schema.volume`) that governs a directory of arbitrary files.

| Type | Storage | Dropping the volume |
|---|---|---|
| Managed | Schema/catalog/metastore managed location | Files deleted (after retention) |
| External | Path under an external location | Only metadata dropped; files remain |

```sql
CREATE VOLUME main.raw.landing;                                     -- managed
CREATE EXTERNAL VOLUME main.raw.partner_drop
  LOCATION 's3://partner-bucket/drop/';                             -- external

GRANT READ VOLUME, WRITE VOLUME ON VOLUME main.raw.landing TO `etl-sp`;
```

Access paths:

```python
# POSIX path (works with pandas, open(), shutil, etc. on UC-enabled compute)
import pandas as pd
pdf = pd.read_csv("/Volumes/main/raw/landing/customers.csv")

# Spark
df = spark.read.format("csv").option("header", True).load("/Volumes/main/raw/landing/")

# dbutils / SDK
dbutils.fs.ls("/Volumes/main/raw/landing/")
dbutils.fs.cp("file:/tmp/model.bin", "/Volumes/main/ml/artifacts/model.bin")

# REST/SDK upload from outside Databricks
from databricks.sdk import WorkspaceClient
w = WorkspaceClient()
with open("report.pdf", "rb") as f:
    w.files.upload("/Volumes/main/raw/landing/report.pdf", f, overwrite=True)
```

Volumes are for **files**, not for tables: do not create Delta tables by path inside a volume (tables belong under managed storage or external-table locations; Databricks blocks overlapping table/volume paths).

#### 3.4 Migration playbook: mounts -> UC

```
1. Inventory      : dbutils.fs.mounts(); grep notebooks/jobs for "/mnt/"
2. Classify       : tabular data (Delta/Parquet) vs unstructured files vs libs/init scripts
3. Governance     : create storage credential + external location per bucket/container
4. Tables         : CREATE TABLE ... LOCATION (external) or SYNC / UCX tooling / DEEP CLONE to managed
5. Files          : external volume over the same path, or copy into managed volume
6. Code           : replace /mnt/x with table names or /Volumes paths (parameterise!)
7. Cutover        : dual-run, compare row counts + checksums, then remove mount + credential
```

Databricks Labs' UCX project automates assessment and parts of migration (verify current status on the Labs page).

Init scripts and libraries should also move: UC volumes (and workspace files) are the supported locations for init scripts/JARs/wheels on UC-enabled compute; DBFS-hosted init scripts are deprecated.

---

### 4. Unity Catalog external locations and storage credentials

#### 4.1 Object model

```
Metastore (one per region per account)
 |-- Storage credential  : wraps IAM role / managed identity / GCP SA
 |-- External location   : (cloud URL) + (storage credential)
 |       grants: READ FILES, WRITE FILES, CREATE EXTERNAL TABLE, CREATE EXTERNAL VOLUME, CREATE MANAGED STORAGE
 |-- Catalog  [MANAGED LOCATION ...]
 |     |-- Schema [MANAGED LOCATION ...]
 |           |-- Managed table / volume  -> under managed location
 |           |-- External table / volume -> under an external location
```

Managed storage root resolution for a managed table: schema `MANAGED LOCATION` -> catalog `MANAGED LOCATION` -> metastore root (if configured). Best practice today: do **not** rely on a single metastore root; assign a managed location per catalog (isolation, cost attribution, blast radius).

#### 4.2 DDL

```sql
-- 1. Storage credential (usually created via UI/CLI/Terraform because it needs the cloud role ARN)
-- 2. External location
CREATE EXTERNAL LOCATION IF NOT EXISTS finance_ext
  URL 's3://acme-finance-lake/curated'
  WITH (STORAGE CREDENTIAL finance_cred)
  COMMENT 'Curated finance data';

-- 3. Grants
GRANT READ FILES, WRITE FILES ON EXTERNAL LOCATION finance_ext TO `data-eng`;
GRANT CREATE EXTERNAL TABLE ON EXTERNAL LOCATION finance_ext TO `data-eng`;

-- 4. Use
CREATE TABLE finance.gl.ledger_ext
USING DELTA
LOCATION 's3://acme-finance-lake/curated/ledger';

-- 5. Catalog with its own managed storage
CREATE CATALOG finance MANAGED LOCATION 's3://acme-finance-lake/managed';

-- Validate
-- (UI: "Test connection"; CLI: databricks external-locations validate / API validate)
```

#### 4.3 How access actually works (credential vending)

```
User/Job on UC compute --> query planning sends (principal, table/path, op)
                           to Unity Catalog
UC checks grants --> OK?
UC calls cloud STS / Azure token / GCP token with the storage credential,
  scoped down (path prefix, read vs read-write) for a short TTL
UC returns the temporary credential to the engine (cluster / warehouse)
Engine reads/writes cloud storage directly with that scoped token
```

Properties worth stating in an interview:

- Data never flows through UC; only metadata and credentials do.
- Tokens are scoped to the table's path and the privilege requested, and short-lived.
- Users never hold, see, or need cloud IAM rights to the bucket. Direct cloud access to the same bucket (e.g. an engineer's own AWS credentials) bypasses UC governance - so lock bucket policies to the UC role and break-glass admins only.
- Path-based access is checked against the **longest matching** external location; overlapping external locations and tables nested under other tables' paths are rejected to keep governance unambiguous.

#### 4.4 External vs managed tables

| Aspect | Managed | External |
|---|---|---|
| Data lifecycle | `DROP TABLE` removes data (soft retention window, ~7 days for UNDROP) | `DROP TABLE` removes metadata only |
| Location | UC-chosen under managed location | You choose the path |
| Optimisations | Predictive optimization (auto OPTIMIZE/VACUUM/ANALYZE) available | Not eligible for predictive optimization (verify current support) |
| Interop | Treated as owned by UC; direct path access discouraged | Other engines can read/write the path |
| Use when | Default for new Delta tables | Data shared with non-Databricks writers, existing lake layout, regulatory placement |

#### 4.5 Federated and file-event features

- **Lakehouse Federation**: foreign catalogs (Snowflake, BigQuery, Postgres, MySQL, SQL Server, Redshift, Glue/Hive metastore federation, etc.) queried through UC with pushdown.
- **File events on external locations**: UC can manage the notification infrastructure (queues/subscriptions) per external location so that Auto Loader (`cloudFiles.useManagedFileEvents`) and file-arrival triggers do not each need their own SQS/Event Grid setup. Check that your DBR/serverless version supports it.

#### 4.6 Pitfalls

- External location URL must be a prefix of table/volume paths; granting `CREATE EXTERNAL TABLE` without `READ FILES` is a valid combination but surprises users.
- `s3://` vs `s3a://` mismatches in `LOCATION` can cause "location not covered by any external location" - register using the form UC expects (`s3://`) and use the same form in DDL.
- Trust policy not self-assuming (AWS) -> "credential validation failed" after the 2023 requirement.
- Missing "force" when dropping a credential still used by locations (`DROP STORAGE CREDENTIAL ... FORCE` breaks dependents).
- Workspace-to-metastore binding: external locations/credentials can be restricted to specific workspaces (`isolation mode` / workspace bindings) - a "works in prod workspace but not dev" cause.

---

### 5. Integrating with Azure Data Factory / AWS Glue / GCP Dataflow

#### 5.1 Where each tool fits

| Tool | Strength | Typical role next to Databricks |
|---|---|---|
| Azure Data Factory (ADF) / Synapse pipelines | 100+ connectors, copy activity, orchestration, SHIR for on-prem | Ingest from SaaS/on-prem into ADLS landing, then trigger Databricks jobs |
| AWS Glue | Serverless Spark ETL, crawlers, Glue Data Catalog, Glue Schema Registry | Catalog source of truth for AWS shops; Databricks can use Glue as a metastore or federate to it |
| GCP Dataflow (Apache Beam) | Unified batch/stream, autoscaling, exactly-once streaming w/ Pub/Sub | Stream pre-processing into GCS/BigQuery; Databricks consumes the output |
| Databricks Workflows / Lakeflow | Native orchestration, UC lineage | Prefer when all steps are Databricks |

Rule of thumb: let the cloud-native service do what it is uniquely good at (connectors, on-prem gateway, existing Beam code) and avoid a second Spark engine for transformation when you already run Databricks.

#### 5.2 ADF -> Databricks

ADF has Databricks activities: Notebook, Python, JAR, and (newer) Job activity that triggers a Databricks Workflow by job ID. Authentication to Databricks: linked service using an access token, managed identity, or service principal (managed identity / SP preferred).

```json
{
  "name": "RunDatabricksJob",
  "type": "DatabricksJob",
  "linkedServiceName": { "referenceName": "ls_databricks_mi", "type": "LinkedServiceReference" },
  "typeProperties": {
    "jobId": "123456789",
    "jobParameters": { "run_date": "@pipeline().parameters.run_date" }
  }
}
```

(Property names evolve; confirm against the current ADF Databricks Job activity schema.)

Design guidance:

- Prefer one ADF activity that triggers a multi-task Databricks Workflow over many notebook activities; you keep task-level retries, repair runs, lineage and a single cluster lifecycle in Databricks.
- Use ADF Copy to land raw files in ADLS; use Auto Loader to ingest from there (idempotent, checkpointed).
- Pass run identity (`run_date`, batch id) as job parameters; never rely on "now()" inside notebooks for backfills.
- Pass back outputs with `dbutils.notebook.exit(json.dumps(...))` for Notebook activities.

#### 5.3 AWS Glue

Three integration axes:

1. **Glue Data Catalog as Hive metastore for Databricks clusters** (legacy pattern): `spark.databricks.hive.metastore.glueCatalog.enabled true` and an instance profile with `glue:*` on the catalog. This is workspace-local metastore (hive_metastore), not UC.
2. **Federation into UC**: Lakehouse Federation connection to Glue / Hive metastore federation so UC governs access while tables remain in Glue.
3. **Glue as a job runner**: Glue ETL jobs (Spark/Python shell) writing to S3; Databricks reads the output. Glue Schema Registry can be used with Kafka/Kinesis producers (Databricks has no first-class integration - you decode with a UDF/library; Confluent Schema Registry is better supported via `from_avro` with registry options on Databricks).

```python
# Legacy: read a table through the Glue catalog (cluster configured with Glue)
spark.sql("SELECT * FROM glue_db.orders LIMIT 10")
```

#### 5.4 GCP Dataflow

Beam pipelines (Java/Python) read Pub/Sub, window/aggregate, write to GCS (Parquet/Avro) or BigQuery. Databricks consumption patterns:

- Dataflow writes Parquet/Avro to GCS partitions; Auto Loader ingests (file notification mode uses Pub/Sub for GCS notifications).
- Dataflow template "Pub/Sub to GCS" for simple landing.
- Databricks can read Pub/Sub via the built-in Pub/Sub source on recent runtimes (check runtime version) or via Spark connectors; for simple fan-in prefer Pub/Sub -> GCS -> Auto Loader.

#### 5.5 Handoff contract checklist

```
- Landing path convention  : /<domain>/<source>/<ingest_date>/<batch_id>/file
- Completion signal        : _SUCCESS marker OR manifest file OR event; Auto Loader ignores partial files only if writers use atomic rename/final PUT
- Schema                   : self-describing (Parquet/Avro) + schemaHints; never rely on CSV inference in prod
- Idempotency key          : batch_id propagated to bronze table column
- Retries                  : at-least-once handoff; downstream dedups
- Alerting                 : both tools alert; one owner per SLA
```

Pitfall: object stores expose objects only when the PUT completes, but ADLS (with HNS) can show a file at create time and fill it with appends - a reader can see a half-written file. Writers should write to a temp name and rename (atomic on HNS), or use a completion marker.

---

### 6. Event-driven pipelines

#### 6.1 Cloud event sources

| Cloud | Object-created events | Fan-out/queue | Notes |
|---|---|---|---|
| AWS | S3 Event Notifications -> SNS -> SQS (or EventBridge) | SQS | Auto Loader creates SNS+SQS automatically if permitted |
| Azure | Blob events -> Event Grid subscription -> Storage Queue | Storage Queue | Needs `Storage Queue Data Contributor` + Event Grid contributor rights for auto-setup |
| GCP | GCS Pub/Sub notifications | Pub/Sub subscription | Auto Loader creates topic + subscription |

#### 6.2 Auto Loader: directory listing vs file notification vs file events

```
cloudFiles.useNotifications = false (default)  -> directory listing
   - incremental listing (lexical ordering) on S3/ADLS/GCS reduces LIST work
   - simple, no extra cloud permissions
   - cost/latency grows with directory size; fine for millions of files with incremental listing

cloudFiles.useNotifications = true               -> file notification mode
   - Auto Loader provisions queue + subscription, consumes events
   - near-real-time, scales to very large dirs
   - requires cloud permissions; setup resources must be cleaned up (CloudFilesResourceManager)

External-location file events (managed)          -> UC manages events per external location
   - fewer per-stream resources; limits on number of notification queues disappear
   - requires supported DBR/serverless (verify)
```

```python
df = (spark.readStream.format("cloudFiles")
      .option("cloudFiles.format", "parquet")
      .option("cloudFiles.useNotifications", "true")
      .option("cloudFiles.region", "us-east-1")            # AWS
      .option("cloudFiles.schemaLocation", "s3://b/_schema/orders")
      .option("cloudFiles.backfillInterval", "1 day")      # safety-net rescan; events are best-effort
      .load("s3://b/landing/orders/"))
```

Important semantics: events are at-least-once and can be lost/late; always schedule a periodic backfill (`cloudFiles.backfillInterval`) for completeness. Exactly-once file processing is achieved by Auto Loader's checkpoint (RocksDB file-state store keyed by path+mtime); `cloudFiles.allowOverwrites` controls whether a re-uploaded same-named file is reprocessed (default false).

#### 6.3 Databricks file arrival trigger

A Workflow job trigger monitors a UC volume / external location path and starts the job when new files appear.

```yaml
# Asset Bundle job fragment
resources:
  jobs:
    ingest_orders:
      name: ingest_orders
      trigger:
        file_arrival:
          url: /Volumes/main/raw/landing/orders/
          min_time_between_triggers_seconds: 60
          wait_after_last_change_seconds: 30
      tasks:
        - task_key: ingest
          notebook_task:
            notebook_path: ../src/ingest.py
```

Limits: the path must be in UC (volume or external location), polling-based with documented lag; not a substitute for sub-second event handling.

#### 6.4 Pushing events into other compute

- **S3 event -> Lambda -> Databricks Jobs API `run-now`** with parameters: simple but you own retries/dedup/ordering. Use SQS between S3 and Lambda for buffering, and make `run-now` idempotent with `idempotency_token`.
- **Event Grid -> Azure Function / Logic App -> Jobs API**: same pattern.
- **Pub/Sub -> Cloud Function -> Jobs API**.

```python
# Lambda handler sketch (AWS) - idempotent job trigger
import os, json, urllib.request
def handler(event, context):
    for rec in event["Records"]:
        body = json.loads(rec["body"])
        key = body["Records"][0]["s3"]["object"]["key"]
        payload = json.dumps({
            "job_id": int(os.environ["JOB_ID"]),
            "job_parameters": {"object_key": key},
            "idempotency_token": rec["messageId"][:64],
        }).encode()
        req = urllib.request.Request(
            f'{os.environ["HOST"]}/api/2.1/jobs/run-now', data=payload,
            headers={"Authorization": f'Bearer {os.environ["TOKEN"]}',
                     "Content-Type": "application/json"})
        urllib.request.urlopen(req)
```

(Better: fetch the token from Secrets Manager / use OAuth M2M; `job_parameters` requires jobs defined with job-level parameters.)

#### 6.5 Design trade-offs

| Need | Choose |
|---|---|
| Minutes-latency file ingestion, simple | Auto Loader `availableNow` on a schedule or file-arrival trigger |
| Seconds-latency file ingestion | Auto Loader continuous + notifications / file events |
| Message-per-record | Kafka / Event Hubs / Kinesis / Pub/Sub, not file events |
| Exactly-once downstream | Idempotent writes (MERGE on key, or `txnAppId`/`txnVersion` for Delta batch writes) |

---

### 7. Databricks on Azure — Azure-specific services

#### 7.1 Platform specifics

- First-party service (Azure Databricks): billed through Azure, Entra ID SSO native, Azure RBAC, one resource per workspace in a managed resource group.
- Workspace storage: a managed storage account (DBFS root) in the managed resource group; customer data should live in your own ADLS Gen2 accounts.
- Networking: VNet injection (two subnets: host/container, delegated to `Microsoft.Databricks/workspaces`), Secure Cluster Connectivity (no public IPs on nodes, "NPIP"), Private Link (front-end and back-end/transitive), NSG rules managed by the service.
- Serverless: network connectivity configurations (NCC) and private endpoint rules to reach storage with firewalls.

#### 7.2 ADLS Gen2 + UC

```
Storage account (HNS enabled) --- container "lake"
     ^ Storage Blob Data Contributor
Access Connector for Azure Databricks (system- or user-assigned managed identity)
     ^ referenced by
UC storage credential --> external location abfss://lake@acct.dfs.core.windows.net/
```

Use hierarchical namespace always (atomic rename, ACLs, performance). Mind two ACL systems: Azure RBAC (coarse) and POSIX-like ACLs on the HNS (fine); with UC, rely on RBAC to the connector only and govern users through UC.

#### 7.3 Event Hubs (Kafka-compatible) with Structured Streaming

Event Hubs exposes a Kafka endpoint (port 9093, SASL_SSL, namespace in Standard tier or above). Use the built-in Kafka source rather than the legacy `azure-event-hubs-spark` connector.

```python
conn = dbutils.secrets.get("kv", "eh-connection-string")   # Endpoint=sb://...;SharedAccessKeyName=...;EntityPath=...
jaas = ('kafkashaded.org.apache.kafka.common.security.plain.PlainLoginModule required '
        f'username="$ConnectionString" password="{conn}";')

raw = (spark.readStream.format("kafka")
    .option("kafka.bootstrap.servers", "myns.servicebus.windows.net:9093")
    .option("subscribe", "clicks")                      # event hub name = topic
    .option("kafka.security.protocol", "SASL_SSL")
    .option("kafka.sasl.mechanism", "PLAIN")
    .option("kafka.sasl.jaas.config", jaas)
    .option("startingOffsets", "latest")
    .load())
```

Notes: the `kafkashaded.` prefix applies on Databricks (shaded Kafka client); in OSS Spark use `org.apache.kafka...`. Event Hubs partitions = Kafka partitions (fixed at creation in Standard; dynamic in Premium/Dedicated). Throughput is governed by throughput units / processing units; consumer groups map to `kafka.group.id` (not recommended to set with Spark; Spark generates unique group ids and manages offsets in its checkpoint). Entra ID/OAuth auth via SASL OAUTHBEARER is preferred over connection strings.

#### 7.4 Synapse and Fabric

- Synapse dedicated SQL pool connector: `com.databricks.spark.sqldw` format, staging through ADLS (`tempDir`), COPY statement under the hood. Legacy-ish; for new designs consider Lakehouse Federation or Fabric/OneLake.
- Synapse Spark and Databricks both read Delta in ADLS; to share, use Delta tables in storage with separate catalogs, or Delta Sharing.
- Microsoft Fabric/OneLake: ADLS-API-compatible; Databricks can read/write OneLake paths with the right auth, and UC tables can be exposed through mirroring/shortcuts (check current feature status).
- Azure SQL / SQL Server: `format("sqlserver")` connector or Lakehouse Federation.
- Cosmos DB: use the Cosmos Spark connector (`azure-cosmos-spark`), prefer the change feed for CDC.
- Key Vault: Key Vault-backed secret scopes (read-only from Databricks; created via UI/API using an Entra token).
- Purview: lineage/catalog scanning of Databricks; UC lineage is the primary source.

#### 7.5 Azure pitfalls

| Symptom | Likely cause |
|---|---|
| `403 This request is not authorized to perform this operation using this permission` | Management-plane role only; add `Storage Blob Data *` role; or storage firewall blocking subnets |
| `AuthorizationPermissionMismatch` | RBAC propagation delay (minutes) or wrong scope |
| `java.net.UnknownHostException: *.dfs.core.windows.net` | Private endpoint DNS zone not linked to the VNet |
| Slow listing | HNS disabled (flat namespace) |
| Streaming dies after hours | SAS token expired |

---

### 8. Databricks on AWS — AWS-specific services

#### 8.1 Platform specifics

- Control plane in Databricks' AWS account; data plane (clusters, S3 DBFS root bucket) in yours. Cross-account role for the workspace (EC2/VPC actions), credential configuration, storage configuration, network configuration (customer-managed VPC) objects registered at the account level.
- Networking: customer-managed VPC with private subnets in at least two AZs, PrivateLink for the control plane (front-end and back-end), S3/STS/Kinesis VPC endpoints to cut NAT cost, secure cluster connectivity (relay). Egress to Maven/PyPI via firewall or internal mirrors.
- Compute: EC2 instance types (Graviton supported), spot with fallback to on-demand (`availability: SPOT_WITH_FALLBACK`), EBS autoscaling, fleet instance types.

#### 8.2 S3 patterns

- One bucket per environment/domain with separate prefixes for `landing/`, `managed/`, `checkpoints/`, `tmp/`.
- Enable bucket versioning only where needed; set lifecycle rule to abort incomplete multipart uploads (7 days) - they accrue cost silently, and failed Spark writes leave them behind.
- SSE-KMS with a bucket key (`BucketKeyEnabled`) to cut KMS request cost.
- S3 Express One Zone is not a drop-in for Delta logs; verify before using.
- Block public access, enforce TLS (`aws:SecureTransport`) via bucket policy, restrict to VPC endpoint (`aws:sourceVpce`).

#### 8.3 Kinesis Data Streams

```python
df = (spark.readStream.format("kinesis")
      .option("streamName", "clickstream")
      .option("region", "us-east-1")
      .option("initialPosition", "latest")
      .option("maxFetchRate", "2.0")            # MB/s per shard cap (Databricks connector)
      .option("roleArn", "arn:aws:iam::123456789012:role/kinesis-reader")
      .load())
# columns: data (binary), streamName, partitionKey, sequenceNumber, approximateArrivalTimestamp
parsed = df.selectExpr("CAST(data AS STRING) AS json", "approximateArrivalTimestamp")
```

Notes: the Kinesis source is Databricks-specific (not in OSS Spark). Shard throughput limits (1 MB/s or 1,000 records/s write per shard, 2 MB/s read shared across classic consumers) dominate design; enhanced fan-out (`consumerMode` = `efo`) gives each consumer a dedicated 2 MB/s/shard (verify option names for your DBR). Because of the throughput cap, many teams use MSK (managed Kafka) or Kinesis -> Firehose -> S3 -> Auto Loader for simpler scaling.

#### 8.4 Glue Data Catalog

Options, in order of preference for new work: (1) UC as the catalog; Glue federated read-only for legacy tables; (2) hive_metastore backed by Glue for legacy workspaces. Do not let two catalogs write to the same Delta table location with divergent governance.

#### 8.5 Other AWS integrations

| Service | Integration |
|---|---|
| MSK / MSK Serverless | Kafka source/sink; IAM auth via `AWS_MSK_IAM` SASL mechanism (needs the MSK IAM auth jar on Databricks - bundled in recent runtimes; verify) |
| Redshift | Spark-Redshift connector (S3 staging via `tempdir`, UNLOAD/COPY) or Lakehouse Federation |
| DynamoDB | Read via export-to-S3 (preferred) or connector; DynamoDB Streams -> Kinesis adapter |
| Secrets Manager / SSM | Read in init scripts or via SDK; Databricks secret scopes preferred |
| Lambda / Step Functions | Trigger jobs via Jobs API; Step Functions has native Databricks integration patterns through Lambda |
| CloudWatch | Cluster log delivery goes to S3/DBFS; ship to CloudWatch via agent/init script |
| EMR | Migration source; map EMRFS/S3A configs to UC external locations |

#### 8.6 AWS pitfalls

- `java.nio.file.AccessDeniedException ... Bucket owner mismatch` on cross-account writes: enable `BucketOwnerEnforced`.
- Throttling on S3 with `SlowDown`: reduce parallel writers to one prefix; compaction jobs scattered across many partitions can create bursts.
- NAT gateway bills dominate: add gateway endpoint for S3 (free) and interface endpoints for STS/Kinesis.
- SQS / SNS auto-setup for Auto Loader needs `sqs:*`, `sns:*` on specific resources in the instance profile/storage credential (or use managed file events).

---

### 9. Terraform for Databricks

#### 9.1 Provider layout

Two provider configurations are needed because there are two API surfaces:

```
account-level (accounts.cloud.databricks.com / accounts.azuredatabricks.net)
   workspaces, metastores, metastore assignment, account groups, service principals,
   network/credential/storage configs (AWS), private access settings
workspace-level (https://<workspace>.cloud.databricks.com)
   clusters, jobs, secrets, catalogs/schemas/grants, SQL warehouses, cluster policies, repos, permissions
```

```hcl
terraform {
  required_providers {
    databricks = {
      source  = "databricks/databricks"
      version = "~> 1.50"        # pin; check the registry for the current release
    }
  }
  backend "s3" {
    bucket         = "acme-tfstate"
    key            = "databricks/prod.tfstate"
    region         = "us-east-1"
    dynamodb_table = "tf-locks"
    encrypt        = true
  }
}

provider "databricks" {
  alias         = "account"
  host          = "https://accounts.cloud.databricks.com"
  account_id    = var.databricks_account_id
  client_id     = var.sp_client_id        # account-level service principal (OAuth M2M)
  client_secret = var.sp_client_secret
}

provider "databricks" {
  alias         = "ws"
  host          = databricks_mws_workspaces.this.workspace_url
  client_id     = var.sp_client_id
  client_secret = var.sp_client_secret
}
```

Layering advice: separate state files for (1) cloud foundation (VPC, buckets, IAM), (2) account/workspace creation, (3) UC metastore/catalog/grants, (4) workspace content (clusters/policies/jobs). Workspace-content providers depend on workspace URL that only exists after layer 2; mixing them in one root module causes provider-configuration ordering errors.

#### 9.2 Unity Catalog on AWS

```hcl
resource "aws_iam_role" "uc_finance" {
  name               = "uc-finance-role"
  assume_role_policy = data.databricks_aws_unity_catalog_assume_role_policy.this.json
}
data "databricks_aws_unity_catalog_assume_role_policy" "this" {
  aws_account_id = var.aws_account_id
  role_name      = "uc-finance-role"
  external_id    = databricks_storage_credential.finance.aws_iam_role[0].external_id
}
# NOTE: external_id comes from the credential, which needs the role ARN - this is a known cycle.
# Break it by constructing the ARN as a string for the credential, or use a two-step apply
# (see provider docs for the recommended pattern).

resource "databricks_storage_credential" "finance" {
  provider = databricks.ws
  name     = "finance-cred"
  aws_iam_role {
    role_arn = "arn:aws:iam::${var.aws_account_id}:role/uc-finance-role"
  }
  comment = "Managed by Terraform"
}

resource "databricks_external_location" "finance" {
  provider        = databricks.ws
  name            = "finance-ext"
  url             = "s3://${aws_s3_bucket.finance.id}/curated"
  credential_name = databricks_storage_credential.finance.id
}

resource "databricks_grants" "finance_loc" {
  provider          = databricks.ws
  external_location = databricks_external_location.finance.id
  grant {
    principal  = "data-eng"
    privileges = ["READ_FILES", "WRITE_FILES", "CREATE_EXTERNAL_TABLE"]
  }
}

resource "databricks_catalog" "finance" {
  provider     = databricks.ws
  name         = "finance"
  storage_root = "s3://${aws_s3_bucket.finance.id}/managed"
  depends_on   = [databricks_external_location.finance]
}

resource "databricks_schema" "gl" {
  provider     = databricks.ws
  catalog_name = databricks_catalog.finance.name
  name         = "gl"
}
```

#### 9.3 Cluster policy, cluster, SQL warehouse, job

```hcl
resource "databricks_cluster_policy" "etl" {
  name = "etl-job-policy"
  definition = jsonencode({
    "spark_version"   : { "type": "regex", "pattern": "15\\.[0-9]+\\.x-scala2.12" },
    "node_type_id"    : { "type": "allowlist", "values": ["m6gd.xlarge", "m6gd.2xlarge"] },
    "autotermination_minutes": { "type": "fixed", "value": 30, "hidden": true },
    "custom_tags.team": { "type": "fixed", "value": "data-platform" }
  })
}

data "databricks_spark_version" "lts" {
  long_term_support = true
}

resource "databricks_job" "daily_orders" {
  name = "daily-orders"

  job_cluster {
    job_cluster_key = "etl"
    new_cluster {
      spark_version  = data.databricks_spark_version.lts.id
      node_type_id   = "m6gd.xlarge"
      policy_id      = databricks_cluster_policy.etl.id
      autoscale {
        min_workers = 2
        max_workers = 8
      }
      aws_attributes {
        availability           = "SPOT_WITH_FALLBACK"
        first_on_demand        = 1
        spot_bid_price_percent = 100
      }
      data_security_mode = "SINGLE_USER"
    }
  }

  task {
    task_key        = "bronze"
    job_cluster_key = "etl"
    notebook_task {
      notebook_path = "/Workspace/Shared/etl/bronze"
      base_parameters = { env = "prod" }
    }
    retry_on_timeout = true
    max_retries      = 2
  }

  schedule {
    quartz_cron_expression = "0 0 2 * * ?"
    timezone_id            = "UTC"
  }

  run_as {
    service_principal_name = var.etl_sp_application_id
  }

  email_notifications {
    on_failure = ["data-oncall@example.com"]
  }
}
```

#### 9.4 Operating Terraform with Databricks

| Topic | Guidance |
|---|---|
| Auth | OAuth M2M service principal or OIDC federation from CI. Avoid PATs. |
| State | Remote, locked, encrypted; state contains secrets (client secrets, tokens) - restrict access. |
| Drift | UI edits drift from code; set `workspace` permissions so only the CI SP edits jobs/policies, or use `terraform plan` in a nightly drift job. |
| Import | `terraform import` or `terraform plan -generate-config-out` (TF 1.5+ import blocks). The provider also ships an experimental exporter (`databricks_exporter`/`terraform-provider-databricks exporter`) to generate HCL from an existing workspace. |
| Jobs vs bundles | Terraform is best for platform objects (workspaces, UC, policies, warehouses); Asset Bundles (which use Terraform internally) are best for application artefacts (jobs, pipelines, notebooks) so app teams own them. |
| Ordering | `depends_on` for external location -> catalog; UC grants require principals to exist (account-level groups must be assigned to the workspace). |
| Secrets | `databricks_secret_scope` + `databricks_secret` write values into state; prefer Key Vault-backed scopes or create secrets out-of-band. |
| Permissions | `databricks_permissions` is authoritative per object (it replaces all ACLs on that object) - include all principals or you wipe others. `databricks_grants` is authoritative for a securable; `databricks_grant` is additive per principal. |

#### 9.5 Azure notes

```hcl
resource "azurerm_databricks_workspace" "this" {
  name                        = "dbx-prod"
  resource_group_name         = azurerm_resource_group.rg.name
  location                    = azurerm_resource_group.rg.location
  sku                         = "premium"          # required for UC, RBAC features
  managed_resource_group_name = "dbx-prod-managed"
  custom_parameters {
    no_public_ip                                         = true
    virtual_network_id                                   = azurerm_virtual_network.vnet.id
    public_subnet_name                                   = azurerm_subnet.public.name
    private_subnet_name                                  = azurerm_subnet.private.name
    public_subnet_network_security_group_association_id  = azurerm_subnet_network_security_group_association.pub.id
    private_subnet_network_security_group_association_id = azurerm_subnet_network_security_group_association.priv.id
  }
}

resource "azurerm_databricks_access_connector" "uc" {
  name                = "dbx-uc-connector"
  resource_group_name = azurerm_resource_group.rg.name
  location            = azurerm_resource_group.rg.location
  identity { type = "SystemAssigned" }
}

resource "azurerm_role_assignment" "uc_blob" {
  scope                = azurerm_storage_account.lake.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_databricks_access_connector.uc.identity[0].principal_id
}

resource "databricks_storage_credential" "azure" {
  name = "lake-cred"
  azure_managed_identity {
    access_connector_id = azurerm_databricks_access_connector.uc.id
  }
}
```

---

### 10. CI/CD for Databricks

#### 10.1 What gets deployed

| Artefact | Mechanism |
|---|---|
| Platform (workspaces, UC, policies) | Terraform (infra repo) |
| Application code: notebooks, Python packages, jobs, DLT/pipelines, dashboards, model serving endpoints | **Databricks Asset Bundles (DABs)** |
| Libraries | Wheels built in CI, uploaded to UC volumes / workspace files; referenced in job `libraries` |
| SQL/DDL migrations | Versioned scripts executed by a job task or a migration tool (Flyway-style) |
| Secrets | Out-of-band (Key Vault / Secrets Manager), never in repo |

#### 10.2 Asset Bundles

A bundle is a `databricks.yml` plus source files that declaratively defines resources and deployment targets.

```yaml
# databricks.yml
bundle:
  name: orders_etl

include:
  - resources/*.yml

variables:
  catalog:
    description: Target UC catalog
    default: dev

artifacts:
  orders_wheel:
    type: whl
    build: python -m build --wheel
    path: .

targets:
  dev:
    mode: development            # prefixes resources with [dev <user>], pauses schedules
    default: true
    workspace:
      host: https://dbc-dev.cloud.databricks.com
    variables:
      catalog: dev

  prod:
    mode: production
    workspace:
      host: https://dbc-prod.cloud.databricks.com
      root_path: /Workspace/Shared/.bundle/${bundle.name}/${bundle.target}
    run_as:
      service_principal_name: "11111111-2222-3333-4444-555555555555"
    variables:
      catalog: main
    permissions:
      - group_name: data-eng
        level: CAN_VIEW
```

```yaml
# resources/jobs.yml
resources:
  jobs:
    orders_daily:
      name: orders_daily_${bundle.target}
      schedule:
        quartz_cron_expression: "0 0 2 * * ?"
        timezone_id: UTC
      job_clusters:
        - job_cluster_key: main
          new_cluster:
            spark_version: 15.4.x-scala2.12
            node_type_id: m6gd.xlarge
            num_workers: 4
            data_security_mode: SINGLE_USER
      tasks:
        - task_key: transform
          job_cluster_key: main
          python_wheel_task:
            package_name: orders_etl
            entry_point: main
            parameters: ["--catalog", "${var.catalog}"]
          libraries:
            - whl: ./dist/*.whl
```

CLI workflow:

```bash
databricks bundle validate -t prod
databricks bundle deploy   -t prod
databricks bundle run orders_daily -t prod
databricks bundle summary  -t prod
databricks bundle destroy  -t dev --auto-approve
databricks bundle generate job --existing-job-id 123   # bootstrap from UI-created job
```

Under the hood: bundle deploy syncs files to the workspace `root_path`, uploads built artefacts, and applies resources through a Terraform engine embedded in the CLI (state stored in the workspace under `.bundle/.../state` by default). Newer CLI versions are moving toward a "direct" deployment engine; check release notes.

`mode: development` vs `production`: development prefixes names, tags resources, disables schedules/triggers, and lets you override the cluster with `--compute-id`; production validates that `run_as`/`root_path` are set sensibly and applies stricter checks (e.g. git branch check when configured).

#### 10.3 GitHub Actions

```yaml
name: deploy
on:
  push: { branches: [main] }
  pull_request:

permissions:
  id-token: write      # for OIDC federation
  contents: read

jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-python@v5
        with: { python-version: "3.11" }
      - run: pip install -e ".[dev]" && pytest -q tests/unit

  integration:
    needs: test
    if: github.event_name == 'pull_request'
    runs-on: ubuntu-latest
    env:
      DATABRICKS_HOST: ${{ vars.DBX_HOST_DEV }}
      DATABRICKS_CLIENT_ID: ${{ secrets.DBX_SP_ID }}
      DATABRICKS_CLIENT_SECRET: ${{ secrets.DBX_SP_SECRET }}
    steps:
      - uses: actions/checkout@v4
      - uses: databricks/setup-cli@main
      - run: databricks bundle validate -t dev
      - run: databricks bundle deploy -t dev
      - run: databricks bundle run integration_tests -t dev   # a job that runs pytest on the cluster

  deploy-prod:
    needs: test
    if: github.ref == 'refs/heads/main'
    runs-on: ubuntu-latest
    environment: production         # manual approval gate
    env:
      DATABRICKS_HOST: ${{ vars.DBX_HOST_PROD }}
      DATABRICKS_CLIENT_ID: ${{ secrets.DBX_PROD_SP_ID }}
      DATABRICKS_CLIENT_SECRET: ${{ secrets.DBX_PROD_SP_SECRET }}
    steps:
      - uses: actions/checkout@v4
      - uses: databricks/setup-cli@main
      - run: databricks bundle deploy -t prod
```

Better still: use OIDC token federation (`DATABRICKS_AUTH_TYPE=github-oidc` with a federation policy on the service principal) to drop the stored client secret. Pin `setup-cli` to a version tag rather than `main` in real pipelines.

#### 10.4 Azure DevOps

```yaml
trigger: { branches: { include: [main] } }
pool: { vmImage: ubuntu-latest }
variables:
  - group: databricks-prod            # holds DATABRICKS_HOST and Key Vault-linked secrets
steps:
  - script: curl -fsSL https://raw.githubusercontent.com/databricks/setup-cli/main/install.sh | sh
    displayName: Install Databricks CLI
  - script: databricks bundle deploy -t prod
    displayName: Deploy
    env:
      DATABRICKS_HOST: $(DATABRICKS_HOST)
      ARM_CLIENT_ID: $(sp-client-id)
      ARM_CLIENT_SECRET: $(sp-client-secret)
      ARM_TENANT_ID: $(tenant-id)
```

(For Azure, the CLI supports Entra ID service principal auth via `ARM_*` env vars or Azure CLI/managed identity auth.)

#### 10.5 Testing strategy

```
unit tests      : pure-Python transformations on a local SparkSession or Databricks Connect (fast, no cluster for logic that is DataFrame-in/DataFrame-out)
integration     : deploy bundle to dev target, run job against synthetic/sampled data in an isolated schema (e.g. dev_${user}_${git_sha})
data tests      : DLT expectations / dbt tests / Great Expectations at layer boundaries
promotion       : same artefact (wheel version) promoted dev -> staging -> prod; config differs only via bundle variables
rollback        : redeploy previous git tag; Delta time travel for data (RESTORE)
```

Gotchas: do not edit jobs in the prod UI (bundle redeploy overwrites); use `bundle deployment bind` to adopt existing resources; keep one bundle per deployable unit to avoid giant blast radius; use `git_source` jobs only if you accept runtime dependence on the Git provider's availability.

#### 10.6 Git folders (Repos) vs bundles

Git folders sync a branch into the workspace for development; bundles deploy a *versioned artefact set* for production. Production jobs should not point at a mutable branch in a user's Git folder.

---

## Deep-dive Q&A

**Q1 (Intermediate). Why is the classic FileOutputCommitter a problem on S3, and how do Delta and the S3A committers address it?**

The v1 committer writes task output to `_temporary/...` and renames at task commit and again at job commit. Rename on S3 is COPY + DELETE per object: O(bytes), non-atomic, and subject to throttling. A failure mid-commit leaves a mixture of old and new files. The v2 algorithm renames once at task commit, which makes partial job output visible if the job later fails. S3A "magic" committer writes each task's output as a pending multipart upload whose completion is deferred until job commit, so commit is just a series of completion calls plus a small manifest, with no copy. Delta sidesteps the problem differently: data files are written to their final names (unreferenced until committed), and the transaction is one atomic JSON file in `_delta_log`; orphaned files from failed jobs are invisible and later removed by VACUUM.

**Q2 (Advanced). Two independent OSS Spark clusters write to the same Delta table on S3. What can go wrong and how do you fix it?**

Delta needs atomic put-if-absent for `_delta_log/N.json`. Historically S3 lacked it, so two writers can both "succeed" creating version N with one silently overwriting the other, corrupting history. OSS fix: `S3DynamoDBLogStore` coordinating commits through a DynamoDB table (conditional put); alternatively funnel writes through one cluster. S3 now offers conditional writes, which newer Delta releases can leverage - check your version. On Databricks, the platform coordinates commits so multi-cluster writes are supported without DynamoDB.

**Q3 (Intermediate). A job reading ADLS fails with 403 although the service principal has Contributor on the storage account. Why?**

Contributor is a control-plane role; it grants no data access (and notably, `Contributor` lacks `Microsoft.Storage/.../blobs/read` data actions). The SP needs `Storage Blob Data Reader/Contributor/Owner` on the account or container (or ACLs on HNS paths). Also check storage firewall/private endpoints, and RBAC propagation delay.

**Q4 (Intermediate). Explain storage credential vs external location vs volume.**

A storage credential is the identity (IAM role, managed identity, GCP SA) UC uses to touch storage. An external location binds a cloud path prefix to a credential and is the unit of file-level grants (`READ FILES`, `WRITE FILES`, `CREATE EXTERNAL TABLE`). A volume is a governed directory of arbitrary files, managed (UC-chosen location) or external (under an external location). Tables, volumes and path access are all authorised through UC; the credential is never given to users.

**Q5 (Advanced). Walk through what happens when a user runs `SELECT * FROM main.sales.orders` on UC compute with an external table.**

Cluster/warehouse resolves the table via UC: UC checks `USE CATALOG`, `USE SCHEMA`, `SELECT`. UC issues a temporary, down-scoped credential for the table's path via the storage credential (AWS STS AssumeRole with session policy; Azure user-delegation/SAS or token; GCP downscoped token). The engine reads the Delta log and Parquet directly from storage using that credential. The query is logged to audit (`system.access.audit`) and lineage tables.

**Q6 (Intermediate). Why not use mounts anymore?**

Mount credentials are workspace-wide (everyone with mount access shares the SP's rights), bypass UC grants and per-user audit, go stale on rotation, are not supported on all UC compute (shared access mode/serverless), and are per workspace so they hurt DR/portability. Use external locations/volumes.

**Q7 (Advanced). Auto Loader file notification mode missed some files. How could that happen and how do you protect against it?**

Cloud notifications are at-least-once but best-effort: queue retention expiry, misconfigured filters, permissions failures, or events for files uploaded before the subscription existed. Mitigations: `cloudFiles.backfillInterval` (periodic full listing), alarms on queue age, `cloudFiles.includeExistingFiles` (default true) for first start, run a reconciliation query comparing landed object counts to bronze `_metadata.file_path`.

**Q8 (Intermediate). `allowOverwrites` - what is it for?**

By default Auto Loader treats a path as processed once seen. If upstream overwrites the same key with new content, the new content is ignored. `cloudFiles.allowOverwrites=true` makes it reprocess files whose modification time changes (produces duplicates unless downstream dedups). Better: writers should create unique file names.

**Q9 (Advanced). You manage workspaces, UC and jobs with Terraform. The first `apply` fails with a provider config error about workspace host. Why?**

The workspace provider's `host` depends on a resource (`databricks_mws_workspaces`) created in the same plan, so it is unknown at provider-configuration time. Split into separate root modules/states: account/workspace creation first, workspace content second (read the URL via remote state or data source).

**Q10 (Intermediate). `databricks_permissions` removed users' access after apply. Why?**

It is authoritative: it sets the complete ACL for that object. Any principal not declared is removed (except admins/owner defaults). Use one resource per object containing all principals, or manage grants through groups.

**Q11 (Intermediate). Difference between bundle `development` and `production` mode?**

Development: resources are name-prefixed with the user, tagged, schedules/triggers paused, deployment under user home; intended for per-developer sandboxes. Production: no prefixing, requires explicit `run_as`/`root_path` hygiene, validates that settings suit shared, scheduled deployment. Mode is a target property, not an environment variable.

**Q12 (Advanced). How do you make a Lambda-triggered Databricks run idempotent?**

SQS standard queues deliver at-least-once. Use `idempotency_token` on `jobs/run-now` (the same token returns the existing run instead of starting a new one), derived from the message/object identity (e.g. bucket+key+etag). Additionally make the job itself idempotent: write with MERGE on a business key or `replaceWhere` for partitions, and record processed batch ids.

**Q13 (Intermediate). Event Hubs through Kafka API: what are the key differences from a real Kafka cluster that affect Spark?**

Event Hubs namespace = cluster, event hub = topic; no topic auto-creation via Spark; throughput limited by TUs/PUs; partition count mostly fixed; consumer group semantics partially emulated; retention limited by tier; SASL PLAIN with `$ConnectionString` user. Offsets management is by Spark checkpoints, so Event Hubs checkpoint stores are irrelevant.

**Q14 (Advanced). Storage bills tripled after enabling versioning plus daily VACUUM. Diagnose.**

VACUUM deletes files, but with S3 versioning each delete creates a delete marker and keeps the noncurrent version, so nothing is freed. Add a lifecycle rule expiring noncurrent versions after a short window (e.g. 7 days > VACUUM retention) and abort-incomplete-multipart rules. Also check Delta time-travel retention and `_delta_log` growth.

**Q15 (Advanced). Design secrets handling for a CI pipeline deploying to three workspaces.**

One Databricks service principal per environment, OIDC federation from CI (no stored secret) or secrets in the CI secret store scoped by environment with approval gates. Separate Terraform state and bundle targets. Cloud credentials never flow through CI; data access is through UC. Rotate OAuth secrets (max lifetime configurable) and audit via `system.access.audit`.

**Q16 (Intermediate). When would you choose external tables over managed?**

When other engines must write the data, location must be fixed by regulation or existing lake layout, or data must survive table drop. Otherwise managed tables (automatic maintenance via predictive optimization, simpler lifecycle, UNDROP).

**Q17 (Advanced). Debugging: a job on shared-access-mode compute cannot read `dbfs:/mnt/raw` but works on single-user compute. Why?**

Mount access with workspace-wide credentials is not permitted/supported in the UC shared isolation model, which cannot use FUSE/instance-profile paths outside UC governance. Single-user or no-isolation modes can. Remedy: replace the mount with an external location + volume/table.

**Q18 (Intermediate). Why put checkpoints for Auto Loader/Streaming in a different prefix than data, and does it matter for UC?**

Isolation of lifecycle (checkpoints must never be vacuumed/lifecycle-expired), permissions (job SP only), and listing performance. Under UC, checkpoints in external locations require `WRITE FILES`; a volume path works too.

---

## Worked examples

### Worked example 1 — Secure multi-account S3 lakehouse with UC, end to end

Goal: a finance domain bucket, governed by UC, readable by analysts via tables only, writable by a pipeline service principal.

1. Create bucket `acme-finance-lake` (SSE-KMS, block public access, abort-multipart lifecycle).
2. Create IAM role `uc-finance-role` with the policy below and the self-assuming trust policy.

```json
{
  "Version": "2012-10-17",
  "Statement": [
    { "Effect": "Allow",
      "Action": ["s3:GetObject","s3:PutObject","s3:DeleteObject","s3:ListBucket","s3:GetBucketLocation"],
      "Resource": ["arn:aws:s3:::acme-finance-lake","arn:aws:s3:::acme-finance-lake/*"] },
    { "Effect": "Allow",
      "Action": ["kms:Decrypt","kms:GenerateDataKey"],
      "Resource": "arn:aws:kms:us-east-1:123456789012:key/KEYID" },
    { "Effect": "Allow", "Action": ["sts:AssumeRole"],
      "Resource": "arn:aws:iam::123456789012:role/uc-finance-role" }
  ]
}
```

3. Register in UC and grant:

```python
# run as metastore admin / via SDK
from databricks.sdk import WorkspaceClient
from databricks.sdk.service import catalog

w = WorkspaceClient()
cred = w.storage_credentials.create(
    name="finance-cred",
    aws_iam_role=catalog.AwsIamRoleRequest(role_arn="arn:aws:iam::123456789012:role/uc-finance-role"),
)
loc = w.external_locations.create(
    name="finance-ext", url="s3://acme-finance-lake/curated", credential_name=cred.name)

spark.sql("CREATE CATALOG IF NOT EXISTS finance MANAGED LOCATION 's3://acme-finance-lake/managed'")
spark.sql("CREATE SCHEMA IF NOT EXISTS finance.gl")
spark.sql("GRANT USE CATALOG ON CATALOG finance TO `analysts`")
spark.sql("GRANT USE SCHEMA, SELECT ON SCHEMA finance.gl TO `analysts`")
spark.sql("GRANT ALL PRIVILEGES ON SCHEMA finance.gl TO `finance-etl-sp`")
```

4. Lock the bucket policy so only `uc-finance-role` (and break-glass) can access: otherwise IAM users with direct S3 rights bypass UC.

Under the hood: when an analyst queries `finance.gl.ledger`, UC verifies grants and returns an STS credential from `AssumeRole` on `uc-finance-role` with an inline session policy limiting it to the table's prefix with read actions. The analyst's cluster has no instance profile; the same query on a cluster without UC cannot access the bucket.

Verification: `SELECT * FROM system.access.audit WHERE action_name = 'generateTemporaryTableCredential'` shows who requested credentials; `system.access.table_lineage` shows read/write lineage.

### Worked example 2 — Event-driven landing-to-bronze pipeline with Auto Loader and a DAB

Requirement: partner drops CSV files into `s3://acme-landing/orders/` at irregular times; 5-minute freshness; at-least-once delivery from partner (duplicates by re-upload).

```python
# src/bronze_orders.py
from pyspark.sql import functions as F

def run(spark, catalog: str):
    src = "s3://acme-landing/orders/"
    chk = "s3://acme-lake/_checkpoints/bronze_orders"
    sch = "s3://acme-lake/_schemas/bronze_orders"

    stream = (spark.readStream.format("cloudFiles")
        .option("cloudFiles.format", "csv")
        .option("header", "true")
        .option("cloudFiles.schemaLocation", sch)
        .option("cloudFiles.schemaEvolutionMode", "addNewColumns")
        .option("cloudFiles.schemaHints", "order_id BIGINT, amount DECIMAL(18,2), order_ts TIMESTAMP")
        .option("cloudFiles.useNotifications", "true")
        .option("cloudFiles.backfillInterval", "1 day")
        .load(src)
        .withColumn("_src_file", F.col("_metadata.file_path"))
        .withColumn("_ingest_ts", F.current_timestamp()))

    (stream.writeStream
        .option("checkpointLocation", chk)
        .option("mergeSchema", "true")
        .trigger(availableNow=True)
        .toTable(f"{catalog}.bronze.orders_raw"))
```

```yaml
# resources/orders.yml
resources:
  jobs:
    bronze_orders:
      name: bronze_orders_${bundle.target}
      trigger:
        file_arrival:
          url: s3://acme-landing/orders/
          min_time_between_triggers_seconds: 120
      tasks:
        - task_key: ingest
          spark_python_task:
            python_file: ../src/run_bronze.py
            parameters: ["${var.catalog}"]
          environment_key: default
      environments:
        - environment_key: default
          spec: { client: "2", dependencies: [] }
```

Silver dedups with MERGE on `order_id` (see Module 10). What happens under the hood: the file-arrival trigger polls the external location; when a new object appears it starts a run (serverless, here); Auto Loader consults its RocksDB file-state in the checkpoint, discovers new files via the notification queue (plus periodic backfill), reads them, and the Delta commit is atomic. If the job fails halfway, rerun is safe: the stream checkpoint ensures each file contributes to exactly one successful commit; duplicates from partner re-uploads of *different* file names are removed in silver.

### Worked example 3 — Terraform + Bundle + GitHub Actions promotion flow

Layout:

```
infra/                       # Terraform (platform team)
  01-foundation/             # VPC, buckets, IAM
  02-workspace/              # databricks_mws_*
  03-uc/                     # metastore, catalogs, external locations, grants
  04-workspace-content/      # policies, warehouses, SPs, secret scopes
app/                         # Asset Bundle (data engineering team)
  databricks.yml
  resources/
  src/
  tests/
.github/workflows/
```

Flow:

1. PR opens: unit tests (local Spark), `databricks bundle validate -t dev`, deploy to the dev target as the CI service principal in a sandbox catalog (`dev` with schema suffix `_pr123`), run an integration job on a small sample, publish results as a PR check.
2. Merge to main: build wheel `orders_etl-1.4.0`, deploy to `staging` with `run_as` the staging SP; run the job on a production-like data subset; compare row counts/aggregates with a `data_diff` task.
3. Manual approval on the `production` environment; deploy to `prod`. Schedules in prod are active because mode is production; the wheel version is identical to staging.
4. Rollback: re-run the deploy workflow with the previous tag; data is protected by Delta `RESTORE TABLE ... TO VERSION AS OF`.

Under the hood: `bundle deploy` (a) uploads files to `${workspace.root_path}`, (b) renders the bundle to Terraform JSON, (c) diffs against remote state, (d) calls the Jobs API to create/update jobs by stable resource key. Renaming a resource key in YAML destroys and recreates the job (new job ID, lost run history) - use `bundle deployment bind` or keep keys stable.

---

## Cheat sheet

| Area | Item | Value / Command |
|---|---|---|
| Schemes | S3 / ADLS / GCS | `s3a://` (or `s3://` on DBR) / `abfss://c@acct.dfs.core.windows.net` / `gs://` |
| S3A committer | Magic | `fs.s3a.committer.name=magic`, `fs.s3a.committer.magic.enabled=true`, `PathOutputCommitProtocol` |
| Delta on S3 (OSS multi-cluster) | LogStore | `spark.delta.logStore.s3.impl=io.delta.storage.S3DynamoDBLogStore` |
| ABFS OAuth | Conf | `fs.azure.account.auth.type.<acct>.dfs.core.windows.net=OAuth` + `ClientCredsTokenProvider` |
| Split sizing | Files | `spark.sql.files.maxPartitionBytes=128MB`, `spark.sql.files.openCostInBytes=4MB` |
| UC privileges (files) | External location | `READ FILES`, `WRITE FILES`, `CREATE EXTERNAL TABLE`, `CREATE EXTERNAL VOLUME`, `CREATE MANAGED STORAGE` |
| UC privileges (volumes) | Volume | `READ VOLUME`, `WRITE VOLUME` |
| Volume path | POSIX | `/Volumes/<catalog>/<schema>/<volume>/<path>` |
| Mounts (legacy) | List/remove | `dbutils.fs.mounts()`, `dbutils.fs.unmount()`, `dbutils.fs.refreshMounts()` |
| Auto Loader notifications | Options | `cloudFiles.useNotifications`, `cloudFiles.backfillInterval`, `cloudFiles.allowOverwrites`, `cloudFiles.schemaLocation` |
| File arrival | Job trigger | `trigger.file_arrival.url`, `min_time_between_triggers_seconds`, `wait_after_last_change_seconds` |
| Idempotent trigger | Jobs API | `POST /api/2.1/jobs/run-now` with `idempotency_token` |
| Event Hubs (Kafka) | Config | port 9093, `SASL_SSL`, `PLAIN`, user `$ConnectionString`; Databricks shaded class prefix `kafkashaded.` |
| Kinesis | Format | `.format("kinesis")` with `streamName`, `region`, `initialPosition` (Databricks only) |
| Terraform | Core resources | `databricks_mws_workspaces`, `databricks_metastore`, `databricks_storage_credential`, `databricks_external_location`, `databricks_catalog`, `databricks_grants`, `databricks_cluster_policy`, `databricks_job`, `databricks_permissions` |
| Bundles | Commands | `databricks bundle validate / deploy / run / destroy / summary / generate` |
| Bundle modes | Target | `mode: development` / `production`, `run_as`, `root_path` |
| Auth in CI | Env | `DATABRICKS_HOST`, `DATABRICKS_CLIENT_ID`, `DATABRICKS_CLIENT_SECRET` (OAuth M2M) |
| Audit | System tables | `system.access.audit`, `system.access.table_lineage` |

---

## Quiz

**1.** Which Azure role must a UC access connector's managed identity hold to read/write ADLS data?
A. Contributor  B. Storage Blob Data Contributor  C. Reader  D. User Access Administrator

**2.** On S3, why is the FileOutputCommitter's job commit slow?
A. Checksums are computed  B. Rename is copy + delete per object  C. S3 forbids multi-part  D. Executors serialise writes

**3.** In an AWS storage credential trust policy, the `sts:ExternalId` condition mainly protects against:
A. Token expiry  B. The confused-deputy problem  C. Cross-region traffic  D. KMS key deletion

**4.** Dropping an external volume results in:
A. Files deleted  B. Only UC metadata removed  C. Bucket deleted  D. Error unless empty

**5.** Which is correct about `databricks_permissions` in Terraform?
A. Additive  B. Authoritative for that object  C. Only affects clusters  D. Requires account provider

**6.** Auto Loader file-notification mode events are:
A. Exactly once and ordered  B. At-least-once and best-effort, so backfill is advisable  C. Never duplicated  D. Only available on Azure

**7.** Which isolates Terraform provider ordering problems when creating a workspace and its contents?
A. `depends_on` only  B. Separate state/root modules for account vs workspace layers  C. Using `count`  D. Using PATs

**8.** What is the recommended way for new work to give users governed file access on Databricks?
A. DBFS mounts  B. UC volumes / external locations  C. Instance profiles on all clusters  D. Storage account keys

**9.** `idempotency_token` on `jobs/run-now` is used to:
A. Encrypt payloads  B. Avoid duplicate runs on retried triggers  C. Select cluster  D. Set run_as

**10.** In `mode: development` a bundle:
A. Applies prod schedules  B. Prefixes resource names and pauses schedules/triggers  C. Deletes state  D. Requires service principal

<details markdown="1">
<summary>Answers</summary>

1. B - data-plane role is required; Contributor is management plane only.
2. B - object stores have no atomic rename; copy + delete scales with data.
3. B - external ID prevents another tenant from making the UC service assume your role.
4. B - external volume's files stay in the cloud location.
5. B - it replaces the full ACL for the object.
6. B - events can be lost/duplicated, hence `cloudFiles.backfillInterval`.
7. B - workspace host unknown until workspace exists.
8. B - governed, audited, credential-vended.
9. B - same token returns the existing run.
10. B - dev mode isolates per user and avoids accidental scheduled runs.

</details>

---

## Scenario-based problems

### Scenario 1 — "Permission denied only in prod" (debugging)

Symptoms: A nightly job reading `s3://acme-finance-lake/curated/ledger` via an external table succeeds in dev, fails in prod with `Input path ... overlaps with ... / PERMISSION_DENIED: User does not have READ FILES on External Location`. Same code, same bucket naming. Prod job runs as service principal `etl-prod-sp`. 40 TB table, 6 downstream consumers.

<details markdown="1">
<summary>Solution</summary>

Reasoning: dev works because the developer is a metastore admin / owner of the external location, or because dev has a legacy instance profile. In prod the SP only has what was granted.

Checklist:
```sql
SHOW GRANTS ON EXTERNAL LOCATION finance_ext;
SHOW GRANTS `etl-prod-sp` ON TABLE finance.gl.ledger_ext;
DESCRIBE EXTERNAL LOCATION finance_ext;
```
Needed for external table reads: `USE CATALOG`, `USE SCHEMA`, `SELECT` on the table. `READ FILES` on the location is required only for path-based access. The error mentions path access, so the code uses `spark.read.load("s3://...")`. Either switch to the table name (preferred: governed through table grants), or grant `READ FILES`. Also check workspace binding of the external location (prod workspace may not be bound).

Fix:
```sql
GRANT USE CATALOG ON CATALOG finance TO `etl-prod-sp`;
GRANT USE SCHEMA, SELECT ON SCHEMA finance.gl TO `etl-prod-sp`;
-- only if path access is truly needed:
GRANT READ FILES ON EXTERNAL LOCATION finance_ext TO `etl-prod-sp`;
```
Codify in Terraform `databricks_grants` so dev/prod do not drift.
</details>

### Scenario 2 — Slow, expensive writes to S3 with throttling (debugging)

Symptoms: A 6 TB daily Parquet (not Delta) write to `s3a://lake/curated/events/dt=.../hr=.../` takes 3 hours; logs show `503 Slow Down` and a long tail after tasks finish at 100%. Cluster is idle for the last 70 minutes. 20,000 output files per day.

<details markdown="1">
<summary>Solution</summary>

Diagnosis: the idle tail is job commit renaming (copy+delete) 20,000 files via FileOutputCommitter; 503s come from high request concurrency against a few prefixes; too many tiny files (6 TB / 20k = 300 MB is fine, but check the distribution; hr-level partitioning with skew could make many files tiny).

Fixes in order:
1. Write Delta instead of Parquet (log-based commit, no rename).
2. If Parquet must stay: S3A magic committer (config in section 1.3) or EMRFS/Databricks optimised commit.
3. Reduce partitions: partition by `dt` only; `repartition("dt")` / `maxRecordsPerFile` to control file counts; coalesce before write.
4. Retry config: `fs.s3a.retry.limit`, and lower concurrency (`fs.s3a.threads.max`, fewer concurrent tasks).
5. Lifecycle rule for aborted multipart uploads.

```python
(df.repartition("dt")
   .write.format("delta").mode("overwrite")
   .option("replaceWhere", f"dt = '{run_date}'")
   .option("maxRecordsPerFile", 5_000_000)
   .save("s3://lake/curated/events"))
```
</details>

### Scenario 3 — Coding: idempotent trigger Lambda

Constraints: S3 -> SQS -> Lambda; messages can be delivered more than once; each object must produce exactly one job run; job id 4242 accepts parameter `object_key`.

Starter code:

```python
import os, json, urllib.request

def handler(event, context):
    for rec in event["Records"]:
        body = json.loads(rec["body"])
        key = body["Records"][0]["s3"]["object"]["key"]
        # TODO: trigger the Databricks job run
```

<details markdown="1">
<summary>Solution</summary>

Derive the token from the object identity (bucket, key, etag/sequencer) rather than the SQS message id, since S3 itself can emit duplicate notifications with different message ids. Tokens must be <= 64 characters. Handle partial failures by raising only for failed messages (use batch item failures).

```python
import os, json, hashlib, urllib.request, urllib.error

HOST = os.environ["DBX_HOST"]
TOKEN_SECRET_ARN = os.environ["DBX_TOKEN_SECRET_ARN"]   # fetch with boto3 secretsmanager, cache at module scope
JOB_ID = int(os.environ["JOB_ID"])

def _token():
    import boto3
    if not hasattr(_token, "v"):
        _token.v = boto3.client("secretsmanager").get_secret_value(SecretId=TOKEN_SECRET_ARN)["SecretString"]
    return _token.v

def _run_now(key: str, etag: str):
    ident = hashlib.sha256(f"{key}:{etag}".encode()).hexdigest()[:64]
    payload = json.dumps({
        "job_id": JOB_ID,
        "job_parameters": {"object_key": key},
        "idempotency_token": ident,
    }).encode()
    req = urllib.request.Request(
        f"{HOST}/api/2.1/jobs/run-now", data=payload, method="POST",
        headers={"Authorization": f"Bearer {_token()}", "Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=20) as r:
        return json.loads(r.read())

def handler(event, context):
    failures = []
    for rec in event["Records"]:
        try:
            s3 = json.loads(rec["body"])["Records"][0]["s3"]["object"]
            _run_now(s3["key"], s3.get("eTag", s3.get("sequencer", "")))
        except Exception:
            failures.append({"itemIdentifier": rec["messageId"]})
    return {"batchItemFailures": failures}   # requires ReportBatchItemFailures on the event source mapping
```

Why it works: the same (key, etag) always yields the same token; Databricks returns the existing run for a repeated token, so retries and duplicate events do not create duplicate runs. (Idempotency tokens are retained for a limited window, so also make the job idempotent.) Better alternative at scale: skip Lambda and use Auto Loader / file-arrival triggers.
</details>

### Scenario 4 — Coding: migrate mount-based code to UC safely

Situation: 300 notebooks use `/mnt/raw/...` and `/mnt/curated/...`. Mounts point to `abfss://raw@acct...` and `abfss://curated@acct...`. Prod must keep running during migration; zero edits to 300 notebooks in one release is not possible.

Starter code:

```python
# helper used by notebooks today
def p(path: str) -> str:
    return f"/mnt/{path}"
```

<details markdown="1">
<summary>Solution</summary>

Strategy: introduce a path resolution layer with a feature flag, migrate data governance first, then flip. Steps: create credential + external locations for both containers; create external volumes over the same paths (`/Volumes/main/raw/raw_files`) so *no data copy* is needed; convert Delta data to tables via `CREATE TABLE ... LOCATION`; flip the resolver; remove mounts after one release cycle.

```python
import os

_BASE = {
    "raw":     {"legacy": "/mnt/raw",     "uc": "/Volumes/main/raw/raw_files"},
    "curated": {"legacy": "/mnt/curated", "uc": "/Volumes/main/curated/curated_files"},
}

def p(zone: str, rel: str) -> str:
    mode = os.environ.get("PATH_MODE") or spark.conf.get("app.path_mode", "legacy")
    return f"{_BASE[zone][mode]}/{rel.lstrip('/')}"

# usage
df = spark.read.format("delta").load(p("curated", "orders"))
```
```sql
CREATE EXTERNAL VOLUME main.raw.raw_files
  LOCATION 'abfss://raw@acct.dfs.core.windows.net/';
CREATE TABLE main.curated.orders USING DELTA
  LOCATION 'abfss://curated@acct.dfs.core.windows.net/orders';
```
Validation: run both modes on a canary job and diff row counts/checksums; grep for remaining `"/mnt/"` strings in CI (a lint step fails the build when new ones appear); flip `PATH_MODE=uc` per job via bundle variables; finally `dbutils.fs.unmount` and revoke the mount SP. Where code uses tables, prefer `spark.table("main.curated.orders")` over any path.
</details>

### Scenario 5 — Terraform drift and a destroyed ACL

Symptoms: After a routine `terraform apply`, a team loses access to a shared SQL warehouse and two jobs; engineers say they had been added manually via the UI last week. Environment: 1 workspace, 40 jobs, 12 warehouses, 3 platform engineers.

<details markdown="1">
<summary>Solution</summary>

Cause: `databricks_permissions` is authoritative; UI-added principals not in HCL are removed on apply. Immediate recovery: re-add via UI/API, then codify. Prevent recurrence:

1. Include all intended principals (use groups) in the `databricks_permissions` blocks, e.g.
```hcl
resource "databricks_permissions" "wh_use" {
  sql_endpoint_id = databricks_sql_endpoint.shared.id
  access_control { group_name = "analysts"      permission_level = "CAN_USE" }
  access_control { group_name = "platform-eng"  permission_level = "CAN_MANAGE" }
}
```
2. Always run `terraform plan` in PR with the output posted for review; look for `- access_control`.
3. Run a scheduled drift detection plan (nightly) and alert on non-empty diff.
4. Restrict UI permission editing (e.g. only admins CAN_MANAGE) so manual edits are rare.
5. Use `terraform plan -generate-config-out` / the exporter to import existing objects.
</details>

### Scenario 6 — Event Hubs stream stalls after a week

Symptoms: A streaming job reading Event Hubs via the Kafka endpoint runs fine, then at ~7 days begins failing with authentication errors; restarts succeed. Connection string stored in a Key Vault-backed scope. Cluster is a long-lived job cluster.

<details markdown="1">
<summary>Solution</summary>

Probable causes: (1) the SAS key was rotated in Event Hubs and the cluster's config (captured at start through the JAAS string) is stale; the secret is read once at query start; (2) a policy-based token expiry. Remedies: restart the query on a schedule or on auth failure (job with retries re-reads the secret); prefer OAUTHBEARER with a managed identity/service principal and the Kafka OAuth callback handler, so tokens refresh in-process; alert on `StreamingQueryListener` termination; set job `max_retries` with a restart-on-failure policy. Do not hardcode the connection string in Spark conf.
</details>

---

## Reconcile an interrupted cloud transfer

A successful listing only describes objects present at a point in time. Use an immutable source manifest with version identifiers. A name present at both ends may still refer to a stale copy.

```python
expected = {"a": 3, "b": 4, "c": 2}
copied = {"a": 3, "b": 2, "extra": 1}
print(sorted(k for k, v in expected.items() if copied.get(k) != v))
print(sorted(copied.keys() - expected.keys()))
```

```text
['b', 'c']
['extra']
```

## Review questions

**1. Why compare against a pinned manifest?**

A changing source can otherwise make a complete copy look incomplete or mix generations.

**2. When can a reader switch prefixes?**

Validate content and permissions, then publish the new manifest pointer as a single guarded update.

**3. Should extra objects be deleted immediately?**

First check ownership, retention and references from older snapshots. A difference report alone cannot authorize removal.

## References

- Apache Spark documentation: https://spark.apache.org/docs/latest/
- Spark Cloud Integration guide: https://spark.apache.org/docs/latest/cloud-integration.html
- Hadoop S3A documentation: https://hadoop.apache.org/docs/stable/hadoop-aws/tools/hadoop-aws/index.html
- Hadoop ABFS documentation: https://hadoop.apache.org/docs/stable/hadoop-azure/abfs.html
- Databricks documentation: https://docs.databricks.com/
- Azure Databricks documentation: https://learn.microsoft.com/azure/databricks/
- Unity Catalog: https://docs.databricks.com/aws/en/data-governance/unity-catalog/
- Auto Loader: https://docs.databricks.com/aws/en/ingestion/cloud-object-storage/auto-loader/
- Databricks Asset Bundles: https://docs.databricks.com/aws/en/dev-tools/bundles/
- Databricks Terraform provider: https://registry.terraform.io/providers/databricks/databricks/latest/docs
- Databricks CLI / SDKs: https://docs.databricks.com/aws/en/dev-tools/
- Delta Lake: https://delta.io/ and https://docs.delta.io/latest/
- Delta Lake S3 multi-cluster writes (docs.delta.io, "Storage configuration" section): https://docs.delta.io/latest/delta-storage.html
- Databricks Labs UCX: https://github.com/databrickslabs/ucx
- Book: *Spark: The Definitive Guide* (Chambers, Zaharia), O'Reilly.
- Book: *Delta Lake: The Definitive Guide* (Lee, Wentling, Das, et al.), O'Reilly.
- Paper: Armbrust et al., "Delta Lake: High-Performance ACID Table Storage over Cloud Object Stores", PVLDB 2020.
- Paper: Armbrust et al., "Lakehouse: A New Generation of Open Platforms that Unify Data Warehousing and Advanced Analytics", CIDR 2021.
