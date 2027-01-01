# Caching Layers (MySQL)

> **TLDR:** A multi-layer caching stack reduces database load by serving frequently accessed data from progressively faster storage tiers, from the MySQL InnoDB buffer pool up through application-level and CDN caches.

## Description

- Caching layers form the backbone of any high-performance data-serving architecture, placing copies of frequently accessed data in storage media that offer lower latency and higher throughput than the primary data store.
- In a MySQL-backed system, data travels through several layers before reaching the client: the on-disk InnoDB tablespace, the InnoDB buffer pool in memory, an optional external distributed cache (Memcached or Redis), the application-level in-process cache, and potentially a CDN or edge cache.
- Each layer trades capacity for speed, and the architecture's effectiveness depends on how well each layer's hit ratio offsets the cost of the misses that fall through to the next tier.
- The InnoDB buffer pool is the first and most critical caching layer within MySQL itself, caching table data pages and index pages in main memory to avoid disk I/O for frequently accessed rows.
- The buffer pool uses a modified LRU algorithm that divides the list into "young" and "old" sublists, preventing full table scans from flushing hot pages, and should typically be sized at 70-80% of available server memory on a dedicated database host.
- Above the database sits the external distributed cache layer (Redis or Memcached), storing serialized query results, computed aggregates, or denormalized objects that would otherwise require expensive joins or multiple round trips to the database.
- The application checks this cache before issuing a query using a cache-aside (lazy loading) pattern, or alternatively a write-through strategy that updates the cache synchronously with every database write, or a write-behind strategy that buffers writes asynchronously.
- Application-level caches (Guava Cache, Caffeine, or simple hash maps) provide the lowest possible latency with no network hop, ideal for configuration data and feature flags, but introduce consistency challenges in multi-instance deployments.
- At the outermost layer, CDN and edge caches like CloudFront or Varnish serve cached HTTP responses from geographically close points of presence, offloading both application servers and the database.
- Cache invalidation -- deciding when cached data is stale -- is widely considered one of the hardest problems in computer science, with strategies ranging from time-based expiration (TTL) to event-driven invalidation triggered by database changes.
- Most production systems use a hybrid approach: TTLs provide a safety net guaranteeing eventual freshness, while explicit invalidation on writes delivers near-real-time consistency for critical data paths.

## Types / Categories

- **L1 -- In-Process Cache:** A cache embedded within the application runtime (e.g., Caffeine, Guava, or a ConcurrentHashMap). Offers sub-microsecond access latency with zero network overhead, but is limited by the heap size of the process and does not share state across application instances.

- **L2 -- Distributed Remote Cache:** A dedicated caching service such as Redis or Memcached accessed over the network. Provides a shared cache visible to all application instances with millisecond-level latency, supports much larger datasets than in-process caches, and can be scaled horizontally.

- **L3 -- Database Buffer Pool:** The internal memory cache maintained by the database engine (e.g., InnoDB buffer pool). Transparently accelerates read queries by keeping hot data pages and indexes in memory, avoiding disk I/O for frequently accessed rows.

- **L4 -- OS Page Cache / Filesystem Cache:** The operating system kernel caches recently read disk blocks in free memory. This layer is transparent to both the application and the database, providing a last line of defense before physical disk reads occur.

- **L5 -- CDN / Edge Cache:** Content delivery networks cache HTTP responses at geographically distributed edge nodes. Best suited for static assets, API responses with stable output, or HTML fragments, reducing round-trip latency for global users.

- **L6 -- Client-Side Cache:** Browser caches, mobile app caches, or local storage that keep responses on the end-user device. Eliminates network round trips entirely for repeat requests and is governed by HTTP cache-control headers.

## Key Concepts

- **Multi-layer caching stack:** Systems typically combine multiple caching tiers -- in-process, distributed, database, and edge -- each with distinct latency, capacity, and consistency characteristics. The goal is to serve the vast majority of requests from the fastest layers, allowing only cache misses to cascade to slower tiers. Designing the right number of layers involves balancing complexity against the performance gains at each tier.

