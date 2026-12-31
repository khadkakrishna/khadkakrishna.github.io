# Week 1 — Security Fundamentals & the Threat Landscape

> **Phase 1: Cybersecurity Foundations (Weeks 1–3)**  
> **Focus:** Build a rock-solid understanding of security principles, networking, threats, and frameworks  
> **Daily commitment:** 2–3 hours focused study + hands-on practice

---

## Day 1 (Mon) — The CIA Triad & Core Security Principles

### Core Concepts

#### The CIA Triad
The foundation of all information security rests on three pillars:

1. **Confidentiality** — Ensuring information is accessible only to authorized individuals
   - Controls: encryption, access controls, data classification, DLP (Data Loss Prevention)
   - Example: Encrypting PII in a data warehouse so only authorized analysts can read it
   - Breach example: An exposed S3 bucket leaking customer records violates confidentiality

2. **Integrity** — Ensuring data is accurate, complete, and unaltered by unauthorized parties
   - Controls: hashing, digital signatures, checksums, audit trails, version control
   - Example: Using SHA-256 checksums to verify data pipeline outputs haven't been tampered with
   - Breach example: A supply chain attack modifying source code violates integrity

3. **Availability** — Ensuring systems and data are accessible when needed
   - Controls: redundancy, failover, DDoS protection, backups, disaster recovery
   - Example: Multi-AZ deployment of a security data pipeline to survive zone failures
   - Breach example: A ransomware attack encrypting all files violates availability

#### Additional Security Principles
- **Non-repudiation** — Proof that an action was performed by a specific entity (digital signatures, audit logs)
- **Authentication** — Verifying identity ("Who are you?")
- **Authorization** — Verifying permissions ("What can you do?")

#### Defense in Depth
Multiple layers of security controls so that if one fails, others still protect:
```
Internet → Firewall → IDS/IPS → Network Segmentation → Host Firewall → EDR → Application Security → Data Encryption
```

#### Least Privilege Principle
- Grant minimum access required to perform a job
- Apply to: users, service accounts, applications, containers, API keys
- In data engineering: pipeline service accounts should only access the specific tables/buckets they need

#### Zero Trust Architecture
- "Never trust, always verify" — even inside the corporate network
- Core principles:
  - Verify explicitly (authenticate and authorize every request)
  - Use least privilege access
  - Assume breach (design systems assuming attackers are already inside)

#### Risk Assessment Formula
```
Risk = Threat × Vulnerability × Impact
```
- **Threat:** Who/what could attack (nation-state actor, malware, insider)
- **Vulnerability:** Weakness that could be exploited (unpatched software, misconfigured S3 bucket)
- **Impact:** Consequence if exploited (data breach, service outage, financial loss)

### Key Frameworks
- **NIST Cybersecurity Framework (CSF) 2.0** — Identify, Protect, Detect, Respond, Recover, Govern
- Understanding the difference between **security** (protecting assets) and **compliance** (meeting regulatory requirements)

### Hands-on Practice
- Map the CIA triad to a data pipeline you've built — identify where each principle applies
- For each stage (ingestion, processing, storage, serving), identify:
  - What confidentiality controls exist?
  - What integrity verification is performed?
  - What availability measures are in place?

---

## Day 2 (Tue) — Networking Fundamentals for Security

### The OSI Model — Security at Each Layer

| Layer | Name | Function | Common Attacks |
|-------|------|----------|----------------|
| 7 | Application | HTTP, DNS, SMTP | SQL injection, XSS, phishing |
| 6 | Presentation | SSL/TLS, encryption | SSL stripping, downgrade attacks |
| 5 | Session | Session management | Session hijacking, replay attacks |
| 4 | Transport | TCP, UDP | SYN flood, port scanning |
| 3 | Network | IP, ICMP, routing | IP spoofing, MITM, route hijacking |
| 2 | Data Link | MAC, ARP, switches | ARP spoofing, MAC flooding |
| 1 | Physical | Cables, wireless | Physical access, wiretapping |

