# Week 2 — Security Logging, Telemetry & Data Sources

> **Theme:** Learn the telemetry that powers security operations (what each source records, what it misses, and how to parse, normalize, and enrich it) because it is the raw material for every detection and investigation.

**Phase 1: Cybersecurity Foundations (Weeks 1–3)** · Daily commitment: 2–3 hours of focused study plus hands-on practice · Previous: [Week 1 — Fundamentals](week-01-security-fundamentals-threat-landscape.md) · Next: [Week 3 — SIEM & Detection Engineering](week-03-siem-detection-engineering-soc.md)

## Week at a Glance

| Day | Topic | Hands-on deliverable |
|-----|-------|----------------------|
| 6 (Mon) | The security log landscape | Pull auth events from Windows, Linux, and macOS; draft a common schema |
| 7 (Tue) | Windows events and Sysmon | Install Sysmon; write brute-force and spray queries |
| 8 (Wed) | Network telemetry, DNS, Zeek | Parse Zeek `dns.log` and profile domains for tunneling |
| 9 (Thu) | Cloud and SaaS telemetry | Athena queries over CloudTrail; parse VPC Flow Logs |
| 10 (Fri) | Formats, normalization, enrichment | A normalizer: syslog/CEF → OCSF with UTC timestamps |

---

## Day 6 (Mon) — Security Log Sources

### Key Concepts

Every security system generates logs, and none of them was designed with your data platform in mind. A security data engineer's job is to **collect, parse, normalize, enrich, store, and serve** those logs so that detections run on them in near real time and analysts can search them months later.

Every security event should help answer five questions: **who** (user, process, service identity), **what** (action and outcome), **where** (host, IP, resource), **when** (event time, in UTC), and **how** (protocol, method, command line). Sources differ mainly in which of those questions they answer well.

```mermaid
flowchart LR
    SRC["Sources: endpoint, network, cloud, identity, apps"] --> COL["Collect: agents, APIs, syslog"]
    COL --> BUS["Transport: Kafka / queues"]
    BUS --> NORM["Parse + normalize (OCSF/ECS)"]
    NORM --> ENR["Enrich: asset, user, GeoIP, threat intel"]
    ENR --> HOT["Hot store: detections, recent search"]
    ENR --> COLD["Cold store: Parquet data lake"]
    HOT --> DET["Detections and investigations"]
    COLD --> DET
```

Three properties of security telemetry drive most design decisions:

- **Volume is skewed.** A handful of sources (DNS, flow, firewall, endpoint process events) produce most of the bytes. Filtering and tiering decisions on those sources dominate cost.
- **Arrival is late and unordered.** Laptops go offline and upload hours later; cloud providers deliver logs in batches minutes after the event. Always keep both `event_time` and `ingest_time`.
- **Absence is invisible.** If a source stops sending, detections silently stop firing. Monitoring for missing data ("source X has sent nothing for 30 minutes") is as important as parsing.

### Endpoint Logs

#### Windows Event Logs

- Stored as EVTX files in `C:\Windows\System32\winevt\Logs\` and collected via agents or Windows Event Forwarding (WEF).
- Key channels:
  - **Security** — logons, privilege use, account and group changes, process creation (when audited).
  - **System** — service installs (7045), driver issues, the System log cleared event (104).
  - **Microsoft-Windows-PowerShell/Operational** — script block (4104) and module (4103) logging.
  - **Microsoft-Windows-Sysmon/Operational** — detailed process, network, file, and registry telemetry once Sysmon is installed.
- Much of the most useful auditing is **off by default** (command lines in 4688, script block logging). Telemetry quality is a configuration problem before it is a pipeline problem.

#### Linux Logs

| Source | Location / access | What it records |
|--------|------------------|-----------------|
| **auditd** | `/var/log/audit/audit.log` | Kernel-level audit: syscalls (`execve`, `connect`), file watches, user changes |
| **auth.log / secure** | `/var/log/auth.log` (Debian/Ubuntu), `/var/log/secure` (RHEL) | SSH logins, `sudo`, PAM events |
| **syslog / messages** | `/var/log/syslog` or `/var/log/messages` | General system messages |
| **journald** | `journalctl` | Structured systemd journal with typed fields |
| **eBPF-based sensors** | Agent-specific | Process, network, and file events with low overhead (used by many modern EDR and runtime-security tools) |

auditd pitfall: one logical event (for example a single `execve`) is written as several records (`SYSCALL`, `EXECVE`, `CWD`, `PATH`) that share an event ID such as `msg=audit(1705314600.123:4567)`. Parsers must reassemble records by that ID before the event makes sense.

#### macOS Unified Logging

The unified logging system replaced traditional syslog. Query it with the `log` command (`log show`, `log stream`) or Console.app. Security-relevant activity is also available through Apple's Endpoint Security framework, which EDR agents use rather than parsing logs.

### Network Logs

| Source | What it captures | Volume | Notes |
|--------|------------------|--------|-------|
| **Firewall** | Allow/deny decisions, 5-tuple, NAT translations | Medium to high | Deny logs are high-signal; allow logs show egress |
| **DNS** | Queries and responses per client | High | Highest value per byte; resolver logs show the real client |
| **Proxy / secure web gateway** | URLs, user, user agent, bytes, category | High | Contains browsing history: privacy-sensitive |
| **NetFlow / IPFIX / VPC Flow** | Connection metadata: who, whom, when, how much | Medium to high | No payload; great for long retention |
| **IDS/NSM (Suricata, Zeek)** | Alerts and protocol transaction logs | Medium | Zeek logs are rich structured metadata |
| **PCAP** | Full packets | Very high | Hours to days of retention at most, usually only at key points |

### Cloud Logs

| Cloud | Control (management) plane | Data plane | Network | Identity |
|-------|---------------------------|------------|---------|----------|
| **AWS** | CloudTrail management events | CloudTrail data events (S3 object, Lambda invoke), S3 server access logs, RDS audit | VPC Flow Logs | IAM / STS events in CloudTrail; IAM Identity Center |
| **Azure** | Activity Log | Resource logs via diagnostic settings (Storage, SQL, Key Vault) | NSG / VNet flow logs | Entra ID sign-in and audit logs |
| **GCP** | Admin Activity audit logs | Data Access audit logs | VPC Flow Logs | Cloud Identity / Workspace logs |

The control-plane / data-plane split is the most important cloud logging concept. Control-plane logs ("who changed the bucket policy") are usually on by default. Data-plane logs ("who read this object") are usually **off by default**, cost extra, and are huge, so they must be enabled deliberately for sensitive resources. Many cloud breach investigations stall because data-plane logging was never turned on.

### Identity Logs

- **Active Directory** — domain controller Security logs: Kerberos (4768, 4769, 4771), NTLM (4776), logons, group changes.
- **Entra ID (Azure AD)** — sign-in logs (interactive, non-interactive, service principal), audit logs, risk detections.
- **Okta** — the System Log: authentication, MFA challenges, policy evaluations, admin actions.
- **LDAP** — directory queries and binds; useful for spotting reconnaissance tooling that enumerates the directory.

Identity has become the main perimeter. Phishing, token theft, and MFA fatigue all show up first in identity logs.

### Application, Database & Email Logs

- **Web servers** — access logs (Apache/Nginx combined format), error logs, WAF logs.
- **Databases** — audit logs (logins, DDL, privilege changes, queries on sensitive tables). PostgreSQL, for example, uses the `pgaudit` extension for detailed statement auditing.
- **Email** — gateway logs (sender, recipient, verdict, attachments, URLs), Microsoft 365 message trace and the Unified Audit Log.
- **Your own pipelines** — orchestration and query history are security telemetry too: they answer "who exported this table?"

### A Minimal Common Schema

Whatever canonical schema you adopt (Day 10), these are the fields most detections need:

```text
event_time        When it happened (UTC, ms precision); not when it was received
ingest_time       When your pipeline received it (for lag and late-data handling)
observer          Which product/sensor reported it (vendor, product, hostname)
event_class       Authentication, Process, Network, File, API, DNS, ...
action / outcome  What happened, and success/failure
actor.user        Who performed the action (name + stable ID such as SID or object ID)
src / dst         IP, port, hostname of each side
process           Name, PID, command line, parent, hash
resource          Object acted on (file, bucket, table, API)
severity          Source severity, mapped to a common scale
tenant_id         For multi-tenant platforms: whose data this is (never optional)
raw               The original record, kept for re-parsing and evidence
```

Keeping the raw record matters: parsers have bugs, and you will need to re-parse history when you fix them.

### Hands-on Practice

Pull failed authentication events from each OS and compare their fields.

```powershell
# Windows: failed logons in the last hour, grouped by source IP
Get-WinEvent -FilterHashtable @{LogName='Security'; Id=4625; StartTime=(Get-Date).AddHours(-1)} |
  ForEach-Object {
    $x = [xml]$_.ToXml()
    $d = @{}; $x.Event.EventData.Data | ForEach-Object { $d[$_.Name] = $_.'#text' }
    [pscustomobject]@{ Time = $_.TimeCreated; User = $d.TargetUserName; Ip = $d.IpAddress; LogonType = $d.LogonType }
  } | Group-Object Ip | Sort-Object Count -Descending | Select-Object Count, Name
