# Week 3 — SIEM, Detection Engineering & the SOC

> **Phase 1: Cybersecurity Foundations (Weeks 1–3)**  
> **Focus:** Understand how security teams detect and respond to threats, and how data engineering powers every part of this process  
> **Daily commitment:** 2–3 hours focused study + hands-on practice

---

## Day 11 (Mon) — SIEM Architecture & How SOCs Work

### What is a SIEM?

**Security Information and Event Management** — a platform that collects, normalizes, correlates, and analyzes security data from across an organization.

#### SIEM Core Functions
```
                    ┌─────────────────────────────────────────┐
                    │              SIEM Platform               │
                    │                                         │
Log Sources ──►     │  Collection → Parsing → Normalization   │
                    │       │                                 │
                    │       ▼                                 │
                    │  Indexing/Storage                       │
                    │       │                                 │
                    │       ├──► Correlation Engine            │
                    │       │         │                       │
                    │       │         ▼                       │
                    │       │    Alert Generation              │
                    │       │                                 │
                    │       ├──► Search/Query Interface        │
                    │       │                                 │
                    │       └──► Dashboards & Reports          │
                    └─────────────────────────────────────────┘
```

### Major SIEM Platforms

| Platform | Architecture | Query Language | Strengths |
|----------|-------------|----------------|-----------|
| **Splunk** | Indexer clusters | SPL | Mature ecosystem, flexible |
| **Microsoft Sentinel** | Cloud-native (Azure) | KQL (Kusto) | Azure/M365 integration |
| **Elastic Security** | Elasticsearch clusters | EQL, KQL, Lucene | Open source option |
| **Chronicle (Google)** | Cloud-native (GCP) | YARA-L, UDM search | Massive scale, fixed pricing |
| **IBM QRadar** | Appliance/VM | AQL | Enterprise-focused |
| **Sumo Logic** | Cloud-native | Proprietary | Cloud-born architecture |

### SIEM Architecture Deep Dive

#### Data Flow
```
1. Collection    → Agents, syslog receivers, API polling, webhooks
2. Parsing       → Extract fields from raw events (regex, Grok, JSON)
3. Normalization → Map to common schema (CIM, ECS, OCSF)
4. Enrichment    → Add context (GeoIP, threat intel, asset info)
5. Indexing      → Store for fast search (inverted index, columnar)
6. Correlation   → Match events against detection rules
7. Alerting      → Generate alerts for matches
8. Visualization → Dashboards, charts, investigation views
```

#### SIEM Scaling Challenges (Data Engineering Problems!)
- **Ingestion:** Handling 100K–1M+ EPS without data loss
- **Storage:** Petabytes of security data with retention requirements
- **Search:** Sub-second queries across months of data
- **Cost:** License costs often based on daily ingestion volume (GB/day)

### Security Operations Center (SOC) Structure

| Tier | Role | Responsibilities | Data Needs |
|------|------|------------------|------------|
| **L1 - Triage** | SOC Analyst | Initial alert review, false positive filtering | Alert details, context, playbooks |
| **L2 - Investigation** | Security Analyst | Deep investigation, impact assessment | Full event logs, correlation, timeline |
| **L3 - Hunting/Engineering** | Senior Analyst / Engineer | Threat hunting, detection development | Raw data access, ad-hoc queries, ML |
| **SOC Manager** | Management | Operations oversight, metrics | KPI dashboards, trend reports |

### Alert Lifecycle
```
Detection Rule Fires
        │
        ▼
    ┌─────────┐
    │  Alert   │ ← Auto-enriched with context
    │ Created  │
    └────┬────┘
         │
         ▼
    ┌─────────┐
    │  Triage  │ ← L1: Is this a true positive? (< 5 min)
    │  (L1)    │
    └────┬────┘
         │
    ┌────┴────┐
    │         │
    ▼         ▼
 False    True Positive
Positive      │
 (Close)      ▼
         ┌─────────┐
         │ Investigate│ ← L2: What's the scope? (15-60 min)
         │   (L2)    │
         └────┬────┘
              │
         ┌────┴────┐
         │         │
         ▼         ▼
     Benign    Incident
    (Close)       │
                  ▼
         ┌─────────────┐
         │   Response   │ ← Containment, eradication, recovery
         │   Actions    │
         └──────┬──────┘
                │
                ▼
         ┌─────────────┐
         │   Closure    │ ← Lessons learned, detection improvement
         │   & Review   │
         └─────────────┘
```