### TCP/IP Deep Dive

#### TCP Three-Way Handshake
```
Client → SYN → Server
Client ← SYN-ACK ← Server
Client → ACK → Server
(Connection established)
```

#### TCP Flags (Critical for Security Analysis)
| Flag | Purpose | Security Relevance |
|------|---------|-------------------|
| SYN | Start connection | SYN flood DDoS, port scanning |
| ACK | Acknowledge data | Part of normal traffic |
| FIN | Graceful close | Connection teardown monitoring |
| RST | Abrupt reset | Port scanning response, firewall blocks |
| PSH | Push data immediately | Data exfiltration, C2 communication |
| URG | Urgent data | Rarely used, can indicate scanning |

#### Abnormal TCP flag combinations (indicators of scanning/attacks):
- **SYN without ACK** → SYN scan (nmap -sS)
- **FIN only** → FIN scan (firewall evasion)
- **All flags set (XMAS)** → XMAS scan
- **No flags (NULL)** → NULL scan

### Key Protocols & How They're Abused

| Protocol | Port | Function | Abuse Scenario |
|----------|------|----------|----------------|
| DNS | 53 | Name resolution | DNS tunneling for data exfiltration |
| DHCP | 67/68 | IP assignment | Rogue DHCP server for MITM |
| ARP | N/A | IP-to-MAC mapping | ARP spoofing for traffic interception |
| HTTP/HTTPS | 80/443 | Web traffic | Web attacks, C2 channels |
| SSH | 22 | Secure shell | Brute force, tunneling |
| RDP | 3389 | Remote desktop | Brute force, exposed to internet |
| SMB | 445 | File sharing | EternalBlue, ransomware propagation |
| SMTP | 25 | Email | Spam, phishing delivery |
| SNMP | 161/162 | Network management | Information disclosure, default communities |

### Network Concepts for Security
- **NAT (Network Address Translation)** — Hides internal IPs, complicates attribution
- **VPNs** — Encrypted tunnels, but can also be used by attackers for C2
- **Proxies** — Forward (client-side), Reverse (server-side, load balancing, WAF)

### Hands-on Practice
- Install **Wireshark** and capture a packet trace
- Identify each protocol layer in captured packets
- Find the TCP three-way handshake in the capture
- Filter for DNS queries and examine the structure
- Identify any unencrypted traffic (HTTP, FTP, SMTP)

---

## Day 3 (Wed) — Firewalls, IDS/IPS & Network Security Architecture

### Firewall Types

| Type | How it Works | Pros | Cons |
|------|-------------|------|------|
| **Stateless (Packet Filter)** | Examines individual packets against rules | Fast, simple | Can't track connections |
| **Stateful** | Tracks connection state (SYN, established, etc.) | Better security, understands sessions | More resource-intensive |
| **Next-Gen (NGFW)** | Deep packet inspection, application awareness, threat intel | Best detection | Most expensive, latency |

### Firewall Rule Structure
```
Action | Source IP | Dest IP | Protocol | Source Port | Dest Port | Direction
ALLOW  | 10.0.0.0/8 | any   | TCP      | any         | 443       | outbound
DENY   | any        | any   | any      | any         | any       | any (default deny)
```

**Key principle:** Default deny — block everything, then explicitly allow what's needed.

### IDS vs. IPS

| Feature | IDS (Detection) | IPS (Prevention) |
|---------|-----------------|-------------------|
| Action | Alerts only | Blocks traffic |
| Deployment | Passive (mirror/span port) | Inline |
| Risk | Missed attacks (no blocking) | False positives block legitimate traffic |
| Tools | Snort, Suricata, Zeek | Snort (inline), Suricata (inline) |

### Network Security Architecture

