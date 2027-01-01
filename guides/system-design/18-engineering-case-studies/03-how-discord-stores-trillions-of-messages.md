# How Discord Stores Trillions of Messages (Cassandra)

> **TLDR:** Discord's message storage evolved from MongoDB to Cassandra to ScyllaDB, with a data model that partitions messages by channel and time buckets to handle write-heavy workloads at massive scale while maintaining efficient pagination.

## Description

- Discord's message storage journey is one of the most compelling case studies in database evolution at scale.
- Starting as a small gaming chat platform, Discord grew to store trillions of messages across millions of channels, serving both tiny private groups and massive public servers with hundreds of thousands of members.
- Discord's initial message storage was a single MongoDB instance, which worked fine for early growth. As the platform scaled, they migrated to Apache Cassandra, a distributed wide-column NoSQL database designed for high write throughput and linear horizontal scaling.
- The choice was driven by Discord's write-heavy access pattern: every message is a write, but most channels are read by a relatively small number of people at a time. Cassandra's LSM storage engine excels at high-volume writes.
- The data model is the heart of the design. Messages are partitioned by a composite key of channel_id and a time bucket (e.g., 10-day intervals), with messages sorted by Snowflake-style IDs within each partition.
- Time bucketing is critical -- without it, a long-lived channel would create an unbounded partition, degrading read performance.
- The hot partition problem emerged with Discord's largest servers. Channels with millions of members generate enormous read traffic on a small number of partitions, and Cassandra's performance degrades under heavy reads due to compaction and read amplification.
- Discord mitigated this with aggressive caching -- frequently accessed messages are cached in memory, reducing Cassandra reads for the most active channels.
- After years of operating Cassandra, Discord encountered persistent challenges with JVM garbage collection pauses, compaction tuning, and unpredictable p99 latency.
- They migrated to ScyllaDB -- a C++ rewrite of Cassandra that is API-compatible but avoids JVM overhead -- resulting in significant improvements in tail latency and operational predictability.

## When to Use / When to Avoid

- **Use Cassandra/ScyllaDB** for write-heavy workloads where write throughput and horizontal scalability are the primary requirements.
- **Use time-bucketed partitioning** when data is time-series in nature and access patterns are primarily recent-first.
- **Use this data model** when the natural access pattern is sequential reads within a partition (like paginating through chat history).
- **Avoid** when strong consistency is required for every read (Cassandra provides tunable consistency, but strong consistency reduces availability).
- **Avoid** for workloads requiring complex queries, joins, or ad-hoc analytics -- Cassandra's query model is limited to partition-key lookups and range scans.
- **Avoid** when the dataset is small enough for a single relational database to handle comfortably.

## Key Concepts

- **Cassandra data model for messages**: Messages are partitioned by channel ID and bucketed by time (e.g., 10-day buckets), so each partition contains a bounded, time-ordered set of messages that can be efficiently scanned for pagination. The partition key is `(channel_id, bucket)` and the clustering key is `message_id`. This means fetching the most recent messages in a channel requires querying only the most recent bucket, which is typically hot in cache.

- **Write-optimized architecture**: Cassandra's log-structured merge-tree (LSM) storage engine handles Discord's write-heavy workload (billions of messages per day) with consistent, low-latency writes. LSM trees buffer writes in memory (memtables), flush them to disk as sorted files (SSTables), and merge them in the background (compaction). This makes writes always sequential I/O, regardless of the data's key order.

- **Hot partition problem**: Popular channels (millions of members) generate large, frequently-read partitions; Discord mitigated this with time bucketing and read caching. Even with time bucketing, the most active channels generate significant read amplification as Cassandra must merge data from multiple SSTables during reads. An in-memory cache layer absorbs the majority of reads for these hot channels.

- **Compaction tuning**: Cassandra's compaction strategies (size-tiered, leveled) required careful tuning to balance read amplification, write amplification, and space amplification for Discord's access patterns. Size-tiered compaction is write-optimized but causes read amplification and space spikes. Leveled compaction provides consistent read performance but increases write amplification. Discord experimented extensively with both strategies and their parameters.

- **Migration to ScyllaDB**: Discord eventually moved from Cassandra to ScyllaDB (a C++ rewrite of Cassandra) for better p99 latency, lower garbage collection overhead, and more predictable performance. ScyllaDB uses a thread-per-core architecture (no shared state between CPU cores) instead of the JVM's garbage collector, eliminating the GC pause spikes that caused latency outliers in Cassandra. The migration was done online using dual-writes and shadow reads.

- **Consistent hashing and replication**: Cassandra distributes data across nodes using consistent hashing and replicates to multiple nodes for fault tolerance, with tunable consistency levels per query. Discord uses a replication factor of 3 (each partition is stored on three nodes) with quorum reads and writes (requiring two of three replicas to agree). This provides a good balance between consistency and availability for a messaging workload.

