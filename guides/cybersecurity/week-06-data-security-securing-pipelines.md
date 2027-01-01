# Week 6 — Data Security & Securing Data Pipelines

> **Phase 2: Data Engineering in Cybersecurity (Weeks 4–6)**  
> **Focus:** Secure your own data infrastructure — encryption, access control, pipeline security, privacy, and secure development  
> **Daily commitment:** 2–3 hours focused study + hands-on practice

---

## Day 26 (Mon) — Encryption Fundamentals for Data Engineers

### Encryption Types

#### Symmetric Encryption (Same key for encrypt/decrypt)
| Algorithm | Key Size | Speed | Use Case |
|-----------|----------|-------|----------|
| **AES-256-GCM** | 256 bits | Fast | Data at rest, TLS, database encryption |
| **ChaCha20-Poly1305** | 256 bits | Fast | Mobile, TLS alternative |

#### Asymmetric Encryption (Public/private key pair)
| Algorithm | Key Size | Speed | Use Case |
|-----------|----------|-------|----------|
| **RSA** | 2048-4096 bits | Slow | Key exchange, digital signatures |
| **ECC** | 256-384 bits | Medium | TLS certificates, key agreement |
| **Ed25519** | 256 bits | Fast | Digital signatures, SSH keys |

#### Hashing (One-way, no decryption)
| Algorithm | Output | Use Case |
|-----------|--------|----------|
| **SHA-256** | 256 bits | File integrity, log verification |
| **SHA-3** | Variable | Next-gen integrity verification |
| **bcrypt** | 184 bits | Password hashing (salted, slow) |
| **argon2** | Variable | Password hashing (memory-hard) |

### Encryption Levels for Data at Rest

```
┌────────────────────────────────────────────────────┐
│                Encryption Levels                    │
│                                                    │
│  Full-Disk Encryption                              │
│  └── Server-Side Encryption (SSE)                  │
│      └── File/Object-Level Encryption              │
│          └── Column-Level Encryption               │
│              └── Field-Level Encryption             │
│                                                    │
│  ◄── Easier to manage    Harder to manage ──►      │
│  ◄── Less granular       More granular    ──►      │
│  ◄── Less secure         More secure      ──►      │
└────────────────────────────────────────────────────┘
```

### Envelope Encryption (How KMS Works)

```
                    AWS KMS
                       │
                       ▼
              ┌────────────────┐
              │  Master Key    │  (Never leaves KMS)
              │  (CMK/KMS Key) │
              └───────┬────────┘
                      │ Encrypts
                      ▼
              ┌────────────────┐
              │  Data Key      │  (Generated per object/batch)
              │  (plaintext)   │──── Encrypts your data
              └───────┬────────┘
                      │
                      ▼
              ┌────────────────┐
              │  Encrypted     │  (Stored alongside encrypted data)
              │  Data Key      │
              └────────────────┘
```

### Field-Level Encryption in Pipelines

```python
from cryptography.fernet import Fernet
import boto3
import base64

class FieldEncryptor:
    """Encrypt sensitive fields in security events"""
    
    def __init__(self, kms_key_id):
        self.kms = boto3.client('kms')
        self.key_id = kms_key_id
        self._data_key = None
    
    def _get_data_key(self):
        """Generate a data key using KMS (envelope encryption)"""
        response = self.kms.generate_data_key(
            KeyId=self.key_id,
            KeySpec='AES_256'
        )
        return {
            'plaintext': base64.urlsafe_b64encode(response['Plaintext']),
            'encrypted': base64.b64encode(response['CiphertextBlob']).decode()
        }
    
    def encrypt_event(self, event: dict, sensitive_fields: list) -> dict:
        """Encrypt specific fields while keeping structure intact"""
        if not self._data_key:
            self._data_key = self._get_data_key()
        
        f = Fernet(self._data_key['plaintext'])
        encrypted_event = event.copy()
        
        for field in sensitive_fields:
            if field in encrypted_event and encrypted_event[field]:
                value = str(encrypted_event[field]).encode()
                encrypted_event[field] = f.encrypt(value).decode()
        
        # Store encrypted data key with the event for decryption
        encrypted_event['_encryption'] = {
            'encrypted_data_key': self._data_key['encrypted'],
            'encrypted_fields': sensitive_fields
        }
        
        return encrypted_event

# Usage
encryptor = FieldEncryptor('alias/security-data-key')
event = {
    'timestamp': '2024-01-15T10:30:00Z',
    'user': 'jsmith',
    'source_ip': '10.0.1.50',
    'email': 'john.smith@company.com',  # PII - encrypt
    'ssn': '123-45-6789',              # PII - encrypt
    'action': 'login',
    'outcome': 'success'
}

encrypted = encryptor.encrypt_event(event, sensitive_fields=['email', 'ssn'])
```

