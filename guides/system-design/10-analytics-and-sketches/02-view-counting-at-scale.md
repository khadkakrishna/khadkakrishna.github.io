# View Counting at Scale

> **TLDR:** View counting tracks how many times content has been seen across billions of daily events, requiring a two-phase architecture -- a fast approximate counter for real-time display and a validated batch pipeline for audited totals -- with deduplication and fraud filtering at every stage.

## Description

- View counting tracks how many times a piece of content -- a video, article, product listing, or user profile -- has been seen. On platforms like YouTube, Netflix, or TikTok, this means ingesting billions of view events per day.
- The displayed count must stay reasonably fresh while preventing inflation from bots, page refreshes, or coordinated manipulation.
- On the write path, every view generates an event that must be captured with low latency and high durability. A single viral video can receive millions of views per minute, creating an extreme hot-key problem.
- Sharded counters, in-memory accumulators, and streaming pipelines work together to absorb this write load without bottlenecking on a single row or partition.
- On the read path, users expect view counts that reflect reality within seconds. However, the "real" count requires deduplication, bot filtering, and policy enforcement (e.g., minimum watch-time thresholds).
- Most systems use a two-phase architecture: a fast path using Redis or an in-memory counter that increments optimistically, and a slow path running a batch or micro-batch pipeline to produce the audited, reconciled count.
- Fraud and invalid traffic (IVT) detection is critical because ad-supported platforms need accurate view counts since advertisers pay per view.
- Systems use a layered defense: IP-based rate limiting, device fingerprinting, behavioral heuristics, CAPTCHAs, and machine learning classifiers that flag suspicious patterns.
- YouTube's famous "301 freeze" -- where the public count paused at 301 while the backend validated views -- illustrated the tension between fast and audited counts perfectly.
- Modern systems have largely eliminated visible freezes by using streaming validation pipelines that narrow the gap between fast and slow paths to seconds rather than hours.

## Types / Categories

- **Raw view count** -- Every page load or content render increments the counter, regardless of watch time or engagement; the simplest but least meaningful metric.
- **Qualified view count** -- Only views that meet a minimum threshold (e.g., 30 seconds of watch time, or 50% of the article scrolled) are counted, better reflecting genuine engagement.
- **Unique view count** -- Counts distinct users who viewed the content, requiring deduplication via cookies, device IDs, or login sessions; often implemented with HyperLogLog.
- **Monetized view count** -- The subset of views that qualify for ad revenue, subject to the strictest fraud filtering and auditing standards (e.g., MRC-accredited counts).
- **Real-time vs. reconciled count** -- The fast-path number shown to users versus the batch-validated number used for billing and analytics; they converge over time.

## Key Concepts

- **Deduplication window** -- Ignore repeated views from the same user within a short time window (e.g., 30 seconds) to prevent artificial inflation. This is typically implemented with a sliding-window bloom filter or a time-bucketed set in Redis. The window length is a policy decision: too short and refreshes get counted, too long and legitimate re-views are lost.

- **Two-phase counting** -- Use a fast path (in-memory counter or Redis) for the real-time display and a slow path (batch pipeline) for the audited, exact count. The fast path is optimistic -- it may temporarily overcount. The slow path reconciles by replaying raw events through deduplication, fraud filtering, and policy rules, then updates the canonical count.

- **Bot and fraud filtering** -- Strip invalid traffic (IVT) before incrementing the count using heuristics, CAPTCHAs, and ML classifiers. This is an arms race: bot authors continuously evolve their techniques, so detection models must be retrained regularly. Major platforms maintain dedicated anti-fraud teams and use multi-signal scoring (IP reputation, TLS fingerprint, behavioral patterns, device attestation).

- **Sharded counters** -- Partition the counter for a single video across multiple shards to handle write hot-spots. When a video goes viral, write traffic concentrates on one key; sharding distributes this load. The total count is the sum of all shards, which adds a small read-amplification cost.

- **Consistency trade-offs** -- YouTube famously froze the count at 301 while it validated views, illustrating the tension between speed and accuracy. Modern systems use streaming validation to reduce this gap, but the principle remains: there is always a lag between the event happening and the count being trustworthy.

- **Event streaming** -- Ingest raw view events into Kafka or Kinesis, then aggregate downstream with Flink or Spark Streaming. This decouples the ingestion rate from the aggregation rate and provides a durable log for replay and reprocessing when business rules change.