```
                    ┌─────────────┐
                    │  Internet   │
                    └──────┬──────┘
                           │
                    ┌──────▼──────┐
                    │  Firewall   │ ← External firewall
                    └──────┬──────┘
                           │
                    ┌──────▼──────┐
                    │     DMZ     │ ← Web servers, email gateways
                    └──────┬──────┘
                           │
                    ┌──────▼──────┐
                    │  Firewall   │ ← Internal firewall
                    └──────┬──────┘
                           │
              ┌────────────┼────────────┐
              │            │            │
       ┌──────▼──┐  ┌──────▼──┐  ┌─────▼───┐
       │ Server  │  │  User   │  │  Data   │
       │ Network │  │ Network │  │ Network │
       └─────────┘  └─────────┘  └─────────┘
```

### Microsegmentation
- Traditional: segment by network (VLAN)
- Modern: segment by workload/application (zero trust)
- Each workload has its own firewall policies
- Limits lateral movement — compromising one server doesn't give access to others

### VPN Types
| Type | Protocol | Use Case |
|------|----------|----------|
| IPSec | IKE + ESP/AH | Site-to-site, corporate VPN |
| SSL/TLS VPN | TLS | Remote access, browser-based |
| WireGuard | Custom UDP | Modern, fast, simple |

### Web Application Firewall (WAF)
- Sits in front of web applications
- Protects against OWASP Top 10: SQLi, XSS, CSRF
- Can be cloud-based (Cloudflare, AWS WAF) or on-premise
- Generates valuable security logs for data pipelines

### Hands-on Practice
- Read and interpret sample firewall logs
- Analyze Snort/Suricata IDS alert format
- Identify allowed vs. denied connections
- Map firewall rules to security requirements

---

## Day 4 (Thu) — Common Attack Types & Threat Actors

### The Cyber Kill Chain (Lockheed Martin)

```
1. Reconnaissance     → Gathering information about the target
2. Weaponization      → Creating a malicious payload
3. Delivery           → Sending the payload (email, web, USB)
4. Exploitation       → Executing the payload
5. Installation       → Establishing persistence
6. Command & Control  → Remote control of compromised system
7. Actions on Objectives → Data exfiltration, ransomware, destruction
```

### MITRE ATT&CK Tactics (More Granular)
| Tactic | Description | Example Technique |
|--------|-------------|-------------------|
| Initial Access | Getting in | Phishing (T1566), Exploit Public App (T1190) |
| Execution | Running code | PowerShell (T1059.001), Scheduled Task (T1053) |
| Persistence | Staying in | Registry Run Keys (T1547.001), Scheduled Task |
| Privilege Escalation | Getting more access | Exploitation (T1068), Token Manipulation (T1134) |
| Defense Evasion | Avoiding detection | Obfuscation (T1027), Timestomping (T1070.006) |
| Credential Access | Stealing credentials | Kerberoasting (T1558.003), LSASS dump (T1003) |
| Discovery | Mapping the network | Network Scan (T1046), Account Discovery (T1087) |
| Lateral Movement | Moving around | RDP (T1021.001), SMB/PsExec (T1021.002) |
| Collection | Gathering data | Screen Capture (T1113), Keylogging (T1056) |
| Exfiltration | Stealing data | Over C2 (T1041), DNS tunneling (T1048) |
| Impact | Causing damage | Data Encrypted (T1486), Defacement (T1491) |

### Malware Types

| Type | Behavior | Example |
|------|----------|---------|
| **Virus** | Attaches to files, needs user action | Concept virus |
| **Worm** | Self-propagates across networks | WannaCry, Conficker |
| **Trojan** | Disguised as legitimate software | Emotet |
| **Ransomware** | Encrypts files, demands payment | LockBit, REvil, BlackCat |
| **Rootkit** | Hides deep in OS/firmware | Sony rootkit |
| **Fileless malware** | Runs in memory, no files on disk | PowerShell-based attacks |
| **RAT** | Remote Access Trojan, full control | Cobalt Strike beacon |
| **Cryptominer** | Uses resources to mine cryptocurrency | XMRig |

