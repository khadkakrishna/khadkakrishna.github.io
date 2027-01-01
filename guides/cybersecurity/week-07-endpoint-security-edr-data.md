# Week 7 — Endpoint Security & EDR Data

> **Phase 3: Advanced Cybersecurity Domains (Weeks 7–9)**  
> **Focus:** Deep dive into endpoint detection, malware analysis, vulnerability management, and identity security data  
> **Daily commitment:** 2–3 hours focused study + hands-on practice

---

## Day 31 (Mon) — Endpoint Detection & Response (EDR) Fundamentals

### What EDR Agents Collect

EDR agents run on every endpoint and collect telemetry about everything happening on that system:

| Data Type | What's Collected | Volume | Detection Use |
|-----------|-----------------|--------|---------------|
| **Process** | Process creation, command line, parent process, hash, user | Very High | Malware execution, living-off-the-land |
| **File** | Create, modify, delete, rename, hash | Very High | Ransomware, data staging |
| **Network** | Outbound/inbound connections per process | High | C2 communication, lateral movement |
| **Registry** | Key create/modify/delete (Windows) | Medium | Persistence mechanisms |
| **DLL/Module** | Libraries loaded into processes | High | DLL injection, sideloading |
| **DNS** | Per-process DNS resolution | Medium | C2 domain resolution |
| **User** | Logon/logoff, privilege changes | Medium | Credential abuse |

### Major EDR Platforms

| Platform | Vendor | Key Differentiator |
|----------|--------|-------------------|
| **Falcon** | CrowdStrike | Cloud-native, lightweight agent, threat intel |
| **Singularity** | SentinelOne | AI-powered, autonomous response |
| **Defender for Endpoint** | Microsoft | Integrated with Windows, M365 |
| **Carbon Black** | VMware/Broadcom | Application allowlisting, Linux focus |
| **Cortex XDR** | Palo Alto Networks | Network + endpoint correlation |

### EDR Data Volume
```
Per endpoint per day:
- Process events:     ~50,000 - 200,000
- File events:        ~100,000 - 500,000
- Network events:     ~10,000 - 100,000
- Registry events:    ~5,000 - 50,000
- Total per endpoint: ~200,000 - 1,000,000 events/day

For 10,000 endpoints: 2B - 10B events/day
At ~500 bytes/event: 1TB - 5TB/day raw data
```

### Process Telemetry Deep Dive

#### Process Tree
```
explorer.exe (PID: 1234)
├── outlook.exe (PID: 2345)
│   └── WINWORD.EXE (PID: 3456)        ← User opened attachment
│       └── powershell.exe (PID: 4567)  ← Macro executed PowerShell
│           └── cmd.exe (PID: 5678)     ← Download cradle
│               └── beacon.exe (PID: 6789)  ← Cobalt Strike
│                   ├── whoami.exe          ← Reconnaissance
│                   ├── net.exe            ← Network enumeration
│                   └── mimikatz.exe       ← Credential theft
```

**Why process trees matter:** The parent-child relationship tells the story of an attack. Word spawning PowerShell is suspicious. svchost spawning cmd.exe is suspicious.

#### Key Process Fields
```json
{
    "event_type": "process_create",
    "timestamp": "2024-01-15T10:30:00Z",
    "hostname": "WORKSTATION-01",
    "process": {
        "name": "powershell.exe",
        "path": "C:\\Windows\\System32\\WindowsPowerShell\\v1.0\\powershell.exe",
        "pid": 4567,
        "command_line": "powershell -enc SQBFAFgAIAAoAE4AZQB3AC0ATwBiAGoAZQBjAHQA...",
        "hash_sha256": "abc123...",
        "user": "CORP\\jsmith",
        "integrity_level": "medium"
    },
    "parent_process": {
        "name": "WINWORD.EXE",
        "pid": 3456,
        "path": "C:\\Program Files\\Microsoft Office\\root\\Office16\\WINWORD.EXE"
    }
}
```