- **Cache-aside (lazy loading):** The application checks the cache before querying the database; on a miss, it fetches from the database, populates the cache, and returns the result. This pattern is simple to implement and ensures only actually-requested data occupies cache space. However, it can lead to cache stampedes when many concurrent requests miss on the same key simultaneously.

- **Write-through and write-behind:** Write-through updates the cache synchronously with every database write, guaranteeing that the cache always reflects the latest state at the cost of added write latency. Write-behind (write-back) buffers cache updates and flushes them to the database asynchronously, improving write throughput but risking data loss if the cache node fails before the flush completes. The choice between them depends on the application's tolerance for write latency versus data durability requirements.

- **MySQL InnoDB buffer pool:** The InnoDB buffer pool is the primary mechanism by which MySQL avoids disk I/O for read queries. It caches both data pages and index pages, using a segmented LRU list that prevents sequential scans from evicting frequently accessed hot data. Monitoring the buffer pool hit ratio (ideally above 99%) and sizing it appropriately are among the most important MySQL performance tuning tasks.

- **Cache invalidation strategies:** Invalidation can be time-based (TTL expiration), event-driven (explicitly deleting or updating cache entries on data mutations), or version-based (tagging cached entries with a version number and checking it on read). Most production systems use a combination: TTLs as a safety net to bound staleness, with explicit invalidation on writes for latency-sensitive data. Getting invalidation wrong leads to either serving stale data or defeating the purpose of caching with excessive evictions.

- **Cache warming:** Pre-loading the cache with expected hot data before traffic arrives (e.g., after a deployment or cache node restart) prevents a burst of cache misses from overwhelming the database. Warming can be done by replaying recent access logs, scanning a hot-key list, or running a background process that pre-fetches popular queries.

## Diagram

A read request cascades through progressively slower cache layers and only reaches the InnoDB tablespace on disk when every faster tier misses.

```mermaid
flowchart TD
    Client["Client (browser cache)"] --> CDN["CDN / edge cache"]
    CDN -->|miss| App["App server"]
    App --> L1["L1 in-process cache (Caffeine)"]
    L1 -->|miss| L2["L2 Redis / Memcached"]
    L2 -->|miss| MySQL["MySQL server"]
    MySQL --> BP["InnoDB buffer pool"]
    BP -->|miss| Disk[("InnoDB tablespace on disk")]
    Disk -.->|load page| BP
    BP -.->|row| MySQL
    MySQL -.->|populate cache-aside| L2
    L2 -.->|populate| L1
    L1 -.->|response| App
    App -.->|"Cache-Control headers"| CDN
```

## Sample Code

The queries below measure the InnoDB buffer pool hit ratio and report how large the pool is, the two numbers to check when tuning the lowest cache layer.

```sql
-- Buffer pool hit ratio: fraction of logical reads served from memory.
-- Innodb_buffer_pool_reads = reads that had to go to disk,
-- Innodb_buffer_pool_read_requests = all logical read requests.
SELECT
  r.VARIABLE_VALUE AS disk_reads,
  q.VARIABLE_VALUE AS read_requests,
  ROUND(100 * (1 - r.VARIABLE_VALUE / q.VARIABLE_VALUE), 4) AS hit_ratio_pct
FROM performance_schema.global_status r
JOIN performance_schema.global_status q
  ON r.VARIABLE_NAME = 'Innodb_buffer_pool_reads'
 AND q.VARIABLE_NAME = 'Innodb_buffer_pool_read_requests';

-- Current pool size in GiB (target 70-80% of RAM on a dedicated host).
SELECT @@innodb_buffer_pool_size / POW(1024, 3) AS pool_gib;

-- Resize online (MySQL 5.7+); rounded to a multiple of chunk size * instances.
SET GLOBAL innodb_buffer_pool_size = 200 * 1024 * 1024 * 1024;

-- Keep full table scans from flushing hot pages: pages enter the "old"
-- sublist and must be re-read after 1s before being promoted to "young".
SET GLOBAL innodb_old_blocks_pct  = 37;
SET GLOBAL innodb_old_blocks_time = 1000;  -- milliseconds

-- Which tables occupy the pool right now (can be slow on huge pools).
SELECT table_name, COUNT(*) AS pages
FROM information_schema.innodb_buffer_page
WHERE table_name IS NOT NULL
GROUP BY table_name
ORDER BY pages DESC
LIMIT 10;
```