```

```bash
# Linux: add auditd rules for process execution and sensitive file changes
sudo tee /etc/audit/rules.d/50-security.rules >/dev/null <<'EOF'
-a always,exit -F arch=b64 -S execve -k exec
-a always,exit -F arch=b32 -S execve -k exec
-w /etc/passwd -p wa -k identity
-w /etc/sudoers -p wa -k privesc
EOF
sudo augenrules --load
sudo ausearch -k exec --start recent -i | head -40     # interpreted, recent exec events
sudo aureport --auth --failed                          # failed authentication summary

# Linux: SSH auth events from the journal as JSON (unit is "ssh" on Debian/Ubuntu, "sshd" on RHEL)
journalctl -u ssh --since "1 hour ago" -o json | jq -r '[.__REALTIME_TIMESTAMP, .MESSAGE] | @tsv'

# macOS: sshd activity from the unified log as newline-delimited JSON
log show --last 1h --predicate 'process == "sshd"' --style ndjson | head
```

Then write down, for one failed login from each OS, how the user, source IP, and time are represented. That table is the start of your normalization mapping.

---

## Day 7 (Tue) — Windows Event Logs & Sysmon

### Key Concepts

Windows remains the main battleground in enterprise intrusions (Active Directory, lateral movement, ransomware), so Windows telemetry is a core skill. The native Security log tells you about **authentication and authorization**; Sysmon tells you about **process behaviour** (what ran, what it touched, what it connected to). You need both.

### Authentication Events

| Event ID | Description | Why it matters |
|----------|-------------|----------------|
| **4624** | Successful logon | Baseline of normal access; logon type and source IP are key fields |
| **4625** | Failed logon | Brute force and password spraying; `Status`/`SubStatus` codes say why it failed |
| **4648** | Logon attempted with explicit credentials | `runas`, scripted credential use, some lateral movement tools |
| **4634 / 4647** | Logoff / user-initiated logoff | Session duration |
| **4672** | Special privileges assigned to new logon | Admin-equivalent logons; watch for unexpected accounts |
| **4740** | Account locked out | Brute force side effect |
| **4768** | Kerberos TGT requested | Initial domain authentication (on domain controllers) |
| **4769** | Kerberos service ticket requested | Kerberoasting shows as many requests with RC4 encryption (type `0x17`) |
| **4771** | Kerberos pre-authentication failed | Password guessing against Kerberos |
| **4776** | NTLM credential validation | NTLM use and failures; NTLM where Kerberos is expected is suspicious |

Common `4625` sub-status codes: `0xC000006A` (bad password), `0xC0000064` (no such user), `0xC0000234` (account locked out). A burst of "no such user" failures often indicates spraying a username list.

### Logon Types (4624 / 4625)

| Type | Name | Meaning | Security relevance |
|------|------|---------|--------------------|
| 2 | Interactive | Console logon | Normal on workstations; unusual on servers |
| 3 | Network | SMB, mapped drives, many remote admin tools | Lateral movement shows up here |
| 4 | Batch | Scheduled tasks | Persistence via scheduled tasks |
| 5 | Service | Service start under an account | New services with user accounts are suspicious |
| 7 | Unlock | Workstation unlock | User presence |
| 8 | NetworkCleartext | Credentials sent in cleartext (for example IIS basic auth) | Credential exposure |
| 9 | NewCredentials | `runas /netonly`; new credentials for outbound connections only | Also produced by pass-the-hash tooling (logon process `seclogo`) |
| 10 | RemoteInteractive | RDP | Remote access; RDP from unusual sources |
| 11 | CachedInteractive | Logon with cached domain credentials | Offline laptops |

### Account & Group Management

| Event ID | Description | Why it matters |
|----------|-------------|----------------|
| **4720** | User account created | Attacker persistence via new accounts |
| **4722** | User account enabled | Reactivating dormant accounts |
| **4724** | Attempt to reset an account's password | Takeover of other accounts |
| **4728** | Member added to a security-enabled global group | For example Domain Admins |
| **4732** | Member added to a security-enabled local group | For example local Administrators |
| **4756** | Member added to a security-enabled universal group | Forest-wide privilege changes |

### Process, Service & Tampering Events

| Event ID | Log | Description | Why it matters |
|----------|-----|-------------|----------------|
| **4688** | Security | Process created | Execution tracking; command line only if the policy is enabled |
| **4698** | Security | Scheduled task created | Persistence and remote execution |
| **7045** | System | Service installed | Persistence; PsExec-style lateral movement installs a service |
| **1102** | Security | Security audit log cleared | Anti-forensics; should almost never happen |
| **104** | System | System (or other) event log cleared | Anti-forensics |

Enable command-line capture for 4688 (otherwise the most useful field is empty):

```powershell
auditpol /set /subcategory:"Process Creation" /success:enable
reg add "HKLM\Software\Microsoft\Windows\CurrentVersion\Policies\System\Audit" /v ProcessCreationIncludeCmdLine_Enabled /t REG_DWORD /d 1 /f
```

In production these settings are deployed via Group Policy or MDM, not by hand.

### Sysmon Event IDs

Sysmon (part of Microsoft Sysinternals) is a free driver and service that writes detailed events to its own channel. It is the closest thing to free EDR-grade telemetry and is the reference most detection content is written against.

| Event ID | Description | Detection use |
|----------|-------------|---------------|
| **1** | Process create | Full command line, parent process, hashes, user, integrity level |
| **2** | File creation time changed | Timestomping |
| **3** | Network connection | Which process connected where |
| **4** | Sysmon service state changed | Sysmon stopped: possible tampering |
| **5** | Process terminated | Process lifetime |
| **6** | Driver loaded | Malicious or vulnerable drivers |
| **7** | Image loaded | DLL side-loading and unusual DLL loads |
| **8** | CreateRemoteThread | Process injection |
| **10** | Process access | Handles opened to LSASS (credential dumping) |
| **11** | File create | Dropped payloads, staging |
| **12 / 13 / 14** | Registry create/delete, value set, rename | Run keys and other persistence |
| **15** | File create stream hash | Alternate data streams, Mark-of-the-Web |
| **16** | Sysmon config change | Tampering with the sensor |
| **17 / 18** | Named pipe created / connected | C2 frameworks and lateral movement tools use named pipes |
| **19 / 20 / 21** | WMI filter, consumer, binding | WMI event subscription persistence |
| **22** | DNS query | Process-level DNS, which network DNS logs cannot attribute |
| **23 / 26** | File delete (archived / logged only) | Ransomware and wiper behaviour, evidence of cleanup |
| **25** | Process tampering | Process hollowing and herpaderping |

Why Sysmon event 1 beats 4688 for detection: it includes the parent command line, file hashes, and a stable `ProcessGuid` that lets you join process, network, and file events for one process even when PIDs are reused.

### Sysmon Configuration

The configuration decides what you collect. Too little and you are blind; too much and the volume is unaffordable. Community baselines such as the SwiftOnSecurity and sysmon-modular configurations are common starting points.

```xml
<Sysmon schemaversion="4.90">
  <HashAlgorithms>SHA256,IMPHASH</HashAlgorithms>
  <EventFiltering>
    <RuleGroup name="" groupRelation="or">
      <ProcessCreate onmatch="exclude">
        <!-- Exclude narrowly: exact parent AND child, not just a process name -->
        <Rule groupRelation="and">
          <ParentImage condition="is">C:\Windows\System32\services.exe</ParentImage>
          <Image condition="is">C:\Windows\System32\svchost.exe</Image>
        </Rule>
      </ProcessCreate>
    </RuleGroup>
    <RuleGroup name="" groupRelation="or">
      <!-- Log handles opened to LSASS (credential dumping) -->
      <ProcessAccess onmatch="include">
        <TargetImage condition="is">C:\Windows\System32\lsass.exe</TargetImage>
      </ProcessAccess>
    </RuleGroup>
    <RuleGroup name="" groupRelation="or">
      <!-- Empty exclude list = log every DNS query -->
      <DnsQuery onmatch="exclude"/>
    </RuleGroup>
  </EventFiltering>
