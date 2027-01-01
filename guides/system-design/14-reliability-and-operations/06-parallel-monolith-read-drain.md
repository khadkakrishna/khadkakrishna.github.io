# Parallel Monolith Read Drain

> **TLDR:** Parallel monolith read drain is a migration strategy for gradually moving read traffic from a monolithic application to a new service by running both in parallel, comparing outputs, and ramping traffic as confidence grows.

## Description

- When organizations decide to break apart a monolith into microservices, the highest-risk moment is the cutover -- the point where real traffic shifts from the old system to the new one.
- A big-bang cutover, where all traffic switches at once, is a recipe for disaster: any bug in the new service immediately affects every user. Parallel monolith read drain eliminates this risk by making the migration gradual, observable, and reversible.
- The strategy follows the strangler fig pattern: rather than rewriting the monolith all at once, you build the new service alongside it and incrementally redirect traffic.
- For read-heavy workloads, the migration starts by sending copies of production read requests to the new service as "shadow traffic" without affecting users. The responses from both systems are compared to identify discrepancies. Only after the new service demonstrates equivalence does real user traffic begin shifting.
- Traffic splitting is controlled by a proxy or load balancer that routes a configurable percentage of reads to the new service. The percentage starts small -- perhaps 1% -- and increases as the team gains confidence through metric parity on latency, error rate, and correctness.
- Circuit breakers protect users: if the new service degrades, traffic automatically routes back to the monolith. This approach means the migration can proceed over weeks or months without any user-visible impact.
- The comparison and reconciliation phase is where most bugs in the new service are discovered. Discrepancies between old and new responses are logged, triaged, and fixed.
- Some differences are expected (e.g., different JSON field ordering) and must be filtered out, while others reveal genuine logic bugs or data inconsistencies that must be resolved before the traffic percentage increases. This phase often takes longer than expected but is where the real value of the parallel approach is realized.

## When to Use / When to Avoid

- **Use** when decomposing a monolith into microservices for read-heavy workloads where correctness can be verified by comparing outputs.
- **Use** when the migration must happen without downtime and with zero risk to the user experience.
- **Use** when the team needs weeks or months to build confidence in the new service before fully committing.
- **Avoid** when the workload is write-heavy, since dual writes are significantly more complex than shadow reads.
- **Avoid** when the old and new systems have fundamentally different data models that make response comparison impractical.
- **Avoid** for simple, low-risk migrations where the overhead of parallel running is not justified.

## Key Concepts

- **Strangler fig pattern**: Incrementally replacing parts of a monolith by routing specific requests to the new service, letting the old code "wither" over time. The pattern is named after strangler fig trees that grow around a host tree, eventually replacing it entirely. It is the safest approach to large-scale system decomposition because it never requires a big-bang cutover.

- **Shadow traffic / dark reads**: Sending copies of production read requests to the new service and comparing responses, without affecting users. Shadow traffic reveals real-world bugs that synthetic tests miss -- edge cases in data, unexpected query patterns, and performance under actual load distribution. The new service processes the requests but its responses are discarded or logged, not returned to users.

- **Traffic splitting**: Using a proxy or load balancer to shift a configurable percentage of reads from the monolith to the new service, ramping up as confidence grows. Traffic splitting should be granular -- ideally controllable per endpoint, per user cohort, or per region -- so that problems in specific areas can be addressed without affecting the overall migration schedule.

- **Comparison and reconciliation**: Logging discrepancies between old and new responses, triaging differences, and fixing bugs in the new path before increasing traffic. The comparison framework must handle acceptable differences (formatting, field ordering) while catching substantive ones (missing data, wrong values). Building a robust comparison pipeline is often a significant engineering investment in itself.

- **Fallback and circuit breakers**: If the new service degrades, automatically routing traffic back to the monolith to protect the user experience. Circuit breakers should trigger on error rate, latency, and timeout thresholds. The fallback path must remain operational throughout the entire migration -- the monolith should not be decommissioned until the new service has proven itself at 100% traffic for a sustained period.

- **Metric parity**: Ensuring the new service matches or exceeds the monolith on latency, error rate, and correctness before completing the drain. Metric parity should be defined quantitatively before the migration begins (e.g., "p99 latency within 10% of the monolith") and tracked on a dashboard visible to the entire team.

## Diagram

A router serves users from the monolith or the new service by percentage, mirrors shadow reads for comparison, and a circuit breaker falls back to the monolith.

