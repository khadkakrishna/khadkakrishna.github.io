# Redis GEO Hot Path

> **TLDR:** Redis GEO commands provide an in-memory geospatial index with sub-millisecond proximity queries, making it the go-to solution for the latency-critical "hot path" of location-intensive applications like ride-sharing dispatch and real-time delivery tracking.

## Description

- The "hot path" in location-intensive applications is the latency-critical flow that must execute on every user interaction -- matching a rider to the nearest available driver, finding open restaurants around a hungry user, or tracking a delivery courier in real time.
- This hot path demands sub-millisecond query latency, high write throughput (millions of location updates per second), and the ability to handle concurrent reads and writes without degradation. Redis GEO commands are purpose-built for exactly this workload.
- Under the hood, Redis GEO stores geo-indexed members in a standard sorted set (ZSET) using geohash-encoded scores. When you call GEOADD to insert a member with a longitude and latitude, Redis encodes the coordinates as a 52-bit geohash integer and stores it as the sorted set score.
- This design means that all standard ZSET operations (ZREM for removal, ZCARD for counting, ZSCORE for reading the encoded location) work transparently on geo data, and proximity queries (GEOSEARCH, GEORADIUS) are implemented as efficient range scans on the geohash scores.
- The typical pattern for a ride-sharing or delivery application is to call GEOADD on every location heartbeat from drivers or couriers (typically every 3 to 5 seconds). When a rider requests a match, the system calls GEOSEARCH to find all drivers within a given radius, sorted by distance.
- A single Redis instance can handle hundreds of thousands of GEOADD operations per second and serve GEOSEARCH queries in under a millisecond, making it possible to serve an entire city's matching workload from a small number of Redis instances.
- For very large deployments spanning many cities or regions, the geo sorted set can be sharded by geographic region (one key per city or per geohash prefix region) so that queries remain local to a single shard. This avoids cross-shard queries and keeps latency predictable.
- Redis Cluster can manage the sharding automatically, or the application can implement its own routing logic based on the query location.
- One operational challenge with Redis GEO is handling stale data. Redis does not support per-member TTL within a sorted set, so if a driver goes offline without explicitly removing their location, their stale entry remains in the index and may appear in query results.
- Standard mitigation strategies include: maintaining a secondary key with a TTL that tracks each member's last heartbeat, running a periodic cleanup job that removes members whose last update exceeds a threshold, or storing a timestamp alongside the member data and filtering stale entries at query time.

## Types / Categories

- **Single-instance GEO** -- all geo data in one Redis instance; simplest to operate, suitable for a single city or region with up to a few million members.
- **Sharded by region** -- separate geo sorted set keys per city, zone, or geohash prefix; queries are routed to the correct shard based on the query location, avoiding cross-shard overhead.
- **Redis Cluster GEO** -- uses Redis Cluster's hash slot distribution; the application must ensure that related geo keys (same city) land on the same shard using hash tags.
- **Tiered architecture** -- Redis GEO on the hot path for real-time queries, backed by a persistent spatial database (PostGIS, Elasticsearch) for historical data, analytics, and cold queries.
- **Pub/Sub + GEO** -- combine Redis GEO for spatial queries with Redis Pub/Sub or Streams for pushing real-time location updates to subscribers (e.g., a rider watching their driver approach).

## Key Concepts

- **GEOADD** -- inserts a member with its longitude and latitude into a sorted set; the coordinates are encoded as a 52-bit geohash stored as the score. Calling GEOADD for an existing member updates its location in place, making it ideal for tracking moving entities with frequent position updates.
- **GEOSEARCH / GEORADIUS** -- returns members within a given radius (or bounding box) of a point, optionally sorted by distance; internally performs a range scan on geohash scores. GEOSEARCH (introduced in Redis 6.2) is the modern replacement for the older GEORADIUS and GEORADIUSBYMEMBER commands, offering a cleaner API with support for both circular and rectangular search areas.
- **Sorted-set foundation** -- because geo data lives in a standard sorted set, all ZSET commands (ZREM, ZCARD, ZSCORE) work on geo keys, simplifying expiration and membership management. This design avoids the need for a separate data structure and means that all Redis tooling, monitoring, and replication work seamlessly with geo data.
- **Frequent location updates** -- for moving entities (drivers, couriers), call GEOADD on every location heartbeat (e.g., every 5 seconds); Redis handles millions of updates per second on a single instance. The in-memory nature of Redis means these writes are essentially just updating a score in a skip list, which is an O(log N) operation.
- **Cluster sharding** -- for very large datasets, shard the geo sorted set by region or city so that queries are local to a single shard. Use Redis hash tags (e.g., `geo:{nyc}:drivers`) to ensure all members of a city's geo set land on the same cluster node.
- **TTL and eviction** -- Redis does not support per-member TTL in a sorted set; stale members must be removed by an application-side cleanup job or by using a secondary expiry key. A common pattern is to maintain a separate hash or set with member timestamps and periodically sweep for entries older than a threshold (e.g., 60 seconds since last heartbeat).
- **Pipeline and batch operations** -- when processing thousands of location updates per second, use Redis pipelining to batch GEOADD commands and reduce round-trip overhead. This can improve throughput by 5-10x compared to individual commands.

