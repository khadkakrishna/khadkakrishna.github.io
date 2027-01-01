# Back-of-the-Envelope Capacity Planning

> **TLDR:** Back-of-the-envelope capacity planning uses rough but useful arithmetic to quickly determine whether a system design is feasible before investing in detailed analysis, preventing both over-provisioning and under-provisioning.

## Description

- Back-of-the-envelope capacity planning is the practice of making quick, approximate calculations about a system's resource requirements using simple arithmetic and well-known reference numbers
- The goal is not precision but feasibility: can this design handle the expected load with reasonable resources?
- Engineers who master this skill can quickly dismiss impractical designs, identify bottlenecks, and frame the right questions for deeper analysis
- The process typically starts with traffic estimation -- given user counts, activity patterns, and growth rate, you derive requests per second (RPS)
- For example, 10 million daily active users with an average of 20 requests per day yields roughly 2,300 RPS on average; accounting for peak-to-average ratios (often 2-5x) gives peak RPS
- These numbers immediately constrain the design: can a single server handle this, or do you need a distributed system?
- Storage estimation follows a similar pattern -- multiply record size by records per day by retention period
- A tweet-like system with 500 million posts per day, each averaging 500 bytes, generates about 250 GB per day or roughly 90 TB per year before replication and indexing overhead
- Bandwidth estimation combines request and response sizes with RPS to determine network throughput
- Memory estimation determines how much data can fit in RAM for caching
- These calculations are grounded by knowing standard latency numbers: L1 cache access at about 1 nanosecond, SSD read at about 100 microseconds, and a cross-continent network round-trip at about 150 milliseconds
- Growth projections extend these estimates over 1-3 years, ensuring the design has headroom
- A system that barely handles today's load will be in crisis within months, but over-provisioning by 100x wastes money
- The sweet spot is designing for 3-10x current load with a clear scaling path beyond that

## Types / Categories

- **Traffic estimation** converts user counts and activity patterns into requests per second (RPS), accounting for peak-to-average ratios.
- **Storage estimation** multiplies data size per record by record count and retention period to determine disk requirements.
- **Bandwidth estimation** combines payload sizes with RPS to determine network throughput needs.
- **Memory/cache estimation** determines what fraction of the dataset can fit in RAM and how much caching is needed to meet latency targets.
- **Compute estimation** translates RPS and per-request processing time into the number of server instances required.

## Key Concepts

- **Traffic estimation** starts with user counts and access patterns to derive requests per second (RPS). The calculation typically flows: daily active users multiplied by actions per user per day, divided by 86,400 seconds per day, then multiplied by a peak factor. Getting comfortable with this arithmetic makes it second nature.

- **Storage estimation** multiplies data size per record by the number of records over a retention period. Always account for overhead: indexes typically add 10-30% to raw data size, replication multiplies storage by the replication factor, and metadata (timestamps, IDs, foreign keys) adds up quickly at scale.

- **Bandwidth estimation** combines request/response sizes with RPS to determine network requirements. Internal bandwidth between services is often overlooked but can dominate costs in microservice architectures where a single user request fans out to many internal calls.

- **Memory estimation** determines how much data can be cached in RAM vs. must be served from disk. The 80/20 rule often applies: caching the 20% most-accessed data in RAM can serve 80% of requests without hitting disk, dramatically reducing latency.

- **Powers of two** and latency numbers every engineer should know (L1 cache: ~1ns, SSD read: ~100us, network round-trip: ~0.5ms) ground estimates in reality. These reference numbers prevent designs that are physically impossible, like expecting sub-millisecond latency for operations that require cross-continent network calls.

- **Growth projections** apply expected traffic increases over 1-3 years to ensure the design has headroom. A common practice is to design for 10x current load and have a plan (but not an implementation) for 100x. This balances preparedness with pragmatism.

## Diagram

Capacity estimation chains a few user-level assumptions into traffic, storage, bandwidth, memory, and server counts.

```mermaid
flowchart TD
    A["DAU and actions per user per day"] --> B["Daily requests"]
    B --> C["Average RPS = requests / 86,400"]
    C --> D["Peak RPS = average x peak factor"]
    D --> E["Servers = peak RPS / RPS per server"]
    B --> F["Daily writes x record size"]
    F --> G["Storage = daily bytes x retention x replication"]
    D --> H["Bandwidth = peak RPS x payload size"]
    B --> I["Hot set = 20% of daily data"]
    I --> J["Cache memory"]
    E --> K{"Fits budget and latency numbers?"}
    G --> K
    H --> K
    J --> K
```

