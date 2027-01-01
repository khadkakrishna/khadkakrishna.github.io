# Cache Availability and Database Fallback

> **TLDR:** When a cache layer becomes unavailable, the system must gracefully fall back to the database without overwhelming it, using circuit breakers, stale data serving, cache warming, and multi-tier caching strategies.

## Description

- Cache availability is a critical aspect of system reliability because most applications are designed with the assumption that the cache absorbs the majority of read traffic.
- When the cache becomes unavailable -- whether due to node failure, network partition, deployment rollout, or memory exhaustion -- the full read load suddenly falls through to the database.
- If the database is not provisioned to handle this load (and it typically is not), the result is cascading failure: connection pools exhaust, query latency spikes, timeouts propagate upstream, and the system effectively goes down.
- The circuit breaker pattern is a foundational defense, monitoring error rate and latency of cache operations and "opening" when failures exceed a threshold to bypass the cache entirely or return fallback responses.
- After a cooldown period, the circuit enters a "half-open" state, allowing probe requests to test whether the cache has recovered before fully resuming normal caching.
- Stale-while-revalidate is a strategy where the system continues to serve an expired cache entry while asynchronously refreshing it in the background, which is often preferable to returning errors when the backend is slow or unavailable.
- This pattern requires maintaining stale values beyond their TTL using separate "soft TTL" and "hard TTL" thresholds.
- Cache warming is the process of pre-populating the cache with expected hot data before it starts serving traffic, preventing a "cold start" with 0% hit ratio from overwhelming the database.
- Warming strategies include replaying recent access logs, batch-loading top N keys, canary warming with gradual traffic shifting, or maintaining warm standby caches.
- Multi-tier caching ties these concepts together: an L1 in-process cache continues serving hot data even when the L2 distributed cache goes down, while rate limiting and request shedding protect the database from the remaining misses.
- Graceful degradation means the system continues to function with reduced freshness, slower response times, or limited features rather than failing completely.

## When to Use / When to Avoid

- **Use fallback-to-database** when the cached data can be recomputed from the primary data store and the database has sufficient capacity to handle a temporary increase in read load. This is the default pattern for most cache-aside implementations.

- **Use circuit breakers** when cache failures are intermittent or transient (e.g., network blips, node restarts) and you want to prevent the application from wasting time on failing cache operations. Avoid circuit breakers if the "open" state would itself cause a worse outcome than retrying (e.g., if bypassing the cache guarantees a database overload).

- **Use stale-while-revalidate** when serving slightly outdated data is acceptable and preferable to returning errors. This is appropriate for product catalogs, news feeds, dashboards, and configuration data. Avoid it for data that must be strictly consistent, such as account balances or inventory during checkout.

- **Use cache warming** before deploying a new cache cluster, after a cache flush, or during blue-green deployments. Avoid warming if the working set is unpredictable (warming the wrong data wastes time and memory) or if the cache is designed for lazy population.

- **Use multi-tier caching** in systems with high read throughput where a single cache layer represents a single point of failure. The additional complexity of managing multiple tiers is justified when the cost of cache unavailability is high.

- **Avoid over-engineering fallback paths** in systems where cache misses are cheap (e.g., the database is fast and underutilized) or where the data is inherently uncacheable. Adding circuit breakers and stale-serving logic to a system that does not need it introduces unnecessary complexity.

## Key Concepts

- **Fallback to database:** When the cache is unavailable or returns a miss, the application queries the database directly. The key challenge is ensuring the database can handle the additional load. Techniques include connection pooling, query queuing, request deduplication (coalescing multiple identical queries into one), and adaptive concurrency limits that throttle database access when latency exceeds a threshold.

- **Circuit breaker pattern:** Inspired by electrical circuit breakers, this pattern monitors the health of the cache connection and "trips" when failures exceed a threshold. In the open state, cache operations are skipped entirely, reducing latency and preventing cascading failures. The half-open state allows a controlled number of test requests to determine if the cache has recovered. Libraries like Resilience4j (Java), Polly (.NET), and Hystrix (legacy) provide mature circuit breaker implementations.

