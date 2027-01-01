# Week 1 — Security Fundamentals & the Threat Landscape

> **Theme:** Build a solid mental model of security principles, networking, attacks, and frameworks, always tied back to the telemetry a data engineer collects.

**Phase 1: Cybersecurity Foundations (Weeks 1–3)** · Daily commitment: 2–3 hours of focused study plus hands-on practice · Next: [Week 2 — Logging & Telemetry](week-02-security-logging-telemetry-data-sources.md) · Overview: [12-week plan](12-week-study-plan.md)

## Week at a Glance

| Day | Topic | Hands-on deliverable |
|-----|-------|----------------------|
| 1 (Mon) | CIA triad, zero trust, risk | Map controls onto one of your own pipelines; build a checksum manifest |
| 2 (Tue) | Networking for security | Capture and filter traffic with Wireshark/tcpdump; spot a SYN scan |
| 3 (Wed) | Firewalls, IDS/IPS, segmentation | Write a default-deny ruleset and a Suricata rule; parse `eve.json` |
| 4 (Thu) | Attacks and threat actors | Map three real breaches to ATT&CK; compute DNS entropy and beacon scores |
| 5 (Fri) | Frameworks and compliance | Build an ATT&CK technique-to-data-source matrix |

---

## Day 1 (Mon) — CIA Triad & Core Principles

### Key Concepts

Security is about keeping **properties** true for **assets** in the presence of an **adversary**. The CIA triad names the three properties; every control you will ever build protects at least one of them, and most security trade-offs are really trade-offs between them (for example, encrypting everything helps confidentiality but adds a key-availability dependency).

### The CIA Triad

| Property | Definition | Typical controls | Data engineering example | Violation example |
|----------|-----------|------------------|--------------------------|-------------------|
| **Confidentiality** | Only authorized parties can read the data | Encryption, access control, classification, DLP, masking | Column masking on SSNs; only a privileged role can unmask | Public S3 bucket leaking customer records |
| **Integrity** | Data is accurate and has not been altered without authorization | Hashing, signatures, checksums, immutable audit trails, schema validation | SHA-256 manifest per batch, verified before load | Supply-chain attack modifying a build artifact |
| **Availability** | Systems and data are usable when needed | Redundancy, failover, backups, rate limiting, DDoS protection | Multi-AZ Kafka, replayable raw zone, tested restores | Ransomware encrypting the data lake |

Two nuances interviewers like:

- **Ransomware hits more than availability.** Modern groups usually exfiltrate data before encrypting it ("double extortion"), so a ransomware incident is often a confidentiality breach too. Backups restore availability but do nothing about the leaked data.
- **Integrity includes the logs themselves.** An attacker who can edit or delete logs can erase their tracks. That is why audit logs are shipped off-host quickly and stored in append-only or write-once storage (for example S3 Object Lock).

### Supporting Principles

- **Authentication** answers "who are you?" (passwords, keys, certificates, MFA). **Authorization** answers "what may you do?" (IAM policies, RBAC/ABAC, row-level security). Many real breaches are authorization failures on correctly authenticated identities, such as an over-privileged service account.
- **Non-repudiation** means an actor cannot credibly deny an action. It requires both strong identity (signatures, per-user credentials rather than shared accounts) and tamper-evident records. Shared service accounts quietly destroy non-repudiation.
- **Accountability** ties actions to identities through logging. Without it you cannot investigate, which is why "who ran this query?" must be answerable for every production data store.

### Defense in Depth

No single control is reliable, so you layer independent controls so that one failure does not mean compromise. The key word is **independent**: three controls that all trust the same credential are really one control.

```mermaid
flowchart LR
    I["Internet"] --> FW["Perimeter firewall / WAF"]
    FW --> IDS["IDS/IPS"]
    IDS --> SEG["Network segmentation"]
    SEG --> HOST["Host firewall + EDR"]
    HOST --> APP["App authn/authz"]
    APP --> DATA["Data encryption + masking"]
```

Each layer also emits telemetry. Defense in depth for a data engineer means **detection in depth**: even if prevention fails at one layer, the logs from the next layer should reveal the attacker.

### Least Privilege

Grant the minimum access needed, for the minimum time. Apply it to humans, service accounts, CI/CD jobs, containers, and API keys.

Why it matters mechanically: attackers rarely land where the valuable data is. They land on a laptop or a web server and then use whatever credentials they find. The privileges of the first compromised identity bound the blast radius.

Common pitfalls in data platforms:

- One shared "etl" service account with read/write on every bucket and schema.
- Long-lived access keys in notebooks or environment variables instead of short-lived role credentials.
- Analysts granted `SELECT *` on raw tables containing PII when they only need aggregated views.

A least-privilege IAM policy for a pipeline that only reads one prefix and writes another:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "ReadRawFirewallLogs",
      "Effect": "Allow",
      "Action": ["s3:GetObject"],
      "Resource": "arn:aws:s3:::sec-raw-logs/firewall/*"
    },
    {
      "Sid": "ListOnlyThatPrefix",
      "Effect": "Allow",
      "Action": ["s3:ListBucket"],
      "Resource": "arn:aws:s3:::sec-raw-logs",
      "Condition": {"StringLike": {"s3:prefix": ["firewall/*"]}}
    },
    {
      "Sid": "WriteNormalizedOutput",
      "Effect": "Allow",
      "Action": ["s3:PutObject"],
      "Resource": "arn:aws:s3:::sec-normalized/firewall/*"
    }
  ]
}
```

Note what is absent: no `s3:DeleteObject`, no wildcard bucket, no access to other sources' prefixes.

### Zero Trust Architecture

Zero trust (described in NIST SP 800-207) drops the idea that being "inside the network" earns trust. Every request is authenticated, authorized, and evaluated against policy based on identity, device posture, and context.

Core principles:

1. **Verify explicitly** — authenticate and authorize every request, including service-to-service calls (for example with mTLS and workload identity).
2. **Least privilege** — just-in-time and just-enough access.
3. **Assume breach** — design so that a compromised component cannot reach everything, and log enough to reconstruct what it did.

Why perimeter models fail: VPN credentials get phished, cloud workloads have no perimeter, and once an attacker is inside a flat network they can move laterally freely. Zero trust replaces "network location" with "identity plus context" as the basis for trust.

Pitfall: zero trust is an architecture, not a product. Buying a "ZTNA" gateway while leaving a shared admin password on the database is not zero trust.

### Thinking About Risk

The often-quoted formula `Risk = Threat × Vulnerability × Impact` is a mnemonic, not arithmetic. The more useful framing is:

```text
Risk ≈ Likelihood (threat capability and intent × exploitable vulnerability) × Impact
```

- **Threat** — who or what could act: a ransomware group, an insider, a misconfigured automation.
- **Vulnerability** — a weakness: an unpatched VPN appliance, a public bucket, a missing MFA requirement.
- **Impact** — the consequence: data breach, outage, regulatory fines, loss of customer trust.

Risk is reduced by lowering likelihood (patching, MFA), lowering impact (encryption, segmentation, backups), transferring it (insurance, contracts), or explicitly accepting it. A vulnerability with no plausible threat path is lower priority than a modest one on an internet-facing system.

### Security vs. Compliance

**Security** is reducing real risk to assets. **Compliance** is demonstrating that you meet a defined standard to an auditor. They overlap but are not the same: you can be compliant and breached (controls on paper, not in practice) or secure in ways no audit checks. For data engineers, compliance mostly shows up as concrete requirements: retention periods, encryption, access reviews, and audit logs (Day 5).

### Hands-on Practice

1. Pick a pipeline you have built. For each stage (ingestion, processing, storage, serving), write down one confidentiality, one integrity, and one availability control, and mark any that are missing.
2. Build an integrity manifest: hash every output file and verify before loading downstream.

```python
import hashlib, json, pathlib, tempfile