### Social Engineering Attacks
- **Phishing** — Mass emails impersonating trusted entities
- **Spear-phishing** — Targeted phishing at specific individuals
- **Whaling** — Phishing targeting executives (CEO fraud/BEC)
- **Vishing** — Voice phishing (phone calls)
- **Pretexting** — Creating a false scenario to gain trust
- **Baiting** — Offering something enticing (infected USB drives)

### Web Attacks
| Attack | Description | Data Engineering Relevance |
|--------|-------------|---------------------------|
| SQL Injection | Injecting SQL via user input | Directly targets databases |
| XSS | Injecting scripts into web pages | Affects web-based dashboards |
| CSRF | Forcing authenticated user actions | Affects admin panels |
| SSRF | Making server send requests to internal resources | Targets cloud metadata |
| Directory Traversal | Accessing files outside web root | Exposes config files |

### DDoS Attack Types
1. **Volumetric** — Overwhelming bandwidth (DNS amplification, NTP reflection)
2. **Protocol** — Exploiting protocol weaknesses (SYN flood, Ping of Death)
3. **Application Layer** — Targeting application logic (HTTP flood, Slowloris)

### Threat Actor Categories
| Actor | Motivation | Resources | Examples |
|-------|-----------|-----------|---------|
| **Nation-state (APT)** | Espionage, sabotage | Very high, patient | APT29 (Russia), APT41 (China) |
| **Cybercriminals** | Financial gain | Medium-high | LockBit, REvil groups |
| **Hacktivists** | Political/social cause | Low-medium | Anonymous |
| **Insiders** | Revenge, profit, accident | Varies | Disgruntled employees |
| **Script Kiddies** | Thrill, reputation | Low | Using public exploits |

### Real-World Breach Case Studies

#### SolarWinds (2020)
- **Actor:** APT29 (Russian SVR)
- **Method:** Supply chain attack — malicious update to Orion software
- **Impact:** 18,000+ organizations compromised, including US government agencies
- **Kill chain:** Compromised build system → trojanized update → backdoor (SUNBURST) → lateral movement → data exfiltration

#### Colonial Pipeline (2021)
- **Actor:** DarkSide ransomware group
- **Method:** Compromised VPN credentials (no MFA)
- **Impact:** 5,500-mile fuel pipeline shut down for 6 days, $4.4M ransom paid
- **Kill chain:** Stolen credentials → VPN access → ransomware deployment → operational shutdown

#### MOVEit (2023)
- **Actor:** Cl0p ransomware group
- **Method:** SQL injection zero-day in MOVEit Transfer
- **Impact:** 2,500+ organizations, 60M+ individuals affected
- **Kill chain:** Zero-day SQLi → web shell installation → data exfiltration → extortion

### Hands-on Practice
- Study 3 real-world breaches and diagram the kill chain for each
- Map the attack techniques to MITRE ATT&CK framework
- Identify what data sources could have detected each stage

---

## Day 5 (Fri) — Security Frameworks & Compliance

### NIST CSF 2.0 Functions

| Function | Purpose | Data Engineering Role |
|----------|---------|----------------------|
| **Govern** | Cybersecurity risk management strategy | Data governance policies |
| **Identify** | Understand assets, risks, environment | Asset inventory, data classification |
| **Protect** | Safeguards to manage risk | Encryption, access control, secure pipelines |
| **Detect** | Find cybersecurity events | Log ingestion, detection rules, anomaly detection |
| **Respond** | Act on detected events | Automated response, investigation support |
| **Recover** | Restore capabilities | Backup pipelines, disaster recovery |

### MITRE ATT&CK Framework
- **14 Tactics** — High-level adversary goals (Initial Access through Impact)
- **Hundreds of Techniques** — Specific methods (T1566: Phishing)
- **Sub-techniques** — Detailed variants (T1566.001: Spearphishing Attachment)
- **Procedures** — Real-world implementations by specific threat groups
- **Data Sources** — What telemetry can detect each technique