- **Stale-while-revalidate:** This strategy decouples the freshness of the cached value from its availability. By serving stale data while asynchronously refreshing it, the system avoids blocking user requests on cache misses or backend slowness. Implementation requires tracking both the creation time and the soft-TTL of each entry, and triggering a background refresh when the soft-TTL is exceeded but the hard-TTL has not yet elapsed. The HTTP specification formalizes this as the `stale-while-revalidate` cache-control extension.

- **Cache warming:** Pre-populating the cache before it serves production traffic prevents the cold-start problem. Effective warming requires knowing which keys will be hot, which can be determined from access logs, analytics, or domain knowledge. Warming can be incremental (gradually shifting traffic) or batch (loading a snapshot). Redis supports warming via `RESTORE` commands from RDB dumps, and application-level warmers can run as standalone jobs that query the database and populate the cache.

- **Multi-tier caching:** Layering multiple caches -- typically an L1 in-process cache and an L2 distributed cache -- provides redundancy and performance isolation. If the L2 layer fails, the L1 layer continues serving a subset of requests (bounded by its smaller capacity). Multi-tier caching also reduces network round trips for the hottest keys, since L1 hits avoid the L2 entirely. The trade-off is increased complexity in cache invalidation, which must propagate across all tiers.

- **Graceful degradation:** A system degrades gracefully when it continues to provide core functionality -- potentially with reduced quality, speed, or features -- rather than failing entirely when a dependency is unavailable. For caching, graceful degradation might mean serving stale data, reducing personalization, disabling non-critical features that depend on cached data, or switching to a simpler algorithm that does not require cache lookups. Designing for graceful degradation requires identifying which data is critical versus best-effort and building fallback paths for each.

