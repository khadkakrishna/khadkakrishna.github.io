# TTL Expiration and Cache Reapers (with Code)

> **TLDR:** TTL (Time-to-Live) expiration bounds how long cached data can remain stale, while cache reapers are background processes that actively scan for and remove expired entries to reclaim memory.

## Description

- Time-to-Live (TTL) expiration is the primary mechanism by which caching systems enforce data freshness, assigning each cache entry a duration after which it is considered stale and should no longer be served.
- TTL provides a contract between the cache and the rest of the system: no matter what happens with explicit invalidation, a cached entry will never be served beyond its TTL, simplifying reasoning about consistency.
- With lazy (passive) expiration, an expired entry is not removed until a client attempts to read it -- the cache checks the TTL at read time and treats expired entries as a miss.
- Lazy expiration is simple with no background overhead, but entries written once and never read again remain in memory indefinitely, consuming space that could be used for live data ("ghost data" problem).
- Active expiration addresses this by running background processes (cache reapers) that periodically scan for and remove expired entries.
- Redis runs an expiration cycle 10 times per second by default, sampling 20 keys from the expirable set, and repeats immediately if more than 25% of sampled keys are expired, adaptively increasing effort during high-expiration periods.
- TTL jitter is an essential operational practice that prevents cache stampedes caused by synchronized expiration -- adding a small random offset (e.g., `base_ttl + random(0, base_ttl * 0.1)`) spreads expiration over a window and smooths backend load.
- Fixed TTL starts counting from the moment the entry is written and expires at a deterministic time, suitable for data that changes on a known schedule.
- Sliding TTL resets the countdown on every access, keeping frequently accessed data alive indefinitely, ideal for session data where activity indicates relevance but risky for indefinitely caching stale data if read frequently but never updated.

## Types / Categories

- **Lazy (Passive) Expiration:** Expired entries are detected and removed only when a client attempts to access them. No background work is required, but unreferenced expired entries consume memory until they are either accessed or evicted by a capacity-based policy.

- **Active Expiration (Reapers):** Background threads or scheduled tasks periodically scan for expired entries and proactively remove them. Reclaims memory from entries that are never accessed again, at the cost of additional CPU usage for the scanning process.

- **Fixed TTL:** The expiration time is set once when the entry is created and does not change regardless of access pattern. Provides deterministic expiration semantics, making it easy to reason about data freshness.

- **Sliding TTL:** The expiration countdown resets on every read or write access. Entries that are actively used stay alive, while idle entries expire. Commonly used for session management and access tokens.

- **Per-Key TTL vs. Global TTL:** Some systems assign a TTL to each individual key (per-key), allowing different data types to have different freshness requirements. Others apply a single TTL to all entries (global), which is simpler but less flexible.

## Key Concepts

- **Lazy (passive) expiration:** When a client requests a key, the cache checks whether the entry's TTL has elapsed before returning it. If expired, the entry is deleted and a cache miss is returned, triggering a fresh load from the backend. This approach is lightweight and requires no background processing, but it allows expired entries that are never re-accessed to consume memory indefinitely until they are displaced by capacity-based eviction.

- **Active expiration (reapers):** Redis implements active expiration by running a probabilistic sampling loop at a configurable frequency (controlled by the `hz` setting, default 10 iterations per second). Each iteration samples a batch of keys from the expirable key set, deletes those that have expired, and repeats immediately if the expired fraction exceeds a threshold. This adaptive approach balances CPU cost against memory reclamation speed, ensuring that large bursts of expired keys are cleaned up quickly without dedicating excessive resources during quiet periods.

- **TTL jitter:** Adding a random offset to each entry's TTL prevents synchronized expiration of entries loaded in the same batch. Without jitter, all entries loaded during a spike (e.g., a popular API response cached for exactly 300 seconds) expire at the same instant, causing a burst of cache misses. A common formula is `ttl = base_ttl + random(0, jitter_range)`, where `jitter_range` is typically 5-15% of the base TTL. This technique is simple, universally applicable, and dramatically reduces thundering herd risk.

