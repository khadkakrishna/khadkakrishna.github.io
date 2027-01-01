# Week 12 — Career Growth, Certifications & Capstone

> **Phase 4: Machine Learning, Scale & Career Growth (Weeks 10–12)**  
> **Focus:** Certifications, portfolio building, cross-team collaboration, career paths, and capstone presentation  
> **Daily commitment:** 2–3 hours focused study + hands-on practice

---

## Day 56 (Mon) — Cybersecurity Certifications for Data Engineers

### Recommended Certification Path

```
Start Here:
┌──────────────────────┐
│   CompTIA Security+  │  ← Foundational security knowledge
│   Difficulty: ★★★    │     Good for data engineers entering security
│   Cost: ~$400        │     Vendor-neutral
└──────────┬───────────┘
           │
     ┌─────┴─────┐
     │           │
     ▼           ▼
┌────────────┐ ┌────────────────┐
│ AWS        │ │ GSEC (GIAC     │
│ Security   │ │ Security       │
│ Specialty  │ │ Essentials)    │
│ ★★★★      │ │ ★★★★           │
│ ~$300      │ │ ~$2,500+       │
└─────┬──────┘ └───────┬────────┘
      │                │
      └────────┬───────┘
               │
               ▼
      ┌────────────────┐
      │   CISSP        │  ← Enterprise security (5 years experience)
      │   ★★★★★       │
      │   ~$750        │
      └────────────────┘
```

### Certification Details

| Certification | Focus | Relevance to Data Engineers |
|--------------|-------|---------------------------|
| **CompTIA Security+** | Foundational security | Core concepts, compliance, risk management |
| **AWS Security Specialty** | AWS security services | CloudTrail, GuardDuty, KMS, IAM, VPC security |
| **GSEC** | Practical security | Hands-on security skills, defense techniques |
| **CISSP** | Enterprise security management | Security architecture, risk management |
| **CDPSE** | Data privacy engineering | GDPR, privacy-by-design, data protection |
| **Splunk Core Certified** | Splunk platform | SPL, data ingestion, search optimization |

### Study Strategy
1. Choose ONE certification to start (recommend Security+ for foundations)
2. Set a target exam date (8-12 weeks out)
3. Use official study guides + practice exams
4. Apply concepts to your daily data engineering work
5. Study 30-60 minutes daily, not marathon sessions

---

## Day 57 (Tue) — Building a Cybersecurity Data Engineering Portfolio

### High-Impact Portfolio Projects

| Project | Skills Demonstrated | Complexity |
|---------|-------------------|------------|
| **Security Data Lake** | Data architecture, partitioning, tiered storage | Medium |
| **Detection Pipeline** | Streaming, Sigma rules, alert generation | Medium |
| **UEBA System** | ML, feature engineering, anomaly detection | High |
| **Threat Intel Platform** | API integration, STIX/TAXII, IOC management | Medium |
| **SOC Metrics Dashboard** | Analytics, visualization, KPI calculation | Low-Medium |
| **Log Normalizer** | Parsing, OCSF, schema design | Medium |
| **Incident Timeline Tool** | Multi-source correlation, forensics | High |

### Contributing to Open Source

| Project | What to Contribute | Impact |
|---------|-------------------|--------|
| **Sigma HQ** | Detection rules for common attacks | High visibility |
| **OCSF Schema** | Schema extensions, validation tools | Growing community |
| **Elastic Detection Rules** | EQL/KQL detection rules | Large user base |
| **MISP** | Feed integrations, data connectors | Widely used |
| **Falco** | Runtime detection rules | Container security |

### Writing & Speaking

- Start a blog: "Lessons from Building Security Data Pipelines"
- Topics that resonate:
  - "How We Reduced Alert False Positives by 80% with Data Engineering"
  - "Building a Multi-Tenant Security Data Lake on AWS"
  - "OCSF in Practice: Normalizing 50+ Log Sources"
  - "Real-Time Beaconing Detection at Scale"
