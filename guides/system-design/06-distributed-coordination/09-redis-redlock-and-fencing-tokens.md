# Redis Redlock and Fencing Tokens (Redis)

> **TLDR:** Redlock is a distributed locking algorithm that uses multiple independent Redis instances to achieve fault-tolerant mutual exclusion, but its correctness guarantees have been seriously questioned due to reliance on timing assumptions and the absence of built-in fencing tokens.

## Description

- Redis is widely used as a lightweight distributed lock due to its speed and simplicity. The basic single-instance approach uses the `SET key value NX PX milliseconds` command to acquire a lock atomically with an expiration time.
- This works well for efficiency locks where occasional failures are tolerable, but a single Redis instance is a single point of failure. If the Redis master crashes before replicating the lock to a replica, two clients can simultaneously believe they hold the lock.

- Redlock, proposed by Salvatore Sanfilippo (antirez), distributes the lock across N independent Redis instances (typically 5). A client acquires the lock by attempting to set the key on all N instances with a short timeout.
- If the client successfully acquires the lock on a majority (at least N/2 + 1 instances) and the total time spent acquiring is less than the lock's validity period, the lock is considered acquired. The validity time is the original TTL minus the time elapsed during acquisition.
- This approach is designed to survive the failure of up to a minority of Redis instances without losing the lock.

- Martin Kleppmann published a detailed critique arguing that Redlock is fundamentally unsafe for correctness use cases. His analysis centers on the algorithm's dependence on timing assumptions: Redlock assumes that process pauses, clock drift, and network delays are all bounded and small relative to the lock's TTL.
- In reality, garbage collection pauses can last seconds or minutes, NTP can step clocks backward, and network delays are unbounded in asynchronous networks. If any of these timing assumptions are violated, two clients can believe they hold the lock simultaneously.
- Kleppmann argues that for efficiency locks, a single Redis instance with TTL is simpler and equally effective; for correctness locks, you need a proper consensus system with fencing tokens.

- Fencing tokens are the key mechanism Kleppmann proposes for achieving correctness. Each time a lock is acquired, the lock service issues a monotonically increasing token that the client includes in all operations on the protected resource.
- The resource rejects any operation bearing a token older than the most recent one it has observed, providing safety even if the lock itself fails. Critically, standard Redis does not provide monotonically increasing fencing tokens, and adding them would require the kind of consensus mechanism that Redlock was designed to avoid.

- Antirez responded to Kleppmann's critique, arguing that Redlock's timing assumptions are reasonable in practice and that the algorithm provides stronger guarantees than a single-instance lock.
- The debate highlighted a fundamental tension in distributed systems design: pragmatic approaches that work well under normal conditions vs. theoretically rigorous approaches that provide guarantees even under adversarial conditions.
- The Redlock debate remains one of the most instructive case studies in distributed systems, illustrating how subtle correctness properties can be and how easy it is to build a system that appears correct but fails under edge cases.

## Types / Categories

- **Single-instance Redis lock**: The simplest approach, using `SET NX PX` on a single Redis server. Provides mutual exclusion under normal operation but offers no protection against Redis server failure. Suitable for efficiency locks where occasional double-locking is acceptable, such as deduplicating background job processing.

- **Redlock (multi-instance)**: Uses N independent Redis instances (no replication between them) with majority-based acquisition. Designed to tolerate the failure of a minority of instances. Provides stronger availability guarantees than a single instance but still relies on timing assumptions for safety.

- **Redis lock with Lua scripts**: Uses Lua scripting in Redis to make lock acquisition and release atomic. The release script checks that the lock value matches the client's unique identifier before deleting the key, preventing one client from accidentally releasing another client's lock. This is a best practice even for single-instance locks.

- **Redis lock with fencing (external token service)**: Augments a Redis lock with a separate monotonically increasing counter (potentially stored in a database or consensus system) to generate fencing tokens. The resource validates the token independently. This hybrid approach adds the correctness guarantees that Redis alone cannot provide, at the cost of additional infrastructure complexity.

## Key Concepts

- **Redlock algorithm**: A client attempts to acquire the lock on N independent Redis instances, succeeding only if it obtains the lock on a majority within a time period shorter than the lock's TTL. The algorithm includes clock drift compensation: the effective lock validity is the TTL minus the acquisition time minus a clock drift factor. This majority-based approach is designed to survive up to (N-1)/2 instance failures while maintaining mutual exclusion.

