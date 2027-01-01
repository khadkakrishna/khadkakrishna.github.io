# SLOs and Error Budgets

> **TLDR:** Service-Level Objectives define a target reliability level for a service, while error budgets quantify the tolerable unreliability, creating a data-driven framework for balancing reliability investment against feature development velocity.

## Description

- Service-Level Objectives (SLOs) are a cornerstone of modern reliability engineering, providing a quantitative answer to the question "how reliable should this service be?"
- Rather than striving for 100% uptime -- which is practically impossible and infinitely expensive -- SLOs acknowledge that some failure is acceptable and define exactly how much. This transforms reliability from a vague aspiration into a measurable engineering constraint.
- The power of SLOs comes from the error budget they create. If a service has a 99.9% availability SLO, the error budget is 0.1% -- roughly 43 minutes of downtime per month.
- This budget can be "spent" on feature launches, risky migrations, or experiments. When the budget is healthy, teams ship aggressively. When the budget is nearly exhausted, they shift focus to reliability work.
- Error budgets create an objective, data-driven mechanism for resolving the perennial tension between product teams who want to ship features and operations teams who want stability.
- The SLI/SLO/SLA hierarchy provides structure to reliability commitments. SLIs (Service-Level Indicators) are the raw measurements -- latency percentiles, error ratios, throughput. SLOs are internal targets built on those indicators. SLAs (Service-Level Agreements) are contractual commitments with financial or legal consequences.
- SLOs should always be stricter than SLAs, providing a buffer before contractual violations occur.
- Effective SLO implementation requires careful choice of indicators that reflect real user experience, not internal system health. A service might have healthy CPU usage and low error rates at the database level while still delivering a poor user experience due to a slow rendering layer.
- The best SLIs are measured as close to the user as possible -- ideally at the load balancer or client.

## Types / Categories

- **Availability SLOs**: Measure the proportion of requests that succeed (e.g., 99.95% of requests return a non-5xx response).
- **Latency SLOs**: Measure the speed of successful responses (e.g., 99th percentile latency under 200ms).
- **Correctness SLOs**: Measure whether the system returns the right answer (e.g., 99.99% of calculations produce the expected result).
- **Freshness SLOs**: Measure how stale data can be (e.g., search index reflects changes within 5 minutes of the source update).
- **Throughput SLOs**: Measure the system's ability to handle load (e.g., the system processes at least 10,000 events per second).
- **Durability SLOs**: Measure data persistence (e.g., 99.999999999% of stored objects are not lost over a year).

## Key Concepts

- **SLI / SLO / SLA hierarchy**: SLIs are the raw measurements (e.g., latency p99), SLOs are the internal targets built on SLIs, and SLAs are contractual commitments with consequences. The hierarchy ensures alignment -- SLIs must be measurable and meaningful, SLOs must be tighter than SLAs, and SLAs must reflect what the business has committed to customers.

- **Error budget**: If the SLO is 99.9%, the error budget is 0.1% of requests over the window; exceeding it triggers reliability-focused work. The error budget is not just a metric -- it is an organizational contract that gives teams explicit permission to take calculated risks when the budget is healthy, and demands reliability focus when it is depleted.

- **Burn rate alerts**: Instead of alerting on instantaneous error spikes, measure how fast the error budget is being consumed to catch sustained degradation. A burn rate of 1x means the budget will be exactly exhausted by the end of the window. Alerting at 14x burn rate catches fast-burning incidents within an hour, while 1x catches slow burns that would otherwise erode the budget unnoticed.

- **Multi-window, multi-burn-rate alerting**: Combining short and long windows at different burn rates reduces both false positives and detection latency. For example, alerting when the 1-hour burn rate exceeds 14x AND the 5-minute burn rate exceeds 14x filters out brief spikes while still catching genuine incidents quickly.

- **Budget policies**: Organizational agreements on what happens when the budget is exhausted -- e.g., freezing feature launches, requiring postmortems, or dedicating sprint capacity to reliability. Without these policies, error budgets are just numbers on a dashboard rather than actionable decision-making tools.

- **Choosing the right SLI**: Picking indicators that reflect real user experience (availability, latency, correctness) rather than internal health metrics. The best SLIs are measured at the system boundary closest to users and capture what users actually care about -- whether the page loaded, whether the transaction succeeded, whether the result was correct.

## Diagram

The SLO defines an error budget, burn rate measures how fast it is consumed, and a budget policy decides whether to ship features or focus on reliability.

