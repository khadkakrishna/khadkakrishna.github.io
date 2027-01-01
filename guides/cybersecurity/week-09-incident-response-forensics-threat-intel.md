# Week 9 — Incident Response, Forensics & Threat Intelligence

> **Phase 3: Advanced Cybersecurity Domains (Weeks 7–9)**  
> **Focus:** How data engineering supports incident investigations, digital forensics, threat intelligence operations, and advanced threat tracking  
> **Daily commitment:** 2–3 hours focused study + hands-on practice

---

## Day 41 (Mon) — Incident Response Process & Data Needs

### NIST Incident Response Lifecycle

```
┌──────────┐    ┌──────────┐    ┌─────────────┐    ┌───────────┐    ┌──────────┐    ┌──────────┐
│Preparation│───►│Detection │───►│Containment  │───►│Eradication│───►│Recovery  │───►│Lessons   │
│           │    │& Analysis│    │             │    │           │    │          │    │Learned   │
└──────────┘    └──────────┘    └─────────────┘    └───────────┘    └──────────┘    └──────────┘
     │                │               │                  │               │               │
     ▼                ▼               ▼                  ▼               ▼               ▼
  Playbooks      Log analysis    Block IPs/         Remove malware    Restore from    Detection
  IR plan        SIEM alerts     Isolate hosts      Patch vulns       backups         improvements
  Tools ready    IOC matching    Preserve evidence  Reset creds       Verify clean    Policy updates
```

### Incident Types & Data Requirements

| Incident Type | Key Data Sources | Time Sensitivity |
|--------------|-----------------|------------------|
| **Ransomware** | EDR, file system, network (C2) | Minutes (stop encryption) |
| **Data Breach** | DLP, database audit, cloud logs | Hours (stop exfiltration) |
| **Account Compromise** | Auth logs, identity provider | Minutes (revoke access) |
| **Malware** | EDR, sandboxing, network | Hours |
| **Insider Threat** | DLP, email, file access, HR data | Days (build evidence) |
| **DDoS** | Network flow, WAF, CDN | Minutes (mitigate) |

### Incident Timeline Reconstruction

```python
def build_incident_timeline(incident_id, data_sources):
    """
    Build a chronological timeline from multiple data sources 
    for incident investigation
    """
    timeline = []
    
    # Query each data source for events related to the incident
    for source in data_sources:
        events = source.query(
            iocs=incident.get_iocs(),  # IPs, domains, hashes, users
            time_range=(incident.first_seen - timedelta(days=7), 
                       incident.last_seen + timedelta(hours=24)),
            tenant_id=incident.tenant_id
        )
        
        for event in events:
            timeline.append({
                'timestamp': event.timestamp,
                'source': source.name,
                'event_type': event.type,
                'description': event.summary,
                'severity': event.severity,
                'entity': event.primary_entity,  # user, host, IP
                'raw_event': event.raw,
                'mitre_technique': event.get_mitre_mapping()
            })
    
    # Sort chronologically
    timeline.sort(key=lambda e: e['timestamp'])
    
    # Add time deltas between events
    for i in range(1, len(timeline)):
        timeline[i]['time_since_previous'] = (
            timeline[i]['timestamp'] - timeline[i-1]['timestamp']
        )
    
    return timeline
```

### Evidence Collection & Chain of Custody

| Requirement | Implementation |
|-------------|---------------|
| **Integrity** | Hash all evidence at collection (SHA-256) |
| **Immutability** | Write-once storage (S3 Object Lock) |
| **Chain of custody** | Log who accessed evidence, when, why |
| **Preservation** | Legal hold — prevent automatic deletion |
| **Completeness** | Capture raw + normalized + enriched data |

### Hands-on Practice
- Given a set of logs from a simulated breach, reconstruct the attack timeline
- Map each event to the MITRE ATT&CK framework
- Identify the initial access vector, persistence mechanism, and exfiltration method

---

## Day 42 (Tue) — Digital Forensics Data Engineering

