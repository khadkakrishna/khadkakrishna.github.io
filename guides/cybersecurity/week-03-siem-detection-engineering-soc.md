# Week 3 — SIEM, Detection Engineering & the SOC

> **TLDR:** How SIEMs, detection rules, SOAR playbooks and MDR platforms turn raw security telemetry into triaged alerts and response, and the data-engineering problems hiding underneath each of them.

- **Phase:** 1 — Cybersecurity Foundations (Weeks 1–3)
- **Focus:** Understand how security teams detect and respond to threats, and how data engineering powers every part of that process.
- **Daily commitment:** 2–3 hours of focused study plus hands-on practice.
- **Builds on:** [Week 2 — Security logging & telemetry](week-02-security-logging-telemetry-data-sources.md). **Leads into:** [Week 4 — Security data pipelines](week-04-security-data-pipelines-architecture.md).

---

## How to use this week

Each day has the same shape: core ideas explained, worked examples you can run or adapt, and a hands-on block. The thread running through the whole week is a single question: **what has to be true about the data for a detection to work?** A SIEM, a Sigma rule, a SOAR playbook and an MDR platform are all answers to that question at different layers. By Friday you should be able to explain the full path from a Windows event on a laptop to an analyst closing a ticket, and say where each piece breaks at scale.

| Day | Topic | Hands-on output |
|-----|-------|-----------------|
| Mon | SIEM architecture and the SOC | Local Elastic stack with sample logs and a first rule |
| Tue | Detection engineering fundamentals | Five Sigma rules, converted to two SIEM languages |
| Wed | Tuning, false positives, metrics | Before/after tuning report for noisy rules |
| Thu | SOAR and automated response | Phishing triage playbook with scoring logic |
| Fri | XDR, MDR and multi-tenant operations | Multi-tenant MDR data architecture sketch |
| Weekend | Mini-SIEM project | Ten rules, a SOC dashboard, a write-up |

---

## Day 11 (Mon) — SIEM Architecture & How SOCs Work

### What a SIEM actually is

**Security Information and Event Management** is a platform that collects, normalizes, correlates and analyzes security data from across an organization. The name merges two older product categories:

- **SIM (Security Information Management):** long-term storage, search and compliance reporting over logs.
- **SEM (Security Event Management):** near-real-time correlation and alerting.

That split still explains most SIEM design tension today. The SIM half wants cheap, durable, searchable storage over months or years. The SEM half wants low-latency streaming evaluation of rules over the last few minutes. A single system that does both is expensive, which is why modern architectures increasingly separate them: a streaming detection layer plus a lakehouse for history (covered in Week 4).

From a data engineer's point of view a SIEM is a **domain-specific log analytics database** with a rule engine, a case-management UI and a library of parsers bolted on. Almost every SIEM problem you will be asked about in an interview (slow searches, missed detections, ingest cost) is a data problem in disguise.

### SIEM core functions

```
                    ┌─────────────────────────────────────────┐
                    │              SIEM Platform              │
                    │                                         │
Log Sources ──►     │  Collection → Parsing → Normalization   │
                    │       │                                 │
                    │       ▼                                 │
                    │  Indexing/Storage                       │
                    │       │                                 │
                    │       ├──► Correlation Engine           │
                    │       │         │                       │
                    │       │         ▼                       │
                    │       │    Alert Generation             │
                    │       │                                 │
                    │       ├──► Search/Query Interface       │
                    │       │                                 │
                    │       └──► Dashboards & Reports         │
                    └─────────────────────────────────────────┘
```

### The SIEM data flow, stage by stage

```mermaid
flowchart LR
    A["Sources: endpoints, firewalls, cloud, IdP"] --> B["Collection"]
    B --> C["Parsing"]
    C --> D["Normalization (CIM / ECS / OCSF)"]
    D --> E["Enrichment (GeoIP, TI, assets)"]
    E --> F["Indexing and storage"]
    E --> G["Streaming correlation"]
    F --> H["Scheduled searches"]
    G --> I["Alerts"]
    H --> I
    I --> J["Case management / SOAR"]
    F --> K["Hunting and dashboards"]
```

