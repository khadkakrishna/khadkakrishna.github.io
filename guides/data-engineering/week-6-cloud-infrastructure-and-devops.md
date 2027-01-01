# Week 6 — Cloud Infrastructure & DevOps for Data

> **Theme:** Deploy, manage, and automate data infrastructure using cloud services and DevOps practices  
> **Schedule:** 8 hours/day, Monday–Friday | Weekend project sessions  
> **Tools needed:** AWS/GCP/Azure free tier accounts, Terraform, Docker, Kubernetes (Minikube), GitHub account, VS Code

---

## Day 26 (Mon) — Cloud Services for Data Engineering

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** AWS data services landscape. Storage: S3 (object storage, tiers: Standard/IA/Glacier, lifecycle policies). Compute: EMR (managed Spark/Hadoop), Glue (serverless ETL, crawlers, data catalog), Lambda (serverless functions). Analytics: Athena (serverless S3 queries), Redshift (MPP warehouse), QuickSight (BI). Streaming: Kinesis Data Streams, Kinesis Firehose. Governance: Lake Formation (permissions, data lake), Glue Data Catalog. |
| **Hour 2** | 60 min | **Theory:** GCP data services. Storage: GCS (object storage). Compute: Dataproc (managed Spark), Dataflow (managed Apache Beam — batch + stream), Cloud Functions. Analytics: BigQuery (serverless warehouse), Looker (BI). Streaming: Pub/Sub (messaging). Governance: Data Catalog, Dataplex. ML: Vertex AI. |
| **Hour 3** | 60 min | **Theory:** Azure data services. Storage: ADLS Gen2 (hierarchical namespace on Blob Storage). Compute: HDInsight (managed Hadoop/Spark), Azure Databricks, Azure Functions. Analytics: Synapse Analytics (unified analytics workspace — SQL pool, Spark pool, pipelines), Power BI. Streaming: Event Hubs. Governance: Purview. |
| **Hour 4** | 60 min | **Theory:** Cloud architecture patterns — multi-cloud strategies, hybrid cloud, cloud-native vs. cloud-agnostic. Cost management: reserved capacity, spot/preemptible instances, data transfer costs. Networking: VPCs, subnets, security groups, VPC endpoints (avoid data transfer charges). IAM: roles, policies, least privilege principle. Service comparison matrix across AWS/GCP/Azure. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** AWS setup. Create an S3 bucket with proper naming, versioning, and encryption (SSE-S3). Upload a dataset (CSV/Parquet). Set up IAM: create a data engineer role with S3 read access + Glue full access + Athena query access. Never use root account — create an IAM user. |
| **Hour 6** | 60 min | **Hands-on:** AWS Glue and Athena. (1) Create a Glue Crawler that discovers the S3 dataset schema and creates a table in the Glue Data Catalog. (2) Query the data using Athena (serverless S3 queries). (3) Use Athena with partitioned data — demonstrate partition pruning. (4) Monitor query costs (data scanned). |
| **Hour 7** | 60 min | **Hands-on:** AWS data pipeline. Build a serverless pipeline: S3 event notification → Lambda function (transform CSV to Parquet using pandas) → write to curated S3 bucket → Glue Crawler updates catalog → query with Athena. Alternatively: set up a Glue ETL job (PySpark) for the transformation. |
| **Hour 8** | 60 min | **Practice & Review:** Create a cloud services decision framework. For 5 use cases (batch ETL, real-time streaming, ad-hoc analytics, ML feature store, data sharing), recommend the best service on each cloud provider. Include cost estimates. Compare managed vs. self-managed trade-offs. |