def sha256_file(path: pathlib.Path, chunk: int = 1 << 20) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while block := f.read(chunk):
            h.update(block)
    return h.hexdigest()

d = pathlib.Path(tempfile.mkdtemp())
part = d / "part-0000.parquet"
part.write_bytes(b"pretend this is parquet")
manifest = {part.name: sha256_file(part)}
(d / "_MANIFEST.json").write_text(json.dumps(manifest))

# Downstream consumer verifies before loading
part.write_bytes(b"pretend this is parquet!")   # simulated tampering / corruption
expected = json.loads((d / "_MANIFEST.json").read_text())
for name, digest in expected.items():
    ok = sha256_file(d / name) == digest
    print(name, "OK" if ok else "INTEGRITY FAILURE")
```

```text
part-0000.parquet INTEGRITY FAILURE
```

A plain hash detects accidental corruption. To detect a malicious change you also need to protect the manifest itself, for example by signing it (HMAC with a key the attacker does not have, or an asymmetric signature) or storing it in write-once storage.

---

## Day 2 (Tue) — Networking for Security

### Key Concepts

Almost every attack crosses a network, and most security telemetry (firewall, DNS, proxy, flow, IDS) is network metadata. You need enough networking to read those logs fluently: which side initiated, what the ports mean, what a normal handshake looks like, and what abnormal looks like.

### The OSI Model and Where Attacks Live

| Layer | Name | Examples | Common attacks |
|-------|------|----------|----------------|
| 7 | Application | HTTP, DNS, SMTP, SSH | SQL injection, XSS, phishing, DNS tunneling |
| 6 | Presentation | Encoding, serialization (TLS is often placed here) | TLS downgrade, SSL stripping |
| 5 | Session | Session state, RPC | Session hijacking, replay |
| 4 | Transport | TCP, UDP | SYN flood, port scanning |
| 3 | Network | IP, ICMP, routing | IP spoofing, BGP route hijacking |
| 2 | Data link | Ethernet, ARP, switches | ARP spoofing, MAC flooding |
| 1 | Physical | Cables, radio | Wiretapping, rogue devices |

The OSI model is a teaching aid; real protocols do not map cleanly (TLS sits between TCP and the application and is placed at layers 5, 6, or 7 depending on the source). In practice people use the four-layer TCP/IP model and say "L3/L4" for IP/port-level and "L7" for application-level.

### The TCP Three-Way Handshake

```mermaid
sequenceDiagram
    participant C as Client
    participant S as Server
    C->>S: SYN (seq=x)
    S->>C: SYN-ACK (seq=y, ack=x+1)
    C->>S: ACK (ack=y+1)
    Note over C,S: Connection established
    C->>S: Data (PSH, ACK)
    C->>S: FIN
    S->>C: FIN-ACK
```

Why it matters for security:

- A **SYN flood** sends many SYNs without completing the handshake, exhausting the server's half-open connection table. SYN cookies mitigate this by not allocating state until the final ACK.
- A **SYN ("half-open") scan** (`nmap -sS`) sends SYN, and on SYN-ACK responds with RST instead of ACK. The tell-tale in logs is one source producing SYNs to many ports and few completed connections.
- If the port is closed, the server replies RST. If a firewall silently drops, the scanner sees no reply ("filtered").

### TCP Flags

| Flag | Purpose | Security relevance |
|------|---------|--------------------|
| SYN | Open a connection | High SYN rate without completion indicates floods or scans |
| ACK | Acknowledge data | Present on almost every packet after the handshake |
| FIN | Graceful close | Bare FIN packets to closed ports are a scan technique |
| RST | Abort a connection | Many RSTs from one target suggest it is being scanned; firewalls may also send RSTs |
| PSH | Deliver data to the application immediately | Normal on interactive and request/response traffic; not suspicious by itself |
| URG | Urgent pointer | Rare in modern traffic; unusual use can indicate crafted packets |

**A single SYN without ACK is normal** (it is how every connection starts). What indicates scanning is the *pattern*: many SYNs from one source to many ports or hosts, mostly answered by RST or nothing. Invalid flag combinations are more directly suspicious:

| Pattern | Scan type | Why it works |
|---------|-----------|--------------|
| FIN only | FIN scan (`nmap -sF`) | Per RFC 793, closed ports reply RST, open ports ignore it; some stateless filters pass FINs |
| FIN+PSH+URG | XMAS scan (`nmap -sX`) | Same logic; the "lit up" flags gave it the name |
| No flags | NULL scan (`nmap -sN`) | Same logic; invalid per protocol |
| SYN+FIN | Crafted/evasion | Never valid in normal traffic |

Note: XMAS sets FIN, PSH, and URG, not literally all six flags.

### Key Protocols and How They Are Abused

| Protocol | Port | Function | Abuse scenario |
|----------|------|----------|----------------|
| DNS | 53 (UDP/TCP) | Name resolution | Tunneling for exfiltration and C2; DGA domains |
| DHCP | 67/68 UDP | IP assignment | Rogue DHCP server to redirect traffic |
| ARP | N/A (L2) | IP-to-MAC mapping | ARP spoofing for interception |
| HTTP/HTTPS | 80/443 | Web | Web attacks; C2 that blends in with normal browsing |
| SSH | 22 | Remote shell | Brute force, credential stuffing, tunneling |
| RDP | 3389 | Remote desktop | Brute force; a common ransomware entry point when exposed |
| SMB | 445 | File sharing | EternalBlue (MS17-010), lateral movement, ransomware spread |
| SMTP | 25 | Mail transfer | Phishing delivery, spoofing |
| SNMP | 161/162 UDP | Device management | Default community strings leaking configuration |
| LDAP/Kerberos | 389/88 | Directory and auth | Reconnaissance, Kerberoasting |

Why DNS is everywhere in security: nearly every connection starts with a DNS lookup, DNS is rarely blocked outbound, and its metadata stays visible even when the payload is encrypted. That makes it both a favourite covert channel for attackers and one of the highest-value, lowest-cost log sources for defenders.

### Network Concepts That Affect Attribution

- **NAT** maps many internal addresses to one public address. A firewall or cloud log showing the NAT address does not tell you which internal host was involved; you need NAT translation logs or internal telemetry to attribute.
- **Proxies** — a forward proxy sits in front of clients (and logs every URL they request); a reverse proxy sits in front of servers (load balancing, TLS termination, WAF). Behind a reverse proxy, the client IP shows up in a header such as `X-Forwarded-For`, which is easily spoofed if not set by a trusted hop.
- **VPNs and Tor** — attackers use commercial VPNs, residential proxies, and Tor to hide their origin, which is why IP reputation alone is weak evidence.

### Hands-on Practice

Capture traffic and find the handshake, DNS, and any cleartext protocols.

```bash
# Capture 200 packets on eth0 into a file (needs root or capture permissions)
sudo tcpdump -i eth0 -nn -c 200 -w /tmp/lab.pcap

