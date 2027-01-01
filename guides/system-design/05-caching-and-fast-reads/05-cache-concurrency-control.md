# Cache Concurrency Control (Redis)

> **TLDR:** Cache concurrency control prevents race conditions and stampedes when multiple clients simultaneously read, write, or invalidate cached data, using techniques like distributed locks, atomic operations, lease-based invalidation, and the double-delete pattern.

## Description

- Concurrency control in caching systems addresses the problems that arise when multiple clients or threads interact with the cache simultaneously.
- The most notorious problem is the cache stampede (thundering herd), which occurs when a popular cache entry expires or is invalidated and many concurrent requests simultaneously discover the miss and all attempt to recompute the value from the backend.
- This can overwhelm the database with redundant identical queries, cause cascading failures, and dramatically increase response latency.
- Lock-based recomputation is the most straightforward solution: on a cache miss, a client acquires a distributed lock (e.g., using Redis `SET key NX EX timeout`), recomputes the value, stores it, and releases the lock while other clients wait, return stale data, or return a fallback.
- Atomic operations in Redis (`INCR`, `SETNX`, `GETSET`, Lua scripting) provide a lighter-weight mechanism for concurrency control, eliminating the need for external locking when the operation can be expressed as a single atomic step.
- In Redis Cluster, atomic operations are limited to keys on the same hash slot, so key design must ensure related keys co-locate via hash tags (e.g., `{user:123}:counter`).
- The double-delete pattern addresses a subtle race condition in cache-aside architectures: delete the cache entry, update the database, wait a short delay, then delete the cache entry again to catch any stale value a concurrent reader may have written.
- Lease-based invalidation, pioneered by Facebook, solves both stampedes and stale-set problems by issuing a unique lease token on a cache miss -- only the token holder can set the value, and invalidation events revoke outstanding leases.
- Probabilistic early recomputation (XFetch) takes a different approach, where clients independently decide before expiration whether to refresh the entry, with probability increasing as the TTL approaches, statistically ensuring exactly one client refreshes without coordination.

## Types / Categories

- **Lock-Based Recomputation:** Uses distributed locks to ensure only one client recomputes a cache entry after a miss. Other clients wait, use stale data, or return a fallback. Effective but adds lock management complexity and potential latency from lock contention.

- **Probabilistic Early Recomputation:** Before a cache entry expires, clients independently decide (with a probability that increases as expiration approaches) whether to proactively refresh the entry. This statistically ensures that the entry is refreshed before it expires, avoiding stampedes without requiring locks or coordination.

- **Lease-Based Invalidation:** The cache server issues a lease token on a miss, and only the lease holder can write the new value. Invalidation events revoke outstanding leases, preventing stale sets. Solves both stampedes and read-write races elegantly.

- **Atomic Operations (CAS / Lua Scripts):** Uses compare-and-swap (CAS) semantics or server-side Lua scripts to perform read-modify-write operations atomically, eliminating races for simple updates like counters, flags, or conditional sets.

- **Double-Delete Pattern:** Deletes the cache entry before and after a database write (with a short delay between), closing the window where a concurrent reader could re-cache stale data fetched before the write committed.

## Key Concepts

- **Cache stampede (thundering herd):** When a popular cache entry expires or is invalidated, all concurrent requests discover the miss simultaneously and independently attempt to recompute the value from the backend. This multiplies backend load by the number of concurrent requests, potentially causing timeouts, cascading failures, and a feedback loop where the backend is too slow to respond, causing even more requests to pile up. The severity scales with the popularity of the key and the cost of the recomputation.

- **Lock-based recomputation:** A distributed lock (e.g., `SET stampede_lock:key NX EX 5`) ensures only one client recomputes the value after a cache miss. The lock must include a TTL to prevent deadlocks from crashed clients. Other clients can either spin-wait for the result to appear in cache, return a stale value (if a previous version is available in a shadow key), or fail fast with a fallback. Lock granularity matters: per-key locks are precise but numerous; coarser locks reduce overhead but increase contention.