### CIS Controls v8 (Top 18)
| # | Control | Data Engineering Relevance |
|---|---------|---------------------------|
| 1 | Inventory of Enterprise Assets | Asset data pipeline |
| 2 | Inventory of Software Assets | Software inventory pipeline |
| 3 | Data Protection | Encryption, DLP |
| 4 | Secure Configuration | Configuration data collection |
| 5 | Account Management | IAM data analytics |
| 6 | Access Control Management | Access log analytics |
| 7 | Continuous Vulnerability Management | Vulnerability data pipeline |
| 8 | Audit Log Management | **Core data engineering** |
| 9 | Email and Web Browser Protections | Email/proxy log analytics |
| 10 | Malware Defenses | EDR data pipeline |
| 13 | Network Monitoring & Defense | Network telemetry pipeline |
| 16 | Application Software Security | AppSec data pipeline |

### Compliance Standards

| Standard | Scope | Key Requirements for Data Engineering |
|----------|-------|--------------------------------------|
| **SOC 2** | Service organizations | Access controls, monitoring, encryption, audit logs |
| **ISO 27001** | Information security management | Risk assessment, access control, logging |
| **PCI-DSS** | Payment card data | Encryption, network segmentation, log retention (1 yr) |
| **HIPAA** | Healthcare data (PHI) | Encryption, access controls, audit trails (6 yrs) |
| **GDPR** | EU personal data | Right to erasure, data minimization, breach notification |
| **FedRAMP** | US government cloud | Comprehensive security controls, continuous monitoring |
| **SOX** | Financial reporting | Audit trails, data integrity, access controls (7 yrs) |

### How Compliance Shapes Data Engineering
- **Data retention:** Different regulations require different retention periods
- **Encryption:** At rest and in transit, key management
- **Access control:** Row-level security, column masking, audit logs
- **Data residency:** Some data must stay in specific geographic regions
- **Right to erasure vs. security retention:** GDPR tension with security logging
- **Audit trails:** Immutable logs of all data access and modifications

### Hands-on Practice
- Map MITRE ATT&CK techniques to data sources
- For 10 common techniques, identify:
  - Which log sources can detect this technique?
  - What fields are most important for detection?
  - What enrichment is needed?

---

## Weekend — Review & Mini-Project

### Lab Setup
- Set up a home lab with a Linux VM + Wireshark + Suricata
- Capture traffic, generate alerts, and analyze the resulting log data

### Mini-Project
- Write a 1-page summary: "How does a data engineer contribute to each phase of NIST CSF?"
- Cover: Govern, Identify, Protect, Detect, Respond, Recover

---

## Scenario-Based Interview Questions

### Question 1: Data Pipeline Security Architecture
**Scenario:** You're building a data pipeline that ingests sensitive customer PII from multiple sources, processes it, and stores it in a data warehouse. The data includes names, email addresses, Social Security numbers, and financial records.

**Question:** Walk me through how you would apply the CIA triad to secure this pipeline end-to-end. What controls would you implement at each stage (ingestion, processing, storage, serving)?

**Expected Answer Points:**
- **Confidentiality:** Field-level encryption for SSN/financial data using KMS, TLS 1.3 for data in transit, column-level access control in the warehouse, data masking for non-privileged users
- **Integrity:** Checksums at each pipeline stage, digital signatures on source data, schema validation, reconciliation checks between source and destination
- **Availability:** Multi-AZ deployment, auto-scaling consumer groups, dead letter queues for failed messages, monitoring with alerting on lag/failures, disaster recovery plan with defined RPO/RTO
- Discuss trade-offs: more encryption adds latency, more redundancy adds cost

---

### Question 2: Breach Investigation
**Scenario:** Your SOC receives an alert that a data engineer's credentials may have been compromised. The account has access to production databases containing customer data. The initial alert came from an impossible travel detection — the user logged in from New York at 2 PM and from Moscow at 2:15 PM.

