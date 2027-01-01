# Streaming Percentile Analytics

> **TLDR:** Streaming percentile analytics computes quantiles (p50, p95, p99, p99.9) over continuous data streams in bounded memory without storing every data point, enabling real-time SLA monitoring and latency alerting at scale.

## Description

- Streaming percentile analytics is the practice of computing and monitoring quantile values (p50, p95, p99, p99.9) over continuous data streams in real time. This is one of the most critical capabilities in modern observability systems.
- When a team says "our p99 latency is 200ms," they are typically relying on a streaming percentile pipeline that ingests millions of measurements, computes approximate percentiles on the fly, and exposes them for dashboards and alerting.
- The naive approach -- store all values, sort them, pick the Nth element -- is infeasible for streaming data. A service handling 100,000 requests per second generates 8.6 billion latency values per day.
- Instead, streaming percentile analytics uses quantile sketches: compact data structures that summarize the distribution in bounded memory (typically a few KB) and answer percentile queries with known error bounds. The three most common are t-digest, DDSketch, and KLL sketch.
- A critical design consideration is the time window. Operators want "p99 over the last 5 minutes" or "p95 over the last hour," not raw percentiles over all historical data.
- Windowed computation combines quantile sketches with tumbling or sliding windows: a new sketch per interval in tumbling windows, or overlapping sketch merges for sliding windows over arbitrary time ranges.
- One of the most dangerous pitfalls is the aggregation problem: percentiles are not additive, so you cannot average p99 values from 10 machines to get the global p99. The correct approach is to merge the underlying sketches and compute the percentile from the merged result.
- Another key choice is relative vs. absolute error. DDSketch guarantees relative error (e.g., within 2% of the true value), while t-digest provides low absolute error at the tails. For latency monitoring, relative error is often more useful because a 2% error on a 1-second p99 is acceptable.
- Streaming percentile analytics also intersects with alerting: a common pattern triggers an alert when p99 exceeds a threshold for a sustained period (e.g., "p99 > 500ms for 5 consecutive minutes"), requiring rolling windows of sketches evaluated at each point.

## Types / Categories

- **Sketch-Based Analytics (t-digest, DDSketch, KLL)** -- Uses quantile sketches to maintain an approximate distribution summary in bounded memory. Provides provable error guarantees and supports merging across instances. The dominant approach in modern observability systems.
- **Histogram-Based Analytics (Prometheus-style)** -- Pre-defines a set of buckets (e.g., 0-10ms, 10-25ms, 25-50ms, ...) and counts observations falling into each bucket. Percentiles are estimated by interpolation within the bucket that contains the target quantile. Simple but requires choosing bucket boundaries in advance.
- **Sampling-Based Analytics** -- Uses reservoir sampling or other sampling techniques to maintain a representative subset of observations, then computes exact percentiles on the sample. Simple and accurate for the sample, but the sample may miss rare outliers that affect tail percentiles.
- **Exact Windowed Analytics** -- Stores all raw observations within a time window and computes exact percentiles. Feasible only for low-throughput streams or short windows. Used as a ground-truth baseline for validating approximate methods.
- **Hybrid Approaches** -- Combines multiple techniques, such as using histograms for coarse dashboards and sketches for precise alerting, or using sampling for exploration and sketches for production monitoring.

## Key Concepts

- **Quantile sketches** -- Data structures like t-digest, KLL, and DDSketch approximate percentiles in bounded memory with known error guarantees. Each has a different accuracy profile: t-digest excels at tails, KLL is space-optimal, and DDSketch provides uniform relative error. Choosing the right sketch depends on your accuracy requirements and which part of the distribution matters most.
- **Windowed computation** -- Combine quantile sketches with tumbling or sliding windows to compute percentiles over the most recent N minutes of data. Tumbling windows partition time into non-overlapping intervals, while sliding windows move continuously. The choice affects both freshness and computational cost.
- **Relative vs. absolute error** -- DDSketch guarantees relative error (e.g., +/- 2% of the true value), which is often more useful for latency monitoring than absolute error. A t-digest's absolute error at the tails is tiny, but its relative error near the median can be larger. Understanding this distinction is critical for choosing the right sketch and setting appropriate alert thresholds.
- **Aggregation across instances** -- Mergeable sketches let you combine per-host or per-partition percentiles into a global percentile, unlike naive averaging of percentiles (which is mathematically invalid). This is perhaps the single most important concept in streaming percentile analytics: if you average p99 values, you get a number that has no statistical meaning.
- **Histogram bucketing** -- An alternative approach (used by Prometheus) that pre-defines fixed buckets and counts observations per bucket; percentiles are interpolated from the histogram. Simple to implement and query, but accuracy depends on bucket placement. If the actual p99 falls in a wide bucket, the interpolated value can be significantly off.
- **Alerting on percentiles** -- Trigger alerts when p99 exceeds a threshold for a sustained window, using sketch-based monitoring in systems like Datadog, Prometheus, or Flink. The sustained-window requirement prevents flapping alerts from transient spikes. Production systems typically use exponentially weighted moving averages or consecutive-breach logic.
- **Coordinated omission** -- A subtle measurement bias identified by Gil Tene where slow requests delay subsequent measurements, causing the measured p99 to understate the true user experience. Streaming percentile systems must account for this by measuring from the intended start time, not the actual start time.