### Forensic Data Sources

| Source | Content | Volume | Acquisition |
|--------|---------|--------|-------------|
| **Disk Image** | Full filesystem snapshot | GB-TB | dd, FTK Imager |
| **Memory Dump** | Running processes, network connections, keys | GB | WinPmem, LiME |
| **Network Capture** | Full packet capture | GB-TB | tcpdump, Wireshark |
| **Log Files** | System, application, security events | MB-GB | Log forwarding |
| **Cloud Snapshots** | VM disk snapshots, container state | GB-TB | Cloud APIs |

### Windows Forensic Artifacts

| Artifact | Location | Intelligence |
|----------|----------|-------------|
| **MFT** | $MFT | All file metadata (creation, modification, access times) |
| **Prefetch** | C:\Windows\Prefetch | Programs that were executed (even if deleted) |
| **ShimCache** | Registry SYSTEM hive | Programs that existed on disk |
| **AmCache** | C:\Windows\AppCompat | Program execution with hashes and paths |
| **USN Journal** | $UsnJrnl | File system change log |
| **Event Logs** | C:\Windows\System32\winevt | Security and system events |
| **Registry Hives** | SAM, SECURITY, SOFTWARE, SYSTEM | System config, user info, autoruns |
| **Browser Artifacts** | AppData | History, downloads, cookies |
| **Jump Lists** | AppData | Recently accessed files per application |

### Plaso/log2timeline — Super-Timeline Generation

```
# Generate a super-timeline from a disk image
log2timeline.py /cases/timeline.plaso /evidence/disk.E01

# Filter and output as CSV
psort.py -o l2tcsv /cases/timeline.plaso "date > '2024-01-10' AND date < '2024-01-20'"
```

**Super-timeline:** Combines ALL artifacts into one chronological timeline — file system, registry, event logs, browser history, prefetch — everything.

### Processing Forensic Data at Scale

```python
import pandas as pd

def process_plaso_timeline(timeline_csv: str, iocs: dict) -> pd.DataFrame:
    """Process a Plaso super-timeline and correlate with IOCs"""
    
    # Read timeline (can be millions of rows)
    df = pd.read_csv(timeline_csv, low_memory=False)
    
    # Standardize timestamps
    df['timestamp'] = pd.to_datetime(df['date'] + ' ' + df['time'])
    
    # Filter to investigation window
    df = df[(df['timestamp'] >= iocs['start_time']) & 
            (df['timestamp'] <= iocs['end_time'])]
    
    # Match against IOCs
    if 'file_hashes' in iocs:
        df['ioc_hash_match'] = df['sha256'].isin(iocs['file_hashes'])
    
    if 'domains' in iocs:
        df['ioc_domain_match'] = df['url'].apply(
            lambda x: any(d in str(x) for d in iocs['domains'])
        )
    
    if 'ips' in iocs:
        df['ioc_ip_match'] = df['host'].isin(iocs['ips'])
    
    # Flag high-interest events
    df['is_interesting'] = (
        df.get('ioc_hash_match', False) | 
        df.get('ioc_domain_match', False) | 
        df.get('ioc_ip_match', False)
    )
    
    return df.sort_values('timestamp')
```

### Hands-on Practice
- Process a forensic timeline (Plaso output or simulated data)
- Correlate with SIEM logs to build a comprehensive incident timeline
- Identify key forensic artifacts that tell the attack story

---

## Day 43 (Wed) — Threat Intelligence Engineering

### Threat Intelligence Lifecycle

```
Planning → Collection → Processing → Analysis → Dissemination → Feedback
   │           │            │           │            │              │
   ▼           ▼            ▼           ▼            ▼              ▼
 Define     Gather       Normalize   Assess       Distribute     Improve
 PIRs       from         & enrich    relevance    to consumers   collection
            feeds                    & context    (SIEM, EDR)    priorities
```

### Types of Threat Intelligence

