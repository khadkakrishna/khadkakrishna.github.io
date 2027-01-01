# Week 8 — Cloud Security & Network Security Data

> **Phase 3: Advanced Cybersecurity Domains (Weeks 7–9)**  
> **Focus:** Cloud misconfigurations, container security, network detection, email/web security analytics  
> **Daily commitment:** 2–3 hours focused study + hands-on practice

---

## Day 36 (Mon) — Cloud Security Posture Management (CSPM)

### Cloud Misconfigurations — #1 Cause of Cloud Breaches

| Misconfiguration | Risk | Real-World Example |
|-----------------|------|-------------------|
| Public S3 bucket | Data exposure | Capital One breach (2019) |
| Open security groups (0.0.0.0/0) | Unauthorized access | Thousands of exposed databases |
| Disabled logging | No visibility | Undetected breaches |
| Root account without MFA | Full account compromise | Crypto mining attacks |
| Overly permissive IAM roles | Privilege escalation | Lateral movement in cloud |
| Unencrypted storage | Data theft | Compliance violations |

### CSPM Pipeline Architecture

```
Cloud APIs                     Detection                    Output
┌──────────┐                  ┌──────────┐                ┌──────────┐
│AWS Config│──►               │          │                │ Alerts   │
│Azure     │──► Collect ──►   │ Compare  │──► Violations ►│Dashboard │
│Policy    │    Config        │ Against  │    & Scores    │ Reports  │
│GCP SCC   │    Snapshots     │ Benchmarks│               │ Tickets  │
└──────────┘                  └──────────┘                └──────────┘
```

### CIS Benchmark Checks (Examples)

```python
# Automated CIS benchmark checking for AWS
def check_s3_public_access(bucket_config):
    """CIS AWS 2.1.5 - Ensure S3 bucket is not publicly accessible"""
    violations = []
    
    if not bucket_config.get('PublicAccessBlockConfiguration', {}).get('BlockPublicAcls'):
        violations.append({
            'rule': 'CIS-2.1.5',
            'resource': bucket_config['BucketName'],
            'severity': 'CRITICAL',
            'description': 'S3 bucket allows public ACLs',
            'remediation': 'Enable BlockPublicAcls in bucket policy'
        })
    
    return violations

def check_cloudtrail_enabled(trail_config):
    """CIS AWS 3.1 - Ensure CloudTrail is enabled in all regions"""
    if not trail_config.get('IsMultiRegionTrail'):
        return {
            'rule': 'CIS-3.1',
            'severity': 'HIGH',
            'description': 'CloudTrail not enabled for all regions'
        }

def check_root_mfa(iam_summary):
    """CIS AWS 1.5 - Ensure MFA is enabled for root account"""
    if not iam_summary.get('AccountMFAEnabled'):
        return {
            'rule': 'CIS-1.5',
            'severity': 'CRITICAL',
            'description': 'Root account does not have MFA enabled'
        }
```

### Configuration Drift Detection

```
Desired State (Terraform)    vs.    Actual State (AWS Config)
─────────────────────────          ─────────────────────────
S3 bucket: private                 S3 bucket: public ← DRIFT!
SG: port 443 only                  SG: port 443, 22 ← DRIFT!
CloudTrail: enabled                CloudTrail: enabled ✓
```

**Pipeline:** Periodic comparison (every hour) between IaC-defined state and actual cloud state. Alert on any drift.

### Hands-on Practice
- Build a cloud misconfiguration detection pipeline
- Ingest AWS Config snapshots (or simulate)
- Check against CIS benchmarks
- Generate prioritized violation reports

---

## Day 37 (Tue) — Cloud Workload Protection

### Container Security Layers

```
┌─────────────────────────────────────────────┐
│              Container Security              │
│                                             │
│  1. Image Security                          │
│     └── Vulnerability scanning (Trivy)      │
│     └── No secrets in images                │
│     └── Minimal base images                 │
│                                             │
│  2. Registry Security                       │
│     └── Private registry                    │
│     └── Image signing                       │
│     └── Access control                      │
│                                             │
│  3. Orchestration Security (K8s)            │
│     └── RBAC, Network Policies              │
│     └── Pod Security Standards              │
│     └── Admission controllers               │
│                                             │
│  4. Runtime Security                        │
│     └── Falco (syscall monitoring)          │
│     └── Read-only filesystems               │
│     └── Non-root execution                  │
└─────────────────────────────────────────────┘
```

