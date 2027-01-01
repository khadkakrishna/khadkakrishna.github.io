# Week 11 — Scale, Performance & Production Systems

> **Phase 4: Machine Learning, Scale & Career Growth (Weeks 10–12)**  
> **Focus:** Production-grade security data infrastructure — scaling to millions of EPS, query optimization, reliability, cost management  
> **Daily commitment:** 2–3 hours focused study + hands-on practice

---

## Day 51 (Mon) — Scaling Security Data Infrastructure

### Scaling Targets

```
Small MDR:      10K EPS    (100 customers × 100 EPS each)
Medium MDR:     100K EPS   (500 customers × 200 EPS each)
Large MDR:      1M+ EPS    (2000 customers × 500 EPS each)
Enterprise SOC: 500K EPS   (single large organization)
```

### Architecture at 1M+ EPS

```
                    Load Balancers (HAProxy/NLB)
                           │
              ┌────────────┼────────────┐
              │            │            │
         ┌────▼────┐  ┌────▼────┐  ┌────▼────┐
         │ Kafka   │  │ Kafka   │  │ Kafka   │    × 30-50 brokers
         │ Broker 1│  │ Broker 2│  │Broker N │    200+ partitions per topic
         └────┬────┘  └────┬────┘  └────┬────┘
              │            │            │
              └────────────┼────────────┘
                           │
              ┌────────────┼────────────┐
              │            │            │
         ┌────▼────┐  ┌────▼────┐  ┌────▼────┐
         │ Flink   │  │ Flink   │  │ Flink   │    × 50-100 task managers
         │ Worker  │  │ Worker  │  │ Worker  │    Parallel processing
         └────┬────┘  └────┬────┘  └────┬────┘
              │            │            │
              └────────────┼────────────┘
                           │
              ┌────────────┼────────────┐
              │            │            │
         ┌────▼────┐  ┌────▼────┐  ┌────▼────┐
         │  Hot    │  │  Warm   │  │  Cold   │
         │  ES/OS  │  │ Parquet │  │ Glacier │
         │ 7 days  │  │ 90 days │  │ 1 year  │
         └─────────┘  └─────────┘  └─────────┘
```

### Kafka Cluster Sizing for Security

| Parameter | Small (10K EPS) | Medium (100K EPS) | Large (1M EPS) |
|-----------|-----------------|-------------------|----------------|
| **Brokers** | 3-5 | 10-20 | 30-50 |
| **Partitions/topic** | 12 | 50 | 200+ |
| **Replication factor** | 3 | 3 | 3 |
| **Retention** | 7 days | 7 days | 3-7 days |
| **Throughput/broker** | ~50 MB/s | ~100 MB/s | ~100 MB/s |
| **Storage/broker** | 1 TB | 5 TB | 10 TB |

### Auto-Scaling Patterns

```python
# Kubernetes HPA for Flink consumers based on Kafka lag
apiVersion: autoscaling/v2
kind: HorizontalPodAutoscaler
metadata:
  name: flink-consumer-hpa
spec:
  scaleTargetRef:
    apiVersion: apps/v1
    kind: Deployment
    name: flink-taskmanager
  minReplicas: 10
  maxReplicas: 100
  metrics:
  - type: External
    external:
      metric:
        name: kafka_consumer_lag
        selector:
          matchLabels:
            consumer_group: security-normalizer
      target:
        type: AverageValue
        averageValue: "10000"  # Scale up if lag > 10K per pod
```

### Multi-Region Architecture

```
US-East              EU-West              AP-Southeast
┌──────────┐        ┌──────────┐        ┌──────────┐
│ Kafka    │        │ Kafka    │        │ Kafka    │
│ Flink    │        │ Flink    │        │ Flink    │
│ ES       │        │ ES       │        │ ES       │
│ S3       │        │ S3       │        │ S3       │
└────┬─────┘        └────┬─────┘        └────┬─────┘
     │                   │                   │
     └───────────────────┼───────────────────┘
                         │
                  Global Query Layer
                  (Cross-region search)
```

### Hands-on Practice
- Load test your pipeline — simulate 100K+ EPS
- Identify bottlenecks (CPU, memory, disk I/O, network)
- Implement auto-scaling based on consumer lag

---

## Day 52 (Tue) — Query Performance for Security Analytics

### Sub-Second Query Requirements

SOC analysts need instant results. Query performance directly impacts MTTR.