## Sample Code

A reusable estimation script for a tweet-like service, with the assumptions listed at the top so they are easy to challenge.

```python
SECONDS_PER_DAY = 86_400

# --- Assumptions (state them out loud in an interview) ---
dau = 100_000_000
reads_per_user_per_day = 50
writes_per_user_per_day = 2
peak_factor = 3
bytes_per_post = 500
media_ratio, avg_media_bytes = 0.1, 200_000   # 10% of posts carry an image
retention_years, replication = 5, 3
rps_per_server = 2_000
hot_fraction = 0.2                              # 80/20 rule for cache sizing

def human(n: float) -> str:
    for unit in ("B", "KB", "MB", "GB", "TB", "PB"):
        if n < 1000:
            return f"{n:,.1f} {unit}"
        n /= 1000
    return f"{n:,.1f} EB"

read_rps = dau * reads_per_user_per_day / SECONDS_PER_DAY
write_rps = dau * writes_per_user_per_day / SECONDS_PER_DAY
peak_rps = (read_rps + write_rps) * peak_factor

daily_posts = dau * writes_per_user_per_day
daily_bytes = daily_posts * (bytes_per_post + media_ratio * avg_media_bytes)
total_storage = daily_bytes * 365 * retention_years * replication

print(f"avg read RPS {read_rps:,.0f}, write RPS {write_rps:,.0f}, peak {peak_rps:,.0f}")
print(f"servers needed (no headroom): {peak_rps / rps_per_server:,.0f}")
print(f"daily ingest: {human(daily_bytes)}, {retention_years}y x{replication}: {human(total_storage)}")
print(f"cache for hot set: {human(daily_bytes * hot_fraction)}")
```

## Size for a burst and a failure

Average traffic gives a baseline. Multiply by the assumed peak factor, use measured per-node throughput at the latency objective and reserve one node for failure.

```python
from math import ceil
average = 8640000 / 86400
peak = average * 6
print(average, peak, ceil(peak / 220) + 1)
```

```text
100.0 600.0 4
```

## Common Interview Questions

- Estimate the storage requirements for a system that stores 1 billion images with an average size of 200KB, retained for 5 years.
- How many servers would you need to handle 100,000 requests per second if each server can handle 1,000 RPS?
- Walk through a capacity estimate for a URL shortener with 100 million new URLs per month.
- Why is it important to distinguish between average and peak traffic in capacity planning?
- How would you estimate the cache size needed to achieve a 95% hit rate for a social media feed?

## Real-World Examples

- **Google search:** Google processes roughly 100,000 searches per second. Back-of-the-envelope math on index size, per-query compute, and global latency targets directly shaped the design of Bigtable, GFS, and their data center placement strategy.
- **Instagram photo storage:** When Instagram hit 1 billion users, engineers estimated storage needs by multiplying average photo size by photos per user per day, leading them to build a custom storage layer on top of S3 and a CDN architecture to serve images with low latency.
- **Slack message storage:** Slack engineers estimate that their system handles billions of messages per day, and capacity planning for message storage, search indexing, and real-time delivery shaped their decision to use a combination of MySQL sharding and Solr indexing.

## Review questions

**1. What breaks if peak traffic triples?**

Three surviving nodes supply only 660 requests per second against 1,800. Revisit the peak assumption.

**2. Why benchmark at the latency target?**

Maximum throughput near saturation may include more queueing than the service permits.

## Useful Links

- [Jeff Dean — Latency Numbers Every Programmer Should Know](https://gist.github.com/jboner/2841832)
- [The System Design Primer — Back of the Envelope Calculations](https://github.com/donnemartin/system-design-primer#back-of-the-envelope-calculations)
- [High Scalability — Numbers Everyone Should Know](http://highscalability.com/blog/2011/1/26/google-pro-tip-use-back-of-the-envelope-calculations-to-choo.html)
- [Google SRE Book — Practical Alerting (Chapter 6)](https://sre.google/sre-book/practical-alerting/)
