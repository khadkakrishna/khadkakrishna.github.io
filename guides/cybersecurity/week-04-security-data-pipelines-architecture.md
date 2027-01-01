# Week 4 — Security Data Pipelines & Architecture

> **Phase 2: Data Engineering in Cybersecurity (Weeks 4–6)**  
> **Focus:** Apply data engineering skills directly to cybersecurity — build the pipelines that power detection, investigation, and response  
> **Daily commitment:** 2–3 hours focused study + hands-on practice

---

## Day 16 (Mon) — Security Data Lake Architecture

### Why Cybersecurity Needs a Data Lakehouse

Security data has unique characteristics that make traditional databases insufficient:

| Characteristic | Challenge | Solution |
|---------------|-----------|----------|
| **Volume** | 1TB–50TB+ per day | Distributed storage (S3/GCS/ADLS) |
| **Variety** | 100+ different log formats | Schema-on-read + normalization layer |
| **Velocity** | Millions of events/second | Streaming ingestion (Kafka) |
| **Retention** | Months to years (compliance) | Tiered storage (hot/warm/cold) |
| **Query patterns** | Both real-time and historical | Lambda/Kappa architecture |
| **Multi-tenancy** | Customer isolation | Partitioning + access control |

### Storage Tiering for Security Data

```
┌──────────────────────────────────────────────────────┐
│                  Security Data Lake                   │
│                                                      │
│  ┌──────────┐  ┌───────────┐  ┌──────────────────┐  │
│  │   HOT    │  │   WARM    │  │      COLD        │  │
│  │ 0-7 days │  │ 7-90 days │  │ 90 days-7 years  │  │
│  │          │  │           │  │                  │  │
│  │Elastic/  │  │ Parquet   │  │ Parquet + Glacier│  │
│  │OpenSearch│  │ on S3     │  │ / Archive tier   │  │
│  │          │  │           │  │                  │  │
│  │Sub-second│  │ Seconds   │  │ Minutes to hours │  │
│  │ queries  │  │ queries   │  │ (restore needed) │  │
│  │          │  │           │  │                  │  │
│  │ $$$$$    │  │ $$$       │  │ $                │  │
│  └──────────┘  └───────────┘  └──────────────────┘  │
└──────────────────────────────────────────────────────┘
```

#### When Each Tier Is Queried
| Tier | Use Case | Typical User |
|------|----------|-------------|
| **Hot** | Active alerts, real-time detection, SOC investigation | SOC Analyst (L1/L2) |
| **Warm** | Threat hunting, trend analysis, incident deep-dive | Threat Hunter, Detection Engineer |
| **Cold** | Compliance audits, historical analysis, legal holds | Compliance Team, Forensics |

### Schema-on-Read vs. Schema-on-Write

| Approach | Description | Pros | Cons |
|----------|-------------|------|------|
| **Schema-on-Write** | Parse and structure data at ingestion | Fast queries, consistent schema | Rigid, can't add new fields easily |
| **Schema-on-Read** | Store raw data, parse at query time | Flexible, preserve all data | Slower queries, inconsistent |
| **Hybrid (Best)** | Store normalized + raw, query normalized | Best of both | Storage cost (2x) |

### Security Data Lakehouse Platforms

| Platform | Architecture | Strengths | Security-Specific Features |
|----------|-------------|-----------|---------------------------|
| **AWS Security Lake** | S3 + OCSF schema | Native AWS, OCSF standard | Built for security data, subscriber model |
| **Snowflake** | Cloud DW | SQL, sharing, marketplace | Cybersecurity workload pricing |
| **Databricks** | Spark + Delta Lake | ML integration, streaming | Unity Catalog for governance |
| **Google Chronicle** | BigQuery backend | Fixed pricing, massive scale | Built as security platform |
| **Elastic** | Lucene-based | Real-time search, ECS schema | Security-specific features |

### AWS Security Lake Architecture

```
Data Sources                    AWS Security Lake              Consumers
┌─────────┐                   ┌────────────────┐             ┌─────────┐
│CloudTrail│──►               │                │             │ Athena  │
├─────────┤    ┌──────────┐   │   S3 Buckets   │   ┌────┐   ├─────────┤
│VPC Flow │──►│ Source    │──►│  (OCSF Schema  │──►│Sub-│──►│SIEM     │
├─────────┤   │Integration│   │   Parquet)     │   │scri│   ├─────────┤
│Route 53 │──►│  Layer    │   │                │   │bers│   │ML/      │
├─────────┤    └──────────┘   │ Partitioned by:│   └────┘   │Analytics│
│3rd Party│──►               │ region/account/ │             └─────────┘
└─────────┘                   │ source/date    │
                              └────────────────┘
```

