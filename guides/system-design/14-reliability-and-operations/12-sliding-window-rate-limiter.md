# Sliding Window Rate Limiter (with Code)

> **TLDR:** A sliding window rate limiter smooths out the boundary problems of fixed-window counters by considering a weighted combination of current and previous window counts or by tracking individual request timestamps, preventing the burst-at-boundary exploit.

## Description

- Rate limiting algorithms determine how requests are counted and whether a given request should be allowed or rejected.
- The simplest approach -- a fixed window counter that resets every minute -- has a well-known flaw: a client can send twice the allowed rate by clustering requests at the boundary between two windows.
- For example, with a limit of 100 requests per minute, a client could send 100 requests at 11:59:59 and another 100 at 12:00:01, effectively sending 200 requests in 2 seconds while staying within the per-window limit.
- The sliding window approach solves this by making the counting window move continuously rather than resetting at fixed boundaries.
- There are two main implementations. The sliding window log stores the timestamp of every request and counts how many fall within the trailing window (e.g., the last 60 seconds).
- This is perfectly accurate but memory-intensive at high request rates, since every timestamp must be stored and stale entries must be cleaned up.
- The sliding window counter is a more practical hybrid that maintains counts for fixed-size windows but interpolates between the previous and current window counts based on how far into the current window the request arrives.
- For example, if the current window started 40 seconds ago (67% into a 60-second window), the effective count is: (current window count) + (previous window count * 0.33). This provides good accuracy with O(1) memory per key and is the approach most production systems use.
- Redis sorted sets are the most common implementation backend for the sliding window log approach.
- Each request's timestamp is stored as a score in a sorted set keyed by the rate limit key. To check the rate, the system removes entries older than the window, counts the remaining entries, and adds the new entry -- all in an atomic pipeline.
- For the counter approach, two simple Redis keys (or hash fields) per window suffice.
- Atomic operations are critical for correctness under concurrency.
- Without atomicity, a race condition can occur between the check ("how many requests are in the window?") and the increment ("add this request"), allowing more requests through than intended.
- Redis pipelines, MULTI/EXEC transactions, or Lua scripts ensure that the check-and-increment is indivisible.

## Types / Categories

- **Fixed Window Counter**: Simplest approach; resets at fixed intervals but vulnerable to boundary bursts.
- **Sliding Window Log**: Stores every request timestamp; perfectly accurate but O(n) memory per key.
- **Sliding Window Counter**: Interpolates between adjacent fixed windows; O(1) memory with good accuracy.
- **Token Bucket**: Refills tokens at a steady rate; allows controlled bursts up to bucket capacity.
- **Leaky Bucket**: Processes requests at a fixed rate; smooths out bursts completely but adds queuing latency.

## Key Concepts

- **Fixed window problem**: A simple counter that resets every minute allows 2x the limit if requests cluster at the boundary between two windows. This is not a theoretical concern -- any attacker or poorly implemented client retry logic can exploit it. The burst can overwhelm downstream services that were capacity-planned based on the stated rate limit.

- **Sliding window log**: Storing the timestamp of every request and counting how many fall within the trailing window; accurate but memory-intensive at high rates. For a key with a limit of 10,000 requests per minute, the sorted set can hold up to 10,000 entries per key. At scale (millions of unique keys), this memory usage becomes significant and requires careful capacity planning.

- **Sliding window counter**: A hybrid approach that interpolates between the previous and current fixed-window counts based on how far into the current window the request arrives -- low memory, good accuracy. The approximation error is bounded and in practice negligible for most rate limiting use cases. This is the algorithm described in Cloudflare's engineering blog for their global rate limiting system.

- **Redis sorted sets**: A common implementation stores timestamps as scores in a sorted set, using ZRANGEBYSCORE to count and ZREMRANGEBYSCORE to evict expired entries. The sorted set approach is elegant because Redis handles the data structure natively, and the pipeline of operations (remove stale, add new, count total, set TTL) can be executed atomically.

- **Atomic operations**: Using Redis transactions (MULTI/EXEC) or Lua scripts to make the check-and-increment atomic, preventing race conditions under concurrency. Without atomicity, two concurrent requests might both read a count of 99 (with a limit of 100), both increment to 100, and both be allowed -- exceeding the limit by one. Lua scripts are preferred over MULTI/EXEC because they execute as a single atomic unit on the Redis server.

- **Time complexity**: The sliding window counter approach is O(1) per request; the log approach is O(n) for cleanup but can be amortized. In practice, the counter approach's O(1) behavior makes it suitable for high-throughput systems (millions of checks per second), while the log approach's accuracy advantage matters more for low-volume, high-stakes rate limiting (e.g., password attempts).

## Example: Sliding Window Counter (Python-style pseudocode)