### Kubernetes Audit Logs

```json
{
    "kind": "Event",
    "apiVersion": "audit.k8s.io/v1",
    "level": "RequestResponse",
    "stage": "ResponseComplete",
    "requestURI": "/api/v1/namespaces/production/secrets/db-credentials",
    "verb": "get",
    "user": {
        "username": "system:serviceaccount:default:pipeline-sa",
        "groups": ["system:serviceaccounts"]
    },
    "responseStatus": {"code": 200},
    "objectRef": {
        "resource": "secrets",
        "namespace": "production",
        "name": "db-credentials"
    }
}
```

**Key K8s events to monitor:**
| Event | Verb | Why |
|-------|------|-----|
| Secrets access | get, list | Credential theft |
| Pod exec | create (pods/exec) | Container escape, recon |
| Privileged pod | create | Container breakout |
| ClusterRole binding | create | Privilege escalation |
| Namespace deletion | delete | Sabotage |

### Falco Runtime Security

Falco monitors Linux syscalls to detect runtime threats:
```yaml
# Falco rule: detect shell spawned in container
- rule: Terminal shell in container
  desc: Detect shell opened in a container
  condition: >
    spawned_process and container and
    proc.name in (bash, sh, zsh, ksh) and
    not proc.pname in (cron, sshd)
  output: >
    Shell spawned in container 
    (user=%user.name container=%container.name 
     image=%container.image.repository command=%proc.cmdline)
  priority: WARNING
```

### Hands-on Practice
- Set up Falco on a Kubernetes cluster (or use minikube)
- Generate security events (exec into container, access secrets)
- Collect and analyze Falco alerts

---

## Day 38 (Wed) — Network Detection & Response (NDR)

### Network Traffic Analysis

| Detection Method | Data Source | Detects |
|-----------------|-------------|---------|
| **Flow analysis** | NetFlow/IPFIX | Volumetric anomalies, beaconing |
| **Protocol analysis** | Zeek, Suricata | Protocol violations, tunneling |
| **Encrypted traffic** | JA3/JA4, cert analysis | Malicious TLS clients |
| **DNS analytics** | DNS logs | DGA, tunneling, fast-flux |
| **Graph analysis** | Connection data | Lateral movement, communities |

### Lateral Movement Detection

```sql
-- Detect internal-to-internal connections to unusual hosts
WITH baseline_connections AS (
    SELECT 
        source_ip, 
        destination_ip,
        COUNT(*) as connection_count
    FROM network_events
    WHERE date BETWEEN CURRENT_DATE - 30 AND CURRENT_DATE - 1
      AND source_ip LIKE '10.%'  -- Internal
      AND destination_ip LIKE '10.%'  -- Internal
    GROUP BY source_ip, destination_ip
),
recent_connections AS (
    SELECT 
        source_ip, 
        destination_ip,
        COUNT(*) as connection_count,
        MIN(event_time) as first_seen
    FROM network_events
    WHERE date = CURRENT_DATE
      AND source_ip LIKE '10.%'
      AND destination_ip LIKE '10.%'
    GROUP BY source_ip, destination_ip
)
SELECT 
    r.source_ip,
    r.destination_ip,
    r.connection_count,
    r.first_seen
FROM recent_connections r
LEFT JOIN baseline_connections b
    ON r.source_ip = b.source_ip 
    AND r.destination_ip = b.destination_ip
WHERE b.connection_count IS NULL  -- Never seen before
ORDER BY r.connection_count DESC;
```

### DGA Domain Detection

