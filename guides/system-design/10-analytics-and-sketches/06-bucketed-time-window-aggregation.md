# Bucketed Time-Window Aggregation

> **TLDR:** Bucketed time-window aggregation groups streaming events into fixed-duration buckets and computes aggregates per bucket -- it is the backbone of real-time dashboards, alerting systems, and SLA monitoring, and understanding its window types and late-arrival semantics is essential for any streaming system design.

## Description

- Streaming data is continuous and unbounded. To extract meaning from it -- answering questions like "What was the error rate in the last 5 minutes?" -- you need to impose boundaries by dividing the event stream into discrete, fixed-duration buckets.
- Within each bucket (e.g., 1-minute, 5-minute, hourly), the system computes aggregates such as counts, sums, averages, percentiles, and distinct counts.
- This technique is foundational to nearly every real-time system: monitoring dashboards display metrics bucketed by minute, alerting systems evaluate thresholds over rolling windows, SLA reports aggregate error rates by hour, rate limiters count requests in sliding windows, and billing systems tally usage per period.
- The raw event stream is too granular to reason about directly; bucketing transforms it into actionable summaries.
- The core challenge is that events in a distributed system do not arrive in perfect timestamp order due to network delays, clock skew, and retry mechanisms.
- Accurate analytics must use event time (when the event actually occurred) rather than processing time (when the system received it), which means the system needs watermarks to know when a window is "complete."
- A watermark declares that all events with timestamps up to a certain point have been received. When the watermark advances past a window's end time, the window closes and results are emitted.
- Watermarks are heuristic -- late events can still arrive after a window closes. The allowed-lateness policy determines how long after the watermark the system continues to accept late events; events arriving after that are typically dropped or routed to a side output.
- Once buckets are computed, a roll-up hierarchy provides multi-resolution analytics: store fine-grained 1-minute buckets and merge them into 5-minute, hourly, and daily buckets as needed.
- This avoids recomputing from raw events and enables retention policies where fine-grained buckets expire after days while coarse buckets are retained for months or years. When aggregates are mergeable (sums, counts, sketches), roll-up is straightforward; when they are not (median, exact distinct count), approximate data structures must be used.

## Types / Categories

- **Tumbling windows** -- Non-overlapping, fixed-size windows where each event belongs to exactly one bucket (e.g., [00:00-00:05), [00:05-00:10)). The simplest and most common window type; efficient to compute and reason about.
- **Sliding (hopping) windows** -- Overlapping windows that advance by a step smaller than the window size (e.g., 5-minute windows sliding every 1 minute). Each event belongs to multiple windows, producing smoother trend lines at increased computation cost.
- **Session windows** -- Dynamic windows driven by inactivity gaps rather than fixed time boundaries. A session starts with the first event and closes after a configurable period of silence. Ideal for user-session analytics like session duration and pages per session.
- **Global windows** -- A single, unbounded window over the entire stream. Useful with custom triggers (e.g., "emit results every 1000 events") but requires careful trigger design to avoid unbounded state.
- **Calendar windows** -- Aligned to human calendar boundaries (daily, weekly, monthly) accounting for variable-length months, daylight saving transitions, and time zones.

## Key Concepts

- **Tumbling windows** -- Non-overlapping, fixed-size windows where each event belongs to exactly one bucket (e.g., 00:00-00:05, 00:05-00:10). These are the workhorse of time-series aggregation. They are memory-efficient because each event touches only one window, and they produce clean, non-redundant time series. The window boundaries are typically aligned to epoch time for consistency across nodes.

- **Sliding windows** -- Overlapping windows that advance by a step smaller than the window size, providing smoother trend lines at the cost of more computation. For example, a 10-minute window that slides every 1 minute produces a new result every minute, each covering the last 10 minutes. Each event belongs to (window_size / slide_interval) windows, increasing memory and CPU requirements proportionally.

- **Session windows** -- Dynamic windows driven by inactivity gaps; useful for user-session analytics. Unlike tumbling and sliding windows, session windows have no fixed size -- they grow as long as events keep arriving within the gap threshold. This makes them ideal for analyzing user behavior but harder to implement because the system must track and merge sessions that could span long, variable durations, and late events can cause previously separate sessions to merge.

- **Watermarks and late arrivals** -- A watermark tracks event-time progress; events arriving after the watermark may be dropped or handled by an allowed-lateness policy. Watermarks are typically derived from the minimum event time across all input partitions minus a configured bound. Setting the bound too tight causes data loss from dropped late events; setting it too loose delays result emission and increases state held in memory.

- **Incremental vs. full recomputation** -- Incremental aggregation (e.g., running sum, count, min, max) is O(1) per event because you only need the current aggregate state. Non-incremental aggregations (e.g., median, mode, exact distinct count) may need the full window's data to recompute on each trigger. Systems like Flink optimize for incremental aggregation by maintaining compact running state. For non-incremental aggregations, approximate data structures (T-Digest for percentiles, HLL for distinct count) offer a practical middle ground.

