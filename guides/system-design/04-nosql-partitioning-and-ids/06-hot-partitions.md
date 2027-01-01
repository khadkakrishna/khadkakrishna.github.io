# Hot Partitions

> **TLDR:** A hot partition occurs when one shard receives disproportionately more traffic than others, creating a bottleneck that limits the scalability of the entire system -- prevention through thoughtful key design is far easier than remediation after the fact.

## Description

- A hot partition (also called a hot spot or hot shard) occurs when a single partition receives significantly higher volume of reads, writes, or both compared to other partitions. Because each partition has finite capacity, a hot partition becomes a bottleneck that limits the throughput and latency of the entire system.
- Adding more partitions does not help if all the traffic continues to flow to one.
- The root cause is almost always the partition key. Low cardinality (few distinct values), skewed distribution (a few values appear far more often), or temporal clustering (recent timestamps all hash to the same partition) make hot spots inevitable.
- Common examples include: using a date as a partition key for time-series data, using a celebrity's user ID in a social media system, using a country code in a globally distributed system, or using a sequential ID that concentrates writes on the last range partition.
- Detection requires partition-level monitoring, not just aggregate cluster metrics. Key symptoms include elevated p99 latency, throttled writes, and uneven disk utilization across nodes.
- Without partition-level monitoring, hot partitions can be misdiagnosed as general capacity issues, leading to wasteful and ineffective scaling of the entire cluster.
- Mitigating hot partitions after they occur is significantly harder than preventing them. Prevention focuses on choosing high-cardinality, well-distributed partition keys aligned with access patterns.
- Mitigation strategies include key salting (distributing writes across multiple partitions), write sharding with read aggregation (splitting a hot key across N sub-partitions), and caching hot keys in a layer like Redis before they reach the database.
- The fundamental design principle is: design your partition key for the worst case, not the average case. Accept increased complexity in your data model in exchange for predictable performance at scale.

## When to Use / When to Avoid

- **Apply hot-partition mitigation when you have celebrity or viral-content patterns:** Social media likes, view counts, and engagement metrics for popular content will naturally concentrate on a single partition key. Shard the counter across multiple partitions and aggregate on read.
- **Apply mitigation for time-series data with timestamp-based keys:** If today's data always lands on the same partition, prefix the key with a hash or add synthetic partition buckets (e.g., `sensor_id + time_bucket`) to distribute writes temporally.
- **Apply mitigation for event-driven spikes:** Flash sales, product launches, and breaking news events create sudden, extreme load concentration. Pre-shard anticipated hot keys before the event rather than reacting after throttling begins.
- **Avoid over-engineering partition keys for uniformly distributed workloads:** If your access patterns are naturally well-distributed (e.g., per-user data where users are roughly equal in activity), adding salting or sharding complexity is unnecessary overhead.
- **Avoid mitigation strategies that sacrifice query correctness:** Some approaches (like write sharding counters) introduce temporary inconsistency. Ensure the business logic can tolerate this -- a social media like count can be approximately correct, but a financial balance cannot.

## Key Concepts

- **Causes of hot partitions:** Hot partitions arise from three primary causes: low-cardinality partition keys (partitioning by day means only one active partition at any time), skewed key distribution (partitioning by user ID when a small number of users generate most of the traffic), and temporal access patterns (recent data is accessed far more frequently than historical data, concentrating load on the partition holding the latest data). Understanding the specific cause is essential for choosing the right mitigation strategy.

- **Detection:** Effective detection requires partition-level monitoring, not just aggregate cluster metrics. Key indicators include per-partition request rates, per-partition latency percentiles (especially p99 and p999), per-partition storage size, and throttling events. DynamoDB CloudWatch metrics expose consumed read/write capacity per partition. Cassandra's `nodetool tablehistograms` and `nodetool tablestats` show per-table (and indirectly per-partition) latency distributions. Bigtable's Key Visualizer provides a graphical heat map of access patterns. Setting up alerting on partition-level metrics is critical for early detection.