# Show only SYN packets that are not SYN-ACK (connection attempts)
tcpdump -nn -r /tmp/lab.pcap 'tcp[tcpflags] & tcp-syn != 0 and tcp[tcpflags] & tcp-ack == 0'

# Summarize DNS queries with tshark: source IP and the name queried
tshark -r /tmp/lab.pcap -Y 'dns.flags.response == 0' -T fields -e ip.src -e dns.qry.name
```

Useful Wireshark display filters:

```text
tcp.flags.syn == 1 && tcp.flags.ack == 0     # connection attempts
tcp.flags.reset == 1                         # resets (closed ports, aborted sessions)
dns && dns.qry.name contains "example"       # DNS for a domain
http.request                                 # cleartext HTTP requests
tls.handshake.type == 1                      # TLS Client Hello (look at the SNI)
```

Then scan your own lab VM (never a system you do not own) and watch what it looks like on the wire:

```bash
nmap -sS -p 1-1024 192.168.56.10    # SYN scan; compare to what tcpdump shows
```

---

## Day 3 (Wed) — Firewalls, IDS/IPS & Segmentation

### Key Concepts

Firewalls decide whether traffic is allowed; IDS/IPS decide whether allowed traffic looks malicious. Both are major log sources. Understanding how they decide tells you what their logs can and cannot prove.

### Firewall Types

| Type | How it works | Strengths | Weaknesses |
|------|-------------|-----------|------------|
| **Stateless (packet filter)** | Evaluates each packet against rules on IP, port, protocol | Fast, simple | No connection context; must allow return traffic by port, which is easy to abuse |
| **Stateful** | Tracks connection state; return traffic of an allowed connection is permitted automatically | Much tighter rules, understands sessions | State table can be exhausted (floods) |
| **Next-gen (NGFW)** | Adds application identification, user identity, TLS inspection, threat intel, IPS | Policy by app and user, not just port | Cost, latency, TLS inspection has privacy and breakage implications |

Cloud security groups (for example AWS security groups) are stateful; AWS network ACLs are stateless. That difference is a common interview question.

### Rule Structure and Default Deny

```text
Action | Source       | Dest      | Proto | Dst port | Direction | Note
ALLOW  | 10.0.0.0/8   | any       | TCP   | 443      | outbound  | Web egress
ALLOW  | 10.0.5.0/24  | 10.0.9.10 | TCP   | 5432     | internal  | App tier to DB only
DENY   | any          | any       | any   | any      | any       | Default deny (log it)
```

Rules are evaluated top-down and the first match wins in most products. Pitfalls: a broad ALLOW above a specific DENY silently overrides it, and a default deny that is not logged throws away your best scan and misconfiguration signal.

A default-deny host firewall with nftables:

```bash
sudo nft -f - <<'EOF'
table inet filter {
  chain input {
    type filter hook input priority 0; policy drop;
    ct state established,related accept      # return traffic for allowed connections
    iif "lo" accept
    ip saddr 10.0.0.0/8 tcp dport 22 accept  # SSH only from internal range
    log prefix "nft-drop: " counter drop     # log what we drop
  }
}
EOF
```

### IDS vs. IPS

| Feature | IDS (detection) | IPS (prevention) |
|---------|-----------------|------------------|
| Action | Alerts only | Can drop or reset traffic |
| Deployment | Passive, on a mirror/SPAN port or TAP | Inline in the traffic path |
| Failure mode | Misses attacks it only alerts on | False positives block legitimate traffic; outages if it fails closed |
| Tools | Suricata, Snort, Zeek (network security monitor) | Suricata or Snort in inline mode |

Detection approaches:

- **Signature-based** — match known patterns (bytes, protocol fields). Precise for known threats, blind to novel ones, and evaded by small changes.
- **Anomaly-based** — alert on deviation from a baseline. Can find novel behaviour but produces more false positives.
- **Protocol analysis** — Zeek, for example, produces structured logs of every connection and protocol transaction rather than only alerts. Those logs are often more valuable to a data platform than the alerts.

TLS limits all network IDS: without decryption they see only metadata (SNI, certificates, JA3/JA4 fingerprints, sizes, timing).

A Suricata rule that flags repeated RDP connection attempts from one source:

```text
alert tcp any any -> $HOME_NET 3389 (msg:"LOCAL Possible RDP brute force"; flags:S,12; detection_filter:track by_src, count 20, seconds 60; classtype:attempted-recon; sid:1000001; rev:1;)
```

`flags:S,12` matches SYN-only packets while ignoring the two ECN bits, and `detection_filter` alerts only after 20 matches from the same source within 60 seconds. Local rules conventionally use SIDs of 1000000 and above.

Suricata writes alerts and protocol events to `eve.json` (one JSON object per line):

```json
{"timestamp":"2024-01-15T10:30:00.123456+0000","flow_id":1234567890,"event_type":"alert","src_ip":"198.51.100.7","src_port":51515,"dest_ip":"10.0.0.5","dest_port":3389,"proto":"TCP","alert":{"action":"allowed","gid":1,"signature_id":1000001,"rev":1,"signature":"LOCAL Possible RDP brute force","category":"Attempted Information Leak","severity":2}}
```

```bash
# Alerts only, compact view
jq -c 'select(.event_type=="alert") | {ts: .timestamp, src: .src_ip, dst: .dest_ip, sig: .alert.signature}' eve.json