- Target conferences: BSides, SANS summits, Data Council, local meetups

---

## Day 58 (Wed) — Cross-Team Collaboration & Communication

### Working with Security Teams

| Team | Their Needs from Data Engineering | How to Help |
|------|----------------------------------|-------------|
| **SOC Analysts (L1/L2)** | Fast search, good dashboards, low false positives | Query optimization, enrichment, alert tuning data |
| **Detection Engineers** | Data coverage, schema consistency, test data | Log source coverage reports, sample data, detection CI/CD |
| **Threat Hunters** | Long retention, ad-hoc queries, diverse data | Data lake access, Jupyter notebooks, materialized views |
| **Incident Responders** | Fast timeline construction, cross-source correlation | Investigation queries, automated timeline tools |
| **Compliance Team** | Audit trails, retention proof, access reports | Automated compliance reports, immutable logging |
| **CISO / Executives** | Risk metrics, coverage gaps, ROI data | Executive dashboards, trend analysis |

### Translating Between Domains

```
Security asks:          Data engineer translates to:
──────────────          ───────────────────────────
"We need faster         → Elasticsearch indexing optimization,
  investigations"         materialized views, query caching

"Too many false         → Data quality improvements, enrichment
  positives"              pipeline, feedback loop from analysts

"We can't detect        → New log source integration, parser
  lateral movement"       development, network telemetry pipeline

"Compliance audit       → Automated report generation, data
  is next month"          retention verification, access logs

"We need UEBA"          → Feature engineering pipeline, baseline
                          computation, anomaly detection model
```

### Communication Tips
- Learn security vocabulary (speak their language)
- Show impact in security metrics (MTTD, MTTR, coverage)
- Frame data engineering work as "detection capability" not "infrastructure"
- Use MITRE ATT&CK as a shared framework for discussing coverage

---

## Day 59 (Thu) — Security Data Engineering Career Paths

### Career Progression

```
Junior Data Engineer
    │
    ▼
Senior Data Engineer (Security Domain)
    │
    ├──► Staff/Principal Data Engineer (Security Platform)
    │         Focus: Architecture, scale, technical leadership
    │
    ├──► Detection Engineer → Senior Detection Engineer
    │         Focus: Detection logic, Sigma rules, ML detection
    │
    ├──► Security Engineer → Senior Security Engineer
    │         Focus: Broader security, beyond data
    │
    ├──► Security Architect
    │         Focus: Design security systems, risk assessment
    │
    └──► Engineering Manager (Security Data Platform)
              Focus: Team leadership, strategy, delivery
```

### T-Shaped Skill Profile

```
Broad Security Knowledge
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
Threats │ SOC │ IR │ Cloud │ Endpoint │ Network │ Compliance │ ML
        │     │    │  Sec  │  Security│  Security│            │ for
        │     │    │       │          │          │            │ Sec
━━━━━━━━┼━━━━━┼━━━━┼━━━━━━━┼━━━━━━━━━━┼━━━━━━━━━━┼━━━━━━━━━━━━┼━━━
        │     │    │       │          │          │            │
        │     │    │       │          │          │            │
        ▼     │    │       │          │          │            │
     Deep     │    │       │          │          │            │
     Data     │    │       │          │          │            │
     Eng.     │    │       │          │          │            │
     Skills   │    │       │          │          │            │
        │     │    │       │          │          │            │
     Pipelines│    │       │          │          │            │
     Streaming│    │       │          │          │            │
     Data Lake│    │       │          │          │            │
     SQL/Spark│    │       │          │          │            │
     Schema   │    │       │          │          │            │
     MLOps    │    │       │          │          │            │
```

### 1-Year Career Development Plan