## Diagram

Each instance keeps a per-interval quantile sketch; sketches are shipped to an aggregator that merges them before computing a windowed global percentile.

```mermaid
flowchart LR
    I1["Instance 1: latency sketch"] --> AGG["Aggregator: merge sketches per interval"]
    I2["Instance 2: latency sketch"] --> AGG
    I3["Instance 3: latency sketch"] --> AGG
    AGG --> W["Ring of 1-min sketches"]
    W --> WIN["Merge last 5 sketches: 5-min window"]
    WIN --> P["Compute p50 / p95 / p99"]
    P --> ALERT{"p99 > 500 ms for 5 consecutive minutes?"}
    ALERT -->|"yes"| PAGE["Fire alert"]
    ALERT -->|"no"| DASH["Dashboard"]
    BAD["Averaging per-host p99 values"] -.->|"incorrect"| P
```

## Sample Code

A log-bucketed relative-error histogram (DDSketch style) that merges across hosts and feeds a sustained-threshold alert.

```python
import math
from collections import Counter, deque

ALPHA = 0.02                                   # 2% relative error guarantee
GAMMA = (1 + ALPHA) / (1 - ALPHA)
LOG_GAMMA = math.log(GAMMA)


class LatencySketch:
    def __init__(self):
        self.buckets = Counter()               # bucket index -> count
        self.n = 0

    def add(self, ms: float) -> None:
        self.buckets[math.ceil(math.log(ms) / LOG_GAMMA)] += 1
        self.n += 1

    def merge(self, other: "LatencySketch") -> None:
        self.buckets.update(other.buckets)     # mergeable: add bucket counts
        self.n += other.n

    def quantile(self, q: float) -> float:
        rank, seen = q * (self.n - 1), 0
        for idx in sorted(self.buckets):
            seen += self.buckets[idx]
            if seen > rank:
                return 2 * GAMMA ** idx / (GAMMA + 1)   # bucket midpoint
        return 0.0


def sustained_breach(minute_p99s: deque, threshold=500, minutes=5) -> bool:
    recent = list(minute_p99s)[-minutes:]
    return len(recent) == minutes and all(p > threshold for p in recent)


if __name__ == "__main__":
    import random
    hosts = [LatencySketch() for _ in range(3)]
    for h in hosts:
        for _ in range(20_000):
            h.add(random.lognormvariate(4.5, 0.8))
    merged = LatencySketch()
    for h in hosts:
        merged.merge(h)                        # merge sketches, never average p99s
    print("global p99 ms:", round(merged.quantile(0.99), 1))
```

## Compute a fleet percentile from requests

One host handles 990 fast requests and a second handles ten slow ones. Use nearest-rank p99 on the combined stream and compare with the average of the two host percentiles.

```python
from math import ceil
def p99(xs):
    return sorted(xs)[ceil(0.99 * len(xs)) - 1]
a, b = [5] * 990, [500] * 10
print((p99(a) + p99(b)) / 2, p99(a + b))
```

```text
252.5 5
```

## Common Interview Questions

- Why is averaging percentiles across multiple servers mathematically invalid? Give a concrete example where the average of p99 values is misleading.
- Compare DDSketch, t-digest, and KLL sketch. When would you choose each one?
- Design a system that computes p99 latency over a sliding 5-minute window for a service handling 500,000 requests per second across 200 instances. What are the key components?
- How does Prometheus compute percentiles from histograms, and what are the limitations of this approach compared to quantile sketches?
- Your alerting system triggers when p99 > 500ms for 3 consecutive minutes. How would you implement this using streaming sketches, and how would you handle the case where data arrives out of order?

## Real-World Examples

- **Datadog Distribution Metrics** -- Datadog uses DDSketch to compute globally accurate percentiles from metrics reported by thousands of agents. Each agent sends a sketch to the backend, which merges them to produce percentiles that are correct across the entire fleet, not just per-host.
- **Prometheus + Grafana** -- Prometheus uses histogram buckets to approximate percentiles via the `histogram_quantile()` function. While less accurate than sketch-based approaches for arbitrary percentiles, it is widely adopted due to its simplicity and integration with the Prometheus ecosystem.
- **Netflix Atlas** -- Netflix's telemetry system uses a combination of streaming sketches and time-windowed aggregation to monitor percentile latency across its microservice fleet. This system feeds into automated canary analysis that compares percentile distributions between the baseline and canary deployments.

## Review questions

**1. What if one fast request becomes slow?**

With 989 fast values the 990th value becomes 500. The percentile jumps sharply.

**2. How can distributed workers avoid sending raw observations?**

Merge compatible histograms or quantile summaries and estimate the percentile after merging.

## Useful Links

- [DDSketch -- A Fast and Fully-Mergeable Quantile Sketch (paper)](https://arxiv.org/abs/1908.10693)
- [Prometheus -- Histograms and Summaries](https://prometheus.io/docs/practices/histograms/)
- [Datadog -- Distributions and Percentiles](https://docs.datadoghq.com/metrics/distributions/)
- [Apache DataSketches -- KLL Sketch](https://datasketches.apache.org/docs/KLL/KLLSketch.html)
- [Gil Tene -- How NOT to Measure Latency (talk on percentiles)](https://www.infoq.com/presentations/latency-response-time/)
