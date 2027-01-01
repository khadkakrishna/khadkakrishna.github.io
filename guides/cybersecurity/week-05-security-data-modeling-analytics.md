# Week 5 — Security-Specific Data Modeling & Analytics

> **Phase 2: Data Engineering in Cybersecurity (Weeks 4–6)**  
> **Focus:** Data modeling patterns unique to security, behavioral analytics, threat hunting support, and compliance pipelines  
> **Daily commitment:** 2–3 hours focused study + hands-on practice

---

## Day 21 (Mon) — Security Data Modeling Patterns

### Event-Centric Model

Every security event answers: **Who did What, to What, When, from Where, with What Outcome?**

```
┌─────────────────────────────────────────────────────┐
│                  Security Event                      │
│                                                     │
│  WHO?    → actor (user, service account, process)   │
│  WHAT?   → action (login, execute, access, modify)  │
│  TO WHAT?→ target (file, host, database, URL)       │
│  WHEN?   → timestamp (event time, ingestion time)   │
│  WHERE?  → source (IP, hostname, geo, network zone) │
│  OUTCOME?→ result (success, failure, blocked)       │
│  HOW?    → method (RDP, SSH, API, web)              │
│  CONTEXT?→ enrichment (threat intel, asset, user)   │
└─────────────────────────────────────────────────────┘
```

#### Normalized Event Schema (OCSF-inspired)
```sql
CREATE TABLE security_events (
    -- Identity
    event_id        STRING,
    event_class     STRING,     -- 'authentication', 'network', 'process', 'file'
    event_type      STRING,     -- 'logon', 'connection', 'create', 'modify'
    
    -- Time
    event_time      TIMESTAMP,  -- When it happened (source timestamp)
    ingest_time     TIMESTAMP,  -- When we received it
    
    -- Actor
    actor_user      STRING,
    actor_process   STRING,
    actor_ip        STRING,
    
    -- Target
    target_host     STRING,
    target_ip       STRING,
    target_port     INT,
    target_resource STRING,
    
    -- Outcome
    outcome         STRING,     -- 'success', 'failure', 'blocked'
    severity        INT,        -- 0-10
    
    -- Context
    source_type     STRING,     -- 'windows', 'linux', 'cloud', 'network'
    tenant_id       STRING,
    raw_event       STRING,     -- Original event (for forensics)
    
    -- Enrichment
    geo_country     STRING,
    geo_city        STRING,
    threat_intel    STRUCT<is_malicious BOOLEAN, score INT, feed STRING>,
    asset_info      STRUCT<criticality STRING, owner STRING, department STRING>
)
PARTITIONED BY (tenant_id, date, event_class)
STORED AS PARQUET;
```

### Graph Models for Security

Security is inherently about relationships:

```
User ──authenticates──► Host ──connects──► Server ──queries──► Database
  │                       │                  │
  ├──member_of──► Group   ├──runs──► Process ├──resolves──► Domain
  │                       │                  │
  └──owns──► Device       └──accesses──► File└──serves──► Certificate
```

#### Graph Use Cases

| Use Case | Entities | Relationships | Insight |
|----------|----------|---------------|---------|
| **Lateral movement** | Hosts, Users | Auth connections | Attack path visualization |
| **Attack surface** | External assets, Vulns | Exposed services | Risk prioritization |
| **Identity mapping** | Users, Accounts, Devices | Ownership, access | Privilege analysis |
| **Data flow** | Databases, APIs, Storage | Data transfer | Exfiltration detection |
| **Threat actor** | IPs, Domains, Hashes, TTPs | Infrastructure links | Attribution |

### Time-Series Data for Security Metrics

```sql
CREATE TABLE security_metrics (
    metric_name     STRING,     -- 'failed_logins', 'bytes_out', 'alert_count'
    entity_id       STRING,     -- user, host, or tenant
    entity_type     STRING,     -- 'user', 'host', 'tenant'
    timestamp       TIMESTAMP,
    value           DOUBLE,
    tenant_id       STRING
)
PARTITIONED BY (tenant_id, date, metric_name);
```

### Alert / Incident Data Model