### Hands-on Practice
- Download Mordor/Security Datasets (pre-recorded attack data)
- Build process trees from raw EDR events
- Identify suspicious parent-child relationships
- Visualize the attack progression

---

## Day 32 (Tue) — Endpoint Telemetry Data Engineering

### Challenges at Scale

| Challenge | Description | Solution |
|-----------|-------------|----------|
| **Volume** | Billions of events/day | Aggressive filtering, compression |
| **Agent-side filtering** | Can't send everything | Smart filtering at the agent |
| **Schema diversity** | Each EDR vendor has different schemas | Normalize to OCSF/ECS |
| **Deduplication** | Same event from multiple collectors | Dedup by event hash |
| **Process tree reconstruction** | Events arrive out of order | Stateful stream processing |
| **Storage optimization** | Months of retention needed | Columnar format, tiered storage |

### Agent-Side vs. Cloud-Side Filtering

```
                Agent-Side Filtering              Cloud-Side Filtering
                (Reduce at source)                (Filter after ingestion)

Volume:         Send 10% of events                Send 100%, filter later
Bandwidth:      Low                               High
Flexibility:    Must decide upfront               Can change filters retroactively
Risk:           May miss important events          No data loss risk
Cost:           Cheaper ingestion                  More expensive ingestion
```

**Best practice:** Filter high-noise, low-value events at agent (e.g., svchost file reads). Send everything else to cloud. Apply secondary filtering during processing.

### Process Tree Reconstruction

```python
from collections import defaultdict

class ProcessTreeBuilder:
    """Reconstruct process trees from out-of-order EDR events"""
    
    def __init__(self):
        self.processes = {}  # pid -> process info
        self.children = defaultdict(list)  # parent_pid -> [child_pids]
    
    def add_event(self, event):
        pid = event['process']['pid']
        ppid = event.get('parent_process', {}).get('pid')
        
        self.processes[pid] = {
            'name': event['process']['name'],
            'command_line': event['process'].get('command_line', ''),
            'user': event['process'].get('user', ''),
            'timestamp': event['timestamp'],
            'hash': event['process'].get('hash_sha256', ''),
            'parent_pid': ppid
        }
        
        if ppid:
            self.children[ppid].append(pid)
    
    def get_tree(self, root_pid, depth=0):
        """Recursively build process tree"""
        if root_pid not in self.processes:
            return None
        
        node = self.processes[root_pid].copy()
        node['depth'] = depth
        node['children'] = [
            self.get_tree(child_pid, depth + 1)
            for child_pid in self.children.get(root_pid, [])
            if child_pid in self.processes
        ]
        return node
    
    def find_suspicious_trees(self):
        """Flag suspicious parent-child relationships"""
        suspicious = []
        rules = [
            # Office app spawning shell
            (lambda p, c: 'WINWORD' in p['name'].upper() and 
             c['name'].lower() in ['powershell.exe', 'cmd.exe', 'wscript.exe']),
            # Browser spawning shell
            (lambda p, c: p['name'].lower() in ['chrome.exe', 'firefox.exe', 'msedge.exe'] and 
             c['name'].lower() in ['powershell.exe', 'cmd.exe']),
            # svchost spawning unusual children
            (lambda p, c: p['name'].lower() == 'svchost.exe' and 
             c['name'].lower() in ['powershell.exe', 'cmd.exe', 'whoami.exe']),
        ]
        
        for pid, proc in self.processes.items():
            for child_pid in self.children.get(pid, []):
                child = self.processes.get(child_pid)
                if child:
                    for rule in rules:
                        if rule(proc, child):
                            suspicious.append((proc, child))
        
        return suspicious
```

### Storage Optimization for Endpoint Data