### Resources
- 📖 *AWS Certified Data Engineer Associate Study Guide* — relevant chapters
- 🔗 [AWS Free Tier](https://aws.amazon.com/free/)
- 🔗 [AWS Well-Architected Data Analytics Lens](https://docs.aws.amazon.com/wellarchitected/latest/analytics-lens/)
- 🔗 [GCP Free Tier](https://cloud.google.com/free)
- 🔗 [Azure Free Account](https://azure.microsoft.com/en-us/free/)
- 🎥 [AWS Data Engineering Services Overview](https://www.youtube.com/results?search_query=aws+data+engineering+services+overview) — YouTube
- 📝 [AWS vs GCP vs Azure Comparison](https://cloud.google.com/docs/get-started/aws-azure-gcp-service-comparison)

---

## Day 27 (Tue) — Infrastructure as Code (Terraform)

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** Why Infrastructure as Code (IaC)? Manual provisioning problems: inconsistency, no audit trail, slow, error-prone. IaC benefits: version control, reproducibility, peer review, automation. Declarative (Terraform, CloudFormation) vs. Imperative (Ansible, scripts). Terraform vs. Pulumi vs. CloudFormation vs. CDK — comparison. |
| **Hour 2** | 60 min | **Theory:** Terraform fundamentals — HCL (HashiCorp Configuration Language) syntax. Core concepts: providers (AWS, GCP, Azure), resources (infrastructure objects), data sources (read existing infrastructure), variables (input parameters), outputs (return values), locals (computed values). Terraform workflow: `init` → `plan` → `apply` → `destroy`. |
| **Hour 3** | 60 min | **Theory:** Terraform state management — state file (terraform.tfstate): what it stores, why it matters. Remote state backends: S3 + DynamoDB (state locking), Terraform Cloud, GCS. State commands: `terraform state list`, `state show`, `state mv`, `import`. Why never commit state to Git (contains secrets). Workspaces for managing multiple environments (dev/staging/prod). |
| **Hour 4** | 60 min | **Theory:** Terraform modules and best practices — modules for reusable infrastructure components. Module structure: `main.tf`, `variables.tf`, `outputs.tf`. Public Terraform Registry modules. File organization: separate files by resource type or feature. Naming conventions. Terraform for data infrastructure: VPC, S3 buckets, IAM roles, Redshift cluster, Glue jobs, Airflow on ECS/EKS. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Install Terraform. Configure AWS provider with credentials. Write Terraform configs to create: (1) S3 bucket for a data lake (with versioning, encryption, lifecycle rules), (2) IAM role for data pipeline with S3 and Glue permissions, (3) Glue database and crawler. Run `terraform init`, `plan`, `apply`. |
| **Hour 6** | 60 min | **Hands-on:** Terraform variables and modules. (1) Extract hardcoded values into variables with defaults. (2) Create a `variables.tf` with environment (dev/prod), region, project name. (3) Create a module for "data lake setup" (S3 + IAM + Glue) that can be reused. (4) Use the module with different parameters for dev and prod environments. |
| **Hour 7** | 60 min | **Hands-on:** Provision a Redshift cluster with Terraform. Create: VPC, subnets, security group (port 5439 from specific IPs), Redshift cluster (dc2.large, single node for free tier), IAM role for Redshift to access S3 (COPY command). Output the cluster endpoint. Connect with a SQL client and run a COPY command to load S3 data. |
| **Hour 8** | 60 min | **Practice & Review:** Set up remote state. Create an S3 bucket and DynamoDB table for state locking. Configure the Terraform backend. Run `terraform plan` and verify state is stored remotely. Practice: `terraform destroy` everything to avoid AWS charges. Document your Terraform project structure and conventions. |

### Resources
- 📖 *Terraform: Up and Running, 3rd Edition* — Yevgeniy Brikman (O'Reilly) ⭐
- 🔗 [Terraform Documentation](https://developer.hashicorp.com/terraform/docs)
- 🔗 [Terraform AWS Provider Docs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs)
- 🎥 [Terraform Full Course — freeCodeCamp](https://www.youtube.com/results?search_query=terraform+full+course+freecodecamp) — YouTube
- 🔗 [Terraform Best Practices](https://www.terraform-best-practices.com/)
- 📝 [Terraform Registry](https://registry.terraform.io/) — Pre-built modules
- 📝 Practice: Terraform a complete data pipeline: S3 + Glue + Athena + IAM

---

## Day 28 (Wed) — Containerization & Kubernetes for Data

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** Docker fundamentals review — images, containers, Dockerfile instructions (FROM, RUN, COPY, CMD, ENTRYPOINT, ENV, WORKDIR, EXPOSE). Multi-stage builds for smaller images. Layer caching and optimization. Docker Compose for multi-container applications. .dockerignore for excluding files. |
| **Hour 2** | 60 min | **Theory:** Docker for data applications — building Python/PySpark Docker images. Handling Python dependencies: `requirements.txt` with pinned versions, virtual environments in Docker. Data pipeline containers: mounting volumes for data, environment variables for configuration, health checks. Docker networking for multi-container data stacks. |
| **Hour 3** | 60 min | **Theory:** Kubernetes fundamentals — why K8s for data workloads (scalability, self-healing, resource management). Architecture: control plane (API server, scheduler, controller manager, etcd), worker nodes (kubelet, kube-proxy). Core objects: Pods, Deployments (desired state, rolling updates), Services (networking), ConfigMaps and Secrets (configuration), PersistentVolumeClaims (storage). |
| **Hour 4** | 60 min | **Theory:** Kubernetes for data workloads — Spark on Kubernetes (spark-submit with K8s master), Airflow on K8s (KubernetesExecutor — each task runs in its own pod), Kafka on K8s (Strimzi operator), Flink on K8s (Flink Kubernetes Operator). Helm charts: templated K8s manifests. Kustomize as an alternative. Resource requests and limits for data jobs. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Docker for data. (1) Write a Dockerfile for a PySpark application (multi-stage build: install dependencies → copy code). (2) Build and run the container with a mounted data volume. (3) Create a Docker Compose file for a data stack: PostgreSQL + Airflow + Redis. (4) Use docker compose up and verify all services communicate. |
| **Hour 6** | 60 min | **Hands-on:** Docker Compose data pipeline. Extend the compose file to include: PySpark container, Jupyter notebook, and MinIO (S3-compatible local storage). Write a pipeline: Jupyter notebook writes data to MinIO → PySpark container processes it → loads results into PostgreSQL. Verify the full flow. |
| **Hour 7** | 60 min | **Hands-on:** Kubernetes setup and deployment. Install Minikube (`minikube start`). Deploy a simple data app: (1) Write K8s YAML: Deployment (PySpark job), ConfigMap (job configuration), Service (expose Spark UI). (2) `kubectl apply -f`. (3) Check pod status, logs. (4) Scale the deployment, observe pod scheduling. |
| **Hour 8** | 60 min | **Practice & Review:** Helm chart deployment. Install Helm. Deploy Airflow on Minikube using the official Apache Airflow Helm chart. Configure: executor type, Git-sync for DAGs, resource limits. Access the Airflow UI via port-forward. Submit a sample DAG. Document the K8s-based Airflow deployment architecture. |

### Resources
- 📖 *Docker Deep Dive* — Nigel Poulton
- 📖 *Kubernetes: Up and Running* — Brendan Burns et al. (O'Reilly)
- 🔗 [Docker Documentation](https://docs.docker.com/)
- 🔗 [Kubernetes Documentation](https://kubernetes.io/docs/)
- 🔗 [Minikube Quick Start](https://minikube.sigs.k8s.io/docs/start/)
- 🎥 [Kubernetes Tutorial — TechWorld with Nana](https://www.youtube.com/results?search_query=kubernetes+tutorial+nana) — YouTube
- 🔗 [Airflow Helm Chart](https://airflow.apache.org/docs/helm-chart/stable/index.html)
- 📝 [Spark on Kubernetes](https://spark.apache.org/docs/latest/running-on-kubernetes.html)

---

## Day 29 (Thu) — CI/CD for Data Pipelines

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** Git workflows for data teams — trunk-based development (short-lived feature branches, frequent merges). Why not GitFlow for data: pipeline code changes more like application code. Branch naming conventions. Pull request workflows: code review, automated checks. Monorepo vs. polyrepo for data projects. |
| **Hour 2** | 60 min | **Theory:** Testing data pipelines — testing pyramid for data: (1) Unit tests: test individual transformation functions (pytest), (2) Integration tests: test pipeline end-to-end with test data (Docker containers), (3) Data quality tests: validate output data (Great Expectations, dbt tests). Contract testing: validate schema between producer and consumer. Mocking external services. |
| **Hour 3** | 60 min | **Theory:** CI/CD pipeline design — CI (Continuous Integration): on every PR — lint, type check, unit test, data quality test. CD (Continuous Deployment): on merge to main — deploy to staging → run integration tests → promote to production. GitHub Actions vs. GitLab CI vs. Jenkins vs. CircleCI. Pipeline stages: build → test → package → deploy. |
| **Hour 4** | 60 min | **Theory:** Deployment strategies for data pipelines — (1) Blue-green deployment: run old and new pipeline in parallel, verify, switch, (2) Canary deployment: process a subset with new pipeline, (3) Rolling deployment: gradual rollout. Rollback strategies. Feature flags for data pipelines. Environment promotion: dev → staging → prod. Database migrations (Flyway, Alembic) for schema changes. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Set up a data project repository. Structure: `/dags/` (Airflow), `/dbt/` (dbt project), `/spark/` (Spark jobs), `/tests/`, `/terraform/`, `Dockerfile`, `docker-compose.yml`, `.github/workflows/`, `Makefile`. Add linting configs: `ruff` (Python), `sqlfluff` (SQL). Add `pre-commit` hooks for formatting and linting. |
| **Hour 6** | 60 min | **Hands-on:** Write tests. (1) Unit tests (pytest): test a transformation function — input DataFrame → expected output DataFrame. (2) dbt tests: add schema tests and a custom data test. (3) SQL linting with sqlfluff: create `.sqlfluff` config, lint dbt models. (4) Create a `Makefile` with targets: `lint`, `test`, `build`, `deploy`. |
| **Hour 7** | 60 min | **Hands-on:** Create a GitHub Actions CI pipeline. Write `.github/workflows/ci.yml`: (1) Trigger on PR to main, (2) Set up Python, install dependencies, (3) Run linting (ruff + sqlfluff), (4) Run unit tests (pytest), (5) Run `dbt build --select state:modified+` (slim CI), (6) Build Docker image, (7) Report results. Push to GitHub and verify the workflow runs. |
| **Hour 8** | 60 min | **Practice & Review:** Create a CD pipeline. Write `.github/workflows/deploy.yml`: (1) Trigger on merge to main, (2) Run full test suite, (3) Build and push Docker image to registry (GitHub Container Registry), (4) Deploy: update Airflow DAGs (sync to S3/GCS), run `dbt run` in production, apply Terraform changes. Add manual approval step for production. Document the full CI/CD workflow. |

### Resources
- 📖 *Continuous Delivery* — Jez Humble & David Farley (principles)
- 🔗 [GitHub Actions Documentation](https://docs.github.com/en/actions)
- 🔗 [dbt CI/CD Guide](https://docs.getdbt.com/docs/deploy/continuous-integration)
- 🔗 [SQLFluff — SQL Linter](https://docs.sqlfluff.com/)
- 🔗 [Ruff — Python Linter](https://docs.astral.sh/ruff/)
- 🎥 [GitHub Actions Tutorial](https://www.youtube.com/results?search_query=github+actions+tutorial+ci+cd) — YouTube
- 📝 [Pre-commit Hooks](https://pre-commit.com/)
- 📝 [Testing Data Pipelines](https://www.startdataengineering.com/post/how-to-test-data-pipelines/)

---

## Day 30 (Fri) — Monitoring, Observability & Alerting

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** Monitoring vs. Observability. Monitoring: tracking predefined metrics (CPU, memory, latency). Observability: understanding system state from external outputs (metrics, logs, traces). Three pillars of observability: metrics (numeric time series), logs (structured event records), traces (request flow across services). Data pipeline-specific metrics: throughput, latency, error rate, data freshness, record count. |
| **Hour 2** | 60 min | **Theory:** Monitoring tools — Prometheus: pull-based metrics collection, PromQL query language, alerting rules. Grafana: visualization dashboards, data source plugins. CloudWatch (AWS), Cloud Monitoring (GCP), Azure Monitor. StatsD and custom metrics. Application Performance Monitoring (APM): Datadog, New Relic. Infrastructure monitoring vs. data observability (different concerns). |
| **Hour 3** | 60 min | **Theory:** Logging best practices — structured logging (JSON format), log levels (DEBUG, INFO, WARNING, ERROR, CRITICAL). Centralized log management: ELK stack (Elasticsearch, Logstash, Kibana), Loki (Grafana), CloudWatch Logs. Log context: correlation IDs, pipeline run IDs, timestamps. Avoiding sensitive data in logs. Log rotation and retention policies. |
| **Hour 4** | 60 min | **Theory:** Alerting strategies — alert fatigue: too many alerts = ignored alerts. Alert levels: page (wake someone up) vs. ticket (handle during business hours) vs. log (informational). SLIs (Service Level Indicators), SLOs (Service Level Objectives), SLAs (Service Level Agreements) for data pipelines. Example SLOs: "99.5% of daily ETL runs complete within 2 hours", "Data freshness < 15 minutes for real-time tables." Alerting tools: PagerDuty, OpsGenie, Slack webhooks. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Set up Prometheus + Grafana with Docker Compose. Configure Prometheus to scrape metrics from: (1) Node Exporter (host metrics: CPU, memory, disk), (2) PostgreSQL Exporter (database metrics: connections, query time, table sizes). Verify metrics appear in Prometheus UI. Write basic PromQL queries. |
| **Hour 6** | 60 min | **Hands-on:** Build Grafana dashboards. Create dashboards for: (1) Infrastructure: CPU, memory, disk usage time series, (2) Database: active connections, query latency percentiles, cache hit ratio, (3) Data pipeline: custom metrics panel (placeholder for pipeline-specific metrics). Add variables for filtering (environment, host). Set auto-refresh to 30 seconds. |
| **Hour 7** | 60 min | **Hands-on:** Alerting setup. In Grafana: create alert rules for: (1) CPU > 80% for 5 minutes, (2) Disk usage > 90%, (3) Database connections > 80% of max. Configure alert notification channels (email, Slack webhook or just log). Test alerts by simulating high load (stress test with `stress` command or heavy queries). |
| **Hour 8** | 60 min | **Practice & Review:** Design a comprehensive monitoring plan for a production data platform. Define: (1) Infrastructure metrics to monitor, (2) Pipeline metrics (SLIs), (3) Data quality metrics, (4) SLOs for each critical pipeline, (5) Alerting rules and escalation paths, (6) Dashboard layout. Document the monitoring plan. Clean up all cloud resources (terraform destroy, stop Docker containers). |

### Resources
- 📖 *Site Reliability Engineering* — Google (free online) — Ch. on monitoring and alerting
- 📖 *Observability Engineering* — Charity Majors et al. (O'Reilly)
- 🔗 [Prometheus Documentation](https://prometheus.io/docs/)
- 🔗 [Grafana Documentation](https://grafana.com/docs/)
- 🔗 [Grafana Play](https://play.grafana.org/) — Live demo dashboards
- 🎥 [Prometheus + Grafana Tutorial](https://www.youtube.com/results?search_query=prometheus+grafana+monitoring+tutorial) — YouTube
- 📝 [Awesome Prometheus Alerts](https://awesome-prometheus-alerts.grep.to/) — Pre-built alert rules
- 📝 [SRE Book — Monitoring](https://sre.google/sre-book/monitoring-distributed-systems/)

---

## Weekend — Review & Capstone Mini-Project

### Saturday (4–6 hours) — Build

**Project: Fully Containerized Data Stack with CI/CD and Monitoring**

| Time Block | Activity |
|------------|----------|
| **Hours 1–2** | **Docker Compose stack:** Create a comprehensive `docker-compose.yml` with: Airflow (webserver + scheduler + worker + PostgreSQL + Redis), dbt (dbt Core container), Kafka (single broker + ZooKeeper), Prometheus + Grafana, MinIO (S3-compatible storage). Ensure all services can communicate via Docker networking. |
| **Hours 3–4** | **Pipeline deployment:** Deploy an Airflow DAG that: (1) Extracts data from an API to MinIO, (2) Triggers a dbt run for transformations, (3) Writes results to PostgreSQL, (4) Pushes custom metrics to Prometheus (pipeline duration, record count). Create Grafana dashboards showing pipeline health metrics. |
| **Hours 5–6** | **CI/CD integration:** Create a GitHub Actions workflow that: (1) Lints Python and SQL code, (2) Runs unit tests, (3) Builds all Docker images, (4) Runs integration tests against Docker Compose stack, (5) Tags and pushes images on merge. Write a deployment script that pulls latest images and restarts services. |

### Sunday (3–4 hours) — Document & Review

| Time Block | Activity |
|------------|----------|
| **Hours 1–2** | Create a comprehensive README.md for the project: architecture diagram, setup instructions, deployment guide, monitoring guide, troubleshooting common issues. |
| **Hours 3–4** | Week 6 retrospective. Review: Can you provision infrastructure with Terraform? Deploy on Kubernetes? Set up CI/CD? Build monitoring dashboards? Prepare for Week 7: review data governance concepts, install Great Expectations. |

---

## Week 6 Checklist

- [ ] Understand AWS/GCP/Azure data services and can choose the right service for a use case
- [ ] Can write Terraform configs to provision data infrastructure (S3, IAM, Redshift, Glue)
- [ ] Understand Terraform state management and modules
- [ ] Can write Dockerfiles and Docker Compose for data applications
- [ ] Understand Kubernetes fundamentals: pods, deployments, services, ConfigMaps
- [ ] Can deploy Airflow on Kubernetes using Helm
- [ ] Can design and implement CI/CD pipelines with GitHub Actions
- [ ] Can write unit tests and integration tests for data pipelines
- [ ] Can set up Prometheus + Grafana for infrastructure monitoring
- [ ] Can define SLIs, SLOs, and alerting rules for data pipelines
- [ ] Completed the containerized data stack capstone project

---

## Check capacity during a rolling deployment

An infrastructure change replaces two workers at once. Compare surviving capacity against peak load while replacements start. Assume each healthy worker has already been benchmarked at the target latency.

```python
from math import ceil
workers, peak, per_worker = 8, 650, 100
needed = ceil(peak / per_worker)
print(workers - needed)
print((workers - 2) * per_worker >= peak)
```

```text
1
False
```

## Scenario-Based Interview Questions — Week 6

### Q1. Your Terraform plan shows it wants to destroy and recreate a production RDS database because someone changed the `engine_version` parameter. The database has 500GB of critical data. How do you handle this?

**Answer:** **DO NOT apply the plan.** A destroy-and-recreate on a production database means total data loss.

**Why Terraform wants to recreate:**
Some parameters in AWS RDS are "force new" — changing them requires creating a new resource. `engine_version` major version changes (e.g., PostgreSQL 13 → 16) trigger this.

**Safe handling:**

1. **Check if it's an in-place upgrade:**

   ```hcl
   # Minor version: 13.4 → 13.12 (usually in-place, apply_immediately or maintenance window)
   # Major version: 13.x → 16.x (requires special handling)
   ```

2. **For major version upgrades — use lifecycle rules:**

   ```hcl
   resource "aws_db_instance" "production" {
     engine_version = "16.2"
     
     lifecycle {
       prevent_destroy = true  # Terraform will error instead of destroying
       # Or ignore the change:
       ignore_changes = [engine_version]
     }
   }
   ```

3. **Perform the upgrade outside Terraform:**

   ```bash
   # Use AWS CLI for major version upgrade (in-place, not destroy)
   aws rds modify-db-instance \
     --db-instance-identifier production-db \
     --engine-version 16.2 \
     --allow-major-version-upgrade \
     --apply-immediately
   ```
   Then update the Terraform state: `terraform import aws_db_instance.production production-db`

4. **Pre-upgrade safety:**
   - Take a manual snapshot: `aws rds create-db-snapshot`
   - Test the upgrade on a clone first
   - Schedule during maintenance window

**Key principle:** For stateful resources (databases, S3 buckets with data), always use `lifecycle { prevent_destroy = true }` in Terraform.

---

### Q2. Your team manages infrastructure with Terraform. Two engineers run `terraform apply` at the same time and get a state lock error. One engineer force-unlocks the state. What are the risks?

**Answer:** **Force-unlocking is dangerous** — it can lead to state corruption.

**What happens with concurrent applies:**
- Terraform uses a state lock (e.g., DynamoDB for S3 backend) to prevent concurrent modifications.
- If Engineer A is applying and Engineer B force-unlocks and applies simultaneously:
  - Both read the same state file.
  - Both make changes to infrastructure.
  - The last one to write the state file wins — the other's changes are lost from state (but the resources exist in AWS).
  - **State drift:** Terraform state no longer matches reality.

**Risks of force-unlock:**
1. **Orphaned resources:** Resources created by the first apply exist in AWS but not in Terraform state. You're paying for them but can't manage them.
2. **State corruption:** The state file may contain partial updates.
3. **Next plan shows incorrect changes:** Terraform sees resources it doesn't know about and might try to create duplicates or modify incorrectly.

**Proper handling:**
1. **Wait for the lock to release.** Legitimate applies typically take minutes.
2. **Check who holds the lock:**

   ```bash
   terraform force-unlock <lock-id>  # Only if the holder crashed/died
   ```
3. **Use a CI/CD pipeline for applies** — only one pipeline runs at a time:

   ```yaml
   # GitHub Actions with concurrency control
   concurrency:
     group: terraform-production
     cancel-in-progress: false  # Don't cancel running applies
   ```
4. **State file best practices:**
   - Remote backend with locking (S3 + DynamoDB).
   - Never run `terraform apply` locally for production — always through CI/CD.
   - Enable state file versioning on S3 to recover from corruption.

---

### Q3. Your Docker container for a Spark job uses 8GB of data in memory during processing. You set the container memory limit to 8GB, but the container keeps getting OOM-killed. Why?

**Answer:** The container needs more than just the application memory:

**Memory components in a JVM-based container (Spark):**
- **JVM Heap:** 8GB (your data processing).
- **JVM Metaspace:** ~256MB (class metadata).
- **JVM threads:** Each thread uses ~1MB stack space. 200 threads = 200MB.
- **Off-heap memory:** Spark's off-heap storage, network buffers, Netty.
- **OS overhead:** The container OS (even minimal) uses ~100-200MB.
- **Total needed:** ~10-11GB minimum.

**Container memory limit = 8GB:** The kernel OOM-killer terminates the process when total RSS exceeds 8GB, including all JVM overhead, not just heap.

**Fix:**
```yaml
# Docker / Kubernetes
resources:
  limits:
    memory: "12Gi"   # Container limit (includes all overhead)
  requests:
    memory: "10Gi"   # Minimum guaranteed

# Spark configuration
spark.executor.memory: "8g"           # JVM heap
spark.executor.memoryOverhead: "2g"   # Non-heap (default: max(384MB, 0.1 * executor.memory))
spark.memory.offHeap.size: "1g"       # Off-heap storage
```

**Rule of thumb:** Container memory limit = JVM heap × 1.5 (or heap + memoryOverhead + 1-2GB buffer).

**Kubernetes-specific:**
```yaml
env:
  - name: JAVA_OPTS
    value: "-Xmx8g -Xms8g -XX:MaxMetaspaceSize=512m -XX:+UseG1GC"
```
Set `-Xmx` and `-Xms` equal to avoid heap resizing. Use G1GC for better memory management.

---

### Q4. Your CI/CD pipeline deploys dbt models to production. A junior engineer merges a PR that introduces a breaking change in a critical dbt model. The dashboard goes down. How do you prevent this?

**Answer:**

**Immediate fix:**
```bash
# Revert the PR
git revert <commit-hash>
# Re-run dbt to restore the previous model
dbt run --select broken_model
```

**Prevention — CI/CD guardrails:**

1. **CI pipeline runs dbt on every PR:**

   ```yaml
   # .github/workflows/dbt-ci.yml
   - name: dbt build (dev)
     run: |
       dbt build --select state:modified+ --defer --state prod-artifacts/
       # Only builds modified models + downstream
       # --defer uses production for unmodified upstream models
   ```

2. **Data testing gate:**

   ```yaml
   - name: dbt test
     run: dbt test --select state:modified+
   # PR cannot merge if tests fail
   ```

3. **Row count comparison:**

   ```yaml
   - name: Compare row counts
     run: |
       dbt run-operation compare_row_counts --args '{"model": "fct_revenue"}'
       # Fails if row count drops > 10% vs production
   ```

4. **Required reviewers for critical models:**

   ```yaml
   # CODEOWNERS
   models/gold/fct_revenue.sql @data-platform-leads
   models/gold/fct_* @senior-data-engineers
   ```

5. **Blue-green deployment:**
   - CI builds models in a staging schema.
   - Automated tests validate staging data.
   - If all pass, swap staging → production.
   - If tests fail, staging is discarded — production unchanged.

6. **Rollback mechanism:**

   ```bash
   # Keep previous model versions
   dbt run --select fct_revenue --full-refresh --vars '{"schema_suffix": "_rollback"}'
   # If the new version is bad, swap back
   ```

---

### Q5. You need to deploy Airflow on Kubernetes. The team debates between KubernetesExecutor and CeleryExecutor. When do you use each?

**Answer:**

| Aspect | CeleryExecutor | KubernetesExecutor |
|--------|---------------|-------------------|
| **Task execution** | Workers are long-running pods. Tasks are queued in Redis/RabbitMQ and picked up by workers. | Each task gets its own pod. Pod is created, runs the task, and is destroyed. |
| **Scaling** | Fixed worker pool (scale with KEDA or HPA on queue depth) | Auto-scales — pod per task, scales to zero when idle |
| **Resource utilization** | Workers run 24/7 even when idle. Wasted resources during low-activity periods. | Pay only for task execution time. No idle resources. |
| **Startup latency** | Fast — workers are already running (~0 seconds) | Slower — pod creation + image pull (15-60 seconds per task) |
| **Isolation** | Tasks share worker resources. One heavy task can starve others. | Full isolation — each task has its own CPU/memory limits. |
| **Custom dependencies** | All workers share the same image. Can't have different packages per task. | Each task can use a different Docker image with specific dependencies. |
| **Complexity** | Need Redis/RabbitMQ + worker deployments | Need Kubernetes cluster with proper RBAC + resource quotas |

**My recommendation:**

**Use KubernetesExecutor when:**
- Tasks have varied resource needs (some need 1GB, others need 64GB).
- Tasks need different Python packages or even different languages.
- Cost optimization is critical (scale to zero during nights/weekends).
- Tasks run infrequently (long idle periods between runs).

**Use CeleryExecutor when:**
- Many short tasks (< 30 seconds) — pod startup overhead is unacceptable.
- High task throughput (hundreds of tasks per minute).
- Simpler debugging (long-running workers, easier to inspect).

**Hybrid — CeleryKubernetesExecutor (Airflow 2.7+):**
```python
# Default tasks run on Celery workers (fast)
task_a = PythonOperator(task_id='quick_task', ...)

# Heavy tasks run on Kubernetes pods (isolated)
task_b = PythonOperator(
    task_id='heavy_task',
    executor_config={"KubernetesExecutor": {
        "request_memory": "32Gi",
        "request_cpu": "8",
        "image": "custom-heavy-task:latest"
    }},
)
```

---

### Q6. Your data pipeline runs on AWS. The S3 bucket containing your data lake is in us-east-1, but your Spark cluster is in us-west-2. Data transfer is costing $10,000/month. How do you fix this?

**Answer:** **Cross-region S3 data transfer costs $0.02/GB.** At $10,000/month, you're transferring ~500TB/month across regions.

**Fixes:**

1. **Move compute to the same region as data (best):**

   ```bash
   # Move the Spark/EMR cluster to us-east-1
   # $0 for same-region S3 access
   ```
   This is the simplest and most effective fix. Cross-region data transfer is almost never justified for data pipelines.

2. **If compute MUST stay in us-west-2:**
   - **S3 Cross-Region Replication:** Replicate only the datasets that the west-2 cluster reads:

     ```hcl
     resource "aws_s3_bucket_replication_configuration" "replicate" {
       role = aws_iam_role.replication.arn
       bucket = aws_s3_bucket.source.id
       rule {
         status = "Enabled"
         filter { prefix = "silver/" }  # Only replicate transformed data
         destination { bucket = aws_s3_bucket.west2_replica.arn }
       }
     }
     ```
     You still pay transfer costs for replication, but you control which data is replicated.

   - **Cache frequently accessed data locally:** Use S3 Access Points or EBS-backed cache.

3. **Reduce data volume:**
   - Are you reading 500TB/month? Or reading the same data repeatedly? If repeated reads, cache the data on the cluster's local storage (HDFS/EBS) after the first read.
   - Column pruning: `SELECT col1, col2` instead of `SELECT *` reduces data transferred.
   - Predicate pushdown: filter early to reduce data movement.

4. **Use VPC endpoints:** While this doesn't reduce cross-region costs, it reduces intra-region NAT Gateway costs:

   ```hcl
   resource "aws_vpc_endpoint" "s3" {
     vpc_id = aws_vpc.main.id
     service_name = "com.amazonaws.us-east-1.s3"
     route_table_ids = [aws_route_table.main.id]
   }
   ```

---

### Q7. Your Kubernetes cluster running Airflow workers is autoscaling, but during peak hours (6-8 AM), pods take 5 minutes to become ready because the Docker image is 5GB. How do you speed this up?

**Answer:**

1. **Reduce image size:**

   ```dockerfile
   # Before: 5GB (full Ubuntu + all packages)
   FROM python:3.11-slim  # Start from slim base (~150MB vs ~800MB)
   
   # Install only required packages
   RUN pip install --no-cache-dir apache-airflow==2.8.0 \
       apache-airflow-providers-snowflake \
       dbt-snowflake
   # Don't install development tools, editors, debugging utilities in production images
   
   # Multi-stage build: build dependencies in one stage, copy only runtime to final
   FROM python:3.11-slim AS builder
   RUN pip install --target=/packages apache-airflow==2.8.0
   
   FROM python:3.11-slim
   COPY --from=builder /packages /usr/local/lib/python3.11/site-packages
   ```
   Target: < 1GB image.

2. **Pre-pull images on nodes:**

   ```yaml
   # DaemonSet that pre-pulls the image on all nodes
   apiVersion: apps/v1
   kind: DaemonSet
   metadata:
     name: image-prepuller
   spec:
     template:
       spec:
         initContainers:
           - name: prepull
             image: your-airflow-image:latest
             command: ["sh", "-c", "echo Image pulled"]
   ```

3. **Use ECR/GCR in the same region** as the Kubernetes cluster. Cross-region image pull adds latency.

4. **Image caching on nodes:**

   ```yaml
   # Kubernetes kubelet config
   imageGCHighThresholdPercent: 85
   imageGCLowThresholdPercent: 80
   # Keep images in cache longer before garbage collection
   ```

5. **Scale proactively, not reactively:**

   ```yaml
   # HPA based on scheduled scaling (scale up BEFORE the peak)
   apiVersion: autoscaling/v2
   kind: HorizontalPodAutoscaler
   spec:
     behavior:
       scaleUp:
         stabilizationWindowSeconds: 0  # Scale up immediately
         policies:
           - type: Pods
             value: 10
             periodSeconds: 60  # Add up to 10 pods per minute
   ```
   Or use **KEDA** with cron triggers to pre-scale at 5:45 AM before the 6 AM rush.

---

### Q8. Your team manages 50+ Terraform modules across 10 environments (dev, staging, prod for multiple regions). Terraform plans take 20 minutes and the state file is 200MB. How do you restructure?

**Answer:**

**Problem:** A monolithic Terraform state file with all resources causes:
- Slow plans (Terraform refreshes every resource).
- Blast radius: one bad change can affect everything.
- Lock contention: only one person can plan/apply at a time.

**Solution — Split into smaller, independent state files:**

1. **Split by layer (recommended structure):**

   ```
   terraform/
   ├── networking/        # VPC, subnets, security groups (rarely changes)
   │   ├── main.tf
   │   └── backend.tf    # s3://tf-state/networking/terraform.tfstate
   ├── data-platform/     # EMR, Redshift, S3 buckets
   │   ├── main.tf
   │   └── backend.tf    # s3://tf-state/data-platform/terraform.tfstate
   ├── airflow/           # Airflow EKS, RDS
   │   ├── main.tf
   │   └── backend.tf    # s3://tf-state/airflow/terraform.tfstate
   └── monitoring/        # CloudWatch, Grafana
       ├── main.tf
       └── backend.tf    # s3://tf-state/monitoring/terraform.tfstate
   ```

2. **Cross-module data sharing via `terraform_remote_state` or outputs:**

   ```hcl
   # In airflow/main.tf: read networking outputs
   data "terraform_remote_state" "networking" {
     backend = "s3"
     config = {
       bucket = "tf-state"
       key    = "networking/terraform.tfstate"
     }
   }
   
   resource "aws_eks_cluster" "airflow" {
     vpc_config {
       subnet_ids = data.terraform_remote_state.networking.outputs.private_subnets
     }
   }
   ```

3. **Use Terragrunt for DRY multi-environment management:**

   ```
   environments/
   ├── terragrunt.hcl       # Common config
   ├── dev/
   │   ├── terragrunt.hcl   # env = "dev"
   │   └── data-platform/
   │       └── terragrunt.hcl
   ├── staging/
   │   └── data-platform/
   │       └── terragrunt.hcl
   └── prod/
       └── data-platform/
           └── terragrunt.hcl
   ```

4. **Benefits:**
   - Plans go from 20 minutes → 2 minutes (smaller state).
   - Independent deploys: update Airflow without touching networking.
   - Reduced blast radius: a mistake in monitoring doesn't affect the data platform.
   - Parallel work: different engineers can apply different modules simultaneously.

---

### Q9. Your production database runs on RDS. You need to perform a schema migration that adds an index to a 500GB table. The migration might lock the table. How do you do this safely?

**Answer:**

**The risk:** `CREATE INDEX` on a large table can take hours and lock the table (blocking writes) in some databases.

**PostgreSQL solution — `CREATE INDEX CONCURRENTLY`:**
```sql
-- This does NOT lock the table for writes
CREATE INDEX CONCURRENTLY idx_orders_customer ON orders (customer_id);
```
- Builds the index without holding an exclusive lock.
- Allows reads AND writes during index creation.
- Takes ~2x longer than a regular `CREATE INDEX`, but zero downtime.
- **Caveat:** Cannot run inside a transaction. If it fails, you get an invalid index that must be dropped and retried.

**For other DDL operations:**
```sql
-- Adding a column with default (PostgreSQL 11+): instant, no lock
ALTER TABLE orders ADD COLUMN new_col INT DEFAULT 0;

-- Adding a NOT NULL constraint: requires table scan but no exclusive lock
ALTER TABLE orders ALTER COLUMN new_col SET NOT NULL;
-- This scans the table to verify. Use: SET lock_timeout = '5s'; to avoid blocking if locks are held.
```

**Safe migration process:**

1. **Test on a staging copy first:**

   ```bash
   # Restore production snapshot to staging
   aws rds restore-db-instance-from-db-snapshot --db-instance-identifier staging-test
   # Run the migration on staging, time it
   ```

2. **Set timeouts to prevent blocking:**

   ```sql
   SET lock_timeout = '10s';        -- Abort if can't acquire lock in 10 seconds
   SET statement_timeout = '7200s';  -- Abort if takes > 2 hours
   ```

3. **Run during low-traffic period** (if possible).

4. **Monitor during migration:**

   ```sql
   SELECT * FROM pg_stat_progress_create_index;  -- PostgreSQL 12+
   -- Shows: blocks_done, blocks_total, phase
   ```

5. **Use a migration tool (Flyway/Alembic/gh-ost):**
   For MySQL, use `gh-ost` (GitHub's Online Schema Change) — creates a shadow table, copies data, swaps atomically. Zero locks.

---

### Q10. Your monitoring shows that your Airflow metadata database (PostgreSQL on RDS) CPU is at 95% and the Airflow UI is unresponsive. What's causing this and how do you fix it?

**Answer:**

**Common causes:**

1. **XCom bloat:** Tasks pushing large data through XComs. The `xcom` table has grown to tens of GBs.

   ```sql
   SELECT pg_size_pretty(pg_total_relation_size('xcom'));
   -- If > 1GB, it's a problem
   ```

2. **Task instance history:** Millions of rows in `task_instance` and `dag_run` tables from years of history.

   ```sql
   SELECT COUNT(*) FROM task_instance;  -- If > 10M, needs cleanup
   ```

3. **Frequent scheduler queries:** The scheduler polls the database every second. With 500+ DAGs, this generates thousands of queries per minute.

4. **Missing database indexes** or table bloat.

**Fixes:**

1. **Clean up old metadata:**

   ```bash
   # Airflow CLI — delete old DAG runs and task instances
   airflow db clean --clean-before-timestamp "2023-01-01" --yes
   ```

2. **Clean XCom table:**

   ```sql
   DELETE FROM xcom WHERE timestamp < NOW() - INTERVAL '7 days';
   VACUUM xcom;
   ```

3. **Scale the RDS instance:** Upgrade from `db.t3.medium` to `db.r6g.large` (more CPU/memory).

4. **Tune PostgreSQL for Airflow:**

   ```
   shared_buffers = 25% of RAM
   effective_cache_size = 75% of RAM
   work_mem = 64MB
   max_connections = 200
   ```

5. **Reduce scheduler pressure:**

   ```ini
   # airflow.cfg
   scheduler_heartbeat_sec = 10        # Reduce heartbeat frequency
   min_file_process_interval = 60      # Don't re-parse DAG files every second
   dag_dir_list_interval = 300         # Scan for new DAG files every 5 minutes
   ```

6. **Use a read replica** for the Airflow UI (reads) while the primary handles scheduler writes.

---

### Q11. You're setting up a CI/CD pipeline for your data platform. A commit to the `main` branch should automatically deploy dbt models, Airflow DAGs, and Terraform infrastructure changes. How do you structure this?

**Answer:**

```yaml
# .github/workflows/deploy.yml
name: Data Platform Deploy

on:
  push:
    branches: [main]

jobs:
  # Stage 1: Detect what changed
  detect-changes:
    runs-on: ubuntu-latest
    outputs:
      terraform: ${{ steps.filter.outputs.terraform }}
      dbt: ${{ steps.filter.outputs.dbt }}
      airflow: ${{ steps.filter.outputs.airflow }}
    steps:
      - uses: dorny/paths-filter@v2
        id: filter
        with:
          filters: |
            terraform: 'terraform/**'
            dbt: 'dbt/**'
            airflow: 'airflow/dags/**'

  # Stage 2: Infrastructure first (if changed)
  deploy-terraform:
    needs: detect-changes
    if: needs.detect-changes.outputs.terraform == 'true'
    runs-on: ubuntu-latest
    environment: production  # Requires approval
    steps:
      - run: |
          cd terraform
          terraform init
          terraform plan -out=tfplan
          terraform apply tfplan

  # Stage 3: dbt models (after infrastructure)
  deploy-dbt:
    needs: [detect-changes, deploy-terraform]
    if: always() && needs.detect-changes.outputs.dbt == 'true'
    runs-on: ubuntu-latest
    steps:
      - run: |
          cd dbt
          dbt deps
          dbt run --select state:modified+ --defer --state prod-artifacts/
          dbt test --select state:modified+
          # Upload artifacts for next run's comparison
          aws s3 cp target/manifest.json s3://artifacts/dbt/prod-artifacts/

  # Stage 4: Airflow DAGs (sync to DAGs bucket)
  deploy-airflow:
    needs: [detect-changes, deploy-terraform]
    if: always() && needs.detect-changes.outputs.airflow == 'true'
    runs-on: ubuntu-latest
    steps:
      - run: |
          # Lint DAGs first
          python -m py_compile airflow/dags/*.py
          # Sync to S3 (MWAA reads DAGs from S3)
          aws s3 sync airflow/dags/ s3://airflow-dags-bucket/dags/ --delete
```

**Key principles:**
1. **Deploy order:** Infrastructure → dbt → Airflow (dependencies flow this way).
2. **Only deploy what changed:** Path filters prevent unnecessary deployments.
3. **Approval gates:** Terraform changes require manual approval (`environment: production`).
4. **Rollback:** Revert the Git commit → re-run pipeline → deploys the previous version.

---

### Q12. Your data pipeline writes to S3, and you discover that anyone in the company can read any file in the data lake bucket. How do you implement proper access control?

**Answer:**

**Current state (insecure):** One S3 bucket with a broad IAM policy granting `s3:GetObject` to all employees.

**Layered access control:**

1. **Bucket policy (deny by default):**

   ```json
   {
     "Effect": "Deny",
     "Principal": "*",
     "Action": "s3:*",
     "Resource": "arn:aws:s3:::data-lake/*",
     "Condition": {
       "StringNotEquals": {
         "aws:PrincipalTag/team": ["data-platform"]
       }
     }
   }
   ```

2. **IAM policies per team/role:**

   ```hcl
   # Terraform: Analytics team can read Silver/Gold, not Bronze
   resource "aws_iam_policy" "analytics_read" {
     policy = jsonencode({
       Statement = [{
         Effect   = "Allow"
         Action   = ["s3:GetObject", "s3:ListBucket"]
         Resource = [
           "arn:aws:s3:::data-lake/silver/*",
           "arn:aws:s3:::data-lake/gold/*"
         ]
       }]
     })
   }
   
   # ETL service role can read/write Bronze and Silver
   resource "aws_iam_policy" "etl_write" {
     policy = jsonencode({
       Statement = [{
         Effect   = "Allow"
         Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
         Resource = [
           "arn:aws:s3:::data-lake/bronze/*",
           "arn:aws:s3:::data-lake/silver/*"
         ]
       }]
     })
   }
   ```

3. **S3 Access Points (simplified per-team access):**

   ```hcl
   resource "aws_s3_access_point" "analytics" {
     bucket = aws_s3_bucket.data_lake.id
     name   = "analytics-access"
     policy = jsonencode({
       Statement = [{
         Effect    = "Allow"
         Principal = { AWS = aws_iam_role.analytics.arn }
         Action    = "s3:GetObject"
         Resource  = "arn:aws:s3:us-east-1:${account_id}:accesspoint/analytics-access/object/gold/*"
       }]
     })
   }
   ```

4. **Column-level security (for PII):**
   - Encrypt PII columns at rest with team-specific KMS keys.
   - Only the data governance team has access to the PII decryption key.
   - Or use Lake Formation (AWS) for column-level and row-level permissions.

5. **Audit:** Enable S3 server access logging and CloudTrail data events to track who accesses what.

---

### Q13. You need to set up monitoring and alerting for a data pipeline that runs on Airflow + Snowflake + S3. What metrics do you track and what are the alert thresholds?

**Answer:**

**Pipeline Health Metrics:**

| Layer | Metric | Alert Threshold |
|-------|--------|----------------|
| **Airflow** | DAG success rate | < 95% over 1 hour |
| **Airflow** | Task duration (p95) | > 2x historical average |
| **Airflow** | Scheduler heartbeat | Missing for > 5 minutes |
| **Airflow** | Task queue depth | > 100 tasks queued for > 10 minutes |
| **Snowflake** | Warehouse queue time | > 30 seconds (query queuing) |
| **Snowflake** | Failed queries rate | > 5% in 15 minutes |
| **Snowflake** | Credit consumption | > daily budget |
| **S3** | Data freshness | No new files in expected path for > 2 hours |
| **S3** | File count anomaly | < 50% or > 200% of expected daily file count |
| **Data Quality** | Row count variance | > 20% change from previous day |
| **Data Quality** | Null rate | > 5% in critical columns |
| **Data Quality** | Reconciliation | Source vs. warehouse difference > 0.1% |

**Implementation:**

1. **Airflow metrics → Prometheus + Grafana:**

   ```python
   # airflow.cfg
   [metrics]
   statsd_on = True
   statsd_host = prometheus-statsd-exporter
   statsd_port = 9125
   ```

2. **Custom data quality alerts (Airflow callback):**

   ```python
   def data_quality_check(context):
       result = run_query("""
           SELECT COUNT(*) as cnt, 
                  SUM(CASE WHEN amount IS NULL THEN 1 ELSE 0 END) as nulls
           FROM gold.fct_orders WHERE date = CURRENT_DATE
       """)
       if result['nulls'] / result['cnt'] > 0.05:
           send_pagerduty_alert("High null rate in fct_orders")
       if result['cnt'] < get_yesterday_count() * 0.8:
           send_slack_alert("Row count dropped >20% in fct_orders")
   ```

3. **Snowflake monitoring:**

   ```sql
   -- Create a scheduled task to check warehouse queuing
   CREATE TASK monitor_warehouse_queuing
   WAREHOUSE = monitoring_wh
   SCHEDULE = 'USING CRON */5 * * * * UTC'
   AS
   SELECT warehouse_name, AVG(queued_provisioning_time) AS avg_queue_time
   FROM TABLE(information_schema.warehouse_load_history(date_range_start => DATEADD(minute, -5, CURRENT_TIMESTAMP)))
   GROUP BY 1 HAVING avg_queue_time > 30;
   ```

---

### Q14. Your data team uses Docker Compose for local development (Airflow + PostgreSQL + Redis). It works locally but fails in the Kubernetes staging environment. How do you ensure parity between local and staging?

**Answer:**

**Common parity issues:**

| Local (Docker Compose) | Staging (Kubernetes) | Problem |
|------------------------|---------------------|---------|
| `localhost:5432` | `postgres-service:5432` | Hardcoded hostnames |
| `.env` file | Kubernetes Secrets | Different config mechanism |
| Bind mounts (`./dags:/opt/airflow/dags`) | ConfigMap or S3 sync | Different DAG delivery |
| `docker-compose.yml` resources | K8s resource limits | Different resource constraints |
| Single-node networking | Pod-to-pod networking | DNS resolution differences |

**Solutions:**

1. **Environment variables for all configuration:**

   ```python
   # Never hardcode hostnames or credentials
   POSTGRES_HOST = os.environ.get("POSTGRES_HOST", "localhost")
   POSTGRES_PORT = os.environ.get("POSTGRES_PORT", "5432")
   ```

2. **Use Helm charts that mirror Docker Compose:**

   ```yaml
   # values-local.yaml
   postgresql:
     host: localhost
     port: 5432
   
   # values-staging.yaml
   postgresql:
     host: postgres-service.data.svc.cluster.local
     port: 5432
   ```

3. **Test containers for integration tests:**

   ```python
   # Use testcontainers to run the same services in CI
   from testcontainers.postgres import PostgresContainer
   
   with PostgresContainer("postgres:15") as pg:
       connection_url = pg.get_connection_url()
       run_integration_tests(connection_url)
   ```

4. **Use Tilt or Skaffold for local Kubernetes development:**

   ```yaml
   # Tiltfile — runs the same K8s manifests locally
   k8s_yaml('k8s/airflow-deployment.yaml')
   docker_build('airflow-image', '.', live_update=[
     sync('./dags', '/opt/airflow/dags'),
   ])
   ```
   Tilt uses the same Kubernetes manifests as staging but with hot-reload for development.

5. **Shared configuration layer:**
   - Store all configuration in a shared format (YAML/JSON).
   - Docker Compose reads it: `env_file: ./config/shared.env`
   - Kubernetes reads it: `kubectl create configmap --from-env-file=./config/shared.env`

---

### Q15. Your Spark cluster on Kubernetes keeps evicting pods due to memory pressure on the nodes. How do you diagnose and fix this?

**Answer:**

**Diagnosis:**
```bash
# Check which pods were evicted and why
kubectl get pods --field-selector=status.phase=Failed -o wide
kubectl describe pod <evicted-pod> | grep -A 5 "Status:"
# Look for: "The node was low on resource: memory"

# Check node memory pressure
kubectl top nodes
kubectl describe node <node-name> | grep -A 5 "Conditions:"
# Look for: MemoryPressure = True
```

**Root causes and fixes:**

1. **Spark executors requesting less memory than they use:**

   ```yaml
   # Executor pod template
   resources:
     requests:
       memory: "8Gi"   # Kubernetes schedules based on this
     limits:
       memory: "12Gi"  # OOM-kill above this
   ```
   If Spark uses 10GB but requests only 8GB, the node is overcommitted.

   **Fix:** Set `spark.executor.memoryOverhead` properly:

   ```python
   spark.conf.set("spark.executor.memory", "8g")
   spark.conf.set("spark.executor.memoryOverhead", "4g")  # Total: 12GB
   # Kubernetes resource request should be 12Gi
   ```

2. **Too many pods scheduled on a node:**

   ```yaml
   # Limit pods per node
   apiVersion: v1
   kind: Pod
   spec:
     affinity:
       podAntiAffinity:
         preferredDuringSchedulingIgnoredDuringExecution:
           - weight: 100
             podAffinityTerm:
               topologyKey: "kubernetes.io/hostname"
   ```

3. **Node right-sizing:**

   ```bash
   # Use larger nodes (fewer, bigger)
   # Instead of: 20 nodes × 16GB = 320GB total, many context switches
   # Use: 10 nodes × 32GB = 320GB total, more headroom per node
   ```

4. **Resource quotas per namespace:**

   ```yaml
   apiVersion: v1
   kind: ResourceQuota
   metadata:
     name: spark-quota
   spec:
     hard:
       requests.memory: "200Gi"
       limits.memory: "300Gi"
       pods: "50"
   ```

5. **Priority classes:** Give Spark executors lower priority than Airflow workers so executors are evicted first, not the scheduler:

   ```yaml
   apiVersion: scheduling.k8s.io/v1
   kind: PriorityClass
   metadata:
     name: spark-executor
   value: 100  # Lower than airflow-worker (value: 1000)
   ```

---

### Q16. Your team wants to implement infrastructure-as-code for the entire data platform but has 100+ existing resources created manually through the AWS console. How do you migrate?

**Answer:**

**Phase 1 — Import existing resources into Terraform state:**

1. **Discovery — catalog existing resources:**

   ```bash
   # Use AWS CLI to list resources
   aws rds describe-db-instances --query 'DBInstances[].DBInstanceIdentifier'
   aws s3api list-buckets --query 'Buckets[].Name'
   aws emr list-clusters --active --query 'Clusters[].[Id,Name]'
   ```

2. **Write Terraform configs matching existing resources:**

   ```hcl
   resource "aws_s3_bucket" "data_lake" {
     bucket = "company-data-lake-prod"  # Match existing bucket name
   }
   ```

3. **Import into state:**

   ```bash
   terraform import aws_s3_bucket.data_lake company-data-lake-prod
   terraform import aws_db_instance.airflow_metadata airflow-metadata-prod
   terraform import aws_iam_role.etl_role arn:aws:iam::123456789:role/etl-role
   ```

4. **Validate:** `terraform plan` should show **no changes** after import. If it shows diffs, update the Terraform config to match the existing resource exactly.

**Phase 2 — Use import tools for bulk migration:**

```bash
# Terraformer (auto-generates TF configs from existing AWS resources)
terraformer import aws --resources=s3,rds,iam --regions=us-east-1

# Or use AWS Cloud Control API with Terraform
# Generates HCL code for existing resources
```

**Phase 3 — Gradual adoption:**
- Don't import everything at once. Start with stateless resources (IAM, S3 buckets).
- Import stateful resources (RDS, EMR) last — these are highest risk.
- Add `lifecycle { prevent_destroy = true }` to all stateful resources.
- Test every import with `terraform plan` before applying.

**Phase 4 — Prevent manual changes:**
- Remove console write access from non-admin users.
- Use AWS Config rules to detect non-Terraform changes (drift detection).
- CI/CD pipeline is the only way to make infrastructure changes.

---

### Q17. Your data pipeline SLA states that dashboards must be updated by 8 AM daily. The pipeline starts at 2 AM and usually finishes by 6 AM. One morning it hasn't finished by 7:30 AM. What's your incident response process?

**Answer:**

**7:30 AM — SLA at risk (30 minutes until deadline):**

1. **Triage (5 minutes):**

   ```bash
   # Check Airflow — which task is running/failed?
   airflow tasks list daily_pipeline --state running
   airflow tasks list daily_pipeline --state failed
   
   # Check the specific task logs
   airflow tasks logs daily_pipeline slow_task 2024-03-15
   ```

2. **Identify the bottleneck:**
   - **Task failed and retrying?** Check error logs. Common: source API down, Snowflake query timeout, network issue.
   - **Task running but slow?** Check Snowflake query history — is the warehouse queued? Is a query scanning more data than expected?
   - **Upstream data late?** Check if source data has arrived in S3.

3. **Immediate actions (by 7:45 AM):**

   ```
   If task failed → manual retry: airflow tasks run daily_pipeline failed_task 2024-03-15
   If Snowflake slow → scale warehouse: ALTER WAREHOUSE dbt_wh SET SIZE = 'XLARGE'
   If source data missing → skip and mark dashboard as partial data
   ```

4. **Communicate (by 7:50 AM):**
   - Slack #data-alerts: "Dashboard may be delayed 30-60 minutes. Investigating. Will update by 8:30."
   - If SLA will be missed, notify stakeholders proactively — don't let them discover it.

5. **Post-incident (same day):**
   - Document: What happened? What was the root cause? How was it resolved?
   - Prevent recurrence: Add buffer time to the pipeline schedule (start at 1 AM instead of 2 AM). Add alerting at 6 AM (1 hour before SLA) if the pipeline hasn't reached the 80% completion milestone.

**SLA monitoring setup:**
```python
# Airflow SLA monitoring
dag = DAG('daily_pipeline', 
          schedule='0 2 * * *',
          sla_miss_callback=pagerduty_alert)

critical_task = PythonOperator(
    task_id='load_dashboard',
    sla=timedelta(hours=6),  # Must complete within 6 hours (by 8 AM)
)
```

---

### Q18. Your data lake on S3 has no encryption. The security team mandates encryption at rest and in transit. How do you implement this without downtime?

**Answer:**

**Encryption at rest:**

1. **Enable default encryption on the bucket (instant, no re-encryption needed for new objects):**

   ```hcl
   resource "aws_s3_bucket_server_side_encryption_configuration" "data_lake" {
     bucket = aws_s3_bucket.data_lake.id
     rule {
       apply_server_side_encryption_by_default {
         sse_algorithm     = "aws:kms"
         kms_master_key_id = aws_kms_key.data_lake_key.arn
       }
       bucket_key_enabled = true  # Reduces KMS API calls by 99%
     }
   }
   ```
   New objects are automatically encrypted. Existing objects remain unencrypted.

2. **Encrypt existing objects (background job):**

   ```bash
   # S3 Batch Operations to re-encrypt existing objects
   aws s3api create-job \
     --account-id 123456789 \
     --operation '{"S3PutObjectCopy":{"TargetResource":"arn:aws:s3:::data-lake","SSEAwsKmsKeyId":"arn:aws:kms:..."}}' \
     --manifest '{"Spec":{"Format":"S3InventoryReport_CSV_20211130"},"Location":{"ObjectArn":"arn:aws:s3:::inventory/data-lake/..."}}'
   ```
   This copies each object to itself with encryption — no downtime, no data movement outside S3.

3. **Deny unencrypted uploads (enforce going forward):**

   ```json
   {
     "Effect": "Deny",
     "Principal": "*",
     "Action": "s3:PutObject",
     "Resource": "arn:aws:s3:::data-lake/*",
     "Condition": {
       "StringNotEquals": {
         "s3:x-amz-server-side-encryption": "aws:kms"
       }
     }
   }
   ```

**Encryption in transit:**

4. **Enforce HTTPS (deny HTTP):**

   ```json
   {
     "Effect": "Deny",
     "Principal": "*",
     "Action": "s3:*",
     "Resource": "arn:aws:s3:::data-lake/*",
     "Condition": {
       "Bool": {"aws:SecureTransport": "false"}
     }
   }
   ```

5. **TLS for all client connections:**
   - Spark to S3: `spark.hadoop.fs.s3a.connection.ssl.enabled = true` (default).
   - Ensure VPC endpoints use HTTPS.

---

### Q19. You need to define SLIs, SLOs, and error budgets for your data pipeline. What metrics do you choose?

**Answer:**

**SLI (Service Level Indicator) — what you measure:**

| SLI | Measurement | How to collect |
|-----|-------------|----------------|
| **Freshness** | Time since last successful pipeline completion | `CURRENT_TIMESTAMP - MAX(pipeline_completion_time)` |
| **Completeness** | % of expected records present | `warehouse_count / source_count * 100` |
| **Correctness** | % of records passing data quality tests | `passed_tests / total_tests * 100` |
| **Availability** | % of time the data platform is queryable | Uptime monitoring on Snowflake/BigQuery endpoint |

**SLO (Service Level Objective) — your target:**

| SLO | Target | Measurement Window |
|-----|--------|-------------------|
| Freshness | Dashboards updated by 8 AM, 98% of days | 30-day rolling |
| Completeness | ≥ 99.5% of source records present | Per pipeline run |
| Correctness | ≥ 99.9% of records pass quality checks | Per pipeline run |
| Availability | 99.5% uptime | 30-day rolling |

**Error Budget:**
- Freshness SLO = 98% → Error budget = 2% → 0.6 days/month (about 15 hours/month where dashboard can be late).
- If error budget is exhausted (3+ late days this month), **freeze feature work** and focus on reliability:
  - Prioritize pipeline hardening, monitoring improvements, retry logic.
  - No new dbt models until the pipeline is stabilized.

**Implementation:**
```python
# Track SLIs in a metrics table
CREATE TABLE data_platform_slis (
    date DATE,
    sli_name VARCHAR,
    sli_value DECIMAL(5,2),  -- Percentage
    slo_target DECIMAL(5,2),
    within_slo BOOLEAN,
    error_budget_remaining DECIMAL(5,2)
);

# Airflow task to compute SLIs daily
@task
def compute_slis():
    freshness = check_freshness()  # Was dashboard updated by 8 AM?
    completeness = check_completeness()  # Source vs warehouse count
    correctness = check_correctness()  # dbt test pass rate
    
    insert_sli('freshness', freshness)
    insert_sli('completeness', completeness)
    insert_sli('correctness', correctness)
    
    # Compute error budget
    monthly_sli = get_monthly_average('freshness')
    error_budget = (monthly_sli - 98.0) / 2.0 * 100  # % remaining
    if error_budget < 20:
        alert("Error budget nearly exhausted — freeze feature work")
```

---

### Q20. Your company is adopting a multi-cloud strategy (AWS + GCP). The data team needs to run Spark jobs on both clouds. How do you make the Spark code portable?

**Answer:**

**Abstraction layers for portability:**

1. **Storage abstraction (don't hardcode cloud paths):**

   ```python
   # Bad
   df = spark.read.parquet("s3://my-bucket/data/")
   
   # Good — use configuration
   STORAGE_PATH = os.environ.get("DATA_LAKE_PATH")
   # AWS: s3://my-bucket/data/
   # GCP: gs://my-bucket/data/
   df = spark.read.parquet(f"{STORAGE_PATH}/data/")
   ```

2. **Use Delta Lake / Iceberg (cloud-agnostic table format):**

   ```python
   # Works on both S3 and GCS
   df.write.format("delta").save(f"{STORAGE_PATH}/silver/orders")
   ```

3. **Container-based Spark (portable runtime):**

   ```dockerfile
   FROM apache/spark:3.5.0
   COPY requirements.txt .
   RUN pip install -r requirements.txt
   COPY jobs/ /opt/spark/jobs/
   ```
   Same image runs on EKS (AWS) or GKE (GCP).

4. **Terraform modules for cloud-specific infrastructure:**

   ```hcl
   # modules/spark-cluster/aws/main.tf
   resource "aws_emr_cluster" "spark" { ... }
   
   # modules/spark-cluster/gcp/main.tf
   resource "google_dataproc_cluster" "spark" { ... }
   
   # environments/aws/main.tf
   module "spark" { source = "../../modules/spark-cluster/aws" }
   
   # environments/gcp/main.tf
   module "spark" { source = "../../modules/spark-cluster/gcp" }
   ```

5. **Configuration management:**

   ```yaml
   # config/aws.yaml
   storage:
     protocol: s3a
     bucket: data-lake-aws
     endpoint: s3.amazonaws.com
   
   # config/gcp.yaml
   storage:
     protocol: gs
     bucket: data-lake-gcp
     endpoint: storage.googleapis.com
   ```

**Key principle:** Business logic (Spark transformations) is 100% portable. Infrastructure provisioning is cloud-specific but templated. Storage paths and credentials are externalized configuration.

---

### Q21. Your production Kubernetes cluster is running low on persistent volume storage. The Airflow logs and Spark shuffle data are consuming 2TB on EBS. How do you manage this?

**Answer:**

1. **Airflow logs → external storage:**

   ```python
   # airflow.cfg — write logs to S3 instead of local disk
   [logging]
   remote_logging = True
   remote_base_log_folder = s3://airflow-logs/
   remote_log_conn_id = aws_default
   ```
   Delete local logs: they're now in S3. Add S3 lifecycle policy to delete logs > 30 days.

2. **Spark shuffle data → local SSD (ephemeral storage):**

   ```yaml
   # Use instance store (NVMe SSDs) for shuffle, not EBS
   spec:
     containers:
       - name: spark-executor
         volumeMounts:
           - name: spark-local
             mountPath: /tmp/spark
     volumes:
       - name: spark-local
         emptyDir:
           sizeLimit: 200Gi  # Ephemeral, auto-cleaned when pod terminates
   ```
   Shuffle data is temporary — no need for persistent volumes.

3. **PVC cleanup — delete completed job PVCs:**

   ```bash
   # Find and delete PVCs from completed Spark jobs
   kubectl get pvc -l spark-role=executor --field-selector status.phase=Released -o name | xargs kubectl delete
   ```

4. **EBS volume right-sizing:**

   ```yaml
   # Use gp3 instead of gp2 (better price/performance)
   apiVersion: storage.k8s.io/v1
   kind: StorageClass
   metadata:
     name: gp3
   provisioner: ebs.csi.aws.com
   parameters:
     type: gp3
     iops: "3000"
     throughput: "125"
   reclaimPolicy: Delete  # Auto-delete when PVC is deleted
   ```

5. **Log rotation and retention:**

   ```yaml
   # Limit container log size
   containers:
     - name: airflow-worker
       resources:
         limits:
           ephemeral-storage: 10Gi
   ```

---

### Q22. You're designing a disaster recovery plan for your data platform. The primary region is us-east-1. If it goes down, how quickly can you recover?

**Answer:**

**Recovery tiers:**

| Component | RPO (Data Loss) | RTO (Downtime) | Strategy |
|-----------|----------------|----------------|----------|
| **S3 Data Lake** | 0 (no data loss) | < 1 hour | Cross-Region Replication (CRR) to us-west-2 |
| **RDS (Airflow metadata)** | < 5 minutes | < 30 minutes | Cross-region read replica, promote on failover |
| **Snowflake** | 0 | < 15 minutes | Multi-region Snowflake account (Business Critical+) or database replication |
| **Airflow** | N/A (stateless compute) | < 1 hour | Deploy from IaC (Terraform) in DR region |
| **Kafka** | < 1 minute | < 30 minutes | MirrorMaker 2 cross-region replication |

**Implementation:**

1. **S3 Cross-Region Replication:**

   ```hcl
   resource "aws_s3_bucket_replication_configuration" "data_lake_dr" {
     role   = aws_iam_role.replication.arn
     bucket = aws_s3_bucket.data_lake_primary.id
     rule {
       status = "Enabled"
       destination {
         bucket        = aws_s3_bucket.data_lake_dr.arn
         storage_class = "STANDARD_IA"  # Cheaper for DR
       }
     }
   }
   ```

2. **RDS cross-region replica:**

   ```hcl
   resource "aws_db_instance" "airflow_dr" {
     replicate_source_db = aws_db_instance.airflow_primary.arn
     instance_class      = "db.r6g.large"
     availability_zone   = "us-west-2a"
   }
   # On failover: promote to standalone
   # aws rds promote-read-replica --db-instance-identifier airflow-dr
   ```

3. **Terraform DR deployment:**

   ```bash
   # DR runbook — deploy infrastructure in us-west-2
   cd terraform/environments/dr
   terraform init
   terraform apply -var="region=us-west-2" -var="s3_bucket=data-lake-dr"
   ```

4. **Automated failover with Route 53:**

   ```hcl
   resource "aws_route53_health_check" "primary" {
     fqdn = "airflow.primary.company.com"
     type = "HTTPS"
   }
   resource "aws_route53_record" "airflow" {
     type = "A"
     failover_routing_policy {
       type = "PRIMARY"
     }
     health_check_id = aws_route53_health_check.primary.id
   }
   ```

5. **DR testing:** Run a DR drill quarterly — actually failover to us-west-2, run pipelines for 24 hours, verify data integrity, then fail back.

---

### Q23. Your data team uses Jupyter notebooks for exploratory analysis. Notebooks are scattered across local machines, and there's no version control. How do you standardize this?

**Answer:**

1. **Centralized notebook platform:**
   - **Databricks Notebooks:** Built-in versioning, collaboration, Spark integration, scheduled runs.
   - **JupyterHub on Kubernetes:** Self-hosted, team-shared, persistent workspaces.
   - **SageMaker Studio:** AWS-integrated, managed Jupyter.

2. **Version control for notebooks:**

   ```bash
   # Use nbstripout to strip outputs before committing (reduces diff noise)
   pip install nbstripout
   nbstripout --install  # Git filter: auto-strips output on commit
   
   # Or use Jupytext — save notebooks as .py files
   pip install jupytext
   # Notebooks are synced as .py files (clean diffs, code review friendly)
   ```

3. **Standardized project template:**

   ```
   notebooks/
   ├── exploration/          # Exploratory analysis (not production)
   │   └── 2024-03-customer-churn.ipynb
   ├── production/           # Scheduled/productionized notebooks
   │   └── daily_report.ipynb
   ├── templates/
   │   └── analysis_template.ipynb  # Standard imports, connection setup
   └── requirements.txt      # Pinned dependencies
   ```

4. **Environment management:**

   ```dockerfile
   # Standard notebook image
   FROM jupyter/datascience-notebook:latest
   COPY requirements.txt .
   RUN pip install -r requirements.txt
   # Pre-configured connections to Snowflake, S3, etc.
   COPY config/connections.yaml /home/jovyan/.config/
   ```

5. **Notebook review process:**
   - Exploratory notebooks: no review needed (personal workspace).
   - Production notebooks (scheduled, outputting data): requires PR review like any code.
   - Use **Papermill** to parameterize and schedule notebooks:

     ```python
     import papermill as pm
     pm.execute_notebook('daily_report.ipynb', 'output/daily_report_20240315.ipynb',
                        parameters={'date': '2024-03-15'})
     ```

---

### Q24. You discover that your Terraform state file contains database passwords in plaintext. How do you fix this and prevent it in the future?

**Answer:** **Terraform state always contains sensitive values in plaintext.** This is by design — Terraform needs to compare current state with desired state.

**Mitigation (you can't eliminate it, but you can protect the state file):**

1. **Encrypt the state file at rest:**

   ```hcl
   terraform {
     backend "s3" {
       bucket         = "terraform-state"
       key            = "production/terraform.tfstate"
       region         = "us-east-1"
       encrypt        = true                    # SSE-S3 encryption
       kms_key_id     = "arn:aws:kms:..."       # KMS encryption (stronger)
       dynamodb_table = "terraform-locks"
     }
   }
   ```

2. **Restrict access to the state bucket:**

   ```hcl
   resource "aws_s3_bucket_policy" "state_access" {
     bucket = "terraform-state"
     policy = jsonencode({
       Statement = [{
         Effect    = "Allow"
         Principal = { AWS = [aws_iam_role.ci_cd.arn, aws_iam_role.platform_lead.arn] }
         Action    = ["s3:GetObject", "s3:PutObject"]
         Resource  = "arn:aws:s3:::terraform-state/*"
       }]
     })
   }
   ```

3. **Don't put passwords in Terraform at all:**

   ```hcl
   # Bad: password in Terraform (ends up in state)
   resource "aws_db_instance" "prod" {
     password = "my-secret-password"  # IN PLAINTEXT IN STATE
   }
   
   # Better: reference from Secrets Manager
   resource "aws_db_instance" "prod" {
     password = aws_secretsmanager_secret_version.db_password.secret_string
     # Still in state, but at least not in code
   }
   
   # Best: manage password outside Terraform entirely
   resource "aws_db_instance" "prod" {
     # Don't set password here. Set it via AWS CLI after creation.
     lifecycle { ignore_changes = [password] }
   }
   ```

4. **Mark sensitive outputs:**

   ```hcl
   output "db_password" {
     value     = aws_db_instance.prod.password
     sensitive = true  # Hidden in CLI output, but STILL in state file
   }
   ```

5. **Enable state file versioning** (for recovery if state is corrupted or accidentally deleted):

   ```hcl
   resource "aws_s3_bucket_versioning" "state" {
     bucket = "terraform-state"
     versioning_configuration { status = "Enabled" }
   }
   ```

---

### Q25. Your Airflow on MWAA (Managed Airflow) has a 5GB DAG folder limit and your team has 500+ DAG files. How do you manage this?

**Answer:**

1. **Generate DAGs dynamically (reduce file count):**

   ```python
   # Instead of 500 individual DAG files, use a factory pattern
   # dags/dynamic_dag_factory.py
   import yaml
   
   with open('/opt/airflow/dags/config/pipelines.yaml') as f:
       pipelines = yaml.safe_load(f)
   
   for pipeline in pipelines:
       dag = create_dag_from_config(pipeline)
       globals()[pipeline['dag_id']] = dag  # Register in Airflow
   ```
   500 DAG files → 1 factory file + 1 YAML config. Significantly less disk space.

2. **Package shared code as a wheel:**

   ```bash
   # Instead of copying shared Python modules to the DAGs folder:
   cd shared_code/
   python setup.py bdist_wheel
   # Upload wheel to MWAA requirements
   # requirements.txt:
   /opt/airflow/wheels/shared_code-1.0.0-py3-none-any.whl
   ```

3. **Use `.airflowignore` to exclude non-DAG files:**

   ```
   # .airflowignore
   README.md
   tests/
   docs/
   __pycache__/
   *.pyc
   ```

4. **DAG serialization (default in Airflow 2+):**
   Airflow serializes DAGs to the metadata DB. The scheduler reads from DB, not disk. This reduces the impact of large DAG folders on parsing performance.

5. **Archive inactive DAGs:**
   Move DAGs for decommissioned pipelines to an archive folder (outside the DAGs directory). Keep git history for reference.

6. **If exceeding limits:** Split into multiple MWAA environments (dev, staging, production) or migrate to self-managed Airflow on EKS (no folder size limit).

---

### Q26. Your team deploys a new Spark version (3.4 → 3.5) and several jobs start failing. How do you manage Spark version upgrades safely?

**Answer:**

**Pre-upgrade testing:**

1. **Run existing jobs on the new version in parallel:**

   ```bash
   # Create a new EMR cluster with Spark 3.5
   aws emr create-cluster --release-label emr-7.0.0 --applications Name=Spark
   
   # Run the same jobs on both clusters
   # Compare outputs (row counts, checksums, sample data)
   ```

2. **Check the Spark migration guide:**

   ```
   Spark 3.4 → 3.5 breaking changes:
   - spark.sql.legacy.timeParserPolicy default changed
   - Some deprecated APIs removed
   - Behavior change in timestamp parsing
   ```

3. **Pinned dependencies in Docker:**

   ```dockerfile
   # Pin Spark version explicitly
   FROM apache/spark:3.5.1-java17
   # Not: FROM apache/spark:latest
   ```

**Gradual rollout:**

4. **Canary deployment:**

   ```python
   # Run 10% of jobs on Spark 3.5, 90% on Spark 3.4
   # Monitor for failures, performance changes
   if job_name in canary_jobs:
       cluster = "emr-spark-3.5"
   else:
       cluster = "emr-spark-3.4"
   ```

5. **Compatibility mode:**

   ```python
   # Enable legacy behavior during migration
   spark.conf.set("spark.sql.legacy.timeParserPolicy", "LEGACY")
   spark.conf.set("spark.sql.legacy.createHiveTableByDefault", "true")
   # Gradually remove legacy flags after validating job output
   ```

6. **Rollback plan:**
   - Keep the Spark 3.4 cluster running for 2 weeks after migration.
   - If critical jobs fail on 3.5, switch back immediately.
   - Infrastructure-as-code makes rollback trivial: change the EMR release label and redeploy.

---

### Q27. You need to set up log aggregation for your data platform (Airflow, Spark, dbt, Snowflake). How do you centralize and make logs searchable?

**Answer:**

**Architecture: ELK Stack or cloud-native logging:**

```
Airflow logs → Fluentd/Filebeat → Elasticsearch → Kibana dashboard
Spark logs → Fluentd sidecar → Elasticsearch
dbt logs → Airflow task logs (captured by Airflow logging)
Snowflake → Query History API → Custom exporter → Elasticsearch
```

**Implementation:**

1. **Kubernetes logging (Airflow + Spark):**

   ```yaml
   # Fluentd DaemonSet — collects logs from all pods
   apiVersion: apps/v1
   kind: DaemonSet
   metadata:
     name: fluentd
   spec:
     template:
       spec:
         containers:
           - name: fluentd
             image: fluent/fluentd-kubernetes-daemonset:v1.16
             volumeMounts:
               - name: varlog
                 mountPath: /var/log
         volumes:
           - name: varlog
             hostPath:
               path: /var/log
   ```

2. **Structured logging (make logs parseable):**

   ```python
   # Airflow tasks — structured JSON logging
   import structlog
   logger = structlog.get_logger()
   
   logger.info("pipeline_step_completed",
       dag_id="daily_orders",
       task_id="load_silver",
       rows_processed=1500000,
       duration_seconds=120,
       source="postgres_orders"
   )
   ```

3. **Snowflake query logging:**

   ```python
   # Export Snowflake query history to centralized logging
   @task(schedule='*/15 * * * *')
   def export_snowflake_queries():
       queries = snowflake.execute("""
           SELECT query_id, user_name, warehouse_name, 
                  execution_status, total_elapsed_time, bytes_scanned,
                  error_message, start_time
           FROM SNOWFLAKE.ACCOUNT_USAGE.QUERY_HISTORY
           WHERE start_time > DATEADD(minute, -15, CURRENT_TIMESTAMP)
       """)
       send_to_elasticsearch(queries, index="snowflake-queries")
   ```

4. **Kibana dashboards:**
   - Pipeline execution timeline (Airflow DAG runs over time).
   - Error rate by component (Spark vs. dbt vs. Snowflake).
   - Slow query detection (Snowflake queries > 5 minutes).
   - Resource utilization trends.

**Cloud-native alternative:** Use CloudWatch Logs (AWS) or Cloud Logging (GCP) if you're single-cloud. Less setup but vendor lock-in.

---

### Q28. Your company is evaluating managed Airflow services: MWAA (AWS), Cloud Composer (GCP), and Astronomer. What are the trade-offs?

**Answer:**

| Feature | MWAA | Cloud Composer | Astronomer |
|---------|------|---------------|------------|
| **Cloud** | AWS only | GCP only | Multi-cloud (AWS, GCP, Azure) |
| **Airflow version lag** | Often 1-2 versions behind | Often 1-2 versions behind | Latest version quickly |
| **Customization** | Limited (no custom plugins folder, no SSH to workers) | Moderate (can install Python packages, limited OS access) | Full control (your own Kubernetes cluster) |
| **Pricing** | ~$300-500/month base + worker costs | ~$400-600/month base + GKE costs | ~$500-1000/month + infrastructure |
| **Scaling** | Auto-scales workers (limited control) | Auto-scales workers | Full control (KubernetesExecutor) |
| **Networking** | VPC integration, private networking | VPC-native, Private IP | Whatever your K8s supports |
| **Support** | AWS support tier | Google support tier | Dedicated Airflow experts |
| **DAG deployment** | S3 sync (slow, 30-60s lag) | GCS sync | CI/CD, Docker image-based (fast) |
| **Plugins** | requirements.txt only | Python packages + plugins folder | Full Docker customization |

**My recommendation:**

- **AWS-native team, simple needs:** → **MWAA**. Lowest operational overhead, integrates with AWS services.
- **GCP-native team:** → **Cloud Composer**. Best GCP integration.
- **Multi-cloud, advanced needs, strong platform team:** → **Astronomer** (or self-managed Airflow on Kubernetes). Full control, latest features, multi-cloud.
- **Cost-sensitive, small team:** → **MWAA or Cloud Composer**. Managed services reduce operational burden. The $300-500/month base is cheaper than an engineer's time managing Airflow.

---

### Q29. Your data pipeline needs secrets (database passwords, API keys, encryption keys). How do you manage these securely across development, staging, and production?

**Answer:**

**Architecture: Centralized secrets management:**

1. **AWS Secrets Manager (or HashiCorp Vault):**

   ```python
   import boto3
   
   def get_secret(secret_name):
       client = boto3.client('secretsmanager')
       response = client.get_secret_value(SecretId=secret_name)
       return json.loads(response['SecretString'])
   
   # Usage
   db_creds = get_secret(f"data-platform/{ENVIRONMENT}/postgres")
   # Returns: {"host": "...", "port": 5432, "username": "...", "password": "..."}
   ```

2. **Environment-specific secrets (naming convention):**

   ```
   data-platform/dev/postgres
   data-platform/staging/postgres
   data-platform/prod/postgres
   data-platform/prod/snowflake
   data-platform/prod/api-keys/stripe
   ```

3. **Airflow — use Secrets Backend:**

   ```python
   # airflow.cfg
   [secrets]
   backend = airflow.providers.amazon.aws.secrets.secrets_manager.SecretsManagerBackend
   backend_kwargs = {"connections_prefix": "airflow/connections", "variables_prefix": "airflow/variables"}
   ```
   Airflow automatically looks up connections and variables from Secrets Manager.

4. **Kubernetes — External Secrets Operator:**

   ```yaml
   apiVersion: external-secrets.io/v1beta1
   kind: ExternalSecret
   metadata:
     name: db-credentials
   spec:
     refreshInterval: 1h
     secretStoreRef:
       name: aws-secrets-manager
     target:
       name: db-credentials
     data:
       - secretKey: password
         remoteRef:
           key: data-platform/prod/postgres
           property: password
   ```

5. **Security rules:**
   - **Never** store secrets in code, environment files, or Docker images.
   - **Never** log secrets (mask in log output).
   - **Rotate** secrets automatically (Secrets Manager supports auto-rotation for RDS).
   - **Least privilege:** Each service/pipeline only has access to its own secrets.
   - **Audit:** Enable CloudTrail logging on Secrets Manager to track who accessed what.

---

### Q30. Your data engineering team is growing from 3 to 15 engineers. How do you set up the development workflow, code review process, and environment strategy to scale?

**Answer:**

**Development workflow:**

1. **Git branching strategy:**

   ```
   main (production) ← PR with review
   └── feature/add-customer-model ← developer branch
   
   # Convention:
   # feature/ — new models, new pipelines
   # fix/ — bug fixes
   # hotfix/ — urgent production fixes (bypass staging)
   ```

2. **Environment strategy:**

   ```
   Developer → Personal dev schema (Snowflake)
   PR/CI → Ephemeral staging schema (auto-created, auto-destroyed)
   Main branch → Production schema
   ```

   ```yaml
   # dbt profiles.yml
   target: "{{ env_var('DBT_TARGET', 'dev') }}"
   dev:
     schema: "dev_{{ env_var('USER') }}"  # Each developer gets their own schema
   ci:
     schema: "ci_pr_{{ env_var('PR_NUMBER') }}"  # Ephemeral per PR
   prod:
     schema: "production"
   ```

3. **Code review requirements:**

   ```yaml
   # CODEOWNERS
   # Critical models require senior review
   dbt/models/gold/** @senior-data-engineers
   terraform/** @platform-team
   airflow/dags/** @data-engineers
   
   # Branch protection rules:
   # - Require 1 approval for dbt/Airflow changes
   # - Require 2 approvals for Terraform changes
   # - Require CI to pass before merge
   # - No direct pushes to main
   ```

4. **CI/CD pipeline (automated quality gates):**

   ```yaml
   on: pull_request
   jobs:
     lint:
       - sqlfluff lint dbt/models/
       - python -m pylint airflow/dags/
     test:
       - dbt build --select state:modified+ --defer --state prod-artifacts/
       - pytest airflow/tests/
     plan:
       - terraform plan (if terraform files changed)
   ```

5. **Documentation:**
   - `CONTRIBUTING.md` — how to set up local dev, create PRs, naming conventions.
   - dbt docs: `dbt docs generate && dbt docs serve` — auto-generated data dictionary.
   - Runbooks: how to handle common incidents (pipeline failure, data quality alert, rollback).

6. **On-call rotation:** With 15 engineers, establish a weekly rotation. On-call engineer handles production alerts during business hours. Escalation to senior engineers for critical issues.

## Review questions

**1. What rollout is feasible without extra nodes?**

Replace one at a time and wait for readiness. Seven workers meet this simplified demand.

**2. What if one worker is already unhealthy?**

There is no spare capacity at peak. Bring up a replacement before further removals.

**3. What signal should halt the rollout?**

Use sustained end-to-end freshness or error regressions alongside worker health checks.
