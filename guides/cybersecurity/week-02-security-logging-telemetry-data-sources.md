# Week 2 — Security Logging, Telemetry & Data Sources

> **Phase 1: Cybersecurity Foundations (Weeks 1–3)**  
> **Focus:** Deep dive into the telemetry that powers security operations — the raw material for every detection, investigation, and report  
> **Daily commitment:** 2–3 hours focused study + hands-on practice

---

## Day 6 (Mon) — Understanding Security Log Sources

### The Security Data Ecosystem

Every security system generates logs. A data engineer's job is to collect, normalize, enrich, and make these logs queryable for detection and investigation.

### Endpoint Logs

#### Windows Event Logs
- Stored in EVTX format at `C:\Windows\System32\winevt\Logs\`
- Key log channels:
  - **Security** — Authentication, privilege use, audit policy changes
  - **System** — Service installations, driver loads, system errors
  - **Application** — Application-specific events
  - **PowerShell** — Script execution logs
  - **Sysmon** — Enhanced process, network, file monitoring (requires installation)

#### Linux Audit Logs
- **auditd** — Linux audit daemon (`/var/log/audit/audit.log`)
- **auth.log / secure** — Authentication events
- **syslog** — System messages
- **kern.log** — Kernel messages
- **journald** — Systemd journal (structured logging)
- Key auditd rules: `execve` (process execution), `connect` (network), `open` (file access)

#### macOS Unified Logs
- Unified logging system replaces traditional syslog
- Access via `log` command or `Console.app`
- Categories: process, network, security, default

### Network Logs

| Source | What it Captures | Volume | Retention Challenge |
|--------|-----------------|--------|---------------------|
| **Firewall** | Allow/deny decisions, source/dest IP:port | Medium | Manageable |
| **DNS** | Domain lookups, responses | High | Critical for security |
| **Proxy** | HTTP/HTTPS requests, URLs, user agents | High | Privacy concerns |
| **NetFlow/IPFIX** | Connection metadata (IPs, ports, bytes, duration) | Medium | Summarized traffic |
| **PCAP** | Full packet capture | Very High | Storage-intensive |

### Cloud Logs

| Cloud | Management Plane | Data Plane | Network | Identity |
|-------|-----------------|------------|---------|----------|
| **AWS** | CloudTrail | S3 access logs, RDS audit | VPC Flow Logs | IAM events in CloudTrail |
| **Azure** | Activity Log | Storage Analytics, SQL Audit | NSG Flow Logs | Azure AD Sign-in/Audit |
| **GCP** | Admin Activity Audit | Data Access Audit | VPC Flow Logs | Cloud Identity logs |

### Identity Logs
- **Active Directory** — Event logs from Domain Controllers (logon, group changes, Kerberos)
- **Azure AD / Entra ID** — Sign-in logs, audit logs, risky user reports
- **Okta** — System log (authentication, MFA, policy decisions)
- **LDAP** — Directory queries and binds

### Application & Email Logs
- **Web servers** — Access logs (Apache/Nginx), error logs
- **Database** — Audit logs (query logs, DDL changes, privilege changes)
- **Email** — Exchange message tracking, O365 unified audit, email gateway logs

### Common Log Fields (The Universal Schema)

Every security event should ideally contain:
```
timestamp        → When it happened (ISO 8601, UTC)
source_ip        → Where it came from
destination_ip   → Where it went
source_port      → Ephemeral port
destination_port → Service port
protocol         → TCP/UDP/ICMP
user             → Who did it
action           → What happened (allowed/denied/created/deleted)
outcome          → Success/failure
hostname         → Which system
process_name     → What program
severity         → How important
```

### Hands-on Practice
- Collect sample logs from each category
- Identify common fields across log types
- Map fields to a unified schema

---

## Day 7 (Tue) — Windows Event Logs & Sysmon Deep Dive

### Critical Windows Security Event IDs

#### Authentication Events
| Event ID | Description | Why It Matters |
|----------|-------------|----------------|
| **4624** | Successful logon | Baseline normal logons, detect anomalies |
| **4625** | Failed logon | Brute force detection, credential attacks |
| **4648** | Logon with explicit credentials | Lateral movement, pass-the-hash |
| **4634** | Account logoff | Session tracking |
| **4672** | Special privileges assigned | Privilege escalation monitoring |

#### Logon Types (Event 4624)
| Type | Name | Meaning | Security Relevance |
|------|------|---------|-------------------|
| 2 | Interactive | Physical/console logon | Normal user activity |
| 3 | Network | SMB, mapped drives | Lateral movement indicator |
| 4 | Batch | Scheduled tasks | Persistence mechanism |
| 5 | Service | Service startup | Service account monitoring |
| 7 | Unlock | Workstation unlock | User activity tracking |
| 8 | NetworkCleartext | IIS basic auth | Credential exposure risk |
| 9 | NewCredentials | RunAs /netonly | Lateral movement |
| 10 | RemoteInteractive | RDP | Remote access monitoring |
| 11 | CachedInteractive | Cached domain logon | Offline logon tracking |

#### Account & Group Management
| Event ID | Description | Why It Matters |
|----------|-------------|----------------|
| **4720** | Account created | Unauthorized account creation |
| **4722** | Account enabled | Re-enabled dormant accounts |
| **4724** | Password reset attempt | Password attacks |
| **4728** | Member added to security group | Privilege escalation |
| **4732** | Member added to local group | Local admin access |
| **4756** | Member added to universal group | Domain-wide access changes |

#### Process & Service Events
| Event ID | Description | Why It Matters |
|----------|-------------|----------------|
| **4688** | Process created | Track all execution (need command line auditing enabled) |
| **7045** | Service installed | Persistence, lateral movement (PsExec) |
| **1102** | Audit log cleared | Anti-forensics, covering tracks |

### Sysmon (System Monitor) — The Gold Standard

Sysmon provides detailed telemetry that Windows Event Logs don't capture by default.

#### Critical Sysmon Event IDs
| Event ID | Description | Detection Use |
|----------|-------------|---------------|
| **1** | Process Create | Full command line, parent process, hash |
| **2** | File creation time changed | Timestomping detection |
| **3** | Network Connection | Process-level network activity |
| **5** | Process Terminated | Process lifecycle tracking |
| **6** | Driver Loaded | Rootkit detection |
| **7** | Image Loaded (DLL) | DLL sideloading, injection |
| **8** | CreateRemoteThread | Process injection detection |
| **10** | Process Access | LSASS credential dumping |
| **11** | File Create | Malware dropped files, staging |
| **12/13/14** | Registry Events | Persistence mechanisms |
| **15** | File Create Stream Hash | Alternate data streams (ADS) |
| **17/18** | Pipe Created/Connected | Lateral movement (PsExec, C2) |
| **22** | DNS Query | Process-level DNS resolution |
| **23** | File Delete | Ransomware file operations |
| **25** | Process Tampering | Anti-tampering detection |

### Sysmon Configuration
```xml
<!-- Example: High-value Sysmon config snippet -->
<Sysmon schemaversion="4.90">
  <EventFiltering>
    <!-- Log all process creation -->
    <ProcessCreate onmatch="exclude">
      <!-- Exclude known-good processes to reduce volume -->
      <Image condition="is">C:\Windows\System32\svchost.exe</Image>
    </ProcessCreate>
    
    <!-- Log LSASS access (credential dumping) -->
    <ProcessAccess onmatch="include">
      <TargetImage condition="is">C:\Windows\System32\lsass.exe</TargetImage>
    </ProcessAccess>
    
    <!-- Log all DNS queries -->
    <DnsQuery onmatch="exclude"/>
  </EventFiltering>