## Combine hit rates across layers

The process cache handles 80% of requests. The shared cache handles 90% of what remains. Its denominator is smaller, so adding the percentages would double-count traffic.

```python
requests = 10000
local_hits = requests * 80 // 100
shared_hits = (requests - local_hits) * 90 // 100
print(local_hits, shared_hits, requests - local_hits - shared_hits)
```

```text
8000 1800 200
```

## Common Interview Questions

1. **Explain the cache-aside pattern and its failure modes.** Discuss how the application checks the cache first, loads from the database on a miss, and stores the result. Cover race conditions where a stale value might be written back after an invalidation, and how stampedes occur when many requests miss simultaneously.

2. **How would you size the InnoDB buffer pool, and what metrics would you monitor?** Explain allocating 70-80% of available memory on a dedicated host, monitoring the buffer pool hit ratio via `SHOW ENGINE INNODB STATUS`, tracking pages read vs. pages read from disk, and watching for signs of thrashing.

3. **Compare write-through and write-behind caching strategies.** Discuss the trade-offs between write latency, data durability, and cache consistency. Explain scenarios where each is appropriate: write-through for financial or transactional data, write-behind for high-throughput analytics or logging.

4. **How do you handle cache invalidation in a microservices architecture?** Cover event-driven invalidation via message queues or change data capture (CDC), TTL-based expiration as a fallback, and the challenges of coordinating invalidation across services that share cached data.

5. **What happens when your cache layer goes down? How do you prevent a database meltdown?** Discuss circuit breakers, rate limiting database queries, graceful degradation, stale data serving, and the importance of cache warming after recovery.

## Real-World Examples

- **Facebook's Memcache deployment:** Facebook operates one of the largest Memcached deployments in the world, using it as a demand-filled look-aside cache sitting between their web servers and MySQL. Their 2013 NSDI paper describes how they scaled to billions of requests per second across multiple data centers, using lease tokens to prevent stale sets and thundering herds, and regional replication to reduce cross-datacenter latency.

- **MySQL InnoDB buffer pool in e-commerce:** A large e-commerce platform serving product catalog queries provisions database servers with 256 GB of RAM and configures the buffer pool at 200 GB. The working set of active product pages, pricing data, and inventory status fits comfortably in the buffer pool, achieving a 99.97% hit ratio. During flash sales, the hot pages for promoted products are already cached, preventing disk I/O spikes.

- **Multi-layer caching at a SaaS platform:** A B2B SaaS application uses Caffeine as an L1 in-process cache (holding session data and feature flags), Redis as an L2 distributed cache (holding tenant configuration and query results), and CloudFront as an edge cache (serving API documentation and static assets). Each layer reduces the load on the tier below it, and the system gracefully degrades by extending TTLs if the Redis cluster becomes unavailable.

## Review questions

**1. How many origin reads follow a local cache restart?**

If the shared hit rate remains 90%, one thousand reads reach the origin.

**2. Why might it change?**

Cold local caches send different keys and more simultaneous requests to the shared tier.

## Useful Links

- [MySQL InnoDB Buffer Pool Documentation](https://dev.mysql.com/doc/refman/8.0/en/innodb-buffer-pool.html)
- [Facebook: Scaling Memcache at Facebook (NSDI 2013)](https://research.facebook.com/publications/scaling-memcache-at-facebook/)
- [AWS ElastiCache: Caching Strategies](https://docs.aws.amazon.com/AmazonElastiCache/latest/mem-ug/Strategies.html)
- [Wikipedia: Cache (computing)](https://en.wikipedia.org/wiki/Cache_(computing))
- [Martin Kleppmann — Designing Data-Intensive Applications](https://dataintensive.net/)