```python
import math
from collections import Counter

def shannon_entropy(domain: str) -> float:
    """Calculate Shannon entropy of a domain name"""
    # Remove TLD for entropy calculation
    parts = domain.split('.')
    name = '.'.join(parts[:-1]) if len(parts) > 1 else domain
    
    length = len(name)
    if length == 0:
        return 0
    
    freq = Counter(name)
    entropy = -sum(
        (count/length) * math.log2(count/length) 
        for count in freq.values()
    )
    return entropy

def is_likely_dga(domain: str) -> dict:
    """Classify domain as potentially DGA-generated"""
    entropy = shannon_entropy(domain)
    parts = domain.split('.')
    name = parts[0] if len(parts) > 1 else domain
    
    features = {
        'domain': domain,
        'entropy': entropy,
        'length': len(name),
        'digit_ratio': sum(c.isdigit() for c in name) / max(len(name), 1),
        'consonant_ratio': sum(c.lower() in 'bcdfghjklmnpqrstvwxyz' for c in name) / max(len(name), 1),
        'has_vowels': any(c.lower() in 'aeiou' for c in name),
    }
    
    # Simple heuristic scoring
    score = 0
    if entropy > 3.5: score += 2
    if len(name) > 15: score += 1
    if features['digit_ratio'] > 0.3: score += 2
    if features['consonant_ratio'] > 0.7: score += 1
    if not features['has_vowels']: score += 1
    
    features['dga_score'] = score
    features['is_suspicious'] = score >= 4
    
    return features

# Examples
print(is_likely_dga("google.com"))          # Low score (legitimate)
print(is_likely_dga("a7f3x9k2m4p1.com"))    # High score (likely DGA)
print(is_likely_dga("xn4kd92mf.evil.com"))  # High score (likely DGA)
```

### Beaconing Detection Pipeline

```python
import numpy as np

def detect_beaconing(connections, min_connections=50, max_jitter=0.15):
    """
    Detect C2 beaconing patterns in network connections.
    Beacons have regular intervals with low jitter.
    """
    results = []
    
    # Group by source_ip + destination pair
    for (src, dst, port), events in connections.groupby(['source_ip', 'dest_ip', 'dest_port']):
        if len(events) < min_connections:
            continue
        
        # Calculate inter-arrival times
        times = events['timestamp'].sort_values()
        intervals = times.diff().dt.total_seconds().dropna()
        
        if len(intervals) < 10:
            continue
        
        mean_interval = intervals.mean()
        std_interval = intervals.std()
        
        if mean_interval > 0:
            jitter = std_interval / mean_interval
            
            if jitter < max_jitter:  # Low jitter = regular = suspicious
                results.append({
                    'source_ip': src,
                    'dest_ip': dst,
                    'dest_port': port,
                    'connection_count': len(events),
                    'mean_interval_sec': mean_interval,
                    'jitter': jitter,
                    'total_bytes': events['bytes_sent'].sum(),
                    'is_beaconing': True
                })
    
    return sorted(results, key=lambda x: x['jitter'])
```

### Hands-on Practice
- Build a DNS analytics pipeline:
  - Parse DNS query logs
  - Detect DGA domains using entropy analysis
  - Identify beaconing patterns using time-series analysis
  - Flag newly registered domains

---

## Day 39 (Thu) — Email Security Data

### Email Attack Types

| Attack | Description | Detection Method |
|--------|-------------|-----------------|
| **Phishing** | Mass impersonation emails | URL reputation, sender analysis |
| **Spear-phishing** | Targeted phishing | Content analysis, unusual sender patterns |
| **BEC** | Business Email Compromise (CEO fraud) | Sender spoofing, reply-to analysis |
| **Malware delivery** | Malicious attachments | Sandbox analysis, hash matching |
| **Credential harvesting** | Fake login pages | URL analysis, domain age check |

### Email Header Analysis

```
Key headers for security analysis:
- From / Reply-To          → Mismatch indicates spoofing
- Received (chain)         → Trace the email path
- Authentication-Results   → SPF/DKIM/DMARC results
- X-Originating-IP         → Sender's actual IP
- Message-ID               → Unique identifier for tracking
```

### SPF/DKIM/DMARC Validation
```
SPF  → "Is this IP authorized to send email for this domain?"
DKIM → "Was this email actually signed by this domain?"
DMARC→ "What should I do if SPF or DKIM fails?" (none/quarantine/reject)
```

### Email Security Analytics Pipeline