- **Single-instance Redis lock**: Uses `SET resource_name unique_value NX PX ttl_ms` to atomically acquire a lock only if it does not already exist, with an automatic expiration. The unique value (typically a UUID) ensures that only the lock holder can release the lock via a Lua script that checks the value before deleting. This is the simplest form of Redis-based locking and is adequate for many efficiency-lock use cases.

- **Kleppmann's critique**: Martin Kleppmann's 2016 blog post "How to do distributed locking" systematically dismantles Redlock's safety claims. He demonstrates that the algorithm depends on synchrony assumptions (bounded clock drift, bounded process pauses, bounded network delay) that cannot be guaranteed in real systems. His conclusion is that Redlock occupies an uncomfortable middle ground: too complex for efficiency locks (where a single instance suffices) and not safe enough for correctness locks (where you need consensus plus fencing tokens).

- **Fencing tokens**: A strictly increasing integer issued with each lock acquisition that the protected resource uses to reject stale operations. If client A acquires the lock with token 34, then A pauses and the lock expires, client B acquires it with token 35, and A later resumes and tries to write with token 34, the resource rejects A's write because 34 < 35. This mechanism provides safety at the resource level, independent of the lock service's behavior. Redis does not natively provide this capability.

- **Clock dependency**: Redlock fundamentally relies on clocks to determine lock validity. If a Redis instance's clock jumps forward (due to NTP correction, VM migration, or operator error), it can prematurely expire a lock. If a client's clock is slow, it may believe a lock is still valid when it has actually expired on the Redis instances. Unlike consensus protocols such as Raft, which use logical clocks and log indices rather than wall-clock time, Redlock cannot decouple its safety properties from physical time.

- **The safety vs. liveness trade-off in Redlock**: Making the TTL longer improves safety (less chance of premature expiration) but hurts liveness (longer wait if a lock holder crashes). Making it shorter improves liveness but increases the risk of two clients holding the lock simultaneously due to timing variations. There is no TTL value that perfectly balances both concerns, which is a consequence of relying on physical time for a safety property.

## Diagram

A fencing token lets the storage layer reject a write from a paused client whose lock has already been superseded.

```mermaid
sequenceDiagram
    participant A as Client A
    participant L as Lock service
    participant B as Client B
    participant S as Storage
    A->>L: acquire
    L-->>A: "granted, token=33"
    Note over A: long pause, lease expires
    B->>L: acquire
    L-->>B: "granted, token=34"
    B->>S: "write (token=34)"
    S-->>B: "accepted, max seen = 34"
    A->>S: "write (token=33)"
    S-->>A: "rejected, 33 < 34"
```

## Sample Code

Redis lock acquire and release via Lua for atomic owner checks, plus a monotonically increasing fencing token from INCR.

```python
import uuid
import redis

r = redis.Redis()

# Release only if we still own the key (compare-and-delete must be atomic)
RELEASE = r.register_script("""
if redis.call('get', KEYS[1]) == ARGV[1] then
    return redis.call('del', KEYS[1])
end
return 0
""")

def acquire(resource: str, ttl_ms: int = 10_000):
    owner = uuid.uuid4().hex                       # unique value per holder
    # SET NX PX is atomic: set only if absent, with expiry
    if r.set(f"lock:{resource}", owner, nx=True, px=ttl_ms):
        token = r.incr(f"fence:{resource}")        # monotonic fencing token
        return owner, token
    return None

def release(resource: str, owner: str) -> bool:
    return bool(RELEASE(keys=[f"lock:{resource}"], args=[owner]))

class Storage:
    """The resource itself must enforce fencing; the lock alone cannot."""
    def __init__(self):
        self.max_token = 0
        self.data = {}
    def write(self, key, value, token):
        if token < self.max_token:
            raise PermissionError(f"stale token {token} < {self.max_token}")
        self.max_token = token
        self.data[key] = value

lock = acquire("invoice-42")
if lock:
    owner, token = lock
    Storage().write("invoice-42", "paid", token)
    release("invoice-42", owner)
```

## Reject a stale writer at the resource

A delayed write with fence 41 arrives after a write with fence 42. The destination remembers its greatest accepted fence. This example accepts one update per grant and assumes an authoritative monotonically increasing issuer.