| Type | Audience | Content | Shelf Life |
|------|----------|---------|-----------|
| **Strategic** | Executives, CISO | Threat landscape, trends, risks | Months-years |
| **Operational** | Security managers | Attack campaigns, threat actor profiles | Weeks-months |
| **Tactical** | Detection engineers | IOCs, detection rules, TTPs | Days-weeks |

### IOC Lifecycle Management

```python
class IOCManager:
    """Manage IOC lifecycle: ingest, score, age, expire"""
    
    def ingest_ioc(self, ioc: dict):
        """Process new IOC from feed"""
        # Check for duplicates
        existing = self.db.find(type=ioc['type'], value=ioc['value'])
        
        if existing:
            # Update: increase confidence if multiple sources report
            existing.sources.add(ioc['source'])
            existing.confidence = min(100, existing.confidence + 10)
            existing.last_seen = datetime.utcnow()
            self.db.update(existing)
        else:
            # New IOC
            record = {
                'type': ioc['type'],  # ip, domain, hash, url
                'value': ioc['value'],
                'sources': {ioc['source']},
                'confidence': ioc.get('confidence', 50),
                'first_seen': datetime.utcnow(),
                'last_seen': datetime.utcnow(),
                'tags': ioc.get('tags', []),
                'expiry': self._calculate_expiry(ioc['type']),
                'status': 'active'
            }
            self.db.insert(record)
    
    def _calculate_expiry(self, ioc_type: str) -> datetime:
        """IOC types have different useful lifespans"""
        expiry_days = {
            'ip': 30,       # IPs change frequently
            'domain': 90,   # Domains last longer
            'hash': 365,    # File hashes are stable
            'url': 14,      # URLs are very ephemeral
        }
        return datetime.utcnow() + timedelta(days=expiry_days.get(ioc_type, 30))
    
    def age_iocs(self):
        """Reduce confidence of aging IOCs"""
        for ioc in self.db.find(status='active'):
            age_days = (datetime.utcnow() - ioc.last_seen).days
            if age_days > 30:
                ioc.confidence = max(0, ioc.confidence - 5)
            if ioc.confidence == 0 or datetime.utcnow() > ioc.expiry:
                ioc.status = 'expired'
            self.db.update(ioc)
```

### Automated Threat Intel Pipeline

```
┌─────────────────────────────────────────────────────────────────┐
│                  Threat Intel Pipeline                          │
│                                                                │
│  Feeds:          Processing:         Distribution:              │
│  ┌──────┐       ┌───────────┐       ┌────────────┐            │
│  │ MISP │──►    │ Normalize │       │ SIEM rules │            │
│  │ OTX  │──►    │ to STIX   │──►    │ EDR block  │            │
│  │ VT   │──►    │ Dedup     │       │ Firewall   │            │
│  │ OSINT│──►    │ Score     │       │ DNS filter │            │
│  │Custom│──►    │ Age       │       │ API (hunt) │            │
│  └──────┘       └───────────┘       └────────────┘            │
│                      │                                         │
│                      ▼                                         │
│                 ┌──────────┐                                   │
│                 │ IOC DB   │ ← Queryable by all consumers      │
│                 │ (Redis/  │                                   │
│                 │  Elastic)│                                   │
│                 └──────────┘                                   │
└─────────────────────────────────────────────────────────────────┘
```

### Hands-on Practice
- Build an automated threat intel pipeline:
  - Aggregate 3+ OSINT feeds (OTX, abuse.ch, URLhaus)
  - Normalize to STIX format
  - Deduplicate by value
  - Score confidence based on source count and age
  - Serve via REST API for real-time matching

---

## Day 44 (Thu) — Ransomware & APTs

### Ransomware Kill Chain