```sql
-- Optimized table design for endpoint telemetry
CREATE TABLE endpoint_events (
    event_id        STRING,
    event_type      STRING,        -- 'process_create', 'file_create', 'network_connect'
    event_time      TIMESTAMP,
    
    -- Common fields
    hostname        STRING,
    tenant_id       STRING,
    
    -- Process fields (nullable for non-process events)
    process_name    STRING,
    process_pid     INT,
    process_ppid    INT,
    process_hash    STRING,
    command_line    STRING,
    process_user    STRING,
    
    -- File fields (nullable)
    file_path       STRING,
    file_hash       STRING,
    file_action     STRING,       -- 'create', 'modify', 'delete'
    
    -- Network fields (nullable)
    dest_ip         STRING,
    dest_port       INT,
    protocol        STRING,
    bytes_sent      BIGINT,
    bytes_received  BIGINT
)
PARTITIONED BY (tenant_id, date, event_type)
STORED AS PARQUET
TBLPROPERTIES (
    'parquet.compression' = 'ZSTD',
    'parquet.block.size' = 134217728  -- 128MB row groups
);
```

### Hands-on Practice
- Build a pipeline that ingests endpoint telemetry
- Implement deduplication (by event hash)
- Reconstruct process trees from events
- Create queryable timeline per host

---

## Day 33 (Wed) — Malware Analysis Data & Indicators

### Static vs. Dynamic Analysis Indicators

| Aspect | Static Analysis | Dynamic Analysis |
|--------|----------------|-----------------|
| **Method** | Examine file without executing | Execute in sandbox, observe behavior |
| **Indicators** | Hashes, PE headers, strings, imports | Network connections, file drops, registry changes |
| **Speed** | Fast (seconds) | Slow (minutes) |
| **Evasion** | Packing, obfuscation | VM detection, delayed execution |

### IOC Types and Pyramid of Pain

```
                ┌──────────┐
               │   TTPs    │  ← Kill chain stage, attack technique
              ├────────────┤     Most valuable, hardest to change
             │    Tools    │  ← Cobalt Strike, Mimikatz
            ├──────────────┤
           │   Artifacts   │  ← Registry keys, mutexes, file paths
          ├────────────────┤
         │    Domains      │  ← C2 domains, phishing domains
        ├──────────────────┤
       │   IP Addresses    │  ← C2 servers, scanning infrastructure
      ├────────────────────┤
     │    Hash Values      │  ← MD5/SHA256 of malware files
     └────────────────────┘     Least valuable, trivially changed
```

### Threat Intelligence Pipeline

```
OSINT Feeds ──►┐
Commercial   ──►├──► Collect ──► Normalize ──► Dedup ──► Score ──► Store ──► Match
Feeds         ──►│    (API/     (to STIX)     (by       (age,    (IOC    (against
Internal     ──►┘     TAXII)                   value)    source,  DB)     events)
                                                         context)
```

### STIX/TAXII Implementation

```python
from stix2 import Indicator, Bundle, ThreatActor, Relationship

# Create a STIX indicator from raw threat intel
indicator = Indicator(
    name="Malicious IP - C2 Server",
    pattern="[ipv4-addr:value = '203.0.113.50']",
    pattern_type="stix",
    valid_from="2024-01-15T00:00:00Z",
    labels=["malicious-activity"],
    confidence=85,
    external_references=[{
        "source_name": "Internal Research",
        "description": "Identified as C2 for APT group"
    }]
)

# Create threat actor
threat_actor = ThreatActor(
    name="APT-X",
    threat_actor_types=["nation-state"],
    sophistication="advanced"
)

# Link indicator to actor
relationship = Relationship(
    source_ref=indicator.id,
    target_ref=threat_actor.id,
    relationship_type="indicates"
)

# Bundle for sharing
bundle = Bundle(objects=[indicator, threat_actor, relationship])
```

### Hands-on Practice
- Build a threat intel ingestion pipeline:
  - Fetch IOCs from MISP/OTX (open source feeds)
  - Normalize to STIX format
  - Store in a searchable database
  - Match against incoming events in real-time

---

## Day 34 (Thu) — Vulnerability Management Data

### Vulnerability Data Pipeline