- **Atomic operations in Redis:** Redis executes individual commands and Lua scripts atomically (single-threaded execution model), making operations like `INCR`, `SETNX`, `GETDEL`, and Lua-based read-modify-write sequences inherently race-free. Lua scripts can implement complex conditional logic (e.g., "set this key only if the current value matches X and the TTL is below Y") without external locking. In Redis Cluster, all keys referenced by a Lua script must reside on the same shard, enforced by using hash tags.

- **Read-through vs cache-aside concurrency:** In a cache-aside pattern, the application manages cache reads and writes, creating opportunities for race conditions between concurrent readers and writers. In a read-through pattern, the cache itself is responsible for loading data on a miss, centralizing concurrency control within the cache layer. Read-through caches can internally serialize miss handling per key, preventing stampedes at the cache layer rather than requiring application-level coordination.

- **Double-delete pattern:** This pattern addresses the race where Thread A reads stale data from the database, Thread B updates the database and invalidates the cache, and then Thread A writes the stale data back to the cache. By adding a second cache delete after a short delay (typically 100-500ms, tuned to the maximum expected read latency), the stale value written by Thread A is cleaned up. The delay must be long enough to cover the time between a concurrent reader's database fetch and its cache write.

- **Lease-based invalidation:** Facebook's lease mechanism assigns a unique token to the first client that misses on a key. Only a `set` accompanied by a valid, non-revoked lease token is accepted by the cache. When the key is invalidated (due to a write), all outstanding leases for that key are revoked. This prevents stale sets and stampedes in a single, elegant mechanism. The approach is described in detail in Facebook's 2013 NSDI paper on scaling Memcache.

- **Probabilistic early recomputation (XFetch):** Instead of waiting for a cache entry to expire, each client accessing the entry independently decides whether to refresh it before expiration. The probability of refreshing increases as the entry approaches its TTL. The formula `currentTime - (TTL * beta * log(random()))` determines whether a given access should trigger a refresh. With the right beta parameter, this approach statistically guarantees that exactly one client refreshes the entry before expiration, without any coordination or locking.

## Diagram

Only the client that wins the Redis lock recomputes the expired value, while concurrent clients wait briefly and then read the refreshed entry.

```mermaid
sequenceDiagram
    participant A as Client A
    participant B as Client B
    participant R as Redis
    participant DB as Database
    A->>R: GET product:1
    R-->>A: miss
    B->>R: GET product:1
    R-->>B: miss
    A->>R: SET lock:product:1 token NX EX 5
    R-->>A: OK (lock acquired)
    B->>R: SET lock:product:1 token NX EX 5
    R-->>B: nil (lock held)
    A->>DB: SELECT product 1
    DB-->>A: row
    A->>R: SET product:1 value EX 300
    A->>R: release lock (Lua compare-and-delete)
    B->>R: GET product:1 (after short back-off)
    R-->>B: value
```

## Sample Code

This redis-py helper prevents stampedes with a per-key lock whose release is an atomic Lua compare-and-delete, plus a double-delete invalidation for writes.

```python
import time
import uuid
import redis

r = redis.Redis(decode_responses=True)

# Delete the lock only if we still own it (avoids freeing someone else's lock).
RELEASE = r.register_script("""
if redis.call('GET', KEYS[1]) == ARGV[1] then
  return redis.call('DEL', KEYS[1])
end
return 0
""")

def get_with_lock(key: str, loader, ttl: int = 300, lock_ttl: int = 5):
    for _ in range(50):                               # bounded wait, ~2.5 s max
        value = r.get(key)
        if value is not None:
            return value
        token = uuid.uuid4().hex
        if r.set(f"lock:{key}", token, nx=True, ex=lock_ttl):   # SET NX EX
            try:
                value = loader()                      # only the lock holder hits the DB
                r.set(key, value, ex=ttl)
                return value
            finally:
                RELEASE(keys=[f"lock:{key}"], args=[token])
        time.sleep(0.05)                              # others back off, then re-read cache
    return loader()                                   # fallback if the lock never clears

def update_with_double_delete(key: str, write_db, delay: float = 0.2):
    r.delete(key)          # 1st delete: drop the stale value
    write_db()             # commit to the database
    time.sleep(delay)      # cover in-flight readers holding pre-write data
    r.delete(key)          # 2nd delete: remove any stale value they re-cached
```