```python
def analyze_email_headers(headers: dict) -> dict:
    """Extract security-relevant features from email headers"""
    analysis = {}
    
    # Check for spoofing
    from_domain = extract_domain(headers.get('From', ''))
    reply_to_domain = extract_domain(headers.get('Reply-To', ''))
    analysis['from_reply_to_mismatch'] = from_domain != reply_to_domain
    
    # Check authentication
    auth_results = headers.get('Authentication-Results', '')
    analysis['spf_pass'] = 'spf=pass' in auth_results.lower()
    analysis['dkim_pass'] = 'dkim=pass' in auth_results.lower()
    analysis['dmarc_pass'] = 'dmarc=pass' in auth_results.lower()
    
    # Extract and check URLs
    urls = extract_urls(headers.get('body', ''))
    analysis['url_count'] = len(urls)
    analysis['suspicious_urls'] = [
        url for url in urls 
        if is_suspicious_url(url)  # Domain age, reputation, homoglyph
    ]
    
    # Check for urgency indicators
    subject = headers.get('Subject', '').lower()
    urgency_words = ['urgent', 'immediate', 'action required', 'suspended', 'verify']
    analysis['urgency_score'] = sum(1 for w in urgency_words if w in subject)
    
    return analysis
```

### Hands-on Practice
- Build an email security analytics pipeline
- Parse email headers, extract URLs and attachments
- Check against threat intel
- Generate phishing campaign reports

---

## Day 40 (Fri) — Web Application Security Data

### WAF Log Analysis

| Field | Detection Use |
|-------|--------------|
| Client IP | Source of attack |
| URI | Target endpoint |
| Query parameters | SQLi, XSS payloads |
| User-Agent | Bot detection, scanner identification |
| Response code | Successful exploitation (200 vs. 403) |
| WAF action | Blocked vs. allowed |
| Rule ID | Which WAF rule triggered |

### OWASP Top 10 Detection from Logs

```sql
-- Detect SQL injection attempts from WAF logs
SELECT 
    client_ip,
    request_uri,
    query_string,
    COUNT(*) as attempt_count,
    COUNT(CASE WHEN action = 'BLOCK' THEN 1 END) as blocked,
    COUNT(CASE WHEN action = 'ALLOW' THEN 1 END) as allowed
FROM waf_logs
WHERE (
    LOWER(query_string) LIKE '%union%select%'
    OR LOWER(query_string) LIKE '%or%1=1%'
    OR LOWER(query_string) LIKE '%;drop%'
    OR LOWER(query_string) LIKE '%char(%'
    OR LOWER(query_string) LIKE '%concat(%'
    OR query_string LIKE '%''%OR%''%'
)
AND date = CURRENT_DATE
GROUP BY client_ip, request_uri, query_string
HAVING COUNT(*) > 5
ORDER BY attempt_count DESC;
```

### Bot Detection Analytics

```python
def detect_bots(access_logs):
    """Detect automated bot traffic from web access logs"""
    features_per_ip = {}
    
    for log in access_logs:
        ip = log['client_ip']
        if ip not in features_per_ip:
            features_per_ip[ip] = {
                'request_count': 0,
                'unique_paths': set(),
                'user_agents': set(),
                'request_intervals': [],
                'error_count': 0,
                'last_time': None
            }
        
        f = features_per_ip[ip]
        f['request_count'] += 1
        f['unique_paths'].add(log['uri'])
        f['user_agents'].add(log['user_agent'])
        
        if log['status_code'] >= 400:
            f['error_count'] += 1
        
        if f['last_time']:
            interval = (log['timestamp'] - f['last_time']).total_seconds()
            f['request_intervals'].append(interval)
        f['last_time'] = log['timestamp']
    
    bots = []
    for ip, f in features_per_ip.items():
        is_bot = False
        reasons = []
        
        # High request rate
        if f['request_count'] > 1000:
            is_bot = True
            reasons.append('high_volume')
        
        # Very regular intervals
        if f['request_intervals']:
            jitter = np.std(f['request_intervals']) / max(np.mean(f['request_intervals']), 0.001)
            if jitter < 0.05 and f['request_count'] > 100:
                is_bot = True
                reasons.append('regular_intervals')
        
        # High error rate
        if f['request_count'] > 50 and f['error_count'] / f['request_count'] > 0.5:
            is_bot = True
            reasons.append('high_error_rate')
        
        if is_bot:
            bots.append({'ip': ip, 'reasons': reasons, **f})
    
    return bots
```

