# Social Network Database Modeling

> **TLDR:** Modeling a social network's data requires balancing relational integrity for user profiles and content with efficient graph traversal for relationships, typically leading to a hybrid architecture that uses different database technologies for different access patterns.

## Description

- Social network data modeling is one of the most nuanced database design challenges because social applications involve fundamentally different types of data with conflicting access patterns.
- User profiles and posts suit relational or document stores, while friendship and follow relationships form a graph demanding efficient traversal, and timelines require fast sequential reads from pre-computed lists.
- The core entities are users, posts, relationships (friendships, follows), interactions (likes, comments, shares), and groups -- each with different read/write ratios, consistency requirements, and query patterns.
- User profiles are read-heavy with infrequent writes; posts are write-heavy during creation but become read-heavy in feeds; relationships are relatively static but must support both adjacency and fan-out queries.
- At small scale, a single relational database (PostgreSQL, MySQL) can handle all entities using well-designed tables, indexes, and materialized views.
- As the system grows, different entities migrate to specialized stores: relationships to a graph database, feeds to Redis or Cassandra, content search to Elasticsearch, and media to object storage (S3).
- Denormalization is critical: pre-computing feeds (fan-out-on-write), caching user profile data alongside posts, and maintaining redundant counters trade write complexity and storage for read performance.
- A normalized schema minimizes data duplication but leads to expensive joins at read time, particularly for feed generation requiring joins across posts, users, likes, and comments.
- Primary key and partitioning strategy have outsized impact -- Instagram's custom ID scheme (timestamp, shard ID, sequence) enables both chronological ordering and even data distribution.
- Time-based partitioning of posts allows efficient range queries for timelines, while user-ID-based partitioning of relationships keeps a user's social graph on a single shard.

## Types / Categories

- **Relational (SQL) modeling** -- Uses normalized tables with foreign keys for users, posts, friendships, likes, and comments. Best for strong consistency, ACID transactions, and smaller-scale applications where join performance is acceptable.
- **Graph database modeling** -- Uses nodes and edges (Neo4j, Amazon Neptune) to represent users and relationships natively. Excels at multi-hop traversals like friend-of-friend, mutual connections, and recommendation queries.
- **Wide-column store modeling** -- Uses Cassandra or HBase with query-driven table design, where each table is optimized for a specific access pattern (e.g., user_timeline, user_followers). Scales horizontally for high-throughput reads and writes.
- **Document store modeling** -- Uses MongoDB or DynamoDB to store denormalized user profiles and posts as self-contained documents. Simplifies reads but complicates updates that span multiple documents.
- **Hybrid / polyglot persistence** -- Combines multiple database technologies: relational for user accounts, graph for relationships, wide-column for timelines, and search engines for content discovery. This is the approach used by most large-scale social networks.

## Key Concepts

- **User and profile tables** -- Store core identity data (user ID, name, email, avatar URL, bio) in a relational table with secondary indexes on username, email, and other lookup fields. Profile data is read-heavy and often cached aggressively. At scale, the user table is one of the most frequently accessed tables in the system, so read replicas and caching layers (Memcached, Redis) are essential. Consider separating authentication data (email, password hash) from profile data (name, bio, avatar) for security and performance reasons.

- **Friendship / follow edges** -- Model as an adjacency list table with columns (follower_id, followee_id, created_at, status). Create composite indexes on both (follower_id, followee_id) and (followee_id, follower_id) to efficiently support both "who does A follow?" and "who follows A?" queries. For bidirectional friendships (like Facebook), either store both directions explicitly or use a canonical ordering (smaller ID first) with a direction-agnostic query. The adjacency list table is often the largest table in a social network and is a prime candidate for sharding by user ID.

- **Posts and content** -- Each post has an author foreign key, a timestamp, content payload (text, media references), and metadata (visibility, location). Partition posts by user ID for efficient "all posts by user X" queries, or by time range for efficient timeline assembly. Media content (images, videos) should be stored in object storage (S3) with only references in the post table. Consider separating post metadata (for indexing and filtering) from post content (for rendering) to optimize different query paths.

- **Denormalization for feeds** -- Pre-compute and store a user's feed in a separate table or cache to avoid expensive join queries at read time. This is the fan-out-on-write approach where publishing a post triggers writes to every follower's feed inbox. The feed table is typically keyed by (user_id, timestamp) and contains post IDs (or full post data for maximum read performance). This trades write amplification and storage cost for sub-millisecond feed reads.

- **Graph databases** -- Neo4j, Amazon Neptune, and similar systems model social graphs natively using index-free adjacency, where each node directly references its neighbors without requiring index lookups. This makes multi-hop traversals (mutual friends, friend-of-friend recommendations, shortest path between users) orders of magnitude faster than SQL joins. However, graph databases are typically less mature for high-throughput writes and horizontal sharding compared to relational or wide-column stores.

- **Hybrid approach** -- Use a relational or wide-column store (Cassandra, DynamoDB) for content storage and timeline serving, a graph store or in-memory graph for relationship traversals and recommendations, a search engine (Elasticsearch) for content and user discovery, and a caching layer (Redis) for hot data like feeds, counters, and sessions. This polyglot persistence architecture is the norm at companies like Meta, Twitter, and LinkedIn, where each data access pattern is served by the most appropriate technology.