```
Raw Events → Detection Rule → Alert → Investigation → Incident → Response Actions
                                │                        │              │
                                ▼                        ▼              ▼
                          alert_table           incident_table    action_log
                          - alert_id            - incident_id     - action_id
                          - rule_id             - severity        - action_type
                          - severity            - status          - target
                          - evidence_events[]   - alerts[]        - result
                          - assignee            - timeline        - timestamp
                          - status (new/ack/    - root_cause
                            closed)             - impact
                          - classification      - recommendations
                            (TP/FP)
```

### Hands-on Practice
- Design a comprehensive security data model covering:
  - Raw events, normalized events, alerts, incidents, entities
  - Define relationships between models
  - Create sample queries for common use cases

---

## Day 22 (Tue) — Behavioral Analytics & Baselines (UEBA)

### User and Entity Behavior Analytics (UEBA)

**Concept:** Establish what "normal" looks like for each user and entity, then detect deviations.

```
Normal Behavior (Baseline)         vs.        Anomalous Behavior
─────────────────────────                    ─────────────────────
Login 8-9 AM EST                             Login 3 AM EST
From office IP (10.0.0.0/8)                  From foreign IP
Access: CRM, email, Jira                     Access: finance DB, exec files
Data transfer: 50MB/day                      Data transfer: 5GB in 1 hour
Devices: laptop, phone                       Device: unknown VM
```

### Baselining Approach

#### What to Baseline
| Entity | Features | Baseline Window |
|--------|----------|-----------------|
| **User** | Login times, locations, devices, apps accessed | 30 days |
| **Host** | Process list, network connections, data volume | 14 days |
| **Network** | Traffic volume, protocol distribution, connection patterns | 30 days |
| **Service Account** | API calls, destinations, schedule | 14 days |

#### Feature Engineering for User Behavior
```python
# Per-user daily features
user_features = {
    # Temporal
    'login_hour_mean': 8.5,
    'login_hour_std': 1.2,
    'active_hours_per_day': 9,
    'weekend_logins_count': 0,
    
    # Geographic
    'unique_countries': 1,
    'unique_cities': 2,
    'primary_ip_subnet': '10.0.1.0/24',
    
    # Resource access
    'unique_apps_accessed': 12,
    'sensitive_file_access_rate': 0.02,
    'database_query_count_mean': 45,
    
    # Data movement
    'daily_download_bytes_mean': 50_000_000,  # 50MB
    'daily_upload_bytes_mean': 10_000_000,    # 10MB
    'email_attachment_count_mean': 3,
    
    # Device
    'unique_devices': 2,
    'known_device_ids': ['laptop-001', 'phone-001']
}
```

### Anomaly Detection Approaches

#### 1. Statistical Methods
```python
import numpy as np

def z_score_anomaly(value, mean, std, threshold=3):
    """Flag if value is > threshold standard deviations from mean"""
    if std == 0:
        return value != mean
    z = abs(value - mean) / std
    return z > threshold

# Example: Is logging in at 3 AM anomalous?
is_anomalous = z_score_anomaly(
    value=3,        # 3 AM
    mean=8.5,       # Normal login at 8:30 AM
    std=1.2,        # Standard deviation 1.2 hours
    threshold=3
)
# z = |3 - 8.5| / 1.2 = 4.58 → YES, anomalous
```

#### 2. Isolation Forest
```python
from sklearn.ensemble import IsolationForest

# Features: [login_hour, data_volume_mb, unique_apps, unique_locations]
model = IsolationForest(contamination=0.01, random_state=42)
model.fit(training_data)

# Score new events (-1 = anomaly, 1 = normal)
predictions = model.predict(new_events)
anomalies = new_events[predictions == -1]
```

#### 3. Peer Group Analysis
```python
def peer_group_anomaly(user, peer_group, feature, threshold=2):
    """Compare user's behavior to their peer group"""
    peer_values = [get_feature(peer, feature) for peer in peer_group]
    peer_mean = np.mean(peer_values)
    peer_std = np.std(peer_values)
    
    user_value = get_feature(user, feature)
    z = abs(user_value - peer_mean) / peer_std if peer_std > 0 else 0
    
    return z > threshold

# Example: Engineering team averages 50MB/day downloads
# This engineer downloaded 5GB today → anomalous vs. peers
```

### UEBA Pipeline Architecture

