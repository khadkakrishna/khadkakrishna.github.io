# Flash Sale Inventory Locking

> **TLDR:** Flash sale inventory locking is the challenge of accurately tracking and decrementing limited inventory under extreme concurrent demand (thousands of simultaneous purchase attempts), preventing overselling while maintaining responsiveness through a combination of caching, queuing, and atomic operations.

## Description

- Flash sale inventory locking is the system design challenge of accurately tracking and decrementing a limited inventory under extreme concurrent demand, where thousands or millions of users attempt to purchase simultaneously.
- The system must prevent overselling (selling more items than available), prevent underselling (failing to sell available items due to false contention), and maintain responsiveness under load. This is one of the most demanding concurrent programming problems in production.
- The fundamental challenge is a thundering herd problem. If 100,000 users simultaneously try to buy one of 1,000 items, a straightforward SELECT FOR UPDATE serializes all requests through a single row lock, spiking response times to seconds or minutes.
- The standard solution involves multiple layers of filtering and defense. The first layer is admission control: rate limiting and frontend gating ensure only a manageable number of requests reach the backend.
- The second layer is a fast pre-filter using Redis: an atomic `DECR` operation checks whether inventory is still available in single-digit milliseconds. If the counter is zero, the request is rejected immediately. Only requests that pass proceed to the database.
- The database layer uses optimistic locking for the final authoritative decrement: `UPDATE inventory SET quantity = quantity - 1 WHERE item_id = ? AND quantity > 0` -- a single atomic statement that succeeds only if inventory is available. The affected-rows count tells the application whether it succeeded.
- The two-phase reservation pattern adds another level of robustness. Instead of immediately committing a purchase, the system creates a reservation with an expiry time. If payment fails or the timer expires, the reservation is released and inventory is restored.
- This prevents the common problem of inventory being permanently locked by users who add to cart but never pay.
- Eventual consistency between the fast path (Redis) and the authoritative store (database) is an accepted tradeoff. Compensation logic (reconciliation jobs) corrects any discrepancies.
- The important invariant is that the database is always the source of truth, and Redis is a best-effort fast filter.

## Types / Categories

- **Pessimistic locking (SELECT FOR UPDATE)**: Serializes access to the inventory row. Simple and correct but severely limits throughput. Suitable only for low-concurrency scenarios.
- **Optimistic locking (CAS/versioned updates)**: Uses compare-and-swap or version numbers to detect conflicts. Higher concurrency than pessimistic locking but requires retry logic on conflict.
- **Atomic counter (Redis DECR)**: Uses Redis as a fast pre-filter with atomic decrement operations. Sub-millisecond latency but must be reconciled with the authoritative database.
- **Queue-based serialization**: Funnels all purchase requests into a queue and processes them sequentially. Converts the thundering herd into an orderly stream at the cost of increased latency for individual requests.
- **Token bucket / reservation**: Pre-allocates a limited number of purchase tokens. Users must acquire a token before attempting purchase. This is admission control at the application level.

## Key Concepts

- **Optimistic vs. pessimistic locking**: Pessimistic locking (SELECT FOR UPDATE) serializes access but limits throughput. Optimistic locking (compare-and-swap or `UPDATE ... WHERE quantity > 0`) allows higher concurrency with retry on conflict. For flash sales, optimistic locking or atomic operations are essential.

- **Redis atomic decrement**: Using `DECR` or Lua scripts in Redis provides single-digit-millisecond atomic inventory checks, acting as a fast pre-filter before hitting the database for the authoritative commit. The Redis counter absorbs the bulk of the thundering herd, letting only a manageable number of requests reach the database.

- **Request queuing**: Incoming purchase requests are funneled into a queue; a controlled number of workers process them sequentially against the inventory, converting a thundering herd into an orderly stream. This smooths out the load spike but adds latency for each individual request.

- **Two-phase reservation**: A reservation is created first (decrementing available count with an expiry), and if payment fails within a timeout, the reservation expires and inventory is released back. This prevents inventory from being permanently locked by abandoned carts.

- **Rate limiting and admission control**: Only a fraction of incoming requests (roughly matching available inventory) are admitted to the purchase flow. The rest receive an immediate "sold out" response. This is the first line of defense against the thundering herd.

- **Eventual consistency and compensation**: If the fast path (Redis) and the authoritative store (database) diverge, compensation logic (reconciliation jobs) corrects the discrepancy. The database is always the source of truth; Redis is a best-effort optimization layer.

## Diagram

Requests pass admission control and a Redis atomic decrement before a conditional database update creates a time-limited reservation that payment either confirms or releases.

```mermaid
sequenceDiagram
    participant U as Users
    participant G as Gateway rate limiter
    participant R as Redis counter
    participant S as Order service
    participant DB as Database
    participant P as Payment
    U->>G: 100K purchase requests
    G->>R: admitted requests only
    R->>R: DECR stock
    R-->>U: sold out if result below 0
    R->>S: passed pre-filter
    S->>DB: UPDATE inventory SET qty = qty - 1 WHERE qty > 0
    DB-->>S: 1 row affected, create reservation with TTL
    S->>P: charge within 10 minutes
    alt payment succeeds
        P-->>S: confirmed
        S->>DB: mark reservation PAID
    else payment fails or TTL expires
        S->>DB: release reservation, qty + 1
        S->>R: INCR stock
    end
```