```
1. Initial Access        → Phishing email, exposed RDP, vulnerable VPN
2. Execution             → Macro, PowerShell, exploited vulnerability
3. Persistence           → Scheduled task, registry run key, service
4. Privilege Escalation  → Exploit, credential theft, misconfiguration
5. Defense Evasion       → Disable AV, delete logs, timestomping
6. Credential Access     → Mimikatz, LSASS dump, Kerberoasting
7. Discovery             → Network scanning, AD enumeration
8. Lateral Movement      → RDP, PsExec, SMB, WMI
9. Collection            → Stage data for exfiltration
10. Exfiltration         → Copy data to attacker infrastructure
11. Impact               → Encrypt files, delete backups, ransom note
```

### Ransomware Detection Analytics

```python
def detect_mass_file_encryption(file_events, window_minutes=5, threshold=100):
    """Detect ransomware encryption by monitoring file system events"""
    
    alerts = []
    
    # Group by host and time window
    for host, events in file_events.groupby('hostname'):
        events = events.sort_values('timestamp')
        
        # Sliding window analysis
        for i, window_start in enumerate(events['timestamp']):
            window_end = window_start + timedelta(minutes=window_minutes)
            window_events = events[
                (events['timestamp'] >= window_start) & 
                (events['timestamp'] <= window_end)
            ]
            
            # Ransomware indicators
            renamed_count = len(window_events[window_events['action'] == 'rename'])
            created_count = len(window_events[window_events['action'] == 'create'])
            deleted_count = len(window_events[window_events['action'] == 'delete'])
            
            # Check for extension changes (file.doc → file.doc.encrypted)
            extension_changes = window_events[
                window_events['new_extension'].isin([
                    '.encrypted', '.locked', '.crypto', '.crypt', 
                    '.locky', '.cerber', '.zepto', '.aes256'
                ])
            ]
            
            # Check for ransom note creation
            ransom_notes = window_events[
                window_events['file_name'].str.lower().str.contains(
                    'readme|ransom|decrypt|restore|recover', na=False
                )
            ]
            
            if (renamed_count > threshold or 
                len(extension_changes) > 50 or 
                len(ransom_notes) > 0):
                alerts.append({
                    'hostname': host,
                    'timestamp': window_start,
                    'renamed_files': renamed_count,
                    'extension_changes': len(extension_changes),
                    'ransom_notes': len(ransom_notes),
                    'severity': 'CRITICAL',
                    'description': 'Potential ransomware encryption detected'
                })
                break  # One alert per host per detection
    
    return alerts
```

### C2 Beaconing Detection for APTs

```python
def detect_apt_beaconing(network_events, min_days=7):
    """
    APTs beacon over long periods with high regularity.
    Look for consistent patterns over days/weeks.
    """
    results = []
    
    for (src, dst), events in network_events.groupby(['source_ip', 'dest_ip']):
        events = events.sort_values('timestamp')
        
        # Must span multiple days (APT indicator)
        span_days = (events['timestamp'].max() - events['timestamp'].min()).days
        if span_days < min_days:
            continue
        
        # Calculate inter-arrival times
        intervals = events['timestamp'].diff().dt.total_seconds().dropna()
        
        if len(intervals) < 20:
            continue
        
        mean_interval = intervals.mean()
        std_interval = intervals.std()
        jitter = std_interval / mean_interval if mean_interval > 0 else float('inf')
        
        # Low jitter over many days = APT beaconing
        if jitter < 0.1 and span_days >= min_days:
            results.append({
                'source_ip': src,
                'dest_ip': dst,
                'span_days': span_days,
                'beacon_count': len(events),
                'mean_interval_minutes': mean_interval / 60,
                'jitter': jitter,
                'first_seen': events['timestamp'].min(),
                'last_seen': events['timestamp'].max(),
                'severity': 'CRITICAL' if span_days > 30 else 'HIGH'
            })
    
    return sorted(results, key=lambda x: x['span_days'], reverse=True)
```

### Hands-on Practice
- Build ransomware detection analytics
- Monitor file system events for mass encryption patterns
- Detect C2 beaconing over extended time periods
- Build shadow copy deletion detection

---

## Day 45 (Fri) — Dark Web & External Threat Monitoring