### Key SOC Metrics (Data Engineering Builds These!)
| Metric | Definition | Target |
|--------|-----------|--------|
| **MTTD** | Mean Time to Detect | Minutes to hours |
| **MTTR** | Mean Time to Respond | Hours to days |
| **Alert Volume** | Alerts per day/week | Manageable for team size |
| **False Positive Rate** | FP / (FP + TP) | < 20% ideally |
| **Escalation Rate** | L1 → L2 | 10-20% of alerts |
| **Detection Coverage** | % ATT&CK techniques covered | Growing over time |

### Hands-on Practice
- Set up Elastic Security (ELK stack) locally
- Ingest sample Windows and network logs
- Create a basic detection rule (e.g., failed login threshold)
- Build a simple SOC dashboard

---

## Day 12 (Tue) — Detection Engineering Fundamentals

### Detection Types

| Type | How It Works | Pros | Cons |
|------|-------------|------|------|
| **Signature-based** | Match known-bad patterns | Low false positives, fast | Misses unknown threats |
| **Anomaly-based** | Detect deviations from baseline | Catches novel attacks | High false positives |
| **Behavior-based** | Detect suspicious behavior sequences | Catches TTPs regardless of tools | Complex to build |
| **ML-based** | Learn patterns from data | Adapts over time | Black box, needs training data |

### Sigma Rules — Universal Detection Format

Sigma is a YAML-based format for writing detection rules that can be converted to any SIEM query language.

```yaml
title: Suspicious PowerShell Download Cradle
id: 3b6ab547-8ec2-4991-b9d2-2b06702a48d7
status: stable
description: Detects PowerShell commands used to download files from the internet
author: Security Team
date: 2024/01/15
references:
  - https://attack.mitre.org/techniques/T1059/001/
tags:
  - attack.execution
  - attack.t1059.001
  - attack.t1105
logsource:
  category: process_creation
  product: windows
detection:
  selection_powershell:
    Image|endswith:
      - '\powershell.exe'
      - '\pwsh.exe'
  selection_download:
    CommandLine|contains:
      - 'Invoke-WebRequest'
      - 'IWR'
      - 'wget'
      - 'curl'
      - 'DownloadFile'
      - 'DownloadString'
      - 'Invoke-RestMethod'
      - 'Net.WebClient'
      - 'Start-BitsTransfer'
  condition: selection_powershell and selection_download
falsepositives:
  - Legitimate software installation scripts
  - System administrators using PowerShell for management
level: medium
```

#### Sigma → SIEM Conversion
```
Sigma Rule → sigmac compiler → {Splunk SPL, KQL, EQL, Elasticsearch, QRadar AQL, etc.}
```

### YARA Rules — Pattern Matching for Files
```yara
rule Suspicious_PowerShell_Script {
    meta:
        description = "Detects obfuscated PowerShell scripts"
        author = "Security Team"
        severity = "high"
    strings:
        $enc1 = "FromBase64String" ascii nocase
        $enc2 = "-EncodedCommand" ascii nocase
        $enc3 = "[Convert]::" ascii nocase
        $iex = "Invoke-Expression" ascii nocase
        $iex2 = "IEX" ascii
    condition:
        ($enc1 or $enc2 or $enc3) and ($iex or $iex2)
}
```

### Snort/Suricata Rules — Network Detection
```
alert tcp $HOME_NET any -> $EXTERNAL_NET $HTTP_PORTS (
    msg:"ET MALWARE Cobalt Strike Beacon Activity";
    content:"GET"; http_method;
    content:"/api/"; http_uri;
    pcre:"/\/api\/[a-z0-9]{4}$/U";
    sid:2025001; rev:1;
)
```