```
Auth Logs ──►┐
File Logs ──►├──► Feature     ──► Baseline    ──► Anomaly    ──► Risk
Network   ──►│    Extraction      Computation     Detection      Score
Cloud     ──►┘    (hourly)        (rolling 30d)   (real-time)    Engine
                     │                │               │             │
                     ▼                ▼               ▼             ▼
               Feature Store    Baseline DB     Anomaly Events   User Risk
               (per user/host)  (per entity)    (scored)         Dashboard
```

### Hands-on Practice
- Build a user login baseline pipeline:
  - Compute normal login hours, locations, and devices per user over 30 days
  - Detect anomalies in new login events
  - Calculate a risk score per user

---

## Day 23 (Wed) — Threat Hunting & Ad-hoc Analytics

### What is Threat Hunting?

**Proactive, hypothesis-driven investigation** to find threats that evade automated detection.

```
Hypothesis: "An attacker is using DNS tunneling to exfiltrate data"
    │
    ▼
Data Requirements: DNS query logs (90 days), endpoint data
    │
    ▼
Analysis: Calculate entropy, find beaconing, identify rare domains
    │
    ▼
Result: Found 3 hosts with suspicious DNS patterns → Investigate
    │
    ▼
Outcome: Confirmed compromise → Create detection rule for future
```

### Data Requirements for Hunting

| Requirement | Why | Implementation |
|-------------|-----|----------------|
| **Long retention** | Attacks may be months old | 90-365 day warm/cold storage |
| **Fast ad-hoc queries** | Hunters need interactive exploration | Pre-computed rollups, columnar storage |
| **Diverse data sources** | Attacks span endpoint + network + cloud | Unified schema across sources |
| **Raw data access** | Normalized view may hide details | Preserve raw events alongside normalized |
| **Pivot capability** | Follow the trail: IP → host → user → process | Entity resolution, graph queries |

### Common Threat Hunting Queries

#### 1. Beaconing Detection (C2 Communication)
```sql
-- Find hosts communicating at regular intervals (beaconing)
WITH connection_intervals AS (
    SELECT 
        source_ip,
        destination_ip,
        destination_port,
        event_time,
        event_time - LAG(event_time) OVER (
            PARTITION BY source_ip, destination_ip, destination_port 
            ORDER BY event_time
        ) AS interval_seconds
    FROM network_events
    WHERE date BETWEEN '2024-01-01' AND '2024-01-31'
      AND tenant_id = 'customer_001'
),
beacon_candidates AS (
    SELECT 
        source_ip,
        destination_ip,
        destination_port,
        COUNT(*) as connection_count,
        AVG(interval_seconds) as avg_interval,
        STDDEV(interval_seconds) as std_interval,
        STDDEV(interval_seconds) / AVG(interval_seconds) as jitter_ratio
    FROM connection_intervals
    WHERE interval_seconds IS NOT NULL
    GROUP BY source_ip, destination_ip, destination_port
    HAVING COUNT(*) > 50  -- Enough samples
)
SELECT *
FROM beacon_candidates
WHERE jitter_ratio < 0.1  -- Low jitter = regular intervals = beaconing
ORDER BY connection_count DESC;
```

#### 2. Rare Process Execution (Living off the Land)
```sql
-- Find processes executed on very few hosts (potential attacker tools)
SELECT 
    process_name,
    process_hash,
    COUNT(DISTINCT hostname) as host_count,
    COUNT(*) as execution_count,
    COLLECT_LIST(DISTINCT hostname) as hosts
FROM process_events
WHERE date BETWEEN '2024-01-01' AND '2024-01-31'
  AND tenant_id = 'customer_001'
GROUP BY process_name, process_hash
HAVING COUNT(DISTINCT hostname) <= 3  -- Very rare
  AND COUNT(*) > 5                     -- But executed multiple times
ORDER BY host_count, execution_count DESC;
```

