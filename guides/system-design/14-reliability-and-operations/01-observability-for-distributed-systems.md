# Observability for Distributed Systems

> **TLDR:** Observability is the ability to understand a system's internal state from its external outputs -- logs, metrics, and traces -- which is essential for diagnosing problems in distributed architectures where no single node holds the complete picture.

## Description

- Observability is a property of a system that allows engineers to ask arbitrary questions about its behavior without deploying new code.
- In distributed systems, a single user request may traverse dozens of services, each with its own failure modes, latency characteristics, and resource constraints. Without structured telemetry, diagnosing why a request was slow or why errors spiked becomes a needle-in-a-haystack problem.
- The concept extends beyond traditional monitoring. Monitoring tells you when something is broken by checking predefined conditions, while observability lets you explore unknown-unknowns by correlating signals across logs, metrics, and traces without having anticipated the specific failure in advance.
- This distinction becomes critical at scale, where the combinatorial explosion of possible failure modes makes it impossible to predefine alerts for every scenario.
- The three pillars of observability -- logs, metrics, and traces -- serve complementary purposes. Metrics provide a high-level, aggregated view of system health at low storage cost. Logs capture rich, detailed event records for deep debugging. Traces reconstruct the journey of individual requests across service boundaries.
- Modern observability platforms like OpenTelemetry aim to unify these signals under a single collection framework, adding correlation through shared identifiers like trace IDs and span IDs.
- Effective observability requires organizational discipline as much as tooling. Teams must agree on naming conventions, propagate context headers consistently, and manage the cardinality of their telemetry to avoid overwhelming storage backends.
- The investment pays off in faster incident response, data-driven capacity planning, and the ability to safely deploy changes to complex systems.

## Types / Categories

- **Metrics**: Numeric time-series data (counters, gauges, histograms) aggregated over time windows, ideal for dashboards and alerting on trends.
- **Logs**: Discrete, timestamped event records that capture detailed context about what happened during a specific operation or error.
- **Traces**: Request-scoped call graphs composed of spans, showing the path a request takes through services and where time is spent.
- **Profiling**: Continuous profiling of CPU, memory, and I/O at the code level, enabling performance optimization beyond what request-level traces reveal.
- **Events**: Structured records of significant state changes (deployments, config changes, scaling events) that provide context for correlating metric anomalies.
- **Real User Monitoring (RUM)**: Client-side telemetry capturing actual user experience metrics like page load time, interaction latency, and error rates.

## Key Concepts

- **Three pillars**: Logs (discrete events), metrics (numeric time-series), and traces (request-scoped call graphs) form the foundation of observability. Each pillar addresses different debugging needs -- metrics for detecting anomalies, logs for understanding context, and traces for reconstructing request flows. A mature observability practice correlates all three so that an alert on a metric can drill down to relevant traces and then to specific log lines.

- **Distributed tracing**: Propagating trace and span IDs (e.g., W3C Trace Context) across services to reconstruct end-to-end request flows. Each service adds its own span to the trace, recording timing, status, and metadata. This enables engineers to identify which service in a chain is causing latency or errors, something that is nearly impossible with isolated per-service metrics alone.

- **Structured logging**: Emitting machine-parseable log lines (JSON) with consistent fields so they can be indexed, queried, and correlated. Unlike free-form text logs, structured logs allow automated analysis, filtering by specific fields (user ID, request ID, error code), and joining logs from different services using shared correlation identifiers.

- **RED and USE methods**: RED (Rate, Errors, Duration) for request-driven services provides the essential dashboard for any API. USE (Utilization, Saturation, Errors) for infrastructure resources helps identify capacity bottlenecks. Together, they give a systematic framework for instrumenting any component rather than guessing which metrics matter.

- **Alerting on SLIs**: Deriving alerts from service-level indicators rather than raw metrics to reduce noise and focus on user impact. Alerting on CPU usage or queue depth generates false positives because those signals do not necessarily correlate with user-visible degradation. SLI-based alerting asks "are users having a bad experience?" rather than "is this internal metric outside its normal range?"

- **Cardinality management**: Controlling the number of unique label combinations in metrics to avoid storage explosion and query slowdowns. A single metric with labels for user ID, endpoint, status code, and region can produce millions of unique time series. Teams must design label schemas carefully, using bounded-cardinality fields and pre-aggregating where possible.

## Diagram

Each service emits metrics, logs, and traces tagged with a shared trace ID, and an alert on a metric drills down to traces and then to log lines.

