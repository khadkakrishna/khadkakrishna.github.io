# Cybersecurity for Senior Data Engineers — 12-Week Study Plan

> **TLDR:** A 12-week, hands-on path from security fundamentals to building and scaling the detection, telemetry, and analytics platforms that security companies run on.

---

## Who This Plan Is For

This plan targets a senior data or backend engineer working at (or interviewing with) a security company such as an MDR provider, EDR vendor, or SIEM/XDR platform. You already know how to build pipelines, model data, and run distributed systems. What you need is the **domain**: what the telemetry means, what attackers do, how detections are written, and why security data has requirements (latency, retention, tenant isolation, chain of custody) that ordinary analytics data does not.

The guiding idea throughout: **in a security company, the data platform is the product.** Every detection, investigation, and customer report is only as good as the telemetry you collect, normalize, enrich, and make queryable.

### Prerequisites

| Area | What you should already be comfortable with |
|------|---------------------------------------------|
| Programming | Python 3.11+ (standard library, `pandas` or `polars`), basic shell |
| SQL | Joins, window functions, aggregation over time buckets |
| Data engineering | Batch vs. streaming, Kafka basics, columnar formats (Parquet), partitioning |
| Cloud | One major cloud (AWS/Azure/GCP), IAM basics, object storage |
| Networking | Helpful but not required; Week 1 covers what you need |

If SQL or pipeline fundamentals are rusty, the [data-engineering plan](../data-engineering/8-week-study-plan.md) is a good companion, especially [SQL mastery](../data-engineering/week-2-sql-mastery-and-database-internals.md) and [governance and security](../data-engineering/week-7-data-governance-quality-and-security.md).

### Outcomes

By the end of the 12 weeks you should be able to:

- Explain an attack end to end (kill chain and MITRE ATT&CK) and name the telemetry that would reveal each stage.
- Read raw Windows, Linux, network, and cloud logs and know which fields matter for detection.
- Design a multi-tenant security data lake: ingestion, normalization (OCSF/ECS), enrichment, hot/cold storage, and query.
- Write and tune detections (Sigma, SQL, KQL) and reason about false positives, coverage, and alert fatigue.
- Secure the pipeline itself: encryption, secrets, least privilege, audit trails, and compliance-driven retention.
- Discuss ML for security (anomaly detection, UEBA) with realistic expectations about labels and drift.
- Hold your own in system-design and scenario interviews for senior security data roles.

---

## The Plan at a Glance

```mermaid
flowchart LR
    P1["Phase 1: Foundations (Weeks 1-3)"] --> P2["Phase 2: Security Data Engineering (Weeks 4-6)"]
    P2 --> P3["Phase 3: Advanced Domains (Weeks 7-9)"]
    P3 --> P4["Phase 4: ML, Scale and Career (Weeks 10-12)"]
```

### Phase 1: Cybersecurity Foundations (Weeks 1–3)

Learn the vocabulary and the raw material. Week 1 covers how attacks work and how networks are defended; Week 2 covers the logs those attacks leave behind; Week 3 covers how a SOC turns those logs into alerts and decisions.

| Week | Focus | File |
|------|-------|------|
| **1** | Security Fundamentals & Threat Landscape | [week-01](week-01-security-fundamentals-threat-landscape.md) |
| **2** | Security Logging, Telemetry & Data Sources | [week-02](week-02-security-logging-telemetry-data-sources.md) |
| **3** | SIEM, Detection Engineering & SOC Operations | [week-03](week-03-siem-detection-engineering-soc.md) |

### Phase 2: Data Engineering in Cybersecurity (Weeks 4–6)

Apply your core skills to the domain: high-throughput ingestion, enrichment, multi-tenant storage, behavioural analytics, and protecting the sensitive data you hold.

| Week | Focus | File |
|------|-------|------|
| **4** | Security Data Pipelines & Architecture | [week-04](week-04-security-data-pipelines-architecture.md) |
| **5** | Security Data Modeling & Analytics (UEBA) | [week-05](week-05-security-data-modeling-analytics.md) |
| **6** | Data Security & Securing Pipelines | [week-06](week-06-data-security-securing-pipelines.md) |

### Phase 3: Advanced Cybersecurity Domains (Weeks 7–9)

Go deep on the three telemetry families that dominate MDR/XDR products (endpoint, cloud, network) and on what happens after an alert fires: incident response, forensics, and threat intelligence.

| Week | Focus | File |
|------|-------|------|
| **7** | Endpoint Security & EDR Data | [week-07](week-07-endpoint-security-edr-data.md) |
| **8** | Cloud Security & Network Security Data | [week-08](week-08-cloud-network-security-data.md) |
| **9** | Incident Response, Forensics & Threat Intel | [week-09](week-09-incident-response-forensics-threat-intel.md) |

### Phase 4: ML, Scale & Career Growth (Weeks 10–12)

Finish with the hardest engineering problems (ML in an adversarial setting, petabyte-scale cost and performance) and a capstone that ties everything together.

| Week | Focus | File |
|------|-------|------|
| **10** | ML/AI for Cybersecurity | [week-10](week-10-ml-ai-for-cybersecurity.md) |
| **11** | Scale, Performance & Production Systems | [week-11](week-11-scale-performance-production.md) |
| **12** | Career Growth, Certifications & Capstone | [week-12](week-12-career-growth-certifications-capstone.md) |

---

## How to Use This Plan

### Weekly Rhythm

Each week has five study days (Mon–Fri, 2–3 hours each) plus a weekend mini-project. Days are numbered continuously across the plan (Week 2 starts at Day 6), so you can reference "Day 17" unambiguously in your notes.