#### 3. Data Exfiltration Detection
```sql
-- Find hosts with unusual outbound data volumes
WITH daily_volumes AS (
    SELECT 
        source_ip,
        DATE(event_time) as day,
        SUM(bytes_sent) as total_bytes_out,
        SUM(bytes_received) as total_bytes_in,
        SUM(bytes_sent) / NULLIF(SUM(bytes_received), 0) as upload_ratio
    FROM network_events
    WHERE date BETWEEN '2024-01-01' AND '2024-01-31'
      AND tenant_id = 'customer_001'
    GROUP BY source_ip, DATE(event_time)
),
baselines AS (
    SELECT 
        source_ip,
        AVG(total_bytes_out) as avg_bytes_out,
        STDDEV(total_bytes_out) as std_bytes_out
    FROM daily_volumes
    GROUP BY source_ip
)
SELECT 
    d.source_ip,
    d.day,
    d.total_bytes_out,
    d.upload_ratio,
    b.avg_bytes_out,
    (d.total_bytes_out - b.avg_bytes_out) / b.std_bytes_out as z_score
FROM daily_volumes d
JOIN baselines b ON d.source_ip = b.source_ip
WHERE (d.total_bytes_out - b.avg_bytes_out) / NULLIF(b.std_bytes_out, 0) > 3
ORDER BY z_score DESC;
```

#### 4. Credential Abuse (Pass-the-Hash, Kerberoasting)
```sql
-- Find users authenticating from unusual hosts
WITH user_host_baseline AS (
    SELECT 
        user_name,
        source_hostname,
        COUNT(*) as auth_count
    FROM auth_events
    WHERE date BETWEEN '2023-12-01' AND '2023-12-31'
      AND outcome = 'success'
      AND tenant_id = 'customer_001'
    GROUP BY user_name, source_hostname
),
recent_auths AS (
    SELECT 
        user_name,
        source_hostname,
        event_time,
        source_ip
    FROM auth_events
    WHERE date BETWEEN '2024-01-01' AND '2024-01-15'
      AND outcome = 'success'
      AND tenant_id = 'customer_001'
)
SELECT r.*
FROM recent_auths r
LEFT JOIN user_host_baseline b 
    ON r.user_name = b.user_name 
    AND r.source_hostname = b.source_hostname
WHERE b.auth_count IS NULL  -- Never seen this user from this host before
ORDER BY r.event_time;
```

### Data Engineering Support for Hunters

| Support | Implementation |
|---------|---------------|
| **Pre-computed rollups** | Daily/weekly aggregations of common metrics per entity |
| **Materialized views** | Pre-joined user+host+network views |
| **Query optimization** | Partitioning, indexing, caching for common patterns |
| **Notebook environment** | Jupyter with Spark/Pandas access to data lake |
| **Search acceleration** | Elasticsearch for keyword search across raw logs |

### Hands-on Practice
- Write 10 threat hunting queries covering:
  - Beaconing detection, DGA domain identification
  - Data exfiltration, credential abuse
  - Living off the land, lateral movement
  - Unusual process execution, privilege escalation
  - DNS tunneling, impossible travel

---

## Day 24 (Thu) — Security Metrics & Executive Reporting

### Operational SOC Metrics

| Metric | Calculation | Pipeline |
|--------|------------|----------|
| **MTTD** | `detection_time - attack_start_time` | Requires incident timeline data |
| **MTTR** | `resolution_time - detection_time` | Ticket system + SIEM correlation |
| **Alert Volume** | `COUNT(alerts) per day` | SIEM alert aggregation |
| **False Positive Rate** | `FP / (FP + TP)` per rule | Analyst feedback data |
| **Escalation Rate** | `L2_alerts / total_alerts` | Alert routing data |
| **Analyst Efficiency** | `alerts_closed / analyst / shift` | Ticket + workforce data |

### Building a Metrics Pipeline

```
SIEM Alerts ──────►┐
Ticket System ────►├──► ETL ──► Metrics DB ──► Dashboard
Detection Rules ──►│    (daily aggregation)     (Grafana/
Analyst Feedback ─►┘                             Tableau)
```