### Designing a Security Data Lake (Practical)

#### Key Decisions
1. **Schema:** OCSF (emerging standard) or ECS (Elastic ecosystem)?
2. **Storage format:** Parquet (columnar, compressed, excellent for analytics)
3. **Partitioning:** `date/source_type/tenant_id` — enables partition pruning
4. **Compression:** Snappy (fast) or Zstd (better ratio)
5. **File sizing:** 128MB–512MB per file (too many small files = slow queries)
6. **Metadata catalog:** AWS Glue Catalog, Hive Metastore, Unity Catalog

### Hands-on Practice
- Design a security data lake architecture on AWS
- Components: S3 + Glue + Athena + Lake Formation
- Define table schemas for: authentication events, network events, process events
- Implement partitioning and access control policies

---

## Day 17 (Tue) — High-Throughput Ingestion Pipelines

### The Ingestion Challenge

```
Security data characteristics:
- Volume: 10,000 - 1,000,000+ events per second
- Spikes: Attack events can 10x normal volume
- Formats: 50+ different log formats
- Sources: Agents, syslog, APIs, webhooks, file drops
- Requirement: ZERO data loss (missed events = detection gaps)
```

### Kafka for Security Data

#### Topic Design
```
security-events/
├── raw-windows-events        (Sysmon, Security log)
├── raw-network-events        (firewall, DNS, proxy)
├── raw-cloud-events          (CloudTrail, Azure Activity)
├── raw-endpoint-events       (EDR telemetry)
├── raw-identity-events       (AD, Okta, Azure AD)
├── normalized-events         (OCSF schema, all sources)
├── enriched-events           (normalized + context)
├── alerts                    (detection rule matches)
└── dead-letter-queue         (failed processing)
```

#### Partitioning Strategy
| Strategy | Key | Use Case |
|----------|-----|----------|
| **By tenant** | customer_id | Multi-tenant MDR (isolation) |
| **By source type** | source_type | Dedicated processing per type |
| **By severity** | severity | Prioritize critical events |
| **Round-robin** | None | Maximum throughput |

**Recommended for MDR:** Partition by `customer_id` — ensures tenant isolation and parallel processing per customer.

#### Kafka Configuration for Security
```properties
# Retention: Keep raw data for replay/reprocessing
log.retention.hours=168  # 7 days
log.retention.bytes=-1   # No size limit

# Reliability: Don't lose events
acks=all
min.insync.replicas=2
replication.factor=3

# Performance
compression.type=lz4
batch.size=65536
linger.ms=5

# Consumer groups per processing stage
group.id=normalizer-group
group.id=enrichment-group
group.id=detection-group
```

### Ingestion Patterns

| Pattern | How It Works | Pros | Cons |
|---------|-------------|------|------|
| **Push (Agent)** | Agent on endpoint sends data | Real-time, reliable | Agent deployment overhead |
| **Pull (API)** | Poller fetches from API | No agent needed | Latency, API rate limits |
| **Syslog** | Standard log forwarding | Universal support | UDP = unreliable, no auth |
| **Webhook** | Source pushes on event | Real-time, event-driven | Need to handle spikes |
| **File drop** | Batch files dropped to S3/SFTP | Simple | High latency |

### Stream Processing for Security

#### Kafka Streams / Flink / Spark Structured Streaming

```
Raw Events → Parse → Normalize → Enrich → Detect → Store
              │         │           │         │        │
              ▼         ▼           ▼         ▼        ▼
         Structured  Common     Add GeoIP,  Match    Parquet,
         fields     schema     threat intel  rules    ES, etc.
```

#### Flink for Security (Why It's Popular)
- True streaming (event-at-a-time, not micro-batch)
- Exactly-once semantics
- Event time processing (handles late-arriving data)
- Complex Event Processing (CEP) for multi-step attack patterns
- Low latency (milliseconds)

### Backpressure & Reliability