## Diagram

Reads and writes for a channel go through a cache and then to a partition keyed by channel and time bucket, replicated across three nodes.

```mermaid
flowchart TD
    A["Chat client"] --> API["Message API"]
    API -->|"read recent"| CACHE["In-memory cache for hot channels"]
    CACHE -->|"miss"| COORD["Coordinator node"]
    API -->|"write"| COORD
    COORD --> P["Partition key: (channel_id, bucket)"]
    P --> N1[("Replica node 1")]
    P --> N2[("Replica node 2")]
    P --> N3[("Replica node 3")]
    N1 --> LSM["Memtable, then SSTables, then compaction"]
    subgraph B["Buckets for channel 42"]
        B1["bucket 0: oldest 10 days"]
        B2["bucket 1"]
        B3["bucket 2: newest, hot"]
    end
    P -.-> B
```

## Sample Code

This CQL schema and a small Python helper show the time-bucketed partition design, where the bucket is derived from the Snowflake message ID.

```python
# CQL schema: partition key (channel_id, bucket), clustering key message_id DESC
SCHEMA = """
CREATE TABLE messages (
    channel_id BIGINT,
    bucket     INT,
    message_id BIGINT,
    author_id  BIGINT,
    content    TEXT,
    PRIMARY KEY ((channel_id, bucket), message_id)
) WITH CLUSTERING ORDER BY (message_id DESC);  -- newest first makes pagination cheap
"""

DISCORD_EPOCH_MS = 1_420_070_400_000
BUCKET_MS = 10 * 24 * 3600 * 1000  # 10-day buckets bound partition size

def bucket_for(message_id: int) -> int:
    ts_ms = (message_id >> 22) + DISCORD_EPOCH_MS  # Snowflake: timestamp in the high bits
    return (ts_ms - DISCORD_EPOCH_MS) // BUCKET_MS

def fetch_page(session, channel_id, before_id, limit=50):
    """Walk buckets from newest to oldest until the page is full."""
    rows, bucket = [], bucket_for(before_id)
    while len(rows) < limit and bucket >= 0:
        rows += session.execute(
            "SELECT message_id, content FROM messages "
            "WHERE channel_id=%s AND bucket=%s AND message_id < %s LIMIT %s",
            (channel_id, bucket, before_id, limit - len(rows)),
        )
        bucket -= 1  # empty or short bucket, so continue into the previous one
    return rows
```

## Coalesce a burst of channel reads

A burst of clients requests the latest page for the same channel. Count backend reads if overlapping requests share one in-flight fetch per exact key. This simplified exercise follows the coalescing idea in [Discord’s storage write-up](https://discord.com/blog/how-discord-stores-trillions-of-messages).

```python
requests = [("a", 50)] * 80 + [("a", 30)] * 10 + [("b", 50)] * 10
print(len(requests), len(set(requests)))
```

```text
100 3
```

## Common Interview Questions

- Why did Discord choose Cassandra over a relational database for message storage? What are the tradeoffs?
- Explain the time-bucketed partition key design. Why is bucketing necessary, and how do you choose the bucket size?
- How do you handle the hot partition problem for a channel with millions of active members?
- What drove Discord's migration from Cassandra to ScyllaDB? What improvements did they observe?
- Design a message storage system for a chat platform. Walk through the data model, partitioning strategy, and consistency choices.

## Real-World Examples

- **Discord**: The primary case study -- evolved from MongoDB to Cassandra to ScyllaDB, storing trillions of messages with a time-bucketed data model optimized for chat message access patterns.
- **Apple**: Uses Cassandra for iMessage storage, handling billions of messages with similar write-heavy access patterns and per-conversation partitioning.
- **Netflix**: Uses Cassandra for various high-throughput data storage needs, contributing significant operational expertise and tooling back to the Cassandra community.

## Review questions

**1. Why keep the page boundary in the key?**

A different cursor names a different set of messages, even for the same channel.

**2. What happens when a shared fetch fails?**

All its waiters see the failure. Bound retries and avoid synchronizing a second identical burst.

## Useful Links

- [Discord Engineering -- How Discord Stores Trillions of Messages](https://discord.com/blog/how-discord-stores-trillions-of-messages)
- [Discord Engineering -- How Discord Stores Billions of Messages (original post)](https://discord.com/blog/how-discord-stores-billions-of-messages)
- [Apache Cassandra Documentation](https://cassandra.apache.org/doc/latest/)
- [ScyllaDB Documentation](https://docs.scylladb.com/)
- [Wikipedia -- Apache Cassandra](https://en.wikipedia.org/wiki/Apache_Cassandra)
