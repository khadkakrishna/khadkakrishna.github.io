# Module 14 — Security and Compliance

## What you'll be able to do

- Design a Databricks network perimeter: VPC/VNet injection, secure cluster connectivity (no public IPs), Private Link front-end and back-end, IP access lists, serverless network controls.
- Explain and configure encryption in transit (TLS, Spark RPC/shuffle encryption) and at rest (cloud storage encryption, managed disks, workspace storage, customer-managed keys).
- Set up SSO (SAML / OIDC), SCIM provisioning, service principals with OAuth M2M and workload identity federation, and personal access token governance.
- Implement Unity Catalog authorization: the privilege model and inheritance, ownership, grants, row filters, column masks, ABAC with tags and policies, dynamic views.
- Answer audit and compliance questions with `system.access.audit`, lineage, and Delta Sharing/clean-room logs.
- Implement masking, tokenization, pseudonymization, and anonymization in Spark and Unity Catalog.
- Map HIPAA, SOC 2, GDPR (and PCI-DSS, FedRAMP) requirements to Databricks controls, including right-to-erasure on Delta.
- Reason about BYOK/CMK: what is encrypted by which key, key rotation, revocation behaviour.

**Prerequisites:** Modules 06 (Delta), 08 (Databricks platform, Unity Catalog), 10 (PII handling), 11 (row/column security), 13 (audit logs).

> Accuracy note: Databricks security features evolve quickly and differ by cloud (AWS / Azure / GCP) and by plan/tier. Features labelled "verify" should be checked against current docs before you rely on them in a design review or exam.

---

## Table of contents