## Diagram

Drivers stream location heartbeats into a Redis geo sorted set, and the dispatcher answers rider requests with a radius search on the same key.

```mermaid
sequenceDiagram
    participant D as Driver app
    participant API as Location service
    participant R as Redis (geo ZSET)
    participant M as Dispatcher
    participant C as Cleanup job
    D->>API: heartbeat (lat, lon) every 5s
    API->>R: GEOADD geo:{nyc}:drivers + ZADD last_seen
    M->>R: GEOSEARCH FROMLONLAT BYRADIUS 2 km ASC COUNT 5
    R-->>M: nearest driver IDs with distances
    M->>M: rank, filter busy drivers, assign
    C->>R: ZRANGE last_seen BYSCORE older than 30s
    C->>R: ZREM stale drivers from both keys
```

## Sample Code

redis-cli commands for the full lifecycle: update, radius search, and stale-member cleanup (Redis has no per-member TTL).

```redis
# The {nyc} hash tag keeps both keys on the same cluster slot
# GEOADD takes longitude BEFORE latitude. Re-adding a member updates it in place.
GEOADD geo:{nyc}:drivers -73.9857 40.7484 driver:42 -73.9772 40.7527 driver:77

# Heartbeat timestamp in a companion sorted set (score = unix seconds)
ZADD geo:{nyc}:last_seen 1767225600 driver:42 1767225590 driver:77

# Nearest 5 drivers within 2 km of the rider, closest first, with distances
GEOSEARCH geo:{nyc}:drivers FROMLONLAT -73.9851 40.7580 BYRADIUS 2 km ASC COUNT 5 WITHDIST

# Same, but a 3 km x 3 km box (GEOSEARCH, Redis 6.2+)
GEOSEARCH geo:{nyc}:drivers FROMLONLAT -73.9851 40.7580 BYBOX 3 3 km ASC

# Distance between two drivers
GEODIST geo:{nyc}:drivers driver:42 driver:77 m

# Cleanup: find drivers not seen in the last 30 seconds (now = 1767225630)
ZRANGE geo:{nyc}:last_seen -inf 1767225600 BYSCORE
# ...then evict them from both sets (a geo key is just a ZSET, so ZREM works)
ZREM geo:{nyc}:drivers driver:77
ZREM geo:{nyc}:last_seen driver:77
```

## Reject stale locations before dispatch

A distance index can still contain drivers who stopped sending updates. Track a separate freshness timestamp and filter before choosing the nearest candidate. Use a common time reference for this example.

```python
now = 120
hits = [(40, "a", 70), (90, "b", 115), (110, "c", 116)]
fresh = [(m, name) for m, name, t in hits if 0 <= now - t <= 15]
print(min(fresh))
```

```text
(90, 'b')
```

## Common Interview Questions

- How would you use Redis GEO to match riders with nearby drivers in a ride-sharing system? Walk through the data flow.
- Redis GEO does not support per-member TTL. How would you handle stale driver locations in your matching system?
- How would you shard Redis GEO data across multiple instances for a global ride-sharing platform operating in hundreds of cities?
- What happens if a Redis GEO instance goes down? How do you ensure availability for the matching hot path?
- Compare using Redis GEO vs. PostGIS for a real-time food delivery matching system -- when would you use each?

## Real-World Examples

- **Uber** -- uses Redis-based geospatial indexing on the hot path of its dispatch system, enabling real-time matching of riders to the nearest available drivers across hundreds of cities with sub-millisecond query latency.
- **Lyft** -- employs Redis GEO as part of its real-time supply positioning system, tracking driver locations and serving proximity queries for ride matching, with PostGIS used as a backing store for analytics and historical queries.
- **DoorDash** -- uses Redis GEO to track active Dasher (courier) locations in real time, enabling rapid assignment of new delivery orders to the nearest available courier while maintaining a persistent store in PostgreSQL for order history and analytics.

## Review questions

**1. Why fetch more than one neighbor?**

The closest member may be stale, unavailable or outside another eligibility rule.

**2. What can change between selection and assignment?**

Another request may claim the same driver. Recheck availability in a conditional reservation.

## Useful Links

- [Redis GEO Commands Documentation](https://redis.io/commands/?group=geo)
- [Redis -- Geospatial Data with Redis](https://redis.io/docs/data-types/geospatial/)
- [Uber Engineering -- Real-Time Matching with Redis](https://www.uber.com/blog/engineering/)
- [Lyft Engineering -- Geospatial Indexing](https://eng.lyft.com/)
