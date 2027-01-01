# Social Graph: Follows and FlockDB

> **TLDR:** The social graph (who follows whom) is the backbone of timelines, recommendations, and privacy controls, and at massive scale it requires purpose-built graph storage like Twitter's FlockDB or Meta's TAO to handle billions of edges with fast adjacency queries and large fan-out operations.

## Description

- The social graph represents the relationships between users -- who follows, friends, or blocks whom -- and is the foundation for timelines, recommendations, privacy controls, and notification routing.
- At the scale of Twitter, Instagram, or Facebook, this graph contains billions of nodes and hundreds of billions of edges.
- The dominant operations are single-hop adjacency queries: "does A follow B?" (point lookup), "who does A follow?" (forward adjacency list), and "who follows A?" (backward adjacency list).
- These queries must be extremely fast because they sit in the critical path of nearly every user-facing request, from timeline fetches to privacy checks on API calls.
- Twitter built FlockDB as a distributed adjacency-list store optimized for single-hop queries and set operations on large lists, rather than using a general-purpose graph database for multi-hop traversals.
- FlockDB sharded data across MySQL instances by source node, making forward adjacency queries a single-shard read while backward queries required scatter-gather across shards.
- Set operations on adjacency lists are key for social features: "mutual followers" is an intersection, "followers you know" is an intersection with your follow list, and "suggested follows" might use union or difference operations.
- FlockDB performed these operations server-side, which was critical at Twitter's scale where popular accounts had tens of millions of followers.
- Meta took a different approach with TAO, a graph-aware caching layer over MySQL that supports both objects and associations with a write-through cache achieving extremely high cache hit rates.
- Both FlockDB and TAO share the fundamental design principle of optimizing the storage layer for the specific access patterns of a social graph rather than using a general-purpose database.

## Types / Categories

- **Adjacency-list stores (FlockDB, custom MySQL)** -- Store edges as (source, destination, state) tuples in sharded relational tables. Optimized for single-hop queries and large fan-out reads. Simple and horizontally scalable but limited to one- or two-hop traversals.
- **Graph-aware caching layers (TAO)** -- Add a purpose-built caching and query layer on top of a traditional datastore. Provide graph-specific APIs while leveraging battle-tested storage engines underneath.
- **Native graph databases (Neo4j, Neptune)** -- Store graphs using index-free adjacency, enabling efficient multi-hop traversals. Best for recommendation engines and complex graph algorithms, but harder to shard and less proven at social-network-scale write throughput.
- **In-memory graph engines (custom, Dgraph)** -- Keep the entire graph or hot subgraph in memory for microsecond-level query latency. Used for real-time recommendation serving and features like "People You May Know."
- **Event-sourced graph stores** -- Store graph mutations as an event log (Kafka) and materialize current state into read-optimized views. Enable temporal queries ("who was A following last Tuesday?") and audit trails.

## Key Concepts

- **Adjacency list storage** -- Store each follow as a (source, destination, state, timestamp) tuple. Index both directions: a forward index keyed by (source, destination) supports "who does A follow?" and "does A follow B?", while a backward index keyed by (destination, source) supports "who follows A?". Maintaining both directions doubles write cost but is essential because both query directions are equally common in production. The timestamp enables chronological ordering of followers, which is useful for displaying "recent followers."

- **FlockDB** -- Twitter's open-source distributed graph store, built as a thin layer over MySQL shards with a Gizzard-based sharding framework. FlockDB was purpose-built for the social graph's dominant access pattern: single-hop adjacency queries with occasional set operations. It explicitly did not support multi-hop traversals like shortest-path or graph-wide analytics, instead focusing on doing the common operations extremely fast and reliably. FlockDB handled billions of edges and tens of thousands of queries per second across its MySQL shard fleet.

- **Edge states** -- Edges in a social graph are not simply present or absent; they have states such as active, archived, removed, and pending. State transitions support features like soft-delete (unfollow without losing the relationship history), muting (the edge exists but content is filtered), blocking (the edge is negated for privacy enforcement), and follow requests (pending state for private accounts). Storing state on edges rather than deleting and reinserting them preserves audit trails and enables undo operations.

- **Intersection queries** -- "Mutual followers," "followers you know," and "friends in common" all require intersecting two adjacency lists. At small scale this can be done client-side, but when lists contain millions of entries, server-side intersection is necessary. FlockDB performed intersection operations on sorted adjacency lists using a merge-join algorithm. For extremely large lists, approximate set operations (using techniques like Bloom filters or MinHash) can provide "followers you may know" results without exact computation.

- **Sharding by source node** -- Partitioning edges by the source user ID ensures that all outgoing edges for a user reside on a single shard, making "who does A follow?" a local query. The trade-off is that "who follows A?" (the reverse query) requires a scatter-gather across all shards, or a separate reverse index that is also sharded by the destination ID. Popular accounts (celebrities, brands) create hot shards in the reverse index, which must be handled with replication or caching. Twitter addressed this with a combination of caching and fan-out optimizations for high-follower accounts.