- **Sliding vs fixed TTL:** Fixed TTL guarantees that cached data is never older than a known duration, regardless of how often it is accessed. Sliding TTL extends the expiration on each access, keeping hot data cached as long as it remains in use. Fixed TTL is preferred when freshness is paramount (e.g., inventory counts, pricing data); sliding TTL is preferred for user-centric data where activity indicates relevance (e.g., shopping carts, sessions). Many systems use fixed TTL for data freshness and sliding TTL for session management within the same application.

- **TTL sizing trade-offs:** Setting TTLs too short increases cache miss rates and backend load, potentially negating the benefit of caching. Setting TTLs too long increases the risk of serving stale data, which can cause user-facing errors or inconsistencies. The optimal TTL balances these concerns and depends on the data's rate of change, the cost of a cache miss, and the application's tolerance for staleness. Monitoring cache hit ratios and backend query rates at different TTL settings is the most reliable way to calibrate.

- **TTL and eviction policy interaction:** TTL expiration and capacity-based eviction are complementary mechanisms. An entry can be removed because its TTL elapsed (temporal expiration) or because the cache needs space and the eviction policy selected it (capacity eviction). Redis's `volatile-*` eviction policies restrict eviction to keys that have a TTL set, allowing keys without TTLs to remain permanently cached. This distinction enables a two-tier pattern where critical reference data has no TTL (and is never evicted for capacity) while transient data has TTLs and is eligible for both temporal and capacity eviction.

## Diagram

Expired entries are removed both lazily when a read touches them and actively by a reaper that samples keys and repeats while many are expired.

```mermaid
flowchart TD
    subgraph Lazy["Lazy expiration (on read)"]
        Read["GET key"] --> Chk{"now >= expires_at?"}
        Chk -->|no| Hit["Return value"]
        Chk -->|yes| Del["Delete entry"]
        Del --> Miss["Return miss, reload from backend"]
    end
    subgraph Active["Active expiration (reaper, hz = 10)"]
        Tick["Timer tick"] --> Samp["Sample 20 keys with TTL"]
        Samp --> Rm["Delete expired keys"]
        Rm --> Frac{"more than 25% expired?"}
        Frac -->|yes| Samp
        Frac -->|no| Sleep["Wait for next tick"]
    end
```

## Sample Code

This Python cache combines lazy expiration, jittered fixed or sliding TTLs, and a Redis-style sampling reaper.

```python
import random
import time

class TTLCache:
    def __init__(self, jitter: float = 0.1):
        self._data: dict[str, tuple[object, float, float]] = {}  # key -> (value, expires_at, ttl)
        self.jitter = jitter

    def set(self, key, value, ttl: float):
        ttl = ttl + random.uniform(0, ttl * self.jitter)   # jitter avoids synchronized expiry
        self._data[key] = (value, time.monotonic() + ttl, ttl)

    def get(self, key, sliding: bool = False):
        entry = self._data.get(key)
        if entry is None:
            return None
        value, expires_at, ttl = entry
        if time.monotonic() >= expires_at:                 # lazy expiration
            del self._data[key]
            return None
        if sliding:                                        # reset countdown on access
            self._data[key] = (value, time.monotonic() + ttl, ttl)
        return value

    def reap(self, sample_size: int = 20, threshold: float = 0.25) -> int:
        """One reaper cycle: sample keys, repeat while >25% of the sample was expired."""
        removed = 0
        while self._data:
            keys = random.sample(list(self._data), min(sample_size, len(self._data)))
            now = time.monotonic()
            expired = [k for k in keys if self._data[k][1] <= now]
            for k in expired:
                del self._data[k]
            removed += len(expired)
            if len(expired) / len(keys) <= threshold:
                break
        return removed

cache = TTLCache()
for i in range(100):
    cache.set(f"k{i}", i, ttl=0.05)
time.sleep(0.1)
print("reaped:", cache.reap())   # reclaims memory for keys nobody read again
```

