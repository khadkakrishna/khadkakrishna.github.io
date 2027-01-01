# Week 10 — ML/AI for Cybersecurity

> **Phase 4: Machine Learning, Scale & Career Growth (Weeks 10–12)**  
> **Focus:** Apply ML techniques to security problems — classification, anomaly detection, NLP, graph analytics  
> **Daily commitment:** 2–3 hours focused study + hands-on practice

---

## Day 46 (Mon) — Machine Learning for Security Analytics

### ML Applications in Security

| Application | ML Type | Algorithm | Data |
|-------------|---------|-----------|------|
| Malware classification | Supervised | Random Forest, XGBoost, Neural Net | File features, behavior |
| Phishing detection | Supervised | NLP + classification | URL features, email content |
| Anomaly detection | Unsupervised | Isolation Forest, Autoencoder | User/host behavior |
| Alert triage | Supervised | Gradient boosting | Alert features + analyst decisions |
| Threat clustering | Unsupervised | DBSCAN, k-means | IOC features, attack patterns |
| DNS classification | Supervised | Random Forest | Domain features |

### Unique Challenges of ML in Security

| Challenge | Description | Mitigation |
|-----------|-------------|------------|
| **Adversarial inputs** | Attackers deliberately evade ML models | Adversarial training, ensemble methods |
| **Extreme class imbalance** | 1 attack in 1M events (0.0001%) | SMOTE, cost-sensitive learning, anomaly detection |
| **Concept drift** | Attack techniques evolve constantly | Regular retraining, monitoring, drift detection |
| **Explainability** | Analysts need to understand WHY an alert fired | SHAP, LIME, feature importance |
| **False positive cost** | Each FP wastes analyst time | Optimize for precision at acceptable recall |
| **Adversarial ML** | Attackers can poison training data | Data validation, anomaly detection on training data |

### Phishing URL Classifier

```python
import pandas as pd
from sklearn.ensemble import RandomForestClassifier
from sklearn.model_selection import train_test_split
from sklearn.metrics import classification_report
from urllib.parse import urlparse
import re
import math

def extract_url_features(url: str) -> dict:
    """Extract features from a URL for phishing classification"""
    parsed = urlparse(url)
    hostname = parsed.hostname or ''
    path = parsed.path or ''
    
    features = {
        # Length features
        'url_length': len(url),
        'hostname_length': len(hostname),
        'path_length': len(path),
        
        # Count features
        'dot_count': hostname.count('.'),
        'hyphen_count': hostname.count('-'),
        'digit_count': sum(c.isdigit() for c in hostname),
        'special_char_count': len(re.findall(r'[^a-zA-Z0-9.]', hostname)),
        'path_depth': path.count('/'),
        'query_param_count': url.count('&') + (1 if '?' in url else 0),
        
        # Entropy
        'hostname_entropy': shannon_entropy(hostname),
        
        # Suspicious indicators
        'has_ip_address': bool(re.match(r'\d+\.\d+\.\d+\.\d+', hostname)),
        'has_at_symbol': '@' in url,
        'has_https': parsed.scheme == 'https',
        'has_port': bool(parsed.port),
        'subdomain_count': len(hostname.split('.')) - 2,
        
        # Brand impersonation
        'contains_login': 'login' in url.lower(),
        'contains_secure': 'secure' in url.lower(),
        'contains_account': 'account' in url.lower(),
        'contains_update': 'update' in url.lower(),
        'contains_verify': 'verify' in url.lower(),
    }
    
    return features

def shannon_entropy(text: str) -> float:
    if not text:
        return 0
    from collections import Counter
    freq = Counter(text)
    length = len(text)
    return -sum((c/length) * math.log2(c/length) for c in freq.values())

# Train the model
# urls_df has columns: 'url', 'is_phishing'
features_df = pd.DataFrame([extract_url_features(url) for url in urls_df['url']])
X_train, X_test, y_train, y_test = train_test_split(
    features_df, urls_df['is_phishing'], test_size=0.2, random_state=42, stratify=urls_df['is_phishing']
)

model = RandomForestClassifier(
    n_estimators=200, 
    class_weight='balanced',  # Handle class imbalance
    random_state=42
)
model.fit(X_train, y_train)

# Evaluate
y_pred = model.predict(X_test)
print(classification_report(y_test, y_pred))

# Feature importance
importance = pd.Series(model.feature_importances_, index=features_df.columns)
print(importance.sort_values(ascending=False).head(10))
```