### Detection-as-Code
Treating detection rules like software code:
- **Version control:** All rules in Git
- **Code review:** Peer review for new/modified rules
- **Testing:** Unit tests for detection logic (replay known-bad events)
- **CI/CD:** Automated deployment to SIEM
- **Documentation:** Each rule has description, ATT&CK mapping, false positive notes

### The Pyramid of Pain

```
                    ┌───────┐
                   │  TTPs  │  ← Hardest for attackers to change
                  ├─────────┤
                 │   Tools   │
                ├───────────┤
               │  Artifacts  │  (network patterns, registry keys)
              ├─────────────┤
             │    Domains    │
            ├───────────────┤
           │   IP Addresses  │
          ├─────────────────┤
         │   Hash Values     │  ← Trivial for attackers to change
         └──────────────────┘
```

**Key insight:** Detecting at the TTP level (behavior) is most valuable because attackers can't easily change their tactics. Hash-based detection is trivially evaded by recompiling malware.

### Hands-on Practice
Write 5 Sigma rules for:
1. **Brute force login** — Multiple failed logins followed by success
2. **Suspicious PowerShell** — Encoded commands, download cradles
3. **Lateral movement** — PsExec, remote service creation
4. **Data exfiltration** — Unusual outbound data volume
5. **Persistence** — New scheduled task or service creation

---

## Day 13 (Wed) — Alert Tuning, False Positives & Detection Metrics

### The False Positive Problem

**Alert fatigue** is the #1 operational challenge in security operations.

```
Average enterprise SOC: 10,000+ alerts/day
Typical false positive rate: 40-60%
Result: Analysts ignore alerts → real attacks missed
```

### Classification Matrix for Security

| | Predicted Positive (Alert) | Predicted Negative (No Alert) |
|---|---|---|
| **Actually Malicious** | True Positive (TP) ✅ | False Negative (FN) ❌ |
| **Actually Benign** | False Positive (FP) ❌ | True Negative (TN) ✅ |

### Precision vs. Recall in Security

```
Precision = TP / (TP + FP) → "Of alerts fired, how many are real?"
Recall    = TP / (TP + FN) → "Of real attacks, how many did we catch?"
```

| Scenario | Optimize For | Trade-off |
|----------|-------------|-----------|
| SOC with limited analysts | **Precision** | Miss some attacks but don't overwhelm team |
| Critical asset monitoring | **Recall** | More false positives but catch everything |
| Ransomware detection | **Recall** (high) | Can't afford to miss ransomware |
| Low-severity reconnaissance | **Precision** | OK to miss some scanning activity |

### Tuning Strategies

1. **Whitelisting/Allowlisting**
   - Exclude known-good processes, IPs, users from specific rules
   - Example: Exclude IT admin accounts from "suspicious remote access" rule
   - Risk: Over-whitelisting creates blind spots

2. **Threshold Adjustment**
   - Change from "1 failed login = alert" to "10 failed logins in 5 minutes = alert"
   - Use statistical analysis to set thresholds based on historical data

3. **Contextual Enrichment**
   - Add context before alerting: Is this a known admin? Is this during maintenance?
   - Business hours vs. off-hours: same activity may be suspicious only after hours

4. **Alert Correlation**
   - Multiple low-confidence alerts → one high-confidence alert
   - Example: Failed login + new process + outbound connection = compromised host

5. **Time-based Suppression**
   - Suppress alerts during known maintenance windows
   - Suppress duplicate alerts within a time window (deduplication)

### Detection Coverage Mapping

Map your detections against MITRE ATT&CK:

| ATT&CK Technique | Detection Rule | Data Source | Coverage |
|-------------------|---------------|-------------|----------|
| T1566.001 Phishing Attachment | Email gateway + sandbox analysis | Email logs | ✅ Good |
| T1059.001 PowerShell | ScriptBlock logging rule | Windows 4104 | ✅ Good |
| T1003.001 LSASS Memory | ProcessAccess to lsass.exe | Sysmon 10 | ✅ Good |
| T1048 Exfil over Alt Protocol | DNS tunneling detection | DNS logs | ⚠️ Partial |
| T1070.004 File Deletion | N/A | N/A | ❌ Gap |

### Data Quality → Detection Quality
```
Bad data in → Bad detections out
```
- Missing fields → Rules can't match
- Wrong timestamps → Correlation fails
- Duplicate events → False alert volume doubles
- Schema changes → Rules break silently

**The data engineer's direct impact:** Every improvement to data quality directly improves detection capability.

### Hands-on Practice
- Take 5 noisy detection rules
- Analyze their false positive patterns
- Implement tuning to reduce false positives by 80%
- Document before/after metrics

---

## Day 14 (Thu) — SOAR & Automated Response

### SOAR: Security Orchestration, Automation, and Response

#### Why SOAR?
- SOC teams can't manually investigate every alert
- Repetitive triage tasks can be automated
- Consistent response actions (no human error)
- Faster response time → reduced impact

### SOAR Architecture
```
SIEM Alert
    │
    ▼
┌─────────┐
│  SOAR   │
│ Platform │
│          │
│ ┌──────┐│    ┌────────────┐
│ │Play- ├┼───►│ Enrichment │ (VirusTotal, Shodan, WHOIS)
│ │book  ││    └────────────┘
│ │      ├┼───►│ EDR API    │ (Isolate host, kill process)
│ │Engine││    └────────────┘
│ │      ├┼───►│ Firewall   │ (Block IP, update rules)
│ │      ││    └────────────┘
│ │      ├┼───►│ Ticketing  │ (Create Jira/ServiceNow)
│ └──────┘│    └────────────┘
└─────────┘
```

### Major SOAR Platforms
| Platform | Vendor | Key Feature |
|----------|--------|-------------|
| **XSOAR** | Palo Alto Networks | 700+ integrations, marketplace |
| **Splunk SOAR** | Splunk (Cisco) | Deep SIEM integration |
| **Tines** | Tines | No-code workflow builder |
| **Swimlane** | Swimlane | Low-code, ML-assisted |
| **TheHive** | Open Source | Free, incident management |

### Playbook Design Example: Phishing Triage

```
Step 1: ALERT RECEIVED — Phishing email reported
    │
    ▼
Step 2: EXTRACT IOCs
    ├── Extract sender email address
    ├── Extract URLs from email body
    ├── Extract attachment hashes
    └── Extract sender IP from headers
    │
    ▼
Step 3: ENRICH
    ├── Check URLs against VirusTotal
    ├── Check sender IP against threat intel
    ├── Check domain age (WHOIS)
    ├── Detonate attachment in sandbox
    └── Check if sender is in address book
    │
    ▼
Step 4: SCORE & DECIDE
    ├── Calculate maliciousness score
    │
    ├── Score < 3 → Auto-close (likely benign)
    ├── Score 3-7 → Escalate to L1 with enrichment
    └── Score > 7 → Auto-contain + Alert L2
    │
    ▼
Step 5: CONTAIN (if malicious)
    ├── Block sender at email gateway
    ├── Block URLs at proxy/DNS
    ├── Search for email in all mailboxes (pull-back)
    ├── Scan endpoints that clicked URLs (EDR)
    └── Reset passwords for users who entered credentials
    │
    ▼
Step 6: DOCUMENT
    ├── Create incident ticket
    ├── Update threat intel with new IOCs
    └── Notify security awareness team
```

### When to Automate vs. When to Escalate

| Automate | Escalate to Human |
|----------|-------------------|
| IOC reputation lookups | Deciding to isolate production server |
| Alert enrichment with context | Employee termination for insider threat |
| Blocking known-malicious IPs | Incident communication to executives |
| Resetting compromised passwords | Legal and regulatory notification |
| Duplicate alert suppression | Complex multi-stage attack investigation |

