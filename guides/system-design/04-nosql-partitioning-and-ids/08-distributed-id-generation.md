# Distributed ID Generation

> **TLDR:** Distributed ID generation produces globally unique identifiers across multiple nodes without requiring centralized coordination, balancing uniqueness guarantees, sortability, and throughput.

## Description

- In any distributed system that stores data across multiple servers, databases, or services, assigning unique identifiers to each record becomes surprisingly complex.
- A single-node database can rely on an auto-incrementing integer, but sharding, replication, or independent microservices require a strategy that guarantees global uniqueness without centralized coordination.
- Duplicate IDs in a distributed system can cause data corruption, lost writes, or subtle bugs that are extremely difficult to diagnose in production.
- The simplest approach is the UUID, which uses randomness and statistical improbability of collision to guarantee uniqueness with zero coordination, but UUIDs are 128 bits, not naturally sortable, and cause poor index locality in B-tree databases.
- Coordinated approaches like database sequences with pre-allocated ranges provide compact, sortable IDs but require a central allocator and introduce a single point of failure.
- Twitter's Snowflake architecture popularized a middle ground: a 64-bit ID composed of a timestamp, machine identifier, and sequence number that is roughly time-ordered, fits in a 64-bit integer, and can be generated independently on each node.
- Instagram, Discord, and many other large-scale systems adopted Snowflake variations, embedding time in the ID to simultaneously solve sortability and partitioning concerns.
- More recent innovations include ULID and KSUID, which combine the coordination-free nature of UUIDs with time-sortability, along with UUIDv7 (RFC 9562) which adds a time-ordered variant to the UUID specification.
- Choosing between approaches depends on IDs per second needed, whether time-ordering matters, storage constraints, coordination tolerance, and what happens if clocks drift between nodes.
- In interviews, demonstrating awareness of these trade-offs and reasoning about which approach fits a given scenario is far more valuable than memorizing bit layouts.

## Types / Categories