</Sysmon>
```

```powershell
sysmon64.exe -accepteula -i sysmonconfig.xml   # install with a config
sysmon64.exe -c sysmonconfig.xml               # update the config later
```

Pitfalls:

- **Broad excludes are evasion opportunities.** Excluding every `svchost.exe` by image name means an attacker who names a binary `svchost.exe` (in the wrong directory) or abuses a real svchost is invisible. Exclude on combinations of fields.
- **Config drift.** Different hosts running different configs make detections inconsistent. Track the config version per host as data.
- **Volume spikes.** Event 7 (image load) and 3 (network) can be enormous; scope them to high-value processes.

### PowerShell Logging

| Log type | Event ID | What it captures |
|----------|----------|------------------|
| **Script block logging** | 4104 | The text of script blocks as PowerShell compiles them, including code generated at runtime |
| **Module logging** | 4103 | Pipeline execution details, including parameters |
| **Transcription** | N/A (text files) | Full input and output of sessions |

Why it matters: attackers favour PowerShell because it is built in. Obfuscation layers (base64 `-EncodedCommand`, string concatenation, `Invoke-Expression`) eventually have to produce code that PowerShell compiles, and script block logging records those blocks. That often reveals the decoded payload, though heavily obfuscated scripts may still need analysis.

```powershell
# Enable script block logging (normally via Group Policy)
New-Item -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\PowerShell\ScriptBlockLogging" -Force | Out-Null
Set-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\PowerShell\ScriptBlockLogging" -Name EnableScriptBlockLogging -Value 1

# Hunt for suspicious content in recent script blocks
Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-PowerShell/Operational'; Id=4104} -MaxEvents 500 |
  Where-Object { $_.Message -match 'FromBase64String|DownloadString|IEX|Invoke-Expression' } |
  Select-Object TimeCreated, @{n='Snippet'; e={ $_.Message.Substring(0, [Math]::Min(200, $_.Message.Length)) }}
```

### Querying Windows Events at Scale

Once Windows events are centralized, detections become queries. In Microsoft Sentinel (KQL), brute force against one account versus password spraying across many accounts look different:

```kusto
// Brute force: many failures from one IP against few accounts
SecurityEvent
| where TimeGenerated > ago(1h) and EventID == 4625
| summarize Failures = count(), Accounts = dcount(TargetAccount) by IpAddress, bin(TimeGenerated, 5m)
| where Failures >= 20 and Accounts <= 3

// Password spray: one IP, many accounts, few attempts each
SecurityEvent
| where TimeGenerated > ago(1h) and EventID == 4625
| summarize Failures = count(), Accounts = dcount(TargetAccount) by IpAddress
| where Accounts >= 15 and Failures < Accounts * 3
```

The same idea in SQL over a normalized table:

```sql
-- Failures followed by a success from the same IP within 30 minutes: possible successful guess
WITH fails AS (
  SELECT src_ip, user_name, COUNT(*) AS n_fail, MAX(event_time) AS last_fail
  FROM auth_events
  WHERE outcome = 'failure' AND event_time >= NOW() - INTERVAL '1 hour'
  GROUP BY src_ip, user_name
  HAVING COUNT(*) >= 10
)
SELECT f.src_ip, f.user_name, f.n_fail, s.event_time AS success_time
FROM fails f
JOIN auth_events s
  ON s.src_ip = f.src_ip AND s.user_name = f.user_name
 AND s.outcome = 'success'
 AND s.event_time BETWEEN f.last_fail AND f.last_fail + INTERVAL '30 minutes';
```

### Hands-on Practice

1. Install Sysmon with a community config on a Windows VM.
2. Perform benign actions (browse, run `whoami /all`, `net user`, create a scheduled task, run an encoded PowerShell command such as `powershell -enc` of `Get-Date`).
3. Find each action in Sysmon and Security logs, note the event IDs and key fields, and map each to an ATT&CK technique (for example `whoami` to System Owner/User Discovery, T1033).

---

## Day 8 (Wed) — Network Telemetry & Flow Data

### Key Concepts

Network telemetry is hard to tamper with from a compromised endpoint and covers devices that cannot run agents (printers, IoT, network gear, unmanaged laptops). It trades depth for breadth: you see who talked to whom and how much, rarely what was said, especially now that most traffic is encrypted.

### NetFlow, IPFIX & sFlow

| Protocol | Format | Key fields | Use case |
|----------|--------|------------|----------|
| **NetFlow v5** | Fixed format, IPv4 only | 5-tuple, bytes, packets, start/end, TCP flags | Legacy devices |
| **NetFlow v9** | Template-based | Flexible fields, IPv6 | Cisco and many vendors |
| **IPFIX** | IETF standard (RFC 7011), template-based | Extensible information elements | Vendor-neutral successor to v9 |
| **sFlow** | Sampled packets plus interface counters | Packet header samples | High-speed networks where full flow accounting is too expensive |

Flows are usually **unidirectional** and **exported on timeouts** (for example when a flow ends or after an active timeout), so one long connection can appear as many records, and the two directions appear separately. Sampling (1-in-N packets) makes small flows invisible, which matters for detecting low-and-slow C2.

### What Flow Data Captures and Misses

| Captures | Misses |
|----------|--------|
| Who talked to whom (IPs, ports, protocol) | Payload content |
| When and for how long | Which user or process (without endpoint data) |
| How much (bytes, packets per direction) | Domain names (need DNS or TLS SNI) |
| TCP flags (in many exporters) | Anything inside encrypted sessions |

### Flow Analytics Patterns

- **Beaconing** — many connections from one host to one destination with regular intervals and similar sizes.
- **Exfiltration** — outbound bytes far above the host's baseline, or upload-heavy sessions to destinations that are normally download-heavy.
- **Lateral movement** — new internal host pairs on admin ports (SMB 445, RDP 3389, WinRM 5985/5986, SSH 22).
- **Scanning** — one source touching many ports (vertical) or many hosts on one port (horizontal), mostly failed.
- **DDoS** — large inbound volume from many sources to one target.

```sql
-- Hosts uploading far more than they download to an external destination (last 24h)
SELECT src_ip, dst_ip,
       SUM(bytes_out) AS bytes_out,
       SUM(bytes_in)  AS bytes_in,
       ROUND(SUM(bytes_out)::numeric / NULLIF(SUM(bytes_in), 0), 1) AS upload_ratio
FROM flows
WHERE start_time >= NOW() - INTERVAL '24 hours'
  AND NOT (dst_ip << inet '10.0.0.0/8')        -- PostgreSQL inet containment: external only
