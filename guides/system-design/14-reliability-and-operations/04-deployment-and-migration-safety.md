# Deployment and Migration Safety

> **TLDR:** Deployment and migration safety encompasses the practices -- canary deployments, feature flags, blue-green rollouts, and progressive delivery -- that reduce the blast radius of releasing new code or shifting traffic between systems.

## Description

- Deployment and migration safety is about shipping changes to production without taking down your service.
- In the early days of software, deployments were rare, high-ceremony events with scheduled downtime windows. Modern continuous delivery demands that teams deploy dozens or hundreds of times per day, which is only sustainable if each deployment carries minimal risk and can be quickly reversed.
- The fundamental principle is to decouple deployment (putting code on servers) from release (exposing features to users). Code can be deployed to production but remain dark -- not serving user traffic -- until explicitly enabled.
- This separation enables testing in the production environment, gradual rollout to increasing percentages of users, and instant rollback by toggling a flag rather than deploying old code.
- Canary deployments route a small percentage of traffic to the new version while monitoring key service-level indicators. If metrics degrade, the canary is automatically rolled back; if metrics remain healthy after a bake period, the new version is promoted to all traffic.
- Blue-green deployments maintain two identical environments and switch traffic atomically, so rollback is an instant swap rather than a gradual drain.
- Progressive delivery combines these techniques with automated analysis, creating a deployment pipeline that promotes or rolls back without human intervention. The pipeline runs canary analysis, checks feature flag metrics, and gates promotion on statistical significance.
- For critical systems, dark launches send real production traffic to new code paths without exposing results to users, validating correctness and performance under realistic load.
- Backward compatibility is the unsung hero of safe deployments. During any rollout window, old and new code versions coexist -- APIs must accept both old and new request shapes, database schemas must be compatible with both versions, and messages in queues must be parseable by both old and new consumers.
- Without this discipline, even the best canary process cannot prevent subtle data corruption.

## Types / Categories

- **Canary Deployment**: Routes a small traffic percentage to the new version, monitors metrics, and promotes or rolls back based on observed behavior.
- **Blue-Green Deployment**: Maintains two identical environments and switches all traffic atomically, enabling instant rollback.
- **Rolling Deployment**: Gradually replaces old instances with new ones across the fleet, balancing speed with risk.
- **Feature Flag Release**: Decouples code deployment from feature release using runtime toggles, enabling per-user or per-cohort rollout.
- **Dark Launch**: Sends production traffic to new code paths without exposing results to users, validating behavior under real load.
- **Shadow Deployment**: Duplicates requests to a new version running in parallel, comparing outputs without affecting users.

## Key Concepts

- **Canary deployments**: Routing a small percentage of traffic to the new version, monitoring key SLIs, and promoting only if metrics stay healthy. The canary percentage typically starts at 1-5% and increases through stages (10%, 25%, 50%, 100%) with bake periods at each stage. Automated canary analysis compares the canary's metrics against the baseline using statistical tests.

- **Blue-green deployments**: Maintaining two identical environments and switching traffic atomically, so rollback is an instant swap. The idle environment can be used for pre-production validation with real infrastructure. The main challenge is ensuring database schema compatibility between the two environments during the transition.

- **Feature flags**: Decoupling code deployment from feature release by gating new behavior behind runtime toggles, enabling gradual rollout and instant kill-switches. Flags can target specific users, percentages, or cohorts. They also create technical debt if not cleaned up -- teams should treat flag removal as part of the feature launch process.

- **Progressive delivery**: Combining canaries, feature flags, and automated analysis to create a pipeline that promotes or rolls back without human intervention. Tools like Argo Rollouts, Flagger, and LaunchDarkly automate the progression through rollout stages, reducing human toil while maintaining safety.

- **Backward compatibility**: Ensuring new code can coexist with old code during the rollout window -- e.g., APIs accept both old and new request shapes. This applies to API contracts, database schemas, message formats, and configuration files. Breaking backward compatibility during a rolling deployment can cause errors for requests that hit old and new versions in different parts of the call chain.

- **Dark launches**: Sending real production traffic to new code paths without exposing results to users, to validate correctness and performance under load. Dark launches are particularly valuable for database migrations and backend rewrites where correctness under realistic traffic patterns is impossible to verify with synthetic tests alone.

## Diagram