| Challenge | Solution |
|-----------|----------|
| **Producer faster than consumer** | Backpressure: Kafka buffers, consumer auto-scaling |
| **Processing failures** | Dead Letter Queue (DLQ) for failed events |
| **Duplicate events** | Exactly-once semantics OR idempotent consumers |
| **Schema evolution** | Schema Registry with compatibility checks |
| **Spike handling** | Auto-scaling consumer groups, Kafka as buffer |

### Schema Registry for Security Events

```
Producer → Schema Registry → Kafka → Consumer
              │
              ▼
         Validates schema
         Compatibility check
         Version management
```

- Enforce that all events have required fields (timestamp, source, event_type)
- Backward compatibility: new fields are optional, old consumers still work
- Forward compatibility: old events can be read by new consumers

### Hands-on Practice
- Build a Kafka-based ingestion pipeline
- Simulate 10K+ events/sec from multiple sources (Windows, DNS, CloudTrail)
- Implement consumer groups for parallel processing
- Add DLQ for failed events
- Monitor consumer lag and throughput

---

## Day 18 (Wed) — Data Transformation & Enrichment for Security

### Parsing Raw Logs

#### Parsing Approaches
| Method | Use Case | Example |
|--------|----------|---------|
| **Regex** | Unstructured syslog | `(\d+\.\d+\.\d+\.\d+).*Failed password` |
| **Grok** | Standard log patterns | `%{IP:src_ip}.*%{WORD:action}` |
| **JSON parsing** | Structured logs | `json.loads(event)` |
| **Custom parsers** | Proprietary formats | Vendor-specific field extraction |
| **ML-based** | Unknown formats | Drain algorithm for log template discovery |

#### Example: Parsing a Syslog Authentication Event
```python
import re
from datetime import datetime

raw_log = "Jan 15 10:30:00 server01 sshd[12345]: Failed password for admin from 192.168.1.100 port 22 ssh2"

pattern = r'(\w+ \d+ \d+:\d+:\d+) (\S+) (\w+)\[(\d+)\]: (.+)'
match = re.match(pattern, raw_log)

parsed = {
    "timestamp": datetime.strptime(match.group(1), "%b %d %H:%M:%S"),
    "hostname": match.group(2),      # server01
    "service": match.group(3),        # sshd
    "pid": int(match.group(4)),       # 12345
    "message": match.group(5),        # Failed password for admin...
}

# Further extract from message
auth_pattern = r'(Failed|Accepted) password for (\S+) from (\S+) port (\d+)'
auth_match = re.search(auth_pattern, parsed["message"])
parsed["outcome"] = "failure" if auth_match.group(1) == "Failed" else "success"
parsed["user"] = auth_match.group(2)       # admin
parsed["source_ip"] = auth_match.group(3)  # 192.168.1.100
parsed["source_port"] = int(auth_match.group(4))  # 22
```

### Real-Time Enrichment Pipeline

```
┌──────────┐    ┌──────────┐    ┌──────────┐    ┌──────────┐
│  Parsed  │───►│  GeoIP   │───►│  Threat  │───►│  Asset   │
│  Event   │    │  Lookup  │    │  Intel   │    │  Lookup  │
└──────────┘    └──────────┘    └──────────┘    └──────────┘
                     │               │               │
                     ▼               ▼               ▼
                 Country,       Malicious?       Hostname,
                 City, ASN     Score, Tags      Owner, Dept
```

### Enrichment Types

#### 1. GeoIP Enrichment
```python
import geoip2.database

reader = geoip2.database.Reader('GeoLite2-City.mmdb')

def enrich_geoip(event):
    response = reader.city(event['source_ip'])
    event['geo'] = {
        'country': response.country.name,
        'city': response.city.name,
        'latitude': response.location.latitude,
        'longitude': response.location.longitude,
        'asn': response.autonomous_system_number,
        'org': response.autonomous_system_organization
    }
    return event
```

#### 2. Threat Intelligence Matching
```python
# IOC types to match
ioc_types = {
    'ip': set(),        # Known malicious IPs
    'domain': set(),    # Known malicious domains
    'hash_md5': set(),  # Known malware hashes
    'hash_sha256': set(),
    'url': set()        # Known malicious URLs
}

def enrich_threat_intel(event):
    """Check event fields against threat intelligence"""
    matches = []
    
    if event.get('source_ip') in ioc_types['ip']:
        matches.append({'type': 'ip', 'value': event['source_ip'], 'source': 'threat_feed_x'})
    
    if event.get('domain') in ioc_types['domain']:
        matches.append({'type': 'domain', 'value': event['domain'], 'source': 'threat_feed_y'})
    
    event['threat_intel'] = {
        'matches': matches,
        'is_malicious': len(matches) > 0,
        'confidence': max([m.get('confidence', 0) for m in matches], default=0)
    }
    return event
```