- **Counter denormalization** -- Maintain pre-computed counters (follower count, following count, like count, comment count) as denormalized fields on the relevant entity rather than computing them with COUNT queries. Update these counters asynchronously via queues to avoid write contention. Accept that counters may be slightly stale (eventual consistency) in exchange for eliminating expensive aggregation queries on every read.

## Diagram

The core social entities and their relationships, with the follow edge modeled as a self-referencing join table on users.

```mermaid
erDiagram
    USER ||--o{ POST : authors
    USER ||--o{ FOLLOW : "follows (follower_id)"
    USER ||--o{ FOLLOW : "followed by (followee_id)"
    USER ||--o{ COMMENT : writes
    USER ||--o{ REACTION : gives
    POST ||--o{ COMMENT : has
    POST ||--o{ REACTION : receives
    USER {
        bigint id PK
        string username
        int follower_count
    }
    POST {
        bigint id PK
        bigint author_id FK
        string body
        timestamp created_at
    }
    FOLLOW {
        bigint follower_id PK
        bigint followee_id PK
        string status
    }
```

## Sample Code

Relational schema for users, follow edges, and posts, with indexes for both directions of the graph and a denormalized counter maintained in the same transaction.

```sql
CREATE TABLE users (
    id             BIGINT PRIMARY KEY,
    username       VARCHAR(30) NOT NULL UNIQUE,
    follower_count INT NOT NULL DEFAULT 0,   -- denormalized, avoids COUNT(*) on read
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE follows (
    follower_id BIGINT NOT NULL REFERENCES users(id),
    followee_id BIGINT NOT NULL REFERENCES users(id),
    status      TEXT   NOT NULL DEFAULT 'active'
                CHECK (status IN ('active', 'pending', 'blocked')),
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (follower_id, followee_id)   -- serves "who does A follow?" and "does A follow B?"
);
-- Reverse direction: "who follows B?"
CREATE INDEX idx_follows_followee ON follows (followee_id, follower_id);

CREATE TABLE posts (
    id         BIGINT PRIMARY KEY,           -- time-ordered ID (Snowflake-style)
    author_id  BIGINT NOT NULL REFERENCES users(id),
    body       TEXT   NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
-- Profile page: latest posts by one author
CREATE INDEX idx_posts_author_time ON posts (author_id, id DESC);

-- Follow + counter update atomically
BEGIN;
INSERT INTO follows (follower_id, followee_id) VALUES (101, 202)
    ON CONFLICT DO NOTHING;
UPDATE users SET follower_count = follower_count + 1 WHERE id = 202;
COMMIT;
```

## Store one friendship without losing direction

An accepted friendship is symmetric. Sort the endpoint IDs for storage so simultaneous requests converge on the same pair. Keep the initiator elsewhere if the application needs request history.

```python
requests = [(7, 2), (2, 7), (4, 4)]
friendships = {tuple(sorted(pair)) for pair in requests if pair[0] != pair[1]}
print(sorted(friendships))
```

```text
[(2, 7)]
```

## Common Interview Questions

- How would you design the database schema for a social network like Instagram, supporting users, posts, follows, likes, and comments?
- What are the trade-offs between storing the social graph in a relational database versus a dedicated graph database?
- How would you handle sharding a social network database? What would you use as the partition key, and what queries would become cross-shard?
- How do you efficiently query "mutual friends" between two users at scale?
- When and why would you denormalize data in a social network, and how do you keep denormalized copies consistent?

## Real-World Examples

- **Meta (Facebook) TAO** -- Meta built TAO (The Associations and Objects store), a distributed graph-aware data store layered on top of MySQL. TAO stores objects (users, posts, comments) and associations (friendships, likes) with aggressive caching, serving billions of reads per second with a cache hit rate above 99%. It replaced direct MySQL access to provide a unified, graph-aware API optimized for the social network access pattern.
- **Instagram** -- Uses PostgreSQL with a custom sharding strategy based on their Snowflake-like ID scheme. Each post ID encodes the timestamp and shard ID, enabling both chronological ordering and deterministic shard routing. This approach supports billions of posts while keeping the system operationally simple compared to a polyglot architecture.
- **LinkedIn** -- Uses a combination of Espresso (a document store) for profile data, a custom graph database for the professional network graph, and Kafka for event-driven feed generation. Their "People You May Know" feature relies heavily on graph traversals across the second-degree network.

## Review questions

**1. Why exclude equal endpoints?**

The model forbids self-friendship. Enforce the same invariant at the storage boundary.

**2. Why can this representation slow neighbor reads?**

A user may occupy either column. Index each side or maintain derived adjacency lists.

## Useful Links

- [Meta Engineering — TAO: The Power of the Graph](https://engineering.fb.com/2013/06/25/core-infra/tao-the-power-of-the-graph/)
- [Neo4j — Social Network Use Case](https://neo4j.com/use-cases/social-network/)
- [Wikipedia — Social Graph](https://en.wikipedia.org/wiki/Social_graph)
- [Instagram Engineering — Sharding and IDs](https://instagram-engineering.com/sharding-ids-at-instagram-1cf5a71e5a5c)
- [Cassandra Data Modeling Best Practices](https://cassandra.apache.org/doc/latest/cassandra/data_modeling/index.html)