### Hands-on Practice
- Implement field-level encryption in a data pipeline
- Encrypt PII fields (email, name, SSN) while keeping non-sensitive fields queryable
- Use AWS KMS or HashiCorp Vault for key management
- Verify that encrypted data can be decrypted by authorized services

---

## Day 27 (Tue) — Data Access Control & Identity Management

### Access Control Models

| Model | Description | Best For |
|-------|-------------|----------|
| **RBAC** | Permissions assigned to roles, roles assigned to users | Most organizations |
| **ABAC** | Permissions based on attributes (department, clearance, time) | Complex policies |
| **PBAC** | Permissions defined by policies (OPA/Rego) | Cloud-native, dynamic |

### Row-Level Security (RLS)

```sql
-- PostgreSQL: Create policy so each tenant only sees their data
CREATE POLICY tenant_isolation ON security_events
    USING (tenant_id = current_setting('app.current_tenant'));

-- Snowflake: Row Access Policy
CREATE ROW ACCESS POLICY tenant_policy AS (tenant_id VARCHAR)
    RETURNS BOOLEAN ->
    tenant_id = CURRENT_ROLE();

-- Application layer: Always inject tenant filter
class SecureQuery:
    def execute(self, sql: str, tenant_id: str):
        # Wrap query with mandatory tenant filter
        safe_sql = f"""
        SELECT * FROM ({sql}) sub
        WHERE tenant_id = %(tenant_id)s
        """
        return self.db.execute(safe_sql, {'tenant_id': tenant_id})
```

### Column-Level Security & Data Masking

```sql
-- Snowflake: Dynamic Data Masking
CREATE MASKING POLICY mask_email AS (val STRING) 
    RETURNS STRING ->
    CASE
        WHEN CURRENT_ROLE() IN ('SECURITY_ADMIN', 'INCIDENT_RESPONDER')
            THEN val
        ELSE REGEXP_REPLACE(val, '.+@', '***@')
    END;

ALTER TABLE security_events 
    MODIFY COLUMN email SET MASKING POLICY mask_email;

-- Result for regular users: ***@company.com
-- Result for incident responders: john.smith@company.com
```

### Secrets Management in Pipelines

**NEVER DO THIS:**
```python
# ❌ TERRIBLE - hardcoded credentials
db_password = "SuperSecret123!"
aws_key = "AKIAIOSFODNN7EXAMPLE"
```

**DO THIS:**
```python
# ✅ Use secrets manager
import boto3

def get_secret(secret_name: str) -> str:
    client = boto3.client('secretsmanager')
    response = client.get_secret_value(SecretId=secret_name)
    return response['SecretString']

# Or environment variables (for containers)
import os
db_password = os.environ['DB_PASSWORD']  # Injected by orchestrator
```

### Hands-on Practice
- Implement row-level security in PostgreSQL or Snowflake
- Ensure tenant A cannot see tenant B's data
- Test with different roles and verify isolation
- Implement column masking for PII fields

---

## Day 28 (Wed) — Securing Data Pipelines

### Pipeline Security Threat Model (STRIDE)