- **Roll-up hierarchy** -- Store fine-grained buckets (1 min) and merge them into coarser buckets (1 hour, 1 day) for long-range queries. This multi-resolution approach keeps recent data at high granularity for operational dashboards while compacting historical data for trend analysis. If the aggregations are mergeable (sums, counts, HLL sketches, T-Digests), roll-ups can be computed from existing buckets without re-reading raw events.

- **Trigger policies** -- Beyond watermark-based triggers, advanced streaming frameworks support early triggers (emit speculative results before the window closes for real-time visibility), on-time triggers (emit when the watermark passes the window end), and late triggers (update results when late events arrive). Accumulation modes control whether late firings replace, accumulate onto, or retract-and-replace previous results.

## Diagram

Events are assigned to buckets by event time; a window closes when the watermark passes its end, and late events go to a side output.

```mermaid
flowchart TD
    EV["Event (event_time)"] --> BK["Assign bucket: floor(event_time / size)"]
    BK --> OPEN{"Window still open?"}
    OPEN -->|"watermark < window end"| ACC["Update bucket aggregate"]
    OPEN -->|"closed, within allowed lateness"| UPD["Emit updated result"]
    OPEN -->|"closed, past lateness"| SIDE["Side output: late events"]
    ACC --> WM["Watermark advances"]
    WM --> CLOSE["Window closes: emit result"]
    CLOSE --> ROLL["Roll up: 1m to 5m to 1h to 1d"]
    UPD --> ROLL
```

## Sample Code

A tumbling-window aggregator that uses event time, a watermark, and allowed lateness.

```python
from collections import defaultdict

WINDOW = 60            # seconds per tumbling bucket
ALLOWED_LATENESS = 30  # seconds past the watermark we still accept events


class TumblingCounter:
    def __init__(self):
        self.buckets = defaultdict(int)   # bucket_start -> count
        self.watermark = 0                # max event time seen so far
        self.late = []                    # side output

    def add(self, event_time: int) -> None:
        start = event_time - event_time % WINDOW   # align to bucket boundary
        window_end = start + WINDOW
        # Too late: the window closed and the lateness grace is also over
        if self.watermark > window_end + ALLOWED_LATENESS:
            self.late.append(event_time)
            return
        self.buckets[start] += 1
        self.watermark = max(self.watermark, event_time)

    def closed_windows(self):
        # Windows whose end is behind the watermark are ready to emit
        return {s: c for s, c in sorted(self.buckets.items())
                if s + WINDOW <= self.watermark}


if __name__ == "__main__":
    t = TumblingCounter()
    for ts in [5, 20, 61, 75, 130, 100, 200, 10]:   # 100 is late but accepted; 10 is too late
        t.add(ts)
    print(t.closed_windows(), "late:", t.late)
```

## Bound the error at a window edge

Query the interval from second 15 inclusive to 75 exclusive. Whole-minute summaries overlap both ends. Including both buckets gives an upper bound for nonnegative counts while exact filtering removes outside events.

```python
events = [2, 14, 15, 60, 74, 75, 90]
print(sum(15 <= t < 75 for t in events))
print(sum(0 <= t < 120 for t in events))
```

```text
3
7
```

## Common Interview Questions

- What is the difference between event time and processing time, and why does it matter for windowed aggregation?
- How do watermarks work in a streaming system, and what happens when an event arrives after the watermark has passed its window?
- Design a real-time alerting system that triggers when the error rate exceeds 5% in any 5-minute sliding window.
- What are the trade-offs between tumbling and sliding windows for a monitoring dashboard?
- How would you implement a roll-up hierarchy that stores 1-minute buckets and merges them into hourly and daily aggregates?

## Real-World Examples

- **Apache Flink at Uber** -- Uber uses Flink's windowed aggregation for real-time surge pricing, computing ride demand per geohash cell in tumbling windows to detect supply-demand imbalances and trigger surge multipliers within seconds.
- **Prometheus** -- Uses fixed-size scrape intervals and recording rules to compute time-bucketed aggregates (rate, increase, histogram_quantile) for infrastructure monitoring and alerting, with configurable evaluation windows for alert rules.
- **Datadog** -- Aggregates billions of metric data points into time buckets at multiple resolutions (10s, 60s, 300s, 3600s), using roll-up hierarchies to serve dashboards and alerts at any zoom level with sub-second query latency.

## Review questions

**1. Does a one-minute time error bound imply a small count error?**

No. A burst inside the partial bucket can dominate the entire window.

**2. How can you recover exact boundaries?**

Use summaries for fully covered buckets and raw events for the partial edges.

## Useful Links

- [Apache Flink -- Windows](https://nightlies.apache.org/flink/flink-docs-stable/docs/dev/datastream/operators/windows/)
- [Apache Spark -- Structured Streaming Window Operations](https://spark.apache.org/docs/latest/structured-streaming-programming-guide.html#window-operations-on-event-time)
- [Google Cloud Dataflow -- Windowing](https://cloud.google.com/dataflow/docs/concepts/streaming-pipelines#windowing)
- [Kafka Streams -- Windowed Aggregation](https://kafka.apache.org/documentation/streams/developer-guide/dsl-api.html#windowing)
- [Tyler Akidau -- The World Beyond Batch: Streaming 101 (O'Reilly)](https://www.oreilly.com/radar/the-world-beyond-batch-streaming-101/)