GROUP BY src_ip, dst_ip
HAVING SUM(bytes_out) > 500 * 1024 * 1024        -- more than 500 MB out
ORDER BY bytes_out DESC
LIMIT 20;
```

### DNS Logs

DNS is involved in almost every network action and remains visible when the payload is encrypted. Collect it at the **internal resolver**, because by the time a query reaches an upstream or cloud resolver, the original client IP is usually replaced by the resolver's. (DNS-over-HTTPS from browsers or malware bypasses your resolver entirely, which is itself worth detecting.)

| Pattern | What it looks like | Possible threat |
|---------|-------------------|-----------------|
| **High-entropy labels** | Random-looking subdomains | DGA malware, encoded tunneling data |
| **Long subdomains** | Labels near the 63-character limit | Data encoded in queries |
| **Many unique subdomains** | Thousands of distinct names under one parent domain | Tunneling |
| **Newly registered domains** | Domain age of days or weeks | Phishing and fresh C2 infrastructure |
| **Low prevalence** | Domain queried by one or two hosts in the fleet | Targeted C2 |
| **Regular timing** | Queries every N seconds, with or without jitter | Beaconing |
| **Unusual record types** | Many TXT or NULL queries with large responses | Tunneling with data returned to the host |
| **Fast flux** | Rapidly changing A records with low TTLs | Botnet-hosted infrastructure |
| **NXDOMAIN bursts** | Many failed lookups | DGA trying candidate domains |

### Zeek Logs

Zeek (formerly Bro) watches traffic and writes structured, protocol-aware logs. Every connection gets a `uid`, which links its entries across `conn.log`, `dns.log`, `http.log`, `ssl.log`, and `files.log`.

| Log file | Contents | Security use |
|----------|----------|--------------|
| **conn.log** | Every connection: 5-tuple, duration, bytes, `conn_state` | Baselines, scans, beaconing, exfiltration volume |
| **dns.log** | Queries, answers, record types, response codes | DGA, tunneling, rare domains |
| **http.log** | Method, host, URI, user agent, status | Web attacks, C2 over HTTP |
| **ssl.log** | TLS version, SNI, certificate details, fingerprints (with packages) | Encrypted traffic analysis |
| **x509.log** | Certificate details | Self-signed or suspicious certificates |
| **files.log** | Files seen in traffic: hashes, MIME types, sizes | Malware delivery |
| **notice.log** | Zeek-generated notices | Built-in and scripted detections |
| **weird.log** | Protocol anomalies | Crafted packets and unusual implementations |

`conn_state` is a compact summary of what happened: `S0` means a connection attempt with no reply, `REJ` means rejected (RST), `SF` means normal establishment and termination. Many `S0`/`REJ` records from one source is a scan in one line of SQL.

### JA3/JA4 TLS Fingerprinting

When content is encrypted, the **TLS Client Hello** is still visible, and it varies by client implementation.

- **JA3** concatenates five Client Hello fields (TLS version, cipher suites, extensions, elliptic curves, point formats) into a string and takes its MD5 hash. **JA3S** does the same for the Server Hello.
- Malware and offensive tools often use TLS libraries or settings that differ from mainstream browsers, so an unusual fingerprint from a host where only browsers should talk HTTPS is a useful signal.
- **Limitations:** fingerprints identify a TLS stack, not a program; many tools share stacks (collisions), and attackers can mimic browsers. Browsers that randomize extension order (Chrome started doing so in 2023) produce many JA3 values for one client. **JA4** (part of the JA4+ suite) sorts these fields and uses a more readable format, so it is more stable under randomization.

Treat fingerprints as an enrichment feature and a pivot key for hunting, not as a standalone verdict.

### PCAP vs. Metadata

| Aspect | Full packet capture | Metadata (flow, Zeek) |
|--------|--------------------|-----------------------|
| **Detail** | Complete packets, including payload | Connection and transaction summaries |
| **Storage** | A fully utilized 1 Gbps link is about 125 MB/s, roughly 10.8 TB/day | Typically a small fraction of the PCAP size |
| **Privacy** | Contains actual content | Little or no content |
| **Retention** | Hours to days | Months to years |
| **Query** | Slow; reprocess files | Fast; indexed or columnar |
| **Encrypted traffic** | Payload still opaque without keys | Same visibility at far lower cost |

The common architecture is metadata everywhere, retained long term, plus rolling PCAP at a few choke points for deep dives.

### Hands-on Practice

Parse a Zeek `dns.log` (tab-separated with a `#fields` header) and profile each registered domain for tunneling signals.

```python
import io, math
from collections import Counter, defaultdict

ZEEK_DNS = """#separator \\x09
#fields\tts\tuid\tid.orig_h\tid.orig_p\tid.resp_h\tid.resp_p\tproto\tquery\tqtype_name\trcode_name
1705314600.000000\tC1\t10.0.1.50\t53211\t10.0.0.2\t53\tudp\twww.google.com\tA\tNOERROR
1705314601.000000\tC2\t10.0.1.77\t53212\t10.0.0.2\t53\tudp\tmzxw6ytboi2dcmrt.cdn-analytics-tracking.com\tTXT\tNOERROR
1705314631.000000\tC3\t10.0.1.77\t53213\t10.0.0.2\t53\tudp\tnbswy3dpeb3w64tm.cdn-analytics-tracking.com\tTXT\tNOERROR
1705314661.000000\tC4\t10.0.1.77\t53214\t10.0.0.2\t53\tudp\tobqxg43xn5zgiidq.cdn-analytics-tracking.com\tTXT\tNOERROR
1705314662.000000\tC5\t10.0.1.51\t53215\t10.0.0.2\t53\tudp\tmail.google.com\tA\tNOERROR
"""

def read_zeek(fh):
    fields = None
    for line in fh:
        line = line.rstrip("\n")
        if line.startswith("#fields"):
            fields = line.split("\t")[1:]
        elif line and not line.startswith("#"):
            yield dict(zip(fields, line.split("\t")))

def entropy(s):
    n = len(s)
    return sum(c / n * math.log2(n / c) for c in Counter(s).values())

def registered_domain(q):        # naive: last two labels (use a public-suffix library in prod)
    return ".".join(q.split(".")[-2:])

stats = defaultdict(lambda: {"n": 0, "hosts": set(), "sub_len": 0, "ent": 0.0, "txt": 0})
for r in read_zeek(io.StringIO(ZEEK_DNS)):
    q = r["query"]
    dom = registered_domain(q)
    sub = q[: -len(dom) - 1] if q != dom else ""
    s = stats[dom]
    s["n"] += 1
    s["hosts"].add(r["id.orig_h"])
    s["sub_len"] += len(sub)
    s["ent"] += entropy(sub) if sub else 0.0
    s["txt"] += r["qtype_name"] == "TXT"

print(f"{'domain':28} {'queries':>7} {'hosts':>5} {'avg_sub_len':>11} {'avg_ent':>7} {'txt%':>5}")
for dom, s in sorted(stats.items(), key=lambda kv: -kv[1]["ent"] / kv[1]["n"]):
    n = s["n"]
    print(f"{dom:28} {n:7} {len(s['hosts']):5} {s['sub_len']/n:11.1f} {s['ent']/n:7.2f} {100*s['txt']/n:5.0f}")
```

```text
domain                       queries hosts avg_sub_len avg_ent  txt%
cdn-analytics-tracking.com         3     1        16.0    3.62   100
google.com                         2     2         3.5    1.00     0
```

The suspicious domain stands out on several features at once: one host, long high-entropy labels (these are base32-encoded data), all TXT queries, and 30-second spacing. Next steps: compute inter-query timing per (host, domain), add domain age from WHOIS enrichment, and run it over a real Zeek capture from your lab.

---

## Day 9 (Thu) — Cloud & SaaS Telemetry

### Key Concepts

In the cloud, the API is the attack surface: creating a user, opening a security group, or sharing a snapshot are all API calls. That makes audit logs of API calls the foundation of cloud detection. Two properties to internalize:

- **Logs arrive in batches with delay.** CloudTrail delivers files to S3 typically within minutes of the call; Entra ID and Microsoft 365 logs can lag further. Streaming paths (for example CloudTrail to EventBridge) are faster but have their own trade-offs. Design detections to tolerate late data.
- **Identity is messy.** One human may appear as an SSO user, an assumed-role session, and an access key. Investigations depend on tracing role sessions back to the original principal.

### AWS CloudTrail

```json
{
  "eventVersion": "1.08",
  "eventTime": "2024-01-15T10:30:00Z",
  "eventSource": "s3.amazonaws.com",
  "eventName": "GetObject",
  "eventCategory": "Data",
  "awsRegion": "us-east-1",
  "userIdentity": {
    "type": "IAMUser",
    "userName": "data-engineer",
    "arn": "arn:aws:iam::123456789012:user/data-engineer",
    "accessKeyId": "AKIAEXAMPLEKEY123456"
  },
  "sourceIPAddress": "203.0.113.50",
  "userAgent": "aws-cli/2.15.0",
  "requestParameters": {
    "bucketName": "customer-data-prod",
    "key": "exports/customer-pii.csv"
  },
  "responseElements": null,
  "readOnly": true
}
```

Fields that matter most: `userIdentity` (who, including `type` such as `IAMUser`, `AssumedRole`, `Root`), `eventSource` + `eventName` (what), `sourceIPAddress` and `userAgent` (from where and with what tool), `errorCode` (present only when the call failed, for example `AccessDenied`), and `requestParameters` (on which resource).

Important configuration facts:

- **Management events** (control plane) are logged by default; **data events** such as S3 `GetObject` (the example above) must be explicitly enabled per trail and are billed separately.
- Use an **organization trail** delivered to a separate, locked-down logging account, so a compromised workload account cannot delete its own audit trail.
- Enable log file integrity validation, which produces signed digest files to prove logs were not modified.

### Key CloudTrail Events to Monitor