| Quarter | Focus | Actions |
|---------|-------|---------|
| **Q1** | Foundation | Complete Security+ cert, build 2 portfolio projects |
| **Q2** | Depth | Start AWS Security Specialty, contribute to Sigma HQ |
| **Q3** | Visibility | Write 2 blog posts, present at local meetup |
| **Q4** | Growth | Take on detection engineering responsibilities, mentor junior |

---

## Day 60 (Fri) — Capstone Presentation & Review

### Capstone Project Requirements

Your capstone should demonstrate:
1. **Architecture design** — Justified technology choices
2. **Data pipeline** — End-to-end implementation
3. **Security-specific logic** — Detection, enrichment, or analytics
4. **Scale considerations** — How it handles production volumes
5. **Quality** — Error handling, monitoring, documentation

### Presentation Structure (15-20 minutes)

```
1. Problem Statement (2 min)
   - What security problem does this solve?
   - Who benefits? (SOC, hunters, compliance?)

2. Architecture Design (3 min)
   - Component diagram
   - Technology choices and justification
   - Data flow from source to consumer

3. Implementation Deep Dive (5 min)
   - Key technical challenges and solutions
   - Code walkthrough of critical components
   - Schema design decisions

4. Demo (3 min)
   - Live or recorded demo
   - Show data flowing through the pipeline
   - Show detection/analytics output

5. Performance & Scale (2 min)
   - Throughput benchmarks
   - Latency measurements
   - Cost projections

6. Lessons Learned (2 min)
   - What worked, what didn't
   - What you'd do differently
   - Future improvements

7. Q&A (3 min)
```

---

## Final Review — Key Takeaways from 12 Weeks

### Phase 1: Foundations (Weeks 1-3)
- CIA triad, MITRE ATT&CK, NIST CSF
- Security log sources and their importance
- SIEM architecture and SOC operations
- Detection engineering fundamentals

### Phase 2: Data Engineering in Security (Weeks 4-6)
- Security data lake architecture
- High-throughput ingestion pipelines
- Multi-tenant data architecture
- Data security and pipeline security

### Phase 3: Advanced Domains (Weeks 7-9)
- EDR data engineering at scale
- Cloud and network security telemetry
- Incident response and forensics
- Threat intelligence engineering

### Phase 4: ML, Scale & Career (Weeks 10-12)
- ML for security (classification, anomaly detection, NLP)
- Scaling to 1M+ EPS
- Cost optimization and reliability
- Career development in security data engineering

---

## Defend a capstone result with evidence

A portfolio claim about coverage needs a defined input population and observable outputs. Reconcile synthetic event IDs at collection, normalization and reporting. Localize a missing event to the first stage that lost it.

```python
stages = [("input", {1, 2, 3}), ("parsed", {1, 3}), ("report", {1})]
for (a, before), (b, after) in zip(stages, stages[1:]):
    print(a, b, sorted(before - after))
```

```text
input parsed [2]
parsed report [3]
```

## Scenario-Based Interview Questions

### Question 1: Full System Design
**Scenario:** You're hired as the founding data engineer at a new MDR startup. You need to build the entire security data platform from scratch. The company will launch with 20 customers, growing to 200 within 18 months. Each customer has ~500 endpoints and uses AWS.

**Question:** Design the complete platform architecture. Walk through every component from data collection to analyst-facing tools.

**Expected Answer Points:**
- **Data collection:**
  - Lightweight agent on endpoints (or partner with existing EDR)
  - Cloud integrations: CloudTrail, VPC Flow Logs, GuardDuty via cross-account roles
  - Identity: Azure AD / Okta via API polling
  - Network: DNS query logs via syslog, firewall logs
- **Ingestion:**
  - Kafka cluster (start small: 5 brokers, scale to 20)
  - Topics per data source type, partitioned by customer_id
  - Schema Registry for event validation
- **Processing:**
  - Flink for real-time normalization, enrichment, detection
  - OCSF schema as canonical format
  - GeoIP + threat intel + asset enrichment