## Diagram

View events fan out into a fast approximate path for the displayed count and a validated batch path that reconciles it.

```mermaid
flowchart TD
    V["Viewer"] --> E["Edge / API"]
    E --> RL["Rate limit + dedupe (IP, device)"]
    RL --> F["Fast path: Redis INCR"]
    RL --> K["Kafka: raw view events"]
    F --> D["Displayed count (approximate)"]
    K --> FR["Fraud / IVT filter"]
    FR --> Q["Qualified-view check (watch time)"]
    Q --> B["Batch or micro-batch aggregation"]
    B --> A["Audited count store"]
    A -->|"reconcile"| F
    A --> BILL["Billing and analytics"]
```

## Sample Code

A two-phase view counter: a fast Redis counter with per-viewer dedupe, plus a reconcile step that overwrites it with the audited total.

```python
import redis

r = redis.Redis()
DEDUPE_TTL = 30 * 60  # one view per viewer per video per 30 minutes


def record_view(video_id: str, viewer_id: str) -> bool:
    """Fast path: optimistic increment, deduped with SET NX + TTL."""
    seen_key = f"seen:{video_id}:{viewer_id}"
    # NX makes the dedupe atomic; returns None if the key already exists
    if not r.set(seen_key, 1, nx=True, ex=DEDUPE_TTL):
        return False
    r.incr(f"views:fast:{video_id}")
    # Also emit the raw event so the slow path can audit it
    r.xadd("views:events", {"video": video_id, "viewer": viewer_id})
    return True


def reconcile(video_id: str, audited_total: int) -> None:
    """Slow path: the batch pipeline publishes the validated count."""
    pipe = r.pipeline()
    pipe.set(f"views:audited:{video_id}", audited_total)
    # Reset the fast counter to the audited base; the fast counter then
    # represents only views that arrived since the last audit
    pipe.set(f"views:fast:{video_id}", 0)
    pipe.execute()


def displayed_count(video_id: str) -> int:
    audited = int(r.get(f"views:audited:{video_id}") or 0)
    fresh = int(r.get(f"views:fast:{video_id}") or 0)
    return audited + fresh  # audited base + optimistic delta
```

## Distinguish starts from qualified views

A playback sends multiple progress reports. Count a view once per playback when cumulative watch time crosses ten seconds. Two playbacks by one viewer may both qualify.

```python
reports = [("p1", 4), ("p1", 10), ("p1", 12), ("p2", 9)]
qualified = {p for p, seconds in reports if seconds >= 10}
print(len({p for p, _ in reports}), len(qualified))
```

```text
2 1
```

## Common Interview Questions

- Design a view counting system for YouTube that handles 100,000 views per second for a viral video.
- How would you deduplicate view events in a distributed system without a centralized database?
- Explain the two-phase counting approach and why both phases are necessary.
- How would you detect and filter bot traffic from legitimate views?
- What consistency guarantees would you provide for the displayed view count, and how would you communicate them to users?

## Real-World Examples

- **YouTube** -- Uses a two-phase system with a fast Redis-backed counter for display and a MapReduce/Dataflow batch pipeline for reconciled counts. Historically froze counts at 301 during validation; now uses near-real-time streaming validation.
- **Netflix** -- Tracks viewing events through a Kafka-based pipeline into their data warehouse. View counts power both user-facing metrics ("Top 10" lists) and internal content valuation models, with different accuracy requirements for each.
- **TikTok** -- Ingests billions of view events daily across a global CDN, using edge-level pre-aggregation and a multi-tier deduplication pipeline to produce both real-time trending signals and audited creator analytics.

## Review questions

**1. Why avoid summing the reports for p1?**

The durations are cumulative. Adding them counts earlier watch time repeatedly.

**2. What would a unique-viewer metric require?**

A separate permitted viewer identity and a defined window for distinct counting.

## Useful Links

- [YouTube Engineering -- Counting Views at YouTube](https://blog.youtube/inside-youtube/youtube-now-defaults-to-mobile/)
- [Numberphile -- Why Do YouTube Views Freeze at 301?](https://www.youtube.com/watch?v=oIkhgagvrjI)
- [Apache Flink -- Streaming Aggregation](https://nightlies.apache.org/flink/flink-docs-stable/docs/dev/datastream/operators/overview/)
- [High Scalability -- YouTube Architecture](http://highscalability.com/youtube-architecture)