#### 3. Asset/Identity Correlation
```python
def enrich_asset(event, asset_db, user_db):
    """Add asset and user context"""
    # Resolve IP to hostname and asset info
    asset = asset_db.get(event.get('source_ip'))
    if asset:
        event['asset'] = {
            'hostname': asset.hostname,
            'os': asset.os,
            'criticality': asset.criticality,  # high/medium/low
            'owner': asset.owner,
            'department': asset.department,
            'location': asset.location
        }
    
    # Resolve username to user info
    user = user_db.get(event.get('user'))
    if user:
        event['user_context'] = {
            'full_name': user.full_name,
            'department': user.department,
            'role': user.role,
            'manager': user.manager,
            'risk_score': user.risk_score
        }
    
    return event
```

### Threat Intelligence Feeds

| Feed | Type | Content | Cost |
|------|------|---------|------|
| **MISP** | Open Source | IOCs, threat events | Free |
| **AlienVault OTX** | Community | Pulses with IOCs | Free |
| **VirusTotal** | Commercial | File/URL/IP analysis | Freemium |
| **AbuseIPDB** | Community | IP reputation | Free |
| **Recorded Future** | Commercial | Threat intel + analysis | $$$$ |
| **CrowdStrike Intel** | Commercial | APT tracking | $$$$ |

### STIX/TAXII — Threat Intel Exchange Standards
- **STIX (Structured Threat Information eXpression):** JSON format for threat intel
- **TAXII (Trusted Automated eXchange of Intelligence Information):** Protocol for sharing STIX data

```json
// Example STIX indicator
{
  "type": "indicator",
  "id": "indicator--a7f3b547-8ec2-4991-b9d2-2b06702a48d7",
  "pattern": "[ipv4-addr:value = '203.0.113.50']",
  "valid_from": "2024-01-15T00:00:00Z",
  "labels": ["malicious-activity"],
  "confidence": 85
}
```

### Entity Resolution
The challenge of connecting related entities across different data sources:

```
Hostname: WORKSTATION-01
    ├── IP: 10.0.1.50 (DHCP — changes daily)
    ├── User: jsmith (logged in)
    ├── MAC: AA:BB:CC:DD:EE:FF
    └── Department: Engineering

How to link:
  DNS query log (IP → hostname)
  DHCP log (IP → MAC → hostname)
  Auth log (hostname → user)
  Asset DB (hostname → department, criticality)
```

### Hands-on Practice
- Build an enrichment pipeline with Flink or Spark Streaming
- Input: Raw parsed log events
- Enrichment: GeoIP + threat intel matching + asset correlation
- Output: Enriched events to Kafka + Parquet

---

## Day 19 (Thu) — Multi-Tenant Data Architecture

### Multi-Tenancy Models

| Model | Description | Isolation | Cost | Complexity |
|-------|-------------|-----------|------|------------|
| **Shared Everything** | Same tables, tenant_id column | Low | Low | Low |
| **Schema per Tenant** | Same DB, separate schemas | Medium | Medium | Medium |
| **Database per Tenant** | Separate databases | High | High | High |
| **Account per Tenant** | Separate cloud accounts | Highest | Highest | Highest |

### Recommended: Shared Storage with Logical Isolation

For security data (MDR/MSSP context):
```
S3 Bucket: security-data-lake/
├── tenant_id=customer_001/
│   ├── date=2024-01-15/
│   │   ├── source_type=windows/
│   │   │   ├── part-00001.parquet
│   │   │   └── part-00002.parquet
│   │   ├── source_type=network/
│   │   └── source_type=cloud/
│   └── date=2024-01-16/
├── tenant_id=customer_002/
│   └── ...
└── tenant_id=customer_003/
    └── ...
```

### Isolation at Every Layer