### Hands-on Practice
- Build a phishing URL classifier
- Extract features from URLs
- Train and evaluate a Random Forest model
- Analyze feature importance

---

## Day 47 (Tue) — Anomaly Detection at Scale

### Statistical Methods

```python
import numpy as np

class SecurityAnomalyDetector:
    """Multi-method anomaly detection for security metrics"""
    
    def z_score_detect(self, values, threshold=3):
        """Standard z-score anomaly detection"""
        mean = np.mean(values)
        std = np.std(values)
        if std == 0:
            return []
        scores = np.abs((values - mean) / std)
        return np.where(scores > threshold)[0]
    
    def mad_detect(self, values, threshold=3):
        """Median Absolute Deviation - robust to outliers"""
        median = np.median(values)
        mad = np.median(np.abs(values - median))
        if mad == 0:
            return []
        modified_z = 0.6745 * (values - median) / mad
        return np.where(np.abs(modified_z) > threshold)[0]
    
    def iqr_detect(self, values, multiplier=1.5):
        """Interquartile Range method"""
        q1 = np.percentile(values, 25)
        q3 = np.percentile(values, 75)
        iqr = q3 - q1
        lower = q1 - multiplier * iqr
        upper = q3 + multiplier * iqr
        return np.where((values < lower) | (values > upper))[0]
```

### Isolation Forest for Security

```python
from sklearn.ensemble import IsolationForest

def detect_anomalous_hosts(host_features_df):
    """
    Detect anomalous host behavior using Isolation Forest.
    Features per host: login_count, unique_ips, bytes_out, 
                       process_count, failed_logins, etc.
    """
    feature_cols = [
        'login_count', 'unique_source_ips', 'bytes_out', 
        'unique_processes', 'failed_login_ratio',
        'off_hours_activity_ratio', 'unique_destinations'
    ]
    
    model = IsolationForest(
        contamination=0.01,  # Expect 1% anomalies
        n_estimators=200,
        random_state=42
    )
    
    X = host_features_df[feature_cols].fillna(0)
    host_features_df['anomaly_score'] = model.decision_function(X)
    host_features_df['is_anomaly'] = model.predict(X) == -1
    
    # Return anomalies sorted by score (most anomalous first)
    anomalies = host_features_df[host_features_df['is_anomaly']].sort_values('anomaly_score')
    
    return anomalies
```

### Time-Series Anomaly Detection

```python
from sklearn.preprocessing import StandardScaler
import tensorflow as tf

class AutoencoderAnomalyDetector:
    """
    Autoencoder for learning normal patterns.
    High reconstruction error = anomaly.
    """
    
    def build_model(self, input_dim):
        encoder = tf.keras.Sequential([
            tf.keras.layers.Dense(64, activation='relu', input_shape=(input_dim,)),
            tf.keras.layers.Dense(32, activation='relu'),
            tf.keras.layers.Dense(16, activation='relu'),  # Bottleneck
        ])
        
        decoder = tf.keras.Sequential([
            tf.keras.layers.Dense(32, activation='relu', input_shape=(16,)),
            tf.keras.layers.Dense(64, activation='relu'),
            tf.keras.layers.Dense(input_dim, activation='sigmoid'),
        ])
        
        self.model = tf.keras.Sequential([encoder, decoder])
        self.model.compile(optimizer='adam', loss='mse')
    
    def train(self, normal_data):
        """Train only on normal behavior"""
        self.scaler = StandardScaler()
        scaled = self.scaler.fit_transform(normal_data)
        
        self.model.fit(
            scaled, scaled,
            epochs=50, batch_size=32,
            validation_split=0.1,
            verbose=0
        )
        
        # Set threshold from training reconstruction error
        reconstructed = self.model.predict(scaled)
        errors = np.mean(np.square(scaled - reconstructed), axis=1)
        self.threshold = np.percentile(errors, 99)
    
    def detect(self, new_data):
        """Detect anomalies in new data"""
        scaled = self.scaler.transform(new_data)
        reconstructed = self.model.predict(scaled)
        errors = np.mean(np.square(scaled - reconstructed), axis=1)
        
        return errors > self.threshold, errors
```