# Top alert signatures
jq -r 'select(.event_type=="alert") | .alert.signature' eve.json | sort | uniq -c | sort -rn | head
```

### Network Security Architecture

```mermaid
flowchart TB
    NET["Internet"] --> EFW["External firewall"]
    EFW --> DMZ["DMZ: web servers, mail gateway, reverse proxy"]
    DMZ --> IFW["Internal firewall"]
    IFW --> SRV["Server network"]
    IFW --> USR["User network"]
    IFW --> DAT["Data network: databases, data lake"]
```

The DMZ holds internet-facing systems so that compromising one does not give direct access to internal networks. The internal firewall should allow only specific flows out of the DMZ (for example, the web tier to one API port), never "DMZ to anything".

### Microsegmentation

Traditional segmentation uses VLANs and subnets, which still allows free movement inside each segment. Microsegmentation applies policy per workload (via host firewalls, security groups, or a service mesh), so a compromised web server can reach only the services it genuinely needs.

Why it matters: lateral movement is how attackers get from the first foothold to the valuable data. Segmentation turns a single compromise into a contained incident, and every denied east-west connection becomes a high-signal log event because legitimate traffic should never hit it.

### VPN Types

| Type | Protocol | Use case |
|------|----------|----------|
| IPsec | IKE for key exchange, ESP for encryption | Site-to-site links, traditional remote access |
| SSL/TLS VPN | TLS | Remote access, often via a client or browser |
| WireGuard | UDP, built on the Noise protocol framework | Modern, small codebase, fast |

VPN concentrators are internet-facing and hold the keys to the internal network, which makes them a top target. Several major incidents started with stolen VPN credentials or VPN appliance vulnerabilities, so VPN authentication logs are a priority source.

### Web Application Firewall (WAF)

A WAF inspects HTTP requests in front of an application and blocks patterns such as SQL injection and XSS (the OWASP Top 10 classes). It runs as a cloud service (for example AWS WAF, Cloudflare) or as a module on a reverse proxy. WAF logs record the full request line, client IP, matched rule, and action, which makes them excellent for detecting automated scanning and exploitation attempts. Pitfall: a WAF is a compensating control; it does not fix the vulnerable code, and attackers routinely find encodings that bypass generic rules.

### Hands-on Practice

Parse a firewall log and flag a port scan (many distinct denied ports from one source to one target).

```python
import csv, io
from collections import defaultdict

LOG = """ts,action,src_ip,dst_ip,proto,dst_port
2024-01-15T10:00:01Z,ALLOW,10.0.1.20,52.94.76.120,TCP,443
2024-01-15T10:00:02Z,DENY,198.51.100.7,10.0.0.5,TCP,22
2024-01-15T10:00:02Z,DENY,198.51.100.7,10.0.0.5,TCP,23
2024-01-15T10:00:03Z,DENY,198.51.100.7,10.0.0.5,TCP,445
2024-01-15T10:00:03Z,DENY,198.51.100.7,10.0.0.5,TCP,3389
2024-01-15T10:00:04Z,DENY,198.51.100.7,10.0.0.5,TCP,5900
2024-01-15T10:00:05Z,ALLOW,10.0.1.21,140.82.112.3,TCP,443
2024-01-15T10:00:06Z,DENY,203.0.113.9,10.0.0.5,TCP,3389
"""

ports_by_src = defaultdict(set)
for row in csv.DictReader(io.StringIO(LOG)):
    if row["action"] == "DENY":
        ports_by_src[(row["src_ip"], row["dst_ip"])].add(int(row["dst_port"]))

SCAN_THRESHOLD = 5  # distinct denied ports per src->dst pair in the window
for (src, dst), ports in ports_by_src.items():
    verdict = "PORT SCAN" if len(ports) >= SCAN_THRESHOLD else "ok"
    print(f"{src} -> {dst}: {len(ports)} denied ports {sorted(ports)} {verdict}")
```

```text
198.51.100.7 -> 10.0.0.5: 5 denied ports [22, 23, 445, 3389, 5900] PORT SCAN
203.0.113.9 -> 10.0.0.5: 1 denied ports [3389] ok
```

The same logic in SQL, over a time window:

```sql
SELECT src_ip, dst_ip,
       COUNT(DISTINCT dst_port) AS distinct_ports,
       MIN(ts) AS first_seen, MAX(ts) AS last_seen
FROM firewall_logs
WHERE action = 'DENY'
  AND ts >= NOW() - INTERVAL '15 minutes'
GROUP BY src_ip, dst_ip
HAVING COUNT(DISTINCT dst_port) >= 20
ORDER BY distinct_ports DESC;
```

Extensions to try: detect a **horizontal** scan (one port, many destination hosts) by grouping on `src_ip, dst_port` and counting distinct `dst_ip`.

---

## Day 4 (Thu) — Attacks & Threat Actors

### Key Concepts

Attacks follow a recognisable progression: get in, establish a foothold, escalate, move toward the target, and act. Each step leaves different traces in different log sources. Models like the Kill Chain and ATT&CK exist so that defenders can reason about which step a piece of evidence belongs to and which detections cover which steps.

### The Cyber Kill Chain (Lockheed Martin)

```mermaid
flowchart LR
    R["1. Reconnaissance"] --> W["2. Weaponization"] --> D["3. Delivery"] --> E["4. Exploitation"]
    E --> IN["5. Installation"] --> C2["6. Command and Control"] --> A["7. Actions on Objectives"]