```sql
-- Daily SOC metrics aggregation
CREATE TABLE daily_soc_metrics AS
SELECT 
    DATE(created_at) as metric_date,
    tenant_id,
    
    -- Volume metrics
    COUNT(*) as total_alerts,
    COUNT(CASE WHEN severity = 'critical' THEN 1 END) as critical_alerts,
    
    -- Quality metrics
    COUNT(CASE WHEN classification = 'true_positive' THEN 1 END) as true_positives,
    COUNT(CASE WHEN classification = 'false_positive' THEN 1 END) as false_positives,
    ROUND(
        COUNT(CASE WHEN classification = 'false_positive' THEN 1 END)::DECIMAL / 
        NULLIF(COUNT(CASE WHEN classification IN ('true_positive', 'false_positive') THEN 1 END), 0), 
        3
    ) as false_positive_rate,
    
    -- Response metrics
    AVG(EXTRACT(EPOCH FROM (first_response_at - created_at))) as avg_response_time_sec,
    PERCENTILE_CONT(0.5) WITHIN GROUP (
        ORDER BY EXTRACT(EPOCH FROM (first_response_at - created_at))
    ) as median_response_time_sec,
    PERCENTILE_CONT(0.95) WITHIN GROUP (
        ORDER BY EXTRACT(EPOCH FROM (resolved_at - created_at))
    ) as p95_resolution_time_sec
    
FROM alerts
WHERE DATE(created_at) = CURRENT_DATE - INTERVAL '1 day'
GROUP BY DATE(created_at), tenant_id;
```

### Hands-on Practice
- Build a security metrics dashboard pipeline
- Aggregate alert data into daily/weekly/monthly KPIs
- Create visualizations for SOC manager and CISO audiences

---

## Day 25 (Fri) — Compliance Data Engineering

### Audit Trail Requirements

| Property | Description | Implementation |
|----------|-------------|----------------|
| **Immutability** | Events cannot be modified after writing | Append-only storage, S3 Object Lock |
| **Tamper-evidence** | Detect if events were altered | Hash chaining, digital signatures |
| **Completeness** | No gaps in the audit trail | Sequence numbers, completeness checks |
| **Durability** | Events survive hardware failures | Multi-AZ replication |
| **Accessibility** | Auditors can query within SLA | Indexed, queryable storage |

### Data Retention by Regulation

| Regulation | Retention Period | Data Types |
|-----------|-----------------|------------|
| PCI-DSS | 1 year (90 days immediate access) | Audit trails, access logs |
| HIPAA | 6 years | Access to PHI, security logs |
| SOX | 7 years | Financial audit trails |
| GDPR | "No longer than necessary" | Personal data processing logs |
| FedRAMP | 90 days online, 1 year archive | All security-relevant events |

### GDPR Right to Erasure vs. Security Logs

```
Customer requests deletion
         │
         ▼
┌─────────────────────────────────────────┐
│   Business Data        │  Security Logs │
│   (CRM, transactions)  │  (audit trail) │
│                        │                │
│   ✅ DELETE            │  ✅ PSEUDONYMIZE│
│   (GDPR compliance)   │  (Article 6(1)(f)│
│                        │   legitimate    │
│                        │   interest)     │
└─────────────────────────────────────────┘
```

### Immutable Audit Log Implementation

```python
import hashlib
import json
from datetime import datetime

class ImmutableAuditLog:
    def __init__(self):
        self.previous_hash = "0" * 64  # Genesis hash
    
    def write_event(self, event: dict) -> dict:
        """Write an event with hash chaining for tamper detection"""
        audit_record = {
            "sequence": self.get_next_sequence(),
            "timestamp": datetime.utcnow().isoformat(),
            "event": event,
            "previous_hash": self.previous_hash,
        }
        
        # Hash the record (including previous hash = chain)
        record_bytes = json.dumps(audit_record, sort_keys=True).encode()
        audit_record["hash"] = hashlib.sha256(record_bytes).hexdigest()
        
        # Store (append-only)
        self.store.append(audit_record)
        self.previous_hash = audit_record["hash"]
        
        return audit_record
    
    def verify_integrity(self) -> bool:
        """Verify no records have been tampered with"""
        for i, record in enumerate(self.store):
            # Recompute hash
            hash_to_verify = record.pop("hash")
            record_bytes = json.dumps(record, sort_keys=True).encode()
            computed_hash = hashlib.sha256(record_bytes).hexdigest()
            record["hash"] = hash_to_verify
            
            if computed_hash != hash_to_verify:
                return False  # Tampered!
            
            # Check chain
            if i > 0 and record["previous_hash"] != self.store[i-1]["hash"]:
                return False  # Chain broken!
        
        return True
```

### Hands-on Practice
- Implement an immutable audit log system
- Use append-only storage with hash chaining
- Build a verification tool that checks integrity
- Implement automated retention/expiration policies

---

## Weekend — Review & Mini-Project

