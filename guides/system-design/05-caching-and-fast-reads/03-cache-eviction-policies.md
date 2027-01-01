# Cache Eviction Policies (with Code)

> **TLDR:** Cache eviction policies determine which entries to remove when the cache reaches capacity, with LRU, LFU, and W-TinyLFU being the most widely used strategies, each optimized for different access patterns.

## Description

- Every cache has a finite capacity, and when that capacity is exhausted, the eviction policy determines which existing entries to discard to make room for new ones.
- A poor eviction policy may discard frequently needed data, causing a cascade of cache misses that overload the backend data store, while a well-chosen policy maximizes the hit ratio.
- LRU (Least Recently Used) is the most widely deployed eviction policy due to its simplicity and reasonable effectiveness across a broad range of workloads, evicting the entry that was accessed least recently.
- LRU is typically implemented with a hash map for O(1) key lookups combined with a doubly linked list for O(1) eviction and promotion, and Redis implements an approximated LRU that samples a configurable number of keys to avoid maintaining a global LRU list.
- LFU (Least Frequently Used) evicts the entry with the lowest access frequency, making it better suited for workloads where some keys are accessed sporadically but repeatedly over long time horizons.
- However, pure LFU has a well-known problem: entries heavily accessed in the past but no longer relevant accumulate high frequency counts and become difficult to evict, which Redis addresses with a decaying LFU implementation using logarithmic increment and periodic halving.
- W-TinyLFU, popularized by the Caffeine caching library, represents the state of the art in eviction policy design, combining a small admission window (recency filter) with a large main cache segment using LFU for eviction decisions.
- A compact Count-Min Sketch tracks approximate access frequencies with very low memory overhead, and new entries are admitted to the main cache only if predicted to be more valuable than the eviction candidate.
- W-TinyLFU achieves near-optimal hit ratios across diverse workloads, consistently outperforming both pure LRU and pure LFU.
- Choosing the right eviction policy requires understanding the workload's access pattern: recency-biased workloads favor LRU, frequency-biased workloads favor LFU, and mixed workloads benefit from adaptive policies like W-TinyLFU.

## Types / Categories

- **LRU (Least Recently Used):** Evicts the entry that has not been accessed for the longest time. Simple, effective for workloads with strong temporal locality. Implemented with a hash map plus doubly linked list for O(1) operations.

- **LFU (Least Frequently Used):** Evicts the entry with the lowest access count. Better for workloads with stable popularity distributions, but pure LFU suffers from frequency pollution where outdated popular entries resist eviction.

- **FIFO (First In, First Out):** Evicts the oldest entry regardless of access pattern. Extremely simple and cache-friendly (can be implemented with a ring buffer), but generally yields lower hit ratios than LRU or LFU. Recent research (e.g., SIEVE and S3-FIFO) has shown that sophisticated FIFO variants can rival LRU performance.

- **W-TinyLFU:** An adaptive policy combining an LRU admission window with an LFU-based main cache, using a Count-Min Sketch for frequency estimation. Achieves near-optimal hit ratios with minimal memory overhead. Used by Caffeine (Java) and other modern caching libraries.

- **Random Eviction:** Selects a random entry to evict. Surprisingly effective as a baseline and very cheap to implement, with no metadata overhead. Used in some embedded systems and as a fallback when access pattern information is unavailable.

- **TTL-Based Expiration:** Not a true eviction policy but often used alongside one. Entries are removed when their time-to-live expires, regardless of access frequency or recency. Ensures bounded staleness and prevents indefinite memory consumption by abandoned keys.

## Key Concepts

- **LRU implementation details:** A classic LRU cache combines a hash map (for O(1) key lookup) with a doubly linked list (for O(1) insertion, deletion, and reordering). On each access, the entry is moved to the head of the list. On eviction, the tail entry is removed. Redis approximates LRU by sampling a configurable number of keys (`maxmemory-samples`, default 5) and evicting the one with the oldest access timestamp, avoiding the memory overhead of a global linked list.