```
Layer          │ Isolation Mechanism
───────────────┼────────────────────────────────────────
Ingestion      │ Separate Kafka topics per tenant OR
               │ tenant_id in message key (partition isolation)
───────────────┼────────────────────────────────────────
Processing     │ Tenant-aware processing (filter by tenant)
               │ Resource quotas per tenant
───────────────┼────────────────────────────────────────
Storage        │ Partition by tenant_id
               │ Separate encryption keys per tenant (KMS)
───────────────┼────────────────────────────────────────
Query          │ Row-level security (always filter by tenant)
               │ Separate compute clusters or resource pools
───────────────┼────────────────────────────────────────
Access Control │ IAM policies scoped to tenant data
               │ API authentication with tenant context
```

### Noisy Neighbor Problem

**Problem:** One customer sends 100x normal volume → degrades pipeline for all customers

**Solutions:**
1. **Rate limiting at ingestion:** Per-tenant rate limits (events/sec, bytes/sec)
2. **Separate Kafka consumer groups:** High-volume tenants get dedicated consumers
3. **Resource quotas:** Per-tenant CPU/memory limits in Spark/Flink
4. **Priority queues:** Critical customers get priority processing
5. **Backpressure signaling:** Alert when a tenant exceeds thresholds

### Tenant-Aware Partitioning

```sql
-- Efficient query (partition pruning)
SELECT * FROM security_events 
WHERE tenant_id = 'customer_001' 
  AND date = '2024-01-15'
  AND event_type = 'authentication';
-- Scans: ~1 partition (fast)

-- Inefficient query (full scan)
SELECT * FROM security_events 
WHERE source_ip = '10.0.1.50';
-- Scans: ALL partitions (slow, expensive)
```

**Partition order matters:** `tenant_id / date / source_type` ensures most queries prune 99%+ of data.

### Cross-Tenant Analytics

Sometimes you need aggregate analytics across all tenants:
- "How many customers were hit by this new CVE?"
- "What's the average time to detect credential compromise?"
- "Which attack techniques are trending across our customer base?"

**Architecture:**
```
Per-Tenant Data                    Aggregate Analytics
┌──────────────┐                  ┌──────────────┐
│ Customer 001 │──►               │              │
│ Customer 002 │──► Aggregation ──►│ Cross-Tenant │
│ Customer 003 │──► Pipeline      │ Insights DB  │
│     ...      │──►               │ (Anonymized) │
└──────────────┘                  └──────────────┘
```

**Rules:**
- Only aggregated/anonymized data in cross-tenant views
- Never expose one customer's specific events to another
- Comply with data sharing agreements

### Data Residency Requirements

| Region | Regulation | Requirement |
|--------|-----------|-------------|
| EU | GDPR | Data may need to stay in EU |
| Germany | Bundesdatenschutzgesetz | Stricter than GDPR |
| Canada | PIPEDA | Canadian data stays in Canada |
| Australia | Privacy Act | Australian data stays in Australia |

**Implementation:**
- Regional S3 buckets (eu-west-1, ca-central-1, ap-southeast-2)
- Region-aware ingestion routing
- Cross-region queries require data proxy (no data movement)

### Hands-on Practice
- Implement a multi-tenant pipeline:
  - Kafka → Spark → Delta Lake
  - 3 simulated tenants with different data volumes
  - Partition by tenant_id/date
  - Row-level security in queries
  - Rate limiting per tenant

---

## Day 20 (Fri) — Real-Time vs. Batch Processing in Security

### When Real-Time vs. Batch?

| Requirement | Real-Time (Streaming) | Batch |
|-------------|----------------------|-------|
| **Detection** | Active threat detection | Retrospective threat hunting |
| **Latency SLA** | Seconds to minutes | Hours to days |
| **Query type** | Continuous, event-driven | Ad-hoc, exploratory |
| **Data freshness** | Current | Historical |
| **Cost** | Higher (always running) | Lower (run on schedule) |
| **Complexity** | Higher | Lower |

### Real-Time Detection Requirements
```
Event Occurs → Ingestion → Processing → Detection → Alert → SOC
              └─ < 30 sec ─┘            └─ < 1 min ─┘

Total MTTD goal: < 5 minutes from event to SOC analyst
```

### Lambda vs. Kappa Architecture