- **Consistency vs. availability** -- Follow and unfollow operations must be durable (a user who unfollows someone should not continue seeing that person's content), so writes need strong consistency. However, derived data like follower counts, "followers you know" intersections, and recommendation signals can tolerate eventual consistency. This split allows the system to use synchronous writes to the primary graph store while asynchronously propagating changes to caches, counters, and downstream consumers via event streams.

- **Graph compaction and garbage collection** -- Soft-deleted and archived edges accumulate over time, bloating storage and slowing adjacency list scans. Periodic compaction processes remove tombstoned edges and rebuild adjacency lists for cleaner sequential reads. This is analogous to LSM-tree compaction and is essential for maintaining query performance as the graph ages.

## Diagram

Edges are stored twice, sharded by source for forward queries and by destination for backward queries, so each direction is a single-shard read.

```mermaid
flowchart TB
    API["Graph API"] --> R{"Router (hash of node id)"}
    R -->|"forward: who does A follow?"| F1[("Forward shard 1: edges by source")]
    R -->|"forward: who does A follow?"| F2[("Forward shard 2: edges by source")]
    R -->|"backward: who follows B?"| B1[("Backward shard 1: edges by destination")]
    R -->|"backward: who follows B?"| B2[("Backward shard 2: edges by destination")]
    F1 --> SET["Server-side set ops: intersect, union, diff"]
    F2 --> SET
    SET --> OUT["Mutual followers result"]
    STATE["Edge states: active, archived, removed"] -.-> F1
    STATE -.-> B1
```

## Sample Code

A small in-memory sketch of a FlockDB-style adjacency store that keeps forward and backward indexes, uses edge states for soft deletes, and answers mutual-follow queries by set intersection.

```python
from collections import defaultdict
from enum import Enum

class State(Enum):
    ACTIVE = 1
    ARCHIVED = 2   # soft-deleted: keeps history, hidden from queries

class GraphStore:
    def __init__(self):
        # (src -> {dst: state}) and (dst -> {src: state}); in FlockDB these are separate shards
        self.forward = defaultdict(dict)
        self.backward = defaultdict(dict)

    def follow(self, src: int, dst: int):
        self.forward[src][dst] = State.ACTIVE
        self.backward[dst][src] = State.ACTIVE

    def unfollow(self, src: int, dst: int):
        # Archive rather than delete so history and idempotent replays survive
        if dst in self.forward[src]:
            self.forward[src][dst] = State.ARCHIVED
            self.backward[dst][src] = State.ARCHIVED

    def _active(self, index, node) -> set[int]:
        return {n for n, s in index[node].items() if s is State.ACTIVE}

    def following(self, a: int) -> set[int]:
        return self._active(self.forward, a)      # single-shard read

    def followers(self, b: int) -> set[int]:
        return self._active(self.backward, b)     # scatter-gather if sharded by source

    def follows(self, a: int, b: int) -> bool:
        return self.forward[a].get(b) is State.ACTIVE

    def mutual_followers(self, a: int, b: int) -> set[int]:
        return self.followers(a) & self.followers(b)   # intersection pushed to storage layer

g = GraphStore()
for u in (1, 2, 3):
    g.follow(u, 10)
    g.follow(u, 11)
g.unfollow(3, 11)
print(g.mutual_followers(10, 11))  # {1, 2}
```

## Reconcile both directions of a follow

A write updates the outgoing list before the incoming projection catches up. Transpose both into follower and followee pairs to find missing derived edges. Preserve direction throughout.

```python
outgoing = {"A": ["B", "C"], "B": ["C"]}
incoming = {"B": ["A"], "C": ["B"]}
edges = {(u, v) for u, vs in outgoing.items() for v in vs}
reverse = {(u, v) for v, us in incoming.items() for u in us}
print(sorted(edges - reverse))
```

```text
[('A', 'C')]
```

## Common Interview Questions

- How would you design a data store to handle the social graph for a platform with 500 million users, where some accounts have 50 million followers?
- What are the trade-offs between using a general-purpose graph database (Neo4j) versus a purpose-built adjacency-list store (FlockDB) for a social graph?
- How would you implement "mutual followers" or "friends in common" efficiently at scale?
- How does sharding by source node affect forward vs. reverse adjacency queries, and how would you handle the reverse case?
- How would you handle the "celebrity problem" -- an account with tens of millions of followers -- in terms of storage, fan-out, and query performance?

## Real-World Examples

- **Twitter (FlockDB)** -- Built FlockDB to manage its follow graph, which at peak contained over 100 billion edges. FlockDB's design reflected Twitter's specific access pattern: extremely high volumes of "does A follow B?" checks (for timeline assembly and privacy enforcement) and periodic large fan-outs (delivering a tweet to all followers). After Twitter's acquisition by X, FlockDB was deprecated in favor of newer internal systems, but its design principles remain influential.
- **Meta (TAO)** -- Meta's TAO system manages the Facebook social graph (friends, likes, group memberships, page follows) as a unified graph-aware storage layer. TAO serves over a billion reads per second with a 99%+ cache hit rate by using a write-through caching layer. Unlike FlockDB, TAO supports richer association queries including range scans and count queries, reflecting Facebook's more diverse relationship types.
- **LinkedIn** -- Uses a custom graph infrastructure to power its professional network features. "People You May Know" (PYMK) relies on second-degree graph traversals (friends-of-friends) computed offline and served from an in-memory graph index, demonstrating the distinction between online adjacency queries and offline graph analytics.

## Review questions

**1. Why avoid treating this as an unfollow?**

The incoming projection may simply lag. Compare its checkpoint with the authority before repair.

**2. How should repair handle a concurrent unfollow?**

Check the edge revision and propagate the newest state, including deletion.

## Useful Links

- [Twitter Engineering — Introducing FlockDB](https://blog.twitter.com/engineering/en_us/a/2010/introducing-flockdb)
- [GitHub — twitter-archive/flockdb](https://github.com/twitter-archive/flockdb)
- [Meta Engineering — TAO: Facebook's Distributed Data Store for the Social Graph](https://engineering.fb.com/2013/06/25/core-infra/tao-the-power-of-the-graph/)
- [Wikipedia — Social Graph](https://en.wikipedia.org/wiki/Social_graph)
- [High Scalability — Twitter Architecture](http://highscalability.com/blog/2013/7/8/the-architecture-twitter-uses-to-deal-with-150m-active-users.html)
