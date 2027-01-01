# A URL Shortener at Scale (PostgreSQL, Redis)

> **TLDR:** Scaling a URL shortener to billions of redirects per day means allocating IDs without a single hot counter, putting a Redis cache (with negative caching and stampede protection) in front of hash-sharded PostgreSQL, and moving click analytics off the redirect path into an asynchronous Kafka pipeline.

## What changes at scale

The [single-machine design](01-url-shortener-one-machine.md) handles millions of links comfortably. At billions of redirects per day, each piece needs to be spread across nodes, and each spreading decision introduces a new failure mode:

| Component | One machine | At scale | New problem introduced |
| --- | --- | --- | --- |
| ID generation | One PostgreSQL sequence | Block allocation or Snowflake-style IDs | Gaps, code length, clock dependence |
| Redirect reads | Unique index + local cache | Redis cluster + in-process cache | Stampedes, hot keys, stale entries |
| Storage | One table | Hash-sharded PostgreSQL | Routing, resharding, cross-shard queries |
| Analytics | Inline insert | Kafka + stream processing | Eventual counts, duplicates |
| Geography | One region | Regional read replicas and caches | Replication lag on new links |

**Commonly asked at:** Amazon, Google, Bloomberg

## Capacity estimates

Illustrative numbers to drive the design; state your assumptions out loud in an interview.

| Quantity | Assumption | Result |
| --- | --- | --- |
| New links | 100 million per day | about 1,200 writes/sec average |
| Redirects | 100:1 read:write | about 10 billion/day, about 115,000/sec average, several times that at peak |
| Storage | ~500 bytes per link with indexes | ~50 GB/day, ~18 TB/year before replication |
| Cache | Hot set of, say, 20% of recent links | Tens to hundreds of GB of Redis memory |

The conclusions: writes are modest and could almost fit on one primary; reads need a cache tier; storage growth over years needs sharding; and peak redirect traffic per region needs horizontally scaled stateless app servers behind load balancers.

## Distributed ID generation

### Options compared

| Scheme | Code length for large ids | Coordination | Failure behaviour |
| --- | --- | --- | --- |
| Block (range) allocation from a durable counter | Short: ids stay dense, ~7 base-62 chars for trillions | One counter call per block, e.g. per 10,000 ids | Crashed servers waste the rest of their block (harmless gaps) |
| Snowflake-style 64-bit ids | Long: values near 2^63 need 11 base-62 chars | None at runtime (machine ID assigned once) | Depends on clocks; clock rollback can duplicate ids without guards |
| Random codes + unique insert | Chosen length, e.g. 7-8 chars | None, but needs the shard's unique index | Retry on collision; rate grows as space fills |
| Dedicated ticket service | Short | Network call per id or per block | Must itself be highly available |

### Why block allocation fits shorteners

Snowflake IDs are excellent for ordering and for systems where id length does not matter, but they are sparse: a Snowflake value encodes a timestamp in the high bits, so even the first id is enormous and encodes to about 11 base-62 characters. That undermines the product. Block allocation keeps ids dense, so codes stay as short as the number of links ever created allows.

The counter that hands out blocks must be durable. A Redis `INCRBY` counter is tempting, but if Redis loses recent writes (failover to a lagging replica, or persistence disabled) it can hand out a block twice, producing duplicate codes. A PostgreSQL sequence or ticket table with a standby is a safer source; it is called only once per block, so its throughput is not a concern. See [Database Ticket Servers](../03-data-modeling-and-sql/09-database-ticket-servers.md) and [Distributed ID Generation](../04-nosql-partitioning-and-ids/08-distributed-id-generation.md).

```sql
-- Each nextval reserves the block (value - 10000, value].
CREATE SEQUENCE id_blocks INCREMENT BY 10000 START WITH 10000;
SELECT nextval('id_blocks');   -- 10000 -> this server owns ids 1..10000
SELECT nextval('id_blocks');   -- 20000 -> next server owns ids 10001..20000
```

## Sharding the link table

### Choosing the shard key

Shard by the short code (or a hash of it). The dominant operation is "look up one code", and that must hit exactly one shard. Sharding by user or by creation time would scatter redirects or concentrate all new, hot links on the newest shard.

### Logical slots instead of `hash % N`

`hash(code) % number_of_shards` remaps almost every key when you add a shard. A standard fix is a fixed number of logical slots (say 1,024) with a small, versioned slot-to-shard map. Adding capacity means moving some slots, not rehashing everything. Consistent hashing achieves the same goal differently; see [Consistent Hashing](../04-nosql-partitioning-and-ids/07-consistent-hashing.md) and [Sharding and Partitioning](../04-nosql-partitioning-and-ids/05-sharding-and-partitioning.md).

Because each code lives on exactly one shard, the unique constraint on `short_code` still holds globally: two rows with the same code would have to be on the same shard.