**Question:** As a data engineer supporting incident response, what log sources would you query, and how would you determine the scope of potential data exposure?

**Expected Answer Points:**
- Query identity logs (Azure AD/Okta) for all sessions with this account — check for MFA bypass
- Check VPN/proxy logs for the source IPs — correlate with threat intel (are the IPs known-bad?)
- Query database audit logs for all queries executed by this account in the suspicious timeframe
- Check data warehouse access logs for any unusual exports, downloads, or large query results
- Review CloudTrail for any API calls (new access keys, S3 downloads, snapshot creation)
- Check EDR logs for the user's workstation — look for malware, credential dumping tools
- Build a timeline: when did the compromise likely begin, what data was accessed, was data exfiltrated?

---

### Question 3: Network Attack Detection
**Scenario:** Your network monitoring system detects a large volume of DNS queries to unusual domains with high entropy names (e.g., `a7f3x9k2.example.com`, `b8e2m4p1.example.com`). The queries are coming from a single internal host at regular 30-second intervals.

**Question:** What type of attack does this indicate? How would you build a data pipeline to detect this pattern automatically?

**Expected Answer Points:**
- This indicates **DNS tunneling for data exfiltration** with **C2 beaconing** behavior
- The high-entropy domain names suggest DGA (Domain Generation Algorithm) or encoded data in subdomains
- Regular 30-second intervals indicate beaconing (C2 check-in)
- Pipeline design:
  1. Ingest DNS query logs from DNS servers/resolvers
  2. Calculate Shannon entropy for queried domain names
  3. Detect beaconing by analyzing query intervals (standard deviation of inter-query times)
  4. Flag domains with high entropy + regular intervals + low query count across the network
  5. Enrich with threat intel (domain reputation, WHOIS age)
  6. Generate alerts with context for SOC investigation
- Additional: check for unusually large DNS TXT record responses (data being returned via DNS)

---

### Question 4: Firewall Rule Analysis
**Scenario:** You're asked to analyze firewall logs for a large enterprise. You notice that a rule allowing outbound traffic on port 443 to "any" destination is responsible for 85% of all allowed traffic. A new policy requires you to detect data exfiltration happening over HTTPS.

**Question:** How would you approach detecting exfiltration over this legitimate-looking traffic? What data would you need beyond firewall logs?

**Expected Answer Points:**
- Firewall logs alone are insufficient — they show source/destination/port but not content (encrypted)
- Additional data sources needed:
  - **Proxy logs** — URL categorization, SSL inspection for decrypted content
  - **NetFlow/IPFIX** — Volume of data transferred per session, unusual upload vs. download ratios
  - **JA3/JA3S fingerprints** — Identify non-browser TLS clients (C2 tools have unique fingerprints)
  - **DNS logs** — Resolve destination IPs to domains, check domain reputation
  - **EDR data** — What process on the endpoint is making the connection?
- Detection analytics:
  - Baseline normal outbound data volumes per user/host, alert on anomalies
  - Detect connections to newly registered domains (DGA, throwaway infrastructure)
  - Identify beaconing patterns in connection timing
  - Flag unusual destination countries or cloud storage uploads

---

### Question 5: Compliance vs. Security
**Scenario:** Your company processes data for EU customers (GDPR applies) and also runs a SOC that needs to retain security logs for threat hunting and incident investigation. A customer exercises their "right to be forgotten" under GDPR and requests deletion of all their data.

**Question:** How do you handle the conflict between the GDPR deletion requirement and the security need to retain logs for investigation? Design a data architecture that addresses both requirements.

**Expected Answer Points:**
- This is a genuine tension — GDPR right to erasure vs. security log retention
- Architecture approach:
  - Separate **business data** (CRM, transactions — subject to GDPR deletion) from **security logs** (legitimate interest basis under GDPR Article 6(1)(f))
  - For security logs: pseudonymize PII — replace user identifiers with tokens, keep a separate mapping table
  - When deletion request comes: delete from business systems AND delete the mapping table entry for security logs (rendering them effectively anonymous)
  - Implement data retention policies: security logs automatically expire after the defined retention period
  - Document the legal basis for retaining security logs (legitimate interest assessment)