</Sysmon>
```

### PowerShell Logging
| Log Type | Event ID | What It Captures |
|----------|----------|-----------------|
| **ScriptBlock Logging** | 4104 | Full PowerShell script content (even obfuscated) |
| **Module Logging** | 4103 | Module and function calls |
| **Transcription** | N/A | Full session transcript to file |

**Why it matters:** Many attacks use PowerShell (Living off the Land). ScriptBlock logging captures the deobfuscated script, even if the attacker uses encoding or obfuscation.

### Hands-on Practice
- Install Sysmon with SwiftOnSecurity config on a Windows VM
- Execute common actions (browse web, run commands, access files)
- Analyze generated events — map to MITRE ATT&CK techniques

---

## Day 8 (Wed) — Network Telemetry & Flow Data

### NetFlow / IPFIX / sFlow

| Protocol | Version | Key Fields | Use Case |
|----------|---------|------------|----------|
| **NetFlow v5** | Fixed format | Src/Dst IP, ports, protocol, bytes, packets | Legacy, simple |
| **NetFlow v9** | Template-based | Flexible fields | Modern Cisco |
| **IPFIX** | IETF standard | Extended NetFlow v9 | Vendor-neutral |
| **sFlow** | Sampled | Packet samples + counters | High-speed networks |

#### What Flow Data Captures vs. Misses
```
✅ Captures: WHO talked to WHOM, WHEN, HOW MUCH data, WHAT protocol
❌ Misses: WHAT was said (no payload/content), encrypted content details
```

#### Security Analytics with Flow Data
- **Beaconing detection:** Regular intervals between connections to the same destination
- **Data exfiltration:** Unusual outbound data volumes (upload >> download)
- **Lateral movement:** Internal-to-internal connections between unusual host pairs
- **Port scanning:** Single source connecting to many ports on a target
- **DDoS detection:** Massive inbound traffic from many sources

### DNS Query Logs — The "Gold Mine" of Security Data

DNS is involved in almost every network activity. Monitoring DNS provides visibility even when traffic is encrypted.

#### DNS Security Analytics
| Pattern | Description | Threat |
|---------|-------------|--------|
| **High entropy domains** | Random-looking subdomains | DGA malware, DNS tunneling |
| **Long subdomains** | Unusually long query strings | Data encoded in DNS queries |
| **Newly registered domains** | Domain age < 30 days | Phishing, C2 infrastructure |
| **Low query count** | Domain queried by only 1-2 hosts | Targeted C2 communication |
| **Regular intervals** | Queries every N seconds | Beaconing behavior |
| **TXT record queries** | Large TXT responses | DNS tunneling (data exfil) |
| **Fast-flux** | Rapidly changing IP addresses | Botnet infrastructure |

### Zeek (formerly Bro) — Network Security Monitor

Zeek generates structured, protocol-aware log files from network traffic.

#### Key Zeek Logs
| Log File | Contents | Security Use |
|----------|----------|-------------|
| **conn.log** | All connections (src, dst, port, duration, bytes) | Baseline traffic, detect anomalies |
| **dns.log** | DNS queries and responses | DGA detection, tunneling |
| **http.log** | HTTP requests/responses (method, URI, user-agent) | Web attacks, C2 over HTTP |
| **ssl.log** | TLS handshakes (server name, cert info, JA3) | Encrypted traffic analysis |
| **files.log** | File transfers (hash, MIME type, size) | Malware delivery detection |
| **notice.log** | Zeek-generated alerts | Pre-built detections |
| **weird.log** | Protocol anomalies | Unusual/suspicious behavior |

### JA3/JA3S TLS Fingerprinting
- **JA3:** Fingerprint of the TLS Client Hello (identifies the application making the connection)
- **JA3S:** Fingerprint of the TLS Server Hello (identifies the server configuration)
- JA4+ extends this with additional TLS metadata
- **Why it matters:** Different applications produce different JA3 hashes. Malware has distinctive fingerprints even when using encrypted connections.

```
Example JA3 hash: a0e9f5d64349fb13191bc781f81f42e1 (Cobalt Strike default)
```

### Full Packet Capture (PCAP) vs. Metadata
| Aspect | PCAP | Metadata (Flow/Zeek) |
|--------|------|---------------------|
| **Detail** | Complete packet content | Connection summaries |
| **Storage** | 1TB/day for 1Gbps link | ~1-5% of PCAP size |
| **Privacy** | Contains actual data | No payload content |
| **Retention** | Days to weeks | Months to years |
| **Query Speed** | Slow (sequential search) | Fast (indexed/structured) |
| **Legal** | May require consent | Generally acceptable |

### Hands-on Practice
- Process Zeek logs with Python/Pandas
- Build a DNS analytics dataset:
  - Calculate entropy for queried domain names
  - Identify potential beaconing (regular intervals)
  - Flag rare domains (queried by few hosts)

---

## Day 9 (Thu) — Cloud & SaaS Security Telemetry

### AWS Security Telemetry

#### CloudTrail — The Foundation
```json
{
  "eventVersion": "1.08",
  "eventTime": "2024-01-15T10:30:00Z",
  "eventSource": "s3.amazonaws.com",
  "eventName": "GetObject",
  "userIdentity": {
    "type": "IAMUser",
    "userName": "data-engineer",
    "arn": "arn:aws:iam::123456789012:user/data-engineer"
  },
  "sourceIPAddress": "203.0.113.50",
  "requestParameters": {
    "bucketName": "customer-data-prod",
    "key": "exports/customer-pii.csv"
  },
  "responseElements": null,
  "errorCode": null
}
```

#### Key CloudTrail Events to Monitor
| Event | Risk | Detection |
|-------|------|-----------|
| `ConsoleLogin` without MFA | Account compromise | Alert if MFA = false |
| `CreateAccessKey` | Persistence | New keys for existing users |
| `PutBucketPolicy` | Data exposure | Public bucket policies |
| `StopLogging` | Anti-forensics | CloudTrail disabled |
| `AuthorizeSecurityGroupIngress` | Network exposure | Opening ports to 0.0.0.0/0 |
| `CreateUser` / `AttachUserPolicy` | Privilege escalation | Unauthorized user creation |
| `AssumeRole` from unusual IP | Lateral movement | Cross-account access |

#### VPC Flow Logs
```
2 123456789012 eni-abc123 10.0.1.5 52.94.76.120 49152 443 6 10 5000 1547654400 1547654460 ACCEPT OK
```
Fields: version, account, interface, src_ip, dst_ip, src_port, dst_port, protocol, packets, bytes, start, end, action, status

#### AWS GuardDuty Finding Types
- **Recon:** Port scanning, API enumeration
- **UnauthorizedAccess:** Unusual API calls, console access from unusual locations
- **Trojan:** EC2 instances communicating with known C2 servers
- **Cryptocurrency:** Mining activity detection
- **Exfiltration:** Unusual data transfers

### Azure Security Telemetry

#### Azure Activity Log vs. Sign-in Logs vs. Audit Logs
| Log | Content | Retention |
|-----|---------|-----------|
| **Activity Log** | Resource operations (create/update/delete) | 90 days (export for more) |
| **Sign-in Logs** | User authentication events | 30 days (P1/P2 license) |
| **Audit Logs** | Directory changes (users, groups, apps) | 30 days |
| **Azure Monitor** | Metrics, diagnostics from all services | Configurable |

### GCP Security Telemetry

#### Cloud Audit Logs
- **Admin Activity** — Always on, free (resource modifications)
- **Data Access** — Must be enabled, can be high volume (data reads/writes)
- **System Event** — Google-initiated events
- **Policy Denied** — Access denied by security policy

### SaaS Telemetry

| SaaS | Log Source | Key Events |
|------|-----------|------------|
| **Microsoft 365** | Unified Audit Log | File access, email, SharePoint, Teams |
| **Google Workspace** | Admin audit, Drive audit, Login audit | File sharing, login, admin changes |
| **Salesforce** | Event Monitoring | Login, API, report export, data export |
| **Slack** | Audit Logs (Enterprise) | Message actions, app installations |

### Cloud Detection Patterns
- **Impossible travel:** Login from two geographic locations in impossibly short time
- **Unusual API calls:** API that a user has never called before
- **Mass data downloads:** Unusual volume of data exports
- **Privilege escalation:** Modifying own permissions
- **Resource hijacking:** Cryptocurrency mining on compute resources

### Hands-on Practice
- Enable CloudTrail (or use sample data) and export to S3
- Query with Athena to find:
  - All console logins without MFA
  - S3 bucket policy changes
  - Unusual API calls (first-time events per user)
  - Failed API calls (potential permission enumeration)

---

## Day 10 (Fri) — Log Formats, Standards & Normalization

### Common Log Formats

#### Syslog (RFC 5424)
```
<34>1 2024-01-15T10:30:00.000Z firewall.corp.com sshd 12345 - - Failed password for admin from 192.168.1.100 port 22 ssh2
```
Structure: `<priority>version timestamp hostname appname procid msgid structured-data message`

#### CEF (Common Event Format) — ArcSight
```
CEF:0|Security|Firewall|1.0|100|Connection Blocked|7|src=192.168.1.100 dst=10.0.0.5 spt=12345 dpt=443 proto=TCP act=blocked
```

#### LEEF (Log Event Extended Format) — IBM QRadar
```
LEEF:2.0|Microsoft|MSExchange|4.0|15345|src=192.168.1.100|dst=10.0.0.5|sev=6|action=SendMail
```

#### JSON Structured Logging (Modern Standard)
```json
{
  "timestamp": "2024-01-15T10:30:00.000Z",
  "source": {"ip": "192.168.1.100", "port": 12345},
  "destination": {"ip": "10.0.0.5", "port": 443},
  "action": "blocked",
  "outcome": "failure",
  "severity": 7
}
```

### The Normalization Challenge

**The problem:** Different vendors use different field names for the same concept.

```
Source IP is called:
  - src_ip (Suricata)
  - SourceAddress (Windows)
  - sourceIPAddress (AWS CloudTrail)
  - src (CEF)
  - id.orig_h (Zeek)
  - SrcAddr (VPC Flow Logs)
  - clientIP (Azure)