- **Mitigation -- key salting:** Key salting appends a random or deterministic suffix to the partition key to distribute what would be a single hot key across multiple partitions. For example, instead of partition key `celebrity_user_123`, use `celebrity_user_123#0` through `celebrity_user_123#9` to spread writes across 10 partitions. The trade-off is that reads for this key must now query all 10 partitions and aggregate the results. Deterministic salting (using a hash of a secondary attribute) is often preferred over random salting because it makes reads more predictable.

- **Mitigation -- write sharding with aggregation:** For counters and accumulators (like view count, like count, or inventory), write sharding splits the counter across N sub-keys and increments a random sub-key on each write. Reads sum all N sub-keys to get the total. This pattern, used extensively by DynamoDB and Bigtable practitioners, converts a single hot write into N distributed writes at the cost of N reads for aggregation. The aggregation can be further optimized by caching the computed total and invalidating it periodically rather than re-aggregating on every read.

- **Mitigation -- caching and request coalescing:** For read-hot partitions (a popular item page, a viral tweet), placing a cache (Redis, Memcached) in front of the database absorbs the vast majority of read traffic before it reaches the hot partition. Request coalescing (also called request collapsing or thundering herd prevention) groups multiple concurrent requests for the same key into a single database query, further reducing load. This is particularly effective for read-heavy hot spots and is simpler to implement than key-level sharding.

- **Design principle -- plan for the tail:** The most dangerous hot partitions are not the ones you can predict (those you design around) but the ones that emerge unexpectedly -- a viral moment, a bot attack, or an unforeseen access pattern. Design your partition scheme to gracefully degrade under extreme skew rather than collapsing. This means setting per-partition rate limits, implementing circuit breakers, and having runbooks for emergency repartitioning. The best systems handle hot partitions automatically (DynamoDB adaptive capacity, Bigtable tablet splitting) rather than requiring manual intervention.

- **Monitoring and alerting:** Proactive monitoring is the first line of defense against hot partitions. Track the ratio between the hottest partition's load and the average partition load (the "skew ratio"). A skew ratio above 2-3x in a system with many partitions is a warning sign. Alert on per-partition throttling events, latency spikes, and storage growth rate anomalies. Many teams build custom dashboards that visualize the distribution of requests across partitions as a histogram or heat map to quickly identify emerging hot spots.

## Diagram

A celebrity key overloads one partition until key salting spreads its writes across several sub-keys.

```mermaid
flowchart LR
    subgraph BEFORE["Before: key = celebrity_42"]
        W1["Writers"] --> HP["Partition A: 95% of traffic, throttled"]
        W1 -.-> P2["Partition B: idle"]
        W1 -.-> P3["Partition C: idle"]
    end
    subgraph AFTER["After: key = celebrity_42#salt(0..2)"]
        W2["Writers"] --> A1["Partition A: celebrity_42#0"]
        W2 --> B1["Partition B: celebrity_42#1"]
        W2 --> C1["Partition C: celebrity_42#2"]
    end
    BEFORE --> AFTER
```

## Sample Code

This Python snippet applies write sharding by salting a hot key and merges the sub-keys on read.

```python
import random
from collections import Counter

SALT_BUCKETS = 8   # size to expected peak write rate / per-partition limit

def write_key(entity_id: str, hot: bool) -> str:
    # Only salt keys known to be hot; cold keys stay single-partition for cheap reads
    if hot:
        return f"{entity_id}#{random.randrange(SALT_BUCKETS)}"
    return entity_id

def read_keys(entity_id: str, hot: bool) -> list[str]:
    # Reads for a salted key must fan out and merge in the application
    if hot:
        return [f"{entity_id}#{i}" for i in range(SALT_BUCKETS)]
    return [entity_id]

def simulate(n: int, hot: bool) -> Counter:
    return Counter(write_key("celebrity_42", hot) for _ in range(n))

if __name__ == "__main__":
    print("unsalted:", simulate(10_000, hot=False))   # one key takes everything
    print("salted:  ", simulate(10_000, hot=True))    # ~1250 writes per sub-key
    print(read_keys("celebrity_42", hot=True))
```