### Hands-on Practice
- Design an automated phishing triage playbook
- Include: email analysis → IOC extraction → reputation check → containment → ticket creation
- Define decision points: when to auto-close, when to escalate

---

## Day 15 (Fri) — XDR, MDR & Modern Security Operations

### XDR: Extended Detection and Response

| Aspect | EDR | XDR |
|--------|-----|-----|
| **Scope** | Endpoints only | Endpoints + Network + Cloud + Email + Identity |
| **Correlation** | Endpoint events | Cross-source correlation |
| **Detection** | Endpoint behaviors | Multi-stage attack detection |
| **Response** | Isolate host, kill process | Unified response across all layers |

#### XDR Architecture
```
┌──────────────────────────────────────────────────┐
│                   XDR Platform                    │
│                                                  │
│  ┌──────┐  ┌────────┐  ┌───────┐  ┌──────────┐ │
│  │ EDR  │  │Network │  │ Cloud │  │  Email   │ │
│  │ Data │  │  Data  │  │ Data  │  │  Data    │ │
│  └──┬───┘  └───┬────┘  └──┬────┘  └────┬─────┘ │
│     │          │           │            │       │
│     └──────────┼───────────┼────────────┘       │
│                │           │                    │
│          ┌─────▼───────────▼─────┐              │
│          │  Correlation Engine   │              │
│          │  (Cross-source)       │              │
│          └──────────┬────────────┘              │
│                     │                           │
│          ┌──────────▼────────────┐              │
│          │  Unified Detection    │              │
│          │  & Response Actions   │              │
│          └───────────────────────┘              │
└──────────────────────────────────────────────────┘
```

### MDR: Managed Detection and Response

**What MDR companies do:** Provide 24/7 security monitoring, detection, and response as a service.

**Companies:** Arctic Wolf, CrowdStrike Falcon Complete, SentinelOne Vigilance, Expel, Red Canary

#### MDR Data Engineering Challenges

| Challenge | Description |
|-----------|-------------|
| **Multi-tenant scale** | Thousands of customers, each with unique environments |
| **Diverse integrations** | 100+ security tool integrations per platform |
| **Data volume** | Billions of events per day across all customers |
| **Real-time SLAs** | Detection and response within minutes |
| **Data isolation** | Strict tenant separation for security and compliance |
| **Customer onboarding** | New data sources, custom parsers, baseline building |
| **Coverage gaps** | Identifying which customers are missing critical data sources |

#### MDR Data Pipeline Architecture
```
Customer A ──► Agent/API ──►┐
Customer B ──► Agent/API ──►├──► Ingestion ──► Kafka ──► Processing ──► Detection ──► SOC
Customer C ──► Agent/API ──►│      Layer        │         Engine        Engine        │
         ...               ┘                    │                                    │
                                                ▼                                    ▼
                                          Data Lake                            Alert Queue
                                      (per-tenant                          (per-customer
                                       partitioned)                          routing)
```

### Telemetry Collection Challenges
1. **Agent deployment** — Getting agents installed on all customer endpoints
2. **Bandwidth** — Customers may have limited upload bandwidth
3. **Data quality** — Misconfigured agents, incomplete data, wrong timezone
4. **Coverage gaps** — Some endpoints not reporting, blind spots
5. **Log forwarding reliability** — Syslog over UDP = data loss

### Customer Onboarding Data Flow
```
1. Discover customer environment (asset types, security tools)
2. Configure data source integrations (API keys, syslog forwarding, agent deployment)
3. Verify data flow (first events received, field validation)
4. Build baselines (30-day learning period for anomaly detection)
5. Enable detection rules (tuned for customer's environment)
6. Continuous monitoring (data health checks, new source onboarding)
```

### Hands-on Practice
- Design a multi-tenant data architecture for an MDR platform
- Address: partitioning strategy, tenant isolation, access control, query routing
- Consider: 1,000 customers, 100TB/day total, 90-day retention, real-time detection