### Build a UEBA Pipeline
- Collect auth logs → compute user baselines → detect anomalies → generate alerts
- Include: feature engineering, baseline computation, anomaly scoring
- Document the ML features and detection logic

---

## Compare detection rates at the same grain

One source reports one row per event. A second emits one summary with a count. Counting rows changes the denominator and can reverse comparisons between sources. Aggregate matched and total event counts separately.

```python
windows = [(1, 2), (9, 98)]
print(round(sum(m / n for m, n in windows) / len(windows), 3))
print(sum(m for m, _ in windows) / sum(n for _, n in windows))
```

```text
0.296
0.1
```

## Scenario-Based Interview Questions

### Question 1: Security Data Modeling
**Scenario:** You're designing the data model for a new security analytics platform. The platform needs to support real-time detection (correlating events across hosts), threat hunting (ad-hoc queries across months of data), and compliance reporting (audit trails with retention requirements).

**Question:** Design a data model that efficiently supports all three use cases. What are the trade-offs?

**Expected Answer Points:**
- **Three-layer model:**
  1. **Raw events** — Original unmodified events (compliance, forensics)
     - Schema: semi-structured (JSON), partitioned by date/source
     - Retention: per compliance requirement (1-7 years)
  2. **Normalized events** — OCSF schema, enriched (detection, hunting)
     - Schema: structured (Parquet), partitioned by tenant/date/event_class
     - Retention: 90-365 days in queryable tier
  3. **Aggregated views** — Pre-computed rollups (metrics, reporting)
     - Schema: structured, highly aggregated
     - Retention: indefinite (small data volume)
- **Entity tables** (dimensional):
  - Users (name, department, role, risk score)
  - Hosts (hostname, OS, criticality, owner)
  - Networks (subnet, zone, function)
- **Alert/incident tables** (transactional):
  - Alerts (linked to source events)
  - Incidents (linked to alerts)
  - Response actions (linked to incidents)
- **Trade-offs:**
  - Storing raw + normalized = 2x storage cost but essential for compliance + forensics
  - Pre-computed rollups add latency but enable fast dashboards
  - Wider tables (more columns) = better query flexibility but larger scan size
  - Partition by tenant first = fast per-customer queries but slow cross-tenant analytics

---

### Question 2: UEBA Implementation
**Scenario:** Your security team wants to detect insider threats — employees who may be stealing data before leaving the company. The HR team can share a list of employees who have submitted their resignation (30-day notice period). You have access to all security log data.

**Question:** Design a UEBA pipeline specifically for detecting data theft by departing employees. What behavioral features would you track, and how would you score risk?

**Expected Answer Points:**
- **Feature set for departing employees:**
  - **Data access:** Files accessed per day (vs. baseline), access to unusual directories, access to files outside their role
  - **Data movement:** USB device usage, email attachment size/count, cloud storage uploads (OneDrive, Google Drive, Dropbox), print jobs
  - **System behavior:** After-hours activity, VPN connections from unusual locations, use of archive/compression tools (zip, 7z, tar)
  - **Communication:** Emails to personal accounts, large attachments to external recipients
  - **Anomaly vs. baseline:** Compare current 7-day behavior to their previous 90-day baseline
- **Risk scoring:**

  ```
  risk_score = Σ (feature_anomaly_score × feature_weight)
  
  High weight: USB usage, cloud uploads, emails to personal accounts
  Medium weight: after-hours access, unusual file access
  Low weight: login time changes, device changes
  ```
- **Pipeline:**

  ```
  HR feed (departing employees) → Watch list
  Daily batch job → Compute features for watch list users
  → Compare to baseline → Calculate risk score
  → Score > threshold → Alert to security team
  ```
- **Privacy considerations:** Only monitor after HR notification, document legal basis, limit scope to security-relevant activity

---

### Question 3: Threat Hunting Data Platform
**Scenario:** Your threat hunting team complains that queries take 30+ minutes to run on 90 days of data. They need to pivot quickly: start with an IP, find all connections, identify the host, find all processes on that host, then check which user was logged in. Each pivot requires a separate query.

**Question:** How would you redesign the data platform to support interactive threat hunting with sub-minute query times?

**Expected Answer Points:**
- **Pre-computed entity relationships:**
  - Daily entity graph: IP ↔ Host ↔ User ↔ Process mapping tables
  - Materialized join tables: `host_activity_summary` (daily per host: users, processes, connections)
  - Pre-computed pivot tables: for each entity type, pre-join with related entities