## Separate expiry from reclamation

A key expires at second ten, but a reaper runs at second fifteen. A read must enforce the deadline even while the stale entry still occupies memory.

```python
cache = {"x": (10, "answer")}
for now in (9, 10, 14):
    expires, value = cache["x"]
    print(now, value if now < expires else None, len(cache))
```

```text
9 answer 1
10 None 1
14 None 1
```

## Common Interview Questions

1. **How does Redis handle key expiration internally?** Describe the combination of lazy expiration on access and the active expiration cycle that samples keys probabilistically. Explain the `hz` parameter, the 25% threshold for adaptive effort, and the `EXPIRETIME` / `PEXPIRETIME` commands for inspecting TTLs.

2. **What is a cache stampede, and how does TTL jitter help prevent it?** Explain that synchronized TTL expiration causes many cache misses at the same instant, overloading the backend. TTL jitter adds a random offset to each entry's TTL, spreading expiration over a window. Discuss combining jitter with other stampede defenses like locking or probabilistic early recomputation.

3. **When would you use a sliding TTL instead of a fixed TTL?** Fixed TTL is for data freshness (bounded staleness), sliding TTL is for activity-based liveness (sessions, tokens). Discuss the risk of stale data with sliding TTL if the entry is read often but the underlying data changes.

4. **How do you choose the right TTL for a given dataset?** Consider the data's rate of change, the cost of serving stale data, the cost of a cache miss (backend query latency and load), and the application's consistency requirements. Suggest starting with a conservative TTL and tuning based on monitoring hit ratios and miss rates.

5. **What happens to memory if you rely solely on lazy expiration?** Expired entries that are never accessed remain in memory, reducing effective cache capacity. Discuss how active reapers solve this, and why capacity-based eviction policies (LRU, LFU) serve as a safety net even when active expiration is delayed.

## Real-World Examples

- **Redis session store with sliding TTL:** A web application stores user sessions in Redis with a 30-minute sliding TTL. Each API request extends the session's TTL via `EXPIRE`, keeping active sessions alive. After 30 minutes of inactivity, the session expires and the user must re-authenticate. The active expiration cycle reclaims memory from abandoned sessions that users never explicitly logged out of.

- **CDN cache with jittered fixed TTL:** A CDN caches API responses for a news feed with a base TTL of 60 seconds and a jitter range of 10 seconds (50-70 seconds effective TTL). During breaking news events, all users hit the endpoint simultaneously, but because each edge node cached the response at slightly different times with jittered TTLs, the origin server sees a smooth stream of refreshes rather than a thundering herd every 60 seconds.

- **E-commerce pricing cache with tiered TTLs:** An e-commerce platform caches product prices with a 5-minute fixed TTL for the general catalog, a 30-second TTL for flash sale items (which change rapidly), and no TTL for static reference data like product categories. This tiered approach ensures that price-sensitive data is refreshed frequently while stable data stays cached for maximum efficiency.

## Review questions

**1. Why can allocated memory remain high?**

Expired keys still take space until a reader or reaper removes them.

**2. How can a slow reaper delete a refreshed value?**

It may act on an old scan. Compare the observed version or deadline atomically before deleting.

## Useful Links

- [Redis: Key Expiration](https://redis.io/commands/expire/)
- [Redis: How Redis Expires Keys](https://redis.io/docs/reference/eviction/#how-redis-expires-keys)
- [Memcached: Expiration](https://github.com/memcached/memcached/wiki/Programming#expiration)
- [AWS: Caching Strategies — TTL](https://docs.aws.amazon.com/AmazonElastiCache/latest/mem-ug/Strategies.html)
- [Wikipedia: Time to live](https://en.wikipedia.org/wiki/Time_to_live)