| Event | Risk | Detection idea |
|-------|------|----------------|
| `ConsoleLogin` with `MFAUsed = No` | Account compromise | Alert for human users outside break-glass accounts |
| Any call by the `Root` identity | Highest-privilege use | Should be rare and pre-announced |
| `CreateAccessKey` | Persistence | New keys on existing users, especially created by another principal |
| `CreateUser`, `AttachUserPolicy`, `PutUserPolicy` | Privilege escalation | New admin-level permissions |
| `PutBucketPolicy`, `PutBucketAcl` | Data exposure | Policies granting `"Principal": "*"` |
| `StopLogging`, `DeleteTrail`, `UpdateTrail`, `PutEventSelectors` | Defense evasion | Logging reduced or disabled |
| `AuthorizeSecurityGroupIngress` | Network exposure | Rules opening ports to `0.0.0.0/0` |
| `ModifySnapshotAttribute`, `ModifyDBSnapshotAttribute` | Exfiltration | Snapshots shared with unknown accounts |
| `AssumeRole` from unusual principals or IPs | Lateral movement | Cross-account pivots |
| `GetSecretValue` bursts | Credential access | Many secrets read by one principal |

### VPC Flow Logs

The default (version 2) format is space-separated:

```text
2 123456789012 eni-0abc123 10.0.1.5 52.94.76.120 49152 443 6 10 5000 1705314600 1705314660 ACCEPT OK
```

Fields: `version account-id interface-id srcaddr dstaddr srcport dstport protocol packets bytes start end action log-status`. Protocol 6 is TCP. Custom formats can add fields such as `vpc-id`, `pkt-srcaddr` (the original source behind NAT), and `tcp-flags`.

```python
FIELDS = ("version account_id interface_id srcaddr dstaddr srcport dstport "
          "protocol packets bytes start end action log_status").split()
INT_FIELDS = {"srcport", "dstport", "protocol", "packets", "bytes", "start", "end"}

def parse_flow(line: str) -> dict:
    rec = dict(zip(FIELDS, line.split()))
    for k in INT_FIELDS:
        if rec.get(k, "-") != "-":         # NODATA/SKIPDATA records use "-"
            rec[k] = int(rec[k])
    return rec

r = parse_flow("2 123456789012 eni-0abc123 10.0.1.5 52.94.76.120 49152 443 6 10 5000 1705314600 1705314660 ACCEPT OK")
print(r["srcaddr"], "->", f'{r["dstaddr"]}:{r["dstport"]}', r["action"], r["bytes"], "bytes in", r["end"] - r["start"], "s")
```

```text
10.0.1.5 -> 52.94.76.120:443 ACCEPT 5000 bytes in 60 s
```

### Amazon GuardDuty Findings

GuardDuty analyses CloudTrail, VPC Flow Logs, and DNS logs (plus optional sources) and emits findings named `ThreatPurpose:ResourceType/ThreatFamily`, for example:

- `Recon:EC2/PortProbeUnprotectedPort` — an exposed port is being probed.
- `UnauthorizedAccess:IAMUser/InstanceCredentialExfiltration.OutsideAWS` — instance role credentials used from outside AWS.
- `CryptoCurrency:EC2/BitcoinTool.B!DNS` — an instance resolving mining-related domains.
- `Trojan:EC2/DNSDataExfiltration` — DNS queries consistent with exfiltration.

For a data platform, findings are just another source: ingest them, normalize them (they map naturally to OCSF Detection Finding), and correlate them with raw telemetry.

### Azure Telemetry

| Log | Content | Default retention in the portal |
|-----|---------|-------------------------------|
| **Activity Log** | Subscription-level resource operations (create, update, delete) | 90 days |
| **Entra ID sign-in logs** | Interactive, non-interactive, service principal, managed identity sign-ins | 7 days (Free), 30 days (P1/P2) |
| **Entra ID audit logs** | Directory changes: users, groups, apps, roles | 7 days (Free), 30 days (P1/P2) |
| **Resource logs** | Per-service data-plane logs (Key Vault, Storage, SQL) | Not collected until a diagnostic setting is configured |
| **Flow logs** | NSG flow logs, being replaced by VNet flow logs | Stored in a storage account per configuration |

Portal retention is short, so the standard practice is to export everything through **diagnostic settings** to a Log Analytics workspace, a storage account, or an Event Hub for your pipeline.

### GCP Cloud Audit Logs

- **Admin Activity** — configuration changes; always on and free.
- **Data Access** — reads and writes of data and metadata; off by default for most services (BigQuery is an exception) and potentially high volume.
- **System Event** — Google-initiated administrative actions.
- **Policy Denied** — access denied by VPC Service Controls or similar policies.

Export with a log sink to Pub/Sub (streaming), Cloud Storage, or BigQuery. Use an organization-level aggregated sink so new projects are covered automatically.

### SaaS Telemetry

| SaaS | Log source | Key events |
|------|-----------|------------|
| **Microsoft 365** | Unified Audit Log, message trace | Mailbox access, inbox rules, SharePoint/OneDrive file access and sharing |
| **Google Workspace** | Admin, Drive, Login, Token audit logs | External sharing, OAuth grants, suspicious logins |
| **Salesforce** | Event Monitoring (Shield) | Logins, API usage, report exports |
| **Slack** | Audit Logs API (Enterprise) | App installs, permission changes, exports |
| **GitHub** | Audit log | Repository visibility changes, token creation, workflow changes |

A classic business email compromise signal is a new **inbox rule** that forwards or deletes mail (for example rules matching "invoice" or "payment"), which appears in the Microsoft 365 audit log.

### Cloud Detection Patterns

- **Impossible travel** — two sign-ins whose distance and time imply implausible speed. Corporate VPN egress and mobile networks cause false positives, so maintain known-egress lists.
- **First-seen behaviour** — a principal calling an API, from a region, or with a user agent never seen before.
- **Permission enumeration** — bursts of `AccessDenied` across many APIs.
- **Mass data access** — unusual numbers of `GetObject` calls, exports, or snapshot shares.
- **Self-privilege escalation** — a principal modifying its own policies.
- **Resource hijacking** — new large instances in unused regions (cryptomining).

### Hands-on Practice

Query CloudTrail in S3 with Athena (table created as in the AWS documentation for CloudTrail; filter on partition columns in real use to avoid scanning everything).

```sql
-- Successful console logins without MFA
SELECT eventtime, useridentity.arn, sourceipaddress, useragent
FROM cloudtrail_logs
WHERE eventname = 'ConsoleLogin'
  AND json_extract_scalar(responseelements, '$.ConsoleLogin') = 'Success'
  AND json_extract_scalar(additionaleventdata, '$.MFAUsed') = 'No'
ORDER BY eventtime DESC;

-- Bucket policy and ACL changes
SELECT eventtime, useridentity.arn, eventname,
       json_extract_scalar(requestparameters, '$.bucketName') AS bucket
FROM cloudtrail_logs
WHERE eventsource = 's3.amazonaws.com'
  AND eventname IN ('PutBucketPolicy', 'DeleteBucketPolicy', 'PutBucketAcl')
ORDER BY eventtime DESC;

-- First-seen API calls per principal in the last day (vs. a 30-day history)
WITH calls AS (
  SELECT useridentity.arn AS principal, eventsource, eventname,
         from_iso8601_timestamp(eventtime) AS ts
  FROM cloudtrail_logs
  WHERE from_iso8601_timestamp(eventtime) >= current_timestamp - INTERVAL '30' DAY
)
SELECT principal, eventsource, eventname, MIN(ts) AS first_seen
FROM calls
GROUP BY principal, eventsource, eventname
HAVING MIN(ts) >= current_timestamp - INTERVAL '1' DAY
ORDER BY first_seen DESC;

-- Permission enumeration: many distinct denied APIs from one principal
SELECT useridentity.arn, sourceipaddress,
       COUNT(*) AS denied_calls, COUNT(DISTINCT eventname) AS distinct_apis
FROM cloudtrail_logs
WHERE errorcode IN ('AccessDenied', 'Client.UnauthorizedOperation', 'UnauthorizedOperation')
GROUP BY useridentity.arn, sourceipaddress
HAVING COUNT(DISTINCT eventname) >= 10
ORDER BY distinct_apis DESC;
```

If you have no AWS account to experiment with, public sample CloudTrail datasets and attack simulation write-ups are good substitutes.

---

## Day 10 (Fri) — Log Formats & Normalization

### Key Concepts

Normalization converts many vendor formats into one canonical schema so that one detection works across all sources. It is where most security data quality problems are created or prevented: a mis-mapped field silently breaks every rule that depends on it. Treat parsers as production code with tests, versioning, and metrics.

### Syslog

Two formats are in common use:

```text
RFC 3164 (BSD, legacy):  <34>Jan 15 10:30:00 fw01 sshd[12345]: Failed password for admin from 192.168.1.100 port 52113 ssh2
RFC 5424 (modern):       <34>1 2024-01-15T10:30:00.000Z fw01.corp.com sshd 12345 - - Failed password for admin from 192.168.1.100 port 52113 ssh2
```

RFC 5424 structure: `<PRI>VERSION TIMESTAMP HOSTNAME APP-NAME PROCID MSGID STRUCTURED-DATA MSG`, with `-` for empty fields.

`PRI = facility × 8 + severity`. Here `34 = 4 × 8 + 2`: facility 4 (security/auth), severity 2 (critical). RFC 3164 timestamps have **no year and no time zone**, which forces the parser to guess both; prefer RFC 5424 or JSON where you control the sender. Also note that syslog only standardizes the envelope; the `MSG` is free text that needs a per-application parser.

### CEF (Common Event Format)

```text
CEF:0|Acme|Firewall|1.0|100|Connection Blocked|7|src=192.168.1.100 dst=10.0.0.5 spt=52113 dpt=443 proto=TCP act=blocked msg=policy deny rule 42
```

Header: `CEF:Version|Device Vendor|Device Product|Device Version|Signature ID|Name|Severity|Extension`. The extension is space-separated `key=value` pairs with predefined keys (`src`, `dst`, `spt`, `dpt`, `act`, `suser`, and others), plus custom string slots (`cs1` with label `cs1Label`). Pitfalls: values may contain spaces (as `msg` does here), and `|`, `=`, and `\` must be escaped, so splitting on spaces or pipes naively breaks.

### LEEF (Log Event Extended Format)

LEEF is IBM QRadar's format. Version 1.0 separates attributes with tabs; version 2.0 adds a header field that declares the delimiter:

```text
LEEF:2.0|Microsoft|MSExchange|4.0|15345|^|src=192.168.1.100^dst=10.0.0.5^sev=6^action=SendMail
```

### JSON Structured Logging

```json
{
  "timestamp": "2024-01-15T10:30:00.000Z",
  "source": {"ip": "192.168.1.100", "port": 52113},
  "destination": {"ip": "10.0.0.5", "port": 443},
  "event": {"action": "blocked", "outcome": "failure"},
  "severity": 7
}
```

JSON removes delimiter ambiguity but not semantic ambiguity: two vendors' JSON still use different field names, types (string versus integer ports), and nesting. JSON also tends to have schema drift (new fields appearing without notice), so pipelines need tolerant parsing plus alerting on unknown or missing fields.

### The Normalization Problem

The same concept has many names:

| Concept | Suricata | Windows | CloudTrail | CEF | Zeek | VPC Flow | Entra ID sign-in |
|---------|----------|---------|------------|-----|------|----------|------------------|
| Source IP | `src_ip` | `IpAddress` | `sourceIPAddress` | `src` | `id.orig_h` | `srcaddr` | `ipAddress` |
| User | n/a | `TargetUserName` | `userIdentity.arn` | `suser` | n/a | n/a | `userPrincipalName` |

Timestamps vary even more:

```text
2024-01-15T10:30:00Z          ISO 8601 / RFC 3339, UTC
Jan 15 10:30:00                RFC 3164 syslog: no year, no zone
1705314600                     Unix epoch seconds
1705314600123                  Unix epoch milliseconds
01/15/2024 10:30:00 AM         US format, zone unknown
15/01/2024 10:30:00            EU format, zone unknown
```

Two pitfalls deserve emphasis. First, day/month ambiguity (`01/02/2024`) cannot be resolved from the value; it must be configured per source. Second, time zone abbreviations such as `CST` are ambiguous (US Central, China Standard, Cuba Standard), so configure IANA zone names (for example `America/Chicago`) per source and let the library handle DST.

### OCSF (Open Cybersecurity Schema Framework)

OCSF is an open, vendor-neutral schema launched in 2022 by a group of vendors including AWS and Splunk. Amazon Security Lake stores data in OCSF.

Core ideas:

- **Categories and classes** — for example category 3 (Identity & Access Management) contains class 3002 Authentication; category 4 (Network Activity) contains 4001 Network Activity, 4002 HTTP Activity, and 4003 DNS Activity; category 1 (System Activity) contains 1001 File System Activity and 1007 Process Activity.
- **Activity and type** — `activity_id` says what happened within the class (for Authentication, 1 is Logon), and `type_uid = class_uid × 100 + activity_id` gives a single filterable key (300201 for Authentication: Logon).
- **Common attributes** — `time` (epoch milliseconds), `severity_id`, `status_id` (1 Success, 2 Failure), and `metadata` (product, schema version).
- **Profiles and extensions** — optional attribute sets (for example host or cloud context) and vendor-specific additions without breaking the core.

```json
{
  "category_uid": 3,
  "class_uid": 3002,
  "class_name": "Authentication",
  "activity_id": 1,
  "activity_name": "Logon",
  "type_uid": 300201,
  "time": 1705314600000,
  "severity_id": 1,
  "status_id": 1,
  "status": "Success",
  "user": {"name": "jsmith", "uid": "S-1-5-21-1004336348-1177238915-682003330-1104"},
  "src_endpoint": {"ip": "10.0.1.50", "hostname": "workstation-01"},
  "dst_endpoint": {"ip": "10.0.0.10", "hostname": "dc01.corp.com"},
  "metadata": {"product": {"name": "Microsoft Windows", "vendor_name": "Microsoft"}, "version": "1.1.0"}
}
```

### ECS and Splunk CIM

| Aspect | OCSF | ECS (Elastic) | Splunk CIM |
|--------|------|---------------|------------|
| Style | Numeric class and enum IDs plus names | Dotted hierarchical fields (`source.ip`, `user.name`) | Data models with flat field names (`src`, `user`) |
| Event typing | `class_uid`, `activity_id` | `event.kind`, `event.category`, `event.type`, `event.outcome` | Data model membership via tags (Authentication, Network_Traffic, Endpoint, Web, Email) |
| Typical home | Data lakes, Amazon Security Lake, vendor interchange | Elastic Security, also used outside Elastic | Splunk accelerated searches |

The choice usually follows the platform. What matters more is choosing one canonical schema, documenting the mapping for every source, and measuring field coverage.

### Data Enrichment

Raw events become useful when you add context:

| Enrichment | Source | Value added |
|------------|--------|-------------|
| **GeoIP / ASN** | Commercial or free GeoIP databases | Country, city, ASN (hosting provider, VPN, mobile carrier) |
| **Threat intelligence** | Feeds, MISP, commercial providers | Known-bad IPs, domains, hashes, with confidence and expiry |
| **Asset inventory** | CMDB, EDR inventory, cloud APIs | Host owner, criticality, OS, environment |
| **Identity context** | HR system, directory | Department, role, manager, employment status |
| **DHCP / NAT mapping** | DHCP and NAT logs | Which host held an IP at that moment |
| **Passive DNS / WHOIS** | DNS history, registrars | Domains for an IP, domain age |

Design choices that matter:

- **Enrich at ingest or at query time?** Ingest-time enrichment captures context **as it was** when the event happened, which is essential for mappings that change, such as DHCP IP-to-host or a user's department. Query-time enrichment always uses the latest context and avoids rewriting data when intelligence is updated. Many platforms do both: point-in-time facts at ingest, reputation lookups at query time.
- **Enrichment is a dependency.** If the asset service is down, do you block the pipeline, emit unenriched events with a flag, or retry later? Usually the last two.
- **Confidence and expiry.** IP indicators go stale fast; store first-seen and last-seen timestamps and confidence with every indicator.

### Hands-on Practice

Build a small normalizer: parse RFC 5424 syslog and CEF, normalize timestamps to UTC, and map to OCSF.

```python
import re
from datetime import datetime, timezone
from zoneinfo import ZoneInfo

SYSLOG_5424 = re.compile(
    r"^<(?P<pri>\d{1,3})>(?P<ver>\d) (?P<ts>\S+) (?P<host>\S+) (?P<app>\S+) "
    r"(?P<procid>\S+) (?P<msgid>\S+) (?P<sd>-|\[.*?\]) ?(?P<msg>.*)$"
)
SSH_FAIL = re.compile(r"Failed password for (?:invalid user )?(?P<user>\S+) from (?P<ip>\S+) port (?P<port>\d+)")