- **Query optimization:**
  - Partition pruning (ensure date + tenant in every query)
  - Columnar storage with min/max statistics (skip irrelevant files)
  - Z-ordering on frequently searched columns (source_ip, user, hostname)
  - Cache frequently accessed recent data (last 7 days) in faster storage
- **Interactive query engine:**
  - Trino/Presto for interactive SQL on Parquet
  - Elasticsearch for keyword search and field-value lookups
  - Materialized views for common pivot patterns
- **Hunting notebook:**
  - Jupyter with pre-built pivot functions

  ```python
  # One function call instead of manual queries
  timeline = hunt.build_entity_timeline(
      entity_type='ip',
      entity_value='10.0.1.50',
      date_range=('2024-01-01', '2024-01-15'),
      include=['auth', 'process', 'network', 'dns']
  )
  ```

---

### Question 4: Compliance Pipeline Design
**Scenario:** Your company must demonstrate PCI-DSS compliance. Auditors need to see: all access to cardholder data environments, all admin activity, all authentication events, and evidence that logs haven't been tampered with. They want reports generated automatically, not manually compiled.

**Question:** Design the automated compliance reporting pipeline.

**Expected Answer Points:**
- **Data collection:**
  - Tag all events related to cardholder data environment (CDE) with `pci_scope: true`
  - Collect: database access logs (CDE databases), admin activity logs, all authentication events, network access to CDE segments
- **Integrity assurance:**
  - S3 Object Lock (WORM) on audit log storage — prevents modification/deletion
  - Hash chaining on ingested events — detect any tampering
  - Separate audit log for the logging infrastructure itself (who accessed logs?)
- **Automated reports (PCI-DSS requirements):**
  | Report | PCI Requirement | Frequency |
  |--------|----------------|-----------|
  | Access to CDE | 10.2 | Daily |
  | Admin actions | 10.2.2 | Daily |
  | Failed authentications | 10.2.4 | Daily |
  | Log integrity verification | 10.5.5 | Weekly |
  | 90-day access review | 10.7 | Quarterly |
- **Pipeline:**

  ```
  CDE logs → Kafka → Normalized storage (immutable) 
  → Daily aggregation job → Report generation → PDF/dashboard
  → Hash verification job (weekly) → Integrity report
  ```
- **Retention:** 1 year minimum, 90 days in immediately accessible storage, remainder in archive

---

### Question 5: Real-Time Anomaly Detection
**Scenario:** Your platform monitors 10,000 hosts across 100 customers. You need to detect anomalous behavior in near-real-time — a host suddenly communicating with 500 unique IPs when it normally talks to 20, or a user downloading 10x their normal volume.

**Question:** Design the real-time anomaly detection pipeline. How do you maintain baselines efficiently at this scale?

**Expected Answer Points:**
- **Baseline computation (batch, daily):**
  - Spark batch job runs nightly
  - For each entity (user, host): compute rolling 30-day statistics
  - Store in a fast key-value store (Redis/DynamoDB) for streaming lookup
  - Metrics: mean, standard deviation, percentiles for key features
- **Real-time scoring (streaming):**
  - Flink streaming job processes events in real-time
  - For each event: lookup entity baseline from Redis
  - Compare current feature values to baseline (z-score)
  - Maintain running counters in Flink state (e.g., unique IPs in last hour)
  - Generate anomaly alerts when score exceeds threshold
- **Scale considerations:**
  - 10,000 hosts × ~100 features = 1M baseline entries → fits in Redis
  - Flink state for running aggregations: keyed by entity, windowed
  - Checkpoint state to RocksDB for fault tolerance
- **Adaptive baselines:**
  - Exclude known anomalous periods from baseline computation
  - Seasonal adjustments: weekday vs. weekend, business hours vs. off-hours
  - Gradual baseline update: if behavior changes legitimately over time, baseline adapts

## Review questions

**1. Which statistic describes a randomly selected event?**

Ten of one hundred events matched. The unweighted mean gives each window equal influence.

**2. How do you handle an empty window?**

Distinguish confirmed zero volume from missing telemetry before computing a rate.

**3. Why retain the original source type?**

It lets you trace a metric change back to a parser or aggregation change.