```

| Stage | What happens | Where defenders see it |
|-------|-------------|------------------------|
| Reconnaissance | Target research, scanning | Web/WAF logs, firewall denies, often invisible (OSINT) |
| Weaponization | Building the payload | Not visible to the victim |
| Delivery | Email, malicious link, exposed service | Email gateway, proxy, WAF logs |
| Exploitation | Code runs on the target | EDR process events, application errors |
| Installation | Persistence (services, run keys, scheduled tasks) | EDR, Windows events 7045/4698, Sysmon registry events |
| Command and Control | Remote control channel | DNS, proxy, flow logs, TLS fingerprints |
| Actions on Objectives | Exfiltration, encryption, destruction | Data-access logs, flow volume, file activity |

The insight: **the earlier you break the chain, the cheaper the incident**, but the later stages (C2, actions) are often easier to detect because they are noisy. Good programmes detect at multiple stages.

### MITRE ATT&CK Enterprise Tactics

ATT&CK is more granular and non-linear: attackers loop through tactics repeatedly. The Enterprise matrix has 14 tactics:

| Tactic | Goal | Example techniques |
|--------|------|--------------------|
| Reconnaissance | Gather target information | Active Scanning (T1595) |
| Resource Development | Build infrastructure and capabilities | Acquire Infrastructure (T1583) |
| Initial Access | Get in | Phishing (T1566), Exploit Public-Facing Application (T1190), Valid Accounts (T1078) |
| Execution | Run code | PowerShell (T1059.001), Scheduled Task (T1053.005) |
| Persistence | Survive reboots and credential changes | Registry Run Keys (T1547.001), Create Account (T1136) |
| Privilege Escalation | Gain higher permissions | Exploitation for Privilege Escalation (T1068), Access Token Manipulation (T1134) |
| Defense Evasion | Avoid detection | Obfuscated Files or Information (T1027), Timestomp (T1070.006), Clear Windows Event Logs (T1070.001) |
| Credential Access | Steal credentials | LSASS Memory (T1003.001), Kerberoasting (T1558.003), Brute Force (T1110) |
| Discovery | Learn the environment | Network Service Discovery (T1046), Account Discovery (T1087) |
| Lateral Movement | Move between systems | Remote Desktop Protocol (T1021.001), SMB/Windows Admin Shares (T1021.002) |
| Collection | Gather target data | Screen Capture (T1113), Input Capture (T1056), Archive Collected Data (T1560) |
| Command and Control | Communicate with compromised systems | Application Layer Protocol: DNS (T1071.004), Ingress Tool Transfer (T1105) |
| Exfiltration | Steal data | Exfiltration Over C2 Channel (T1041), Exfiltration Over Alternative Protocol (T1048) |
| Impact | Disrupt or destroy | Data Encrypted for Impact (T1486), Inhibit System Recovery (T1490), Defacement (T1491) |

Hierarchy: **tactic** (why) → **technique** (how, e.g. T1566) → **sub-technique** (specific variant, e.g. T1566.001 Spearphishing Attachment) → **procedure** (how a specific group actually did it). ATT&CK also lists the **data sources and components** that can detect each technique, which is the bridge to your pipelines.

### Malware Types

| Type | Behaviour | Example | Typical evidence |
|------|-----------|---------|------------------|
| **Virus** | Infects files, spreads when they run | Classic macro viruses | File modification, AV detections |
| **Worm** | Self-propagates over the network | WannaCry, Conficker | Bursts of SMB connections to many hosts |
| **Trojan / loader** | Disguised as legitimate software, drops other payloads | Emotet | Office spawning scripts, new executables |
| **Ransomware** | Encrypts (and often steals) data, demands payment | LockBit, BlackCat/ALPHV | Mass file renames, shadow copy deletion |
| **Rootkit** | Hides in the kernel or firmware | Various kernel-mode rootkits | Driver loads, integrity check failures |
| **Fileless** | Lives in memory or abuses built-in tools | PowerShell-based loaders | Script block logs, unusual parent-child processes |
| **RAT / C2 implant** | Remote control of the host | Cobalt Strike Beacon (a commercial tool widely abused) | Periodic beaconing, named pipes, injected threads |
| **Cryptominer** | Steals compute to mine | XMRig | High CPU, connections to mining pools |

**Living off the land** (using built-in tools like PowerShell, `certutil`, `wmic`, `rundll32`) is now the norm because it produces no new malicious binary to detect. That is why behavioural telemetry (process trees and command lines) matters more than file hashes.

### Social Engineering

- **Phishing** — bulk impersonation emails; still among the most common initial access vectors.
- **Spear-phishing** — tailored to a specific person, often using public information.
- **Whaling / BEC** — targeting executives or finance to authorize payments; often no malware at all, just a convincing email from a compromised or look-alike mailbox.
- **Vishing / help-desk fraud** — phone calls to staff or the IT help desk to reset passwords or enroll a new MFA device.
- **MFA fatigue** — repeatedly pushing MFA prompts until the victim approves one.
- **Pretexting and baiting** — false scenarios and enticing lures (such as infected USB drives).

The data-engineering angle: identity logs (MFA push denials followed by an approval, a new MFA device registration, sign-in from a new country) often catch social engineering that email filters miss.

### Web Attacks

| Attack | Mechanism | Relevance to data systems |
|--------|-----------|---------------------------|
| SQL injection | User input concatenated into SQL changes the query's meaning | Direct path to databases; the MOVEit breach began this way |
| XSS | Attacker script runs in a victim's browser in the site's origin | Internal dashboards rendering log content can be targeted by attacker-controlled log fields |
| CSRF | A victim's browser is tricked into sending an authenticated request | Admin panels without CSRF tokens |
| SSRF | The server is tricked into making requests on the attacker's behalf | Can reach cloud metadata endpoints and steal instance credentials |
| Path traversal | `../` sequences escape the intended directory | Exposes configuration files and secrets |

The root cause of SQL injection is mixing code and data. The fix is parameterized queries, not escaping:

```python
import sqlite3

conn = sqlite3.connect(":memory:")
conn.execute("CREATE TABLE users (name TEXT, role TEXT)")
conn.executemany("INSERT INTO users VALUES (?, ?)", [("alice", "admin"), ("bob", "analyst")])

user_input = "nobody' OR '1'='1"

# Vulnerable: input becomes part of the SQL text
rows = conn.execute(f"SELECT name, role FROM users WHERE name = '{user_input}'").fetchall()
print("concatenated:", rows)

