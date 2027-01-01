# Distributed Cache Design (Redis)

> **TLDR:** A distributed cache like Redis Cluster partitions data across multiple nodes using hash slots, providing horizontal scalability, high availability through replication, and sub-millisecond access to shared state across application instances.

## Description

- A distributed cache spans multiple machines, presenting a unified and scalable key-value store to application clients, unlike an in-process cache confined to a single instance.
- It allows all instances of a service to share cached data, eliminates redundant copies, and supports datasets far larger than any single machine's memory.
- Redis has emerged as the dominant distributed caching solution due to its rich data structure support (strings, hashes, lists, sets, sorted sets, streams), sub-millisecond latency, built-in replication, and mature cluster mode.
- Redis Cluster partitions the key space into 16,384 hash slots distributed across master nodes, with each key mapped via `CRC16(key) mod 16384`, and client libraries maintain a slot-to-node mapping for direct routing.
- Unlike consistent hashing, Redis's hash slot approach provides fine-grained control, allowing operators to manually move individual slots between nodes to rebalance load.
- Each master can have one or more replicas that asynchronously receive the replication stream; if a master fails, the cluster promotes a replica via a consensus protocol within seconds.
- Data modeling for caching in Redis requires careful thought about key design, serialization format, and data structure selection -- using hashes to group related fields, sorted sets for leaderboards, and lists and streams for queue-like patterns.
- Memory management is a critical operational concern since Redis stores all data in memory, requiring capacity planning that accounts for dataset size, per-key overhead (approximately 50-70 bytes), and fragmentation ratio.
- Redis provides configurable eviction policies (e.g., `allkeys-lru`, `volatile-ttl`) and operators must monitor replication lag, network bandwidth, and the impact of "bigkeys" that can cause latency spikes.
- Client-side caching, introduced in Redis 6 with the "tracking" feature, allows the server to notify connected clients when cached keys are invalidated, enabling fast in-process caches with server-driven consistency.
- Combined with connection pooling, pipelining, and Lua scripting for atomic multi-step operations, Redis provides a comprehensive toolkit for building a high-performance distributed caching layer.

## Types / Categories

- **Partitioned (Sharded) Cache:** The dataset is split across multiple nodes based on a partitioning scheme such as hash slots or consistent hashing. Each node holds a subset of the key space. This approach scales horizontally but requires clients to route requests to the correct shard.

- **Replicated Cache:** Every node holds a full copy of the entire dataset. Reads can be served from any node, providing high read throughput, but writes must be propagated to all nodes, limiting write scalability. Suitable for small, read-heavy datasets.

- **Near Cache (Client-Side Cache with Server Tracking):** A hybrid approach where clients maintain a local in-process cache backed by a distributed cache. The server sends invalidation messages when data changes, combining the latency benefits of local caching with the consistency of a shared cache.

- **Embedded vs. Standalone Cluster:** An embedded cache (e.g., Hazelcast embedded mode) runs within the application process and forms a cluster with other instances. A standalone cluster (e.g., Redis Cluster, Memcached fleet) runs as a dedicated service. Standalone clusters are easier to operate, scale, and monitor independently of the application lifecycle.

## Key Concepts

- **Redis Cluster architecture:** Redis Cluster divides the key space into 16,384 hash slots distributed across master nodes, with each master optionally backed by one or more replicas. Clients use a slot-to-node mapping (obtained via the `CLUSTER SLOTS` or `CLUSTER SHARDS` command) to route requests directly, avoiding a central proxy. When a master fails, replicas participate in an election to promote a new master, and the cluster continues serving requests for the affected slots after a brief failover period.

- **Replication for availability:** Each Redis master asynchronously replicates its data to one or more replica nodes, which can serve read traffic and take over if the master fails. Because replication is asynchronous, a small window of data loss is possible during failover (writes acknowledged by the master but not yet replicated). Redis provides the `WAIT` command to synchronously wait for a specified number of replicas to acknowledge a write, trading latency for durability when needed.