```
Scanners (Qualys/Nessus) ──► Raw Scan Results ──► Normalize ──► Enrich ──► Prioritize ──► Dashboard
                                                       │            │
                                                       ▼            ▼
                                                   CVE/CVSS     Asset Criticality
                                                   EPSS Score   Threat Intel
                                                   KEV List     Exploit Availability
```

### Vulnerability Scoring

| Score | System | Range | Description |
|-------|--------|-------|-------------|
| **CVSS** | NVD | 0-10 | Base severity of vulnerability |
| **EPSS** | FIRST.org | 0-1 | Probability of exploitation in next 30 days |
| **KEV** | CISA | Boolean | Known to be actively exploited |

### Prioritization Formula
```
Priority Score = (CVSS × 0.3) + (EPSS × 100 × 0.3) + (Asset Criticality × 0.2) + (Exploit Available × 0.2)

Where:
- CVSS: 0-10
- EPSS: 0-1 (scaled to 0-10)
- Asset Criticality: 0-10 (crown jewels = 10)
- Exploit Available: 0 or 10
```

### Hands-on Practice
- Build a vulnerability data pipeline
- Ingest scan results → enrich with EPSS scores
- Correlate with asset inventory → prioritize based on risk
- Dashboard showing top vulnerabilities by priority

---

## Day 35 (Fri) — Identity & Access Management (IAM) Data

### Identity Attack Patterns

| Attack | Description | Detection Data |
|--------|-------------|----------------|
| **Password Spraying** | Try common passwords across many accounts | Auth logs: many accounts, few attempts each |
| **Credential Stuffing** | Use leaked credentials | Auth logs: many failures from varied IPs |
| **Kerberoasting** | Request service tickets, crack offline | Windows Event 4769 (TGS request) |
| **Golden Ticket** | Forge Kerberos TGT | Event 4768 anomalies, impossible ticket lifetime |
| **Pass-the-Hash** | Use NTLM hash without cracking | Event 4624 type 3 with NTLM from unusual source |
| **Impossible Travel** | Login from two locations too quickly | Auth logs: geolocation + time analysis |

### Identity Analytics Pipeline

```python
def detect_impossible_travel(auth_events, max_speed_kmh=900):
    """Detect logins from geographically impossible locations"""
    from geopy.distance import geodesic
    
    # Sort by user and time
    user_events = defaultdict(list)
    for event in auth_events:
        if event['outcome'] == 'success' and event.get('geo'):
            user_events[event['user']].append(event)
    
    alerts = []
    for user, events in user_events.items():
        events.sort(key=lambda e: e['timestamp'])
        for i in range(1, len(events)):
            prev, curr = events[i-1], events[i]
            
            distance_km = geodesic(
                (prev['geo']['lat'], prev['geo']['lon']),
                (curr['geo']['lat'], curr['geo']['lon'])
            ).km
            
            time_diff_hours = (curr['timestamp'] - prev['timestamp']).total_seconds() / 3600
            
            if time_diff_hours > 0:
                required_speed = distance_km / time_diff_hours
                if required_speed > max_speed_kmh and distance_km > 100:
                    alerts.append({
                        'user': user,
                        'from': prev['geo'],
                        'to': curr['geo'],
                        'distance_km': distance_km,
                        'time_hours': time_diff_hours,
                        'speed_kmh': required_speed,
                        'severity': 'high'
                    })
    
    return alerts
```

### Hands-on Practice
- Build an identity analytics pipeline:
  - Ingest AD/Azure AD auth logs
  - Detect impossible travel
  - Detect password spraying (many users, few attempts each)
  - Detect dormant account usage
  - Detect unusual privilege escalation

---

## Weekend — Review & Mini-Project

### Endpoint + Identity Correlation Engine
Build a timeline showing the full attack story:
1. User logs in (identity data)
2. Runs suspicious process (endpoint data)
3. Accesses sensitive file (endpoint data)
4. Exfiltrates data (network data)

This is essentially a mini-investigation pipeline that correlates across data sources.

---

## Disambiguate reused process IDs