# Safe: input is bound as a value, never parsed as SQL
rows = conn.execute("SELECT name, role FROM users WHERE name = ?", (user_input,)).fetchall()
print("parameterized:", rows)
```

```text
concatenated: [('alice', 'admin'), ('bob', 'analyst')]
parameterized: []
```

Security-specific twist: log data is attacker-controlled input. A User-Agent string or a DNS query name can contain SQL, script tags, or template syntax, and pipelines that build queries or HTML from log fields can be exploited through the logs themselves (Log4Shell, CVE-2021-44228, was exactly this class of bug: a logged string triggered a JNDI lookup).

### DDoS Categories

1. **Volumetric** — saturate bandwidth, often via reflection and amplification (small spoofed requests to open DNS, NTP, or memcached servers produce large responses aimed at the victim).
2. **Protocol** — exhaust state in servers or middleboxes (SYN floods).
3. **Application layer** — expensive requests that look legitimate (HTTP floods, Slowloris holding connections open).

Volumetric attacks are usually absorbed upstream by a CDN or scrubbing service; application-layer attacks need rate limiting and bot detection at the edge.

### Threat Actor Categories

| Actor | Motivation | Capability | Examples | Typical behaviour |
|-------|-----------|-----------|----------|-------------------|
| **Nation-state (APT)** | Espionage, sabotage | High, patient, custom tooling | APT29, APT41 | Long dwell time, stealth, supply chain |
| **Cybercriminals** | Money | Medium to high; ransomware-as-a-service ecosystems | LockBit affiliates, Cl0p | Fast, noisy at the end (encryption, extortion) |
| **Initial access brokers** | Selling footholds | Medium | Various | Compromise and resell VPN/RDP access |
| **Hacktivists** | Ideology | Low to medium | Various | DDoS, defacement, leaks |
| **Insiders** | Grievance, money, negligence | Legitimate access | Employees, contractors | Hard to detect: actions look authorized |
| **Opportunists** | Curiosity, reputation | Low | Public exploit users | Mass scanning of known vulnerabilities |

Knowing the actor shapes detection: ransomware affiliates move from initial access to encryption quickly, so detection latency matters; APTs dwell for a long time, so long retention and historical search matter.

### Breach Case Studies

#### SolarWinds (2020)

- **Actor:** Attributed by the US government to APT29 (Russian SVR).
- **Method:** The build system for SolarWinds Orion was compromised and a backdoor (SUNBURST) was inserted into signed updates.
- **Scale:** Around 18,000 customers installed the trojanized update; a much smaller set of high-value targets were selected for follow-on intrusion.
- **Chain:** Build compromise → signed malicious update → dormant period → C2 over DNS and HTTP blending with legitimate Orion traffic → lateral movement and abuse of identity systems (including forged SAML tokens) → data theft.
- **Lessons:** Code signing proves who built it, not that it is safe. Build-system integrity, egress monitoring of servers, and identity-provider logging matter.

#### Colonial Pipeline (2021)

- **Actor:** DarkSide ransomware affiliate.
- **Method:** A legacy VPN account without MFA, using a password believed to have been leaked previously.
- **Impact:** The company halted pipeline operations for several days as a precaution and paid a ransom of roughly $4.4M, part of which the US Department of Justice later recovered.
- **Lessons:** One unused account without MFA was enough. Account lifecycle hygiene and VPN authentication monitoring are basic but critical.

#### MOVEit Transfer (2023)

- **Actor:** Cl0p.
- **Method:** A SQL injection zero-day (CVE-2023-34362) in the MOVEit Transfer web application, exploited at scale.
- **Impact:** Thousands of organizations and tens of millions of individuals were affected (estimates vary by source).
- **Chain:** Mass exploitation of internet-facing servers → web shell → bulk data theft → extortion without encryption.
- **Lessons:** Internet-facing file transfer systems hold concentrated sensitive data. Detection relies on web server logs, unexpected files in web directories, and unusual outbound volume.

### Hands-on Practice

1. Diagram the kill chain for each case study and tag each step with an ATT&CK technique.
2. For each step, name the log source and specific fields that could have detected it.
3. Implement two building blocks of C2 detection: entropy of domain labels and regularity of connection timing.

```python
import math
from collections import Counter
from statistics import mean, pstdev

def shannon_entropy(s: str) -> float:
    """Bits per character of the string's character distribution."""
    counts = Counter(s)
    n = len(s)
    return sum(c / n * math.log2(n / c) for c in counts.values())

for label in ["www", "google", "a7f3x9k2", "mail-server-01", "dGhpcyBpcyBzZWNyZXQ"]:
    print(f"{label:22} {shannon_entropy(label):.2f}")

def beacon_score(timestamps: list[float]) -> tuple[float, float]:
    """Return (mean interval, coefficient of variation) of inter-arrival times."""
    ts = sorted(timestamps)
    deltas = [b - a for a, b in zip(ts, ts[1:])]
    avg = mean(deltas)
    return avg, pstdev(deltas) / avg

beacon = [0, 30, 61, 90, 120, 151, 180, 210]          # C2 check-in every ~30 s
human  = [0, 4, 9, 300, 302, 1250, 1900, 1903]        # bursty browsing
for name, ts in [("beacon", beacon), ("human", human)]:
    avg, cv = beacon_score(ts)
    print(f"{name:6} mean={avg:7.1f}s cv={cv:.2f}")