- **LFU and frequency decay:** Pure LFU assigns each entry an access counter that increments on every hit and evicts the entry with the lowest count. Without decay, entries that were popular in the past but are no longer relevant become permanently sticky. Redis's LFU implementation uses a logarithmic counter that probabilistically increments (making high counts harder to reach) and periodically decays (halving counters based on elapsed time), allowing the cache to adapt to shifting popularity.

- **FIFO and modern variants:** FIFO evicts the oldest-inserted entry, requiring only a queue data structure. While traditional FIFO yields poor hit ratios, recent academic work on SIEVE and S3-FIFO demonstrates that layering a small ghost queue (tracking recently evicted keys) on top of FIFO queues can match or exceed LRU performance with better scalability due to fewer metadata updates and reduced lock contention.

- **W-TinyLFU admission control:** W-TinyLFU uses a Count-Min Sketch to maintain approximate frequency estimates for all keys with just a few bytes per entry. When a new entry competes for admission to the main cache, its estimated frequency is compared to the eviction candidate's. Only entries predicted to be more valuable are admitted, filtering out low-value entries and dramatically improving hit ratios on scan-heavy workloads that would pollute a pure LRU cache.

- **Random eviction trade-offs:** Random eviction requires no metadata per entry and involves no ordering overhead, making it the cheapest policy to implement. While it cannot exploit access patterns, it avoids the pathological worst cases that LRU can suffer under adversarial or cyclic access patterns. It serves as a useful lower-bound benchmark when evaluating more sophisticated policies.

- **TTL-based expiration as a complement:** TTL expiration operates orthogonally to capacity-based eviction. An entry can be evicted because the cache is full (capacity eviction) or because its TTL has elapsed (temporal expiration). Combining TTL with a capacity-based policy like LRU ensures both bounded staleness and bounded memory usage, making the cache more predictable and easier to reason about.

- **Benchmarking and workload simulation:** Evaluating eviction policies requires replaying realistic access traces against candidate policies and measuring hit ratio, throughput, and latency. Tools like Caffeine's built-in simulator and academic trace libraries (e.g., the ARC trace collection) enable apples-to-apples comparisons. The optimal policy depends heavily on the specific workload, so benchmarking with production traces is essential.

## Diagram

A W-TinyLFU cache admits a new entry into the main segment only if its sketched frequency beats the eviction candidate's.

```mermaid
flowchart TD
    New["New entry"] --> Win["Admission window (small LRU)"]
    Win -->|"window full: evict victim"| Cand["Window victim"]
    Main["Main segment (SLRU)"] -->|"main full: pick victim"| Vic["Main victim"]
    Cand --> Cmp{"freq(candidate) > freq(victim)?"}
    Vic --> Cmp
    Sketch[("Count-Min Sketch")] -.->|frequency estimates| Cmp
    Cmp -->|yes| Admit["Admit candidate, evict main victim"]
    Cmp -->|no| Drop["Discard candidate"]
    Admit --> Main
    Hit["Cache hit"] -->|increment| Sketch
```

## Sample Code

This is the classic O(1) LRU cache, a hash map plus doubly linked list, which `OrderedDict` provides in Python.

```python
from collections import OrderedDict

class LRUCache:
    """O(1) get/put: dict lookup + linked-list reordering via OrderedDict."""

    def __init__(self, capacity: int):
        self.capacity = capacity
        self._data: OrderedDict = OrderedDict()   # oldest first, newest last
        self.hits = self.misses = 0

    def get(self, key):
        if key not in self._data:
            self.misses += 1
            return None
        self._data.move_to_end(key)               # promote to most recently used
        self.hits += 1
        return self._data[key]

    def put(self, key, value):
        if key in self._data:
            self._data.move_to_end(key)
        self._data[key] = value
        if len(self._data) > self.capacity:
            self._data.popitem(last=False)        # evict least recently used

    @property
    def hit_ratio(self) -> float:
        total = self.hits + self.misses
        return self.hits / total if total else 0.0

cache = LRUCache(capacity=2)
cache.put("a", 1); cache.put("b", 2)
cache.get("a")                 # "a" becomes most recent
cache.put("c", 3)              # evicts "b"
assert cache.get("b") is None and cache.get("a") == 1
print(f"hit ratio: {cache.hit_ratio:.2f}")
```