### Hands-on Practice
- Build a network traffic anomaly detection system
- Compute baselines for normal traffic patterns
- Apply multiple detection methods (z-score, Isolation Forest, autoencoder)
- Compare false positive rates across methods

---

## Day 48 (Wed) — NLP for Security

### IOC Extraction from Threat Reports

```python
import re

class IOCExtractor:
    """Extract Indicators of Compromise from unstructured text"""
    
    PATTERNS = {
        'ipv4': r'\b(?:\d{1,3}\.){3}\d{1,3}\b',
        'ipv6': r'\b(?:[0-9a-fA-F]{1,4}:){7}[0-9a-fA-F]{1,4}\b',
        'domain': r'\b(?:[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\.)+[a-zA-Z]{2,}\b',
        'url': r'https?://[^\s<>"{}|\\^`\[\]]+',
        'md5': r'\b[a-fA-F0-9]{32}\b',
        'sha1': r'\b[a-fA-F0-9]{40}\b',
        'sha256': r'\b[a-fA-F0-9]{64}\b',
        'email': r'\b[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}\b',
        'cve': r'CVE-\d{4}-\d{4,}',
        'mitre_technique': r'T\d{4}(?:\.\d{3})?',
    }
    
    # Common false positives to filter
    FP_DOMAINS = {'example.com', 'microsoft.com', 'google.com', 'github.com'}
    FP_IPS = {'127.0.0.1', '0.0.0.0', '255.255.255.255'}
    
    def extract(self, text: str) -> dict:
        """Extract all IOC types from text"""
        # Handle defanged IOCs: hxxp -> http, [.] -> .
        text = text.replace('hxxp', 'http')
        text = text.replace('[.]', '.')
        text = text.replace('[:]', ':')
        text = text.replace('[at]', '@')
        
        results = {}
        for ioc_type, pattern in self.PATTERNS.items():
            matches = set(re.findall(pattern, text))
            
            # Filter false positives
            if ioc_type == 'domain':
                matches -= self.FP_DOMAINS
            elif ioc_type == 'ipv4':
                matches -= self.FP_IPS
                matches = {ip for ip in matches 
                          if all(0 <= int(octet) <= 255 
                                for octet in ip.split('.'))}
            
            if matches:
                results[ioc_type] = sorted(matches)
        
        return results

# Usage
extractor = IOCExtractor()
report = """
The threat actor APT29 used spear-phishing to deliver malware.
C2 server: 203.0.113.50 (hxxps://evil-domain[.]com/payload)
Malware hash: a1b2c3d4e5f6a1b2c3d4e5f6a1b2c3d4e5f6a1b2c3d4e5f6a1b2c3d4e5f6a1b2
Related to CVE-2024-12345 (T1566.001)
"""
iocs = extractor.extract(report)
```

### LLM for Security Alert Summarization

```python
def generate_alert_summary(alert: dict, context_events: list) -> str:
    """
    Use LLM to generate human-readable alert summary
    for SOC analysts
    """
    prompt = f"""
    Summarize this security alert for a SOC analyst. Be concise and actionable.
    
    Alert:
    - Rule: {alert['rule_name']}
    - Severity: {alert['severity']}
    - Source: {alert['source_ip']} ({alert.get('source_hostname', 'unknown')})
    - Destination: {alert['dest_ip']}
    - User: {alert.get('user', 'N/A')}
    - Time: {alert['timestamp']}
    
    Related events (last 5):
    {format_events(context_events[:5])}
    
    Threat Intel Match: {alert.get('threat_intel', 'None')}
    
    Provide:
    1. One-sentence summary
    2. Risk assessment (Critical/High/Medium/Low) with justification
    3. Recommended next steps (2-3 bullet points)
    """
    
    # Call LLM API (OpenAI, Claude, etc.)
    response = llm_client.generate(prompt)
    return response