### External Threat Monitoring Data Sources

| Source | Content | Use Case |
|--------|---------|----------|
| **Credential leaks** | Username/password from breaches | Proactive credential reset |
| **Paste sites** | Pastebin, GitHub Gists | Leaked data, credentials, configs |
| **Domain monitoring** | New registrations, typosquats | Brand protection, phishing detection |
| **Certificate transparency** | All issued TLS certificates | Detect unauthorized certificates |
| **Dark web forums** | Threat actor discussions | Early warning of targeted attacks |

### Credential Leak Monitoring Pipeline

```python
import hashlib

def check_credentials_against_breach(employee_emails: list, breach_data: dict) -> list:
    """
    Check employee credentials against breach databases.
    Uses k-anonymity (like HaveIBeenPwned API) to avoid exposing passwords.
    """
    compromised = []
    
    for email in employee_emails:
        # Check if email appears in breach data
        email_hash = hashlib.sha256(email.lower().encode()).hexdigest()
        
        if email_hash in breach_data['email_hashes']:
            breach_info = breach_data['email_hashes'][email_hash]
            compromised.append({
                'email': email,
                'breach_name': breach_info['source'],
                'breach_date': breach_info['date'],
                'data_exposed': breach_info['exposed_fields'],
                'action_required': 'password_reset',
                'priority': 'high' if 'password' in breach_info['exposed_fields'] else 'medium'
            })
    
    return compromised
```

### Hands-on Practice
- Build an automated credential leak monitoring pipeline
- Ingest breach data → hash-match against employee credentials
- Alert on matches with recommended actions
- Monitor domain registrations for typosquats

---

## Weekend — Review & Mini-Project

### Complete Incident Response Data Toolkit
Given a simulated incident:
1. Collect evidence from multiple data sources
2. Build chronological timeline
3. Identify IOCs and map to MITRE ATT&CK
4. Match IOCs against threat intelligence
5. Generate automated incident report

---

## Preserve uncertainty in an incident timeline