```

**Timestamps vary even more:**
```
2024-01-15T10:30:00Z          (ISO 8601)
Jan 15 10:30:00                (syslog)
1705312200                     (Unix epoch)
01/15/2024 10:30:00 AM         (US format)
15/01/2024 10:30:00            (EU format)
```

### Schema Standards for Normalization

#### OCSF (Open Cybersecurity Schema Framework)
- Created by AWS and Splunk, now an open standard
- Event classes: Authentication, Network Activity, Process Activity, etc.
- Every event has: `time`, `severity_id`, `class_uid`, `activity_id`, `status_id`
- Used by AWS Security Lake

```json
{
  "class_uid": 3001,
  "class_name": "Authentication",
  "activity_id": 1,
  "activity_name": "Logon",
  "time": 1705312200,
  "severity_id": 1,
  "status_id": 1,
  "status": "Success",
  "actor": {"user": {"name": "jsmith", "uid": "S-1-5-21-..."}},
  "src_endpoint": {"ip": "10.0.1.50", "hostname": "workstation-01"},
  "dst_endpoint": {"ip": "10.0.0.10", "hostname": "dc01.corp.com"}
}
```

#### ECS (Elastic Common Schema)
- Used by Elastic Security / ELK stack
- Hierarchical field structure: `source.ip`, `destination.port`, `user.name`
- Event categories: authentication, network, process, file, registry

#### CIM (Common Information Model) — Splunk
- Data models for different event types
- Authentication, Network Traffic, Endpoint, Email, Web
- Enables accelerated searches across normalized data

### Data Enrichment

Raw logs become actionable intelligence with enrichment:

| Enrichment Type | Source | Value Added |
|-----------------|--------|-------------|
| **GeoIP** | MaxMind, IP2Location | Country, city, ASN for IPs |
| **Threat Intelligence** | MISP, VirusTotal, OTX | Is this IP/domain/hash malicious? |
| **Asset Inventory** | CMDB, asset database | What is this device? Who owns it? |
| **User Context** | HR system, AD | Department, role, manager |
| **DNS Resolution** | DNS cache, passive DNS | What domain does this IP belong to? |
| **WHOIS** | Domain registrars | Domain age, registrant info |

### Hands-on Practice
- Write a Python normalizer that converts:
  - Windows Event Log (XML) → OCSF format
  - Linux syslog → OCSF format
  - AWS CloudTrail (JSON) → OCSF format
- Handle timestamp normalization to UTC/ISO 8601
- Add GeoIP enrichment for source IPs

---

## Weekend — Review & Mini-Project

### Build an End-to-End Log Collection Pipeline
```
Log Sources → Collection → Transport → Normalization → Storage → Query
(Syslog,     (Filebeat/   (Kafka)     (Python         (PostgreSQL/ (SQL)
 JSON,        Fluentd)                  consumer)       Parquet)
 EVTX)