```

```text
www                    0.00
google                 1.92
a7f3x9k2               3.00
mail-server-01         3.38
dGhpcyBpcyBzZWNyZXQ    3.58
beacon mean=   30.0s cv=0.03
human  mean=  271.9s cv=1.31
```

Notice that the benign `mail-server-01` scores higher than the random-looking `a7f3x9k2`. Entropy on short strings is a weak signal on its own because longer strings with many distinct characters naturally score higher. Production detections combine entropy with label length, the number of unique subdomains per parent domain, domain age, and how many hosts query the domain. Similarly, real malware adds random **jitter** to beacon intervals, so look for a low coefficient of variation over many samples rather than exact regularity.

---

## Day 5 (Fri) — Frameworks & Compliance

### Key Concepts

Frameworks give security programmes a shared structure; compliance standards turn some of that structure into auditable obligations. For a data engineer, the practical output is a set of requirements: what to log, how long to keep it, who can see it, and how to prove all of that to an auditor.

### NIST CSF 2.0 Functions

Version 2.0 (released in 2024) added **Govern** to the original five functions.

| Function | Purpose | Data engineering role |
|----------|---------|-----------------------|
| **Govern** | Strategy, roles, policy, risk appetite, supply chain risk | Data governance policies, ownership, retention standards |
| **Identify** | Know your assets, data, and risks | Asset and software inventory pipelines, data classification |
| **Protect** | Safeguards | Encryption, access control, secure pipeline design |
| **Detect** | Find events | Log ingestion, normalization, detection rules, anomaly detection |
| **Respond** | Act on incidents | Fast investigation queries, automated enrichment, case data |
| **Recover** | Restore operations | Backups, replayable raw data, disaster recovery |

### MITRE ATT&CK as an Engineering Tool

- **14 Enterprise tactics**, hundreds of techniques and sub-techniques, plus separate matrices for Mobile and ICS.
- **Data sources and components** (for example "Process: Process Creation", "Network Traffic: Network Connection Creation") state which telemetry detects each technique.
- **Coverage mapping**: tag every detection with technique IDs, then compute coverage per tactic. Gaps tell you where to add telemetry or detections. Pitfall: "covered" by one weak rule is not the same as reliably detected.

### CIS Controls v8 (Selected)

CIS Controls v8 has 18 controls. Those with the most data-engineering surface area:

| # | Control | Data engineering relevance |
|---|---------|---------------------------|
| 1 | Inventory and Control of Enterprise Assets | Asset inventory pipeline (you cannot protect what you do not know) |
| 2 | Inventory and Control of Software Assets | Software inventory, joins with vulnerability data |
| 3 | Data Protection | Classification, encryption, DLP |
| 4 | Secure Configuration | Configuration state collection and drift detection |
| 5 | Account Management | Identity data, dormant account reports |
| 6 | Access Control Management | Access logs, access reviews |
| 7 | Continuous Vulnerability Management | Scanner data pipelines, prioritization |
| 8 | Audit Log Management | **Core data engineering**: collection, retention, review |
| 10 | Malware Defenses | EDR telemetry pipelines |
| 11 | Data Recovery | Backups and tested restores |
| 13 | Network Monitoring and Defense | Flow, DNS, IDS telemetry pipelines |
| 17 | Incident Response Management | Investigation data access and timelines |

### Compliance Standards

| Standard | Scope | Requirements that land on data engineers |
|----------|-------|------------------------------------------|
| **SOC 2** | Service organizations (attestation against Trust Services Criteria) | Access control, change management, monitoring, evidence of controls operating over time |
| **ISO/IEC 27001** | Information security management systems | Risk assessment, Annex A controls including logging and monitoring |
| **PCI DSS** | Cardholder data | Network segmentation, encryption, audit log retention of at least 12 months with the most recent 3 months immediately available |
| **HIPAA** | US protected health information | Audit controls, access controls, encryption safeguards; required documentation retained for 6 years |
| **GDPR** | Personal data of people in the EU | Lawful basis, data minimization, right to erasure, breach notification to the regulator within 72 hours where required |
| **FedRAMP** | Cloud services for US federal agencies | NIST SP 800-53 control baselines, continuous monitoring |
| **SOX** | Financial reporting of US public companies | Integrity of financial data, access controls, change audit trails; audit records retained for years |

Precise retention numbers depend on the specific requirement and on legal advice; treat the table as orientation and always confirm with your compliance team.

### How Compliance Shapes Data Architecture

- **Retention** — different sources and tenants need different retention; design tiered storage and per-dataset lifecycle policies rather than one global setting.
- **Encryption** — at rest and in transit, with managed keys, rotation, and (sometimes) per-tenant keys so a tenant's data can be crypto-shredded.
- **Access control** — row-level security for tenants, column masking for PII, and audit logs of who queried what.
- **Data residency** — some customers require data to stay in a region, which drives regional deployments and blocks naive global aggregation.
- **Erasure vs. retention** — GDPR erasure requests conflict with security log retention; pseudonymization and legitimate-interest documentation resolve most of it (see review question 13).
- **Immutable audit trails** — write-once storage and integrity checks so logs hold up as evidence.

### Hands-on Practice

Build a small technique-to-data-source matrix and use it to find telemetry gaps.

```python
import pandas as pd

coverage = pd.DataFrame([
    ("T1566.001", "Spearphishing Attachment", "Email gateway", True),
    ("T1059.001", "PowerShell",                "PowerShell 4104", False),
    ("T1003.001", "LSASS Memory",              "Sysmon EID 10", False),
    ("T1021.001", "RDP",                       "Windows 4624 type 10", True),
    ("T1071.004", "DNS C2",                    "DNS resolver logs", True),
    ("T1486",     "Data Encrypted for Impact", "EDR file events", True),
], columns=["technique", "name", "required_source", "source_collected"])