- **Detection:**
  - Sigma rules compiled to Flink queries
  - ML-based anomaly detection (UEBA) for behavioral alerts
  - CEP for multi-step attack detection
- **Storage:**
  - Hot: Elasticsearch (7 days) for SOC investigations
  - Warm: Parquet on S3 (90 days) for hunting
  - Cold: S3 Glacier (1 year) for compliance
  - Partitioned by customer_id/date/event_type
- **Analyst tools:**
  - Investigation console: timeline view, entity search, pivot
  - SOC dashboard: alert queue, metrics, coverage
  - Hunting notebooks: Jupyter with Spark access to data lake
- **Operations:**
  - Monitoring: Grafana dashboards for pipeline health
  - Alerting: PagerDuty for pipeline failures
  - CI/CD: Detection rules deployed via GitOps
- **Scale path:**
  - 20 customers: 2K EPS, single Kafka/Flink cluster
  - 200 customers: 20K EPS, add Kafka brokers, Flink workers, ES nodes
  - Cost: ~$15K/month at launch, ~$80K/month at 200 customers

---

### Question 2: Technical Deep Dive — Detection Pipeline
**Scenario:** During your interview, the interviewer says: "We process 500K EPS across 1,000 customers. Our detection engine runs 5,000 Sigma rules against every event. Detection latency is currently 15 minutes and we need to get it under 2 minutes."

**Question:** How do you diagnose and fix this performance problem?

**Expected Answer Points:**
- **Diagnosis:**
  - 500K EPS × 5,000 rules = 2.5 billion rule evaluations per second — this is the bottleneck
  - Profile: is the bottleneck in rule evaluation, enrichment, or storage write?
  - Check Flink backpressure: which operators are slow?
- **Optimization:**
  1. **Rule pre-filtering:** Categorize rules by data source type. Windows process rules don't need to evaluate against DNS events. ~80% reduction in evaluations
  2. **Rule compilation:** Convert Sigma YAML to optimized Flink operators, not interpreted rules
  3. **Shared evaluation:** Many rules check the same field (e.g., `process_name`). Build a decision tree instead of evaluating each rule independently
  4. **Parallelism:** Partition events by customer, process each customer's events independently
  5. **Two-stage evaluation:** Stage 1 (fast): simple field matching. Stage 2 (slow): complex correlation only for events that pass stage 1
  6. **Enrichment optimization:** GeoIP and threat intel from in-memory stores, not external calls
- **Architecture change:**

  ```
  Events → Fast Filter (Stage 1: field match) → 95% eliminated
           → Enrichment (in-memory) 
           → Detection (Stage 2: complex rules) → Alerts
  ```
- **Expected result:** 15 min → < 1 min detection latency

---

### Question 3: Behavioral Interview — Incident Response
**Scenario:** It's 11 PM on a Friday. Your pipeline monitoring shows that ingestion for a major customer (a hospital) has dropped to zero. No events for 45 minutes. The customer's SOC is calling because they can't see any data.

**Question:** Walk through your response. What do you do, who do you contact, and how do you communicate?

**Expected Answer Points:**
- **Immediate (first 15 minutes):**
  - Acknowledge the issue, join the war room / incident channel
  - Check pipeline health: is it customer-specific or global?
  - Check Kafka: are events being produced to the customer's topic?
  - Check network: is the customer's data reaching our ingestion endpoint?
  - Check customer agent status: are agents reporting?
- **Communication:**
  - Acknowledge to customer: "We're aware and investigating, ETA for update: 30 minutes"
  - Internal escalation: page the on-call infrastructure engineer
  - Update stakeholders every 30 minutes until resolved
- **Diagnosis scenarios:**
  - Customer network issue → guide their IT team, provide diagnostic steps
  - Our ingestion layer issue → restart service, scale up, failover
  - Agent issue → remote agent diagnostics, push restart
  - Kafka issue → check broker health, topic availability