#### Lambda Architecture
```
                    ┌──────────────────┐
                    │    Batch Layer   │ ← Full accuracy, high latency
              ┌────►│ (Spark Batch)    │─────┐
              │     └──────────────────┘     │
Data ─────────┤                              ├──► Serving Layer ──► Query
              │     ┌──────────────────┐     │    (merge views)
              └────►│   Speed Layer    │─────┘
                    │ (Flink/Kafka     │ ← Approximate, low latency
                    │  Streams)        │
                    └──────────────────┘
```

#### Kappa Architecture
```
Data ──► Kafka ──► Stream Processing (Flink) ──► Serving Layer ──► Query
                        │
                        ▼
                   Reprocessing by
                   replaying Kafka
```

**For security:** Kappa is increasingly preferred because:
- Simpler architecture (one processing path)
- Kafka retention enables reprocessing
- Flink handles both real-time and batch-like operations

### Streaming Analytics for Security

#### 1. Sessionization
Group related events into sessions:
```
Login → File Access → File Access → Process Start → Network Connection → Logout
└──────────────────── User Session ────────────────────────────────────┘
```

#### 2. Windowed Aggregations
```python
# Tumbling window: Count failed logins per user per 5-minute window
failed_logins = (
    events
    .filter(lambda e: e.event_type == 'auth_failure')
    .key_by(lambda e: e.user)
    .window(TumblingEventTimeWindows.of(Time.minutes(5)))
    .aggregate(CountAggregator())
    .filter(lambda count: count > 10)  # Alert threshold
)
```

#### 3. Complex Event Processing (CEP)
Detect multi-step attack patterns:
```
Pattern: Within 30 minutes on the same host:
  1. Failed login (> 5 times)
  2. Successful login
  3. New process created (suspicious name)
  4. Outbound network connection (to rare domain)
  
→ HIGH SEVERITY ALERT: Possible compromised account with malware execution
```

### Late-Arriving Data in Security

**Problem:** Endpoints go offline (laptop closed, VPN disconnected) and send accumulated events when back online.

**Solutions:**
1. **Event time vs. processing time:** Always use event timestamp, not arrival time
2. **Watermarks:** Define how long to wait for late events (e.g., 1 hour)
3. **Late event handling:**
   - Re-evaluate detection rules for the late events
   - Update aggregate metrics (adjust daily counts)
   - Flag events as "late" for audit purposes

```python
# Flink watermark strategy for security events
env.add_source(kafka_source)
   .assign_timestamps_and_watermarks(
       WatermarkStrategy
           .for_bounded_out_of_orderness(Duration.of_hours(1))
           .with_timestamp_assigner(lambda event: event.timestamp)
   )
```

### Hands-on Practice
- Implement both pipelines for the same data source:
  1. **Real-time:** Kafka → Flink → Elasticsearch (alerts within 1 minute)
  2. **Batch:** S3 Parquet → Spark → Aggregated metrics (daily rollups)
- Compare: detection latency, resource cost, query flexibility

---

## Weekend — Review & Mini-Project

### Build a Complete Security Data Pipeline
```
Simulated Sources → Kafka → Flink/Spark → Enrichment → Data Lake + Elasticsearch
     │                                        │
     ├── Windows events                       ├── GeoIP
     ├── DNS queries                          ├── Threat Intel
     └── CloudTrail                           └── Asset DB
```

### Requirements
- Handle 3+ log source types
- Apply enrichment (GeoIP, threat intel)
- Partition by tenant (simulate 3 tenants)
- Support both real-time queries (ES) and batch queries (Athena/Spark SQL)
- Performance test: measure ingestion throughput, enrichment latency, query performance

---

## Replay an ingestion partition

A collector restarts from its last committed position. The same offset can occur on two partitions, so an offset alone loses legitimate events. This fixture assumes one source stream and stable partition identities.

```python
records = [(0, 7), (1, 7), (0, 7), (1, 8)]
print(len(records), len(set(records)))
print(len({offset for part, offset in records}))
```

```text
4 3
2
```

## Scenario-Based Interview Questions

### Question 1: Data Lake Architecture Design
**Scenario:** You're hired to build the security data platform for a new MDR company. You'll start with 50 customers, growing to 500 within 2 years. Each customer generates an average of 2TB/day of security logs. You need to support real-time detection (< 5 min MTTD) and 1-year retention for compliance.

**Question:** Design the complete architecture. Justify your technology choices for each component.