## Sample Code

A Python purchase path combining a Lua-atomic Redis pre-filter with an authoritative conditional `UPDATE` and an expiring reservation.

```python
import uuid
import psycopg2
import redis

r = redis.Redis()
db = psycopg2.connect("dbname=shop")

# Atomic check-and-decrement: never lets the counter go below zero.
DECR_IF_AVAILABLE = r.register_script("""
local stock = tonumber(redis.call('GET', KEYS[1]) or '0')
if stock <= 0 then return -1 end
return redis.call('DECR', KEYS[1])
""")

def reserve(item_id: int, user_id: int):
    # Layer 1: Redis absorbs the thundering herd in about a millisecond.
    if DECR_IF_AVAILABLE(keys=[f"stock:{item_id}"]) < 0:
        return None                                   # sold out, no DB touched
    reservation_id = str(uuid.uuid4())
    try:
        with db, db.cursor() as cur:                  # one transaction
            # Layer 2: authoritative atomic decrement, no explicit row lock held.
            cur.execute(
                "UPDATE inventory SET quantity = quantity - 1 "
                "WHERE item_id = %s AND quantity > 0", (item_id,))
            if cur.rowcount == 0:                     # DB says sold out; Redis was optimistic
                raise RuntimeError("sold out")
            cur.execute(
                "INSERT INTO reservations (id, item_id, user_id, expires_at) "
                "VALUES (%s, %s, %s, now() + interval '10 minutes')",
                (reservation_id, item_id, user_id))
        return reservation_id
    except Exception:
        r.incr(f"stock:{item_id}")                    # compensate the fast path
        return None

def release_expired():                                # run every minute as a sweeper job
    with db, db.cursor() as cur:
        cur.execute("""
            WITH gone AS (
              DELETE FROM reservations WHERE status = 'held' AND expires_at < now()
              RETURNING item_id)
            UPDATE inventory i SET quantity = quantity + g.n
            FROM (SELECT item_id, count(*) AS n FROM gone GROUP BY item_id) g
            WHERE i.item_id = g.item_id""")
```

## Reserve the last unit conditionally

With one item left, two buyers can both observe availability. Put the quantity predicate in the decrement operation. This SQLite fixture runs two requests sequentially to demonstrate affected-row semantics.

```python
import sqlite3
db = sqlite3.connect(":memory:")
db.execute("CREATE TABLE stock(n INT)")
db.execute("INSERT INTO stock VALUES (1)")
for buyer in ["A", "B"]:
    changed = db.execute("UPDATE stock SET n=n-1 WHERE n>0").rowcount
    print(buyer, changed)
```

```text
A 1
B 0
```

## Common Interview Questions

- How would you design a system to handle a flash sale with 1 million concurrent users and 1,000 available items?
- Explain the difference between optimistic and pessimistic locking in the context of inventory management.
- How does Redis help prevent a thundering herd during a flash sale?
- What is the two-phase reservation pattern, and why is it important for flash sales?
- How do you prevent overselling while maintaining sub-second response times?

## Real-World Examples

- **Shopify**: Handles flash sales for brands like Kylie Cosmetics and Supreme. Shopify uses a multi-layered approach with edge caching, Redis-based inventory pre-checks, and queue-based serialization of checkout requests. Their system has processed millions of checkout attempts per minute during peak flash sales.
- **Ticketmaster**: Manages inventory for concert and event tickets under extreme demand (Taylor Swift Eras Tour, etc.). Uses a virtual waiting room (queue-based admission control), token-based reservation system, and distributed inventory tracking to handle millions of simultaneous users.
- **Amazon Prime Day**: Amazon's internal flash sale system uses a combination of edge-level rate limiting, distributed cache-based inventory tracking, and optimistic locking in the ordering database. The system is designed to handle peak loads of hundreds of thousands of orders per second.

## Review questions

**1. What else belongs in the transaction?**

Write the reservation and its unique request identity so a lost response can be reconciled.

**2. How should expiry race with payment?**

Allow a conditional transition from held to either paid or expired. Release stock only on a successful expiry transition.

## Useful Links

- [Designing a Flash Sale System -- ByteByteGo (Alex Xu)](https://bytebytego.com/)
- [Redis Documentation -- Transactions and Lua Scripting](https://redis.io/docs/interact/transactions/)
- [Shopify Engineering -- Flash Sales at Scale](https://shopify.engineering/)
- [Amazon -- Scaling to Handle a Flash Sale (AWS Architecture Blog)](https://aws.amazon.com/blogs/architecture/)
- [Martin Kleppmann -- Designing Data-Intensive Applications, Chapter 7: Transactions](https://dataintensive.net/)