## Stop a stale refill

A reader starts loading version four. Version five commits and invalidates the cache before the old read finishes. Remember a version floor independently of the cached value so an empty slot cannot accept an older result.

```python
floor = 5
cached = None
for version, value in [(4, "old"), (5, "new")]:
    if version >= floor:
        floor, cached = version, value
    print(cached)
```

```text
None
new
```

## Common Interview Questions

1. **What is a cache stampede and how would you prevent it?** Describe the thundering herd scenario, then discuss defenses: distributed locking (only one client recomputes), probabilistic early recomputation (pre-emptive refresh), lease-based invalidation (token-gated sets), and request coalescing (merging duplicate in-flight requests). Compare the trade-offs of each approach.

2. **Explain the double-delete pattern for cache invalidation.** Walk through the race condition it addresses: a concurrent reader fetches stale data from the database between the cache delete and the database update, then writes the stale data to cache. Explain the two-phase delete with a delay, and discuss how to tune the delay duration.

3. **How does Facebook's lease mechanism solve both stampedes and stale sets?** Explain that the cache issues a lease token on a miss, allowing only one client to recompute and set the value. Invalidation revokes outstanding leases, so stale values cannot be written. Other clients on the same miss either wait (with a short back-off) or receive a slightly stale value.

4. **When would you use a Lua script in Redis instead of a distributed lock?** Lua scripts are appropriate when the entire operation can be expressed within a single Redis node (all keys on the same shard) and involves conditional logic or multi-step reads and writes. Distributed locks are needed when the operation spans multiple services, databases, or involves external I/O that cannot run inside a Lua script.

5. **How do you ensure cache consistency in a system with asynchronous database replication?** Discuss the risk of reading stale data from a read replica and caching it. Strategies include reading from the primary on cache misses, using versioned cache entries that are validated against the primary's write sequence number, or introducing a short delay before caching data read from replicas.

## Real-World Examples

- **Facebook's Memcache lease system:** Facebook's Memcache deployment serves billions of requests per second. Their lease mechanism prevents both thundering herds and stale sets at scale. When a key is invalidated, outstanding leases are revoked, and only the client that obtains a new lease after the invalidation can set the refreshed value. This system is described in their seminal NSDI 2013 paper and has influenced the design of caching systems across the industry.

- **Instagram's promise-based stampede protection:** Instagram Engineering addressed thundering herd problems by introducing a "promise" mechanism where the first client to miss on a key registers a promise to fill it. Subsequent clients that miss on the same key wait on the promise rather than independently querying the backend. This coalescing approach reduced backend load by over 90% for their most popular cache keys during traffic spikes.

- **E-commerce inventory with double-delete:** An e-commerce platform uses the double-delete pattern for inventory counts. When a purchase is made, the cache entry for the item's stock count is deleted, the database is updated, and 200ms later the cache entry is deleted again. This prevents a concurrent product page request from caching a pre-purchase stock count that would show incorrect availability.

## Review questions

**1. Why is a plain delete insufficient?**

It removes the value and the evidence that a newer version exists.

**2. What must be atomic?**

Compare the floor and publish the new value together. Otherwise invalidation can intervene between those operations.

## Useful Links

- [Facebook: Scaling Memcache at Facebook (NSDI 2013)](https://research.facebook.com/publications/scaling-memcache-at-facebook/)
- [Redis: Transactions](https://redis.io/docs/interact/transactions/)
- [Redis: Distributed Locks with Redis (Redlock)](https://redis.io/docs/reference/patterns/distributed-locks/)
- [Wikipedia: Thundering herd problem](https://en.wikipedia.org/wiki/Thundering_herd_problem)
- [Instagram Engineering: Caching Strategies at Instagram](https://instagram-engineering.com/thundering-herds-promises-82191c8af57d)
