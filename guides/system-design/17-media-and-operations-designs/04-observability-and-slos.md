# Observability and SLOs

> **TLDR:** This design combines building an observability platform (metrics ingestion, storage, querying, and alerting) with implementing SLO-based reliability management, focusing on the data pipeline that powers error budget tracking and burn-rate alerting.

## Description

- This system design problem sits at the intersection of infrastructure engineering and reliability practice, asking you to design both the technical platform and the reliability framework built on top of it.
- It tests understanding of time-series data management, distributed systems telemetry, and the operational practices that turn raw data into actionable reliability insights.
- The metrics ingestion pipeline is the first challenge. Every host runs a collection agent (like Prometheus node_exporter or Datadog agent) that scrapes metrics from local services and the OS.
- Raw metrics are shipped to an aggregation layer that reduces cardinality before writing to a time-series database. At scale, write throughput can reach millions of data points per second.
- Time-series storage requires specialized engines. General-purpose databases are poorly suited for the append-heavy, time-ordered, high-cardinality access patterns of metrics data.
- Purpose-built TSDBs (Prometheus, InfluxDB, Netflix's Atlas) use columnar storage, delta-of-delta timestamp encoding, XOR-based floating-point compression, and time-based partitioning to achieve high write throughput and fast range queries at a fraction of the cost of general-purpose storage.
- SLI computation transforms raw metrics into meaningful reliability indicators. For an API service, the availability SLI might be `sum(successful_requests) / sum(total_requests)` over a rolling 30-day window.
- These computations feed into error budget tracking: if the SLO is 99.9%, the error budget is 0.1%, and budget consumption is tracked in real time.
- Burn-rate alerting makes SLOs actionable. Rather than alerting on instantaneous error spikes, burn-rate alerts measure how fast the error budget is being consumed.
- A multi-window approach -- alerting when both the 1-hour and 5-minute burn rates exceed a threshold -- balances detection speed with false positive reduction.

**Commonly asked at:** Datadog, Google, Netflix

## Key Concepts

- **Metrics ingestion pipeline**: Collecting time-series data from agents on every host, aggregating at the edge to reduce cardinality, and writing to a time-series database that supports high write throughput. The aggregation layer is critical -- without it, high-cardinality metrics (individual request latencies, per-user counters) would overwhelm the TSDB. Pre-aggregation computes histograms and summaries at the source, shipping compact summaries instead of individual data points.

- **Time-series storage**: Using specialized storage engines optimized for append-heavy, time-ordered data with efficient compression (delta-of-delta, XOR encoding) and fast range queries. Time-based partitioning (storing each hour or day in a separate block) enables efficient garbage collection of old data and parallel queries across time ranges. Prometheus's TSDB achieves roughly 1.5 bytes per data point through its compression scheme.

- **SLI computation**: Deriving service-level indicators from raw metrics (e.g., the ratio of successful requests to total requests over a window), computed as continuous queries or materialized views. SLIs should be computed from metrics measured as close to the user as possible -- ideally at the load balancer or edge proxy. Internal metrics (database latency, queue depth) are useful for debugging but poor SLIs because they may not correlate with user experience.

- **Error budget burn-rate alerting**: Configuring alerts based on how quickly the error budget is being consumed, using multi-window burn rates to balance sensitivity with false-positive reduction. A 14.4x burn rate over a 1-hour window means the entire 30-day error budget will be exhausted in roughly 50 hours at the current rate. Multi-window alerting requires both a slow window (1 hour) and a fast window (5 minutes) to exceed the threshold, filtering out brief spikes.

- **Distributed tracing integration**: Correlating traces with metrics and logs using shared identifiers (trace ID, span ID) to enable drill-down from a high-level SLO violation to the specific failing request path. When an SLO burn-rate alert fires, the engineer should be able to click through to the metrics dashboard, identify the contributing error type, then drill down to example traces showing the exact failure in the service call graph.

- **Dashboard and query engine**: Providing a query language (PromQL, Datadog's query syntax) and dashboard interface for ad-hoc exploration, historical analysis, and real-time monitoring of SLO status. The query engine must support complex aggregations (percentiles, ratios, rate computations) across high-cardinality dimensions with sub-second response times. Pre-built SLO dashboards showing current budget status, burn rates, and historical trends make SLOs actionable for the entire team.

## Diagram

Agents ship metrics through an aggregation layer into a TSDB, where SLI rules and multi-window burn-rate alerts turn raw data into pages that link back to traces.

```mermaid
flowchart LR
    H["Host agents"] --> AG["Edge aggregation (cardinality reduction)"]
    LB["Load balancer metrics"] --> AG
    AG --> K["Ingest queue"]
    K --> T[("Time-series DB")]
    T --> SLI["SLI rules (good / total)"]
    SLI --> EB["Error budget tracker"]
    SLI --> BR{"1 h burn > 14.4 AND 5 m burn > 14.4?"}
    BR -->|"yes"| PG["Page on-call"]
    BR -->|"no"| OK["No alert"]
    T --> D["Dashboards (PromQL)"]
    PG --> TR["Drill down to traces"]
```

## Sample Code

These Prometheus rules compute a 99.9 percent availability SLI and fire a page only when both the 1-hour and 5-minute burn rates exceed 14.4x.

```yaml
groups:
  - name: checkout-slo
    rules:
      # Error ratio over each window, measured at the load balancer
      - record: job:slo_error_ratio:rate5m
        expr: |
          sum(rate(http_requests_total{job="checkout",code=~"5.."}[5m]))
          / sum(rate(http_requests_total{job="checkout"}[5m]))
      - record: job:slo_error_ratio:rate1h
        expr: |
          sum(rate(http_requests_total{job="checkout",code=~"5.."}[1h]))
          / sum(rate(http_requests_total{job="checkout"}[1h]))

      - alert: CheckoutErrorBudgetFastBurn
        # Budget is 0.1% (SLO 99.9%); 14.4x burn drains 30 days of budget in ~50 h
        expr: |
          job:slo_error_ratio:rate1h > (14.4 * 0.001)
          and
          job:slo_error_ratio:rate5m > (14.4 * 0.001)
        for: 2m                  # long window confirms impact, short window confirms it is ongoing
        labels:
          severity: page
        annotations:
          summary: "Checkout burning error budget 14.4x faster than allowed"
```

## Count user journeys across retries

A gateway records one failed attempt followed by a successful retry for journey A. Journey B fails once. Compute success separately for attempts and final user outcomes. Assume successful responses arrived within the promised deadline.

```python
attempts = [("A", False), ("A", True), ("B", False)]
finished = {key for key, ok in attempts if ok}
print(sum(ok for _, ok in attempts) / len(attempts))
print(len(finished) / len({key for key, _ in attempts}))
```

```text
0.3333333333333333
0.5
```

## Common Interview Questions

- Design a metrics ingestion pipeline that handles 10 million data points per second from 100,000 hosts.
- How would you implement SLO burn-rate alerting? Walk through the math and the multi-window approach.
- What are the tradeoffs between different time-series storage engines (Prometheus, InfluxDB, custom TSDB)?
- How do you manage metric cardinality at scale? What happens when a label has millions of unique values?
- Design a dashboard system that allows engineers to query metrics interactively with sub-second latency.

## Real-World Examples

- **Datadog**: Built a cloud-scale observability platform that ingests trillions of data points per day, with a custom time-series database optimized for high cardinality and fast queries, plus integrated SLO tracking and burn-rate alerting.
- **Google**: Developed the SLO/error-budget framework through their SRE practice, using Monarch (their internal time-series database) to compute SLIs and track error budgets across all of Google's production services.
- **Netflix**: Built Atlas, an in-memory dimensional time-series database, for real-time metrics and alerting, designed for sub-second query latency across their global streaming infrastructure.

## Review questions

**1. Why keep the attempt metric too?**

Retries increase load and can hide deteriorating backend reliability while users still see success.

**2. What if A finishes after the deadline?**

It misses a latency-qualified objective even though the backend eventually returns success.

## Useful Links

- [Google SRE Workbook -- Implementing SLOs](https://sre.google/workbook/implementing-slos/)
- [Datadog -- How Datadog Works (Architecture Overview)](https://www.datadoghq.com/blog/engineering/)
- [Prometheus Documentation](https://prometheus.io/docs/introduction/overview/)
- [Netflix Tech Blog -- Atlas: In-Memory Dimensional Time Series Database](https://netflixtechblog.com/introducing-atlas-netflixs-primary-telemetry-platform-bd31f4d8ed9a)
- [OpenTelemetry Documentation](https://opentelemetry.io/docs/)