- **Connection pool management during cache failures:** When the cache goes down and all requests fall through to the database, the database connection pool can be exhausted within seconds. Setting maximum concurrency limits on database access (e.g., using a semaphore or adaptive concurrency limiter like Netflix's concurrency-limits library) prevents the database from being overwhelmed. Excess requests are either queued, returned with a cached stale value, or rejected with a meaningful error message.

## Diagram

A circuit breaker around the cache trips open after repeated failures, sends traffic to the database fallback, and probes for recovery in a half-open state.

```mermaid
stateDiagram-v2
    [*] --> Closed
    Closed --> Closed: cache call succeeds
    Closed --> Open: failures reach threshold
    Open --> Open: skip cache, serve L1 or stale data, DB behind semaphore
    Open --> HalfOpen: cooldown elapsed
    HalfOpen --> Closed: probe succeeds
    HalfOpen --> Open: probe fails
```

## Sample Code

This Python reader wraps the cache in a circuit breaker, serves stale entries between a soft and hard TTL, and caps concurrent database fallbacks with a semaphore.

```python
import threading
import time

class CircuitBreaker:
    def __init__(self, max_failures=5, cooldown=10.0):
        self.max_failures, self.cooldown = max_failures, cooldown
        self.failures, self.opened_at = 0, None

    def allow(self) -> bool:
        if self.opened_at is None:
            return True                                    # closed
        return time.monotonic() - self.opened_at >= self.cooldown  # half-open probe

    def record(self, ok: bool):
        if ok:
            self.failures, self.opened_at = 0, None
        else:
            self.failures += 1
            if self.failures >= self.max_failures:
                self.opened_at = time.monotonic()          # (re)open

breaker = CircuitBreaker()
db_slots = threading.BoundedSemaphore(20)   # protect DB connection pool
local = {}                                  # L1: key -> (value, stored_at)

def read(key, cache, load_db, soft_ttl=60, hard_ttl=600):
    if breaker.allow():
        try:
            value = cache.get(key)
            breaker.record(True)
            if value is not None:
                return value
        except Exception:
            breaker.record(False)
    entry = local.get(key)                  # cache down or missed: try L1 / stale copy
    if entry and time.monotonic() - entry[1] < hard_ttl:
        if time.monotonic() - entry[1] > soft_ttl:
            pass                            # stale-while-revalidate: trigger async refresh here
        return entry[0]
    if not db_slots.acquire(blocking=False):
        raise RuntimeError("shedding load: database at concurrency limit")
    try:
        value = load_db(key)
        local[key] = (value, time.monotonic())
        return value
    finally:
        db_slots.release()
```

## Bound database fallback

A cache outage exposes the origin to the full read stream. Reserve database slots for writes and interactive work before admitting fallback reads. Numbers represent sustainable operations per second.

```python
capacity, reserved = 1200, 450
for offered in [400, 5000]:
    admit = min(offered, capacity - reserved)
    print(admit, offered - admit)
```

```text
400 0
750 4250
```

## Common Interview Questions

1. **Your Redis cluster goes down during peak traffic. Walk me through what happens and how your system should handle it.** Describe the cascade: all cache misses hit the database, connection pools exhaust, latency spikes, upstream timeouts. Then discuss defenses: circuit breaker trips, L1 cache absorbs some load, rate limiting protects the database, stale data is served where possible, and alerting pages the on-call engineer.

2. **Explain the circuit breaker pattern and its three states.** Closed (normal operation, monitoring errors), Open (cache calls are skipped after error threshold is exceeded), Half-Open (a limited number of probe requests test recovery). Discuss configuration parameters: error threshold, timeout duration, probe count, and the importance of tuning these to the specific failure mode.

3. **What is the cold cache problem and how do you mitigate it?** A freshly started or flushed cache has no data, so every request is a miss. Discuss warming strategies: replaying access logs, batch-loading hot keys, canary warming (gradually shifting traffic), and maintaining warm standby caches. Mention that blue-green deployments and cache fleet rolling restarts require warming coordination.

4. **How would you implement stale-while-revalidate at the application level?** Store each cache entry with both a soft TTL (freshness target) and a hard TTL (maximum staleness). On read, if the soft TTL has expired but the hard TTL has not, return the stale value and enqueue an asynchronous background refresh. If the hard TTL has expired, treat it as a full miss. Discuss how to prevent multiple background refreshes for the same key.

5. **How do you design a multi-tier caching architecture for high availability?** L1 in-process (Caffeine/Guava) for the hottest keys, L2 distributed (Redis Cluster with replicas) for the shared working set, database as the ultimate fallback. Discuss invalidation propagation (L2 invalidation triggers L1 eviction via pub/sub), consistency trade-offs between tiers, and how each tier handles the failure of the tier below it.

## Real-World Examples

- **Netflix's EVCache and global caching:** Netflix built EVCache on top of Memcached to provide a globally replicated caching layer. Each AWS region has its own EVCache cluster, and writes are replicated asynchronously across regions. If a regional cache cluster goes down, the application falls back to cross-region cache reads (with higher latency) before hitting the database. Netflix also implements stale-while-revalidate for movie metadata, serving recently expired entries while refreshing them asynchronously.

- **AWS ElastiCache Multi-AZ with automatic failover:** AWS ElastiCache for Redis supports Multi-AZ deployments where a replica in a different availability zone is automatically promoted to primary if the primary node fails. The failover typically completes within 30-60 seconds. During the failover window, applications experience cache misses that fall through to the database. AWS recommends combining ElastiCache with connection pooling and circuit breakers to ride through the failover period gracefully.

- **E-commerce flash sale with cache warming:** Before a major flash sale event, an e-commerce platform runs a cache warming job that pre-loads product details, pricing, and inventory for all sale items into Redis. The warming job runs 15 minutes before the sale starts, ensuring a warm cache when traffic spikes. A circuit breaker protects the database during the sale: if Redis latency exceeds 50ms (indicating degradation), the circuit opens and the application serves cached responses from the L1 in-process cache with extended staleness tolerance.

## Review questions

**1. What happens to the 4,250 excess reads?**

Serve permitted stale data or reject them explicitly. An unbounded queue postpones overload.

**2. Why limit per-key loads too?**

Concurrent misses for one hot value can exhaust the entire budget before any refill completes.

## Useful Links

- [Netflix: Caching for a Global Netflix](https://netflixtechblog.com/caching-for-a-global-netflix-7bcc457012f1)
- [AWS: ElastiCache Best Practices](https://docs.aws.amazon.com/AmazonElastiCache/latest/red-ug/BestPractices.html)
- [Martin Fowler: Circuit Breaker](https://martinfowler.com/bliki/CircuitBreaker.html)
- [Facebook: Scaling Memcache at Facebook](https://research.facebook.com/publications/scaling-memcache-at-facebook/)
- [Wikipedia: Graceful degradation](https://en.wikipedia.org/wiki/Graceful_degradation)