**Expected Answer Points:**
- **Scale calculation:** 50 customers × 2TB = 100TB/day now; 500 × 2TB = 1PB/day at scale
- **Architecture:**

  ```
  Agents/APIs → Load Balancers → Kafka Cluster → Flink (normalize/enrich) 
  → Hot: Elasticsearch (7 days) + Warm: Delta Lake on S3 (90 days) + Cold: S3 Glacier (1 year)
  ```
- **Technology choices:**
  - **Kafka:** Handles ingestion spikes, decouples producers/consumers, 7-day replay buffer
  - **Flink:** True streaming for < 5 min detection SLA, CEP for multi-step attacks
  - **Elasticsearch:** Sub-second search for SOC investigations (hot tier)
  - **Delta Lake/Parquet on S3:** Cost-effective warm/cold storage, schema evolution, time travel
  - **OCSF schema:** Vendor-neutral, growing adoption, covers all security event types
- **Partitioning:** `tenant_id/date/source_type` — covers 90% of query patterns
- **Scaling path:** 
  - Kafka: add brokers + partitions
  - Flink: add task managers, scale consumer parallelism
  - S3: infinitely scalable
  - Elasticsearch: add data nodes, implement ILM policies

---

### Question 2: Ingestion Pipeline Reliability
**Scenario:** Your security data pipeline processes 500,000 events per second. During a major cyber attack on one of your customers, the event volume from that customer spikes 20x to 10 million events per second. This causes consumer lag to spike, and alerts from OTHER customers are delayed by 15 minutes.

**Question:** How do you prevent this scenario? Design the system to be resilient to volume spikes from any single tenant.

**Expected Answer Points:**
- **Prevention:**
  1. **Per-tenant rate limiting at the ingestion gateway:** Accept up to N EPS per tenant, queue or sample above threshold
  2. **Separate Kafka topics for high-priority tenants:** Ensure processing isolation
  3. **Tenant-aware consumer groups:** Dedicated Flink job slots per tenant or tenant group
  4. **Priority processing:** High-severity events processed first regardless of volume
  5. **Auto-scaling:** Kubernetes HPA based on consumer lag metrics