```mermaid
flowchart LR
    Client["Client"] --> GW["API gateway"]
    GW -->|"traceparent header"| Orders["Orders service"]
    Orders -->|"traceparent header"| Pay["Payments service"]
    GW --> Col["OpenTelemetry Collector"]
    Orders --> Col
    Pay --> Col
    Col --> M["Metrics store"]
    Col --> T["Trace store"]
    Col --> L["Log store"]
    M --> A["SLI alert"]
    A -->|"exemplar trace ID"| T
    T -->|"trace ID filter"| L
    M --> D["RED dashboard"]
```

## Sample Code

This Python sketch emits a bounded-cardinality latency histogram and a structured JSON log line that carries the active trace ID, so the two signals can be correlated.

```python
import json, logging, time
from opentelemetry import trace, metrics

tracer = trace.get_tracer("orders")
meter = metrics.get_meter("orders")
# RED: duration histogram; labels are bounded (route template, status class)
latency = meter.create_histogram("http.server.duration", unit="ms")
log = logging.getLogger("orders")

def handle_checkout(user_id: str, route: str = "/checkout"):
    start = time.monotonic()
    status = "2xx"
    with tracer.start_as_current_span("checkout") as span:
        ctx = span.get_span_context()
        try:
            span.set_attribute("user.id", user_id)  # high cardinality: span attribute, never a metric label
            charge_card(user_id)
        except Exception as exc:
            status = "5xx"
            span.record_exception(exc)
            raise
        finally:
            elapsed_ms = (time.monotonic() - start) * 1000
            latency.record(elapsed_ms, {"route": route, "status_class": status})
            # Structured log with trace_id lets us pivot from a slow trace to its logs
            log.info(json.dumps({
                "event": "checkout_done",
                "trace_id": format(ctx.trace_id, "032x"),
                "span_id": format(ctx.span_id, "016x"),
                "user_id": user_id,
                "status": status,
                "duration_ms": round(elapsed_ms, 1),
            }))

def charge_card(user_id: str):
    with tracer.start_as_current_span("payments.charge"):
        time.sleep(0.05)  # stand-in for the downstream call
```

## Account for overlapping spans

A root request lasts 120 ms. Its two children overlap between 40 and 70 ms. Adding child durations double-counts that interval. Measure the union when estimating time outside the two spans.

```python
root = 120
children = [(10, 70), (40, 100)]
covered = {t for a, b in children for t in range(a, b)}
print(sum(b-a for a, b in children), len(covered), root - len(covered))
```

```text
120 90 30
```

## Common Interview Questions

- How would you debug a latency spike that only affects 1% of requests in a microservices architecture?
- What are the tradeoffs between sampling traces at 1% versus 100%, and how do you ensure rare errors are still captured?
- How would you design a metrics pipeline that handles 10 million data points per second with sub-minute query latency?
- Explain the difference between monitoring and observability. When is traditional monitoring sufficient?
- How do you manage metric cardinality when you have millions of unique users and thousands of endpoints?

## Real-World Examples

- **Google**: Pioneered the Dapper distributed tracing system, which became the blueprint for open-source tools like Jaeger and Zipkin. Google also defined the RED and USE methods that are now industry standard.
- **Uber**: Built an in-house observability stack including M3 (metrics platform) and Jaeger (open-source tracing), processing billions of spans and metrics per day across thousands of microservices.
- **Netflix**: Uses Atlas, a custom in-memory dimensional time-series database, for real-time metrics and alerting, enabling sub-second queries across their global streaming infrastructure.

## Review questions

**1. Are the remaining 30 ms necessarily CPU work?**

No. Gaps may include scheduling delays, uninstrumented I/O or missing spans.

**2. What connects this trace to a deployment?**

Attach a bounded release identifier to service telemetry and use trace IDs to locate individual requests in logs.

## Useful Links

- [Google SRE Book -- Chapter 6: Monitoring Distributed Systems](https://sre.google/sre-book/monitoring-distributed-systems/)
- [OpenTelemetry Documentation](https://opentelemetry.io/docs/)
- [Distributed Systems Observability -- Cindy Sridharan (O'Reilly)](https://www.oreilly.com/library/view/distributed-systems-observability/9781492033431/)
- [Brendan Gregg -- The USE Method](https://www.brendangregg.com/usemethod.html)
- [W3C Trace Context Specification](https://www.w3.org/TR/trace-context/)