```

### Hands-on Practice
- Build an NLP pipeline that extracts IOCs from threat intelligence reports
- Handle defanged IOCs (hxxp, [.], etc.)
- Test against real threat reports

---

## Day 49 (Thu) — Graph Analytics for Security

### Network Communication Graph

```python
import networkx as nx

def build_network_graph(connections_df):
    """Build a network communication graph from flow data"""
    G = nx.DiGraph()
    
    for _, conn in connections_df.iterrows():
        G.add_edge(
            conn['source_ip'], 
            conn['dest_ip'],
            weight=conn['bytes_total'],
            port=conn['dest_port'],
            count=conn['connection_count']
        )
    
    return G

def detect_lateral_movement(G):
    """Find suspicious lateral movement patterns"""
    suspicious = []
    
    # Find hosts that connect to many internal hosts (scanning/spreading)
    for node in G.nodes():
        if is_internal(node):
            internal_targets = [
                t for t in G.successors(node) 
                if is_internal(t)
            ]
            if len(internal_targets) > 20:  # Threshold
                suspicious.append({
                    'source': node,
                    'target_count': len(internal_targets),
                    'type': 'potential_lateral_movement'
                })
    
    # Community detection for anomalous groups
    communities = nx.community.louvain_communities(G.to_undirected())
    # Hosts in unusual communities may indicate compromised segments
    
    return suspicious, communities

def find_attack_paths(G, external_nodes, crown_jewels):
    """Find all paths from external to critical assets"""
    attack_paths = []
    for ext in external_nodes:
        for target in crown_jewels:
            try:
                paths = list(nx.all_simple_paths(G, ext, target, cutoff=5))
                attack_paths.extend(paths)
            except nx.NetworkXNoPath:
                continue
    
    return sorted(attack_paths, key=len)  # Shortest paths first
```

### Hands-on Practice
- Build a network communication graph from flow data
- Use community detection to find anomalous communication patterns
- Find shortest attack paths from external to critical assets

---

## Day 50 (Fri) — ML Operations for Security Models

### MLOps Challenges in Security

| Challenge | Security-Specific Concern |
|-----------|--------------------------|
| **Model drift** | Attackers change TTPs → model accuracy degrades |
| **Adversarial robustness** | Attackers deliberately craft evasion inputs |
| **Retraining data** | Need labeled data from analyst decisions |
| **Monitoring** | Detect when model stops performing |
| **Feedback loops** | Analyst TP/FP decisions feed back to training |
| **A/B testing** | Can't miss real attacks while testing new models |

### Model Monitoring Pipeline

```python
class SecurityModelMonitor:
    """Monitor ML model performance for security applications"""
    
    def __init__(self, model_name):
        self.model_name = model_name
        self.metrics_store = MetricsDB()
    
    def log_prediction(self, features, prediction, confidence):
        """Log every prediction for monitoring"""
        self.metrics_store.insert({
            'model': self.model_name,
            'timestamp': datetime.utcnow(),
            'prediction': prediction,
            'confidence': confidence,
            'feature_hash': hash(tuple(features)),
        })
    
    def log_feedback(self, prediction_id, analyst_label):
        """Record analyst feedback (TP/FP/TN/FN)"""
        self.metrics_store.update(prediction_id, {
            'actual_label': analyst_label,
            'feedback_time': datetime.utcnow()
        })
    
    def check_drift(self, window_days=7):
        """Check for concept drift by comparing recent vs. historical performance"""
        recent = self.metrics_store.query(
            f"SELECT * FROM predictions WHERE timestamp > now() - interval '{window_days} days'"
        )
        historical = self.metrics_store.query(
            f"SELECT * FROM predictions WHERE timestamp BETWEEN now() - interval '60 days' AND now() - interval '{window_days} days'"
        )
        
        # Compare distributions
        recent_fp_rate = recent[recent['actual_label'] == 'FP'].count() / len(recent)
        historical_fp_rate = historical[historical['actual_label'] == 'FP'].count() / len(historical)
        
        if abs(recent_fp_rate - historical_fp_rate) > 0.1:
            return {'drift_detected': True, 'metric': 'fp_rate',
                    'recent': recent_fp_rate, 'historical': historical_fp_rate}
        
        return {'drift_detected': False}