def parse_syslog(line: str) -> dict:
    m = SYSLOG_5424.match(line)
    if not m:
        raise ValueError("not RFC 5424")
    pri = int(m["pri"])
    ev = {
        "time": datetime.fromisoformat(m["ts"].replace("Z", "+00:00")).astimezone(timezone.utc),
        "facility": pri // 8, "severity": pri % 8,
        "host": m["host"], "app": m["app"], "message": m["msg"],
    }
    if (s := SSH_FAIL.search(m["msg"])):
        ev |= {"class": "Authentication", "status": "Failure",
               "user": s["user"], "src_ip": s["ip"], "src_port": int(s["port"])}
    return ev

def parse_cef(line: str) -> dict:
    # Header: 7 pipe-delimited fields after "CEF:"; escaped pipes (\|) are allowed.
    body = line.split("CEF:", 1)[1]
    parts = re.split(r"(?<!\\)\|", body, maxsplit=7)
    version, vendor, product, dev_ver, sig_id, name, sev, ext = parts
    # Extension: key=value pairs; values may contain spaces, so split on " key=" boundaries.
    ext_kv = dict(re.findall(r"(\w+)=((?:[^=\\]|\\.)*?)(?=\s+\w+=|$)", ext))
    return {"vendor": vendor, "product": product, "signature_id": sig_id,
            "name": name, "severity": int(sev), **ext_kv}

def to_utc(raw: str, fmt: str | None, source_tz: str) -> datetime:
    """Normalize a timestamp to UTC. source_tz is configured per log source."""
    if raw.isdigit():                       # epoch seconds or milliseconds
        val = int(raw)
        return datetime.fromtimestamp(val / 1000 if val > 10**11 else val, timezone.utc)
    dt = datetime.fromisoformat(raw) if fmt is None else datetime.strptime(raw, fmt)
    if dt.tzinfo is None:                   # naive: attach the source's zone (DST-aware)
        dt = dt.replace(tzinfo=ZoneInfo(source_tz))
    return dt.astimezone(timezone.utc)

print(parse_syslog("<34>1 2024-01-15T10:30:00.000Z fw01.corp.com sshd 12345 - - "
                   "Failed password for admin from 192.168.1.100 port 52113 ssh2"))
print(parse_cef("CEF:0|Acme|Firewall|1.0|100|Connection Blocked|7|"
                "src=192.168.1.100 dst=10.0.0.5 spt=52113 dpt=443 proto=TCP act=blocked msg=policy deny rule 42"))
print(to_utc("1705314600", None, "UTC"))
print(to_utc("1705314600123", None, "UTC"))
print(to_utc("01/15/2024 05:30:00 AM", "%m/%d/%Y %I:%M:%S %p", "America/New_York"))  # EST, UTC-5
print(to_utc("07/15/2024 05:30:00 AM", "%m/%d/%Y %I:%M:%S %p", "America/New_York"))  # EDT, UTC-4
```

```text
{'time': datetime.datetime(2024, 1, 15, 10, 30, tzinfo=datetime.timezone.utc), 'facility': 4, 'severity': 2, 'host': 'fw01.corp.com', 'app': 'sshd', 'message': 'Failed password for admin from 192.168.1.100 port 52113 ssh2', 'class': 'Authentication', 'status': 'Failure', 'user': 'admin', 'src_ip': '192.168.1.100', 'src_port': 52113}
{'vendor': 'Acme', 'product': 'Firewall', 'signature_id': '100', 'name': 'Connection Blocked', 'severity': 7, 'src': '192.168.1.100', 'dst': '10.0.0.5', 'spt': '52113', 'dpt': '443', 'proto': 'TCP', 'act': 'blocked', 'msg': 'policy deny rule 42'}
2024-01-15 10:30:00+00:00
2024-01-15 10:30:00.123000+00:00
2024-01-15 10:30:00+00:00
2024-07-15 09:30:00+00:00
```

The last two lines show why zone names beat fixed offsets: the same local wall-clock time maps to different UTC times in winter and summer.

Map the parsed SSH failure to an OCSF Authentication record:

```python
import json
from datetime import datetime, timezone

AUTH_CLASS_UID, LOGON = 3002, 1
STATUS = {"Success": 1, "Failure": 2}

def to_ocsf_auth(ev: dict) -> dict:
    """Map an internal parsed auth event to an OCSF Authentication (3002) record."""
    return {
        "category_uid": 3,
        "class_uid": AUTH_CLASS_UID,
        "activity_id": LOGON,
        "type_uid": AUTH_CLASS_UID * 100 + LOGON,          # 300201 = Authentication: Logon
        "time": int(ev["time"].timestamp() * 1000),          # OCSF timestamps are epoch ms
        "severity_id": 1,                                    # Informational; detections raise severity
        "status_id": STATUS[ev["status"]],
        "user": {"name": ev["user"]},
        "src_endpoint": {"ip": ev["src_ip"], "port": ev["src_port"]},
        "dst_endpoint": {"hostname": ev["host"]},
        "metadata": {"product": {"name": ev["app"], "vendor_name": "OpenSSH"},
                     "version": "1.1.0"},
        "raw_data": ev["message"],
    }

ev = {"time": datetime(2024, 1, 15, 10, 30, tzinfo=timezone.utc), "status": "Failure",
      "user": "admin", "src_ip": "192.168.1.100", "src_port": 52113,
      "host": "fw01.corp.com", "app": "sshd",
      "message": "Failed password for admin from 192.168.1.100 port 52113 ssh2"}
print(json.dumps(to_ocsf_auth(ev), indent=2))
```

Extensions: add a CloudTrail `ConsoleLogin` mapping to the same class, write unit tests with real sample lines for each parser, and count parse failures per source instead of dropping them.

---

## Weekend — Review & Mini-Project

### Build an End-to-End Log Pipeline

```mermaid
flowchart LR
    S1["Syslog (Linux auth)"] --> C["Collector: Fluent Bit / Vector / Filebeat"]
    S2["Zeek JSON logs"] --> C
    S3["CloudTrail sample JSON"] --> C
    C --> K["Kafka topic: raw-events"]
    K --> N["Python consumer: parse + OCSF normalize"]
    N --> DLQ["Dead-letter topic: parse failures"]
    N --> P["Parquet partitioned by date and class"]
    N --> PG["PostgreSQL: recent events"]
    P --> Q["SQL: DuckDB / Athena / Trino"]
    PG --> Q