| Query Type | SLA | Example |
|-----------|-----|---------|
| **Alert lookup** | < 500ms | "Show me this alert's details" |
| **Entity search** | < 1s | "All events for this IP in last 24h" |
| **Correlation** | < 3s | "Related events across sources" |
| **Hunting query** | < 30s | "Beaconing patterns in last 7 days" |
| **Historical search** | < 5 min | "All activity for this user in 90 days" |

### Optimization Techniques

#### 1. Materialized Views
```sql
-- Pre-compute daily host activity summary
CREATE MATERIALIZED VIEW daily_host_summary AS
SELECT 
    tenant_id,
    hostname,
    DATE(event_time) as day,
    COUNT(*) as total_events,
    COUNT(DISTINCT actor_user) as unique_users,
    COUNT(DISTINCT dest_ip) as unique_destinations,
    SUM(bytes_sent) as total_bytes_out,
    COUNT(CASE WHEN outcome = 'failure' THEN 1 END) as failed_events,
    COUNT(DISTINCT process_name) as unique_processes
FROM security_events
GROUP BY tenant_id, hostname, DATE(event_time);

-- Refresh daily
REFRESH MATERIALIZED VIEW daily_host_summary;
```

#### 2. Partition Pruning
```sql
-- ✅ FAST: Partition pruning eliminates 99% of data
SELECT * FROM security_events
WHERE tenant_id = 'customer_001'
  AND date = '2024-01-15'
  AND event_class = 'authentication';
-- Scans: 1 partition (~GB)

-- ❌ SLOW: Full table scan
SELECT * FROM security_events
WHERE source_ip = '10.0.1.50';
-- Scans: ALL partitions (~TB)
```

#### 3. Z-Ordering / Data Clustering
```sql
-- Delta Lake Z-ordering for common search columns
OPTIMIZE security_events
ZORDER BY (source_ip, actor_user, process_name);
-- Enables fast point lookups on these columns
```

#### 4. Caching Strategies
```
┌────────────────────────────────────────────┐
│              Caching Layers                 │
│                                            │
│  L1: Application cache (Redis)             │
│      → Active alerts, current incidents    │
│      → TTL: 5 minutes                     │
│                                            │
│  L2: Query result cache                    │
│      → Frequently run dashboard queries    │
│      → TTL: 1-15 minutes                  │
│                                            │
│  L3: Materialized views                    │
│      → Pre-computed aggregations           │
│      → Refresh: hourly or daily            │
│                                            │
│  L4: Hot data tier (Elasticsearch)         │
│      → Last 7 days, sub-second search      │
│                                            │
│  L5: Warm data tier (Parquet on S3)        │
│      → 7-90 days, seconds to minutes       │
└────────────────────────────────────────────┘
```

### Elasticsearch Tuning for Security

| Setting | Recommendation | Why |
|---------|---------------|-----|
| **Shards per index** | 1 shard per 30-50 GB | Balance search speed vs. overhead |
| **Replicas** | 1-2 | Availability vs. storage cost |
| **Refresh interval** | 30s (not default 1s) | Reduce indexing overhead |
| **ILM policy** | Hot → Warm → Cold → Delete | Automated data lifecycle |
| **Field mapping** | `keyword` not `text` for IPs, hashes | Exact match vs. full-text |

### Hands-on Practice
- Take 10 slow SOC queries → optimize with indexing, materialized views, partitioning
- Target: < 1s response for common queries
- Document before/after performance metrics

---

## Day 53 (Wed) — Reliability & Observability for Security Pipelines

### Why Security Pipelines Cannot Go Down

```
Pipeline down → No new events ingested → No detection → Blind spot
Blind spot duration × attack probability = RISK

1 hour blind spot = Attacker has 1 hour of unmonitored access
```

### Pipeline Observability

```
┌─────────────────────────────────────────────┐
│          Pipeline Health Dashboard           │
│                                             │
│  Ingestion:                                 │
│  ├── Events/sec per source: ████████ 50K    │
│  ├── Consumer lag: ██ 2.1K (OK)             │
│  └── Error rate: █ 0.01% (OK)              │
│                                             │
│  Processing:                                │
│  ├── Enrichment latency P99: 45ms (OK)      │
│  ├── Detection rule eval time: 12ms (OK)    │
│  └── DLQ depth: 0 (OK)                     │
│                                             │
│  Storage:                                   │
│  ├── ES indexing rate: 40K/sec (OK)         │
│  ├── S3 write throughput: 500MB/sec (OK)    │
│  └── Data freshness: 2 min (OK)            │
│                                             │
│  Data Quality:                              │
│  ├── Parse success rate: 99.8% (OK)         │
│  ├── Missing timestamp: 0.1% (OK)           │
│  └── Schema violations: 12 (WARN)           │
└─────────────────────────────────────────────┘
```