## Replay a scan against LRU

A cache holds three objects. Two frequently used keys fit comfortably until a sequential scan displaces them. Keep the most recent item on the right and inspect the final two accesses.

```python
from collections import OrderedDict
cache = OrderedDict()
for key in "ABABXYZAB":
    hit = key in cache
    cache[key] = True
    cache.move_to_end(key)
    if len(cache) > 3:
        cache.popitem(last=False)
    print(key, hit, "".join(cache))
```

```text
A False A
B False AB
A True BA
B True AB
X False ABX
Y False BXY
Z False XYZ
A False YZA
B False ZAB
```

## Common Interview Questions

1. **Implement an LRU cache with O(1) get and put operations.** Walk through the hash map plus doubly linked list design. Explain how `get` promotes an entry to the head, and `put` either updates an existing entry or inserts a new one (evicting the tail if at capacity).

2. **What is the difference between LRU and LFU, and when would you choose each?** LRU favors recently accessed entries, LFU favors frequently accessed entries. Discuss access patterns: LRU for session data or time-correlated traffic, LFU for stable popularity distributions like product catalogs. Mention frequency pollution as a pitfall of LFU.

3. **Explain how W-TinyLFU works and why it outperforms LRU.** Describe the admission window, Count-Min Sketch frequency estimation, and the admission filter that compares new entries against eviction candidates. Explain how this prevents scan pollution and adapts to mixed workloads.

4. **How does Redis implement its eviction policies?** Discuss the sampling-based approximation (configurable via `maxmemory-samples`), the `volatile-*` vs `allkeys-*` variants, and the logarithmic frequency counter with decay for LFU mode.

5. **A full table scan is trashing your LRU cache. How do you fix it?** Discuss segmented LRU (splitting into probationary and protected segments), admission policies (like W-TinyLFU's frequency filter), or using `volatile-lru` with TTLs so only expirable keys are evicted. Mention MySQL's buffer pool midpoint insertion as a related strategy.

## Real-World Examples

- **Caffeine (Java caching library):** Caffeine implements W-TinyLFU and consistently achieves the highest hit ratios among Java caching libraries across standard benchmarking traces. It is the default local cache for Spring Boot applications (via `spring.cache.type=caffeine`) and is used by major platforms including Neo4j, Apache Cassandra, and Finagle.

- **Redis eviction in a rate-limiting service:** A rate-limiting service stores per-client request counters in Redis with `allkeys-lfu` eviction. The LFU policy ensures that high-traffic clients (whose counters are accessed most frequently) remain in cache, while counters for rare, low-traffic clients are evicted first. This keeps the cache focused on the clients that matter most for rate enforcement.

- **CDN edge cache with LRU:** A CDN serving video content uses LRU eviction at each edge node. Recently requested video chunks stay cached, benefiting from temporal locality (users watching the same content in sequence). During viral events, the hot video's chunks naturally dominate the head of the LRU list, ensuring high hit ratios without manual intervention.

## Review questions

**1. Why do A and B miss after the scan?**

Three newer keys filled the entire cache regardless of previous frequency.

**2. What admission rule could help?**

Admit a new key on its second observation within a window. This sacrifices some early hits to resist scans.

## Useful Links

- [Redis: Key Eviction](https://redis.io/docs/reference/eviction/)
- [Caffeine: W-TinyLFU Design](https://github.com/ben-manes/caffeine/wiki/Efficiency)
- [Wikipedia: Cache replacement policies](https://en.wikipedia.org/wiki/Cache_replacement_policies)
- [TinyLFU Paper (Einziger et al.)](https://arxiv.org/abs/1512.00727)
- [AWS: Caching Best Practices](https://aws.amazon.com/caching/best-practices/)