---

## Weekend — Review & Mini-Project

### Build a Mini SIEM
- Use Elastic Security / OpenSearch
- Ingest Windows + network logs (sample data from Mordor/Security Datasets)
- Write 10 detection rules covering different ATT&CK techniques
- Create a SOC dashboard with:
  - Alert volume over time
  - Top triggered rules
  - Top attacking IPs
  - Alert severity distribution
- Document: "What data engineering problems does a SIEM solve?"

---

## Scenario-Based Interview Questions

### Question 1: SIEM Performance Optimization
**Scenario:** Your company's Splunk deployment is struggling. Search times have degraded from 5 seconds to 3 minutes for common SOC queries. The daily ingestion has grown from 500GB/day to 2TB/day over the past year. Analysts are frustrated and considering leaving.

**Question:** How would you diagnose and fix this performance problem? What are the potential root causes and solutions?

**Expected Answer Points:**
- **Diagnosis:**
  - Check indexer CPU, memory, disk I/O utilization
  - Analyze search scheduler — how many concurrent searches?
  - Identify most expensive searches (search.log)
  - Check bucket replication and data distribution across indexers
  - Verify data is being distributed across all indexers (not hotspot)
- **Root causes & fixes:**
  1. **Indexer capacity:** Add more indexers to distribute load (horizontal scaling)
  2. **Inefficient searches:** Audit top 20 queries — optimize with specific index/sourcetype, time range, field extraction at search time vs. index time
  3. **Summary indexing:** Pre-compute common aggregations (alert counts, top IPs) into summary indexes
  4. **Data model acceleration:** Enable acceleration for CIM-compliant data models
  5. **Data tiering:** Move old data to frozen tier (S3 SmartStore) — keep only 30 days hot
  6. **Data reduction:** Filter out high-volume low-value logs at ingestion (e.g., verbose debug logs, known-benign events)
  7. **Architecture shift:** Consider moving to a lakehouse architecture (Parquet + Spark) for batch analytics, keep SIEM for real-time only

---

### Question 2: Detection Engineering Lifecycle
**Scenario:** Your detection engineering team writes Sigma rules and manually deploys them to Splunk. Recently, a rule was deployed with a bug that generated 50,000 false positive alerts over a weekend, overwhelming the SOC. There's no testing or review process.

**Question:** Design a Detection-as-Code pipeline with proper CI/CD, testing, and quality gates.

**Expected Answer Points:**
- **Repository structure:**
  ```
  detection-rules/
  ├── rules/
  │   ├── credential_access/
  │   │   └── T1003_lsass_memory.yml
  │   ├── execution/
  │   │   └── T1059_powershell_download.yml
  │   └── lateral_movement/
  │       └── T1021_psexec.yml
  ├── tests/
  │   ├── test_data/  (sample events that should trigger)
  │   └── test_runner.py
  ├── tuning/
  │   └── allowlists.yml
  └── .github/workflows/
      └── detection-pipeline.yml
  ```
- **CI/CD pipeline:**
  1. **Lint:** Validate Sigma YAML syntax, required fields (title, ID, ATT&CK tags)
  2. **Unit test:** Replay known-bad events → rule should fire. Replay known-good → should NOT fire
  3. **Backtesting:** Run rule against 7 days of historical data → check alert volume is reasonable (< threshold)
  4. **Peer review:** At least one detection engineer reviews before merge
  5. **Staged deployment:** Deploy to dev SIEM → validate for 24 hours → deploy to production
  6. **Monitoring:** Track alert volume for new rules in first 48 hours → auto-disable if exceeds threshold
- **Quality gates:**
  - Every rule must have at least 2 true positive test cases and 2 false positive test cases
  - Backtesting must show < 100 alerts/day (configurable threshold)
  - ATT&CK technique tag is required
  - False positive notes are required

---

### Question 3: SOC Metrics Dashboard
**Scenario:** The CISO wants a dashboard showing SOC performance metrics. Currently, there's no visibility into how the team is performing — no MTTD, MTTR, or false positive tracking.