- **Random/Statistical (UUID v4):** Generates 122 random bits, relying on the astronomically low probability of collision to guarantee uniqueness. Requires no coordination but produces non-sortable, 128-bit IDs that fragment B-tree indexes.
- **Time-Ordered Composite (Snowflake, Sonyflake):** Embeds a timestamp, machine ID, and sequence counter into a fixed-width integer (typically 64 bits). Produces roughly time-sorted IDs with high throughput, but requires machine ID assignment and is sensitive to clock skew.
- **Time-Ordered Random (ULID, UUIDv7, KSUID):** Combines a timestamp prefix with random trailing bits for coordination-free generation that is still lexicographically sortable. Larger than Snowflake IDs (typically 128 bits) but eliminates the need for machine ID management.
- **Range-Based / Pre-Allocated (Database Sequences):** A central coordinator pre-allocates ID ranges to each node (e.g., Flickr's ticket servers). Produces compact sequential IDs but introduces a coordination dependency and potential single point of failure.
- **Hash-Based (Content-Addressable):** Derives the ID from a hash of the content itself (e.g., Git commit SHAs). Guarantees idempotency -- the same content always produces the same ID -- but IDs are not time-sortable and collisions, while rare, are possible with weaker hash functions.
- **Hybrid / Application-Specific:** Many systems combine approaches -- for example, using a Snowflake-style ID as a primary key but also storing a UUID for external API exposure. Instagram's approach uses PostgreSQL sequences combined with shard IDs and timestamps.

## Key Concepts

- **Requirements for distributed IDs:** A distributed ID system must guarantee global uniqueness (no two records ever share an ID), ideally without requiring nodes to coordinate at write time. Additional desirable properties include time-sortability (so IDs double as a rough ordering mechanism), compactness (to minimize storage and index overhead), and monotonicity within a node (to avoid B-tree page splits).
- **UUID (v4) -- 128-bit random identifier:** UUIDs generate 122 bits of randomness, making collisions effectively impossible for practical workloads. However, their randomness means inserting into a B-tree index causes random page writes rather than sequential appends, which can degrade write throughput by 2-10x on large tables. UUIDv7 (RFC 9562) addresses this by placing a millisecond timestamp in the most significant bits, preserving the coordination-free property while adding sortability.
- **Snowflake-style IDs -- timestamp + machine + sequence:** The canonical Snowflake ID packs a 41-bit millisecond timestamp, a 10-bit machine ID, and a 12-bit sequence number into a single 64-bit integer. This allows up to 4,096 IDs per millisecond per machine and roughly 69 years of timestamps from a custom epoch. The 64-bit size is particularly appealing because it fits natively in most programming languages' integer types and database column types.
- **Database sequences with ranges:** Systems like Flickr's ticket servers allocate blocks of sequential IDs to application servers, which then hand them out locally until the block is exhausted. This minimizes coordination (one round-trip per block rather than per ID) while producing compact, sequential IDs. The trade-off is that a ticket server outage blocks new ID generation, so redundant ticket servers with interleaved ranges (odd/even) are common.
- **ULID and KSUID -- modern alternatives:** ULIDs encode a 48-bit millisecond timestamp followed by 80 bits of cryptographic randomness into a 128-bit value represented as a 26-character Crockford Base32 string. KSUIDs use a coarser 32-bit second timestamp with 128 bits of randomness, producing a 160-bit value. Both are designed to be drop-in replacements for UUIDs in systems that need sortability without Snowflake's machine-ID coordination.
- **Trade-offs -- the design space:** No single ID scheme dominates all dimensions. Random UUIDs maximize simplicity and decentralization but waste space and hurt index performance. Snowflake IDs are compact and sortable but require machine-ID coordination and careful clock management. Sequence-based approaches produce the most compact IDs but introduce coordination bottlenecks. The right choice depends on your scale, consistency requirements, and operational complexity budget.
- **Collision probability and safety margins:** Even with statistical uniqueness guarantees, real systems must plan for edge cases. A system generating 1 billion UUIDv4s has roughly a 1 in 10^18 chance of collision, but Snowflake IDs can collide if two machines are assigned the same worker ID or if clock skew causes timestamp reuse. Understanding the failure modes of each scheme is essential for choosing appropriate safeguards.

## Diagram

Services pick an ID strategy along a spectrum from fully coordinated (ticket server) to fully independent (UUID) to hybrid (time-ordered Snowflake).

```mermaid
flowchart TD
    Need["Need a globally unique ID"] --> Q1{"Can nodes coordinate<br/>on every ID?"}
    Q1 -->|Yes| DB["DB auto-increment or ticket server<br/>sortable, single point of failure"]
    Q1 -->|No| Q2{"Need time-sortable IDs<br/>that fit in 64 bits?"}
    Q2 -->|Yes| SF["Snowflake: timestamp + machine + sequence"]
    Q2 -->|No| Q3{"Need index-friendly<br/>inserts?"}
    Q3 -->|Yes| V7["UUIDv7 or ULID: 128 bits, time prefix"]
    Q3 -->|No| V4["UUIDv4: random 128 bits, no ordering"]
```

## Sample Code

This capacity-estimation script checks collision probability for random IDs and the throughput ceiling of a Snowflake-style layout.

```python
import math

def collision_probability(bits: int, n_ids: int) -> float:
    # Birthday bound: p ~ 1 - exp(-n^2 / 2^(bits+1))
    return -math.expm1(-(n_ids ** 2) / 2 ** (bits + 1))

def snowflake_capacity(ts_bits=41, machine_bits=10, seq_bits=12):
    years = (2 ** ts_bits) / (1000 * 3600 * 24 * 365)   # ms resolution
    per_ms_per_node = 2 ** seq_bits
    nodes = 2 ** machine_bits
    return years, per_ms_per_node * 1000, nodes

if __name__ == "__main__":
    # UUIDv4 has 122 random bits; 1 trillion IDs is still astronomically safe
    print(f"UUIDv4, 1e12 ids: p = {collision_probability(122, 10**12):.3e}")
    # A 64-bit random ID would be risky at the same scale
    print(f"64-bit random, 1e9 ids: p = {collision_probability(64, 10**9):.3e}")

    years, per_sec, nodes = snowflake_capacity()
    print(f"Snowflake: {years:.0f} years of range, {per_sec:,} ids/s per node, {nodes} nodes")
```

## Lease disjoint ID blocks

Two generators reserve nonoverlapping ranges. During a coordinator outage each can issue only its remaining IDs. Gaps are harmless if uniqueness is the contract.

```python
a, b = range(20, 24), range(24, 28)
print(set(a).isdisjoint(b))
print(list(zip(a, b)))
```

```text
True
[(20, 24), (21, 25), (22, 26), (23, 27)]
```

## Common Interview Questions

- **"Design an ID generation service for a distributed system generating 10,000 writes per second across 100 nodes."** Interviewers expect you to reason about Snowflake-style IDs (which easily handle this throughput), discuss how machine IDs would be assigned (ZooKeeper, configuration, or derived from IP/port), and address clock skew. A strong answer mentions the bit allocation trade-offs and fallback behavior when the sequence counter overflows.
- **"Why not just use auto-incrementing integers in a distributed database?"** This tests understanding of coordination costs. Auto-increment requires a single authority to assign the next value, which becomes a bottleneck and single point of failure at scale. Even with range pre-allocation, you lose strict ordering across nodes and introduce operational complexity for range management.
- **"What are the downsides of using UUIDs as primary keys in a relational database?"** The expected answer covers B-tree index fragmentation from random inserts, the 128-bit storage overhead (vs. 64-bit integers), poor cache locality, and the inability to derive temporal ordering from the ID. A strong candidate also mentions UUIDv7 as a mitigation and explains when UUIDs are still the right choice (e.g., low write volumes, need for decentralization).
- **"How would you handle clock skew in a Snowflake ID generator?"** This tests knowledge of the failure mode where a node's clock jumps backward, potentially generating duplicate timestamps. Approaches include refusing to generate IDs until the clock catches up, using the sequence counter to bridge short backward jumps, and alerting on large clock discontinuities. Mention NTP configuration and Google's TrueTime as context.
- **"Compare Snowflake IDs and ULIDs. When would you choose one over the other?"** Snowflake IDs are 64 bits and fit in a database BIGINT, making them more storage-efficient, but they require machine-ID coordination. ULIDs are 128 bits and coordination-free but consume more space. Choose Snowflake when you control the infrastructure and need compact IDs; choose ULIDs in multi-tenant or serverless environments where machine-ID assignment is impractical.

## Real-World Examples

- **Twitter Snowflake:** Twitter developed the original Snowflake service to generate unique IDs for tweets at massive scale. Each tweet ID is a 64-bit integer encoding a timestamp, datacenter ID, and machine ID. The system was designed to generate tens of thousands of IDs per second per process and has inspired ID generation at dozens of companies. The open-source release (now archived) became the reference implementation for time-ordered distributed IDs.
- **Instagram's Sharded ID Generation:** Instagram needed IDs that were sortable by time, generated during the same database transaction as the row insert, and unique across their PostgreSQL shards. Their solution uses PostgreSQL's PL/pgSQL to compose a 64-bit ID from a custom-epoch millisecond timestamp (41 bits), a shard ID (13 bits), and an auto-incrementing sequence modulo 1024 (10 bits). This approach avoids a separate ID generation service while maintaining time-ordering.
- **Discord's Message IDs:** Discord uses Snowflake-style 64-bit IDs for messages, channels, and other entities. The timestamp component allows Discord to efficiently query messages by time range using ID comparisons rather than separate timestamp columns. This design was critical when they migrated billions of messages from MongoDB to Cassandra, where the ID serves as the clustering key for time-ordered retrieval.

## Review questions

**1. Why can a retry after an uncertain reservation be dangerous?**

The original reservation may have committed. Use a durable request ID or deliberately abandon the uncertain block.

**2. How do you choose block size?**

Multiply peak local issuance by the coordinator outage you want to tolerate and allow for refill time.

## Useful Links

- [Twitter Snowflake (archived GitHub)](https://github.com/twitter-archive/snowflake)
- [RFC 9562 -- Universally Unique Identifiers (UUIDs)](https://www.rfc-editor.org/rfc/rfc9562)
- [Instagram Engineering: Sharding & IDs at Instagram](https://instagram-engineering.com/sharding-ids-at-instagram-1cf5a71e5a5c)
- [Wikipedia: Universally unique identifier](https://en.wikipedia.org/wiki/Universally_unique_identifier)
- [Segment: A Brief History of the UUID](https://segment.com/blog/a-brief-history-of-the-uuid/)