| Time | Activity | Tip |
|------|----------|-----|
| 0:00–0:30 | Read the day's concepts | Read for mechanism: ask "why does this work, and how would an attacker break it?" |
| 0:30–1:30 | Hands-on practice | Run the code; change inputs; break it on purpose |
| 1:30–2:00 | Review questions | Answer aloud before reading the answer, as you would in an interview |
| Weekend | Mini-project + review | Build something you can show and explain |

### Study Tactics That Work

- **Always connect a concept to telemetry.** For every attack technique, ask: which log source sees it, which fields prove it, and what would a false positive look like?
- **Keep a running lab.** A single Linux VM (plus a Windows VM from Week 2) with Zeek, Suricata, and Sysmon is enough for most of the plan. Public sample datasets work when you cannot generate your own.
- **Write your own cheat sheets.** Event IDs, ATT&CK technique IDs, and schema fields stick far better when you have typed them yourself.
- **Practise system design out loud.** The weekly scenario questions are written in interview format; time-box each to 15 minutes and sketch the architecture.
- **Do not skip the weekends.** The mini-projects build on each other and become your capstone in Week 12.

### Suggested Lab Setup

```bash
# Ubuntu/Debian VM: network security monitoring tools used in Weeks 1, 2, and 8
sudo apt-get update
sudo apt-get install -y wireshark tshark tcpdump nmap suricata jq python3-venv
# Zeek is packaged separately; follow the official install guide for your distro.

python3 -m venv ~/seclab && source ~/seclab/bin/activate
pip install pandas pyarrow duckdb
```

---

## Key Frameworks You Will Use Repeatedly

| Framework | What it is | Why a data engineer cares |
|-----------|-----------|---------------------------|
| **MITRE ATT&CK** | A knowledge base of adversary tactics (goals) and techniques (methods), with IDs like `T1059.001` | The shared language for detection coverage; you will tag every detection and dataset with technique IDs |
| **Cyber Kill Chain** | Lockheed Martin's seven-stage model of an intrusion | A simpler mental model for explaining where in an attack a control or detection sits |
| **OCSF** | Open Cybersecurity Schema Framework: vendor-neutral event classes and fields | A canonical schema for normalizing heterogeneous logs; used by AWS Security Lake |
| **ECS / Splunk CIM** | Elastic Common Schema and Splunk's Common Information Model | Alternative normalization schemas you will meet in existing SIEM deployments |
| **Sigma** | A YAML format for vendor-neutral detection rules | Lets detections be written once and compiled to SQL, KQL, SPL, and others |
| **STIX/TAXII** | A data model (STIX) and transport protocol (TAXII) for threat intelligence | How threat-intel feeds arrive in your enrichment pipelines |
| **NIST CSF 2.0** | Six functions: Govern, Identify, Protect, Detect, Respond, Recover | Frames how the security programme, and your platform, deliver value |

Official references worth bookmarking: [MITRE ATT&CK](https://attack.mitre.org/), [OCSF schema browser](https://schema.ocsf.io/), [Sigma](https://github.com/SigmaHQ/sigma), and [NIST CSF](https://www.nist.gov/cyberframework).

---

## Review questions

**1. Why does a security company treat its data platform as part of the product rather than as internal tooling?**
Detections, investigations, and customer reports are all queries over telemetry. If ingestion drops events, normalization mislabels fields, or enrichment is stale, detections silently miss attacks. Data quality failures in a security platform become missed breaches, which is the core thing customers pay to avoid.

**2. What is the difference between MITRE ATT&CK and the Cyber Kill Chain, and when would you use each?**
The Kill Chain is a linear, seven-stage model of an intrusion, good for explaining an attack narrative or where a control sits. ATT&CK is a non-linear matrix of tactics and hundreds of techniques with IDs, good for measuring detection coverage and tagging data. Use the Kill Chain to communicate; use ATT&CK to engineer and measure.

**3. Why normalize logs to a schema like OCSF or ECS instead of querying vendor formats directly?**
Each vendor names the same concept differently (source IP can be `src`, `id.orig_h`, `sourceIPAddress`, and more). Without normalization, every detection must be rewritten per source and cross-source correlation is fragile. A canonical schema lets one rule run across all sources and makes onboarding a new source a mapping exercise rather than a rewrite of detections.

**4. What makes security data different from typical business analytics data?**
It is high-volume and append-only, arrives late and out of order, must be queryable both in near real time (detection) and over long horizons (investigation, often months back), is adversarial (attackers try to evade or tamper with it), and often has legal retention and chain-of-custody requirements. It is also usually multi-tenant at MDR/XDR vendors, so isolation failures are severe.

**5. In this plan, why are logging and telemetry (Week 2) taught before detection engineering (Week 3)?**
A detection is only as good as the data it runs on. You need to know what each event actually records, what is missing by default (for example, command lines in Windows 4688 require a policy change), and how fields are populated before you can write rules that are both accurate and low in false positives.

**6. What should a strong answer to a security data system-design interview question include?**
Clarify scale (events per second, tenants, retention), then cover collection, transport (for example Kafka), parsing and normalization, enrichment, hot and cold storage tiers, detection (streaming and batch), query/investigation access, tenant isolation, security of the pipeline itself, data quality monitoring, and cost. Name the trade-offs explicitly, such as latency versus cost and agent-side filtering versus completeness.

**7. Why is STIX/TAXII relevant to a data engineer rather than only to threat-intel analysts?**
Threat intelligence is an enrichment input. Engineers must ingest TAXII feeds, parse STIX objects (indicators, relationships), deduplicate and expire indicators, and join them against high-volume telemetry efficiently, which raises the same freshness, scale, and data quality concerns as any other pipeline.