| Threat | Example | Mitigation |
|--------|---------|------------|
| **Spoofing** | Fake log source sending malicious events | Mutual TLS, source authentication |
| **Tampering** | Modifying events in transit | Digital signatures, hash verification |
| **Repudiation** | Denying an action was performed | Immutable audit logs |
| **Information Disclosure** | Leaking data from pipeline | Encryption at rest/transit, access control |
| **Denial of Service** | Overwhelming pipeline with data | Rate limiting, backpressure |
| **Elevation of Privilege** | Service account with excessive permissions | Least privilege, separate accounts |

### Log Injection Attacks

**Problem:** Attackers can inject fake log entries through user-controlled input.

```
# Attacker sends HTTP request with crafted user-agent:
User-Agent: Mozilla/5.0\n192.168.1.1 - admin [15/Jan/2024] "GET /admin" 200

# This creates a fake log entry that looks like admin access!
```

**Prevention:**
```python
def sanitize_log_input(value: str) -> str:
    """Remove characters that could inject log entries"""
    # Remove newlines, carriage returns, null bytes
    sanitized = value.replace('\n', '\\n')
    sanitized = sanitized.replace('\r', '\\r')
    sanitized = sanitized.replace('\x00', '')
    # Limit length
    return sanitized[:1024]
```

### Container Security for Pipeline Workloads

| Layer | Security Control |
|-------|-----------------|
| **Image** | Scan for vulnerabilities (Trivy, Grype), use minimal base images (distroless) |
| **Registry** | Private registry, signed images, no `latest` tag |
| **Runtime** | Non-root user, read-only filesystem, no privileged mode |
| **Network** | Network policies (deny all, allow specific), service mesh |
| **Secrets** | Mounted from secrets manager, not environment variables |
| **Resources** | CPU/memory limits (prevent resource abuse) |

```dockerfile
# ✅ Secure Dockerfile for pipeline worker
FROM python:3.11-slim AS builder
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

FROM gcr.io/distroless/python3-debian12
COPY --from=builder /usr/local/lib/python3.11/site-packages /usr/local/lib/python3.11/site-packages
COPY app/ /app/
USER nonroot:nonroot
ENTRYPOINT ["python", "/app/main.py"]
```

### Supply Chain Security
- **SBOM (Software Bill of Materials):** Track all dependencies
- **Dependency scanning:** Snyk, Dependabot, pip-audit
- **Lock files:** Pin exact versions (requirements.txt with hashes)
- **Private mirrors:** Don't pull directly from public repositories in production

### Hands-on Practice
- Audit a sample data pipeline for security vulnerabilities
- Fix at least 5 issues (hardcoded secrets, missing encryption, excessive permissions, etc.)

---

## Day 29 (Thu) — Data Privacy & Anonymization

### PII/PHI Detection in Security Logs

Security logs often accidentally contain sensitive data:
```
# PII in log messages:
"User john.smith@company.com logged in from 192.168.1.50"
"Query executed: SELECT * FROM customers WHERE ssn = '123-45-6789'"
"Failed login for credit card ending in 4242"
```

### PII Detection Pipeline

```python
import re

PII_PATTERNS = {
    'email': r'[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}',
    'ssn': r'\b\d{3}-\d{2}-\d{4}\b',
    'credit_card': r'\b\d{4}[-\s]?\d{4}[-\s]?\d{4}[-\s]?\d{4}\b',
    'ip_address': r'\b\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}\b',
    'phone': r'\b\d{3}[-.]?\d{3}[-.]?\d{4}\b',
}

def detect_and_mask_pii(text: str) -> tuple:
    """Detect PII and return masked version"""
    findings = []
    masked = text
    for pii_type, pattern in PII_PATTERNS.items():
        matches = re.findall(pattern, text)
        for match in matches:
            findings.append({'type': pii_type, 'value': match})
            if pii_type == 'email':
                masked = masked.replace(match, '***@' + match.split('@')[1])
            elif pii_type == 'ssn':
                masked = masked.replace(match, 'XXX-XX-' + match[-4:])
            elif pii_type == 'credit_card':
                masked = masked.replace(match, 'XXXX-XXXX-XXXX-' + match[-4:])
    return masked, findings
```

### Anonymization Techniques