### Data Quality Monitoring

```python
class SecurityDataQualityMonitor:
    """Monitor data quality in security pipelines"""
    
    def check_completeness(self, source, expected_eps, actual_eps, tolerance=0.2):
        """Alert if a data source drops below expected volume"""
        if actual_eps < expected_eps * (1 - tolerance):
            return {
                'check': 'completeness',
                'source': source,
                'severity': 'HIGH',
                'message': f'{source} sending {actual_eps} EPS, expected {expected_eps}',
                'possible_causes': ['Agent down', 'Network issue', 'Source misconfigured']
            }
    
    def check_freshness(self, source, latest_event_time, max_delay_sec=300):
        """Alert if latest event is too old"""
        delay = (datetime.utcnow() - latest_event_time).total_seconds()
        if delay > max_delay_sec:
            return {
                'check': 'freshness',
                'source': source,
                'severity': 'CRITICAL',
                'message': f'{source} latest event is {delay}s old (max: {max_delay_sec}s)',
                'action': 'Check source connectivity and agent health'
            }
    
    def check_schema(self, event, required_fields):
        """Validate event has required fields"""
        missing = [f for f in required_fields if f not in event or event[f] is None]
        if missing:
            return {
                'check': 'schema',
                'missing_fields': missing,
                'severity': 'MEDIUM',
                'action': 'Check parser configuration'
            }
```

### Disaster Recovery for Security Data

| Component | RPO | RTO | Strategy |
|-----------|-----|-----|----------|
| **Kafka** | 0 (replicated) | Minutes | Multi-AZ, ISR ≥ 2 |
| **Elasticsearch** | Minutes | Minutes | Cross-cluster replication |
| **S3 Data Lake** | 0 (replicated) | N/A | Cross-region replication |
| **Processing (Flink)** | Seconds | Minutes | Checkpoint-based recovery |
| **Detection rules** | 0 (Git) | Minutes | GitOps, auto-deploy |

### Hands-on Practice
- Implement pipeline health monitoring:
  - Consumer lag metrics
  - Data completeness checks
  - Freshness monitoring
  - Error rate dashboards
- Set up alerting for pipeline health issues

---

## Day 54 (Thu) — Cost Management for Security Data

### Cost Per GB Comparison

| Platform | Ingestion | Storage (30d) | Query | Total (1TB/day, 30d) |
|----------|-----------|---------------|-------|---------------------|
| **Splunk** | $$$$ | Included | Included | ~$150K/month |
| **Elastic Cloud** | $$$ | $$ | $ | ~$50K/month |
| **Snowflake** | $ | $ | $$ | ~$20K/month |
| **S3 + Athena** | $ | $ | $ | ~$5K/month |
| **Chronicle** | Fixed | Fixed | Fixed | ~$30K/month (fixed) |

### Cost Optimization Strategies

#### 1. Data Reduction at Source
```
Strategy                           Reduction    Risk
─────────────────────────────────────────────────────
Filter debug/verbose logs          30-50%       Low (rarely needed)
Deduplicate repetitive events      10-20%       Low
Aggregate high-volume metrics      20-40%       Medium (lose granularity)
Sample non-critical traffic        30-50%       Medium (miss rare events)
Compress before sending            50-70%       None
```

#### 2. Storage Tiering
```
Day 0-7:     Hot (Elasticsearch)     $3/GB/month     Sub-second queries
Day 7-90:    Warm (Parquet/S3 IA)    $0.05/GB/month  Seconds queries
Day 90-365:  Cold (S3 Glacier)       $0.004/GB/month Minutes to restore
Day 365+:    Archive (Deep Glacier)  $0.001/GB/month Hours to restore
```

#### 3. Compute Optimization
```python
# Right-size Flink/Spark clusters based on actual load
# Monitor CPU and memory utilization

# Spot instances for batch workloads (60-90% cost savings)
# Reserved instances for always-on streaming (30-50% savings)
# Auto-scaling for variable load
```

### ROI of Security Data

```
Investment:
  - Pipeline infrastructure: $X/month
  - Team (data engineers): $Y/month
  - Tools and licensing: $Z/month

Value:
  - Faster MTTD: Detect breaches hours earlier → reduce breach cost
  - Lower MTTR: Investigation in minutes vs. days
  - Reduced false positives: Analyst productivity improvement
  - Compliance: Avoid regulatory fines
  - Insurance: Lower cyber insurance premiums
  
Average breach cost: $4.45M (2023)
Each hour of faster detection: ~$50K saved
```