- Technical implementation:
  - Tokenization pipeline: PII → token on ingestion
  - Mapping table with access controls and audit logging
  - Automated deletion workflow triggered by GDPR requests
  - Regular audits to verify deletion completeness

---

### Question 6: Zero Trust for Data Infrastructure
**Scenario:** Your company is migrating from a traditional perimeter-based security model to zero trust. You manage several data pipelines that currently rely on network-level security (VPC, security groups) to protect data flows between services.

**Question:** How would you redesign your data pipeline security under zero trust principles? What changes would you need to make?

**Expected Answer Points:**
- **Verify explicitly:** Every service-to-service call must authenticate (mutual TLS, service mesh with Istio/Linkerd), no relying on "being inside the VPC"
- **Least privilege:** Each pipeline component gets its own service account with only the permissions it needs (not a shared "pipeline" account with broad access)
- **Assume breach:** Encrypt data even inside the VPC, implement monitoring at every layer
- Specific changes:
  - Replace VPC-based trust with mTLS between all services
  - Implement fine-grained IAM policies per pipeline component
  - Add API gateway with authentication for internal APIs
  - Encrypt data at rest even in internal databases
  - Implement network microsegmentation (each service in its own security group)
  - Add comprehensive logging of all service-to-service communications
  - Implement just-in-time access for human operators

---

### Question 7: Risk Assessment
**Scenario:** Your team is evaluating whether to move a security data lake from on-premise to AWS. The data lake stores 50TB of security logs daily from 500 enterprise customers. Some customers are in regulated industries (healthcare, finance).

**Question:** Perform a risk assessment for this migration. What are the top 5 risks, and how would you mitigate each?

**Expected Answer Points:**
1. **Data breach during migration** — Encrypt all data in transit with TLS, use AWS DataSync with encryption, validate checksums post-migration
2. **Multi-tenant data leakage in cloud** — Implement tenant isolation at storage (separate S3 prefixes/buckets), compute (IAM policies), and query layers (row-level security). Test isolation with penetration testing
3. **Compliance violations** — Map each customer's regulatory requirements (HIPAA, PCI-DSS) to AWS controls, ensure data residency (regional buckets), obtain SOC 2/ISO certifications
4. **Availability/reliability risk** — Multi-AZ and multi-region architecture, disaster recovery testing, SLA-backed services, circuit breakers for pipeline components
5. **Vendor lock-in** — Use open formats (Parquet, OCSF) and open-source tools where possible, abstract cloud-specific APIs behind an abstraction layer, maintain ability to run workloads on alternative providers

---

### Question 8: Threat Landscape Awareness
**Scenario:** You're presenting to your company's CISO about the security posture of your data infrastructure. The CISO asks: "Given the current threat landscape, what are the top 3 threats most likely to target our data engineering systems, and how are we prepared?"

**Question:** How do you answer this? Be specific about threats and defenses.

**Expected Answer Points:**
1. **Supply chain attacks** (SolarWinds-style) — Attackers compromising open-source packages used in pipelines (e.g., Python packages, npm modules)
   - Defense: SBOM tracking, dependency scanning in CI/CD, pinned package versions, private package mirrors
2. **Credential compromise** — Stolen/leaked credentials for cloud accounts, databases, API keys
   - Defense: MFA enforcement, secrets management (Vault), credential rotation, monitoring for leaked credentials, impossible travel detection
3. **Ransomware targeting data infrastructure** — Attackers encrypting databases and data lakes
   - Defense: Immutable backups (S3 Object Lock), multi-region replication, tested disaster recovery, network segmentation limiting lateral movement, EDR on all pipeline servers
- Frame responses with risk metrics: likelihood, potential impact, current control maturity
