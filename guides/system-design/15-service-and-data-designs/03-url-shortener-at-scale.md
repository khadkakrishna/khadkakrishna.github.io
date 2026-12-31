# A URL Shortener at Scale (PostgreSQL, Redis)

> **TLDR:** Scaling a URL shortener to billions of redirects per day requires partitioning the PostgreSQL data store, adding a Redis caching layer for hot reads, and distributing ID generation across multiple nodes.

## Description

- The single-machine URL shortener works fine for millions of links, but when traffic reaches billions of redirects per day -- as services like Bitly and TinyURL experience -- every component becomes a bottleneck.
- The database cannot handle the read throughput, a single sequence cannot generate IDs fast enough, and a single server cannot process all the HTTP requests. Scaling the URL shortener requires distributing each of these responsibilities across multiple nodes.
- The first scaling challenge is ID generation. A single PostgreSQL sequence becomes a bottleneck when multiple application servers need unique IDs simultaneously.
- Solutions include range-based allocation (each server pre-fetches a block of 10,000 IDs and allocates locally until exhausted), Snowflake-style IDs (encoding timestamp, machine ID, and sequence into a 64-bit integer), or a dedicated ID generation service. Each approach trades simplicity for throughput and independence -- range allocation is simplest but wastes IDs when servers restart.
- The read path is where most scaling effort goes, since URL shorteners are overwhelmingly read-heavy (redirect lookups vastly outnumber URL creations).
- A Redis read-through cache sits between the application and PostgreSQL: on each redirect, the application checks Redis first. On a cache hit (the common case for popular links), the response is served in microseconds without touching the database. On a cache miss, the application reads from PostgreSQL, populates the cache with a TTL, and serves the response.
- For viral links that receive millions of redirects, this cache absorbs nearly all the database load.
- Database sharding distributes storage and query load horizontally. The URL table is partitioned by short code hash across multiple PostgreSQL instances. Each shard is a fully independent database that handles a subset of the keyspace.
- Consistent hashing or range-based partitioning determines which shard owns each short code. Sharding also enables geographic distribution -- shards can be placed in regions close to the traffic they serve.
- Analytics present a separate scaling challenge. Writing a click record to PostgreSQL on every redirect would overwhelm the database.
- Instead, click events are logged to a Kafka topic or in-memory buffer and processed asynchronously by a stream processing pipeline. This keeps the redirect path fast (just a cache lookup and redirect) while still capturing analytics data for offline analysis.

**Commonly asked at:** Amazon, Google, Bloomberg

## Key Concepts

- **Distributed ID generation**: Using range-based allocation (each node pre-fetches a block of IDs), Snowflake-style IDs, or a dedicated ID service to avoid a single-point bottleneck on sequence generation. Snowflake IDs are particularly elegant for URL shorteners because they embed a timestamp, enabling time-ordered iteration and natural expiration checks without an additional column.

- **Redis read-through cache**: Caching the short-code-to-URL mapping in Redis with a TTL; on cache miss, read from PostgreSQL and populate the cache, dramatically reducing database load for popular links. Cache hit rates for URL shorteners are typically above 99% because a small number of popular links account for the vast majority of redirects (following a power-law distribution).

- **Database sharding**: Partitioning the URL table by short code hash across multiple PostgreSQL instances to distribute storage and query load horizontally. Sharding by the short code (rather than by user or creation time) ensures that redirect lookups -- the dominant operation -- hit only a single shard. The shard routing logic can be embedded in the application or handled by a proxy layer.

- **Write-behind analytics**: Logging click events to a Kafka topic or buffer rather than writing to PostgreSQL synchronously, so redirect latency stays low and analytics are processed asynchronously. The analytics pipeline can compute click counts, geographic distributions, referrer breakdowns, and time-series trends without affecting the real-time redirect path.

- **Geo-routing**: Using DNS-based or anycast routing to direct users to the nearest edge, with a local Redis cache backed by a regionally replicated database. Geo-routing reduces redirect latency by serving the response from the closest data center. For global services, this can mean the difference between 20ms and 200ms redirect latency.

- **Hot key mitigation**: Viral links that receive disproportionate traffic can be replicated across multiple Redis shards or served from an in-process LRU cache. A single Redis key receiving millions of requests per second can saturate a single Redis instance. Replicating hot keys across multiple instances or caching them in application memory distributes the load.

## Diagram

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
        A->>R: SETEX url:aZ3k9 with TTL
    end
    A-)K: publish click event (async)
    A-->>U: 302 Location long_url
```

## Sample Code

Range-allocated IDs, hash-based shard routing, a Redis read-through cache and fire-and-forget click logging.

```python
import hashlib, json
import redis
from kafka import KafkaProducer

cache = redis.Redis(host="redis", decode_responses=True)
producer = KafkaProducer(bootstrap_servers="kafka:9092",
                         value_serializer=lambda v: json.dumps(v).encode())
BLOCK = 10_000

class IdAllocator:
    """Each app server reserves a block of ids with one atomic INCRBY."""
    def __init__(self):
        self.next_id = self.end = 0

    def next(self) -> int:
        if self.next_id >= self.end:
            self.end = cache.incrby("id:block_end", BLOCK)   # shared counter
            self.next_id = self.end - BLOCK
        self.next_id += 1
        return self.next_id

def shard_for(code: str, shards: list):
    h = int(hashlib.md5(code.encode()).hexdigest(), 16)
    return shards[h % len(shards)]    # production: consistent hashing to ease resharding

def resolve(code: str, shards: list) -> str | None:
    url = cache.get(f"url:{code}")
    if url is None:                                          # cache miss: read-through
        with shard_for(code, shards).cursor() as cur:
            cur.execute("SELECT long_url FROM urls WHERE short_code = %s", (code,))
            row = cur.fetchone()
        if row is None:
            return None
        url = row[0]
        cache.setex(f"url:{code}", 3600, url)                # TTL bounds staleness
    producer.send("clicks", {"code": code})                  # async: keeps redirect fast
    return url
```

## Common Interview Questions

- How would you design ID generation for a URL shortener that runs across 100 application servers?
- What caching strategy would you use for a URL shortener that handles 100,000 redirects per second?
- How do you handle a viral link that gets 10 million clicks in an hour without overwhelming your cache or database?
- Describe how you would shard the URL database. What is your shard key, and how do you handle rebalancing?
- How would you add real-time click analytics without increasing redirect latency?

## Real-World Examples

- **Bitly**: Scaled from a single-machine architecture to a globally distributed system handling billions of links, using sharded databases, distributed caching, and a Kafka-based analytics pipeline.
- **Instagram**: Developed the Snowflake-inspired ID generation scheme (encoding timestamp, shard ID, and per-shard sequence into 64-bit integers) that is now the standard approach for distributed ID generation.
- **Twitter**: Created the Snowflake ID generation service specifically to solve the distributed unique ID problem at scale, open-sourcing the design that influenced nearly every subsequent URL shortener and social platform.

## Useful Links

- [System Design Primer -- Design a URL Shortener](https://github.com/donnemartin/system-design-primer)
- [Redis Documentation -- Caching Patterns](https://redis.io/docs/manual/patterns/)
- [Instagram Engineering -- Sharding and IDs at Instagram](https://instagram-engineering.com/sharding-ids-at-instagram-1cf5a71e5a5c)
- [Twitter -- Snowflake ID Generation](https://blog.twitter.com/engineering/en_us/a/2010/announcing-snowflake)
- [High Scalability -- Bitly Architecture](http://highscalability.com/blog/2014/7/14/bitly-lessons-learned-building-a-distributed-system-that-han.html)