### Hands-on Practice
- Build a cost model for 10TB/day ingestion
- Compare costs across 3 platforms
- Identify optimization opportunities (tiering, filtering, compression)

---

## Day 55 (Fri) — Emerging Technologies & Future Trends

### Key Trends

| Trend | Description | Impact on Data Engineering |
|-------|-------------|---------------------------|
| **Security Data Mesh** | Decentralized data ownership | Domain teams own their security data |
| **Real-time SQL** | Streaming SQL (Flink SQL, ksqlDB) | Simpler detection rule authoring |
| **LLM-powered SOC** | AI-assisted investigation | Alert summarization, investigation copilot |
| **OCSF adoption** | Universal security schema | Simplified normalization |
| **AI for detection** | ML replacing static rules | Feature stores, model serving at scale |

### LLM-Powered Alert Summarization

```python
def build_alert_summary_prompt(alert, context_events, threat_intel):
    """Build prompt for LLM alert summarization"""
    return f"""
You are a security analyst assistant. Summarize this alert concisely.

ALERT: {alert['rule_name']} (Severity: {alert['severity']})
TIME: {alert['timestamp']}
SOURCE: {alert['source_ip']} ({alert.get('hostname', 'unknown')})
DESTINATION: {alert['dest_ip']}:{alert.get('dest_port', 'N/A')}
USER: {alert.get('user', 'N/A')}

CONTEXT (last 5 related events):
{chr(10).join(format_event(e) for e in context_events[:5])}

THREAT INTEL: {threat_intel or 'No matches'}

Provide:
1. One-sentence summary
2. Risk level with justification  
3. Top 3 investigation steps
4. Related MITRE ATT&CK techniques
"""
```

### Hands-on Practice
- Prototype an LLM-powered alert summarization tool
- Input: raw alert + context logs
- Output: analyst-ready summary with recommendations

---

## Weekend — Capstone Project Continued

Continue building your capstone project. Focus on production-readiness:
- Error handling and retry logic
- Monitoring and alerting
- Documentation and runbooks

---

## Estimate time to clear an ingestion backlog

After an outage, workers must process new arrivals as well as queued events. The difference between sustainable processing and incoming rates determines recovery time. Units here are events per minute.

```python
from math import ceil
for capacity in [950, 1000, 1200]:
    spare = capacity - 1000
    print(ceil(6000 / spare) if spare > 0 else "no recovery")
```

```text
no recovery
no recovery
30
```

## Scenario-Based Interview Questions

### Question 1: Scaling 10x
**Scenario:** Your platform currently handles 100K EPS from 200 customers. Due to a major acquisition, you need to onboard 1,000 new customers within 3 months, increasing volume to 1M EPS.

**Question:** Create a scaling plan. What needs to change in your architecture, and what are the risks?

**Expected Answer Points:**
- **Infrastructure scaling:**
  - Kafka: 3x brokers (10→30), 5x partitions, upgrade to faster disks (NVMe)
  - Flink: 5x task managers, auto-scaling based on lag
  - Elasticsearch: 5x data nodes for hot tier, implement ILM for auto-tiering
  - S3: no changes needed (infinitely scalable), but optimize file sizes
- **Architecture changes:**
  - Move from single Kafka cluster to regional clusters (reduce cross-AZ traffic)
  - Implement tenant tiering: premium vs. standard (different SLAs and resource allocation)
  - Add API gateway with per-tenant rate limiting
  - Dedicated processing lanes for high-volume tenants
- **Onboarding automation:**
  - Self-service onboarding portal (data source configuration, parser selection)
  - Automated baseline computation (30-day learning period)
  - Template-based detection rules per customer type
- **Risks:**
  - Noisy neighbor: one large customer impacts others → tenant isolation
  - Data quality: 1000 new sources = 1000 potential parsing issues → robust parser testing
  - Cost: 10x infrastructure = 10x cost? → optimize with tiering and filtering
  - Operational: team can't manually onboard 1000 customers → automation required

---

### Question 2: Cost Optimization
**Scenario:** Your CISO says the security data platform costs $500K/month and asks you to reduce costs by 40% without reducing detection capability. Current breakdown: Splunk licensing ($300K), compute ($100K), storage ($50K), network ($50K).

**Question:** How do you achieve 40% cost reduction?