A canary rollout shifts traffic in stages, runs automated analysis at each bake period, and rolls back immediately if the canary's SLIs degrade.

```mermaid
flowchart TD
    D["Deploy new version (dark)"] --> C1["Canary 5% traffic"]
    C1 --> A1{"Canary vs baseline: errors, p99 latency"}
    A1 -->|"healthy"| C2["25% traffic"]
    C2 --> A2{"Analysis passes?"}
    A2 -->|"healthy"| C3["50% traffic"]
    C3 --> A3{"Analysis passes?"}
    A3 -->|"healthy"| P["Promote to 100%"]
    A1 -->|"degraded"| RB["Automatic rollback to stable"]
    A2 -->|"degraded"| RB
    A3 -->|"degraded"| RB
    P --> CL["Remove feature flag and old version"]
```

## Sample Code

This Argo Rollouts manifest defines a staged canary with bake pauses and an automated analysis that aborts the rollout on a high error ratio.

```yaml
apiVersion: argoproj.io/v1alpha1
kind: Rollout
metadata:
  name: checkout
spec:
  replicas: 10
  selector:
    matchLabels: { app: checkout }
  template:
    metadata:
      labels: { app: checkout }
    spec:
      containers:
        - name: checkout
          image: registry.example.com/checkout:v2.4.0
  strategy:
    canary:
      steps:
        - setWeight: 5
        - pause: { duration: 10m }      # bake period at 5%
        - analysis:
            templates: [{ templateName: error-ratio }]
        - setWeight: 25
        - pause: { duration: 10m }
        - setWeight: 50
        - pause: { duration: 10m }
---
apiVersion: argoproj.io/v1alpha1
kind: AnalysisTemplate
metadata:
  name: error-ratio
spec:
  metrics:
    - name: http-5xx-ratio
      interval: 1m
      count: 5
      failureLimit: 1                   # one bad sample aborts and rolls back
      successCondition: result[0] < 0.01
      provider:
        prometheus:
          address: http://prometheus.monitoring:9090
          query: |
            sum(rate(http_requests_total{app="checkout",code=~"5.."}[2m]))
            / sum(rate(http_requests_total{app="checkout"}[2m]))
```

## Find a canary regression hidden by traffic mix

A canary handles one percent of traffic. A high failure rate there can barely move the fleet average. Compare the same operation and population in each release cohort before expanding.

```python
stable = (99, 99000)
canary = (20, 1000)
for bad, n in [stable, canary]:
    print(bad / n)
print((99 + 20) / 100000)
```

```text
0.001
0.02
0.00119
```

## Common Interview Questions

- How would you design a deployment pipeline for a service that handles payment transactions, where any bug could result in financial loss?
- What are the tradeoffs between canary and blue-green deployments? When would you choose one over the other?
- How do you handle database schema changes during a rolling deployment where old and new code versions coexist?
- Describe how you would implement and manage feature flags at scale without accumulating technical debt.
- What happens if your canary analysis produces a false negative (fails to detect a real problem)? How do you mitigate this risk?

## Real-World Examples

- **Netflix**: Pioneered progressive delivery with their Spinnaker deployment platform, which automates canary analysis, traffic shifting, and rollback across multiple cloud regions simultaneously.
- **Facebook/Meta**: Uses a "dark launch" strategy extensively, routing production traffic to new backend systems for weeks before exposing them to users, enabling validation at scale.
- **Google**: Employs a multi-stage rollout process where changes progress through small canary cells, regional deployments, and global rollout, with automated analysis gates at each stage.

## Review questions

**1. How much worse is the canary?**

Its error rate is 2% versus 0.1% for the stable build, a twentyfold difference.

**2. Why compare cohort composition?**

A region or endpoint with naturally higher failure rates can confound release comparisons. Match traffic before attributing cause.

## Useful Links

- [Google SRE Book -- Chapter 8: Release Engineering](https://sre.google/sre-book/release-engineering/)
- [Martin Fowler -- Canary Release](https://martinfowler.com/bliki/CanaryRelease.html)
- [Martin Fowler -- Blue Green Deployment](https://martinfowler.com/bliki/BlueGreenDeployment.html)
- [Martin Fowler -- Feature Toggles](https://martinfowler.com/articles/feature-toggles.html)
- [Charity Majors -- Deploy vs. Release (Blog)](https://charity.wtf/2018/08/19/shipping-software-should-not-be-scary/)