**Question:** Design the data pipeline that would power this metrics dashboard. What data do you need, where does it come from, and how do you calculate each metric?

**Expected Answer Points:**
- **Data sources needed:**
  - SIEM alert data (alert timestamp, severity, rule name, assigned analyst)
  - Ticketing system (incident creation time, status changes, resolution time, analyst actions)
  - Detection rule metadata (ATT&CK mapping, data source, last updated)
  - Analyst feedback (true positive / false positive classification)
- **Pipeline design:**
  ```
  SIEM Alerts → Kafka → Enrichment (join with ticket data) → Metrics Aggregation → Dashboard DB
  Ticket System → CDC/API polling → Kafka → Same pipeline
  ```
- **Key metrics and calculations:**
  | Metric | Calculation | Data Source |
  |--------|------------|-------------|
  | MTTD | detection_time - attack_start_time | Incident timeline |
  | MTTR | resolution_time - alert_time | Ticket lifecycle |
  | False Positive Rate | FP_count / (FP_count + TP_count) per rule | Analyst classification |
  | Alert Volume | COUNT(*) per day/week | SIEM alerts |
  | Escalation Rate | L2_alerts / total_alerts | Alert routing data |
  | Coverage | Rules with hits / ATT&CK techniques | Detection rule metadata |
  | Analyst Efficiency | Alerts closed per analyst per shift | Ticket + analyst data |

---

### Question 4: Alert Fatigue Resolution
**Scenario:** Your SOC team processes 15,000 alerts per day with a 65% false positive rate. Analysts spend most of their time on false positives and frequently miss true positives. Two senior analysts have resigned due to burnout.

**Question:** How would you use data engineering to reduce alert fatigue? Propose both short-term and long-term solutions.

**Expected Answer Points:**
- **Short-term (1-2 weeks):**
  - Analyze top 10 noisiest rules — identify false positive patterns
  - Build allowlists from analyst feedback (e.g., specific IPs, users, processes they always mark as FP)
  - Implement alert deduplication (same source+destination+rule within 5 minutes = one alert)
  - Add enrichment: if the source IP is a known admin workstation, auto-lower severity
- **Medium-term (1-2 months):**
  - Build an alert scoring model: combine rule severity + threat intel match + asset criticality + behavioral anomaly → single score
  - Implement alert correlation: 5 related low-confidence alerts → 1 high-confidence incident
  - Create a feedback loop: analysts classify TP/FP → data feeds into automated tuning
  - Build a "noise ratio" dashboard per rule — auto-flag rules with >50% FP rate for review
- **Long-term (3-6 months):**
  - ML-based alert triage: train a model on analyst decisions to auto-classify alerts
  - SOAR integration: automate enrichment and triage for common alert types
  - Shift from IOC-based to behavior-based detection (higher up the Pyramid of Pain)
  - Implement UEBA to reduce reliance on threshold-based rules

---

### Question 5: Multi-Tenant Detection Architecture
**Scenario:** You work at an MDR company with 500 customers. Each customer has different security tools, different baseline behaviors, and different compliance requirements. You need to run detection rules that work across all customers while also supporting customer-specific tuning.

**Question:** Design the detection data architecture that supports both universal and customer-specific detection.

**Expected Answer Points:**
- **Architecture layers:**
  1. **Universal rules layer:** Core detections that apply to all customers (e.g., "known malware hash detected"). Managed centrally by detection engineering team
  2. **Category rules layer:** Rules for specific tool types (e.g., "CrowdStrike-specific detections"). Applied based on customer's installed tools
  3. **Customer-specific tuning layer:** Per-customer allowlists, threshold overrides, custom rules
- **Data model:**
  ```
  normalized_events (partitioned by customer_id, date)
  ├── Common schema (OCSF/ECS) across all customers
  ├── Customer metadata joined at query time
  └── Source-specific fields preserved in a dynamic column
  
  detection_rules
  ├── rule_id, rule_name, logic, severity
  ├── scope: global / category / customer-specific
  └── customer_overrides: {customer_id: {threshold: X, allowlist: [...]}}
  
  customer_baselines
  ├── customer_id, metric, baseline_value, std_dev
  └── Recomputed weekly
  ```