```mermaid
flowchart TD
    SLI["SLI: good requests / total requests"] --> SLO["SLO: 99.9% over 30 days"]
    SLO --> EB["Error budget: 0.1% of requests"]
    SLI --> BR["Burn rate = observed error rate / budget rate"]
    EB --> BR
    BR --> FAST{"1h and 5m burn rate above 14x?"}
    BR --> SLOW{"6h and 30m burn rate above 6x?"}
    FAST -->|"yes"| PAGE["Page on-call"]
    SLOW -->|"yes"| TICKET["Open ticket"]
    EB --> REM{"Budget remaining?"}
    REM -->|"yes"| SHIP["Ship features, take risks"]
    REM -->|"no"| FREEZE["Freeze launches, fix reliability"]
```

## Sample Code

This Python script computes the error budget, remaining budget, and a multi-window burn-rate alert decision for an availability SLO.

```python
from dataclasses import dataclass

SLO = 0.999                      # 99.9% availability target
WINDOW_MIN = 30 * 24 * 60        # 30-day SLO window in minutes
BUDGET_RATE = 1 - SLO            # fraction of requests allowed to fail

@dataclass
class Window:
    total: int
    errors: int

    @property
    def error_rate(self) -> float:
        return self.errors / self.total if self.total else 0.0

def burn_rate(w: Window) -> float:
    # 1.0 means the budget is consumed exactly at the end of the SLO window
    return w.error_rate / BUDGET_RATE

def should_page(long: Window, short: Window, threshold: float = 14.4) -> bool:
    # Both windows must exceed the threshold: long proves it is sustained,
    # short proves it is still happening (fast reset after recovery).
    return burn_rate(long) >= threshold and burn_rate(short) >= threshold

def budget_remaining(month: Window) -> float:
    allowed = month.total * BUDGET_RATE
    return max(0.0, 1 - month.errors / allowed) if allowed else 1.0

print(f"Budget: {WINDOW_MIN * BUDGET_RATE:.1f} min downtime / 30d")      # ~43.2 min
one_hour = Window(total=360_000, errors=6_000)    # 1.67% errors -> ~16.7x burn
five_min = Window(total=30_000, errors=520)
print("page:", should_page(one_hour, five_min))
print("budget left:", f"{budget_remaining(Window(10_000_000, 4_000)):.0%}")
```

## Calculate request-based budget burn

A 99.9% success objective permits one failure per thousand requests. Compare the recent failure fraction with that allowance. Use request counts for the full period when deciding how much budget actually remains.

```python
for failed, total in [(2, 2000), (30, 2000), (0, 500)]:
    print((failed / total) / 0.001)
```

```text
1.0
15.0
0.0
```

## Common Interview Questions

- How would you set an SLO for a new service with no historical data?
- What is the difference between a 99.9% and 99.99% availability SLO in practical terms (downtime per year, engineering cost)?
- How do burn-rate alerts reduce alert fatigue compared to threshold-based alerts?
- Describe how you would implement an error budget policy for a team that owns both a critical API and a batch processing pipeline.
- How do you handle SLOs when your service depends on a third-party API with lower reliability?

## Real-World Examples

- **Google**: Pioneered the SLO/error-budget framework through their SRE practice. Google uses error budgets across all production services to negotiate between feature velocity and reliability, documented extensively in the SRE Book.
- **Slack**: Uses SLOs to manage reliability for their messaging platform, with error budgets determining when engineering investment shifts from features to infrastructure stability.
- **Datadog**: Both practices SLO-based operations internally and provides SLO tracking as a product feature, allowing customers to define, monitor, and alert on their own SLOs.

## Review questions

**1. What does fifteen mean?**

The recent error fraction is fifteen times the sustainable fraction. Persistent failures at that rate consume the budget quickly.

**2. Why also inspect a longer window?**

A short burst on very little traffic may have small cumulative impact. The longer view helps distinguish sustained burn from noise.

## Useful Links

- [Google SRE Book -- Chapter 4: Service Level Objectives](https://sre.google/sre-book/service-level-objectives/)
- [Google SRE Workbook -- Chapter 2: Implementing SLOs](https://sre.google/workbook/implementing-slos/)
- [Alerting on SLOs -- Google SRE Workbook](https://sre.google/workbook/alerting-on-slos/)
- [The Art of SLOs -- Google Cloud Training](https://cloud.google.com/architecture/adopting-slos)
- [Wikipedia -- Service-level objective](https://en.wikipedia.org/wiki/Service-level_objective)