| Technique | Description | Reversible? |
|-----------|-------------|-------------|
| **Masking** | Replace with fixed pattern (XXX-XX-1234) | No |
| **Tokenization** | Replace with random token, keep mapping | Yes (with mapping) |
| **Hashing** | SHA-256 the value | No (but vulnerable to rainbow tables) |
| **Generalization** | Reduce precision (age → age range) | No |
| **Pseudonymization** | Replace with consistent pseudonym | Yes (with mapping) |
| **Differential Privacy** | Add noise to aggregate results | No |

### Hands-on Practice
- Build a PII detection and masking pipeline
- Scan ingested logs for email, SSN, credit card numbers
- Mask or tokenize detected PII before storage
- Maintain a tokenization mapping for authorized decryption

---

## Day 30 (Fri) — Secure Development Practices for Data Engineers

### OWASP Top 10 for Data Pipelines

| # | Risk | Pipeline Example | Prevention |
|---|------|------------------|------------|
| 1 | Injection | SQL injection in log queries | Parameterized queries |
| 2 | Broken Authentication | Weak API keys for pipeline services | Strong auth, MFA, rotation |
| 3 | Sensitive Data Exposure | PII in log files, unencrypted storage | Encryption, masking |
| 4 | Broken Access Control | Over-privileged service accounts | Least privilege, RBAC |
| 5 | Security Misconfiguration | Public S3 buckets, default passwords | IaC scanning, hardening |

### Secure CI/CD Pipeline

```
Code Commit
    │
    ▼
┌──────────────┐
│ Pre-commit   │ → Secrets scanning (detect-secrets)
│ Hooks        │ → Linting
└──────┬───────┘
       │
       ▼
┌──────────────┐
│ SAST         │ → Static analysis (Bandit for Python, Semgrep)
│              │ → Find vulnerabilities in code
└──────┬───────┘
       │
       ▼
┌──────────────┐
│ SCA          │ → Dependency scanning (Safety, pip-audit)
│              │ → Check for vulnerable packages
└──────┬───────┘
       │
       ▼
┌──────────────┐
│ Container    │ → Image scanning (Trivy)
│ Scan         │ → Check base image vulnerabilities
└──────┬───────┘
       │
       ▼
┌──────────────┐
│ IaC Scan     │ → Terraform scanning (Checkov, tfsec)
│              │ → Check cloud misconfigurations
└──────┬───────┘
       │
       ▼
┌──────────────┐
│ Deploy       │ → Signed artifacts only
│              │ → Separate prod credentials
└──────────────┘
```

### Hands-on Practice
- Set up a secure CI/CD pipeline for a data project
- Include: SAST (Bandit), dependency scanning (Safety), secrets detection (detect-secrets)
- Fix all identified vulnerabilities

---

## Weekend — Review & Mini-Project

### Security Audit Your Own Pipeline
1. Perform a security audit of one of your data pipelines
2. Create a threat model document (STRIDE analysis)
3. Implement fixes for all identified vulnerabilities
4. Document a "Data Pipeline Security Checklist"

---

## Keep operational logs deliberately small