**Expected Answer Points:**
- **Splunk optimization (target: $300K → $150K):**
  - Move historical data (>30 days) out of Splunk to S3+Athena (Splunk keeps hot only)
  - Filter high-volume, low-value logs before Splunk ingestion (verbose debug, repetitive health checks)
  - Use summary indexing for dashboards (pre-aggregate, don't query raw)
  - Alternative: migrate some workloads to open-source (Elastic) for hunting/batch analytics
- **Compute optimization (target: $100K → $60K):**
  - Right-size instances based on actual utilization (many are oversized)
  - Use spot instances for batch processing (60-90% savings)
  - Reserved instances for always-on streaming (30-50% savings)
  - Auto-scaling: scale down during off-peak hours
- **Storage optimization (target: $50K → $25K):**
  - Implement aggressive tiering: hot (7 days) → warm (90 days) → cold (1 year)
  - Compress Parquet files with ZSTD (50% smaller than Snappy)
  - Deduplicate across log sources
- **Total savings:** ~$200K/month (40% reduction)
- **Key principle:** Move from "store everything in expensive hot tier" to "intelligent tiering with the right data in the right tier"

---

### Question 3: Pipeline Reliability
**Scenario:** Your security data pipeline experienced a 4-hour outage on a Friday night. During that time, no security events were processed, meaning no detection was active. Post-mortem shows a Kafka broker failure cascaded to Flink checkpoint failures, which caused the entire pipeline to stop.

**Question:** What changes do you make to prevent this from happening again?

**Expected Answer Points:**
- **Root cause analysis:**
  - Single Kafka broker failure shouldn't cascade → check `min.insync.replicas`, replication factor
  - Flink checkpointing should recover → check checkpoint interval, state backend
  - No alerting for 4 hours → monitoring gap
- **Prevention:**
  1. **Kafka resilience:** Ensure `min.insync.replicas=2`, `replication.factor=3`, unclean leader election disabled
  2. **Flink recovery:** Enable incremental checkpointing, reduce checkpoint interval to 1 minute, configure automatic restart strategy
  3. **Circuit breaker:** If processing fails, Kafka buffers events. When recovery happens, process the backlog
  4. **Redundancy:** Hot standby Flink cluster that takes over if primary fails
  5. **Monitoring:** Alert on broker health, consumer lag, Flink job status. PagerDuty escalation within 5 minutes
  6. **Runbook:** Documented recovery procedure that on-call engineer can follow
  7. **Chaos testing:** Regularly kill brokers, workers, network connections to verify recovery
- **Detection gap handling:**
  - After recovery: replay Kafka events from the outage window
  - Re-run detection rules on the replayed events
  - Verify no incidents were missed during the gap
  - Report the detection gap to affected customers

---

### Question 4: Query Performance Crisis
**Scenario:** SOC analysts report that searches in Elasticsearch have degraded from 2 seconds to 2 minutes. This is happening during an active security incident where fast response is critical. Your ES cluster has 50 data nodes and 30TB of hot data.

**Question:** How do you diagnose and fix this in real-time during an active incident?

**Expected Answer Points:**
- **Immediate diagnosis (first 10 minutes):**
  - Check cluster health: `GET /_cluster/health` — Yellow/Red = node failure
  - Check hot threads: `GET /_nodes/hot_threads` — what's consuming CPU?
  - Check pending tasks: `GET /_cluster/pending_tasks` — shard rebalancing?
  - Check JVM heap: `GET /_nodes/stats/jvm` — garbage collection pressure?
  - Check indexing rate vs. query rate — is indexing overwhelming the cluster?
- **Quick fixes (during incident):**
  1. **Reduce indexing load:** Temporarily increase refresh interval to 60s
  2. **Reduce query load:** Identify expensive queries (slow log), kill non-essential searches
  3. **Add capacity:** Spin up additional data nodes (if cloud)
  4. **Route queries to replicas:** Ensure search load is balanced
  5. **Temporary workaround:** Direct critical queries to the data lake (Athena) if ES is too slow
- **Long-term fixes:**
  - Implement ILM: move data older than 7 days to warm tier (fewer resources)
  - Optimize shard sizes (target 30-50GB per shard)
  - Shard allocation: ensure even distribution across nodes
  - Circuit breaker: limit concurrent expensive queries
  - Dedicated coordination nodes for query routing

## Review questions

**1. Why is matching the arrival rate insufficient?**

It stops further growth while leaving the entire backlog in place.

**2. What would clear it in ten minutes?**

Reserve 600 extra events per minute above incoming load, including enough downstream write capacity.

**3. Which metric exposes a stuck partition?**

Track the age of the oldest unprocessed event per partition alongside total lag.