```

### Hands-on Practice
- Deploy a security ML model with monitoring
- Implement prediction logging, feedback collection, and drift detection
- Set up alerts for model degradation

---

## Weekend — Capstone Project Start

Choose one ML-powered security analytics system to build:
1. **UEBA platform** — User behavior baselines + anomaly detection + risk scoring
2. **Network anomaly detector** — Traffic analysis + beaconing + DGA detection
3. **Automated threat intel analyzer** — NLP extraction + IOC management + matching

Begin architecture design and data collection.

---

## Choose a threshold against analyst capacity

A validation set has four labeled cases. Count the reviews required and the true findings for each threshold. This illustrates a workload decision. Estimate real rates on a later representative sample with mature labels.

```python
cases = [(0.95, 1), (0.85, 0), (0.75, 1), (0.2, 0)]
for cutoff in (0.9, 0.8, 0.7):
    alerts = [y for score, y in cases if score >= cutoff]
    print(cutoff, len(alerts), sum(alerts))
```

```text
0.9 1 1
0.8 2 1
0.7 3 2
```

## Scenario-Based Interview Questions

### Question 1: ML for Alert Triage
**Scenario:** Your SOC processes 20,000 alerts per day. Analysts spend 70% of their time on false positives. You have 2 years of analyst decisions (TP/FP labels) for each alert, along with alert features (rule name, severity, source IP, time of day, enrichment results).

**Question:** Design an ML system that automatically triages alerts, reducing analyst workload while ensuring no true positives are missed.

**Expected Answer Points:**
- **Model design:**
  - Binary classifier: predict P(true_positive | alert_features)
  - Features: rule name, severity, source IP reputation, time of day, user role, asset criticality, historical TP rate for this rule, enrichment results
  - Algorithm: Gradient Boosted Trees (XGBoost/LightGBM) — interpretable, handles mixed features
  - Class imbalance: 30% TP, 70% FP — use class weights or threshold tuning
- **Optimization target:** Optimize for HIGH RECALL (>99%) at the expense of precision. Must not miss true positives.
  - High-confidence FP predictions → auto-close
  - Medium-confidence → present to analyst with model explanation
  - Low-confidence → priority queue for analyst review
- **Deployment:**
  - Model scores every incoming alert
  - Score < 0.1 → auto-close as FP (with logging for audit)
  - Score 0.1-0.5 → low priority queue
  - Score > 0.5 → high priority queue
  - All auto-closed alerts sampled (5%) for human review (catch model errors)
- **Monitoring:**
  - Track precision/recall weekly using analyst feedback
  - Alert if recall drops below 98%
  - Retrain monthly with new analyst feedback data
- **Expected impact:** Auto-close 40-50% of FP alerts → 35% reduction in analyst workload

---

### Question 2: Adversarial ML
**Scenario:** You've deployed a ML-based malware classifier that analyzes PE file features. It works well in testing (99% accuracy). After deployment, you notice attackers are modifying their malware to include benign-looking features (padding imports, adding benign strings) to evade your classifier.

**Question:** How do you make your ML model robust against adversarial evasion? What architectural changes would you make?

**Expected Answer Points:**
- **Adversarial training:**
  - Generate adversarial examples (feature-space perturbations that flip predictions)
  - Include adversarial examples in training data
  - Train model to be robust to known evasion techniques
- **Feature engineering hardening:**
  - Use behavioral features (what the malware DOES) not just static features (what it LOOKS like)
  - Behavioral features from sandbox: network connections, file operations, registry changes
  - Harder to fake behavior than appearance
- **Ensemble approach:**
  - Multiple models with different feature sets
  - Static features model + behavioral features model + heuristic rules
  - Require consensus or use stacking
  - Harder to evade all models simultaneously
- **Model diversity:**
  - Don't rely on a single model architecture
  - Combine ML with traditional signature/YARA rules
  - ML catches novel malware; signatures catch known malware
- **Monitoring for evasion:**
  - Track confidence score distribution — if suddenly more predictions near threshold, evasion is likely
  - Track feature distribution shifts (adversarial drift)
  - Human review of all "barely benign" predictions

---

### Question 3: Anomaly Detection Tuning
**Scenario:** You deployed an Isolation Forest model for detecting anomalous user behavior (UEBA). The model generates 500 anomaly alerts per day, but 95% are false positives caused by legitimate but unusual events (IT admins working late, executives traveling internationally, batch jobs running at unusual times).

**Question:** How do you reduce false positives while maintaining detection of real insider threats?

**Expected Answer Points:**
- **Contextual features (reduce FP):**
  - Add role-based features: IT admins SHOULD have unusual access patterns → different baseline
  - Add calendar context: travel schedules, on-call rotations, maintenance windows
  - Add peer group: compare to others with same role, not global average
  - Add historical context: has this user done this before? (first-time vs. recurring)
- **Multi-model approach:**
  - Base anomaly score (Isolation Forest) × role adjustment × temporal context = final score
  - Different thresholds per user group (IT admins get higher threshold)
- **Allowlist with decay:**
  - Analyst marks FP → add to context (not permanent allowlist)
  - Context entry decays after 30 days — if it happens again, re-evaluate
- **Feedback loop:**
  - Track analyst TP/FP decisions
  - Weight features by their discriminative power for TP vs. FP
  - Regularly retrain with enriched feature set
- **Risk score vs. binary alert:**
  - Don't alert on every anomaly — calculate cumulative risk score per user
  - Multiple low-confidence anomalies over days → escalate (converging evidence)
  - Single isolated anomaly → log but don't alert

---

### Question 4: NLP for Threat Intel
**Scenario:** Your threat intel team reads 50+ reports per week from various sources (vendor blogs, government advisories, Twitter/X). They manually extract IOCs and update the SIEM. This process is slow and error-prone.

**Question:** Build an automated NLP pipeline that processes threat reports and extracts actionable intelligence.

**Expected Answer Points:**
- **Pipeline:**

  ```
  Report Sources ──► Fetcher ──► Preprocessor ──► IOC Extractor ──► Relationship Extractor ──► Output
  (RSS, APIs,         (scrape)    (clean HTML,    (regex + NER)     (NLP: which IOC          (STIX,
   email)                         normalize)                         relates to which          SIEM,
                                                                     threat actor?)            API)
  ```
- **IOC extraction:** Regex patterns + NER model for context
  - Handle defanged IOCs: `hxxp`, `[.]`, `[:]`
  - Validate extracted IOCs (valid IP range, valid domain format)
  - Deduplicate against existing IOC database
- **Relationship extraction:**
  - NER: identify threat actor names, malware families, CVEs
  - Relation extraction: "APT29 uses Cobalt Strike via CVE-2024-XXXX"
  - Map to MITRE ATT&CK techniques mentioned in the report
- **Confidence scoring:**
  - Source reputation (government advisory > random blog)
  - Specificity (specific IOCs > general TTPs)
  - Recency (today's report > last month's)
- **Output:**
  - STIX bundle for automated consumption
  - Human-readable summary for analysts
  - Automatic SIEM rule suggestions based on extracted TTPs

## Review questions

**1. What does the second review buy here?**

It adds one false positive. The third review recovers the second labeled case.

**2. How could labels bias this result?**

If only alerts are reviewed, missed cases are underrepresented. Audit an independent sample.

**3. When should a threshold be reconsidered?**

Watch volume, delayed precision and missed cases by source after data or policy changes.