An ingestion failure needs a traceable record without copying the full payload. Project approved fields at the logging boundary and test with an unexpected nested field. See the [OWASP logging guidance](https://cheatsheetseries.owasp.org/cheatsheets/Logging_Cheat_Sheet.html).

```python
event = {"batch": 8, "status": "rejected", "detail": {"email": "example"}}
safe = {k: event[k] for k in ("batch", "status")}
assert "detail" not in safe
print(safe)
```

```text
{'batch': 8, 'status': 'rejected'}
```

## Scenario-Based Interview Questions

### Question 1: Encryption Strategy
**Scenario:** You're building a data pipeline that processes healthcare data (HIPAA-regulated). The data flows from hospital systems → your cloud platform → analytics dashboard. Some fields contain PHI (patient names, diagnoses, SSNs), while other fields are non-sensitive metadata.

**Question:** Design the encryption strategy for this pipeline. Where do you encrypt, what algorithm, and how do you manage keys?

**Expected Answer Points:**
- **In transit:** TLS 1.3 for all connections (hospital → cloud, between services, cloud → dashboard). Mutual TLS for service-to-service
- **At rest:**
  - S3 server-side encryption (SSE-KMS) with customer-managed key for all data
  - Field-level encryption for PHI fields (patient name, diagnosis, SSN) using AES-256-GCM
  - Non-PHI fields encrypted at storage level only (server-side)
- **Key management:**
  - AWS KMS with separate keys per data classification level
  - Envelope encryption: KMS master key encrypts data keys
  - Key rotation: annual for master keys, per-batch for data keys
  - Access to PHI decryption key limited to authorized roles only
- **Query pattern:**
  - Non-PHI queries work normally (storage-level encryption is transparent)
  - PHI queries require field-level decryption → only authorized roles can execute
  - Dashboard shows masked PHI by default, decrypt-on-demand with audit logging
- **Audit:** Log every decryption request, key usage, and access to PHI

---

### Question 2: Data Breach Response
**Scenario:** You discover that a misconfigured S3 bucket has been publicly accessible for 2 weeks. The bucket contains normalized security logs from 50 customers, including source IPs, usernames, and some email addresses embedded in log messages.

**Question:** What immediate actions do you take? How do you assess the impact, and what data engineering changes would prevent this from happening again?

**Expected Answer Points:**
- **Immediate (first hour):**
  1. Restrict the bucket policy immediately (block public access)
  2. Enable S3 access logging (if not already) to determine who accessed the data
  3. Notify security team and management (incident response activation)
  4. Preserve evidence: snapshot current bucket policy, access logs
- **Assessment (hours 1-24):**
  - Analyze S3 access logs and CloudTrail for `GetObject` requests from external IPs
  - Determine: which files were accessed, by whom (IP/user-agent), how much data
  - Classify exposed data: tenant_ids, IPs, usernames, email addresses
  - Determine breach notification requirements per regulation (GDPR: 72 hours)
- **Notification:**
  - Notify affected customers with specifics of what was exposed
  - File regulatory notifications as required
- **Prevention (data engineering changes):**
  1. **S3 Block Public Access** at the account level (not just bucket)
  2. **AWS Config rule** alerting on any public bucket creation
  3. **Terraform policy** (OPA/Sentinel) preventing public bucket configurations
  4. **Field-level encryption** for PII in logs — even if bucket is exposed, data is encrypted
  5. **Automated scanning** (Prowler, ScoutSuite) checking for misconfigurations daily
  6. **VPC endpoint** for S3 — data never traverses public internet

---

### Question 3: Secrets Management
**Scenario:** During a code review, you discover that a data pipeline has database credentials hardcoded in a Python script that's been committed to a private GitHub repository. The credentials have been in the repository for 6 months.

**Question:** What do you do immediately, and how do you prevent this systemically?

**Expected Answer Points:**
- **Immediate response:**
  1. **Rotate the credentials NOW** — assume they're compromised
  2. Check database audit logs for unauthorized access using those credentials
  3. Check GitHub audit log for who cloned/accessed the repository
  4. Do NOT just delete the file — it's in git history. The secret is already exposed
  5. Use `git filter-branch` or BFG Repo Cleaner to remove from history (with team coordination)
- **Systemic prevention:**
  1. **Pre-commit hooks:** Install `detect-secrets` or `gitleaks` as pre-commit hook — blocks commits with secrets
  2. **CI/CD scanning:** Add secrets scanning to CI pipeline (GitHub Advanced Security, GitGuardian)
  3. **Secrets manager:** Migrate all credentials to AWS Secrets Manager / HashiCorp Vault
  4. **Environment injection:** Pipeline orchestrator (Airflow, Kubernetes) injects secrets at runtime
  5. **Short-lived credentials:** Use IAM roles and temporary credentials instead of long-lived passwords
  6. **Developer training:** Educate team on secrets handling best practices
  7. **Repository scanning:** Regular automated scans of all repositories for leaked secrets

---

### Question 4: Multi-Tenant Data Privacy
**Scenario:** A customer (Tenant A) requests a copy of all their data for a regulatory audit. Another customer (Tenant B) requests deletion of all their data under GDPR. Both requests arrive on the same day.

**Question:** How does your pipeline architecture support both requests efficiently? What are the risks?

**Expected Answer Points:**
- **Tenant A — Data Export:**
  - Query all data where `tenant_id = 'A'` across all storage tiers
  - Use partition pruning (data partitioned by tenant_id) → efficient scan
  - Export to encrypted format (encrypted Parquet or encrypted ZIP)
  - Transfer via secure channel (pre-signed S3 URL, not email)
  - Log the export request and all data accessed
  - Verify export completeness (row counts match)
- **Tenant B — Data Deletion:**
  - Identify all data locations: hot (Elasticsearch), warm (Parquet/S3), cold (Glacier), backups
  - Delete from hot tier: Elasticsearch delete-by-query where tenant_id = 'B'
  - Delete from warm/cold: Delete Parquet files in tenant B's partition
  - Delete from backups: This is the hard part — may need to rewrite backup sets
  - Verify deletion: query all tiers to confirm zero results for tenant B
  - Document deletion with certificate of destruction
  - **Risk:** Parquet files may contain data from multiple tenants if not partitioned by tenant
  - **Risk:** Backup deletion may be impractical — document retention policy as GDPR exception
- **Architecture that enables this:**
  - Partition by tenant_id FIRST — enables efficient export AND deletion
  - Separate encryption keys per tenant — can crypto-shred by destroying the key
  - Data catalog tracking all storage locations per tenant

---

### Question 5: Pipeline Security Audit
**Scenario:** You're asked to perform a security review of an existing data pipeline. The pipeline: reads from Kafka, processes with Spark on Kubernetes, writes to S3 and Elasticsearch. It was built quickly and has never been audited.

**Question:** What's your audit checklist? Walk through each component and identify potential vulnerabilities.

**Expected Answer Points:**
- **Kafka:**
  - [ ] Is authentication enabled? (SASL/SCRAM or mTLS, not PLAINTEXT)
  - [ ] Is authorization configured? (ACLs — can any consumer read any topic?)
  - [ ] Is encryption in transit enabled? (SSL/TLS)
  - [ ] Are topics overly permissive? (broad consumer access)
  - [ ] Is the Kafka admin port exposed?
- **Spark on Kubernetes:**
  - [ ] Are pods running as non-root?
  - [ ] Are container images scanned for vulnerabilities?
  - [ ] Is the Spark UI exposed externally? (contains job details, data samples)
  - [ ] Are Kubernetes RBAC policies configured? (pod service accounts)
  - [ ] Are network policies restricting pod-to-pod communication?
  - [ ] Are secrets mounted from Kubernetes secrets/vault (not environment variables)?
- **S3:**
  - [ ] Is public access blocked at the account level?
  - [ ] Is server-side encryption enabled?
  - [ ] Are bucket policies least-privilege?
  - [ ] Is versioning enabled? (detect/recover from deletions)
  - [ ] Are S3 access logs enabled?
  - [ ] Is the IAM role for write access scoped to specific buckets/prefixes?
- **Elasticsearch:**
  - [ ] Is authentication enabled? (X-Pack security, not open)
  - [ ] Is TLS enabled for transport and HTTP layers?
  - [ ] Are index-level permissions configured?
  - [ ] Is the cluster exposed to the internet?
  - [ ] Are snapshots encrypted?
- **Application code:**
  - [ ] Are there hardcoded credentials?
  - [ ] Is input validated (log injection prevention)?
  - [ ] Are dependencies up-to-date? (CVE checking)
  - [ ] Are error messages leaking sensitive information?
  - [ ] Is logging configured appropriately? (not logging sensitive data)

## Review questions

**1. Why validate allowed values as well as keys?**

An arbitrary status string could contain raw input. Use a bounded enumeration and typed identifiers.

**2. Where can the payload still appear?**

Check exception handlers, dead-letter paths and exporter defaults with synthetic fixtures.

**3. How do responders investigate?**

Use the batch ID to request authorized access to the protected source under the retention policy.