## Find overload hidden by a low mean

A four-partition system has capacity for 300 writes per partition. One campaign supplies most traffic. Spare capacity elsewhere cannot process writes addressed to its partition without rerouting.

```python
load = [690, 110, 100, 100]
print(sum(load) / len(load))
print([max(0, x - 300) for x in load])
```

```text
250.0
[390, 0, 0, 0]
```

## Common Interview Questions

- **How would you handle a "celebrity problem" in a social media system?** When a celebrity with millions of followers posts, the read and write load on their partition spikes enormously. Solution: shard their data across multiple partitions using key salting (e.g., `user_123#shard_0` through `user_123#shard_15`), cache their content aggressively in Redis/CDN, use fan-out-on-write to pre-distribute their posts to follower timelines, and implement request coalescing to batch identical read requests.

- **What causes hot partitions in DynamoDB, and how do you fix them?** Hot partitions in DynamoDB occur when a single partition key receives more than 3,000 RCUs or 1,000 WCUs per second. Causes include low-cardinality keys, time-based keys, and skewed access patterns. Fixes include redesigning the partition key for higher cardinality, using composite keys (adding a sort key prefix), enabling DynamoDB Adaptive Capacity (which borrows unused capacity from cold partitions), and implementing write sharding for hot counters.

- **How do you design a partition key for time-series data?** Never use a bare timestamp as the partition key, as all writes will concentrate on the current time period. Instead, use a composite key combining a high-cardinality attribute (device ID, sensor ID, region) with a time bucket (hour, day). For example, `sensor_42#2024-01-15T14` distributes writes across sensors while keeping a sensor's data within a time bucket on one partition for efficient range queries.

- **How would you handle a flash sale with millions of users accessing the same product page?** Layer multiple strategies: (1) cache the product page in CDN and Redis with a short TTL, (2) implement request coalescing at the application layer to batch concurrent identical DB reads, (3) pre-shard the inventory counter across multiple partitions, (4) use a distributed lock or queue for inventory decrement operations, and (5) serve slightly stale data for read-only fields like product description while maintaining strong consistency only for inventory count.

## Real-World Examples

- **Instagram's like counter system** encounters extreme hot-partition scenarios when celebrity posts go viral. A single post can receive millions of likes in minutes. Instagram uses a write-sharding approach: like counts for popular posts are distributed across multiple counter shards, and the total is aggregated asynchronously. The displayed count may lag slightly behind the true count, but this trade-off is acceptable for the use case and prevents any single database partition from becoming a bottleneck.

- **DynamoDB Adaptive Capacity** was introduced by AWS to automatically mitigate hot partitions. When one partition receives more traffic than its allocated throughput, DynamoDB borrows unused capacity from other partitions on the same table, effectively redistributing capacity to where it is needed. This reduced (but did not eliminate) the need for careful partition key design. In extreme cases, DynamoDB will also automatically split hot partitions into smaller ones.

- **Google Bigtable's tablet splitting** provides automatic hot partition remediation. When Bigtable detects that a tablet (partition) is receiving disproportionate load, it automatically splits the tablet into two smaller tablets and redistributes them across tablet servers. This happens transparently to the application. However, Bigtable's documentation still emphasizes the importance of good row key design because rapid splitting and rebalancing consume resources and cause temporary latency increases.

## Review questions

**1. How many writes queue each second?**

The first partition accumulates 390 while the others stay under capacity.

**2. Why can salting change correctness?**

Writes for one logical key lose a single order. Use mergeable partial counts or preserve a separate sequencer.

## Useful Links

- [AWS DynamoDB: Best Practices for Partition Keys](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/bp-partition-key-design.html)
- [Google Cloud Bigtable: Schema Design for Time Series](https://cloud.google.com/bigtable/docs/schema-design-time-series)
- [Instagram Engineering: Sharding IDs at Instagram](https://instagram-engineering.com/sharding-ids-at-instagram-1cf5a71e5a5c)
- [Wikipedia: Partition (database)](https://en.wikipedia.org/wiki/Partition_(database))