```

### Deliverables

- A working pipeline with at least three source types, normalized to one schema.
- A mapping document: for each source, which raw field maps to which canonical field, and how timestamps and missing values are handled.
- Data quality metrics: parse success rate, field coverage (percentage of events with `user`, `src_ip`), and ingest lag per source.
- Five queries that answer real security questions: failed logins by source IP, first-seen domains, top talkers by outbound bytes, console logins without MFA, and all activity for one user across sources.

### Stretch Goals

- Add a "silent source" check that alerts when a source sends nothing for a configured interval.
- Add GeoIP enrichment at ingest and compare query performance against enrichment at query time.

---

## Review questions

### Concept Checks

**1. Why should every normalized event keep both `event_time` and `ingest_time`?**
`event_time` is when it happened and drives detection logic and timelines; `ingest_time` is when you received it and drives lag monitoring, late-data handling, and incremental processing. Offline laptops and batched cloud delivery make the two diverge, and a streaming detection windowed only on ingest time will mis-order or miss events.

**2. Why is Sysmon usually deployed even where native Windows auditing is enabled?**
Native 4688 events lack hashes and parent command lines, depend on policy settings, and there is no native equivalent for many Sysmon events (process access to LSASS, remote thread creation, process-level DNS, named pipes, image loads). Sysmon's `ProcessGuid` also lets you join a process's activity reliably across event types.

**3. What is the difference between CloudTrail management events and data events, and why does it matter in an investigation?**
Management events record control-plane operations (creating users, changing bucket policies) and are logged by default. Data events record data-plane operations such as S3 `GetObject` or Lambda invocations; they are off by default and cost extra. Without data events you can prove an attacker had access to a bucket but not which objects they read.

**4. Why collect DNS logs at the internal resolver rather than at the network edge?**
At the edge, queries come from the resolver, so every query appears to originate from the same IP and you cannot tell which client made it. The internal resolver (or Sysmon event 22 on the host) records the real client, which is what detections and investigations need.

**5. What is JA3, and why should it not be used as a standalone verdict?**
JA3 is an MD5 hash of fields from the TLS Client Hello (version, ciphers, extensions, curves, point formats), which fingerprints the client's TLS stack. Many programs share stacks (collisions), attackers can mimic browsers, and browsers that randomize extension order produce many JA3 values. It is best used as an enrichment feature and a hunting pivot; JA4 is more robust to randomization.

**6. In OCSF, what are `class_uid`, `activity_id`, and `type_uid`?**
`class_uid` identifies the event class (3002 Authentication, 4001 Network Activity). `activity_id` is the specific activity within that class (1 = Logon for Authentication). `type_uid = class_uid × 100 + activity_id` (300201) gives a single key to filter on. OCSF `time` values are epoch milliseconds.

**7. Why is storing full PCAP long term rarely practical, and what is the usual alternative?**
A fully utilized 1 Gbps link is roughly 10.8 TB/day of packets, most of it encrypted and privacy-sensitive. Teams keep flow and Zeek-style metadata for months or years, and rolling PCAP for hours or days at a few choke points for deep dives.

**8. When should enrichment happen at ingest time rather than query time?**
At ingest when the context changes over time and you need the value as it was at the event, such as DHCP IP-to-host mappings, NAT translations, or a user's department. At query time when the latest knowledge is better, such as threat-intel reputation that is updated after the event. Many platforms do both.

### Scenario Questions

**9. A company with 5,000 endpoints, 200 servers, AWS, and Microsoft 365 collects only firewall logs. You can add three sources. Which, and how would you collect them?**
1. **Endpoint telemetry (Windows Security events plus Sysmon, or EDR)** — most attacks execute on endpoints; process, credential, and lateral-movement visibility.
2. **Identity logs (Entra ID sign-in and audit, which also cover Microsoft 365 access)** — phishing, token theft, and MFA abuse appear here first. Alternatively CloudTrail if AWS hosts the crown jewels; argue based on where the sensitive data lives.
3. **DNS resolver logs** — low cost, high value for C2, tunneling, and investigation pivots.
Collection: WEF or agents → collector (Fluent Bit, Vector, or Filebeat) → Kafka; Entra ID via diagnostic settings → Event Hub → consumer; DNS via syslog or resolver log shipping. Normalize everything to one schema (OCSF or ECS), keep raw copies in cheap object storage, and monitor for silent sources. CloudTrail is the obvious fourth; flow logs and PCAP are lower priority given the budget.

**10. A threat hunter suspects process injection. Which Sysmon events matter, and how would you process them for 50,000 endpoints?**
- Events: **8** (CreateRemoteThread), **10** (ProcessAccess, especially with write or create-thread access rights to other processes), **25** (process tampering), **7** (unusual DLL loads), and **1** (suspicious parent-child chains created by hollowing).
- Volume: estimate from measurement rather than guessing. For example, if a tuned configuration averages 5 events per second per endpoint, 50,000 endpoints produce about 250,000 events per second; size Kafka partitions and consumers from that with headroom for peaks.
- Pipeline: agent-side filtering in the Sysmon config (scope event 7 and 10 to high-value targets such as `lsass.exe`), collectors to Kafka partitioned by tenant and host, compression, a stream processor (Flink or Spark Structured Streaming) that keys by host and `ProcessGuid` to correlate events, enrichment with per-host process baselines, hot storage for recent search, Parquet in object storage for long-term hunting.
- Detection: remote threads into sensitive processes from unsigned or unusual sources, LSASS access with suspicious access masks, and rare source/target process pairs fleet-wide.

**11. Someone created an IAM user at 03:00 on a Saturday, attached `AdministratorAccess`, and created access keys. No known admin did it. How do you investigate with CloudTrail?**
1. Find `CreateUser`: the calling `userIdentity` (type, ARN, access key ID, session issuer if an assumed role), source IP, and user agent.
2. Confirm `AttachUserPolicy` with the `AdministratorAccess` policy ARN.
3. Find `CreateAccessKey` and capture the new access key ID from `responseElements`.
4. Pull every event by the calling identity, and trace its origin: for an assumed role, find the `AssumeRole` that created the session and who called it.
5. Search for all activity by the new access key (`useridentity.accesskeyid`) to see what the attacker did with it.
6. Check `ConsoleLogin`, `AssumeRole` into other accounts, and any logging changes (`StopLogging`, `PutEventSelectors`).
7. Enrich the source IP (ASN, reputation, VPN or Tor).

```sql
-- Everything the suspicious principal did, in order
SELECT eventtime, eventsource, eventname, sourceipaddress, errorcode
FROM cloudtrail_logs
WHERE useridentity.arn = 'arn:aws:iam::123456789012:user/compromised-user'
ORDER BY eventtime;

-- Everything done with the newly created key
SELECT eventtime, eventname, sourceipaddress, awsregion
FROM cloudtrail_logs
WHERE useridentity.accesskeyid = 'AKIAEXAMPLENEWKEY000'
ORDER BY eventtime;
```

Containment: deactivate the keys, delete or quarantine the user, revoke the source identity's sessions, and check for other persistence.

**12. You ingest logs from 500 customers in syslog, CEF, LEEF, JSON, and custom CSV. Analysts cannot write cross-source queries. Design normalization for over 100,000 events per second.**
- Canonical schema (OCSF or ECS) with a documented mapping per source type.
- Ingestion: Kafka topics per raw format or source family, keyed by tenant.
- **Parser registry**: configuration-driven parsers versioned in Git, selected by source metadata, with unit tests built from real samples. New formats are added by configuration, not code changes, where possible.
- Stream processors (Flink, Spark, or a horizontally scaled consumer service) that parse, map fields, normalize timestamps to UTC, and validate required fields.
- Enrichment as a separate stage with caching.
- **Quality gate and dead-letter queue**: events that fail parsing or validation go to a DLQ with the parser version and error, never silently dropped; they can be replayed after a fix.
- Keep raw events so history can be re-parsed.
- Metrics per tenant and source: parse success rate, field coverage, lag, and volume anomalies (sudden drops usually mean a broken source).

**13. A workstation makes over 10,000 DNS queries per hour to subdomains of a domain registered three days ago; normal is about 200. How do you confirm tunneling and detect it automatically?**
Confirm: look at subdomain length and character set (base32/base64/hex patterns), the number of unique subdomains, record types (TXT or NULL with large responses), timing regularity, prevalence (whether any other host queries the domain), and the process making the queries (Sysmon event 22 or EDR). Try decoding a few labels. Automated detection: a streaming job computes per (host, registered domain, window) features (query count, unique subdomains, mean label length, entropy, TXT share, inter-query timing variation) and enriches with domain age and fleet prevalence. Alert when several features agree; for example, high unique-subdomain count plus long high-entropy labels plus young, low-prevalence domain is high severity. Response: sinkhole or block at the resolver, isolate the host, and investigate the process.

**14. During an incident, Windows logs are in Eastern time, firewall logs in UTC, cloud logs in epoch, and one app logs local time without a zone. How do you normalize, and what are the edge cases?**
Normalize everything to UTC at ingestion and store as a timestamp type with millisecond precision, keeping the original string in a raw field. Configure an IANA time zone per source for naive timestamps (for example `America/New_York`) so DST is handled correctly. Edge cases: the repeated hour when clocks fall back is ambiguous; epoch seconds versus milliseconds; RFC 3164 syslog lacks a year (watch the New Year rollover); ambiguous abbreviations like `CST`; day/month order; clock skew on hosts (monitor NTP and compare `event_time` to `ingest_time`); and late-arriving batches. Alert on events timestamped in the future or implausibly far in the past.

**15. Design unified security monitoring across AWS (production), Azure (Microsoft 365 and Entra ID), and GCP (ML platform).**
- **Collection:** AWS organization CloudTrail → S3 → SQS notifications → ingestion workers (or EventBridge for low-latency events); Azure diagnostic settings for Activity Log and Entra ID → Event Hub; GCP organization aggregated log sink → Pub/Sub.
- **Central bus:** Kafka (or each cloud's stream feeding one processing layer).
- **Normalization:** map to OCSF, for example AWS `userIdentity.arn` → `actor.user.uid`, Entra ID `userPrincipalName` → `actor.user.name`, GCP `protoPayload.authenticationInfo.principalEmail` → `actor.user.email_addr`; record `cloud.provider` and account or project.
- **Storage and query:** Parquet or Iceberg tables partitioned by date and event class, queried with one engine (Trino, Athena, or BigQuery via external tables).
- **Identity correlation:** a cross-cloud identity table linking the same person's Entra ID, AWS SSO, and GCP identities, so one query returns a person's activity everywhere.
- **Challenges:** differing delivery delays, API quotas, regional data residency, cross-cloud egress cost, and keeping parsers current as providers change schemas.