### Hands-on Practice
- Build a WAF log analytics pipeline
- Parse CloudFront/CloudFlare WAF logs
- Detect attack patterns (SQLi, XSS, scanning)
- Visualize attack trends over time

---

## Weekend — Review & Mini-Project

### Unified Cloud Security Monitoring
- Ingest: CloudTrail + VPC Flow Logs + GuardDuty findings + Config compliance
- Correlate across sources to detect multi-stage cloud attacks
- Create a cloud security posture dashboard

---

## Measure cloud telemetry coverage

A quiet account and a broken export can both produce zero activity. Compare expected account and region pairs with independently observed collector heartbeats. A heartbeat checks the export path only to the extent that it travels the same route.

```python
expected = {(a, r) for a in ["dev", "prod"] for r in ["east", "west"]}
last = {("dev", "east"): 99, ("prod", "east"): 90, ("prod", "west"): 98}
print(sorted(pair for pair in expected if 100 - last.get(pair, 0) > 5))
```

```text
[('dev', 'west'), ('prod', 'east')]
```

## Scenario-Based Interview Questions

### Question 1: Cloud Security Pipeline
**Scenario:** Your company's AWS account has been compromised. GuardDuty fired an alert for `UnauthorizedAccess:IAMUser/InstanceCredentialExfiltration` — someone extracted EC2 instance role credentials and is using them from an external IP.

**Question:** Using CloudTrail, VPC Flow Logs, and GuardDuty data, how would you investigate this incident? Design the queries.

**Expected Answer Points:**
- **Step 1 — Identify the compromised instance:**

  ```sql
  SELECT * FROM guardduty_findings
  WHERE type = 'UnauthorizedAccess:IAMUser/InstanceCredentialExfiltration'
  ORDER BY created_at DESC;
  -- Get: instance ID, role ARN, external IP
  ```
- **Step 2 — Trace all activity with the stolen credentials:**

  ```sql
  SELECT eventTime, eventName, sourceIPAddress, errorCode
  FROM cloudtrail_logs
  WHERE userIdentity.arn = 'arn:aws:sts::123456789012:assumed-role/EC2Role/i-abc123'
    AND sourceIPAddress NOT LIKE '10.%'  -- External usage
  ORDER BY eventTime;
  ```
- **Step 3 — Check for data exfiltration:**

  ```sql
  -- S3 access from external IP
  SELECT * FROM cloudtrail_logs
  WHERE eventSource = 's3.amazonaws.com'
    AND eventName IN ('GetObject', 'ListBucket', 'ListObjects')
    AND sourceIPAddress = '203.0.113.50'  -- Attacker IP
  ORDER BY eventTime;
  ```
- **Step 4 — How were credentials stolen? (SSRF/IMDSv1)**
  - Check if the instance uses IMDSv1 (vulnerable to SSRF)
  - Check VPC Flow Logs for connections to 169.254.169.254 (metadata service)
  - Check web app logs for SSRF indicators
- **Response:** Revoke the session, rotate instance role, enforce IMDSv2, patch SSRF vulnerability

---

### Question 2: Container Security Monitoring
**Scenario:** Your data pipeline runs on Kubernetes (EKS). A Falco alert fires: "Shell spawned in container" for one of your Spark executor pods. The container image hasn't changed in months.

**Question:** How do you investigate? What data sources do you use, and what's your response?

**Expected Answer Points:**
- **Investigation data sources:**
  1. **Falco alerts:** Full command executed, user, container, image
  2. **K8s audit logs:** Who exec'd into the pod? From which API call?
  3. **Container logs:** What was the shell doing? Commands executed
  4. **Pod network traffic:** Did the compromised container make unusual outbound connections?
  5. **Image analysis:** Was the image tampered with? Check image hash against registry
  6. **IAM/RBAC:** Who has `pods/exec` permission? Was this authorized?