```python
import time
import redis

r = redis.Redis()

def is_allowed(key: str, limit: int, window_seconds: int) -> bool:
    """Sliding window counter using Redis sorted sets."""
    now = time.time()
    window_start = now - window_seconds
    pipe = r.pipeline()
    # Remove entries outside the window
    pipe.zremrangebyscore(key, 0, window_start)
    # Add the current request
    pipe.zadd(key, {f"{now}:{id(now)}": now})
    # Count entries in the window
    pipe.zcard(key)
    # Set expiry on the key to auto-cleanup
    pipe.expire(key, window_seconds)
    results = pipe.execute()
    request_count = results[2]
    return request_count <= limit
```

## Diagram

The sliding window counter weights the previous window's count by how much of it still overlaps the trailing window, avoiding the fixed-window boundary burst.

```mermaid
flowchart TD
    REQ["Request at time t"] --> W["Locate current window start and elapsed fraction f"]
    W --> GET["Read count(current) and count(previous)"]
    GET --> EST["estimate = current + previous x (1 - f)"]
    EST --> CMP{"estimate + 1 > limit?"}
    CMP -->|"yes"| REJ["Reject: 429 Too Many Requests"]
    CMP -->|"no"| INC["INCR current window counter"]
    INC --> TTL["EXPIRE key after 2 windows"]
    TTL --> OK["Allow request"]
    GET -.->|"must be atomic (Lua script)"| INC
```

## Sample Code

This complements the sorted-set log example above with the O(1) sliding window counter, using a Lua script so the read-estimate-increment sequence is atomic.

```python
import time
import redis

r = redis.Redis()

# KEYS[1]=current window key, KEYS[2]=previous window key
# ARGV[1]=limit, ARGV[2]=window seconds, ARGV[3]=fraction of current window elapsed
LUA = """
local cur  = tonumber(redis.call('GET', KEYS[1]) or '0')
local prev = tonumber(redis.call('GET', KEYS[2]) or '0')
local est  = cur + prev * (1 - tonumber(ARGV[3]))
if est + 1 > tonumber(ARGV[1]) then
  return 0
end
redis.call('INCR', KEYS[1])
redis.call('EXPIRE', KEYS[1], tonumber(ARGV[2]) * 2)  -- keep for the next window's interpolation
return 1
"""
check = r.register_script(LUA)

def is_allowed(client_id: str, limit: int = 100, window: int = 60) -> bool:
    now = time.time()
    bucket = int(now // window)
    elapsed = (now % window) / window            # e.g. 0.67 when 40s into a 60s window
    cur_key = f"rl:{client_id}:{bucket}"
    prev_key = f"rl:{client_id}:{bucket - 1}"
    return bool(check(keys=[cur_key, prev_key], args=[limit, window, elapsed]))

if __name__ == "__main__":
    allowed = sum(is_allowed("demo") for _ in range(150))
    print(f"allowed {allowed} of 150")           # about 100 inside one window
```

## Pin the exact sliding boundary

For a ten-second window ending at time twelve, the interval is open at two and closed at twelve. Evict events at or before the cutoff. Equal timestamps still represent distinct arrivals.

```python
from collections import deque
events = deque([1, 2, 3, 12, 12])
now, width = 12, 10
while events and events[0] <= now - width:
    events.popleft()
print(list(events))
```

```text
[3, 12, 12]
```

## Common Interview Questions

- Explain the boundary burst problem with fixed window rate limiting. How does the sliding window approach solve it?
- Compare the sliding window log and sliding window counter approaches. When would you prefer one over the other?
- How would you implement a distributed sliding window rate limiter using Redis? Walk through the operations.
- What happens if the Redis instance backing your rate limiter goes down? How do you handle this gracefully?
- How would you modify a sliding window rate limiter to support different limits for different user tiers?

## Real-World Examples

- **Cloudflare**: Uses the sliding window counter algorithm for their global rate limiting product, processing millions of rate limit checks per second across their edge network.
- **Stripe**: Implements sliding window rate limiting for their payment API, using the counter approach for efficiency while providing clear rate limit headers to clients.
- **Discord**: Uses Redis-backed rate limiting with sliding windows to enforce per-user, per-channel, and per-guild rate limits across their real-time messaging platform.

## Review questions

**1. Why avoid a plain set of timestamps?**

It would merge the two arrivals at twelve and undercount usage.

**2. What must be serialized for strict enforcement?**

Expiry, checking the current count and recording an admitted event need a single atomic decision per key.

## Useful Links

- [Stripe -- Rate Limiters and Sliding Windows](https://stripe.com/blog/rate-limiters)
- [Cloudflare Blog -- How We Built Rate Limiting](https://blog.cloudflare.com/counting-things-a-lot-of-different-things/)
- [Redis Documentation -- Sorted Sets](https://redis.io/docs/data-types/sorted-sets/)
- [System Design Primer -- Rate Limiting](https://github.com/donnemartin/system-design-primer#rate-limiting)
- [Wikipedia -- Sliding window protocol](https://en.wikipedia.org/wiki/Sliding_window_protocol)