- **Execution:**
  - Global rules run on the full stream (Flink/Spark), partitioned by customer
  - Customer baselines used for anomaly-based rules (normal login hours, typical data volumes)
  - Customer-specific tuning applied as post-filters on alert output
- **Challenges:**
  - Noisy neighbor: one customer's high volume shouldn't delay detection for others
  - Baseline cold start: new customers need 30 days before anomaly detection works
  - Rule testing: must validate rules don't generate excessive alerts for any single customer

---

### Question 6: SOAR Playbook Design
**Scenario:** Your company experiences ~50 "compromised credential" alerts per day. The current manual process takes an L1 analyst 30 minutes per alert: check the user in AD, check login history, check if MFA was used, check the source IP reputation, and decide whether to reset the password.

**Question:** Design a SOAR playbook that automates this workflow. What would you automate fully vs. leave for human decision?

**Expected Answer Points:**
- **Fully automated (no human needed):**
  - Extract user and source IP from alert
  - Query Azure AD for user details (department, role, last password change)
  - Query login history for last 30 days (normal IPs, locations, devices)
  - Check source IP against threat intel (VirusTotal, AbuseIPDB, internal blocklist)
  - Check GeoIP — is the location consistent with user's normal locations?
  - Check MFA status — was MFA satisfied for this session?
  - Score the alert based on enrichment results
- **Semi-automated (present to analyst with recommendation):**
  - If score is MEDIUM: present enriched context + recommendation to analyst
  - Analyst clicks "Confirm Compromise" or "Mark Benign"
- **Automated response (after confirmation):**
  - Reset user password
  - Revoke active sessions (Azure AD)
  - Enable MFA if not already enabled
  - Block source IP at firewall (if external)
  - Create incident ticket
  - Notify user's manager
- **Fully automated closure:**
  - If MFA was used AND source IP is known-good AND location is normal → auto-close as benign
- **Metrics:** Should reduce average handling time from 30 min to ~2 min (auto-close) or ~5 min (analyst review)

---

### Question 7: XDR Correlation
**Scenario:** An attacker sends a phishing email to an employee. The employee clicks the link, downloads malware, the malware establishes a C2 connection, performs credential dumping, moves laterally via RDP to a server, and exfiltrates data to a cloud storage service.

**Question:** Map this attack to the data sources that would detect each stage. How would you correlate events across these different sources to construct the full attack story?

**Expected Answer Points:**
| Attack Stage | Data Source | Detection |
|-------------|-------------|-----------|
| Phishing email | Email gateway logs | Malicious URL/attachment detected |
| Link clicked | Proxy/web logs | User visited malicious domain |
| Malware download | EDR (Sysmon Event 11) | New file created in Downloads |
| Malware execution | EDR (Sysmon Event 1) | Suspicious process started |
| C2 connection | Network/DNS logs, EDR (Sysmon Event 3) | Beaconing to known-bad domain |
| Credential dumping | EDR (Sysmon Event 10) | Process accessing LSASS |
| Lateral movement (RDP) | Windows Event 4624 (Type 10) | RDP from workstation to server |
| Data exfiltration | Proxy logs, NetFlow | Large upload to cloud storage |

- **Correlation approach:**
  - Link email recipient → workstation (from asset inventory)
  - Link workstation → process events (EDR, by hostname + time window)
  - Link process → network connections (Sysmon Event 3 or proxy logs)
  - Link source workstation → destination server (Windows auth logs + EDR)
  - Use time-based windowing: events within N minutes on related hosts
  - **Entity graph:** User → Workstation → Processes → Network Connections → Destination Hosts
- **The data engineering challenge:** All these events live in different systems with different schemas. Normalization to a common schema + entity resolution is essential for cross-source correlation.