Two collectors have different clock error bounds. Treat a timestamp as an interval before claiming an order. Keep original timestamps and uncertainty estimates with the evidence. The [NIST incident response guide](https://csrc.nist.gov/pubs/sp/800/61/r3/final) provides the broader response framework.

```python
events = {"A": (10, 2), "B": (13, 2), "C": (20, 1)}
for key in ["B", "C"]:
    t, error = events[key]
    print(key, 10 + 2 < t - error)
```

```text
B False
C True
```

## Scenario-Based Interview Questions

### Question 1: Ransomware Investigation
**Scenario:** At 2 AM Saturday, alerts fire across 200 hosts for a single customer. File system monitoring shows mass file renaming with `.lockbit` extension. Network logs show the first C2 communication started 3 weeks ago from a single host. The customer's backups are on a network share that's also encrypted.

**Question:** Walk through your investigation using your data platform. What's the timeline you'd reconstruct, and what data engineering lessons does this teach?

**Expected Answer Points:**
- **Timeline reconstruction:**
  1. **3 weeks ago:** Find the first C2 beacon (network logs — beaconing detection)
  2. **Patient zero:** Which host first connected to the C2? (likely initial compromise)
  3. **Persistence:** Check for scheduled tasks, services, registry changes on patient zero
  4. **Credential theft:** Sysmon Event 10 (LSASS access), Event 4624 type 3/10 from patient zero to other hosts
  5. **Lateral movement:** Map all authentication events from compromised credentials to see which hosts were accessed
  6. **Exfiltration check:** Outbound data volume analysis for the 3-week window
  7. **Encryption start:** File system events showing mass rename — timestamp = 2 AM Saturday
  8. **Backup destruction:** File events on backup share showing encryption
- **Data queries:**

  ```sql
  -- Find patient zero
  SELECT source_host, MIN(event_time) as first_beacon
  FROM network_events
  WHERE dest_ip IN (SELECT ip FROM ioc_list WHERE incident_id = 'INC-001')
  GROUP BY source_host
  ORDER BY first_beacon;
  
  -- Map lateral movement
  SELECT source_ip, dest_ip, user, logon_type, event_time
  FROM auth_events
  WHERE user IN (SELECT user FROM compromised_accounts)
    AND event_time BETWEEN '2024-01-01' AND '2024-01-15'
  ORDER BY event_time;
  ```
- **Data engineering lessons:**
  - 3 weeks of C2 went undetected → beaconing detection needed
  - Need 30+ days of network data retention for investigation
  - Backups on network shares are vulnerable → immutable/offline backups
  - Real-time file system monitoring with ransomware-specific detection rules

---

### Question 2: Threat Intelligence Pipeline Design
**Scenario:** Your company currently relies on manually downloaded CSV files from threat intel feeds. An analyst downloads them weekly, uploads to the SIEM, and they're rarely updated. There are frequent complaints about stale IOCs causing false positives and fresh IOCs not being available.

**Question:** Design an automated threat intelligence platform. Include ingestion, processing, distribution, and lifecycle management.

**Expected Answer Points:**
- **Architecture:**

  ```
  Feed APIs ──► Scheduler (every 5 min) ──► Kafka ──► Processing ──► IOC DB ──► Distribution
  TAXII Feeds ──►                                         │              │          │
  MISP ──►                                                ▼              ▼          ├── SIEM
  Custom feeds ──►                                   Normalize     Redis/ES    ├── EDR
                                                     Dedup         (lookup)    ├── Firewall
                                                     Score                     └── API
                                                     Enrich
  ```
- **Processing:**
  - Normalize all feeds to STIX 2.1 format
  - Deduplicate: same IOC from multiple feeds = one record (increase confidence)
  - Score: confidence based on source reputation × number of sources × age
  - Enrich: add context (related threat actors, campaigns, TTPs)
- **Lifecycle management:**
  - Age-based expiry: IPs expire after 30 days, domains 90 days, hashes 365 days
  - Confidence decay: reduce confidence by 5 points every 30 days without reconfirmation
  - False positive tracking: if analysts mark an IOC as FP, reduce confidence / add to allowlist
  - Version tracking: when was each IOC added, updated, expired?
- **Distribution:**
  - SIEM: Push high-confidence IOCs as lookup tables (update every 5 minutes)
  - EDR: Push file hash blocklist (via EDR API)
  - Firewall: Push IP blocklist (high confidence only)
  - API: Real-time lookup for enrichment pipeline
- **Metrics:** IOC count by type/source, freshness (average age), match rate, false positive rate per feed

---

### Question 3: Forensic Timeline at Scale
**Scenario:** During a breach investigation, you need to analyze forensic data from 50 compromised hosts. Each host has a disk image (500GB), memory dump (16GB), and 90 days of log data. Total data: ~25TB of forensic evidence.

**Question:** How do you process this forensic data efficiently? You have 48 hours before a regulatory reporting deadline.

**Expected Answer Points:**
- **Parallel processing strategy:**
  - Don't process sequentially — 50 hosts × hours each = too slow
  - Spin up 50 parallel Plaso/log2timeline instances (one per host)
  - Use cloud compute (EC2/GCE) for burst capacity
  - Process artifacts in priority order: event logs first (fast, high value), then MFT, then full timeline
- **Pipeline:**

  ```
  Disk Images (S3) ──► EC2 Workers (50 parallel) ──► Plaso Super-Timelines ──► Central Analysis DB
                                                                                      │
                                                                                      ▼
                                                                               Unified Timeline
                                                                               (all 50 hosts)
  ```
- **Prioritized analysis:**
  1. **Hour 1-4:** Extract and analyze event logs from all hosts (fast, structured)
  2. **Hour 4-12:** Run Plaso on all hosts in parallel (automated, runs while you analyze logs)
  3. **Hour 12-24:** Correlate Plaso output with IOCs, build unified cross-host timeline
  4. **Hour 24-48:** Deep dive on key hosts, finalize report
- **Cross-host correlation:**
  - Import all timelines into Elasticsearch or Spark
  - Search for common IOCs across all hosts
  - Build lateral movement map (which host was accessed from which)
  - Identify the initial compromise host and trace the attack path

---

### Question 4: APT Detection
**Scenario:** A threat hunter suspects that a nation-state APT has been in your customer's network for months. APTs are known for being slow, stealthy, and using legitimate tools (living off the land). Standard detection rules haven't triggered any alerts.

**Question:** What data and analytical techniques would you use to find evidence of a long-term APT presence? Design the hunting queries.

**Expected Answer Points:**
- **Long-term beaconing analysis (30-90 days):**

  ```sql
  -- Find connections with consistent intervals over weeks
  -- (APTs beacon reliably to maintain C2)
  SELECT source_ip, dest_ip, dest_port,
         COUNT(*) as connections,
         AVG(interval_sec) as avg_interval,
         STDDEV(interval_sec) / AVG(interval_sec) as jitter,
         DATEDIFF(MAX(event_time), MIN(event_time)) as span_days
  FROM network_connections_with_intervals
  WHERE span_days > 14
    AND jitter < 0.15
    AND connections > 100
  ORDER BY span_days DESC;
  ```
- **Rare process execution across fleet:**
  - Find processes that run on only 1-2 hosts out of thousands (attacker tools)
  - Check for renamed system utilities (cmd.exe copied as svchost.exe)
- **Unusual scheduled tasks:**
  - New scheduled tasks created in the last 90 days
  - Tasks running unusual executables or PowerShell with encoded commands
- **DNS anomalies:**
  - Domains queried by only one host (unique C2 domains)
  - Domains with unusual TLD or newly registered
- **Data movement patterns:**
  - Internal hosts uploading data to external cloud storage
  - Unusual SMB/RDP connections between servers that don't normally communicate
- **Authentication anomalies:**
  - Service accounts used from unexpected hosts
  - After-hours privileged access patterns

---

### Question 5: Incident Report Generation
**Scenario:** After investigating a security incident, you need to generate a comprehensive incident report for the customer, your internal team, and potentially regulators. The investigation data is spread across your SIEM, EDR platform, threat intel database, and ticketing system.

**Question:** Design an automated incident report generation pipeline that pulls data from all sources and creates a structured report.

**Expected Answer Points:**
- **Data sources to aggregate:**
  - SIEM: detection alerts, investigation queries, log excerpts
  - EDR: process trees, IOCs found on endpoints, containment actions
  - Threat intel: matched IOCs, related campaigns, threat actor attribution
  - Ticketing: analyst notes, timeline of response actions, escalation history
  - Network: connection graphs, data transfer volumes
- **Report structure (automated sections):**
  1. **Executive Summary** — auto-generated from incident severity, type, impact scope
  2. **Timeline** — chronological events from all data sources
  3. **Affected Assets** — list of compromised hosts, users, data
  4. **IOCs** — all indicators found during investigation
  5. **MITRE ATT&CK Mapping** — techniques used by the attacker
  6. **Response Actions** — containment and remediation steps taken
  7. **Recommendations** — auto-generated based on gaps identified
- **Pipeline:**

  ```
  Incident Closed (trigger)
  → Aggregate data from all sources (API calls)
  → Build timeline (chronological merge)
  → Map to MITRE ATT&CK
  → Calculate impact metrics
  → Generate report (Jinja2 template → PDF/HTML)
  → Distribute to stakeholders
  ```

## Review questions

**1. Can A be placed before B with certainty?**

Their possible times overlap from eleven to twelve. Seek independent sequence records.

**2. Does A preceding C prove causation?**

No. Establish a relationship through correlated records and alternative explanations.

**3. How should a correction be recorded?**

Preserve the original observation and document the adjustment, source, analyst and rationale separately.