Endpoint records can reuse a numeric process ID after exit. Select a process instance by host, boot and lifetime. For this single-host, single-boot trace the end timestamp is exclusive.

```python
lifetimes = [(7, 10, 15), (7, 15, 21)]
for t in (14, 15, 21):
    print(t, [start for pid, start, end in lifetimes if pid == 7 and start <= t < end])
```

```text
14 [10]
15 [15]
21 []
```

## Scenario-Based Interview Questions

### Question 1: EDR Data at Scale
**Scenario:** Your MDR company onboards a new enterprise customer with 50,000 endpoints. Each endpoint generates ~500,000 EDR events per day. Your current pipeline handles 10,000 endpoints comfortably.

**Question:** How do you scale your data pipeline to handle this 5x increase? What are the bottlenecks and how do you address them?

**Expected Answer Points:**
- **Volume calculation:** 50K endpoints × 500K events = 25B events/day = ~290K EPS
- **Bottleneck analysis:**
  1. **Ingestion:** Kafka needs more partitions and brokers. Add 5x capacity or use dedicated topic
  2. **Processing:** Spark/Flink needs more parallelism. Scale consumer groups
  3. **Storage:** ~5-12TB/day raw → use agent-side filtering to reduce to ~2TB/day
  4. **Query:** Elasticsearch hot tier needs more nodes for this customer's data
- **Agent-side optimization:**
  - Filter out high-volume, low-value events at the agent (e.g., known-good process file reads)
  - Deduplicate repetitive events (same process reading same file repeatedly)
  - Compress before sending (lz4)
- **Pipeline optimization:**
  - Dedicated Kafka topic/partition for this customer (noisy neighbor prevention)
  - Process tree computation in Flink (stateful, keyed by host)
  - Store in separate partition prefix for query isolation
- **Monitoring:** Per-customer ingestion metrics, lag monitoring, data completeness checks

---

### Question 2: Process Tree Detection
**Scenario:** An attacker compromises a system through a phishing email. The attack chain is: Outlook → Word macro → PowerShell → certutil (download) → beacon.exe → mimikatz. Your EDR data captures all process creation events but they arrive out of order due to network delays.

**Question:** Design the data processing pipeline that reconstructs this process tree in near-real-time and generates an alert for the suspicious execution chain.

**Expected Answer Points:**
- **Stateful stream processing (Flink):**
  - Key events by `hostname` — all events for a host go to the same processor
  - Maintain process table in Flink state (RocksDB): `pid → process info` per host
  - When a process_create event arrives, link to parent via ppid
  - Handle out-of-order: buffer orphan events (child arrived before parent), re-link when parent arrives
- **Detection rules on the tree:**

  ```
  Rule 1: Office app → shell (Word → PowerShell) → CRITICAL
  Rule 2: Shell → download tool (PowerShell → certutil) → HIGH
  Rule 3: Unknown binary → credential tool (beacon → mimikatz) → CRITICAL
  Rule 4: Full chain (Office → shell → download → unknown → credential) → CRITICAL INCIDENT
  ```
- **Window management:** Keep process state for 24 hours per host (covers most attack windows)
- **Alert enrichment:** Include full process tree in alert (not just the triggering event)
- **Handling late events:** Use event time watermarks. If a process_create arrives late, retroactively update the tree and re-evaluate rules

---

### Question 3: Threat Intelligence at Scale
**Scenario:** Your threat intel pipeline ingests from 15 feeds totaling 50 million IOCs (IPs, domains, hashes). Every security event (500K EPS) needs to be checked against all 50M IOCs in real-time.

**Question:** How do you architect IOC matching at this scale without creating a bottleneck?

**Expected Answer Points:**
- **In-memory matching (not database lookup per event):**
  - **IP addresses (20M):** Load into a hash set + CIDR trie for subnet matching. ~300MB in memory
  - **Domains (15M):** Hash set with wildcard support (*.evil.com). ~200MB in memory
  - **File hashes (15M):** Hash set (SHA256 → metadata). ~500MB in memory
  - Total: ~1GB in memory per Flink task manager — easily fits