```python
highest = 40
for token in [42, 41, 42, 43]:
    accepted = token > highest
    highest = max(highest, token)
    print(token, accepted)
```

```text
42 True
41 False
42 False
43 True
```

## Common Interview Questions

- **Explain the Redlock algorithm step by step. What happens if some Redis instances are down?** The client generates a unique ID, records the current time, and attempts to acquire the lock on all N instances with a short per-instance timeout. It counts how many instances granted the lock. If a majority (N/2 + 1 or more) granted it and the elapsed time is less than the TTL, the lock is acquired with a reduced validity period. If fewer than a majority, the client releases the lock on all instances. If some instances are down, the algorithm still succeeds as long as a majority are reachable.

- **What is Kleppmann's main argument against Redlock, and do you agree?** Kleppmann argues that Redlock's safety depends on timing assumptions (bounded clock drift, bounded process pauses) that are violated in real distributed systems. A GC pause or clock jump can cause two clients to hold the lock simultaneously. He recommends using a consensus system with fencing tokens for correctness locks. The argument is widely considered valid for correctness-critical applications; Redlock may still be acceptable for efficiency locks.

- **How do fencing tokens work, and why can't standard Redis provide them?** A fencing token is a monotonically increasing integer assigned to each lock acquisition. The protected resource tracks the highest token it has seen and rejects operations with lower tokens. Standard Redis cannot guarantee monotonically increasing tokens across multiple independent instances because they do not share state or use consensus. Generating a truly monotonic sequence requires a consensus-based system or a single authoritative counter.

- **When would you use a single Redis lock vs. Redlock vs. ZooKeeper/etcd?** A single Redis lock is simple and fast, suitable for efficiency locks like job deduplication. Redlock adds fault tolerance against Redis instance failure but does not fundamentally improve correctness guarantees. ZooKeeper or etcd use consensus protocols to provide strong consistency, making them appropriate for correctness locks where data integrity depends on mutual exclusion. The choice depends on the cost of lock failure in your specific use case.

- **How would you implement a Redis-based lock with fencing in practice?** Acquire the lock using the standard `SET NX PX` approach or Redlock. When the lock is acquired, also increment an atomic counter (in a consensus-backed store like etcd, or a serializable database) to generate a fencing token. Pass the token to the protected resource with every operation. The resource maintains the highest token seen and rejects any operation with a lower token. This hybrid approach gives you Redis's speed for the common case and consensus-backed safety for the critical path.

## Real-World Examples

- **Redis-based job queue deduplication**: Many distributed task queues (such as Sidekiq with Redis) use Redis locks to ensure that a scheduled job runs on only one worker. If the lock fails and two workers process the same job, the result is duplicate work but not data corruption. This is the canonical efficiency lock use case where a simple Redis lock with TTL is entirely appropriate and Redlock would be over-engineering.

- **Distributed rate limiting with Redis**: Services like API gateways use Redis to track request counts per client within a time window. A Redis lock can coordinate updates to the counter, but since slightly exceeding the rate limit is tolerable, this is another efficiency lock scenario. Redlock is sometimes used here for higher availability, though the timing-dependence criticism applies less because approximate behavior is acceptable.

- **The Redlock debate as a design lesson**: The 2016 exchange between Kleppmann and antirez is itself a widely-referenced real-world example in system design education. It demonstrates how to reason about distributed system correctness: identify the assumptions your algorithm depends on, consider what happens when those assumptions are violated, and match your approach to the actual safety requirements of your application.

## Review questions

**1. Why is a random lock value insufficient?**

It can identify an owner during release but gives the resource no ordering between owners.

**2. What if one grant authorizes several writes?**

Track the grant plus an operation sequence or deduplication key. Persist the comparison with the effect.

## Useful Links

- [Redis: Distributed Locks with Redis (Redlock)](https://redis.io/docs/reference/patterns/distributed-locks/)
- [Martin Kleppmann: How to Do Distributed Locking](https://martin.kleppmann.com/2016/02/08/how-to-do-distributed-locking.html)
- [Salvatore Sanfilippo: Is Redlock Safe? (Response)](http://antirez.com/news/101)
- [Wikipedia: Distributed lock manager](https://en.wikipedia.org/wiki/Distributed_lock_manager)
- [Aphyr: Jepsen -- Redis](https://aphyr.com/posts/283-jepsen-redis)