1. **Collection** — agents (Splunk Universal Forwarder, Elastic Agent, Azure Monitor Agent), syslog receivers, API polling of SaaS audit logs, cloud-native pipes (CloudTrail to S3, Event Hubs). The key design question is **push vs. pull**: push (syslog, agents) gives low latency but you must handle bursts; pull (API polling) gives you control of pace but adds latency and rate-limit headaches.
2. **Parsing** — extracting fields from raw text: regex, Grok patterns, JSON/XML decoding, key=value splitting. Parsing is where silent failures happen; a vendor firmware update changes a log format, the regex stops matching, and every rule that depends on `src_ip` quietly goes blind.
3. **Normalization** — mapping vendor-specific fields into a common schema so one rule can work across vendors. Splunk uses the **Common Information Model (CIM)**, Elastic uses **Elastic Common Schema (ECS)**, and the vendor-neutral **Open Cybersecurity Schema Framework (OCSF)** is used by AWS Security Lake and others. Without normalization you write one "failed login" rule per vendor.
4. **Enrichment** — adding context the raw event lacks: GeoIP for IPs, threat-intel matches, asset criticality from the CMDB, user department from the identity provider. Enrichment at ingest is faster at query time but freezes context at ingest time (an IP that becomes malicious tomorrow is not flagged in yesterday's data); enrichment at query time is always current but costs CPU on every search.
5. **Indexing** — Splunk builds a time-bucketed inverted index over raw events; Elastic builds Lucene inverted indexes plus columnar doc values; cloud-native SIEMs (Sentinel on Azure Data Explorer, Google SecOps) use columnar stores. Inverted indexes are excellent at "find events containing this token"; columnar stores are excellent at "aggregate this field over billions of rows". Security workloads need both, which is why no single storage engine wins everywhere.
6. **Correlation** — evaluating detection logic. Two execution models exist: **scheduled searches** (run a query every 5 minutes over the last 5–10 minutes) and **streaming rules** (evaluate each event as it arrives, keeping state in memory). Scheduled searches are simple but have a latency floor and a gap problem (late-arriving events can fall between windows); streaming is low-latency but state management is hard.
7. **Alerting** — creating an alert record with the matched events, severity, and entity fields, then deduplicating and routing it.
8. **Visualization and investigation** — dashboards, timelines, pivoting from an alert to the raw events around it.

### Schemas in practice: one event, three shapes

The same Windows failed logon (Event ID 4625) looks different depending on the schema. A small normalizer shows what "normalization" means concretely:

```python
# normalize_4625.py — map a raw Windows 4625 event into ECS-style fields
raw = {
    "EventID": 4625,
    "TimeCreated": "2026-03-02T09:14:07.123Z",
    "Computer": "WS-0142.corp.example.com",
    "TargetUserName": "alice",
    "TargetDomainName": "CORP",
    "IpAddress": "203.0.113.50",
    "LogonType": 3,
    "Status": "0xc000006d",
}

def to_ecs(evt: dict) -> dict:
    return {
        "@timestamp": evt["TimeCreated"],
        "event": {
            "code": str(evt["EventID"]),
            "category": ["authentication"],
            "outcome": "failure" if evt["EventID"] == 4625 else "success",
        },
        "host": {"name": evt["Computer"]},
        "user": {"name": evt["TargetUserName"].lower(), "domain": evt["TargetDomainName"]},
        "source": {"ip": evt["IpAddress"]},
        "winlog": {"logon": {"type": evt["LogonType"]}, "event_data": {"Status": evt["Status"]}},
    }

import json
print(json.dumps(to_ecs(raw), indent=2))
```

The important design choices are visible even in this toy: user names are lower-cased so `Alice` and `alice` correlate, the original vendor field is kept under a vendor namespace (`winlog.*`) instead of being thrown away, and `event.outcome` is derived rather than copied. Real normalizers also have to handle `IpAddress = "-"` (local logons), which is a classic source of parse errors when the target field is typed as an IP.

### Major SIEM platforms

| Platform | Architecture | Query language | Strengths and trade-offs |
|----------|-------------|----------------|--------------------------|
| **Splunk Enterprise / Cloud** | Indexer clusters, search heads, optional SmartStore on object storage | SPL | Mature, very flexible schema-on-read; ingest-based licensing gets expensive at scale |
| **Microsoft Sentinel** | Cloud-native on Log Analytics / Azure Data Explorer | KQL (Kusto Query Language) | Deep Azure and M365 integration; cost depends on table tier and retention choices |
| **Elastic Security** | Elasticsearch clusters | EQL, ES\|QL, KQL (Kibana Query Language), Lucene | Self-hostable, strong EQL sequence detection; you own cluster operations |
| **Google Security Operations (formerly Chronicle)** | Cloud-native on Google infrastructure | YARA-L 2.0, UDM search | Built for very large retention and fast search over normalized UDM data |
| **IBM QRadar** | Appliance / VM heritage | AQL | Long-standing enterprise and compliance footprint |
| **Sumo Logic** | Cloud-native SaaS | Sumo Logic query language | Cloud-born, log analytics and SIEM in one service |

A naming trap worth knowing: **"KQL" means two different languages.** In Microsoft Sentinel it is the Kusto Query Language (pipe-based analytics). In Elastic/Kibana it is the Kibana Query Language (a simple filter syntax). Interviewers sometimes use the ambiguity to check whether you have actually used both.

### The same question in three languages

"Show source IPs with more than 10 failed logons to a single account in any 5-minute window over the last 24 hours."

```spl
index=wineventlog EventCode=4625 earliest=-24h
| bin _time span=5m
| stats count AS failures dc(host) AS hosts BY _time, user, src_ip
| where failures > 10
| sort - failures
```

```kql
SecurityEvent
| where TimeGenerated > ago(24h)
| where EventID == 4625
| summarize Failures = count(), Hosts = dcount(Computer)
    by bin(TimeGenerated, 5m), TargetAccount, IpAddress
| where Failures > 10
| order by Failures desc
```

```sql
-- The same logic over a normalized lakehouse table (Spark SQL / Databricks SQL)
SELECT window(event_time, '5 minutes') AS bucket,   -- struct<start, end>
       user_name, src_ip,
       COUNT(*)                   AS failures,
       COUNT(DISTINCT host_name)  AS hosts
FROM   security.auth_events
WHERE  event_time >= current_timestamp() - INTERVAL 24 HOURS
  AND  outcome = 'failure'
GROUP  BY window(event_time, '5 minutes'), user_name, src_ip
HAVING COUNT(*) > 10
ORDER  BY failures DESC;
```

Note the fixed-bucket pitfall shared by all three: 6 failures at 09:04 and 6 at 09:06 fall into different 5-minute buckets and never cross the threshold. Production rules either use sliding windows (`streamstats time_window=5m` in SPL, hopping windows in streaming engines) or a shorter bucket with a longer lookback.

### Why SIEMs struggle at scale

These are data engineering problems first and security problems second:

- **Ingestion bursts.** Event rates are spiky: a misbehaving domain controller or a worm can multiply volume in minutes, exactly when you most need the data. Ingestion must buffer (Kafka, Event Hubs, persistent queues) rather than drop.
- **Storage and retention.** Compliance regimes and incident investigations want months to years of data, but only the most recent days are searched heavily. That access pattern is what tiered storage (hot / warm / cold / frozen) exploits.
- **Search latency.** Analysts expect interactive response. Every unbounded search (`index=*`, no time range) competes with scheduled detection searches for the same CPU.
- **Cost model.** Many SIEMs price by ingest volume (GB/day) or compute. That creates a perverse incentive to *not* collect data, which creates detection gaps. Filtering, summarizing and routing low-value data to cheap storage before the SIEM is now a core data engineering job.
- **Schema drift.** Hundreds of source types, each changing independently. Parsing health has to be monitored like any other pipeline SLA.

### Security Operations Center (SOC) structure

| Tier | Role | Responsibilities | Data needs |
|------|------|------------------|------------|
| **L1 — Triage** | SOC analyst | First look at alerts, close false positives, escalate the rest | Alert details, enrichment, playbooks |
| **L2 — Investigation** | Incident responder | Scope the incident, build the timeline, drive containment | Full event history, cross-source correlation |
| **L3 — Hunting / Engineering** | Senior analyst, detection engineer | Proactive threat hunting, new detections, tuning | Raw data access, ad-hoc queries at scale, notebooks |
| **SOC manager** | Management | Staffing, SLAs, reporting to the CISO | KPI dashboards, trend reports |

The tier model is a **queueing system**. L1 throughput (alerts closed per hour) caps the alert volume the SOC can sustain; if detections produce more than that, the queue grows without bound and analysts start skimming. That is the operational reason precision matters so much (Day 13). Many modern SOCs flatten the tiers, putting automation where L1 used to be and having fewer, more senior analysts work enriched cases.

### Alert lifecycle

```mermaid
stateDiagram-v2
    [*] --> New: Detection rule fires
    New --> Triage: Auto-enriched with context
    Triage --> ClosedFP: False positive
    Triage --> Investigation: Plausible true positive
    Investigation --> ClosedBenign: Benign true positive
    Investigation --> Incident: Malicious and in scope
    Incident --> Response: Contain, eradicate, recover
    Response --> Review: Lessons learned
    Review --> [*]: Detection tuned or added
    ClosedFP --> [*]
    ClosedBenign --> [*]
```

Two dispositions people often conflate:

- **False positive** — the rule logic matched something it should not have (e.g. a regex matched a benign string). Fix: change the rule.
- **Benign true positive** — the rule correctly detected the behavior, but the behavior was authorized (e.g. an admin really did run PsExec). Fix: add context (allowlist the change window, enrich with ticket data), not necessarily change the logic.

Recording that distinction in the case system is what makes tuning data-driven later. If everything is just "closed", you cannot tell a broken rule from a noisy environment.

### Key SOC metrics

| Metric | Definition | How to read it |
|--------|-----------|----------------|
| **MTTD** | Mean (or median) time from malicious activity starting to an alert firing | Limited by data latency plus rule schedule; hard to measure because "start" is only known after investigation |
| **MTTA** | Time from alert to an analyst acknowledging it | Measures queue health |
| **MTTR** | Time from alert (or incident open) to containment / resolution | Define which: "respond" vs. "resolve" vary by team |
| **Alert volume** | Alerts per day / per analyst-shift | Must stay below sustainable analyst throughput |
| **False positive share** | FP / (FP + TP) per rule | Strictly this is the *false discovery rate* (1 − precision), see Day 13 |
| **Escalation rate** | Share of L1-triaged alerts escalated to L2 | Very low can mean L1 over-closing; very high means poor enrichment |
| **Detection coverage** | ATT&CK techniques with at least one tested detection and the required data source | A map of gaps, not a score to maximize |

Prefer **medians and percentiles** over means for time metrics; a single incident that sat for a month over a holiday distorts a mean for the whole quarter.

### Hands-on: local Elastic lab

1. Start a local Elasticsearch and Kibana with Elastic's official quick-start script (it uses Docker and enables security, which the detection engine requires). Run it only on a lab machine:

   ```bash
   curl -fsSL https://elastic.co/start-local | sh
   ```

2. Load sample Windows and network logs. The open **Security Datasets** project (formerly Mordor, from the OTRF community) publishes recorded attack telemetry as JSON. Bulk-load a file with the `_bulk` API or Kibana's file upload.
3. In Kibana Security, create a **threshold rule**: `event.code: "4625"`, grouped by `user.name` and `source.ip`, threshold 10, look-back 5 minutes.
4. Build a dashboard with alert count over time, top rules, and top source IPs.
5. Write down every field you had to fix or rename to make the rule work. That list is your first-hand evidence of why normalization matters.

---

## Day 12 (Tue) — Detection Engineering Fundamentals

### What detection engineering is

Detection engineering is the discipline of turning knowledge about attacker behavior into **reliable, tested, maintained** queries that run against your telemetry. The word "engineering" is deliberate: a detection is software. It has inputs (a log source with a schema), logic, outputs (alerts with a cost to the business in analyst time), tests, versions and an owner. A detection that nobody can explain or test is technical debt that wakes people up at night.

A good detection has four properties:

1. **A clear hypothesis** — "an attacker who has a foothold will dump LSASS memory to harvest credentials" (ATT&CK T1003.001).
2. **A known data dependency** — "requires Sysmon Event ID 10 (ProcessAccess) with `TargetImage` populated on all workstations".
3. **Bounded noise** — an expected alert rate and documented benign causes.
4. **A response** — what the analyst should do when it fires. A detection with no playbook just produces anxiety.

### Detection types and when to use each

| Type | How it works | Strengths | Weaknesses | Typical use |
|------|-------------|-----------|------------|-------------|
| **Signature / IOC** | Match known-bad values or patterns (hash, domain, byte string) | Precise, cheap, easy to explain | Blind to anything new; trivially evaded | Threat-intel matching, retro-hunts after an advisory |
| **Behavioral / TTP** | Match a suspicious *action* regardless of tool (e.g. any process opening LSASS with read access) | Survives tool changes | Needs rich telemetry; more tuning | The core of a modern detection library |
| **Threshold / statistical** | Count or rate over a window exceeds a limit | Simple, catches brute force and floods | Thresholds drift; easy to stay just under | Auth abuse, scanning, data volume |
| **Anomaly / baseline** | Deviation from an entity's own history | Can catch novel abuse of valid accounts | Noisy; needs clean baselines; cold start | Insider risk, unusual logon geography, UEBA |
| **Sequence / correlation** | Ordered events across time or sources | High confidence when it fires | Complex state; sensitive to timestamps | Brute force then success, phishing then execution |
| **ML classifier** | Learned model scores events or alerts | Captures subtle combinations | Needs labeled data; drift; hard to explain | Alert triage prioritization, DGA domains (Week 10) |

In practice mature teams layer them: cheap signatures catch commodity threats, behavioral rules carry most of the load, and anomaly or ML signals are used to **raise priority** of other alerts rather than page someone on their own.

### Sigma — a portable rule format

Sigma is a YAML format for describing log-based detections independently of any SIEM. A converter compiles it into SPL, KQL, EQL, Lucene, and others. The value is the same as any intermediate representation: write once, review in one language, deploy to many backends, and share rules with the community (the SigmaHQ repository has thousands).

```yaml
title: Suspicious PowerShell Download Cradle
id: 3b6ab547-8ec2-4991-b9d2-2b06702a48d7
status: stable
description: Detects PowerShell command lines that download content from the internet
author: Security Team
date: 2024-01-15
references:
  - https://attack.mitre.org/techniques/T1059/001/
tags:
  - attack.execution
  - attack.t1059.001
  - attack.command-and-control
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
      - 'iwr '
      - 'DownloadFile'
      - 'DownloadString'
      - 'Invoke-RestMethod'
      - 'Net.WebClient'
      - 'Start-BitsTransfer'
  filter_known_updater:
    ParentImage|endswith: '\ccmexec.exe'   # example: SCCM-launched scripts
  condition: selection_powershell and selection_download and not filter_known_updater
falsepositives:
  - Legitimate software installation scripts
  - Administrators using PowerShell for management
level: medium
```

How to read it:

- **`logsource`** says *what kind of data* the rule needs, not where it lives. The converter's **processing pipeline** maps `category: process_creation` to the concrete index/table and field names (Sysmon Event ID 1, Windows 4688, or an EDR table).
- **Field modifiers** (`|endswith`, `|contains`, `|startswith`, `|re`, `|all`) change how a value matches. Matching is **case-insensitive** by default. A list of values under one field is an OR; multiple fields in one selection are AND.
- **`condition`** combines named selections with `and`, `or`, `not`, and quantifiers such as `1 of selection_*`.
- **Filters** (`filter_*`) are how tuning lives *inside* the rule, version-controlled, rather than as invisible exceptions in the SIEM UI.

Pitfall in the original version of this rule: the bare strings `curl`, `wget` and `IWR` match as substrings, so `curl` also matches paths like `...\curly\...` and `IWR` matches inside unrelated words. Short tokens need either a trailing space, word boundaries via `|re`, or acceptance of the noise.

### Converting Sigma with pySigma

The legacy `sigmac` tool is deprecated. The current toolchain is **pySigma** with the `sigma-cli` command and per-backend plugins:

```bash
python -m pip install sigma-cli
sigma plugin install splunk
sigma plugin install sysmon        # Sysmon field-mapping pipeline
sigma plugin install elasticsearch # another backend, if you use Elastic

# Convert using the Splunk backend and the Sysmon field-mapping pipeline
sigma convert -t splunk -p sysmon rules/execution/powershell_download.yml
```

The output is a backend query roughly of this shape (exact formatting varies by plugin version):

```spl
EventID=1 Image IN ("*\\powershell.exe", "*\\pwsh.exe") CommandLine IN ("*Invoke-WebRequest*", "*iwr *", "*DownloadFile*", ...) NOT ParentImage="*\\ccmexec.exe"
```

Always review converted output. Leading wildcards (`*\\powershell.exe`) can be expensive in some backends, and a pipeline that maps a field to the wrong name produces a query that is syntactically valid and matches nothing — the most dangerous failure mode in detection engineering because it looks like a quiet, healthy rule.

### Sequence detection with EQL

Some behaviors are only suspicious in order. Elastic's EQL expresses that directly:

```eql
sequence by user.name, source.ip with maxspan=10m
  [authentication where event.outcome == "failure"] with runs=10
  [authentication where event.outcome == "success"]
```

This fires when the same user and source IP produce ten failures followed by a success within ten minutes — password guessing that worked. The `by` clause is the **join key**; choose it carefully. Joining only by `user.name` would let a failing attacker and the real user's later success from the office combine into a false positive.

The KQL equivalent in Sentinel uses a join with a time condition:

```kql
let lookback = 1d;
let window = 10m;
let failures = SecurityEvent
    | where TimeGenerated > ago(lookback) and EventID == 4625
    | summarize FailedCount = count(), LastFail = max(TimeGenerated)
        by TargetAccount, IpAddress
    | where FailedCount >= 10;
let successes = SecurityEvent
    | where TimeGenerated > ago(lookback) and EventID == 4624
    | project SuccessTime = TimeGenerated, TargetAccount, IpAddress, LogonType;
failures
| join kind=inner successes on TargetAccount, IpAddress
| where SuccessTime between (LastFail .. (LastFail + window))
| project TargetAccount, IpAddress, FailedCount, LastFail, SuccessTime, LogonType
```

The aggregate-then-join version is simpler but less precise than EQL: it counts all failures over the whole day, not just those immediately before the success. That trade-off (precision of the sequence vs. cost and complexity) comes up whenever you implement correlation in a SQL-like language.

### YARA — pattern matching for files and memory

YARA rules match byte and string patterns in files or process memory. They are used by malware analysts, EDR products, email sandboxes and retro-hunting over file stores.

```yara
rule Suspicious_Obfuscated_PowerShell
{
    meta:
        description = "PowerShell script that decodes base64 and executes it"
        author = "Security Team"
        severity = "high"
    strings:
        $dec1 = "FromBase64String" ascii wide nocase
        $dec2 = "-EncodedCommand" ascii wide nocase
        $dec3 = "[Convert]::" ascii wide nocase
        $iex1 = "Invoke-Expression" ascii wide nocase
        $iex2 = "IEX" ascii wide nocase fullword
    condition:
        filesize < 1MB and any of ($dec*) and any of ($iex*)
}
```

Improvements over a naive version: `wide` catches UTF-16 strings (common in Windows scripts and memory), `fullword` stops `IEX` matching inside longer identifiers, `any of ($dec*)` is clearer than chained `or`, and the `filesize` guard keeps scans of large files cheap. Test it locally:

```bash
yara -s suspicious_ps.yar ./samples/
```

```
Suspicious_Obfuscated_PowerShell ./samples/stage1.ps1
0x1a2:$dec1: FromBase64String
0x1f0:$iex2: IEX
```

### Suricata / Snort — network detection

Network IDS rules inspect packets and reconstructed protocol fields. Modern Suricata uses **sticky buffers** (`http.method;`, `http.uri;`) that set the buffer for the following `content` matches:

```
alert http $HOME_NET any -> $EXTERNAL_NET any (msg:"LOCAL Possible beacon to short random /api/ path"; flow:established,to_server; http.method; content:"GET"; http.uri; content:"/api/"; startswith; pcre:"/^\/api\/[a-z0-9]{4}$/"; threshold:type both, track by_src, count 5, seconds 300; classtype:trojan-activity; sid:1000001; rev:1;)
```

Points worth explaining in an interview:

- `alert http` lets Suricata apply the rule to HTTP on any port, which is more robust than hard-coding `$HTTP_PORTS`.
- `flow:established,to_server` avoids matching on half-open or response traffic.
- Local rules use SIDs in the 1,000,000+ range; the `ET` prefix is reserved for Emerging Threats rules.
- The `threshold` keyword turns a single noisy match into "five matches from one source in five minutes", i.e. a beaconing shape.
- Rules like this are weak against encrypted traffic; with TLS everywhere, network detection leans on JA3/JA4-style fingerprints, SNI, DNS and flow metadata rather than payload content.

### Detection-as-code

Treating detections as software means:

- **Version control** — every rule, filter and allowlist in Git, with history and blame.
- **Code review** — a second engineer checks logic, data dependencies and expected volume.
- **Testing** — positive tests (known-bad events must fire) and negative tests (known-good must not).
- **CI/CD** — lint, convert, test and deploy automatically; no hand-edits in the SIEM UI.
- **Metadata** — ATT&CK mapping, data source, owner, false-positive notes and a response playbook link on every rule.

A minimal test harness makes the idea concrete. This evaluator supports a subset of Sigma (equality and `endswith`/`contains`/`startswith`, AND within a selection, OR within a list) — enough to unit-test rule logic before conversion:

```python
# test_rules.py — run with: python -m pytest -q test_rules.py
import yaml

def match_value(actual: str | None, op: str, expected) -> bool:
    if actual is None:
        return False
    a = actual.lower()
    values = expected if isinstance(expected, list) else [expected]
    for v in (str(x).lower() for x in values):          # list => OR
        if (op == "eq" and a == v) or (op == "contains" and v in a) \
           or (op == "endswith" and a.endswith(v)) or (op == "startswith" and a.startswith(v)):
            return True
    return False

def match_selection(event: dict, selection: dict) -> bool:
    for key, expected in selection.items():              # fields => AND
        field, _, op = key.partition("|")
        if not match_value(event.get(field), op or "eq", expected):
            return False
    return True

def evaluate(rule: dict, event: dict) -> bool:
    det = rule["detection"]
    names = {k: match_selection(event, v) for k, v in det.items() if k != "condition"}
    # Tiny condition language: "a and b and not c"
    expr = det["condition"]
    for name, val in sorted(names.items(), key=lambda kv: -len(kv[0])):
        expr = expr.replace(name, str(val))
    return eval(expr, {"__builtins__": {}})              # safe here: only True/False/and/or/not

RULE = yaml.safe_load(open("rules/execution/powershell_download.yml"))

def test_fires_on_download_cradle():
    evt = {"Image": r"C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe",
           "CommandLine": "powershell -nop -c (New-Object Net.WebClient).DownloadString('http://x')",
           "ParentImage": r"C:\Windows\explorer.exe"}
    assert evaluate(RULE, evt)

def test_ignores_sccm_parent():
    evt = {"Image": r"C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe",
           "CommandLine": "powershell Invoke-WebRequest https://intranet/pkg.msi",
           "ParentImage": r"C:\Windows\CCM\ccmexec.exe"}
    assert not evaluate(RULE, evt)

def test_ignores_plain_powershell():
    evt = {"Image": r"C:\Program Files\PowerShell\7\pwsh.exe", "CommandLine": "pwsh -c Get-Process"}
    assert not evaluate(RULE, evt)
```

```
...                                                              [100%]
3 passed in 0.05s
```

Real pipelines go further (backtesting against historical data, replaying attack simulations from Atomic Red Team), but the principle is the same: a rule change that breaks a test never reaches production.

### The Pyramid of Pain

```
                    ┌───────┐
                   │  TTPs  │  ← Hardest for attackers to change
                  ├─────────┤
                 │   Tools   │
                ├───────────┤
               │  Artifacts  │  (network/host patterns, registry keys)
              ├─────────────┤
             │    Domains    │
            ├───────────────┤
           │   IP Addresses  │
          ├─────────────────┤
         │   Hash Values     │  ← Trivial for attackers to change
         └──────────────────┘
```

David Bianco's model ranks indicators by how much it **costs the attacker** when you detect them. Changing a hash takes one recompile; changing an IP takes minutes; changing tools takes development effort; changing TTPs means changing how they operate. Detections higher on the pyramid are more durable but need richer telemetry (process lineage, command lines, memory access) and more tuning. That is the core trade-off: IOC detections are cheap and precise but short-lived; TTP detections are expensive to build and run but keep working.

### Hands-on: write five Sigma rules

Write, test and convert rules for:

1. **Brute force then success** — many failures followed by a success (use the EQL and KQL patterns above as the backend target).
2. **Encoded PowerShell** — `-EncodedCommand` / `-enc` with a long base64 argument.
3. **Lateral movement via PsExec** — service creation (Windows 7045) of `PSEXESVC`, or Sysmon named pipe events for `\PSEXESVC`.
4. **Exfiltration volume** — a host's outbound bytes far above its own baseline (this one needs a threshold/aggregation rule; note what Sigma can and cannot express).
5. **Persistence** — new scheduled task (Windows 4698) or service creation outside change windows.

For each: two positive test events, two negative test events, ATT&CK tags, and a one-line playbook.

---

## Day 13 (Wed) — Alert Tuning, False Positives & Detection Metrics

### The false positive problem

**Alert fatigue** is widely reported as one of the biggest operational problems in security operations. The mechanism is simple and worth stating precisely:

1. Analysts have a fixed throughput (alerts handled per hour).
2. When most alerts from a rule turn out benign, analysts learn — rationally — to close that rule's alerts quickly with little investigation.
3. The one true positive from that rule gets the same quick close.

So a noisy rule is not just wasted time; it actively **lowers the effective recall of the whole SOC**, because it trains people to ignore it. This is why "just alert on everything to be safe" is the wrong instinct.

### The base-rate problem

Security detection is a classic low-base-rate classification problem. Suppose a rule evaluates 10 million events a day, real attacks produce 10 of them, and the rule has a 99.9% true-negative rate and catches all 10 attacks:

```
False positives = (10,000,000 - 10) × 0.001 ≈ 10,000
True positives  = 10
Precision       = 10 / (10 + 10,000) ≈ 0.1%
```

A rule that sounds "99.9% accurate" produces roughly a thousand false alarms per real one. The lesson: **specificity per event must be extremely high** for alerting rules, and accuracy is a meaningless metric for imbalanced data. This arithmetic is also why ML anomaly detectors that look great in a notebook often fail in a SOC (more in Week 10).

### Classification matrix for security

| | Alert fired | No alert |
|---|---|---|
| **Actually malicious** | True positive (TP) | False negative (FN) — the dangerous one, usually unmeasured |
| **Actually benign** | False positive (FP) | True negative (TN) — the vast majority of events |

### Precision, recall and the "false positive rate" naming trap

```
Precision          = TP / (TP + FP)   "Of alerts fired, how many were real?"
Recall             = TP / (TP + FN)   "Of real attacks, how many did we catch?"
False positive rate = FP / (FP + TN)  (statistical definition, per event)
False discovery rate = FP / (FP + TP) = 1 - precision   (what SOCs usually call "FP rate")
```

SOC dashboards almost always report FP / (FP + TP) and call it the "false positive rate". That is fine as long as everyone knows it is really 1 − precision per rule. In an interview, naming the distinction shows you understand why the two behave differently: the statistical FPR is computed over true negatives, which in security are counted in the billions, so it looks tiny even for a terrible rule.

Recall is hard to measure because you do not observe false negatives directly. Practical proxies: purple-team and attack-simulation exercises (Atomic Red Team, breach-and-attack simulation tools), red-team reports, and incidents found by other means that a rule should have caught.

| Scenario | Optimize for | Why |
|----------|-------------|-----|
| Small SOC, broad environment | **Precision** | Analyst time is the binding constraint |
| Crown-jewel systems (domain controllers, payment systems) | **Recall** | Missing one event is catastrophic; the asset count is small so noise is bounded |
| Ransomware precursors (shadow copy deletion, mass encryption) | **Recall** | Time-to-impact is minutes; accept noise and automate triage |
| Low-severity reconnaissance (port scans from the internet) | **Precision**, or don't alert at all | Constant background noise; use as context for other alerts instead |

### Tuning strategies, and their risks

1. **Allowlisting (exclusions).** Exclude known-good processes, hosts, users or parent-child pairs from a specific rule. Keep exclusions **narrow and specific** (`ParentImage = ccmexec.exe AND User = svc_sccm`) rather than broad (`User startswith "svc_"`). Broad exclusions are what attackers hide inside, and service accounts are a favorite target precisely because they are often excluded. Every exclusion needs an owner, a reason and an expiry date.
2. **Threshold adjustment.** Base thresholds on the observed distribution, not on intuition. Look at the 95th/99th percentile of the per-entity count over the last 30 days and set the threshold above it, per population (service accounts and humans behave differently).
3. **Contextual enrichment.** Join asset criticality, user role, change tickets and business hours *before* deciding severity. The same command is low severity on a developer laptop during a change window and high severity on a domain controller at 03:00.
4. **Correlation and risk-based alerting (RBA).** Instead of alerting on every weak signal, have weak rules write **risk events** (entity, score, technique) to a risk index, then alert when an entity's accumulated risk across distinct techniques crosses a threshold in a time window. Ten low-confidence signals on one host become one high-confidence alert.
5. **Deduplication and suppression.** Collapse repeats of the same rule on the same entity within a window into a single alert with a count; suppress during declared maintenance windows (and alert if a "maintenance window" is suspiciously long or unscheduled).

### Worked example: per-rule noise report

Assume a case-management table where analysts record dispositions:

```sql
-- PostgreSQL 16
CREATE TABLE alerts (
    alert_id     bigint PRIMARY KEY,
    rule_name    text        NOT NULL,
    entity       text        NOT NULL,     -- host or user the alert is about
    created_at   timestamptz NOT NULL,
    acked_at     timestamptz,
    resolved_at  timestamptz,
    disposition  text CHECK (disposition IN
                 ('true_positive', 'benign_true_positive', 'false_positive', 'undetermined'))
);

-- Noisiest rules over the last 30 days, with precision and handling-time cost
SELECT rule_name,
       COUNT(*)                                                     AS alerts,
       COUNT(*) FILTER (WHERE disposition = 'true_positive')        AS tp,
       COUNT(*) FILTER (WHERE disposition = 'benign_true_positive') AS btp,
       COUNT(*) FILTER (WHERE disposition = 'false_positive')       AS fp,
       ROUND(100.0 * COUNT(*) FILTER (WHERE disposition = 'true_positive')
             / NULLIF(COUNT(*) FILTER (WHERE disposition IS NOT NULL
                                         AND disposition <> 'undetermined'), 0), 1) AS precision_pct,
       ROUND(SUM(EXTRACT(EPOCH FROM resolved_at - acked_at)) / 3600.0, 1)          AS analyst_hours
FROM   alerts
WHERE  created_at >= now() - interval '30 days'
GROUP  BY rule_name
ORDER  BY analyst_hours DESC NULLS LAST
LIMIT  10;
```

Sorting by **analyst hours** rather than alert count is the useful trick: a rule with 200 alerts that each take 20 minutes costs more than one with 2,000 alerts closed in seconds by automation. Then look at the top entities for each noisy rule to find exclusion candidates:

```sql
SELECT rule_name, entity, COUNT(*) AS n,
       COUNT(*) FILTER (WHERE disposition IN ('false_positive','benign_true_positive')) AS benign
FROM   alerts
WHERE  rule_name = 'Suspicious PowerShell Download Cradle'
  AND  created_at >= now() - interval '30 days'
GROUP  BY rule_name, entity
ORDER  BY n DESC
LIMIT  20;
```

If three hosts generate 80% of the benign alerts, a narrow exclusion for those hosts and their specific parent process is a high-value, low-risk tune.

### Worked example: data-driven thresholds

Rather than "10 failures in 5 minutes for everyone", compute each user's own baseline and flag large deviations. A z-score over daily counts is a reasonable first version:

```sql
-- Spark SQL / Databricks SQL over a normalized auth table
WITH daily AS (
    SELECT user_name, to_date(event_time) AS d, COUNT(*) AS failures
    FROM   security.auth_events
    WHERE  outcome = 'failure'
      AND  event_time >= current_date() - INTERVAL 31 DAYS
    GROUP  BY user_name, to_date(event_time)
),
baseline AS (
    SELECT user_name,
           AVG(failures)         AS mu,
           STDDEV_SAMP(failures) AS sigma,
           COUNT(*)              AS days_observed
    FROM   daily
    WHERE  d < current_date()
    GROUP  BY user_name
)
SELECT t.user_name, t.failures, b.mu, b.sigma,
       (t.failures - b.mu) / NULLIF(b.sigma, 0) AS z
FROM   daily t
JOIN   baseline b USING (user_name)
WHERE  t.d = current_date()
  AND  b.days_observed >= 14                     -- avoid cold-start noise
  AND  t.failures >= 20                          -- absolute floor so tiny counts don't page
  AND  (t.failures - b.mu) / NULLIF(b.sigma, 0) > 3;
```

Caveats to mention: daily counts are skewed (a median/MAD-based robust score is often better than mean/stddev), users with no history are excluded so need a separate population rule, and the **absolute floor** prevents a user who normally has 0–1 failures from alerting on 4. Note also that days with zero failures are missing from `daily`, which biases the baseline upward; a production version joins against a calendar to fill zeros.

### Worked example: risk-based alerting in SPL

Weak rules write risk events instead of alerts (in Splunk Enterprise Security this is the risk index and risk modifiers). A correlation search then aggregates per entity:

```spl
| tstats summariesonly=true
    sum(All_Risk.calculated_risk_score) AS risk_score
    dc(All_Risk.annotations.mitre_attack.mitre_technique_id) AS techniques
    values(source) AS contributing_rules
  FROM datamodel=Risk.All_Risk
  WHERE earliest=-24h
  BY All_Risk.risk_object, All_Risk.risk_object_type
| where risk_score >= 100 AND techniques >= 3
| sort - risk_score
```

Field names follow the Splunk Enterprise Security Risk data model; check them against your ES version. Requiring **several distinct techniques**, not just a high total, is what stops one chatty rule from tripping the threshold alone. The same pattern is easy to build yourself in a lakehouse: a `risk_events` table keyed by entity and an aggregation job.

### Deduplication: what "one alert" means

```python
from datetime import datetime, timedelta

def dedupe(alerts, window=timedelta(minutes=30)):
    """Collapse alerts with the same (rule, entity) within `window` of the group's first alert."""
    open_groups: dict[tuple[str, str], dict] = {}
    out = []
    for a in sorted(alerts, key=lambda x: x["ts"]):
        key = (a["rule"], a["entity"])
        g = open_groups.get(key)
        if g and a["ts"] - g["first_ts"] <= window:
            g["count"] += 1
            g["last_ts"] = a["ts"]
        else:
            g = {"rule": a["rule"], "entity": a["entity"], "first_ts": a["ts"], "last_ts": a["ts"], "count": 1}
            open_groups[key] = g
            out.append(g)
    return out

t0 = datetime(2026, 3, 2, 9, 0)
raw = [{"rule": "PS download", "entity": "WS-1", "ts": t0 + timedelta(minutes=m)} for m in (0, 5, 12, 45)]
for g in dedupe(raw):
    print(g["entity"], g["first_ts"].time(), g["last_ts"].time(), g["count"])
```

```
WS-1 09:00:00 09:12:00 3
WS-1 09:45:00 09:45:00 1
```

Choosing the window and the key is a real design decision. Keying on rule alone would fold a second victim host into the first host's alert; keying on `(rule, entity)` keeps them separate. Too long a window can hide a *new* phase of an attack inside an already-acknowledged alert. Many teams update the existing alert's count and last-seen time and **re-notify** if the count grows sharply.

### Detection coverage mapping

Map detections to MITRE ATT&CK, but track the **data dependency** and **test status**, not just "a rule exists":

| ATT&CK technique | Detection | Data source | Tested? | Coverage |
|-------------------|-----------|-------------|---------|----------|
| T1566.001 Spearphishing attachment | Email gateway verdict + sandbox detonation | Email security logs | Yes (simulation) | Good |
| T1059.001 PowerShell | ScriptBlock logging rule | Windows Event 4104 | Yes | Good, except hosts without ScriptBlock logging enabled |
| T1003.001 LSASS memory | ProcessAccess to `lsass.exe` with suspicious access mask | Sysmon Event 10 / EDR | Yes | Good |
| T1048 Exfiltration over alternative protocol | DNS tunneling heuristics (long, high-entropy subdomains) | DNS logs | Partial | Partial |
| T1070.004 File deletion | None | Requires file-delete telemetry (Sysmon 23/26 or EDR) | No | Gap |

A rule whose data source is missing on 30% of hosts provides 70% coverage at best. Coverage reporting is therefore a **join between the rule catalog and data-source health per host**, which is a data engineering deliverable. The MITRE ATT&CK Navigator can visualize the result as a heatmap layer.

### Data quality is detection quality

| Data defect | Effect on detection |
|-------------|---------------------|
| Missing or renamed field | Rule silently matches nothing; no error is raised |
| Wrong timezone or clock skew | Sequences appear out of order; windows miss events |
| Late-arriving data | Scheduled searches have already run over that window — the event is never evaluated |
| Duplicate events (at-least-once delivery, double forwarding) | Inflated counts; threshold rules fire falsely |
| Truncated fields (e.g. long command lines cut at a limit) | Contains-matches on the tail of the string fail |
| Source stops sending | Looks identical to "nothing bad happened" |

Late data deserves special attention. If a rule runs every 5 minutes over the last 5 minutes by event time, an event that arrives 7 minutes late is never evaluated. Fixes: search a longer window with an offset (`earliest=-15m latest=-5m`) and deduplicate, schedule by **index time** instead of event time where the platform supports it, or use a streaming engine with watermarks (see [Structured Streaming](../apache-spark-databricks/modules/07-structured-streaming.md)).

A simple "silent source" check catches the last row of the table:

```kql
// Sentinel: sources that reported yesterday but have been silent for 2+ hours
Heartbeat
| summarize LastSeen = max(TimeGenerated) by Computer
| where LastSeen between (ago(1d) .. ago(2h))
| order by LastSeen asc
```

### Hands-on: tune five noisy rules

1. Pick five rules from your lab (or the SigmaHQ repo run against Security Datasets) that fire most often.
2. For each, run the noise report and top-entities queries above.
3. Classify the noise: rule logic bug (fix the rule), benign true positive (add context or a narrow filter), or wrong threshold (recompute from the distribution).
4. Apply tunes **as code** (Sigma `filter_*` blocks or a versioned allowlist file), re-run the positive tests to confirm you did not break detection.
5. Write a before/after table: alerts per day, precision, analyst hours, and what risk each exclusion introduces.

---

## Day 14 (Thu) — SOAR & Automated Response

### Why SOAR exists

**Security Orchestration, Automation and Response** platforms run playbooks: workflows that take an alert, gather context from many tools, make or propose decisions, and execute actions. The motivation is arithmetic again. If an L1 analyst spends 20 minutes per alert and 15 of those minutes are copying an IP into five different lookup tools, automation recovers most of the analyst's day and makes the result consistent.

The three words mean different things:

- **Orchestration** — connecting tools through their APIs (EDR, firewall, IdP, email, ticketing, threat intel).
- **Automation** — running steps without a human: enrichment, scoring, low-risk actions.
- **Response** — case management, evidence collection, and actions that change the environment.

### SOAR architecture

```mermaid
sequenceDiagram
    participant SIEM
    participant SOAR as SOAR playbook engine
    participant TI as Threat intel
    participant IdP as Identity provider
    participant EDR
    participant Ticket as Ticketing
    participant Analyst
    SIEM->>SOAR: Alert (webhook or poll)
    SOAR->>TI: Reputation for IPs, domains, hashes
    SOAR->>IdP: User role, MFA status, recent sign-ins
    SOAR->>EDR: Host details and process tree
    SOAR->>SOAR: Score and decide
    alt Low score
        SOAR->>Ticket: Auto-close with evidence
    else Medium score
        SOAR->>Analyst: Enriched case with recommendation
        Analyst->>SOAR: Approve containment
        SOAR->>EDR: Isolate host
    else High score on non-critical asset
        SOAR->>EDR: Isolate host automatically
        SOAR->>Analyst: Notify with evidence
    end
    SOAR->>Ticket: Update case and timeline
```

```
SIEM Alert
    │
    ▼
┌──────────┐
│  SOAR    │    ┌────────────┐
│ Playbook ├───►│ Enrichment │ (threat intel, WHOIS, sandbox)
│  Engine  │    ├────────────┤
│          ├───►│ EDR API    │ (isolate host, kill process)
│          │    ├────────────┤
│          ├───►│ Firewall   │ (block IP, update rules)
│          │    ├────────────┤
│          ├───►│ Ticketing  │ (Jira / ServiceNow case)
└──────────┘    └────────────┘
```

### SOAR platforms

| Platform | Vendor | Notable for |
|----------|--------|-------------|
| **Cortex XSOAR** | Palo Alto Networks | Large integration marketplace, case management |
| **Splunk SOAR** (formerly Phantom) | Splunk (Cisco) | Tight integration with Splunk ES |
| **Microsoft Sentinel automation** | Microsoft | Automation rules plus Logic Apps playbooks |
| **Tines** | Tines | No-code "story" workflow builder |
| **Swimlane Turbine** | Swimlane | Low-code automation |
| **TheHive + Cortex** | StrangeBee / open-source heritage | Case management with analyzers and responders |

Many teams also build "SOAR-lite" in general-purpose orchestration (serverless functions, workflow engines). That is reasonable when the playbooks are few and the team is engineering-heavy; dedicated SOAR wins on prebuilt integrations, audit trails and analyst-facing case UIs.

### Playbook design: phishing triage

```
Step 1: ALERT RECEIVED — user reports a phishing email (or gateway flags one)
    │
    ▼
Step 2: EXTRACT OBSERVABLES
    ├── Sender address, Reply-To, Return-Path
    ├── URLs in body (after unwrapping safe-link rewriting)
    ├── Attachment hashes
    └── Originating IP from Received headers; SPF/DKIM/DMARC results
    │
    ▼
Step 3: ENRICH
    ├── URL / domain / hash reputation from threat intel
    ├── Domain age (WHOIS / RDAP) and look-alike check against own domains
    ├── Detonate attachments and URLs in a sandbox
    └── Who else received it? Who clicked? (mail trace + proxy logs)
    │
    ▼
Step 4: SCORE & DECIDE
    ├── score < 3  → auto-close as benign, thank the reporter
    ├── 3 ≤ score ≤ 7 → L1 case with enrichment attached
    └── score > 7  → auto-contain + notify L2
    │
    ▼
Step 5: CONTAIN (if malicious)
    ├── Purge the message from all mailboxes
    ├── Block sender / domain at the gateway, URLs at proxy and DNS
    ├── EDR scan or isolate hosts that executed the attachment
    └── Revoke sessions and reset credentials for users who submitted them
    │
    ▼
Step 6: DOCUMENT
    ├── Case timeline with all evidence
    ├── Push new IOCs to threat intel platform (with expiry)
    └── Feed the outcome back as a label for tuning
```

The most valuable single enrichment in phishing triage is usually **"who else received it and who interacted with it"**: one reported email often reveals a campaign hitting dozens of mailboxes. That is a fan-out query across mail-trace and proxy data, i.e. a join problem.

### Worked example: scoring logic as testable code

Playbook decisions are easiest to reason about, review and test when the scoring is a plain function separated from the API calls:

```python
# phishing_score.py
from dataclasses import dataclass

@dataclass
class Enrichment:
    url_malicious_votes: int        # engines flagging any URL
    domain_age_days: int | None     # None if unknown
    lookalike_of_own_domain: bool
    dmarc_pass: bool
    attachment_sandbox_verdict: str  # "malicious" | "suspicious" | "clean" | "none"
    recipients: int
    clicks: int

def score(e: Enrichment) -> tuple[int, list[str]]:
    s, why = 0, []
    if e.url_malicious_votes >= 3:
        s += 4; why.append(f"{e.url_malicious_votes} engines flag a URL")
    if e.domain_age_days is not None and e.domain_age_days < 30:
        s += 2; why.append(f"sender domain is {e.domain_age_days} days old")
    if e.lookalike_of_own_domain:
        s += 3; why.append("look-alike of our domain")
    if not e.dmarc_pass:
        s += 1; why.append("DMARC fail")
    s += {"malicious": 5, "suspicious": 2}.get(e.attachment_sandbox_verdict, 0)
    if e.attachment_sandbox_verdict in ("malicious", "suspicious"):
        why.append(f"sandbox verdict {e.attachment_sandbox_verdict}")
    if e.clicks > 0:
        s += 1; why.append(f"{e.clicks} users clicked")
    return s, why

def decide(s: int) -> str:
    return "auto_close" if s < 3 else "analyst_review" if s <= 7 else "auto_contain"

e = Enrichment(url_malicious_votes=5, domain_age_days=4, lookalike_of_own_domain=True,
               dmarc_pass=False, attachment_sandbox_verdict="none", recipients=37, clicks=2)
s, why = score(e)
print(s, decide(s)); print(*why, sep="\n")
```

```
11 auto_contain
5 engines flag a URL
sender domain is 4 days old
look-alike of our domain
DMARC fail
2 users clicked
```

Returning **reasons** with the score matters: analysts trust automation they can read, and the reasons go straight into the case notes and the audit trail. Keeping weights in code also means they are reviewed and versioned like detections.

### Design principles for safe automation

- **Idempotency.** Playbooks get retried after timeouts. "Block IP" must be safe to run twice; "create ticket" must check for an existing ticket for the same alert.
- **Blast-radius limits.** Cap automated actions (e.g. never auto-isolate more than N hosts per hour, never auto-disable an executive or break-glass account) and fail to a human when a cap is hit. An attacker who can trigger your automation can use it as a denial-of-service against you.
- **Allow / deny lists for actions.** Production servers and domain controllers are typically excluded from auto-isolation.
- **Rate limits and back-off** against third-party enrichment APIs; cache reputation lookups.
- **Audit everything.** Every action records who or what triggered it, inputs, and outputs.
- **Reversibility.** Prefer actions that can be undone (session revocation, temporary block with expiry) for automated paths; leave irreversible actions to humans.

### When to automate vs. escalate

| Automate | Escalate to a human |
|----------|---------------------|
| Reputation lookups and enrichment | Isolating a production server or domain controller |
| Deduplication and alert grouping | Insider-threat actions involving HR or legal |
| Blocking IOCs with high confidence and an expiry | Communicating with executives, customers or regulators |
| Session revocation and forced re-authentication for clearly compromised accounts | Deciding an incident is a reportable breach |
| Closing alerts that match documented benign patterns | Multi-stage attacks where scope is unclear |

A useful heuristic: **automate where the action is reversible and the decision is well-defined; escalate where the action is irreversible or the decision needs judgment about business impact.**

### Hands-on: phishing playbook

- Design the full phishing triage playbook above as a flowchart, including every decision point.
- Implement the scoring function and write tests for at least five cases (clearly benign, clearly malicious, look-alike only, sandbox-only, unknown domain age).
- Define the data each step needs, the API it calls, the timeout and what happens on failure (fail open to an analyst, never fail closed silently).
- Add an idempotency key (for example the message ID plus playbook version) and show how a retried run avoids duplicate tickets.

---

## Day 15 (Fri) — XDR, MDR & Modern Security Operations

### XDR: extended detection and response

| Aspect | EDR | XDR |
|--------|-----|-----|
| **Scope** | Endpoints only | Endpoints plus network, cloud, email, identity |
| **Correlation** | Within endpoint telemetry | Across sources, usually on a shared data model |
| **Detection** | Endpoint behaviors | Multi-stage attacks spanning layers |
| **Response** | Isolate host, kill process | Coordinated actions across layers (disable user, block sender, isolate host) |

XDR is less a new technology than a **product packaging of SIEM-style correlation on top of a vendor's own sensors**. "Native XDR" uses one vendor's EDR, email and network products with a shared schema; "open XDR" ingests third-party telemetry. The data engineering trade-off is familiar: native XDR has rich, consistent, well-understood fields; open XDR has breadth but pays the normalization and parsing tax that SIEMs pay.

```mermaid
flowchart TB
    A["EDR telemetry"] --> E["Normalization and entity resolution"]
    B["Network / NDR"] --> E
    C["Cloud audit logs"] --> E
    D["Email and identity"] --> E
    E --> F["Cross-source correlation engine"]
    F --> G["Incidents (grouped alerts)"]
    G --> H["Unified response actions"]
```

The hardest piece in that diagram is **entity resolution**: deciding that `CORP\alice`, `alice@example.com`, the Okta user `00u1abc`, and the laptop `WS-0142` with DHCP address `10.1.4.22` at 09:14 all belong to the same story. IP-to-host mapping changes over time (DHCP, VPN, NAT), so the join must be **time-aware**: "which host held this IP at this moment?"

```sql
-- Time-aware IP -> host resolution using DHCP lease history (PostgreSQL)
SELECT n.event_time, n.src_ip, n.dest_ip, n.bytes_out, l.host_name
FROM   netflow n
LEFT   JOIN dhcp_leases l
       ON  l.ip = n.src_ip
       AND n.event_time >= l.lease_start
       AND n.event_time <  COALESCE(l.lease_end, 'infinity')
WHERE  n.event_time >= now() - interval '1 hour';
```

### MDR: managed detection and response

MDR providers deliver 24/7 monitoring, detection, investigation and response as a service, combining a technology platform with a team of analysts. Examples include Arctic Wolf, CrowdStrike Falcon Complete, SentinelOne Vigilance, Expel and Red Canary. For the customer the value is staffing and expertise they cannot hire; for the provider, the business works only if the platform lets a fixed number of analysts handle a growing number of customers. That is why MDR engineering is so focused on automation, normalization and per-customer tuning at scale.

### MDR data engineering challenges

| Challenge | What makes it hard |
|-----------|-------------------|
| **Multi-tenant scale** | Many customers, each with a different mix of tools and very different volumes |
| **Diverse integrations** | Every new vendor or log format is a parser to build, test and maintain |
| **Data volume** | Aggregate volume is large and grows with every onboarded customer |
| **Real-time SLAs** | Detection latency is a contractual commitment, so pipeline lag is a business metric |
| **Tenant isolation** | One customer's data must never be visible to another, in storage, queries, caches or ML models |
| **Onboarding** | New sources need parsers, validation and a baseline before detections are trustworthy |
| **Coverage gaps** | Knowing which customers lack a critical data source (e.g. no identity logs) before an incident proves it |
| **Noisy neighbors** | One customer's burst must not delay detection for everyone else |

### MDR data pipeline architecture

```mermaid
flowchart LR
    A["Customer A: agents, syslog, APIs"] --> I["Ingestion gateways (auth per tenant)"]
    B["Customer B"] --> I
    C["Customer N"] --> I
    I --> K["Kafka (keyed by tenant + source)"]
    K --> P["Parsing and normalization"]
    P --> E["Enrichment"]
    E --> D["Streaming detection"]
    E --> L["Data lake (partitioned by tenant, date)"]
    D --> Q["Alert queue (per-customer routing)"]
    Q --> S["SOC analysts"]
    L --> H["Hunting, backtests, baselines"]
    H --> D
```

Design decisions worth being able to defend:

- **Partitioning keys.** Keying Kafka by `tenant_id` keeps a tenant's events ordered but can create hot partitions for very large tenants; keying by `tenant_id + host` spreads load while still ordering per host (which is what most sequence rules need). Very large tenants may get dedicated topics.
- **Isolation model.** Options range from shared tables with a `tenant_id` column and row-level security, to per-tenant tables/schemas, to per-tenant storage accounts and encryption keys. Stronger isolation costs more operationally; regulated customers may require it. Whatever the model, **tenant filters must be enforced by the platform**, not remembered by each query author.
- **Lake layout.** Cluster or partition by `tenant_id` and event date so a per-customer investigation scans only that customer's files. On Delta Lake, liquid clustering on `(tenant_id, event_date)` avoids the small-file explosion of partitioning by a high-cardinality tenant column (see [Delta Lake](../apache-spark-databricks/modules/06-delta-lake.md)).

```sql
-- Databricks SQL: multi-tenant normalized event table
CREATE TABLE IF NOT EXISTS security.events (
    tenant_id     STRING    NOT NULL,
    event_time    TIMESTAMP NOT NULL,
    event_date    DATE      GENERATED ALWAYS AS (CAST(event_time AS DATE)),
    source_type   STRING,
    class_name    STRING,            -- OCSF class, e.g. 'Authentication'
    user_name     STRING,
    host_name     STRING,
    src_ip        STRING,
    raw           STRING,            -- original event for forensics
    unmapped      MAP<STRING, STRING>
)
CLUSTER BY (tenant_id, event_date);
```

### Telemetry collection challenges

1. **Agent deployment** — getting sensors onto every endpoint; unmanaged and BYOD devices are the classic gap.
2. **Bandwidth** — sites with limited uplinks need local buffering, compression and filtering.
3. **Data quality** — misconfigured audit policies, wrong timezones, missing fields.
4. **Silent coverage loss** — endpoints that stop reporting look the same as quiet endpoints, so "last seen" monitoring per source and per host is essential.
5. **Transport reliability** — syslog over UDP has no delivery guarantee; prefer TCP with TLS (RFC 5425) or an agent with an on-disk buffer.

### Customer onboarding data flow

1. **Discover** the environment: asset types, security tools, identity provider, cloud accounts.
2. **Connect** data sources: API credentials, syslog forwarding, agent deployment.
3. **Verify** data flow: first events received, field-level validation against the expected schema, volume within the expected range.
4. **Baseline**: a learning period during which anomaly rules run in "shadow" mode (logged, not alerted).
5. **Enable** detections, with per-customer tuning for known benign patterns.
6. **Monitor continuously**: per-source health, parser error rates, coverage against the customer's expected sources.

A validation check from step 3 can be as simple as a schema-and-volume assertion per source:

```python
def validate_source(events: list[dict], required: set[str], min_events: int) -> list[str]:
    problems = []
    if len(events) < min_events:
        problems.append(f"only {len(events)} events, expected >= {min_events}")
    for f in sorted(required):
        missing = sum(1 for e in events if not e.get(f))
        if events and missing / len(events) > 0.05:
            problems.append(f"field '{f}' empty in {missing}/{len(events)} events")
    return problems

sample = [{"user_name": "alice", "src_ip": "10.0.0.5"}, {"user_name": "", "src_ip": "10.0.0.6"}]
print(validate_source(sample, {"user_name", "src_ip", "host_name"}, min_events=1))
```

```
["field 'host_name' empty in 2/2 events", "field 'user_name' empty in 1/2 events"]
```

### Hands-on: multi-tenant MDR design

Design the data architecture for an MDR platform with roughly a thousand customers, around 100 TB/day total ingest, 90 days of searchable retention and minute-level detection latency. Address:

- Ingestion and buffering (topic layout, partition keys, handling a tenant that suddenly sends 10x its normal volume).
- Tenant isolation in storage, query and access control.
- Hot vs. cold storage split and how analysts search across both.
- Detection execution: shared rules, per-tenant overrides, and how a rule change is tested against every tenant before rollout.
- Monitoring: per-tenant lag, parser error rate, and source coverage.

---

## Weekend — Review & Mini-Project

### Build a mini SIEM

- Use Elastic Security or OpenSearch Security Analytics.
- Ingest Windows and network telemetry from Security Datasets (one benign baseline dataset plus two or three attack datasets).
- Write **ten detection rules** covering different ATT&CK tactics: at least one threshold rule, one sequence rule (EQL), and one rule converted from Sigma.
- Give each rule positive and negative test events and run them in CI (the pytest harness from Day 12 is enough).
- Build a SOC dashboard showing alert volume over time, top triggered rules, top source IPs and entities, severity distribution, and per-rule precision once you have labeled the alerts.
- Write a one-page note: "What data engineering problems does a SIEM solve, and which ones does it create?"

### Self-check before moving on

You should be able to, without notes:

- Draw the SIEM data flow and say where parsing failures, late data and duplicates each do damage.
- Write a threshold rule and a sequence rule in at least one SIEM language.
- Explain precision vs. recall in SOC terms, and why the base rate makes alerting hard.
- Describe three tuning techniques and the risk each introduces.
- Sketch a SOAR playbook and explain which steps are safe to automate.
- Explain how an MDR platform isolates tenants and handles noisy neighbors.

---

## Scenario-based interview questions

These are open-ended design questions. A strong answer **diagnoses before prescribing**, names trade-offs, and connects security outcomes to data engineering mechanisms.

**Scenario 1: SIEM performance optimization.** Your Splunk deployment is struggling. Common SOC searches have degraded from about 5 seconds to 3 minutes, and daily ingest has grown from 500 GB/day to 2 TB/day over the past year. How do you diagnose and fix it?

*Diagnosis first:*

- Separate **ingest-side** from **search-side** problems. Check indexer CPU, memory, disk I/O and queue fill ratios (blocked queues mean indexers cannot keep up with ingest, which also starves search).
- Check search concurrency: how many scheduled searches run, how many are skipped or deferred, and which ones consume the most runtime (the Monitoring Console and the `_audit` / `_internal` indexes show this).
- Check data distribution: if forwarders stick to a few indexers, those become hotspots while others idle. Uneven bucket counts across peers is the symptom.
- Profile the slowest dashboards and saved searches with the Job Inspector.

*Likely root causes and fixes:*

1. **Capacity did not scale with a 4x ingest increase.** Add indexers (horizontal scaling) and rebalance data; fix forwarder load balancing.
2. **Inefficient searches.** Audit the most expensive searches: always specify `index` and `sourcetype`, narrow time ranges, filter before `stats`, avoid leading wildcards and `transaction` where `stats` will do, and replace raw-event searches with `tstats` over accelerated data models.
3. **No pre-aggregation.** Use data model acceleration for CIM data models and summary indexing for recurring aggregations so dashboards read summaries instead of raw events.
4. **Storage tiering.** With SmartStore, warm buckets live in object storage (e.g. S3) with a local cache sized for the hot search window; make sure the cache is big enough for the time ranges analysts actually search, or every search becomes a remote fetch.
5. **Data reduction at ingest.** Drop or route low-value high-volume data (debug logs, known-benign firewall allows, duplicate forwarding) before it is indexed. This also reduces licence cost.
6. **Architecture shift.** Keep the SIEM for real-time detection and recent investigation; send full-fidelity history to a lakehouse (Parquet/Delta on object storage, queried with Spark or SQL) for long-range hunting and analytics.

**Scenario 2: Detection-engineering lifecycle.** Your team writes Sigma rules and deploys them to Splunk by hand. A buggy rule produced 50,000 false-positive alerts over a weekend. There is no testing or review. Design a detection-as-code pipeline.

*Repository layout:*

```
detection-rules/
├── rules/
│   ├── credential_access/T1003_lsass_memory.yml
│   ├── execution/T1059_powershell_download.yml
│   └── lateral_movement/T1021_psexec.yml
├── tests/
│   ├── events/            # positive and negative sample events per rule
│   └── test_rules.py
├── tuning/allowlists.yml  # versioned exclusions with owner and expiry
├── pipelines/             # pySigma field-mapping pipelines per backend
└── .github/workflows/detections.yml
```

*CI/CD stages:*

1. **Lint and schema-validate** each rule: valid Sigma, unique UUID, ATT&CK tags, `falsepositives`, `level`, owner.
2. **Unit tests**: positive events must fire, negative events must not.
3. **Convert** with pySigma for each backend and fail on conversion errors.
4. **Backtest** the converted query against recent historical data (for example the last 7 days) and fail if the projected alert volume exceeds a per-severity budget.
5. **Peer review** required on every merge.
6. **Staged rollout**: deploy first in a non-alerting "shadow" mode in production, compare actual volume with the backtest, then promote.
7. **Post-deploy guardrail**: monitor alert volume for new or changed rules; automatically throttle or disable a rule that exceeds its budget and page the rule owner, not the whole SOC.

A sketch of the CI workflow:

```yaml
# .github/workflows/detections.yml
name: detections
on: [pull_request]
jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-python@v5
        with:
          python-version: "3.12"
      - run: pip install sigma-cli pyyaml pytest
      - run: sigma plugin install splunk && sigma plugin install sysmon
      - run: sigma check rules/
      - run: python -m pytest -q tests/
      - run: mkdir -p build && sigma convert -t splunk -p sysmon rules/ > build/splunk_queries.txt
```

The weekend incident would have been caught at stage 4 (backtest volume) or stage 7 (auto-throttle), whichever came first.

**Scenario 3: SOC metrics dashboard.** The CISO wants SOC performance metrics. There is currently no MTTD, MTTR or false-positive tracking. Design the pipeline.

*Data sources:* SIEM alerts (time, rule, severity, entities), the case/ticketing system (status transitions with timestamps, assignee, disposition), the detection rule catalog (ATT&CK mapping, data source, owner), and data-source health per host.

*Pipeline:*

```mermaid
flowchart LR
    A["SIEM alerts"] --> K["Kafka / event bus"]
    B["Ticketing system (CDC or API)"] --> K
    K --> M["Alert-case join and state history"]
    R["Rule catalog (Git)"] --> M
    M --> G["Metrics aggregates (daily, per rule, per analyst)"]
    G --> D["Dashboard"]
```

*Key point:* store **case state transitions** as an event log (case_id, from_status, to_status, ts) rather than only the current status. Every time metric is a difference between two transitions, and you cannot reconstruct them from a table that is overwritten in place.

```sql
-- Median and p90 time-to-acknowledge and time-to-resolve by severity (PostgreSQL)
SELECT severity,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY acked_at - created_at)    AS median_tta,
       percentile_cont(0.9) WITHIN GROUP (ORDER BY acked_at - created_at)    AS p90_tta,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY resolved_at - created_at) AS median_ttr
FROM   alerts_with_severity
WHERE  created_at >= now() - interval '30 days'
  AND  resolved_at IS NOT NULL
GROUP  BY severity;
```

| Metric | Calculation | Source |
|--------|------------|--------|
| MTTD | Alert time minus earliest malicious activity (set during investigation) | Incident timeline |
| MTTA / MTTR | Differences between case state transitions; report median and p90 | Ticket lifecycle |
| Precision per rule | TP / (TP + FP) over labeled alerts | Analyst disposition |
| Alert volume | Count per day, per rule, per analyst shift | SIEM alerts |
| Escalation rate | Escalated / triaged | Case transitions |
| Coverage | Techniques with a tested rule *and* healthy data source | Rule catalog joined with source health |

Pitfall to mention: metrics change behavior. If analysts are measured on MTTR alone, they close cases faster and less carefully. Pair speed metrics with quality metrics (re-opened cases, missed detections found later).

**Scenario 4: Alert fatigue.** The SOC handles 15,000 alerts a day with a 65% false-positive share. True positives are being missed and two senior analysts have resigned. How do you use data engineering to fix this?

- **Short term (weeks):** run the per-rule noise report sorted by analyst hours; fix or disable the worst rules; add narrow, owned, expiring exclusions from analyst feedback; deduplicate by rule and entity; enrich with asset criticality and change-window data so known admin activity is down-ranked rather than paged.
- **Medium term (1–2 months):** move weak signals to **risk-based alerting** so they contribute to an entity risk score instead of creating individual alerts; group related alerts into incidents; make disposition labels mandatory (TP / benign TP / FP) so tuning becomes data-driven; publish a per-rule precision dashboard and require rules below a precision floor to be reviewed.
- **Long term (quarter+):** a triage-prioritization model trained on analyst dispositions (used to *order* the queue, not to auto-close high-severity alerts); SOAR playbooks for the highest-volume alert types; shift the library toward behavioral detections higher on the Pyramid of Pain; entity behavior baselines (UEBA) to replace brittle static thresholds.
- **Measure success** as analyst hours per true positive and time-to-acknowledge for high-severity alerts, not just total alert count.

**Scenario 5: Multi-tenant detection architecture.** An MDR company has 500 customers with different tools, baselines and compliance needs. Design detection that is universal but supports customer-specific tuning.

*Rule layers:*

1. **Universal** rules that apply everywhere (e.g. LSASS access by an unusual process), owned centrally.
2. **Category** rules activated by the tools a customer has (e.g. rules for a specific EDR or identity provider).
3. **Customer overrides**: thresholds, exclusions and custom rules, stored as versioned data, not forked copies of rules.

*Data model:*

```
normalized_events   (clustered by tenant_id, event_date; common OCSF/ECS schema;
                     vendor-specific fields preserved in an 'unmapped' map column)

detection_rules     (rule_id, version, logic, severity, scope: global | category | tenant)

rule_overrides      (tenant_id, rule_id, threshold, exclusions, enabled, owner, expires_at)

entity_baselines    (tenant_id, entity, metric, center, spread, window, computed_at)
```

*Execution:* shared streaming jobs evaluate global rules over all tenants, with state partitioned by tenant and entity; overrides are applied **inside** the rule evaluation (as parameters) where possible, because post-filtering alerts wastes compute and can still leak noisy alerts into shared queues. Baselines are recomputed on a schedule per tenant.

*Challenges to call out:* noisy neighbors (per-tenant quotas and partition isolation), baseline cold start for new tenants (use peer-group baselines from similar customers until enough history exists), and rule rollout safety (backtest every rule change against every tenant and flag any tenant where volume would spike).

**Scenario 6: SOAR playbook for compromised credentials.** You see about 50 "compromised credential" alerts per day; each takes an L1 analyst 30 minutes (check the user in the directory, sign-in history, MFA, IP reputation, then decide whether to reset). What do you automate?

- **Fully automated enrichment:** user details from the identity provider (role, department, privileged groups, last password change); 30-day sign-in history (usual IPs, countries, devices, user agents); IP reputation and whether it belongs to a VPN, hosting provider or anonymizer; impossible-travel check against the previous sign-in; MFA result for this session; any concurrent alerts for the same user or device.
- **Auto-close** only when every signal is benign: MFA satisfied with a strong method, known device, usual location, clean IP. Record the reasons.
- **Analyst decision** for medium scores, presented as a one-screen summary with a recommended action and one-click "confirm compromise" or "mark benign".
- **Automated response after confirmation (or automatically for high scores on non-privileged accounts):** revoke sessions and refresh tokens, force password reset, require MFA re-registration if the MFA method itself may be compromised, block the source IP if it is external and not shared infrastructure, open a case, notify the user's manager.
- **Never fully automate** for privileged and break-glass accounts; page a human.
- **Expected effect:** most alerts are closed or decided in a few minutes instead of 30, and the analyst's time shifts to the ambiguous cases. Track it with the same before/after metrics.

**Scenario 7: XDR correlation across an attack chain.** A user receives a phishing email, clicks a link, downloads and runs malware, which beacons to C2, dumps credentials, moves laterally over RDP to a server, and exfiltrates data to cloud storage. Map stages to data sources and explain how you correlate them.

| Attack stage | Data source | Detection idea |
|-------------|-------------|----------------|
| Phishing email delivered | Email gateway / mail trace | URL or attachment verdict, look-alike sender |
| Link clicked | Proxy / secure web gateway, DNS | Visit to newly registered or flagged domain |
| Malware written to disk | EDR, Sysmon Event 11 (FileCreate) | Executable written to Downloads by a browser |
| Malware executed | EDR, Sysmon Event 1, Windows 4688 | Unsigned binary from user-writable path, unusual parent |
| C2 beaconing | DNS, proxy, NetFlow, Sysmon Event 3 | Periodic small connections with low jitter |
| Credential dumping | EDR, Sysmon Event 10 | Non-system process opening `lsass.exe` with read access |
| Lateral movement (RDP) | Windows 4624 Logon Type 10 on the server, 4648 on the source | Workstation-to-server RDP never seen before for this user |
| Exfiltration | Proxy, NetFlow, cloud audit logs | Upload volume far above the host's baseline to a storage provider |

*Correlation approach:* resolve every event to entities (user, host, process, IP, domain) using time-aware joins (DHCP/VPN for IP-to-host, directory for account aliases); link email recipient to the user's devices from the asset inventory; link process events to network connections via process ID and host within a time window; link the source workstation to the destination server via authentication events. The result is an **entity graph** (user → host → process → connection → remote host) over which an incident is the connected subgraph within a time window. The data engineering challenge is that these events live in different systems with different schemas and clocks; normalization, entity resolution and clock-skew handling are prerequisites for any of it to work.

---

## Review questions

**1. What is the practical difference between a false positive and a benign true positive, and why record them separately?**
A false positive means the rule logic matched something it should not have (the rule is wrong). A benign true positive means the rule correctly detected the behavior, but the behavior was authorized (the context is missing). They need different fixes: change the rule logic versus add context or a narrow exclusion. If both are recorded as "closed", tuning cannot tell a broken rule from a noisy environment.

**2. Why does a rule that is "99.9% accurate" per event still overwhelm a SOC?**
Because of the base rate. Malicious events are a tiny fraction of total events, so even a 0.1% false alarm rate over millions of events produces thousands of false alerts per real one. Precision, not accuracy, determines analyst workload, and precision collapses when positives are rare.

**3. SOC dashboards report "false positive rate" as FP / (FP + TP). What is that statistically, and why does it matter?**
It is the false discovery rate, equal to 1 − precision. The statistical false positive rate is FP / (FP + TN), computed over true negatives. In security, true negatives are enormous, so the statistical FPR looks tiny for almost any rule; the SOC metric is the one that reflects analyst pain.

**4. Why is Sigma's `logsource` section separate from the field mapping, and what failure does a bad mapping cause?**
`logsource` declares the kind of data a rule needs (e.g. Windows process creation); a pySigma processing pipeline maps that to a concrete index/table and field names for each backend. This keeps rules portable. A wrong mapping produces a syntactically valid query that matches nothing, so the rule looks healthy and quiet while detecting nothing. Positive tests and backtests are the defense.

**5. A scheduled search runs every 5 minutes over the previous 5 minutes of event time. What goes wrong with late-arriving data, and how do you fix it?**
Events that arrive after their window has already been searched are never evaluated, so the rule silently misses them. Fixes: search an overlapping, offset window (for example 15 minutes ending 5 minutes ago) and deduplicate alerts, schedule on index/ingest time where supported, or use a streaming engine with watermarks that tolerate a bounded lateness.

**6. Why are TTP-based detections more valuable than IOC-based ones, and what do they cost?**
On the Pyramid of Pain, TTPs are the hardest thing for an attacker to change, so behavioral detections keep working across tool and infrastructure changes, while hashes and IPs are trivially rotated. The cost is that TTP detections need richer telemetry (process lineage, command lines, memory access events), more engineering, and more tuning because legitimate admins use the same techniques.

**7. What is risk-based alerting and what problem does it solve?**
Weak signals write risk events (entity, score, technique) to a risk store instead of creating alerts; a correlation search alerts when an entity accumulates enough risk across several distinct techniques in a time window. It turns many low-confidence alerts into few high-confidence ones, reducing fatigue while keeping weak signals useful. Requiring distinct techniques prevents one chatty rule from triggering it alone.

**8. Name three properties a SOAR playbook needs to be safe to run automatically.**
Idempotency (retries must not duplicate tickets or actions), blast-radius limits (caps on automated isolations per hour and exclusions for critical or privileged assets), and auditability with reversibility (every action logged with inputs and outputs, preferring actions that can be undone, such as session revocation or expiring blocks). Failing to a human, not failing silently, on errors is a fourth.

**9. In a multi-tenant MDR platform, how do you stop one large customer's burst from delaying detection for others?**
Isolate resources along the tenant dimension: per-tenant ingest quotas and buffering, Kafka keys or dedicated topics that keep a big tenant from saturating shared partitions, per-tenant consumer lag monitoring, and the ability to scale or prioritize processing per tenant. Detection state should be partitioned by tenant and entity so one tenant's backlog does not block another's.

**10. Why must IP-to-host correlation be time-aware?**
IP addresses are reassigned through DHCP, VPN pools and NAT, so the same IP belongs to different hosts at different times. Joining network events to a current IP-to-host table attributes activity to the wrong machine. The join must use the lease or session interval that contained the event's timestamp.

**11. What is the difference between XDR and a SIEM, from a data perspective?**
Both correlate across sources. Native XDR correlates over a vendor's own sensors with a consistent schema and rich fields, plus built-in response actions on those sensors. A SIEM ingests anything but pays the parsing and normalization cost for every source and typically relies on SOAR or integrations for response. The trade-off is depth and consistency versus breadth.

**12. How should a new detection be rolled out to avoid flooding the SOC?**
Test it with positive and negative events, backtest it against recent historical data to estimate volume, deploy it in shadow (non-alerting) mode in production and compare actual volume to the backtest, then promote it. After promotion, monitor its volume against a budget and auto-throttle it if exceeded, notifying the rule owner.