- **Recovery:**
  - Once data flow resumes, verify completeness (event count vs. expected)
  - Check for detection gaps: replay events through detection rules
  - Notify customer that data is flowing and any gap period
- **Post-incident:**
  - Root cause analysis document
  - Prevention measures (better monitoring, redundancy, alerting threshold)
  - Customer communication: formal summary of impact and remediation

---

### Question 4: Data Architecture Debate
**Scenario:** Your team is debating whether to build on Splunk (established, expensive) or build a custom solution using Kafka + Flink + Elasticsearch + S3 (flexible, cheaper, complex). The CTO wants your recommendation.

**Question:** Make the case for one approach. Consider cost, time to market, hiring, maintenance, and long-term scalability.

**Expected Answer Points:**

**Custom Stack (Recommended for MDR/security product company):**
- **Cost:** 3-5x cheaper at scale ($50K/month vs. $200K/month for 10TB/day)
- **Flexibility:** Can customize for multi-tenant, build proprietary detections, integrate ML
- **Scalability:** Kafka + Flink scales to millions of EPS; Splunk requires expensive licensing at scale
- **Ownership:** No vendor lock-in, data in your own infrastructure
- **Trade-offs:**
  - Slower time to market (3-6 months vs. weeks with Splunk)
  - Need to hire/train data engineers with streaming experience
  - Must build monitoring, management, and operational tooling
  - More operational burden (Kafka clusters, ES clusters, Flink jobs)

**Splunk (Recommended for internal SOC use):**
- **Speed:** Operational in weeks, not months
- **Maturity:** Battle-tested, large community, extensive app ecosystem
- **Hiring:** More Splunk admins available than Flink engineers
- **Support:** Vendor support for troubleshooting
- **Trade-offs:**
  - Extremely expensive at scale
  - Limited multi-tenant capability
  - Vendor lock-in (SPL queries don't transfer)

**Recommendation framework:**
- Building a security PRODUCT (MDR/XDR) → Custom stack
- Running an internal SOC → Splunk or Elastic
- Hybrid approach: Splunk for SOC + custom data lake for hunting/ML

---

### Question 5: Ethics & Privacy
**Scenario:** Your UEBA system flags a senior executive for anomalous behavior: accessing files at unusual hours, large data downloads, and emails to a personal account. The executive is the CISO's direct report. The data shows clear policy violations but could also indicate legitimate business activity.

**Question:** How do you handle this from a data engineering and ethical perspective?

**Expected Answer Points:**
- **Data engineering considerations:**
  - Verify data accuracy: are the anomaly scores correct? Are enrichment sources reliable?
  - Check for data quality issues: could this be a false positive from a system error?
  - Document the finding with full evidence chain
  - Ensure audit logging of who views this investigation data
- **Ethical handling:**
  - Follow the documented insider threat investigation policy (should exist before this situation)
  - Escalate to the appropriate authority (not directly to the CISO who manages the person)
  - Typically: Legal, HR, and a senior executive outside the chain of command
  - Maintain confidentiality — limit access to investigation data
  - Do NOT modify or suppress the alert because of the person's seniority
- **System design implications:**
  - UEBA should not have exemptions for senior executives (they're actually higher risk)
  - Access to investigation data should be logged and auditable
  - Insider threat investigations should have a separate access track (not visible to the subject's management chain)
  - Data retention for investigation: preserve evidence with legal hold
- **Key principle:** The system treats everyone equally regardless of rank. The investigation process has appropriate governance to handle sensitive cases.

## Review questions

**1. Is every disappearance a bug?**

A documented filter can intentionally exclude a row. Show accepted, filtered and quarantined totals separately.

**2. What does this test miss?**

Sets erase duplicates. Add multiplicity checks and field-level assertions for transformations.

**3. How do you make a demonstration repeatable?**

Ship synthetic fixtures, pinned dependencies, expected results and the exact run command.