- **During the spike:**
  - Kafka absorbs the spike (it's a buffer) — 7 days retention means no data loss
  - Auto-scale Flink consumers for the affected tenant
  - Other tenants' processing continues on separate consumer instances
- **Post-incident:**
  - Process the buffered events at increased parallelism
  - Validate no detection gaps during the spike
  - Update rate limits and scaling thresholds
- **Monitoring:**
  - Per-tenant consumer lag dashboard
  - Per-tenant EPS metrics
  - Alert when any tenant exceeds 80% of rate limit

---

### Question 3: Enrichment at Scale
**Scenario:** Your enrichment pipeline needs to perform GeoIP lookups, threat intelligence matching (against 10 million IOCs), and asset database lookups for every event. At 100,000 events/sec, the enrichment step is your bottleneck — latency has grown to 30 seconds per event.

**Question:** How do you optimize the enrichment pipeline to handle this volume with < 100ms latency per event?

**Expected Answer Points:**
- **GeoIP:** Load MaxMind DB into memory on each worker (local lookup, ~1µs). Update DB daily via background process. Never query external API per event.
- **Threat Intel (10M IOCs):**
  - Load IOC set into an in-memory data structure (Bloom filter for existence check, then hashmap for details)
  - Bloom filter: O(1) lookup, ~0.1% false positive rate → only do full lookup on positive matches
  - Partition IOCs by type (IP set, domain set, hash set) for faster matching
  - Update IOCs periodically (every 5 minutes), not per event
  - For IP ranges: use a trie or CIDR lookup library
- **Asset database:**
  - Cache the asset DB in memory on each worker (refresh every 5 minutes)
  - For 100K assets, this easily fits in memory
  - Use a consistent hash for cache distribution if too large
- **Architecture optimization:**
  - Pipeline the enrichments (don't wait for one to finish before starting the next)
  - Batch lookups: accumulate 100 events, do batch lookup, distribute results
  - Use Flink's async I/O for any external lookups
- **Result:** All enrichments from in-memory stores = sub-millisecond per event

---

### Question 4: Multi-Tenant Data Isolation
**Scenario:** During a SOC investigation, an analyst accidentally queries data from Customer A while investigating an incident for Customer B. Customer A's sensitive data (including IOCs from their proprietary threat research) is exposed to the wrong analyst team.

**Question:** How do you architect your system to make this impossible, not just unlikely?

**Expected Answer Points:**
- **Storage level:**
  - Separate encryption keys per tenant (AWS KMS customer-managed keys)
  - S3 bucket policies restricting access by tenant IAM role
  - Row-level security in the query engine (mandatory tenant_id filter)
- **Query level:**
  - All queries go through a data access API (not direct database access)
  - API injects tenant_id filter automatically based on analyst's session context
  - SQL queries wrapped: `SELECT * FROM events WHERE tenant_id = :session_tenant AND (user's query)`
  - DENY any query that doesn't include tenant_id in WHERE clause
- **Application level:**
  - Analysts authenticate with customer-scoped roles
  - UI only shows data for the assigned customer
  - Audit log of every query with customer context
- **Testing:**
  - Automated penetration testing: attempt cross-tenant data access
  - Query audit: flag any query touching multiple tenant_id values (except authorized cross-tenant analytics)
  - Regular access review: ensure analysts only have access to assigned customers
- **Defense in depth:** Even if one layer fails, other layers prevent cross-tenant access

---

### Question 5: Schema Evolution
**Scenario:** You have 2 years of security data stored in Parquet format with a fixed schema. A new version of your EDR agent starts sending additional fields (parent_process_hash, loaded_dlls, registry_changes). Old data doesn't have these fields. Detection rules need to work across both old and new data.

**Question:** How do you handle this schema evolution without breaking existing queries or losing historical data?

**Expected Answer Points:**
- **Use Delta Lake / Iceberg:** Built-in schema evolution support
  - `ALTER TABLE ADD COLUMN` — adds columns without rewriting existing data
  - Old files return NULL for new columns — backward compatible
- **Schema management:**
  - Use Schema Registry (Confluent) or Glue Schema Registry for Kafka events
  - Set compatibility mode to BACKWARD (new schema can read old data)
  - Version schemas: v1, v2, v3 — track which version each event uses
- **Query compatibility:**
  - Use `COALESCE(new_field, NULL)` in queries — graceful handling of missing fields
  - Detection rules should have version-aware logic: `IF schema_version >= 2 THEN check parent_process_hash`
- **Migration strategy:**
  - DO NOT rewrite 2 years of Parquet files (expensive, risky)
  - New data gets new columns automatically
  - Old data remains as-is — NULL for new columns
  - If specific old records need enrichment, run a targeted backfill job
- **Testing:**
  - Validate all existing detection rules work with old + new schema
  - Validate new detection rules handle NULL gracefully for old data
  - Monitor for query errors after schema change

---

### Question 6: Real-Time vs. Batch Trade-offs
**Scenario:** Your threat hunting team wants to run a complex query that joins 90 days of authentication logs (500B events), DNS logs (2T events), and process execution logs (1T events) to find evidence of a supply chain attack across all customers.

**Question:** Should this run as a real-time streaming query or a batch job? How do you support this use case in your architecture?

**Expected Answer Points:**
- **Batch, absolutely.** This is a retrospective investigation query, not a real-time detection:
  - Massive data volume (3.5T events across 90 days)
  - Complex multi-source joins
  - One-time analytical query, not continuous
  - No latency SLA (hours is acceptable)
- **Architecture support:**
  - Pre-compute aggregated views: daily rollups of auth events per user/host, DNS query counts per domain/host
  - Materialized views for common join patterns (user → host → network → DNS)
  - Use Spark/Trino on the data lake (Parquet/Delta Lake) for the batch query
  - Optimize with partition pruning (date range + tenant_id)
  - Consider approximate results first (sample 10% of data), then full scan if promising
- **Supporting both:**
  - Real-time layer: Flink + Elasticsearch for active detection (< 5 min)
  - Batch layer: Spark + Parquet for hunting and investigation (minutes to hours)
  - Same data, different access patterns
  - Pre-computed features (rollups, baselines) bridge the gap

## Review questions

**1. Where does the fourth delivery go?**

Partition one at offset eight is new. Only the second delivery of partition zero at offset seven repeats.

**2. When is an offset safe to commit?**

After the downstream effect is durable. Make retries idempotent across a crash between writing and checkpointing.

**3. What if the stream is recreated?**

Include source and generation in the identity to avoid suppressing new records.