```mermaid
sequenceDiagram
    participant U as User
    participant R as Router / proxy
    participant M as Monolith
    participant N as New service
    participant C as Comparator
    U->>R: GET /products/42
    R->>M: read (authoritative)
    M-->>R: response A
    R-->>U: response A
    R-)N: shadow read (fire and forget)
    N-)C: response B
    M-)C: response A
    C->>C: diff, ignore field order, log mismatch
    Note over R,N: At ramp N percent, R serves B to users
    R->>N: read
    alt N fails or is slow
        R->>M: fallback via circuit breaker
        M-->>R: response A
    end
```

## Sample Code

This Python router drains a configurable percentage of reads to the new service, shadow-compares responses, and trips a circuit breaker back to the monolith.

```python
import random, time, logging
from concurrent.futures import ThreadPoolExecutor

log = logging.getLogger("drain")
pool = ThreadPoolExecutor(max_workers=8)

class Breaker:
    def __init__(self, max_failures=5, cooldown=30):
        self.failures, self.opened_at = 0, 0.0
        self.max_failures, self.cooldown = max_failures, cooldown
    def allow(self) -> bool:
        return self.failures < self.max_failures or time.time() - self.opened_at > self.cooldown
    def record(self, ok: bool):
        self.failures = 0 if ok else self.failures + 1
        if not ok and self.failures >= self.max_failures:
            self.opened_at = time.time()

breaker = Breaker()

def normalize(d: dict) -> dict:
    return {k: v for k, v in d.items() if k not in {"generated_at", "request_id"}}

def shadow_compare(key, old_resp, call_new):
    try:
        new_resp = call_new(key)
        if normalize(old_resp) != normalize(new_resp):
            log.warning("MISMATCH key=%s old=%s new=%s", key, old_resp, new_resp)
    except Exception:
        log.exception("shadow call failed key=%s", key)

def read(key, call_old, call_new, drain_pct: float):
    use_new = random.random() * 100 < drain_pct and breaker.allow()
    if use_new:
        try:
            resp = call_new(key)
            breaker.record(True)
            return resp
        except Exception:
            breaker.record(False)     # fall through to the monolith
    resp = call_old(key)
    if drain_pct == 0 or not use_new:
        pool.submit(shadow_compare, key, resp, call_new)  # off the user's critical path
    return resp
```

## Compare shadow reads by meaning

Two JSON responses differ in request timestamps and object field order. Exclude known volatile fields but preserve meaningful order within ranked results. Sorting the item list would hide a ranking regression.

```python
def view(r):
    return {k: v for k, v in r.items() if k != "time"}
old = {"time": 1, "items": [1, 2]}
for items in [[1, 2], [2, 1]]:
    print(view(old) == view({"items": items, "time": 2}))
```

```text
True
False
```

## Common Interview Questions

- How would you migrate a read-heavy product catalog service from a monolith to a microservice with zero downtime?
- What is the strangler fig pattern, and how does it apply to monolith decomposition?
- How do you handle the case where the new service returns slightly different results from the old one? How do you determine which is correct?
- What circuit breaker thresholds would you set during a parallel read drain, and why?
- How would you adapt this pattern for a write-heavy workload?

## Real-World Examples

- **Shopify**: Used the strangler fig pattern extensively to decompose their Ruby on Rails monolith into services, maintaining a parallel running phase for each extracted component.
- **Stripe**: Applied the parallel read drain approach during their online migration strategy, verifying correctness through shadow reads and comparison before cutting over each data path.
- **Amazon**: Gradually decomposed their original monolithic bookstore application into the microservices architecture that underpins AWS today, using incremental traffic shifting over several years.

## Review questions

**1. How can false mismatches arise?**

The two services may read different committed versions. Compare version markers before blaming business logic.

**2. Why cap shadow traffic?**

Duplicate reads increase storage load and can degrade the primary path even before cutover.

## Useful Links

- [Martin Fowler -- Strangler Fig Application](https://martinfowler.com/bliki/StranglerFigApplication.html)
- [Sam Newman -- Monolith to Microservices (O'Reilly)](https://www.oreilly.com/library/view/monolith-to-microservices/9781492047834/)
- [Shopify Engineering -- Deconstructing the Monolith](https://shopify.engineering/deconstructing-monolith-designing-software-maximizes-developer-productivity)
- [Stripe Engineering -- Online Migrations at Scale](https://stripe.com/blog/online-migrations)