- **Consistent hashing vs hash slots:** Consistent hashing maps keys and nodes to positions on a virtual ring, minimizing key movement when nodes are added or removed. Redis Cluster instead uses a fixed set of 16,384 hash slots that are explicitly assigned to nodes, giving operators fine-grained control over data placement and rebalancing. Hash slots make it straightforward to move specific ranges of data between nodes during scaling operations without rehashing the entire dataset.

- **Data modeling for caching:** Effective caching in Redis requires designing keys and data structures that match access patterns. Using Redis hashes to group related fields (e.g., all attributes of a user profile) reduces the number of keys and enables partial reads and updates. Key naming conventions with colons as separators (e.g., `tenant:123:config`) provide a logical namespace hierarchy that simplifies debugging and selective invalidation.

- **Memory management:** Redis stores all data in RAM, making memory the primary constraint on cache capacity. The `maxmemory` configuration sets the ceiling, and the chosen eviction policy determines what happens when that limit is reached. Monitoring tools like `INFO memory`, `MEMORY USAGE <key>`, and the `redis-cli --bigkeys` scan help operators identify memory-inefficient patterns, fragmentation issues, and unexpectedly large keys that degrade performance.

- **Client-side caching:** Redis 6's client tracking feature allows the server to send invalidation messages to clients when keys they have cached locally are modified. This enables applications to maintain a fast in-process cache of hot keys without risking staleness. Two modes are available: default mode (server tracks which keys each client has accessed) and broadcasting mode (server broadcasts invalidations for key prefixes to all subscribed clients), offering a trade-off between server memory usage and invalidation granularity.

- **Pipelining and Lua scripting:** Pipelining batches multiple Redis commands into a single network round trip, dramatically reducing latency for bulk operations. Lua scripts execute atomically on the server side, enabling complex read-modify-write sequences without race conditions. Together, these features allow sophisticated caching logic (e.g., conditional updates, multi-key transactions) to be performed efficiently within Redis.

## Diagram

A cluster-aware client hashes each key to one of 16,384 slots, routes it to the owning master, and replicas take over a slot range if its master fails.

```mermaid
flowchart LR
    Client["Client with slot map"] -->|"CRC16(key) mod 16384"| Slot{"Slot lookup"}
    Slot -->|"slots 0-5460"| M1["Master A"]
    Slot -->|"slots 5461-10922"| M2["Master B"]
    Slot -->|"slots 10923-16383"| M3["Master C"]
    M1 -.->|async replication| R1["Replica A1"]
    M2 -.->|async replication| R2["Replica B1"]
    M3 -.->|async replication| R3["Replica C1"]
    M2 -. "MOVED / ASK during resharding" .-> Client
    R2 -. "promoted if Master B fails" .-> M2
```

## Sample Code

This Python sketch reproduces Redis Cluster key routing, including hash tags, so you can see why `{product:456}` keys co-locate on one shard.

```python
# Redis Cluster key routing: slot = CRC16(key) mod 16384, honoring {hash tags}.
def crc16(data: bytes) -> int:
    crc = 0
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021) if crc & 0x8000 else (crc << 1)
            crc &= 0xFFFF
    return crc

def key_slot(key: str) -> int:
    start = key.find("{")
    if start != -1:
        end = key.find("}", start + 1)
        if end > start + 1:             # non-empty tag: hash only the tag
            key = key[start + 1:end]
    return crc16(key.encode()) % 16384

# Example slot ranges for three masters (as assigned by CLUSTER ADDSLOTS).
RANGES = [(0, 5460, "node-a:6379"), (5461, 10922, "node-b:6379"),
          (10923, 16383, "node-c:6379")]

def node_for(key: str) -> str:
    slot = key_slot(key)
    return next(addr for lo, hi, addr in RANGES if lo <= slot <= hi)

for k in ["user:42", "{product:456}:details", "{product:456}:reviews"]:
    print(f"{k:28} slot={key_slot(k):5} -> {node_for(k)}")

# The two {product:456} keys share a slot, so a Lua script or MULTI can touch both.
assert key_slot("{product:456}:details") == key_slot("{product:456}:reviews")
```