1. [Network Security](#1-network-security)
2. [Encryption](#2-encryption)
3. [Authentication](#3-authentication)
4. [Authorization](#4-authorization)
5. [Unity Catalog Audit and Compliance](#5-unity-catalog-audit-and-compliance)
6. [Data Masking and Anonymization](#6-data-masking-and-anonymization)
7. [Compliance Frameworks](#7-compliance-frameworks)
8. [BYOK and Customer-Managed Keys](#8-bring-your-own-key-byok-and-customer-managed-keys)
9. [Deep-dive Q&A](#deep-dive-qa)
10. [Worked examples](#worked-examples)
11. [Cheat sheet](#cheat-sheet)
12. [Quiz](#quiz)
13. [Scenario-based problems](#scenario-based-problems)
14. [References](#references)

---

## Core concepts

### 1. Network Security

#### Control plane and compute plane

```
                        Databricks control plane (Databricks-owned account)
        +----------------------------------------------------------------------+
        |  Web app / REST APIs  | Jobs scheduler | Cluster manager | Notebooks    |
        |  Unity Catalog metastore service | Workspace metadata (encrypted)     |
        +----------------------------------------------------------------------+
                 ^ HTTPS (front-end)                    ^ Secure cluster connectivity
                 |  users, API, JDBC/ODBC               |  (SCC / "no public IP"):
                 |                                       |  compute plane INITIATES outbound
        +--------+-----------------------------------------+---------------------+
        |   Classic compute plane (YOUR cloud account, YOUR VPC/VNet)             |
        |   driver + workers (VMs), subnets, SGs/NSGs, NAT / firewall, S3/ADLS    |
        +-------------------------------------------------------------------------+
        |   Serverless compute plane (Databricks-owned account, per-region)       |
        |   reaches your data via NCC (network connectivity configuration)        |
        +-------------------------------------------------------------------------+
```

Three network paths to secure:

| Path | Traffic | Controls |
|---|---|---|
| **Front-end** (user to control plane) | Browser, REST, JDBC/ODBC, CLI | IP access lists, front-end Private Link, SSO, conditional access |
| **Back-end** (classic compute plane to control plane) | Cluster registration/heartbeat/REST (workspace) and relay (SCC) | Secure cluster connectivity (outbound-only), back-end Private Link |
| **Data / egress** (compute to storage, other systems) | S3/ADLS/GCS, Kafka, JDBC sources, PyPI/Maven | Gateway/Interface VPC endpoints (AWS), service endpoints / private endpoints (Azure), firewall/NAT allow-lists, serverless egress controls |

#### VPC / VNet injection

By default Databricks creates and manages the network for classic compute in your account (AWS: Databricks-managed VPC; Azure: managed VNet in a locked managed resource group). **Customer-managed VPC (AWS) / VNet injection (Azure)** deploys the data plane into a network you own and control:

- Required to: set custom CIDR sizing, peer or connect to on-prem (Direct Connect / ExpressRoute / VPN), apply your own security groups/NSGs and route tables, force egress through a firewall/NAT, use private endpoints, and attach your own DNS.
- **AWS**: workspace credential (cross-account IAM role), storage configuration (root S3 bucket), network configuration (VPC id, at least 2 subnets in different AZs, security groups). Subnets must be private for SCC; NAT gateway or firewall for egress; VPC endpoints for S3 (gateway), STS and Kinesis (interface) recommended; the Databricks workspace relay/REST endpoints through back-end PrivateLink if you want no internet egress.
- **Azure**: two delegated subnets (`public`/host and `private`/container) delegated to `Microsoft.Databricks/workspaces`; NSG rules are managed by Databricks through the **network intent policy** on the delegated subnets (you can add rules but cannot remove required ones); size subnets (each node consumes IPs in both subnets; a /26 gives ~59 usable IPs after Azure reserves 5).
- **GCP**: customer-managed VPC with a subnet sized for nodes and pods (GKE-based data plane on GCP; secondary ranges for pods/services).

Sizing rule of thumb (AWS): each cluster node needs one IP; plan for peak autoscaling x number of concurrent clusters + pools + headroom; undersized subnets surface as `CLOUD_PROVIDER_LAUNCH_FAILURE` / `INSUFFICIENT_INSTANCE_CAPACITY` / `SUBNET_EXHAUSTED_FAILURE` in cluster events.

#### Secure cluster connectivity (SCC / no public IP)

- Compute nodes get **no public IPs and no open inbound ports**. Cluster nodes open an outbound HTTPS (443) tunnel to the control plane SCC relay; the control plane uses this tunnel to send commands. No inbound from the internet is ever needed.
- On Azure and GCP, SCC is the default-recommended mode; on AWS, SCC is enabled via the network configuration with private subnets and the relay endpoint.
- With SCC and **no NAT**, you must give nodes a route to the relay (via back-end PrivateLink) and to storage (via endpoints) or via NAT/firewall.

#### Private Link

| Type | What it privatizes | Notes |
|---|---|---|
| **Front-end (user) PrivateLink** | Browser/API/JDBC access to the workspace via a VPC/VNet interface endpoint | Typically paired with IP access lists disabled or limited to the private network; requires private DNS (`*.cloud.databricks.com` resolving to the private endpoint) and a **transit VPC** for users/VPN. |
| **Back-end PrivateLink** | Compute plane to control plane (REST + SCC relay) | AWS: two VPC interface endpoints (workspace REST API and SCC relay) registered with Databricks as VPC endpoint objects; Azure: private endpoint with sub-resource `databricks_ui_api` (also used for front-end) and `browser_authentication` (for SSO callbacks). |
| **Storage private connectivity** | Compute to S3/ADLS | S3 gateway endpoint + endpoint policy / bucket policy `aws:SourceVpce`; ADLS private endpoints or service endpoints + storage firewall. |
| **Serverless private connectivity (NCC)** | Serverless compute to your resources | **Network Connectivity Configuration** (account-level) creates stable egress IPs/subnets for firewall allow-listing, and private endpoint rules (managed private endpoints to your storage, Key Vault, DB). Azure: you approve the pending private endpoint connection on your resource. |

PrivateLink caveats: DNS is the most common failure (browser resolves public name), each Databricks region has region-specific service endpoint names, and a workspace with **public network access disabled** cannot be reached from the internet at all (including from CI runners and the account console APIs that call workspace endpoints). Plan automation runners inside the network.

#### IP access lists

Allow/block lists on **front-end** access only (UI, REST API, JDBC/ODBC, CLI). They apply at the workspace level (and a separate account-console IP access list on the account). They do not affect compute-to-storage traffic or SCC.

```bash
# Enable the feature (workspace conf), then add lists
databricks workspace-conf set-status --json '{"enableIpAccessLists": "true"}'

databricks ip-access-lists create --json '{
  "label": "corp-vpn",
  "list_type": "ALLOW",
  "ip_addresses": ["203.0.113.0/24", "198.51.100.17"]
}'
databricks ip-access-lists create --json '{
  "label": "blocked-bad-actor",
  "list_type": "BLOCK",
  "ip_addresses": ["192.0.2.0/28"]
}'
```

Semantics: if any ALLOW list exists and is enabled, only IPs in the union of ALLOW lists (minus anything in BLOCK) may connect. BLOCK is evaluated first. Changes take a few minutes to propagate. A lockout is possible (you add an ALLOW list without your own IP); recover via the account owner/cloud console or support. Max entries per workspace is documented (hundreds to ~1000 IPs/CIDRs; verify).

#### Data exfiltration controls

- **Egress firewall**: classic compute uses NAT + firewall (AWS Network Firewall, Azure Firewall, third-party) with FQDN allow-lists for required Databricks endpoints (control plane, SCC relay, artifact buckets, metastore, log delivery, S3/ADLS regional endpoints) plus package repos (or a private mirror).
- **Unity Catalog and credentials**: external data is only accessible via governed external locations and storage credentials, not arbitrary credentials in notebooks (use dedicated/standard access modes; avoid instance profiles with `s3:*` on `*`).
- **Serverless egress controls (network policies)**: restrict serverless compute egress to allow-listed FQDNs/UC locations; denials are logged (see `system.access.outbound_network`; verify availability).
- **Workspace settings**: disable DBFS root writes by users (use Unity Catalog volumes), disable `Download results` / export notebooks if needed, restrict public repos, disable `Web terminal` and `%sh` in locked-down environments via compute policies and admin settings.
- **Storage side**: bucket policies requiring `aws:SourceVpce`/`aws:PrincipalArn`, ADLS firewall rules, VPC Service Controls (GCP).

#### Cluster-level network hardening in code (Terraform)

```hcl
resource "databricks_mws_networks" "this" {
  account_id         = var.databricks_account_id
  network_name       = "prod-network"
  security_group_ids = [aws_security_group.dbx.id]
  subnet_ids         = aws_subnet.private[*].id
  vpc_id             = aws_vpc.this.id

  vpc_endpoints {
    dataplane_relay = [databricks_mws_vpc_endpoint.relay.vpc_endpoint_id]
    rest_api        = [databricks_mws_vpc_endpoint.workspace.vpc_endpoint_id]
  }
}

resource "databricks_mws_private_access_settings" "pas" {
  private_access_settings_name = "prod-pas"
  region                       = var.region
  public_access_enabled        = false          # no public front-end access
  private_access_level         = "ACCOUNT"      # or ENDPOINT to allowlist specific endpoint ids
}
```

(Argument names follow the Terraform provider at time of writing; check provider docs for your version.)

#### Pitfalls

- IP access lists do not protect storage paths: a leaked cloud credential bypasses Databricks entirely.
- Back-end PrivateLink with an incomplete DNS/route design gives clusters stuck in "Pending" and `INIT_SCRIPT` / `BOOTSTRAP_TIMEOUT` errors.
- Using a single over-privileged instance profile for all clusters negates UC governance; assign per-cluster-group roles or move entirely to UC credentials.
- Terraform/CI runners outside the network cannot manage a workspace with public access disabled.

---

### 2. Encryption

#### In transit

| Hop | Mechanism |
|---|---|
| Browser/API/JDBC to control plane | TLS 1.2+ (HTTPS) |
| Compute plane to control plane | TLS (SCC tunnel is HTTPS); PrivateLink adds a private path but not a different cryptographic layer |
| Compute to cloud storage | HTTPS (S3A/ABFS/GCS default TLS) |
| Driver to executor RPC, shuffle, block transfer, broadcast | **Not encrypted by default in open-source Spark**; enabled via `spark.network.crypto.enabled` / `spark.authenticate` (see below). On Databricks, inter-node encryption is an option for classic compute (init-script/`spark.databricks.*` approach documented as "Enable encryption of traffic between worker nodes" using a cluster-scoped init script; has a performance cost, commonly cited ~ up to 10-20%+ on shuffle-heavy workloads; verify). |
| Spark Connect / Databricks Connect | gRPC over TLS (HTTPS) with token/OAuth |
| JDBC/ODBC to SQL warehouses | TLS (HTTPS); `ssl=1`, `AuthMech` per auth type |

#### Spark's built-in security settings (open-source)

```properties
# Authentication of Spark RPC (shared secret). On YARN generated automatically; on K8s/standalone you must configure.
spark.authenticate                         true
spark.authenticate.secret                  <shared-secret>     # standalone/Mesos; K8s uses a generated secret mounted into pods

# AES-based RPC encryption (Spark 2.2+). Requires spark.authenticate=true
spark.network.crypto.enabled               true
spark.network.crypto.keyLength             128                  # 128 | 192 | 256
spark.network.crypto.cipher                AES/CTR/NoPadding    # or AES/GCM/NoPadding (3.2+)

# Encrypt temporary data written to local disk (shuffle spill, cached blocks)
spark.io.encryption.enabled                true
spark.io.encryption.keySizeBits            128                  # 128 | 192 | 256
spark.io.encryption.keygen.algorithm       HmacSHA1

# SSL for Web UI / History Server / standalone RPC
spark.ssl.enabled                          true
spark.ssl.keyStore                         /path/keystore.jks
spark.ssl.keyStorePassword                 ****
spark.ssl.protocol                         TLSv1.2
```

Defaults: all of `spark.authenticate`, `spark.network.crypto.enabled`, `spark.io.encryption.enabled`, `spark.ssl.enabled` are **false** by default. The legacy `spark.authenticate.enableSaslEncryption` is SASL-based and superseded by AES crypto. `spark.network.crypto.cipher=AES/GCM/NoPadding` is more secure (authenticated) than CTR. Shuffle service encryption requires the external shuffle service to share the secret. Local-disk encryption does not cover the event log or driver logs.

#### At rest

| Layer | Default encryption | Customer-managed key option |
|---|---|---|
| Your data in S3/ADLS/GCS (Delta tables, Unity Catalog managed storage) | Cloud-provider SSE (S3 SSE-S3 or SSE-KMS, ADLS Microsoft-managed keys, GCS Google-managed) | SSE-KMS with your KMS key on the bucket; Azure Storage CMK in Key Vault; GCS CMEK. Applies via bucket configuration, independent of Databricks |
| Managed disks / EBS attached to cluster nodes (shuffle, cache, local disk) | Provider default (EBS: AWS-managed key if enabled; Azure managed disks: SSE with platform key) | **Managed disk CMK**: AWS: customer-managed key for EBS volumes (Databricks "managed services/storage" keys); Azure: disk encryption set; GCP: CMEK for disks |
| Workspace root storage (DBFS root, workspace system data, job results, notebook results) | Provider default | CMK for **workspace storage** (DBFS root, EBS volumes, job results) |
| Control plane managed services (notebook source, secrets, queries, comments, Databricks SQL query/dashboard metadata, Git credentials) | Databricks-managed encryption in the control plane | CMK for **managed services** (see Section 8) |
| Local ephemeral spill on disk | Disk-level encryption of the instance volume (provider) | `spark.io.encryption.enabled` for Spark-level |
| Backups, event logs, cluster log delivery destination | Destination bucket's encryption | Use bucket CMK; ensure delivery role has `kms:GenerateDataKey`/`Encrypt` |

Key principle: **Databricks Delta data never lives in Databricks' account** (for classic compute plus your storage); encrypt it with your cloud KMS/keys at the bucket/container level. Databricks CMK features concern workspace artifacts and disks, not your lake data (although you often use the same key policy approach).

#### Parquet modular encryption and column-level encryption

For field-level protection that survives copies of files and works regardless of storage-layer keys:

- **Parquet Modular Encryption** (Spark 3.2+, via `parquet.encryption.*` Hadoop config with a `KmsClient` implementation): encrypts file footers and columns with different keys. Delta Lake does not natively support Parquet encryption in all code paths (statistics in the Delta log would leak min/max and are not encrypted; deletion vectors, OPTIMIZE and data skipping interplay), so treat it as non-standard for Delta; prefer application-level column encryption with `aes_encrypt`/`aes_decrypt` (Spark 3.3+ SQL functions) or tokenization.

```sql
-- Spark SQL AES-GCM (Spark 3.3+). Key must be 16/24/32 bytes (binary)
SELECT hex(aes_encrypt('123-45-6789', unbase64(secret('pii_scope','aes_key')), 'GCM')) AS ssn_enc;
SELECT cast(aes_decrypt(unhex(ssn_enc), unbase64(secret('pii_scope','aes_key')), 'GCM') AS STRING) FROM t;
```

(`secret()` is the Databricks SQL function reading secret scopes; open-source Spark would use a different key supply.) `aes_encrypt(expr, key [, mode [, padding [, iv [, aad]]]])`: default mode is `GCM` with a random IV prepended to the output (non-deterministic: the same plaintext gives different ciphertexts, so you cannot join on ciphertext; use `ECB`/deterministic HMAC tokens for joins at the cost of leaking equality).

#### Credentials and secrets hygiene

- Never embed keys in notebooks or cluster Spark config in plaintext; use secret scopes (`{{secrets/scope/key}}` in Spark conf, `dbutils.secrets.get`) backed by Databricks or Azure Key Vault / AWS Secrets Manager via your own integration.
- Secret values are redacted in notebook output (`[REDACTED]`) but this is trivially bypassed (printing characters in a loop); secrets are not a security boundary against a user with execute permission on the cluster running code that reads them.
- UC **service credentials** and **storage credentials** avoid long-lived keys entirely (IAM role assumption / managed identity / service account).

#### Pitfalls

- Believing TLS covers all Spark traffic: executors talking on RPC/shuffle ports are in plaintext unless you opt in.
- `spark.io.encryption.enabled` adds CPU cost on spill-heavy jobs; benchmark.
- A KMS key deletion/disablement makes workspace storage or buckets unreadable: protect with key policies, deletion windows (AWS: 7-30 days), and alarms.
- CMK on the bucket does not stop Databricks (or a principal with `kms:Decrypt`) from reading data: the key policy is the control; review which roles have decrypt.

---

### 3. Authentication

#### Identity model

```
Account (identity source of truth)
  ├── Users           (human; email = unique id; from IdP via SCIM or JIT)
  ├── Groups          (nested supported at account level)
  ├── Service principals (non-human; application id; OAuth secrets or federation)
  └── Workspaces <-- identity federation assigns account principals to workspaces
```

**Identity federation (account-level identity)** is the default for new workspaces: users, groups and service principals are managed in the **account console**, then assigned to workspaces. Legacy workspace-local groups/users exist but are discouraged; Unity Catalog requires account-level principals. Group names in grants refer to account groups.

#### Single sign-on

| Protocol | Notes |
|---|---|
| **SAML 2.0** | Account-level SSO (recommended): one IdP configuration for the account console and all workspaces. IdP-initiated and SP-initiated flows. Attributes: `email`, plus optional `givenName`/`familyName`. |
| **OIDC** | Account-level SSO via OpenID Connect (client id, secret, issuer/discovery URL). Supported IdPs: Entra ID, Okta, Ping, Google, and others. |
| **Azure** | Azure Databricks uses Microsoft Entra ID natively (no separate SSO configuration; conditional access, MFA enforced at Entra). |
| **Unified login** | A single SSO for all workspaces; allows enforcing SSO for everyone except specified "emergency access" users (break-glass users with password + MFA). |

Always configure an **emergency access** account (non-SSO) before enforcing SSO to avoid lock-out when the IdP is misconfigured. MFA is enforced at the IdP; Databricks does not provide its own MFA.

#### SCIM provisioning

SCIM 2.0 syncs users/groups/service principals from the IdP to the account:

```
IdP (Entra/Okta) --SCIM v2 (account-level token or OAuth)--> https://accounts.cloud.databricks.com/api/2.0/accounts/<id>/scim/v2
```

- Use **account-level SCIM** (not workspace-level) so identities exist for Unity Catalog.
- Deprovisioning: setting a user inactive in the IdP deactivates the Databricks user (they cannot log in), but personal access tokens, running jobs `run_as` that user, and owned objects persist: **automate offboarding** to reassign owned objects (tables, jobs, dashboards), revoke PATs, and transfer ownership. Jobs running as a deleted user fail.
- Group sync: nested group behavior depends on IdP and Databricks support; verify. Entra ID provisioning interval is typically ~40 minutes for incremental cycles; plan for lag in access revocation (and use IdP-side revocation of sessions if urgent).
- Automatic Identity Management (Azure/Entra, newer): syncs Entra users/groups/service principals into Databricks without SCIM app setup (verify availability).

#### Programmatic authentication

| Method | Use | Security properties |
|---|---|---|
| **Personal access token (PAT)** | Legacy scripts, JDBC | Long-lived bearer secret tied to a user; configurable max lifetime; admins can list/revoke (`tokens/list`), disable PATs via workspace setting or restrict by permission (`CAN_USE` on tokens) |
| **OAuth U2M** (user to machine) | CLI, SDK, Databricks Connect as a human | Browser flow, PKCE, short-lived (1 hour) access token with refresh |
| **OAuth M2M** (client credentials) | CI/CD, jobs, services | Service principal with client id + secret (secrets up to 2 years; rotate), 1-hour tokens |
| **Workload identity federation / OIDC token exchange** | GitHub Actions, Azure DevOps, GitLab, Kubernetes service accounts | No stored secret: IdP-issued JWT exchanged for a Databricks token under a **federation policy** bound to a service principal (issuer, audience, subject claims). Verify availability on your cloud. |
| **Azure managed identity / Entra service principal** | Azure | Entra tokens for the Azure Databricks resource (`2ff814a6-3304-4ab8-85cb-cd0e6f879c1d` is the well-known Azure Databricks resource application ID); no Databricks-managed secret |
| **AWS/GCP cloud identity** | GCP: Google ID tokens; AWS: via OAuth M2M | |

```bash
# OAuth M2M with the CLI / SDK via environment
export DATABRICKS_HOST=https://dbc-xxxx.cloud.databricks.com
export DATABRICKS_CLIENT_ID=<sp-application-id>
export DATABRICKS_CLIENT_SECRET=<oauth-secret>        # inject from CI secret store
databricks clusters list
```

```python
from databricks.sdk import WorkspaceClient
w = WorkspaceClient()   # unified auth: env vars, ~/.databrickscfg profile, Azure CLI, OIDC in CI, ...
print(w.current_user.me().user_name)
```

#### Service principals in jobs

- Set the job's `run_as` to a service principal (not a person) so schedules survive offboarding and permissions are least-privilege. The deployer needs `CAN_USE` / `Service Principal User` role on the SP.
- Grant the SP only the UC privileges the job needs (`USE CATALOG`, `USE SCHEMA`, `SELECT`, `MODIFY`, `READ VOLUME`...).
- Separate SPs per environment (dev/staging/prod) and per domain; avoid one global "etl-sp".

#### Access modes and user isolation

Compute **access mode** determines isolation (see Module 08/15): *standard* (formerly shared; user isolation, UC enforcement, row filters and masks supported; some restrictions on languages/APIs), *dedicated* (formerly single user / assigned to a user or group; full API; fine-grained access control for row/column policies is brokered via serverless background compute on newer runtimes; verify), and legacy *no isolation shared* (not UC compatible, avoid). Governance (UC row filters, column masks, ABAC) is enforced only on isolation-capable compute.

#### Token governance checklist

1. Disable PAT creation for non-admins or cap lifetime (`maxLifetimeDays` in token management settings).
2. Report: `GET /api/2.0/token-management/tokens` (workspace) to list tokens and owners.
3. Move automation to OAuth M2M / federation.
4. Alert on `tokens`/`accounts` audit events (`createToken`, `generateDbToken`).
5. Rotate OAuth secrets; prefer federation to avoid secrets.

#### Pitfalls

- SCIM at workspace level only: users exist in the workspace but not in the account, so UC grants by group fail or behave unexpectedly.
- PAT of an offboarded user continues to work until revoked if the user remains active in the workspace.
- A SP's OAuth secret leaks via CI logs: mask and use federation.
- Federated tokens: claim mismatch (`sub` pattern for branch/environment) is the usual cause of exchange failures.

---

### 4. Authorization

#### Layers

```
 Account-level:   account admin, metastore admin, workspace assignment (entitlements)
 Workspace-level: workspace ACLs on objects (notebooks, jobs, clusters, warehouses, secrets, tokens)
 Data-level:      Unity Catalog privileges (metastore > catalog > schema > table/view/volume/function/model)
 Row/column-level: row filters, column masks, dynamic views, ABAC policies (tag-driven)
 Storage-level:   external locations + storage credentials; cloud IAM underneath
```

#### Unity Catalog securable hierarchy and inheritance

```
metastore
 ├── storage credential, external location, connection, share, recipient, provider, clean room
 └── catalog
      └── schema
           ├── table / view / materialized view / streaming table
           ├── volume
           ├── function
           └── registered model
```

Privileges **inherit downward**: `GRANT SELECT ON CATALOG c` gives SELECT on all current and future tables in all schemas of `c`. Browsing/using requires `USE CATALOG` and `USE SCHEMA` along the path; having `SELECT` on a table without `USE SCHEMA` on the parent fails (a very common gotcha).

| Privilege | Applies to | Meaning |
|---|---|---|
| `USE CATALOG`, `USE SCHEMA` | catalog, schema | Traversal; no data access by itself |
| `SELECT` | table, view, (inherit) | Read |
| `MODIFY` | table | INSERT/UPDATE/DELETE/MERGE |
| `CREATE TABLE`, `CREATE SCHEMA`, `CREATE VOLUME`, `CREATE FUNCTION`, `CREATE MODEL`, `CREATE MATERIALIZED VIEW` | schema/catalog | Object creation |
| `READ VOLUME`, `WRITE VOLUME` | volume | File access in volumes |
| `EXECUTE` | function, model | Invoke |
| `MANAGE` | any securable | Manage grants / ownership-like capabilities without being the owner (newer privilege) |
| `BROWSE` | catalog (and inherited) | See metadata in Catalog Explorer/lineage without data access |
| `APPLY TAG` | object | Set tags |
| `CREATE EXTERNAL LOCATION`, `CREATE STORAGE CREDENTIAL`, `CREATE CONNECTION`, `CREATE CATALOG` | metastore | Admin-ish |
| `READ FILES`, `WRITE FILES`, `CREATE EXTERNAL TABLE`, `CREATE EXTERNAL VOLUME` | external location | Path-level access |
| `ALL PRIVILEGES` | any | Expands to all applicable privileges (not ownership; not `MANAGE` in some versions: verify) |

Ownership: each securable has one owner (user, group, or SP) with all privileges and the right to grant. Prefer **group ownership** (`ALTER TABLE t OWNER TO \`data-platform-admins\``). Owners of a table do not automatically own the parent schema. Metastore admin is a powerful role (can grant on anything); minimize and assign to a group.

```sql
-- Least-privilege pattern: analysts read a curated schema only
GRANT USE CATALOG ON CATALOG prod TO `analysts`;
GRANT USE SCHEMA, SELECT ON SCHEMA prod.sales_gold TO `analysts`;

-- Pipeline SP writes silver
GRANT USE CATALOG ON CATALOG prod TO `sp-orders-etl`;
GRANT USE SCHEMA, CREATE TABLE, SELECT, MODIFY ON SCHEMA prod.sales_silver TO `sp-orders-etl`;

-- Inspect
SHOW GRANTS ON SCHEMA prod.sales_gold;
SHOW GRANTS `analysts` ON CATALOG prod;
```

**Workspace-catalog binding** limits which workspaces can see a catalog (isolating prod from dev), and storage **external location workspace binding** limits path access per workspace.

#### Views, row filters, and column masks

1. **Dynamic views** (the older approach): a view whose definition uses `is_account_group_member('group')` / `current_user()` to filter rows or mask columns; grant `SELECT` on the view only, not the base table. View owner must have access to underlying data. Cross-cutting policy duplicated per view; hard to audit.
2. **Row filters** (Unity Catalog, attached to the table itself): a SQL UDF returning BOOLEAN applied automatically on every read.
3. **Column masks**: a SQL UDF returning the column's type, applied per column.

```sql
-- Row filter: regional managers only see their region; admins see all
CREATE OR REPLACE FUNCTION prod.security.region_filter(region STRING)
RETURNS BOOLEAN
RETURN is_account_group_member('global-admins')
    OR (region = 'EMEA' AND is_account_group_member('emea-analysts'))
    OR (region = 'AMER' AND is_account_group_member('amer-analysts'));

ALTER TABLE prod.sales.orders SET ROW FILTER prod.security.region_filter ON (region);

-- Column mask: SSN visible to HR only
CREATE OR REPLACE FUNCTION prod.security.mask_ssn(ssn STRING)
RETURNS STRING
RETURN CASE WHEN is_account_group_member('hr') THEN ssn
            ELSE concat('***-**-', right(ssn, 4)) END;

ALTER TABLE prod.hr.employees ALTER COLUMN ssn SET MASK prod.security.mask_ssn;

-- Remove
ALTER TABLE prod.sales.orders DROP ROW FILTER;
ALTER TABLE prod.hr.employees ALTER COLUMN ssn DROP MASK;
```

Properties and limits: filter/mask functions are evaluated per query with the **querying user's** identity (`current_user()`, `is_account_group_member()`; `is_member()` refers to workspace groups and is discouraged for UC). Mask can take extra columns (`USING COLUMNS`) for context-based masking. A table with row filters or masks cannot be used as a source for some features (for example some streaming/CDF/clone/sharing paths historically; many restrictions have been relaxed - verify per feature), and **on dedicated compute** these policies are enforced via a serverless fine-grained access control path (cost; verify); on standard access mode they are enforced natively. Performance: filters with subqueries/joins (e.g. entitlements lookup table) can block pushdown and data skipping; keep predicate simple, use `is_account_group_member` over lookups when possible.

#### Attribute-based access control (ABAC)

Unity Catalog **governed tags** and **ABAC policies** allow defining a rule once and applying it to all objects carrying matching tags, instead of attaching a mask/filter per table:

```
1. Define governed tag:      pii = {email, ssn, phone}   (controlled tag keys/values; permission to assign tags is itself governed)
2. Tag columns/tables:       ALTER TABLE t ALTER COLUMN ssn SET TAGS ('pii' = 'ssn')
3. Create policy at catalog/schema scope:
     "For columns tagged pii=ssn, apply mask function mask_ssn to principals NOT IN (hr)"
4. Engine evaluates policy at query time for every matching column in scope.
```

ABAC in Databricks (policies on tags) is in Public Preview / rolling GA as of the dates I know; syntax is `CREATE POLICY ... ON CATALOG|SCHEMA|TABLE ... COLUMN MASK|ROW FILTER ... TO principals EXCEPT principals FOR TABLES WHEN hasTag(...) MATCH COLUMNS hasTagValue(...) AS alias USING COLUMNS (alias)`; treat the exact grammar as **verify against current docs**. The conceptual exam point: tags drive policy, so classification (auto-classification / data classification and manual tagging) becomes the control point, and tag-assign privileges (`APPLY TAG`, governed-tag `ASSIGN`) must be tightly held, or a user could remove a tag to unmask data.

Other "attribute-based" mechanisms available regardless: group membership attributes, `current_user()`, session variables; and **tags as metadata** (non-enforcing) for discovery.

#### Workspace-object ACLs

Clusters (`CAN_ATTACH_TO`, `CAN_RESTART`, `CAN_MANAGE`), jobs (`CAN_VIEW`, `CAN_MANAGE_RUN`, `IS_OWNER`, `CAN_MANAGE`), SQL warehouses (`CAN_USE`, `CAN_MONITOR`, `CAN_MANAGE`), secret scopes (`READ`, `WRITE`, `MANAGE`), notebooks/folders (`CAN_READ`, `CAN_RUN`, `CAN_EDIT`, `CAN_MANAGE`), cluster policies (`CAN_USE`), tokens, pools. Apply via groups and via Terraform `databricks_permissions`.

**Cluster policies** are authorization for compute: enforce access mode, spark_version allow-list, node types, auto-termination, tags, init scripts, and `spark_conf` defaults.

```json
{
  "data_security_mode": { "type": "allowlist", "values": ["USER_ISOLATION", "SINGLE_USER"] },
  "autotermination_minutes": { "type": "range", "maxValue": 60, "defaultValue": 30 },
  "custom_tags.cost_center": { "type": "regex", "pattern": "^CC-[0-9]{4}$" },
  "init_scripts.*.volumes.destination": { "type": "unlimited", "hidden": true }
}
```

#### Storage-level authorization

External locations bind a cloud path to a storage credential; grant `READ FILES`/`WRITE FILES` narrowly. Managed tables live under the metastore/catalog/schema managed storage location; **never** allow users direct cloud IAM access to managed storage paths (bypasses UC governance, and managed-table file layout may change). Prevent overlap of external locations with managed storage.

#### Pitfalls

- Granting `SELECT` on a table to `account users` is global within the metastore.
- View owner loses access to base tables: the view breaks for everybody (a classic dynamic view outage).
- Group nesting and deletion: removing a group silently removes access; deny-by-default has no DENY in UC (privileges are additive only; there is no explicit DENY except legacy table ACLs).
- Mask/filter functions that reference other tables need `SELECT` for the function owner/invoker semantics; test with a low-privilege user (`EXECUTE AS` is not available; use a test account or `SET ... ` session assertions).
- Mixing legacy `hive_metastore` ACLs with UC: two permission systems; migrate and lock down `hive_metastore` grants.

---

### 5. Unity Catalog Audit and Compliance

Module 13 covered the mechanics of `system.access.audit`. Here the focus is on using audit, lineage, and governance features to meet compliance requirements.

#### Evidence sources

| Question an auditor asks | Source |
|---|---|
| Who accessed table X, when, from where? | `system.access.audit` (`getTable`, `generateTemporaryTableCredential`), `system.query.history` |
| Who changed permissions? | `system.access.audit` `updatePermissions`, `changeClusterAcl`, `changeJobAcl` |
| Where did column Y flow? | `system.access.column_lineage` |
| Who logged in, from which IP, failed attempts? | `system.access.audit` `service_name='accounts'`, `action_name IN ('login','tokenLogin','aadTokenLogin')` |
| Which tokens exist, who created them? | token management API, audit `createToken` |
| What is the data classification? | UC tags, system `information_schema.column_tags`, `table_tags` |
| Which external parties received data? | `deltaSharing*` audit events, `system.access.clean_room_events`; shares/recipients in `information_schema` |
| Were changes to code/pipelines reviewed? | Git + deployment (DAB) logs outside Databricks |

#### Information schema and tags

Every UC catalog has `information_schema`; privileges and tags are queryable:

```sql
-- Who has access to PII-tagged columns? (join grants to tag metadata)
SELECT ct.catalog_name, ct.schema_name, ct.table_name, ct.column_name, ct.tag_value,
       tp.grantee, tp.privilege_type
FROM prod.information_schema.column_tags ct
JOIN prod.information_schema.table_privileges tp
  ON ct.catalog_name = tp.table_catalog
 AND ct.schema_name  = tp.table_schema
 AND ct.table_name   = tp.table_name
WHERE ct.tag_name = 'pii' AND tp.privilege_type = 'SELECT';
```

(Inherited privileges from schema/catalog grants appear in `schema_privileges`/`catalog_privileges`; a correct report unions all three.)

#### Diagnosing "why was access denied/allowed"

Effective access = UC privileges (inherited) AND workspace binding AND compute access mode support AND (row filter / mask semantics). Use:

```sql
SHOW GRANTS ON TABLE prod.sales.orders;           -- direct grants
SHOW GRANTS ON SCHEMA prod.sales;                  -- inherited
SELECT current_user(), is_account_group_member('analysts');
DESCRIBE EXTENDED prod.sales.orders;               -- row filter / mask metadata, owner
```

#### Continuous compliance monitoring

Implement detective controls as scheduled SQL alerts over audit data:

```sql
-- 1) Grants to broad principals
SELECT event_time, user_identity.email, request_params
FROM system.access.audit
WHERE action_name = 'updatePermissions'
  AND request_params['changes'] LIKE '%account users%'
  AND event_date >= current_date() - INTERVAL 1 DAY;

-- 2) PAT creation spike
SELECT user_identity.email, count(*) n FROM system.access.audit
WHERE action_name IN ('generateDbToken','createToken')
  AND event_date >= current_date() - INTERVAL 1 DAY GROUP BY 1 HAVING n > 3;

-- 3) Access to a regulated table by principals outside the allowed group
-- (join audit to an allow-list table maintained by compliance)
```

#### Retention and immutability

- System table audit retention is finite (about one year; verify). Compliance regimes often require 6 years (HIPAA documentation) or 7 (SOX); archive audit data to an append-only location: S3 Object Lock (WORM, compliance mode), Azure immutable blob storage, GCS retention policies. Use the audit log delivery to your bucket plus the system-table copy.
- Delta `VACUUM` and time travel are not audit trails; use `DESCRIBE HISTORY` for operation history (user, operation, parameters, `operationMetrics`) limited by `delta.logRetentionDuration` (default 30 days). For regulatory retention keep a copy of history in a table.

#### Compliance security profile (workspace-level hardening)

Databricks offers a **compliance security profile** (AWS and Azure; enable per workspace, cannot be turned off once on) that:
- Uses hardened images (CIS Level 1 style hardening, FIPS 140-2 validated modules where applicable), enforces automatic cluster update / security patching, encrypts inter-node traffic, and restricts instance types to those supporting required encryption (AWS Nitro-based instance types).
- Is a prerequisite for several compliance programs (HIPAA, PCI-DSS, FedRAMP, IRAP, etc.), and is bundled with "Enhanced Security and Compliance" add-on on AWS (verify per cloud and plan).
- Selecting standards (e.g. `HIPAA`, `PCI_DSS`, `FEDRAMP_MODERATE`) is done via workspace compliance standards setting.

Exact standard names, supported regions, and which compute types qualify differ; always check the compliance documentation for your region.

#### Delta Sharing and clean rooms from a compliance angle

- Delta Sharing recipients (open or Databricks-to-Databricks) are access-controlled by recipient tokens or identity; audit events record queries; revoking a recipient removes access to subsequent reads but not data already copied.
- **Clean rooms** (Delta Sharing based) allow multi-party analysis without sharing raw data; events logged in `system.access.clean_room_events`.

#### Pitfalls

- Auditing relies on UC-enabled compute; access to underlying storage with cloud credentials does not pass through Databricks. Close the gap by blocking direct IAM access to managed storage and enabling cloud storage access logs.
- Query text containing literals (PII) is stored in query history and verbose audit logs: restrict access to those datasets.
- Forgetting to put audit-archive table access under least privilege (security team only).

---

### 6. Data Masking and Anonymization

#### Terminology (GDPR-relevant)

| Technique | Reversible? | GDPR status | Example |
|---|---|---|---|
| **Masking** (static or dynamic) | Dynamic: yes for authorized viewers | Still personal data | `***-**-6789` |
| **Pseudonymization** | Yes with additional information held separately (key/lookup) | Still personal data (Art. 4(5)), but reduces risk | HMAC token of email |
| **Tokenization** | Yes via vault | Personal data | Token vault mapping |
| **Generalization / bucketing** | No | Can contribute to anonymization | Age 37 -> `30-39`; ZIP 90210 -> `902**` |
| **Aggregation / k-anonymity / differential privacy** | No (by design) | Anonymous if re-identification not reasonably likely | Counts with noise |
| **Hashing (unsalted)** | Brute-forceable for low-entropy fields | Pseudonymization at best | `sha2(phone)` is weak: small domain |
| **Encryption** | Yes with key | Personal data | `aes_encrypt` |

True anonymization is hard: GDPR Recital 26 requires that re-identification is not reasonably likely given all means. Quasi-identifiers (ZIP + birthdate + gender) can re-identify.

#### Dynamic masking in Unity Catalog

Covered in Section 4 (column masks, row filters, ABAC). Design principles:
- Mask at the **table**, not in every consumer view, so every access path (SQL, notebooks, BI, Delta Sharing where supported) gets the policy.
- Keep the mask function deterministic and simple; avoid per-row lookups.
- Provide multiple clearance levels via group checks in the function body.
- Test with representative users; add a CI test that queries as each persona (service principal with membership in a test group).

```sql
CREATE OR REPLACE FUNCTION prod.security.mask_email(email STRING)
RETURNS STRING
RETURN CASE
  WHEN is_account_group_member('pii-readers') THEN email
  WHEN is_account_group_member('analysts')
       THEN concat(left(email, 1), '***@', split_part(email, '@', 2))   -- domain visible
  ELSE '[REDACTED]' END;

ALTER TABLE prod.crm.customers ALTER COLUMN email SET MASK prod.security.mask_email;
```

#### Static masking in pipelines (silver/gold)

When the downstream zone should never contain raw PII (cross-team gold, ML features, dev copies), transform in the pipeline:

```python
from pyspark.sql import functions as F

SALT = dbutils.secrets.get("pii", "hmac_key")     # secret, never in code

def pseudonymize(df, cols):
    for c in cols:
        # Keyed hash (HMAC-like). sha2 over salted string; for real HMAC use a UDF/expr with a vetted library
        df = df.withColumn(c, F.sha2(F.concat_ws("|", F.lit(SALT), F.col(c).cast("string")), 256))
    return df

def generalize_age(c):  return F.when(c < 18, "<18").when(c < 30, "18-29").when(c < 50, "30-49").otherwise("50+")
def truncate_zip(c):    return F.concat(F.substring(c, 1, 3), F.lit("**"))

silver = (spark.table("bronze.customers")
          .transform(lambda d: pseudonymize(d, ["email", "phone", "national_id"]))
          .withColumn("age_band", generalize_age(F.col("age")))
          .withColumn("zip3", truncate_zip(F.col("zip")))
          .drop("age", "zip", "first_name", "last_name", "street_address"))
```

Notes:
- `sha2(salt || value)` is a salted hash, not a true HMAC (HMAC has a specific construction to avoid length-extension; SHA-2 prefix constructions are vulnerable for SHA-256 in some settings). For regulatory-grade pseudonymization use a vetted HMAC (e.g. Python `hmac` in a pandas UDF, or a KMS-backed deterministic encryption service). Keep the key separate from the data; rotate by re-tokenizing.
- **Consistent tokenization** preserves joinability across tables (same input -> same token). A single global salt lets someone with one known pair test guesses against the whole dataset; a per-domain salt limits blast radius but prevents cross-domain joins.
- **Format-preserving encryption (FPE)** or tokenization vaults (Protegrity, Voltage, Skyflow, etc.) are used when downstream systems need the same format; integrate through UDFs or the vendor's Spark connector.

```python
# Deterministic HMAC via pandas UDF (vetted primitive, key from secrets)
import hmac, hashlib, pandas as pd
from pyspark.sql.functions import pandas_udf

KEY = dbutils.secrets.get("pii", "hmac_key").encode()

@pandas_udf("string")
def hmac_sha256(s: pd.Series) -> pd.Series:
    return s.map(lambda v: None if v is None
                 else hmac.new(KEY, v.encode("utf-8"), hashlib.sha256).hexdigest())
```

(The key is captured in the closure and serialized to executors: acceptable inside the trust boundary of the cluster, but remember anyone who can run code on the cluster can read it.)

#### Data classification and discovery

- **Auto-classification / data classification** (Unity Catalog) scans columns and suggests or applies system tags for PII classes (email, SSN, phone, credit card...). Verify the current feature name and availability. Always review output: false negatives happen for free-text columns.
- In pipelines, scan free text with regex or NER (Presidio) before landing in silver; log counts of detections via expectations.

#### Right to erasure (GDPR Art. 17) on Delta

Deleting a row in Delta does **not** physically remove the data immediately:

1. `DELETE FROM t WHERE user_id = 'u1'` rewrites affected Parquet files (or sets a deletion vector bit on newer runtimes; the old row remains in the file until purge).
2. Old file versions remain for time travel until `VACUUM` removes them (default retention 7 days; `delta.deletedFileRetentionDuration` = `interval 7 days`).
3. With deletion vectors: run `REORG TABLE t APPLY (PURGE)` to rewrite files so soft-deleted rows are physically removed, then `VACUUM`.
4. Change Data Feed and streaming checkpoints, downstream copies, backups, and caches can retain the data; Delta Sharing recipients and exports hold copies.

```sql
DELETE FROM prod.crm.customers WHERE customer_id = 12345;
REORG TABLE prod.crm.customers APPLY (PURGE);             -- only needed when deletion vectors are enabled
VACUUM prod.crm.customers RETAIN 168 HOURS;                -- after retention elapses, files are physically deleted
```

Design to make erasure cheap: store PII in a narrow **identity table** keyed by a surrogate id, keep facts keyed by surrogate only (crypto-shredding style: delete the person row and key and facts become non-personal), partition/cluster by the erasure key where practical (liquid clustering on `customer_id` makes deletes touch few files), and batch erasure requests (a MERGE/DELETE with a list of ids) to limit rewrite cost. Crypto-shredding: encrypt per-subject data with a per-subject data key; deleting the key renders all copies (including backups) unreadable.

#### Pitfalls

- Masking by view while base-table access remains granted elsewhere.
- Hashing low-entropy fields (phone numbers, SSNs, dates of birth) without a secret key: trivially reversible by enumeration.
- Forgetting derived stores: ML feature tables, vector indexes, caches, and exported CSVs.
- Logging PII in `df.show()`, error messages, and UDF exceptions.

---

### 7. Compliance Frameworks

> Databricks provides infrastructure controls and attestations; **compliance is a shared responsibility**. Using a compliant platform does not make your pipeline compliant. This section maps the main frameworks to concrete controls. Verify current certifications for your cloud and region in the Databricks Trust Center.

#### Shared responsibility

```
Databricks:  control plane security, SOC reports, platform patching, product features, BAA/DPA terms
You:         identity lifecycle, network design, UC permissions, data classification, key management,
             pipeline logic (retention, deletion, minimization), logging retention, incident response,
             choosing compliant workspace configuration (compliance security profile), cloud account controls
```

#### SOC 2

- Databricks publishes SOC 2 Type II reports (security, availability, confidentiality; request via account team / trust portal under NDA).
- Your side (as a service organization or customer with own SOC 2 scope): access control reviews (UC grants, SCIM groups), change management (Git/DAB/CI approvals, job `run_as` SPs), logging and monitoring (audit logs archived, alerts), encryption, incident response, vendor management (subservice orgs).
- Typical evidence: periodic access review exports (`SHOW GRANTS` / information_schema), audit log samples, cluster policy definitions, IaC repos with PR approvals.

#### HIPAA

- Requires a **Business Associate Agreement (BAA)** with Databricks and with the cloud provider; run PHI workloads only in a workspace with the **compliance security profile** and HIPAA standard enabled (AWS/Azure; verify); use only HIPAA-eligible features (some preview or serverless features may be excluded; consult the HIPAA list).
- Safeguards mapping: Access control (164.312(a)) -> UC RBAC, row/column controls, SSO+MFA; Audit controls (164.312(b)) -> audit logs, 6-year retention; Integrity (164.312(c)) -> Delta ACID, checksums, versioning; Transmission security (164.312(e)) -> TLS, inter-node encryption; Encryption at rest -> CMK; Minimum necessary -> masking, views, purpose-limited schemas; De-identification: Safe Harbor (remove 18 identifiers) or Expert Determination.
- Do not put PHI in notebook names, job names, tags, query text (verbose audit), cluster names, or Spark config (these live in the control plane and logs).

#### GDPR (and UK GDPR, CCPA/CPRA analogues)

| Requirement | Databricks implementation |
|---|---|
| Lawful basis, purpose limitation, data minimization | Schema design, column-level classification, access by purpose (separate schemas/catalogs per purpose), masked views |
| Data subject access / portability | Lineage + tags to locate subject data; SQL export; `system.access.column_lineage` |
| Right to erasure | Delta `DELETE` + `REORG ... PURGE` + `VACUUM`; crypto-shredding; downstream propagation using CDF or lineage; backup policies |
| Right to rectification | MERGE-based correction with audit |
| Data residency / cross-border transfer | Workspace/metastore region choice; one metastore per region; Delta Sharing for cross-region with awareness of transfer; DPA and SCCs with Databricks |
| Records of processing, DPIA | Catalog metadata, tags, lineage as evidence |
| Security of processing (Art. 32) | Encryption, network isolation, access control, pseudonymization |
| Breach notification (72 h) | Audit log archive + SIEM detection, incident runbooks |
| Retention limits | Delta retention + scheduled DELETE jobs; table properties tagging retention; VACUUM |

Key design choice: keep **PII in a minimal set of tables** and use surrogate keys elsewhere; propagate deletion by either lineage-driven jobs or CDF consumption.

```python
# Erasure job: process a queue of erasure requests across all PII-tagged tables
reqs = spark.table("compliance.gdpr.erasure_requests").where("status = 'PENDING'")
ids  = [r.subject_id for r in reqs.collect()]

tables = spark.sql("""
  SELECT DISTINCT concat_ws('.', catalog_name, schema_name, table_name) AS t
  FROM system.information_schema.column_tags
  WHERE tag_name = 'pii_subject_key'""").collect()      # columns tagged as subject identifiers

from delta.tables import DeltaTable
for row in tables:
    dt = DeltaTable.forName(spark, row.t)
    dt.delete(F.col("subject_id").isin(ids))
    spark.sql(f"REORG TABLE {row.t} APPLY (PURGE)")
# VACUUM later, after retention, in a separate scheduled job
```

(Illustrative: `system.information_schema` availability, tag semantics and column names for the subject key must be adapted to your catalog design; ids list should be bounded or loaded via a join, not collected for millions of ids.)

#### PCI-DSS, FedRAMP, others

- PCI-DSS: use the compliance security profile with PCI standard (AWS/Azure; verify), segment cardholder data (dedicated workspace/catalog), tokenize PANs, restrict network egress, quarterly access reviews, log retention 12 months (3 months immediately available).
- FedRAMP (High/Moderate), IRAP, C5, ISO 27001/27017/27018, HITRUST, CSA STAR, SOC 1: platform attestations; regional availability is cloud-specific. Databricks on AWS GovCloud / Azure Government for US public sector.
- Data residency: Databricks account/workspace region; the control plane for a workspace sits in the workspace's region; serverless compute runs in the region's serverless plane; some AI/Assistant features may call models in other regions (admin toggles: "cross-geo processing").

#### Pitfalls

- Treating Delta time travel as a deletion-compliant store: old versions retain deleted PII until `VACUUM`.
- Cross-region Delta Sharing assumed compliant by default (data egress and residency).
- Enabling a preview feature in a regulated workspace that is outside the compliance scope.
- Not applying the compliance security profile at workspace creation planning: it requires specific instance types, and enabling later may require re-creation or cluster restarts (verify).

---

### 8. Bring Your Own Key (BYOK) and Customer-Managed Keys

#### What can be encrypted with your key

Databricks defines separate key use cases (AWS names; Azure analogues exist):

| Use case | Encrypts | Where the data resides | Key store |
|---|---|---|---|
| **Managed services** CMK | Notebook source and results (command results), Databricks SQL queries and history, secrets (secret scopes' values in control plane), personal access tokens, Git credentials, workspace config | Databricks **control plane** | AWS KMS / Azure Key Vault / GCP KMS |
| **Workspace storage** CMK | Workspace root storage bucket (DBFS root, workspace system data like job results, libraries), and EBS/managed disk volumes of compute | Your account (root bucket) + compute-plane volumes | AWS KMS / Azure Key Vault (managed disks use disk encryption set) / GCP |
| **Unity Catalog / external data** | Your tables' data in S3/ADLS/GCS | Your storage | Configure the cloud bucket CMK yourself (not a Databricks feature) |
| **Serverless / DBSQL results** | (Azure: CMK for managed services includes DBSQL query results; verify) | | |

On AWS: you create a KMS key with a policy granting Databricks' cross-account role (provided in docs) `kms:Encrypt`, `kms:Decrypt`, `kms:DescribeKey`, `kms:GenerateDataKey*` and grants for EBS; register it as a **customer-managed key configuration** (`use_cases`: `MANAGED_SERVICES`, `STORAGE`) and attach it at workspace creation (or update later with limits: adding keys to existing workspaces is supported for some use cases; **rotation** support depends on key use; verify).

```
Envelope encryption:
  Plaintext data  --(DEK: data encryption key, per object/blob)-->  ciphertext
  DEK  --(wrapped by your CMK in KMS/Key Vault)-->  stored wrapped DEK next to the ciphertext
  Databricks must call KMS Decrypt(wrapped DEK) at use time. Disable/delete CMK -> wrapped DEKs undecryptable -> data unreadable.
```

#### Rotation and revocation behaviour

- **Automatic key rotation** on KMS (AWS: annual, same key id and ARN; backing key material is rotated, old material retained to decrypt old ciphertext) is transparent. **Manual rotation** to a new key id requires re-wrapping/re-encryption steps and is handled per Databricks procedure (managed-service keys can be rotated by updating the workspace key configuration; verify the current process).
- **Revocation**: disabling the key or removing grants makes protected resources unavailable: for managed-services CMK, the workspace UI/API will fail for notebooks, secrets, etc.; for workspace storage CMK, jobs and DBFS root access fail; running clusters may continue until cached DEKs expire or restarts (Databricks caches data keys for a short period). Deleting a key (after the scheduled deletion window) is **irreversible data loss**.
- Therefore: restrict `kms:ScheduleKeyDeletion`/`DisableKey`, use multi-region keys or DR design for regional failover (a DR workspace in another region needs its own key or a replicated multi-Region key), and alarm on `DisableKey`/`ScheduleKeyDeletion` CloudTrail events.

#### Azure specifics

- **Customer-managed keys for managed services** (notebooks, secrets, queries) via Azure Key Vault (or Managed HSM) and **customer-managed keys for managed disks** (disk encryption set; supports automatic rotation to new key versions) and **for DBFS root storage** (the workspace's root storage account supports CMK). You grant the Azure Databricks first-party app (`AzureDatabricks`) access to the Key Vault (wrap/unwrap permissions) via access policy or RBAC; Key Vault needs soft-delete and purge protection enabled.
- Premium tier required for CMK features (verify).

#### GCP specifics

- CMEK for managed services and workspace storage via Cloud KMS; separate configuration objects at account level (verify details per current docs).

#### Customer-managed keys for your lake data

For S3: bucket default encryption **SSE-KMS with a bucket key** (reduces KMS request cost by up to ~99%; important for Spark jobs issuing many small reads). IAM role used by UC storage credential needs `kms:Decrypt`, `kms:GenerateDataKey` on the key. Without S3 Bucket Keys, heavy Spark jobs can hit KMS request-rate throttling (`ThrottlingException: Rate exceeded`) - a real production issue at thousands of tasks reading/writing. For ADLS: storage account CMK in Key Vault; for GCS: CMEK on the bucket.

```json
{
  "Sid": "AllowDatabricksUCRole",
  "Effect": "Allow",
  "Principal": { "AWS": "arn:aws:iam::<acct>:role/uc-storage-credential-role" },
  "Action": ["kms:Decrypt", "kms:Encrypt", "kms:GenerateDataKey*", "kms:DescribeKey"],
  "Resource": "*"
}
```

#### Pitfalls

- BYOK is not "Databricks cannot read my data": any principal with `kms:Decrypt` can; the control is revocability, separation of duties, and audit (CloudTrail on key usage).
- Managed services CMK does not encrypt your Delta data; auditors often confuse the two.
- KMS throttling with SSE-KMS without bucket keys; cross-account key policy missing for the role.
- Key deletion window too short; no DR plan for the key (multi-Region KMS).
- Rotating key by creating a new key id and deleting the old one before re-encryption: loses data.

---

## Deep-dive Q&A

**Q1 (Intermediate). Explain secure cluster connectivity and why it removes the need for inbound firewall rules.**

With SCC (no public IP), nodes have only private IPs and no inbound security-group rules from the internet. At startup each node opens an outbound HTTPS connection to the control plane's SCC relay; the control plane multiplexes commands (cluster manager RPC, REST for the driver proxy) back over that established tunnel. Because the connection is initiated from inside, a firewall needs only outbound rules to the relay and artifact endpoints. With back-end PrivateLink the relay endpoint is reached privately, so no internet egress is needed at all (except for libraries you install from the internet).

**Q2 (Advanced). A workspace has front-end PrivateLink and public access disabled. Terraform from GitHub-hosted runners fails to create clusters, but account-level operations work. Why?**

Account-level APIs (`accounts.cloud.databricks.com`) are separate from the workspace endpoints. Workspace-level resources (clusters, jobs, UC grants through the workspace host) are reached through the workspace URL, which with public access disabled only resolves/accepts traffic over the private endpoint. Runners on the public internet cannot reach it. Fixes: self-hosted runners inside the network (or a peered transit VPC), Terraform provider configured with the workspace host from inside, or UC operations via the account-level metastore APIs where they exist. Note the DNS side: runners must resolve the workspace hostname to the private endpoint IP.

**Q3 (Intermediate). Do IP access lists protect against a stolen PAT used from an attacker's machine? What about a stolen S3 key?**

IP access lists apply to front-end access (UI, REST API, JDBC), so a stolen PAT used from a non-allowed IP is rejected (if lists are enabled and the attacker is not on an allowed range). They do nothing for direct S3 access with a stolen cloud key, because that path never touches Databricks; protect with bucket policies (`aws:SourceVpce`, role conditions), short-lived credentials via UC credential vending, and storage firewall rules.

**Q4 (Advanced). Compare dynamic views, row filters/column masks, and ABAC policies. When do you use each?**

Dynamic views: a view per audience, logic duplicated, base table access must be withheld, but works anywhere (including legacy compute); scales poorly in policy count. Row filters/column masks: attached to the table, apply to every access path and every query on UC-enabled compute; one function per policy, but still attached table by table (n tables = n attachments). ABAC: tag-driven policies defined once at catalog/schema scope that automatically apply to every object matching tags, giving scalable governance and consistent classification-driven protection; depends on governing who may tag. Use ABAC for broad classes (all `pii=email` columns), row filters/masks for table-specific or exceptional logic, dynamic views where compatibility or an audience-specific projection is needed.

**Q5 (Advanced). A user has `SELECT` on `prod.sales.orders` but gets `PERMISSION_DENIED` ... "does not have USE SCHEMA". Why, and what is the minimum grant set?**

UC requires traversal privileges on every ancestor: `USE CATALOG` on the catalog and `USE SCHEMA` on the schema, plus `SELECT` on the table. Without `USE SCHEMA` the object cannot be resolved. Minimum: `GRANT USE CATALOG ON CATALOG prod`, `GRANT USE SCHEMA ON SCHEMA prod.sales`, `GRANT SELECT ON TABLE prod.sales.orders`. Granting at schema level (`GRANT USE SCHEMA, SELECT ON SCHEMA`) covers current and future tables via inheritance.

**Q6 (Intermediate). Why are service principals preferred over PATs for production jobs? What are the remaining risks?**

SPs are not tied to a person (no offboarding breakage, no human credential reuse), can be granted least-privilege UC permissions separately, support OAuth short-lived tokens, and appear distinctly in audit logs (`identity_metadata.run_as`). Risks: long-lived OAuth client secrets (mitigate with workload identity federation), over-broad SP privileges shared across pipelines, and humans with `Service Principal User` role who can run arbitrary code as the SP (so the SP's permissions are effectively theirs).

**Q7 (Advanced). Describe exactly what happens, security-wise, when a notebook reads a UC external table in standard access mode.**

The driver asks UC (control plane) for table metadata with the user's identity; UC checks `USE CATALOG`/`USE SCHEMA`/`SELECT`, workspace binding, and fetches row filter/mask definitions. For data access UC vends **temporary, down-scoped credentials** (e.g. STS session policy limited to the table's path) via `generateTemporaryTableCredential`, logged in audit. The compute reads Parquet directly from storage using these credentials; row filters and masks are injected into the plan and enforced inside the isolated engine so user code cannot bypass them (standard mode sandboxes user code from the privileged Spark process). Without user isolation (legacy no-isolation clusters) this model cannot be enforced, hence UC refuses.

**Q8 (Intermediate). Spark's `spark.authenticate=true` and `spark.network.crypto.enabled=true`: what does each do and what is not covered?**

`spark.authenticate` makes RPC endpoints require a shared-secret handshake (prevents unauthorized processes from connecting to the driver/executors). `spark.network.crypto.enabled` encrypts RPC and block transfers (shuffle, broadcast) with AES (needs authenticate=true). Not covered: data spilled to local disk (`spark.io.encryption.enabled`), UI traffic (`spark.ssl.*`), event logs, driver logs, and storage traffic (separate TLS to the object store). External shuffle service needs matching secret configuration.

**Q9 (Advanced). You must support GDPR erasure on a 200 TB Delta table partitioned by date with deletion vectors enabled. Outline the process and costs.**

`DELETE ... WHERE subject_id IN (...)`: with DVs the delete is cheap (writes DV bitmaps; but locating files requires scanning stats; without clustering on subject_id every file may match, so a full scan). Physical removal requires `REORG TABLE ... APPLY (PURGE)` rewriting files that contain DV-marked rows, then `VACUUM` after retention so the old Parquet files disappear. Cost control: batch erasures (monthly or at SLA of 30 days) so one rewrite pass handles many subjects; use liquid clustering on the subject key or a surrogate-key indirection; target only files with DVs (PURGE does this); check downstream: CDF stores change rows including deleted data until retention; streaming checkpoints with state; backups; Delta Sharing recipients; ML features. Crypto-shredding (per-subject key) avoids rewrites entirely but requires design up front.

**Q10 (Intermediate). Is Databricks secret redaction a security control?**

No. Redaction replaces printed secret values with `[REDACTED]` in notebook output, but anyone who can run code can print the value transformed (for example inserting spaces between characters) or send it to an external endpoint. Access control to the secret scope (`READ`) and to the cluster/job that uses it is the real boundary. Prefer credentials that do not exist as strings (UC credentials, managed identities).

**Q11 (Advanced). What does BYOK for managed services protect, and does it protect Delta tables in S3?**

Managed services CMK protects control-plane stored artifacts: notebooks and their results, SQL queries, secrets, PATs, Git credentials. Workspace storage CMK protects the workspace root bucket and compute disks. Delta tables in your own buckets are protected by whatever encryption you configure on those buckets (SSE-KMS with your CMK), independent of Databricks CMK settings. Mixing these up is a common exam trap.

**Q12 (Advanced). SSE-KMS jobs fail intermittently with `ThrottlingException` / `KMS.... rate exceeded` during a large write. Cause and remediation?**

Each S3 object operation under SSE-KMS requires a KMS `GenerateDataKey`/`Decrypt` call; with thousands of concurrent tasks and many small files (shuffle, small-file output) the account/region KMS request quota (shared across keys; typically thousands/second, varies by region and key type) is exceeded. Remediations: enable **S3 Bucket Keys** (bucket-level data key reduces KMS calls dramatically), reduce file counts (coalesce/optimized writes, larger target file size), reduce task parallelism for the write, request a KMS quota increase, and implement retries (`fs.s3a.retry.*` with backoff).

**Q13 (Intermediate). Why isn't unsalted `sha2(email)` acceptable pseudonymization for strong privacy?**

Emails (and phone numbers, SSNs) come from small or guessable domains, so an attacker can hash candidate values (dictionary/rainbow-table attack) and match. Use a keyed construction (HMAC with a secret key stored separately and access-controlled) or a tokenization vault. The output remains personal data under GDPR (pseudonymized), with the key being the "additional information" that must be kept separately.

**Q14 (Advanced). Row filter on a 5 TB table calls a function that queries an entitlements table. Query latency tripled. Why, and how do you fix it?**

The filter predicate contains a subquery/semi-join against another table, so the optimizer cannot push it down into the scan or use data-skipping; it may force a broadcast/shuffle join on every query and prevent partition pruning related to the filter column. Fixes: express entitlements as group membership checks (`is_account_group_member`) which are constant-folded per query; if mapping is data-driven, materialize the per-user allowed set once into a session variable or small broadcastable table with a hint-friendly join; ensure the filter column is the clustering/partition column so pruning works; limit the number of masks/filters; and evaluate Photon compatibility of the UDF (SQL UDFs are inlined, Python UDFs are not allowed in filters).

**Q15 (Intermediate). How do you lock down who can create personal access tokens, and detect misuse?**

Workspace admin token management: set maximum token lifetime, restrict `CAN_USE` on tokens to specific groups, or disable PAT creation entirely; list/revoke tokens via `token-management` API; require OAuth/federation for automation. Detection: audit events `generateDbToken`, `createToken`, `tokenLogin`, plus unusual source IPs (`source_ip_address`) and user agents; combine with IP access lists.

**Q16 (Advanced). Design least privilege for a three-environment (dev/test/prod) deployment with Unity Catalog.**

Separate catalogs per env (`dev`, `test`, `prod`), each bound to its workspace(s) (workspace-catalog binding), with separate managed storage locations and cloud accounts/buckets where possible; separate service principals per env (CI deploys with `sp-ci-prod` having `CAN_MANAGE` on jobs, pipelines running as `sp-etl-prod` with `MODIFY` on specific schemas only); humans have read-only on prod through groups; break-glass elevation is time-bound and audited; external locations per env with credentials scoped to env buckets; promotion via Asset Bundles with prod deployments only from the main branch via federated CI identity (no secrets); cluster policies restrict prod compute; audit alerts on any grants in prod catalog by non-admin principals.

**Q17 (Intermediate). What is the difference between `is_member()` and `is_account_group_member()` in masking functions?**

`is_member()` checks workspace-local group membership (legacy), `is_account_group_member()` checks account-level group membership, which is what Unity Catalog uses; masks defined with `is_member` can behave inconsistently across workspaces and on UC-enabled compute under identity federation. Use `is_account_group_member` in UC functions.

**Q18 (Advanced). A column mask references `current_user()`. A job running as a service principal sees different results than an engineer testing in a notebook. Is that a bug?**

No: masks evaluate with the identity of the executing principal (for jobs, the `run_as` identity). The SP is probably not in `pii-readers`, so it gets masked values and may write masked data into downstream tables (a silent data-quality problem: masked values persisted as truth). Design pipelines so transformations run as a principal intended to see raw values, and gold consumers get masked views, or apply static pseudonymization in the pipeline. Test jobs with the same identity used in production.

---

## Worked examples

### Example 1: Row- and column-level security for a multi-region HR table

Requirements: `prod.hr.employees` (500k rows). HR sees everything; regional managers see their region's rows with salary masked to bands; analysts see no SSN and bucketed salary; service principals for ETL see raw.

```sql
-- Functions
CREATE OR REPLACE FUNCTION prod.security.hr_row_filter(region STRING)
RETURNS BOOLEAN
RETURN is_account_group_member('hr-admins')
    OR is_account_group_member('etl-services')
    OR (is_account_group_member('mgr-emea') AND region = 'EMEA')
    OR (is_account_group_member('mgr-amer') AND region = 'AMER');

CREATE OR REPLACE FUNCTION prod.security.mask_ssn(ssn STRING)
RETURNS STRING
RETURN CASE WHEN is_account_group_member('hr-admins') OR is_account_group_member('etl-services')
            THEN ssn ELSE NULL END;

CREATE OR REPLACE FUNCTION prod.security.mask_salary(salary DECIMAL(12,2))
RETURNS DECIMAL(12,2)
RETURN CASE WHEN is_account_group_member('hr-admins') OR is_account_group_member('etl-services') THEN salary
            WHEN is_account_group_member('mgr-emea') OR is_account_group_member('mgr-amer')
                 THEN round(salary, -4)                -- nearest 10k
            ELSE NULL END;

-- Attach
ALTER TABLE prod.hr.employees SET ROW FILTER prod.security.hr_row_filter ON (region);
ALTER TABLE prod.hr.employees ALTER COLUMN ssn    SET MASK prod.security.mask_ssn;
ALTER TABLE prod.hr.employees ALTER COLUMN salary SET MASK prod.security.mask_salary;

-- Grants
GRANT USE CATALOG ON CATALOG prod TO `hr-admins`, `mgr-emea`, `mgr-amer`, `analysts`, `etl-services`;
GRANT USE SCHEMA, SELECT ON SCHEMA prod.hr TO `hr-admins`, `mgr-emea`, `mgr-amer`, `analysts`, `etl-services`;
```

Under the hood: when a manager in `mgr-emea` runs `SELECT region, avg(salary) FROM prod.hr.employees GROUP BY region`, the analyzer rewrites the plan: `Project(mask_salary(salary)) <- Filter(hr_row_filter(region)) <- Scan`. The SQL UDFs are inlined as expressions (no Python), so the filter `is_account_group_member(...)` evaluates to a per-query constant; `region = 'EMEA'` may be pushed to the scan and enable data skipping. Note the order: the filter applies to the raw rows first and the mask applies to the column before user expressions, so `avg(salary)` averages **masked** (rounded) salaries: an analytic correctness side effect to document.

Verification harness (CI) running as test service principals in each group:

```python
import pytest
@pytest.mark.parametrize("sp,expected_regions,ssn_visible", [
    ("mgr-emea-test-sp", {"EMEA"}, False),
    ("hr-test-sp", {"EMEA", "AMER", "APAC"}, True),
])
def test_policy(sp, expected_regions, ssn_visible, spark_as):
    spark = spark_as(sp)   # builds a session authenticated as that SP via OAuth M2M
    rows = spark.sql("SELECT DISTINCT region, ssn IS NOT NULL AS has_ssn FROM prod.hr.employees").collect()
    assert {r.region for r in rows} == expected_regions
    assert all(r.has_ssn == ssn_visible for r in rows)
```

### Example 2: Zero-secret CI/CD with workload identity federation and least-privilege SP

Goal: GitHub Actions deploys a Databricks Asset Bundle to prod without long-lived credentials.

1. Create service principal `sp-deploy-prod` in the account; assign to the prod workspace; grant it only: `CAN_MANAGE` on the bundle's jobs path, UC `USE CATALOG`/`USE SCHEMA`/`CREATE TABLE` on the target schema, and `CAN_USE` on required cluster policies.
2. Create a **federation policy** on the SP that trusts GitHub's OIDC issuer (`https://token.actions.githubusercontent.com`), with audience set to the Databricks account id, and a subject claim restricting to `repo:my-org/my-repo:environment:prod`.
3. Workflow:

```yaml
name: deploy-prod
on:
  push: { branches: [main] }
permissions:
  id-token: write      # allow requesting the OIDC token
  contents: read
jobs:
  deploy:
    runs-on: [self-hosted, private-network]    # needed if workspace public access is disabled
    environment: prod                          # matches the 'sub' claim restriction
    env:
      DATABRICKS_HOST: https://dbc-xxxx.cloud.databricks.com
      DATABRICKS_AUTH_TYPE: github-oidc
      DATABRICKS_CLIENT_ID: ${{ vars.PROD_SP_APP_ID }}
    steps:
      - uses: actions/checkout@v4
      - uses: databricks/setup-cli@main
      - run: databricks bundle deploy -t prod
```

Under the hood: the runner requests a short-lived JWT from GitHub's OIDC provider with claims (`iss`, `aud`, `sub`, `ref`, `environment`). The Databricks CLI (unified auth, `github-oidc` type) POSTs it to the token endpoint using the token-exchange grant; Databricks validates signature against the issuer's JWKS, checks the federation policy's issuer/audience/subject match, and returns a ~1-hour access token for the SP. Nothing secret is stored; a compromised fork or branch cannot match the `sub` claim. Verify the auth-type name and the setup-cli action reference against the current docs; the mechanism (OIDC token exchange with a federation policy) is the point.

### Example 3: GDPR erasure with deletion vectors, purge and vacuum

```sql
ALTER TABLE prod.crm.events SET TBLPROPERTIES (
  'delta.enableDeletionVectors' = 'true',
  'delta.deletedFileRetentionDuration' = 'interval 7 days',
  'delta.logRetentionDuration' = 'interval 30 days');

-- Day 0: batch of approved erasure requests
CREATE OR REPLACE TEMP VIEW to_erase AS SELECT subject_id FROM compliance.gdpr.erasure_requests WHERE batch_id = 42;

DELETE FROM prod.crm.events e WHERE EXISTS (SELECT 1 FROM to_erase t WHERE t.subject_id = e.subject_id);
-- With DVs: files are not rewritten; DV bitmap marks rows deleted. Logical erasure is complete (queries cannot see rows).

-- Day 0 or later: physical purge (rewrites only files carrying DVs)
REORG TABLE prod.crm.events APPLY (PURGE);

-- After retention window passes (Day 7+), remove the old unreferenced files
VACUUM prod.crm.events;      -- default retention from table property

-- Verify
DESCRIBE HISTORY prod.crm.events;                  -- operations 'DELETE', 'REORG', 'VACUUM END'
```

Under the hood: `DELETE` with DVs writes `.bin` deletion vector files and a new add action referencing the DV for each touched file; `REORG ... APPLY (PURGE)` rewrites those files without the deleted rows, committing remove+add; the removed (old) Parquet files stay in storage until `VACUUM` removes files older than the retention threshold; only then is the data physically deleted from the object store (subject to versioned-bucket settings: S3 versioning or soft-delete on ADLS keeps copies, so lifecycle rules must purge noncurrent versions). Also: CDF `_change_data` files contain pre-images for DELETE commits; they are cleaned by `VACUUM` under the same retention; streaming consumers' checkpoints do not hold row data (but state stores may). Record the request id, completion timestamps and `VACUUM` evidence in the compliance table for the audit trail.

---

## Cheat sheet

| Area | Item | Notes |
|---|---|---|
| Network | VPC/VNet injection | Custom networking; required for private/peered topologies |
| Network | Secure cluster connectivity | Outbound-only tunnel; no public IPs |
| Network | Front-end PrivateLink | UI/API over private endpoint |
| Network | Back-end PrivateLink | Compute plane to control plane |
| Network | IP access lists | Front-end only; ALLOW/BLOCK; `enableIpAccessLists` |
| Network | NCC | Serverless egress IPs + private endpoint rules |
| Spark | `spark.authenticate` | false (RPC shared secret) |
| Spark | `spark.network.crypto.enabled` | false (AES RPC/shuffle encryption) |
| Spark | `spark.io.encryption.enabled` | false (local spill encryption) |
| Spark | `spark.ssl.enabled` | false (UI/History/standalone TLS) |
| Spark SQL | `aes_encrypt/aes_decrypt` | Spark 3.3+; GCM default, random IV |
| Identity | SCIM | Account-level; deprovision does not delete owned objects |
| Identity | OAuth M2M / U2M | 1 h tokens; PAT is legacy |
| Identity | Workload identity federation | OIDC token exchange, no stored secret |
| UC | Traversal | `USE CATALOG` + `USE SCHEMA` + object privilege |
| UC | Row filter | `ALTER TABLE t SET ROW FILTER f ON (col)` |
| UC | Column mask | `ALTER TABLE t ALTER COLUMN c SET MASK f` |
| UC | Group check | `is_account_group_member('g')` |
| UC | Audit | `system.access.audit` |
| Delta | Erasure | `DELETE` + `REORG ... APPLY (PURGE)` + `VACUUM` |
| Delta | `delta.deletedFileRetentionDuration` | 7 days default |
| Delta | `delta.logRetentionDuration` | 30 days default |
| Keys | Managed services CMK | Control plane artifacts (notebooks, secrets, queries) |
| Keys | Workspace storage CMK | Root bucket + disks |
| Keys | Lake data | Bucket SSE-KMS (use S3 Bucket Keys) |
| Compliance | Compliance security profile | Hardened images, FIPS, patching; prerequisite for HIPAA/PCI etc. |

---

## Quiz

**1.** Which network control applies to browser and REST API access but NOT to compute-to-S3 traffic?
A. Secure cluster connectivity  B. IP access lists  C. VPC endpoint for S3  D. Back-end PrivateLink

**2.** By default in open-source Spark, shuffle traffic between executors is:
A. AES encrypted  B. Not encrypted  C. TLS encrypted  D. Encrypted only with Kryo

**3.** Minimum UC privileges for a user to `SELECT` from `c.s.t` (no inheritance used):
A. SELECT on t  B. USE CATALOG on c, USE SCHEMA on c.s, SELECT on t  C. ALL PRIVILEGES on the metastore  D. BROWSE on c

**4.** A managed-services CMK on Databricks encrypts:
A. Delta tables in your S3 bucket  B. Notebooks, secrets and queries stored in the control plane  C. Spark shuffle files  D. Parquet footers

**5.** Which gives GDPR erasure physical deletion of a Delta row with deletion vectors enabled?
A. `DELETE` only  B. `DELETE` + `REORG TABLE ... APPLY (PURGE)` + `VACUUM` after retention  C. `OPTIMIZE`  D. `DROP VIEW`

**6.** Best credential for GitHub Actions deploying to Databricks with no stored secret:
A. PAT in repo secrets  B. Workload identity federation (OIDC) to a service principal  C. Shared admin password  D. Notebook-scoped token

**7.** `is_account_group_member()` is preferred over `is_member()` in UC masks because:
A. It is faster  B. It uses account-level groups that UC grants reference  C. It bypasses filters  D. It is deprecated

**8.** What does disabling the customer-managed key used for workspace storage cause?
A. Nothing  B. Protected workspace storage becomes inaccessible once cached keys expire  C. Delta tables are deleted  D. SSO breaks

**9.** Which is pseudonymization rather than anonymization?
A. Aggregating to counts with k>=50  B. HMAC of email with a separately stored key  C. Dropping the column and all quasi-identifiers  D. Differentially private noisy counts

**10.** Intermittent `ThrottlingException` from KMS during a wide write to an SSE-KMS bucket is best mitigated by:
A. Disabling TLS  B. Enabling S3 Bucket Keys and reducing small files  C. Using more executors  D. Disabling Photon

<details markdown="1">
<summary>Answers</summary>

1. **B**: IP access lists restrict front-end access only.
2. **B**: Spark RPC/shuffle are plaintext unless `spark.network.crypto.enabled` (with authenticate) is set.
3. **B**: traversal privileges are required on all ancestors plus SELECT.
4. **B**: it covers control-plane artifacts, not your lake data.
5. **B**: DV deletes are logical; PURGE rewrites files; VACUUM removes old files.
6. **B**: OIDC federation exchanges a short-lived JWT for a token, no stored secret.
7. **B**: UC uses account-level groups; `is_member` refers to workspace groups.
8. **B**: data keys cached for a short time; then reads/writes fail.
9. **B**: reversible with the key holder's additional information, so still personal data.
10. **B**: bucket keys reduce KMS call volume; fewer files means fewer calls.

</details>

---

## Scenario-based problems

### Scenario 1: Healthcare analytics workspace (design)

A hospital group wants to analyze PHI (about 8 TB, 40 analysts, nightly ETL) on Databricks on AWS. Requirements: no PHI traverses the public internet, analysts see only their facility's patients, SSN never visible except to the compliance team, all access auditable for 6 years, and keys must be revocable by the hospital. Propose an architecture.

<details markdown="1">
<summary>Solution</summary>

- **Contractual/platform**: BAA with Databricks and AWS; workspace with the compliance security profile and HIPAA standard enabled; only HIPAA-eligible features; restrict preview features.
- **Network**: customer-managed VPC, private subnets, SCC, back-end PrivateLink (relay + REST), front-end PrivateLink with public access disabled and users via VPN/Direct Connect to a transit VPC; S3 gateway endpoint plus bucket policies requiring `aws:SourceVpce`; firewall egress allow-list; IP access lists as defense in depth for any break-glass public path.
- **Identity**: account-level SSO (SAML/OIDC) with MFA at the IdP, SCIM for groups per facility (`facility-<id>`), SPs for ETL, federation for CI, PATs disabled.
- **Authorization**: catalog `phi` bound only to this workspace; UC grants by group at schema level; row filter by facility on patient tables (`is_account_group_member(concat('facility-', facility_id))` if group naming is a convention, or ABAC tags for `facility` columns); column mask on `ssn` returning NULL except `compliance`; analysts consume only gold schemas; ETL SP is the only principal with `MODIFY`.
- **Encryption**: bucket SSE-KMS with hospital-owned CMK and Bucket Keys; managed services CMK and workspace storage CMK using separate hospital keys; KMS key policies with separate admin and usage roles; CloudTrail alarms on key disable/delete; inter-node encryption via compliance profile.
- **Audit**: audit log delivery to an S3 bucket with Object Lock (compliance mode) and 6-year retention, plus system-table copy for querying; SQL alerts on permission changes and anomalous access volume; cloud access logs on PHI buckets to catch out-of-band access.
- **Data handling**: no PHI in names/tags/queries literals; verbose audit off or restricted; de-identified research schema via Safe Harbor transformation pipeline; erasure/retention policy via scheduled jobs.
- **Operations**: cluster policies force standard access mode, auto-termination, and approved runtimes; init scripts only from UC volumes managed by platform team.
</details>

### Scenario 2: Mask works in notebooks but BI users see raw values (debugging)

A column mask on `customers.email` works for analysts in notebooks, but Tableau via a SQL warehouse shows raw emails for a group of contractors. The contractors are in the IdP group `contractors`, which is a member of `analysts`. The mask function: `CASE WHEN is_member('pii-readers') THEN email ELSE '***' END`. Find the cause.

<details markdown="1">
<summary>Solution</summary>

Probable causes, in order: (1) The function uses `is_member`, which checks **workspace-local** groups. In one workspace a local group `pii-readers` exists containing `analysts` (nested), while the SQL warehouse is in a different workspace (or identity federation resolves differently), so contractors evaluate TRUE through nested membership. Replace with `is_account_group_member('pii-readers')` and delete the legacy local group. (2) The BI connection uses a shared service principal/PAT of a privileged user (all contractors appear as that identity), so `current_user()` is the SP, not the contractor: check `system.query.history` for `executed_by` on those statements. Fix with per-user OAuth (U2M) in Tableau or an SP with masking-appropriate membership. (3) Group nesting: `contractors` nested in `analysts` which is nested in `pii-readers` accidentally.

Diagnosis steps: `SELECT current_user(), is_member('pii-readers'), is_account_group_member('pii-readers')` run through the same BI connection; check `system.query.history`; inspect group graph in the account console. Add a CI test per persona. Outcome: mask rewritten with account-level groups, BI authenticated per-user.
</details>

### Scenario 3 (coding): Automated PII column discovery and mask rollout

You inherit 1,200 tables in `prod`. Columns containing emails are named inconsistently (`email`, `mail`, `contact_email`, `usr_email_addr`). Write a PySpark job that scans a sample of each STRING column, tags columns where more than 60% of sampled non-null values match an email regex, and attaches a UC column mask to them. Starter code:

```python
import re
from pyspark.sql import functions as F

EMAIL_RE = r"^[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$"

def find_email_columns(catalog: str, sample_rows: int = 1000, threshold: float = 0.6):
    # TODO: iterate over information_schema.columns, sample, test regex
    ...

def apply_policy(table: str, column: str):
    # TODO: tag + mask
    ...
```

<details markdown="1">
<summary>Solution</summary>

```python
import re
from pyspark.sql import functions as F

EMAIL_RE = r"^[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$"
SAFE_IDENT = re.compile(r"^[A-Za-z0-9_]+$")

def _q(*parts):
    for p in parts:
        assert SAFE_IDENT.match(p), f"unsafe identifier {p!r}"      # guard dynamic SQL
    return ".".join(f"`{p}`" for p in parts)

def find_email_columns(catalog: str, sample_rows: int = 1000, threshold: float = 0.6):
    cols = spark.sql(f"""
        SELECT table_schema, table_name, column_name
        FROM {catalog}.information_schema.columns
        WHERE data_type = 'STRING' AND table_schema <> 'information_schema'
          AND table_name IN (SELECT table_name FROM {catalog}.information_schema.tables
                             WHERE table_type IN ('MANAGED','EXTERNAL'))""").collect()
    by_table = {}
    for c in cols:
        by_table.setdefault((c.table_schema, c.table_name), []).append(c.column_name)

    hits = []
    for (schema, table), names in by_table.items():
        try:
            df = spark.table(_q(catalog, schema, table)).select(*names).limit(sample_rows)
            aggs = []
            for n in names:
                nn = F.count(F.col(n))
                m  = F.sum(F.when(F.col(n).rlike(EMAIL_RE), 1).otherwise(0))
                aggs.append((m / F.when(nn == 0, None).otherwise(nn)).alias(n))   # None when all null
            ratios = df.agg(*aggs).first().asDict()          # ONE job per table, all columns
            hits += [(schema, table, n) for n, r in ratios.items() if r is not None and r > threshold]
        except Exception as e:                               # permission or unsupported table: log, continue
            print(f"skip {schema}.{table}: {type(e).__name__}")
    return hits

def apply_policy(catalog: str, schema: str, table: str, column: str):
    fq = _q(catalog, schema, table)
    spark.sql(f"ALTER TABLE {fq} ALTER COLUMN `{column}` SET TAGS ('pii' = 'email')")
    spark.sql(f"ALTER TABLE {fq} ALTER COLUMN `{column}` SET MASK prod.security.mask_email")

for schema, table, col in find_email_columns("prod"):
    apply_policy("prod", schema, table, col)
```

Reasoning: `limit(N)` takes an arbitrary prefix (not random), which is cheap but biased for sorted data: use `TABLESAMPLE (1 PERCENT)` or `df.sample(...)` if bias matters. One aggregation per table amortizes scan cost across columns; the safe-identifier assertion prevents SQL injection via crafted table names; failures are logged rather than aborting. A real rollout should dry-run first (write hits to a review table), exclude tables where masking would break pipelines (pipelines running as SPs not in the reader group would then write masked data downstream, see Q18), and apply masks only after confirming `run_as` principals have the right group membership. If ABAC is available, tag columns and let one policy do the masking instead of attaching masks table by table.
</details>

### Scenario 4 (coding): Detect over-broad grants

Compliance requires a weekly report of every grant on the `prod` catalog (any level) to `account users` or to a principal not in an approved list. Starter code:

```python
approved = {"analysts", "etl-services", "hr-admins", "data-platform-admins"}
# TODO: produce a DataFrame of violations: securable_type, securable, grantee, privilege
```

<details markdown="1">
<summary>Solution</summary>

```python
from pyspark.sql import functions as F

approved = {"analysts", "etl-services", "hr-admins", "data-platform-admins"}

cat   = spark.sql("SELECT 'CATALOG' t, catalog_name securable, grantee, privilege_type FROM prod.information_schema.catalog_privileges")
sch   = spark.sql("SELECT 'SCHEMA'  t, concat_ws('.', catalog_name, schema_name) securable, grantee, privilege_type FROM prod.information_schema.schema_privileges")
tbl   = spark.sql("SELECT 'TABLE'   t, concat_ws('.', table_catalog, table_schema, table_name) securable, grantee, privilege_type FROM prod.information_schema.table_privileges")
vol   = spark.sql("SELECT 'VOLUME'  t, concat_ws('.', volume_catalog, volume_schema, volume_name) securable, grantee, privilege_type FROM prod.information_schema.volume_privileges")

grants = cat.unionByName(sch).unionByName(tbl).unionByName(vol)

violations = (grants
    .where((F.col("grantee") == "account users") | (~F.col("grantee").isin(*approved)))
    .withColumn("report_date", F.current_date()))

violations.write.mode("append").saveAsTable("compliance.reports.grant_violations")
display(violations)
```

Reasoning: `information_schema` exposes only objects the caller can see, so run the job as a principal with metastore-admin visibility (or `MANAGE`/`BROWSE` on all), otherwise the report silently under-reports. Inherited privileges are naturally included because grants are stored at the level they were issued. Cross-check with `system.access.audit` `updatePermissions` events to find who granted and when. Treat "not in approved list" as an allow-list of principals, and keep the list in a governed table rather than code. Add `ownership` checks (`tables.table_owner`) because an owner can always grant.
</details>

### Scenario 5: KMS key accidentally scheduled for deletion

An engineer scheduled deletion of the CMK used for workspace storage in a Databricks AWS workspace (7-day window). Clusters start failing after a few hours. What do you do, and how do you prevent recurrence?

<details markdown="1">
<summary>Solution</summary>

Immediate: in AWS KMS use **CancelKeyDeletion** (key returns to Disabled state), then **EnableKey**; verify the key policy still grants the Databricks role and EBS grants; restart failing clusters; confirm DBFS root/workspace storage access and job results. Within the 7-30 day window no data is lost; after deletion it would be unrecoverable (workspace root contents and encrypted volumes), requiring workspace recreation and restore from your own copies (Git for notebooks, IaC for jobs, bucket replication/versioning).

Prevent: set the pending window to 30 days; SCP or IAM permissions boundary denying `kms:ScheduleKeyDeletion` and `kms:DisableKey` except for a break-glass security role; separate key administrators from key users; CloudWatch/EventBridge alarm on `ScheduleKeyDeletion`/`DisableKey` events paged to security; use multi-Region keys with replica in DR region; tag keys and block deletion of keys tagged `databricks-critical`; document runbook; keep IaC for the workspace for rebuild. Note: the symptom delay ("a few hours") occurs because data keys are cached and EBS volumes already attached keep working until detached or restarted.
</details>

---

## Test a row policy with negative fixtures

Build a tiny expected result for each test identity before attaching a policy to a shared dataset. Include a missing mapping and a record with a null tenant. Compare these expected IDs with actual queries executed under each test identity.

```python
grants = {"east_reader": {"east"}}
rows = [(1, "east"), (2, "west"), (3, None)]
for actor in ["east_reader", "new_reader"]:
    allowed = grants.get(actor, set())
    print(actor, [i for i, tenant in rows if tenant in allowed])
```

```text
east_reader [1]
new_reader []
```

## Review questions

**1. Why include a reader without a mapping?**

An absent entitlement must yield no protected rows. A positive-only test would miss an overly broad default.

**2. Where else should this policy be checked?**

Test downstream views, exports and independent copies with the identities that actually read them.

**3. What belongs in the test report?**

Keep fixture IDs, policy version and pass or fail outcomes. Avoid copying sensitive records into build logs.

## References

- Databricks documentation home: https://docs.databricks.com/
- Databricks security and trust overview: https://www.databricks.com/trust
- Databricks Security & Compliance docs: https://docs.databricks.com/aws/en/security/
- Unity Catalog documentation: https://docs.databricks.com/aws/en/data-governance/unity-catalog/
- Databricks audit logs: https://docs.databricks.com/aws/en/admin/account-settings/audit-logs
- Azure Databricks documentation: https://learn.microsoft.com/azure/databricks/
- Apache Spark security guide: https://spark.apache.org/docs/latest/security.html
- Apache Spark configuration (security section): https://spark.apache.org/docs/latest/configuration.html#security
- Delta Lake documentation (deletion vectors, vacuum, retention): https://docs.delta.io/
- AWS KMS documentation: https://docs.aws.amazon.com/kms/
- AWS PrivateLink documentation: https://docs.aws.amazon.com/vpc/latest/privatelink/
- OpenID Connect Core 1.0: https://openid.net/specs/openid-connect-core-1_0.html
- SCIM 2.0 core schema (RFC 7643) and protocol (RFC 7644): https://www.rfc-editor.org/rfc/rfc7643, https://www.rfc-editor.org/rfc/rfc7644
- GDPR official text: https://eur-lex.europa.eu/eli/reg/2016/679/oj
- HHS HIPAA Security Rule: https://www.hhs.gov/hipaa/for-professionals/security/index.html
- NIST SP 800-57 (Key Management) and SP 800-122 (PII protection): https://csrc.nist.gov/publications
- Sweeney, L., "k-anonymity: A Model for Protecting Privacy" (International Journal on Uncertainty, Fuzziness and Knowledge-Based Systems, 2002)
- Dwork and Roth, "The Algorithmic Foundations of Differential Privacy" (Foundations and Trends in Theoretical Computer Science, 2014)
- Armbrust et al., "Delta Lake: High-Performance ACID Table Storage over Cloud Object Stores" (PVLDB 2020)
- Armbrust et al., "Lakehouse: A New Generation of Open Platforms that Unify Data Warehousing and Advanced Analytics" (CIDR 2021)