```

### Deliverables
- Working pipeline with at least 3 log source types
- Documented schema decisions and normalization rules
- Query examples for common security questions

---

## Scenario-Based Interview Questions

### Question 1: Log Source Prioritization
**Scenario:** You're starting at a new company as a data engineer supporting the security team. The company has 5,000 endpoints, 200 servers, AWS cloud infrastructure, and Microsoft 365. Currently, they only collect firewall logs. Budget allows you to add 3 more log sources.

**Question:** Which 3 log sources would you prioritize adding and why? How would you architect the collection pipeline?

**Expected Answer Points:**
1. **Windows Event Logs + Sysmon** — Endpoints are where most attacks execute. Sysmon gives process-level visibility critical for detecting malware, lateral movement, credential theft
2. **AWS CloudTrail** — Management plane visibility for all cloud API calls. Detects misconfigurations, unauthorized access, data exfiltration from S3/RDS
3. **DNS query logs** — DNS is involved in almost every attack (C2, exfiltration, initial access). Low storage cost, high detection value

Architecture:
- Sysmon + Windows Event Forwarding → Fluentd/Filebeat → Kafka → Normalization service → Data lake (Parquet on S3)
- CloudTrail → S3 → Lambda trigger → Kafka (or direct S3 + Athena for batch)
- DNS → Syslog to Fluentd → Kafka → Normalization → Data lake
- Unified schema (OCSF or ECS) across all sources

**Why not these:** Email logs (important but lower ROI vs. the 3 above), PCAP (too expensive to store), VPC Flow Logs (less actionable than DNS)

---

### Question 2: Sysmon Detection Engineering
**Scenario:** A threat hunter suspects that attackers are using process injection to evade detection. They ask you to ensure the data pipeline captures the telemetry needed to detect this technique.

**Question:** What Sysmon events are relevant for detecting process injection? Design a data pipeline that processes these events efficiently at scale (50,000 endpoints).

**Expected Answer Points:**
- Relevant Sysmon events:
  - **Event 8 (CreateRemoteThread)** — Injecting thread into another process
  - **Event 10 (ProcessAccess)** — Opening a handle to another process (needed before injection)
  - **Event 7 (Image Loaded)** — DLLs loaded into processes (DLL injection)
  - **Event 1 (Process Create)** — Process hollowing creates new processes
  - **Event 25 (Process Tampering)** — Direct anti-tampering detection
- Pipeline design for 50K endpoints:
  - Volume estimate: ~100-500 events/sec per endpoint for targeted events → 5M-25M events/sec total
  - Agent-side filtering: Configure Sysmon to only log high-value events (not everything)
  - Collection: Windows Event Forwarding → WEF collectors → Filebeat → Kafka
  - Kafka: Partition by tenant/endpoint group, 7-day retention, compression (lz4)
  - Processing: Flink/Spark Streaming for real-time correlation
  - Enrichment: Join with process baseline (is this normal for this host?)
  - Storage: Hot (Elasticsearch, 30 days) + Cold (Parquet on S3, 1 year)
  - Detection: Real-time rules checking for CreateRemoteThread to sensitive processes (lsass.exe, csrss.exe)

---

### Question 3: Cloud Log Analysis
**Scenario:** Your security team detects that someone created a new IAM user in AWS at 3 AM on a Saturday, attached the `AdministratorAccess` policy, and created access keys. This was NOT done by any known admin.

**Question:** Walk through how you'd investigate this using CloudTrail data. What specific events would you search for, and what would you look for in each?

**Expected Answer Points:**
- **Step 1:** Find the `CreateUser` event — who called it (userIdentity), from what IP, using what credentials (role? access key?)
- **Step 2:** Find `AttachUserPolicy` — confirm `AdministratorAccess` was attached
- **Step 3:** Find `CreateAccessKey` — capture the AccessKeyId created
- **Step 4:** Search for ALL events by the source identity — what else did this actor do? (timeline analysis)
- **Step 5:** Search for all events using the new access key — was it already used?
- **Step 6:** Check `ConsoleLogin` events for the new user — was there a console session?
- **Step 7:** Look for `AssumeRole` events — did they pivot to other accounts?
- **Step 8:** Check the source IP against threat intel — is it a known attacker IP, VPN, or Tor exit node?
- **Investigation queries:**
  ```sql
  -- Find all actions by the suspicious identity
  SELECT eventTime, eventName, sourceIPAddress, userIdentity
  FROM cloudtrail_logs
  WHERE userIdentity.arn LIKE '%compromised-user%'
  ORDER BY eventTime;
  
  -- Find all events from the suspicious IP
  SELECT eventTime, eventName, userIdentity.arn
  FROM cloudtrail_logs
  WHERE sourceIPAddress = '203.0.113.50'
  ORDER BY eventTime;
  ```

---

### Question 4: Log Normalization at Scale
**Scenario:** Your company ingests logs from 500 different customers, each with different security tools. You receive logs in syslog, CEF, LEEF, JSON, and custom CSV formats. Analysts complain they can't write queries that work across all data.

**Question:** Design a log normalization architecture that can handle 100,000+ events per second from diverse formats while maintaining data quality.

**Expected Answer Points:**
- **Schema choice:** Adopt OCSF or ECS as the canonical schema — covers 90%+ of security event types
- **Architecture:**
  1. **Ingestion layer:** Kafka topics per raw format type (topic: `raw-syslog`, `raw-cef`, `raw-json`)
  2. **Parser registry:** Configuration-driven parsers (not hardcoded) — each customer's format mapped to a parser config
  3. **Normalization service:** Flink/Spark Streaming consumers that:
     - Apply format-specific parser (syslog → structured)
     - Map vendor-specific fields to canonical schema
     - Normalize timestamps to UTC ISO 8601
     - Validate required fields are present
  4. **Enrichment service:** GeoIP, threat intel, asset context
  5. **Quality gate:** Validation rules (reject/quarantine events missing critical fields)
  6. **Output:** Normalized events to `normalized-events` Kafka topic → Data lake
- **Handling new formats:** Parser config is added without code changes — data-driven normalization
- **Quality metrics:** Track parse success rate, field coverage, enrichment hit rate per source
- **Dead letter queue:** Failed-to-parse events go to DLQ for investigation, not dropped

---

### Question 5: DNS Exfiltration Detection
**Scenario:** Your network team reports that one workstation has been making 10,000+ DNS queries per hour to subdomains of `cdn-analytics-tracking.com`. The domain was registered 3 days ago. Normal workstations make ~200 DNS queries per hour.

**Question:** How would you confirm this is DNS tunneling/exfiltration? Design a detection pipeline that would catch this automatically in the future.

**Expected Answer Points:**
- **Confirmation analysis:**
  - Calculate Shannon entropy of the subdomain portions — high entropy suggests encoded data
  - Check subdomain length — data exfil uses long subdomains (base64 encoded data)
  - Analyze query types — TXT queries with large responses indicate data coming back in
  - Check domain age (3 days = very suspicious)
  - Check if any other hosts query this domain (exclusive to one host = targeted C2)
  - Reverse engineer the subdomain content — is it base64 or hex encoded data?

- **Automated detection pipeline:**
  ```
  DNS Logs → Kafka → Flink Processing → Alert
  ```
  - **Feature extraction (per source host per domain per hour):**
    - Query count
    - Unique subdomain count
    - Average subdomain length
    - Shannon entropy of subdomains
    - Query type distribution (A vs. TXT vs. CNAME)
    - Domain age (from WHOIS enrichment)
    - Time regularity (standard deviation of inter-query intervals)
  - **Detection rules:**
    - Query count > 500/hour AND entropy > 3.5 AND domain age < 30 days → HIGH alert
    - Regular intervals (std dev < 2 sec) AND unique subdomains > 100/hour → MEDIUM alert (beaconing)
  - **Enrichment:** Check domain against threat intel, check JA3 hash of any HTTPS connections to same domain
  - **Response:** Auto-block domain at DNS resolver, alert SOC, isolate endpoint

---

### Question 6: Timestamp Normalization
**Scenario:** During an incident investigation, your team discovers that events from different log sources have mismatched timestamps. The Windows logs are in EST, the firewall logs are in UTC, the cloud logs have Unix epoch timestamps, and the application logs use a custom format with no timezone specified.

**Question:** How do you handle timestamp normalization in your data pipeline to ensure accurate event correlation? What are the edge cases?

**Expected Answer Points:**
- **Pipeline approach:**
  - Normalize ALL timestamps to UTC at ingestion time (before storage)
  - Store as ISO 8601 with timezone: `2024-01-15T15:30:00.000Z`
  - Preserve the original timestamp in a `raw_timestamp` field for debugging
  - Use NTP synchronization verification — alert if source clocks are drifting
- **Edge cases:**
  - **No timezone specified:** Must know the source system's timezone — configure per source in parser config
  - **Daylight Saving Time:** EST vs. EDT — must parse correctly during transitions
  - **Clock skew:** Endpoints with inaccurate clocks — events may appear out of order
  - **Batch uploads:** Logs collected offline and uploaded later — `event_time` vs. `ingestion_time`
  - **Timezone abbreviations are ambiguous:** "CST" could be Central Standard (US), China Standard, or Cuba Standard — use offset notation (UTC-6) instead
  - **Millisecond precision:** Some sources have ms/µs precision, others only seconds — standardize to ms
- **Quality monitoring:** Track timestamp anomalies — events arriving with timestamps in the future or far in the past

---

### Question 7: Multi-Cloud Log Aggregation
**Scenario:** Your company uses AWS for production workloads, Azure for Microsoft 365 and identity (Azure AD), and GCP for a machine learning platform. Each cloud has its own logging format and retention policies.

**Question:** Design a unified security monitoring architecture that aggregates logs from all three clouds into a single queryable data store.

**Expected Answer Points:**
- **Collection per cloud:**
  - AWS: CloudTrail → S3 → SQS notification → ingestion service
  - Azure: Activity Log + Sign-in Logs → Event Hub → ingestion service
  - GCP: Cloud Audit Logs → Pub/Sub → ingestion service
- **Central bus:** All three feed into a central Kafka cluster
- **Normalization:** Map cloud-specific fields to OCSF/ECS:
  - AWS `userIdentity.arn` → `actor.user.uid`
  - Azure `userPrincipalName` → `actor.user.name`
  - GCP `protoPayload.authenticationInfo.principalEmail` → `actor.user.email_addr`
- **Storage:** Parquet on S3/GCS with partitioning by `date/cloud_provider/event_type`
- **Query layer:** Unified table (Athena/BigQuery/Trino) that queries across all clouds
- **Identity correlation:** Map the same user across clouds (Azure AD email → AWS IAM user → GCP principal)
- **Challenges:** Different API rate limits, retry strategies, regional data residency, cost of cross-cloud egress