## Plan for a missing cache shard

Suppose one of four equally busy shards disappears. Its requests fall through to storage while the others still hit 96% of the time. Compare the miss load with normal operation.

```python
per_shard = 2500
misses = per_shard * 4 // 100
print(4 * misses, per_shard + 3 * misses)
```

```text
400 2800
```

## Common Interview Questions

1. **How does Redis Cluster handle partitioning and failover?** Explain the 16,384 hash slot scheme, how clients discover the slot-to-node mapping, the role of replicas, and the automated failover election process. Discuss the `MOVED` and `ASK` redirections that clients handle during resharding.

2. **What are the trade-offs between Redis and Memcached as a distributed cache?** Compare data structure support (Redis is richer), threading model (Memcached is multi-threaded, Redis is single-threaded per shard with io-threads), persistence options, cluster mode, and memory efficiency. Discuss when Memcached's simplicity is an advantage.

3. **How would you handle a hot key in Redis Cluster?** Discuss read replicas, client-side caching, key splitting (sharding a single key across multiple keys with a suffix), and application-level randomization to spread load across slots.

4. **Explain Redis pipelining and when you would use Lua scripts instead.** Pipelining reduces round trips but does not guarantee atomicity between commands. Lua scripts run atomically on a single shard, making them suitable for conditional logic and multi-step operations. Discuss the limitation that Lua scripts in a cluster must operate on keys within the same hash slot.

5. **How do you plan capacity for a Redis Cluster?** Cover estimating per-key memory overhead, using `MEMORY USAGE` to profile real keys, accounting for replication memory, setting appropriate `maxmemory` with headroom, and choosing an eviction policy that aligns with the workload.

## Real-World Examples

- **Twitter's Redis deployment for timeline caching:** Twitter caches user timelines in Redis, storing the list of tweet IDs for each user's home timeline in a Redis list. When a user opens their feed, the application fetches the cached timeline in a single `LRANGE` call, avoiding expensive fan-out queries to the tweet store. Redis's sorted set type is used for trending topics, where scores represent engagement counts and the set is trimmed to the top N entries.

- **Slack's use of Redis for presence and session state:** Slack uses Redis to track user presence (online, away, DND) and maintain WebSocket session metadata. The sub-millisecond latency of Redis ensures that presence updates propagate quickly across channels, and the hash data structure groups all session attributes for a user under a single key, enabling atomic reads and updates.

- **E-commerce product catalog cache with Redis Cluster:** An online marketplace caches product details, pricing, and availability in a Redis Cluster with 30 shards and 2 replicas per shard. Hash slot tagging ensures that all data for a given product (e.g., `{product:456}:details`, `{product:456}:reviews`) lands on the same shard, enabling multi-key operations within a Lua script. The cluster handles 2 million requests per second at P99 latency under 1 millisecond.

## Review questions

**1. Why does losing 25% of capacity cause a sevenfold increase?**

An affected shard now forwards all 2,500 requests instead of 100 misses.

**2. What if keys are immediately redistributed?**

The new owners start cold. Limit refill concurrency and watch origin saturation.

## Useful Links

- [Redis Cluster Specification](https://redis.io/docs/reference/cluster-spec/)
- [Redis Documentation](https://redis.io/docs/)
- [Facebook: Scaling Memcache at Facebook](https://research.facebook.com/publications/scaling-memcache-at-facebook/)
- [AWS ElastiCache for Redis](https://aws.amazon.com/elasticache/redis/)
- [Wikipedia: Distributed cache](https://en.wikipedia.org/wiki/Distributed_cache)