- **Investigation steps:**
  - Check K8s audit log for `create pods/exec` → identify the user/SA
  - If unauthorized: check for RBAC misconfiguration or credential compromise
  - If the pod itself spawned the shell (not kubectl exec): container was compromised
  - Check for supply chain attack: was a dependency compromised?
- **Response:**
  - Capture pod logs and network state before killing
  - Kill and replace the pod
  - Network policy: restrict egress from Spark executor pods
  - Review RBAC: limit `pods/exec` to authorized personnel only
  - Add Pod Security Standards: disallow interactive shells in production

---

### Question 3: DNS Tunneling at Scale
**Scenario:** Your network monitoring detects that 50 hosts across 10 different customers are all making high-entropy DNS queries to subdomains of `cdn-static-res.com`. The domain was registered 5 days ago. Your platform processes DNS logs for 500 customers.

**Question:** This looks like a coordinated attack. How do you detect it, investigate it, and build automated detection for future incidents?

**Expected Answer Points:**
- **Immediate investigation:**
  - Correlate: are all 50 hosts running the same software? Same vulnerability? Same malware family?
  - Check DNS response: what IPs does `cdn-static-res.com` resolve to? Check against threat intel
  - Analyze subdomain content: base64/hex decode the subdomain strings — what data is being exfiltrated?
  - Check timing: did all hosts start at the same time? (coordinated = automated/worm-like)
  - Cross-customer impact: which customers are affected? Same industry? Same vulnerability?
- **Response:**
  - Block domain at DNS resolver for all customers
  - Notify affected customers with IOCs
  - Collect endpoint forensics from affected hosts
- **Automated detection pipeline:**

  ```
  DNS logs → Real-time Processing (Flink)
  
  Per-domain aggregation (tumbling 1-hour window):
  - unique_querying_hosts (across all tenants)
  - entropy of subdomain portions
  - domain age (from WHOIS cache)
  - query volume per host
  
  Alert rules:
  - domain_age < 30 days AND unique_hosts > 10 AND avg_entropy > 3.5 → CRITICAL
  - unique_hosts > 3 (cross-tenant) AND regular_intervals → HIGH
  ```
- **Cross-tenant correlation:** This is unique to MDR — detecting threats that span multiple customers. Requires careful cross-tenant analytics that doesn't expose individual customer data

---

### Question 4: WAF Log Analysis
**Scenario:** Your WAF logs show a sustained attack against a customer's web application. Over 24 hours, there are 5 million requests from 10,000 unique IPs, all targeting the login endpoint with credential stuffing. The WAF is blocking most but some requests are getting through.

**Question:** How do you analyze this attack at scale, identify which credentials were successfully compromised, and prevent future attacks?

**Expected Answer Points:**
- **Analysis pipeline:**

  ```sql
  -- Identify successful credential stuffing (requests that got through)
  SELECT 
      client_ip,
      request_body_username,
      response_status,
      COUNT(*) as attempts,
      COUNT(CASE WHEN response_status = 200 THEN 1 END) as successes
  FROM waf_logs
  WHERE uri = '/api/login'
    AND date = '2024-01-15'
  GROUP BY client_ip, request_body_username, response_status
  HAVING COUNT(CASE WHEN response_status = 200 THEN 1 END) > 0;
  ```
- **Compromised accounts:** Successful logins from known-attack IPs → force password reset
- **Attack infrastructure analysis:**
  - Cluster attacking IPs by ASN, country, user-agent
  - Are they residential proxies? Cloud VPS? Botnet?
  - Check against known credential stuffing infrastructure
- **Prevention:**
  - Rate limiting per IP and per username
  - CAPTCHA after N failed attempts
  - Bot detection (behavioral analysis, device fingerprinting)
  - Credential leak checking (check passwords against known breach databases)
  - Alert pipeline: real-time monitoring for login anomalies

## Review questions

**1. Which gap needs onboarding checks?**

The dev west pair has no heartbeat. Production east has previous evidence but is stale.

**2. Why use an independent inventory?**

An exporter cannot report accounts it never discovered.

**3. What does a fresh heartbeat leave untested?**

Individual event types can still be filtered or misparsed. Reconcile counts by source and event type.