What you lose: queries like "all links created by user 42" now fan out to every shard. Serve them from a secondary index table sharded by `user_id`, or from the analytics store.

## The read path

### Cache-aside with Redis

On each redirect the app server checks an in-process cache, then Redis, then the owning shard. Popularity is heavily skewed (a small fraction of links receives most clicks), so even a modest cache absorbs most reads. Short codes are effectively immutable, which makes caching unusually safe: the only invalidation events are deletion, expiry and abuse takedowns, which you can publish explicitly.

### Negative caching and bloom filters

Requests for codes that do not exist (typos, scanners, attackers generating random codes) miss every cache and land on the database. Cache "not found" results with a short TTL, or keep a Bloom filter of existing codes in each app server to reject impossible codes without a lookup. See [Bloom Filters](../04-nosql-partitioning-and-ids/13-bloom-filters.md).

### Stampedes and hot keys

- **Stampede**: when a viral link's cache entry expires, thousands of concurrent requests miss at once and hit the shard. Use request coalescing (single-flight: one request fetches, others wait for its result), a short Redis lock (`SET key NX PX`), or refresh popular entries before they expire. Add jitter to TTLs so entries created together do not expire together. See [Cache Concurrency Control](../05-caching-and-fast-reads/05-cache-concurrency-control.md).
- **Hot key**: a single Redis key receiving a huge request rate saturates the one node that owns it. An in-process TTL cache on every app server (a few seconds is enough) spreads that load across the fleet; alternatively replicate the key under several suffixed names. See [Hot Partitions](../04-nosql-partitioning-and-ids/06-hot-partitions.md).

### Diagram: redirect sequence

A redirect is served from Redis when possible, falls back to the owning PostgreSQL shard on a miss, and emits the click event asynchronously to Kafka.

```mermaid
sequenceDiagram
    participant U as Browser
    participant A as App server
    participant R as Redis
    participant S as "Shard N (PostgreSQL)"
    participant K as Kafka
    U->>A: GET /aZ3k9
    A->>R: GET url:aZ3k9
    alt cache hit
        R-->>A: long_url
    else cache miss
        R-->>A: nil
        A->>S: SELECT long_url WHERE short_code = aZ3k9
        S-->>A: long_url
        A->>R: SET url:aZ3k9 with TTL
    end
    A-)K: publish click event (async)
    A-->>U: 302 Location long_url
```

## Worked example: allocator, routing and read path

```python
import hashlib
import json
import random
import threading
import time

import psycopg
import redis
from confluent_kafka import Producer

cache = redis.Redis(host="redis", decode_responses=True)
producer = Producer({"bootstrap.servers": "kafka:9092", "linger.ms": 50})
ticket_db = psycopg.connect("dbname=tickets", autocommit=True)

BLOCK = 10_000
SLOTS = 1024
NOT_FOUND = "__none__"            # sentinel for negative caching

class IdAllocator:
    """Reserve blocks from a durable sequence, then hand out ids from memory."""
    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._next = self._end = 0

    def next(self) -> int:
        with self._lock:
            if self._next >= self._end:
                (block_end,) = ticket_db.execute("SELECT nextval('id_blocks')").fetchone()
                self._next, self._end = block_end - BLOCK, block_end
            self._next += 1
            return self._next

def slot_for(code: str) -> int:
    digest = hashlib.blake2b(code.encode(), digest_size=8).digest()
    return int.from_bytes(digest, "big") % SLOTS

def resolve(code: str, slot_map: dict[int, psycopg.Connection]) -> str | None:
    key = f"url:{code}"
    url = cache.get(key)
    if url is None:                                    # miss: read from the owning shard
        row = slot_map[slot_for(code)].execute(
            "SELECT long_url FROM urls WHERE short_code = %s", (code,)
        ).fetchone()
        url = row[0] if row else NOT_FOUND
        ttl = 3600 + random.randint(0, 300) if row else 60   # jitter; short negative TTL
        cache.set(key, url, ex=ttl)
    if url == NOT_FOUND:
        return None
    event = {"code": code, "ts": time.time()}
    producer.produce("clicks", key=code, value=json.dumps(event))  # buffered, non-blocking
    producer.poll(0)                                   # serve delivery callbacks
    return url
```

Points worth calling out:

- The allocator takes a lock because a web server handles requests concurrently; without it two threads could return the same id.
- `slot_map` is loaded from a small configuration store and refreshed when slots move.
- `produce` only enqueues into a local buffer, so a slow Kafka cluster does not slow redirects. If the buffer fills, `produce` raises `BufferError`; for analytics it is reasonable to drop and count the loss rather than block the redirect.

## Click analytics off the hot path

Writing a row per click to the link shards would multiply their write load by the read:write ratio. Instead, the redirect emits an event and returns. A stream processor consumes the topic, aggregates per code and time bucket, and writes into an analytics store built for aggregation (a columnar OLAP database, or pre-aggregated counters). Consequences to state in an interview:

- Counts are eventually consistent, typically seconds behind.
- Delivery is at-least-once, so the aggregator should de-duplicate (an event id) or accept small over-counts.
- Unique-visitor counts are expensive to compute exactly; approximate sketches such as HyperLogLog are the standard tool. See [HyperLogLog](../10-analytics-and-sketches/04-hyperloglog-cardinality-estimation.md) and [Raw Events vs Derived Analytics](../10-analytics-and-sketches/07-raw-events-vs-derived-analytics.md).

## Multi-region and geo-routing

DNS-based geo routing or anycast sends users to the nearest region, where a local cache and read replicas serve redirects. Writes go to the home region of the shard. The classic edge case: a user creates a link and immediately shares it; a friend in another region clicks before replication catches up and gets a 404. Fixes:

- On a regional miss, fall back to the home region before returning 404 (and do not negatively cache in that window).
- Or embed the home region in the code (one character) so any region knows where to ask.

## Architecture overview

```mermaid
flowchart LR
    U["Users"] --> DNS["Geo DNS or anycast"]
    DNS --> LB["Load balancer"]
    LB --> APP["Stateless app servers (local TTL cache)"]
    APP --> RC["Redis cluster"]
    APP --> SH["PostgreSQL shards (by slot)"]
    APP --> T["ID block sequence"]
    APP -.->|"click events"| K["Kafka"]
    K --> SP["Stream aggregator"]
    SP --> OLAP["Analytics store"]
```

## Real-World Examples

- **Bitly**: Its engineering talks describe evolving from a simple core into a distributed system with separate services, queues and analytics pipelines as traffic grew.
- **Twitter Snowflake**: Twitter announced Snowflake in 2010 to generate roughly time-ordered 64-bit ids without a central database, a design that has been widely copied.
- **Instagram**: Described generating ids inside PostgreSQL shards by combining a timestamp, a logical shard id and a per-shard sequence, an approach inspired by Snowflake.

## Review questions

**1. Why might Snowflake IDs be a poor fit for a URL shortener, even though they scale well?**
They are sparse 64-bit values whose high bits hold a timestamp, so even early ids encode to about 11 base-62 characters, which defeats the purpose of a short link. Block allocation from a durable counter keeps ids dense and codes short, and needs only one coordination call per block.

**2. Why should the block counter not be a plain Redis `INCRBY`?**
If Redis loses acknowledged increments, for example during failover to a replica that had not received them or with persistence disabled, it can hand out the same block twice and two servers will mint identical codes. Use a durable, replicated counter such as a PostgreSQL sequence; it is called rarely, so its latency does not matter.

**3. What shard key do you choose for the links table, and what does it cost?**
The short code (hashed), because redirects look up one code and should hit one shard, and the unique constraint stays enforceable per shard. The cost is that per-user queries fan out to all shards, so they need a secondary index table keyed by user or an analytics store.

**4. Why use logical slots rather than `hash % N` for routing?**
With `hash % N`, changing N remaps almost every key, forcing a near-total data migration. Mapping keys to a fixed number of slots and slots to shards means rebalancing moves whole slots, touching only the data that needs to move.

**5. A viral link gets millions of clicks per minute. What breaks and how do you protect it?**
The single Redis node owning the key becomes hot, and if the entry expires a stampede hits the shard. Add a short-lived in-process cache on every app server, coalesce concurrent misses (single-flight or a short lock), refresh popular entries before expiry, and jitter TTLs.

**6. Why cache "not found" results?**
Requests for nonexistent codes miss every cache layer and hit the database; attackers or scanners can exploit this to load the shards. A short-TTL negative cache entry or a Bloom filter of existing codes stops repeated misses cheaply. Keep the negative TTL short so a newly created code becomes visible quickly.

**7. How do you add click analytics without slowing redirects?**
Emit a click event to a local producer buffer and return the redirect immediately; a stream processor aggregates events into an analytics store. Accept eventual consistency, de-duplicate on an event id or tolerate small over-counts from at-least-once delivery, and use sketches such as HyperLogLog for unique visitors.

**8. A link created in one region 404s for a user in another region. Why, and how do you fix it?**
The remote region's replica has not yet received the new row. Fall back to the shard's home region on a local miss before returning 404, avoid negatively caching during that window, or encode the home region in the code so lookups route correctly.

## Useful Links

- [System Design Primer](https://github.com/donnemartin/system-design-primer)
- [Redis Documentation](https://redis.io/docs/)
- [Instagram Engineering -- Sharding and IDs at Instagram](https://instagram-engineering.com/sharding-ids-at-instagram-1cf5a71e5a5c)
- [Twitter -- Announcing Snowflake](https://blog.twitter.com/engineering/en_us/a/2010/announcing-snowflake)
- [High Scalability -- Bitly: Lessons Learned Building a Distributed System](http://highscalability.com/blog/2014/7/14/bitly-lessons-learned-building-a-distributed-system-that-han.html)