- **Update strategy:**
  - Flink broadcast stream: IOC updates broadcast to all task managers
  - IOC set refreshed every 5 minutes (delta updates, not full reload)
  - Version IOC sets for consistency
- **Matching logic:**

  ```
  For each event:
    1. Extract IOC-matchable fields (src_ip, dst_ip, domain, file_hash)
    2. Bloom filter pre-check (99.9% events pass through with no match — skip)
    3. If Bloom filter hits: full hash set lookup
    4. If match: enrich event with IOC metadata (feed, confidence, threat type)
  ```
- **IOC lifecycle:**
  - Expire IOCs based on age (>90 days for IPs, >180 days for domains)
  - Confidence scoring: multiple feeds reporting = higher confidence
  - False positive management: curated allowlist for known-good IOCs

---

### Question 4: Vulnerability Prioritization
**Scenario:** Your vulnerability scanner finds 500,000 vulnerabilities across 10,000 hosts. The security team has capacity to remediate 1,000 vulnerabilities per week. Without data engineering support, they're patching randomly.

**Question:** Build a data-driven vulnerability prioritization pipeline. How do you determine which 1,000 vulnerabilities to fix first?

**Expected Answer Points:**
- **Data sources to combine:**
  - Vulnerability scan results (CVE, CVSS, affected host)
  - EPSS scores (probability of exploitation)
  - CISA KEV list (known exploited vulnerabilities)
  - Asset inventory (host criticality, business function, internet-facing?)
  - Threat intel (is there a public exploit? Is it being used in the wild?)
  - Network topology (is the vulnerable host reachable from the internet?)
- **Prioritization model:**

  ```
  priority = w1 × CVSS_normalized +
             w2 × EPSS_score +
             w3 × is_KEV +
             w4 × asset_criticality +
             w5 × exploit_available +
             w6 × internet_facing
  ```
- **Pipeline:**

  ```
  Scan Results → Join with EPSS → Join with KEV → Join with Asset DB
  → Calculate Priority Score → Rank → Top 1000 → Remediation Queue
  ```
- **Weekly output:** Prioritized list with context: "Patch CVE-2024-XXXX on server-01 (EPSS: 0.97, KEV: yes, internet-facing, hosts customer DB)"

---

### Question 5: Identity Compromise Investigation
**Scenario:** Your identity analytics pipeline detects that a service account used by a data pipeline has been used interactively from a workstation for the first time in its 2-year history. The service account has read access to all customer databases.

**Question:** What investigation steps would you take using your data platform? What architectural changes would prevent this?

**Expected Answer Points:**
- **Investigation:**
  1. Check auth logs: when did the interactive login occur, from which workstation, source IP
  2. Check what the service account did after login: database queries, data exports, API calls
  3. Check the workstation: who normally uses it? Is it compromised? EDR events?
  4. Check how the password was obtained: password in code repo? Shared credential? Kerberoasting?
  5. Check for lateral movement: did the account access other systems?
  6. Data exposure assessment: what customer data was potentially accessed?
- **Architecture changes:**
  - **Managed identities / IAM roles:** No passwords for service accounts — use workload identity
  - **Conditional access:** Service accounts can only authenticate from specific hosts/networks
  - **Interactive login blocking:** Policy preventing service accounts from interactive login
  - **Alert:** Any service account interactive login = immediate high-severity alert
  - **Least privilege:** Service account should NOT have access to all databases — scope to what the pipeline needs
  - **Credential rotation:** Automated rotation even if using passwords
  - **Monitoring:** Baseline service account behavior (which APIs, what times) and alert on deviation

## Review questions

**1. Which instance owns time fifteen?**

Only the second. Inclusive upper bounds would double-count the transition.

**2. What if two intervals overlap?**

Flag the join as ambiguous. Prefer a stable process instance identifier from the sensor.

**3. Why keep ingestion time too?**

A late exit record may change an earlier attribution. Track which assignments need recomputation.