gaps = coverage[~coverage.source_collected]
print(gaps[["technique", "name", "required_source"]].to_string(index=False))
```

```text
technique         name required_source
T1059.001   PowerShell PowerShell 4104
T1003.001 LSASS Memory   Sysmon EID 10
```

Extend it to 10 techniques, and for each add the key detection fields and the enrichment needed (for example asset criticality and user role).

---

## Weekend — Review & Mini-Project

### Lab Setup

- A Linux VM with Wireshark/tshark, tcpdump, Suricata, and Zeek.
- Generate traffic (browsing, `curl`, an `nmap` scan of the VM itself), then look at the same activity in pcap, Zeek `conn.log`/`dns.log`, and Suricata `eve.json`. Seeing one event in three representations is the best preparation for Week 2.

### Mini-Project

Write a one-page document: **"How a data engineer contributes to each NIST CSF function."** For each of Govern, Identify, Protect, Detect, Respond, and Recover, give one concrete system you would build, the data it needs, and the metric that shows it works (for example, for Detect: mean time from event to alert, and parse success rate per source).

---

## Review questions

### Concept Checks

**1. Why is ransomware often a confidentiality incident as well as an availability incident?**
Most current ransomware operations steal data before encrypting it and threaten to publish it (double extortion). Restoring from backups fixes availability but not the data exposure, so the incident still triggers breach-notification and confidentiality obligations.

**2. A colleague says "we saw a SYN without an ACK, so someone is scanning us." What is wrong with that reasoning?**
Every TCP connection begins with a SYN without ACK. Scanning is indicated by the pattern: one source sending SYNs to many ports or hosts, with mostly RST or no replies and few completed handshakes. Invalid flag combinations (FIN-only, NULL, XMAS) are more directly suspicious.

**3. What is the practical difference between AWS security groups and network ACLs?**
Security groups are stateful and attached to network interfaces: return traffic for an allowed connection is permitted automatically, and there are only allow rules. Network ACLs are stateless and attached to subnets: rules are evaluated in order, include explicit deny, and return traffic (ephemeral ports) must be allowed explicitly.

**4. Why do defenders prefer behavioural detections over file-hash indicators for modern attacks?**
Attackers increasingly live off the land with built-in tools (PowerShell, `rundll32`, `certutil`) and recompile or pack payloads so hashes change trivially. Behaviour such as an Office process spawning PowerShell with an encoded command, or a process reading LSASS memory, remains stable across variants.

**5. Why is DNS considered one of the highest-value log sources?**
Nearly every network action begins with a DNS lookup, DNS metadata remains visible when traffic is encrypted, logs are compact relative to their value, and DNS is a common channel for C2 and exfiltration. It also links IP addresses back to domain names for investigations.

**6. Why is Shannon entropy alone a poor DGA or tunneling detector?**
On short strings entropy mostly tracks length and character variety, so benign hostnames like `mail-server-01` can score higher than random-looking labels. Effective detections combine entropy with label length, unique-subdomain counts per parent domain, query volume, record types (for example TXT), domain age, and how many hosts query the domain.

**7. What does zero trust change for service-to-service traffic inside a VPC?**
Network location stops being a credential. Each service authenticates with a workload identity (for example mTLS certificates or short-lived tokens), every call is authorized against policy, traffic is encrypted even internally, and calls are logged so a compromised service can be contained and investigated.

**8. Explain the difference between an ATT&CK tactic, technique, and procedure.**
A tactic is the adversary's goal (Credential Access). A technique is how they achieve it (OS Credential Dumping, T1003), with sub-techniques for variants (LSASS Memory, T1003.001). A procedure is a specific group's concrete implementation, such as a particular tool and command line used in a real intrusion.

### Scenario Questions

**9. You are building a pipeline that ingests customer PII (names, emails, SSNs, financial records) into a warehouse. How do you apply the CIA triad end to end?**
- **Confidentiality:** TLS for every hop; field-level encryption or tokenization of SSNs and account numbers at ingestion using a KMS-managed key; column masking and role-based access in the warehouse; separate privileged role for unmasking with audited access; secrets in a secrets manager, not code.
- **Integrity:** Schema validation and quarantine at ingestion; checksums or manifests per batch verified before load; source-to-target reconciliation (row counts, sums); immutable raw zone; signed or write-once audit logs of changes.
- **Availability:** Multi-AZ brokers and storage; replayable raw data so any stage can be rebuilt; dead-letter queues so bad records do not stall the pipeline; lag and freshness alerting; documented and tested RPO/RTO.
- **Trade-offs:** Encryption and tokenization add latency and complicate joins (use deterministic tokens where joins are needed); redundancy adds cost; tighter access slows analysts, so provide safe aggregated views.

**10. An impossible-travel alert fires for a data engineer: sign-ins from New York at 14:00 and Moscow at 14:15. As the engineer supporting IR, what do you query and how do you scope exposure?**
- **Identity provider logs** (Entra ID, Okta): all sessions for the account, MFA method and result, new device or MFA registration, token issuance. Check whether one location is a corporate VPN egress, which causes false positives.
- **IP context:** reputation, ASN (hosting provider, VPN, Tor), and whether other accounts used the same IP.
- **Data-plane audit logs:** warehouse and database query history for the account (large result sets, `SELECT *` on sensitive tables, exports, `COPY`/`UNLOAD` to external locations).
- **Cloud control-plane logs** (CloudTrail etc.): new access keys, role assumptions, snapshot sharing, bucket policy changes, large `GetObject` volumes.
- **Endpoint telemetry** for the user's laptop: infostealer malware, credential theft tools, suspicious browser extensions.
- **Timeline:** first suspicious event, every resource touched, every byte moved out, and whether persistence was created. Then revoke sessions and tokens, rotate credentials, and preserve evidence.

**11. Network monitoring shows one internal host querying high-entropy subdomains such as `a7f3x9k2.example.com` every 30 seconds. What is happening, and how would you detect it automatically?**
The regular interval indicates beaconing to C2, and encoded subdomains suggest data or commands are being carried in DNS (tunneling) or generated by a DGA. A detection pipeline: ingest resolver logs; extract the registered domain using a public-suffix list; per (host, domain) window compute query count, unique subdomains, mean label length, entropy, TXT/NULL record share, and the coefficient of variation of inter-query intervals; enrich with domain age and prevalence (how many hosts query it); alert when several signals agree, such as low prevalence, young domain, many unique long subdomains, and regular timing. Also watch for large TXT responses, which carry data back to the host.

**12. A firewall rule allows outbound 443 to any destination and carries 85% of allowed traffic. How would you detect exfiltration hidden in it?**
Firewall logs alone show only addresses, ports, and bytes. Add proxy logs (URL, category, user, upload size; content if TLS inspection is in place), flow data for per-host outbound volume and upload-to-download ratio, DNS for the domains behind destination IPs and their age, TLS metadata (SNI, JA3/JA4) to spot non-browser clients, and EDR to identify which process opened the connection. Analytics: per-host baselines of outbound bytes, rare destinations, uploads to personal cloud storage, new domains, beaconing timing, and connections at unusual hours. Long term, replace "443 to any" with egress via an authenticated proxy.

**13. A GDPR erasure request arrives, but the SOC must keep security logs for investigations. How do you design for both?**
Separate business data (subject to erasure) from security telemetry processed under legitimate interest (GDPR Article 6(1)(f)), with a documented legitimate-interest assessment and a fixed retention period. Pseudonymize identifiers in security logs at ingestion, keeping the token-to-identity mapping in a separate, tightly controlled store. On erasure, delete business records and the mapping entry, which leaves the security events unlinkable to the person while preserving their analytic value. Enforce retention with automated lifecycle deletion, log all access to the mapping store, and audit that erasure workflows complete. Confirm the approach with legal counsel because erasure has exceptions and conditions.

**14. Your pipelines rely on VPC and security groups for protection. How do you move them to zero trust?**
Give each component its own workload identity and narrowly scoped IAM role; authenticate service-to-service calls with mTLS or signed tokens; put internal APIs behind authenticated gateways; encrypt data at rest and in transit inside the VPC; microsegment so each service reaches only its dependencies; replace standing human access with just-in-time, approved, time-bound access; and log all access decisions so lateral movement is visible. Roll out incrementally, starting with the most sensitive data stores.

**15. Assess the risk of migrating a security data lake (50 TB/day from 500 customers, some regulated) from on-premise to AWS. What are the top risks and mitigations?**
1. **Exposure during migration:** encrypted transfer, least-privilege migration roles, checksum validation, no temporary public buckets.
2. **Cross-tenant leakage:** isolation at storage (prefix- or bucket-per-tenant with policies), compute (per-tenant roles or row-level security), and query layers; automated isolation tests; per-tenant keys where required.
3. **Compliance and residency:** map each customer's obligations (HIPAA, PCI DSS) to services in scope of the provider's attestations, deploy regionally, and update contracts and data processing agreements.
4. **Misconfiguration:** infrastructure as code, policy-as-code guardrails, CSPM monitoring, and organization-level controls such as blocking public access.
5. **Availability and cost:** multi-AZ by default, tested DR, budgets and anomaly alerts, lifecycle tiering to colder storage classes.
Open formats (Parquet, OCSF) also reduce lock-in.

**16. A CISO asks for the top three threats to your data infrastructure and how you are prepared. How do you answer?**
1. **Credential and token compromise** (phishing, infostealers, leaked keys): enforce phishing-resistant MFA, short-lived credentials, secrets scanning, and identity anomaly detection.
2. **Software supply chain** (malicious or compromised packages, CI/CD compromise): pinned and hashed dependencies, private mirrors, SBOMs, dependency scanning, and least-privilege CI credentials.
3. **Ransomware and destructive attacks on data stores:** immutable, isolated backups (for example Object Lock in compliance mode), tested restores, segmentation, and EDR on pipeline hosts.
Frame each with likelihood, impact, current control maturity, and the next investment you recommend.
