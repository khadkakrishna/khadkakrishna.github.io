# Instagram's First Architecture (PostgreSQL, S3)

> **TLDR:** Instagram launched in 2010 and scaled to 14 million users with a tiny team and a straightforward stack -- Django, PostgreSQL, and S3 -- demonstrating that simple, well-understood tools can take a product remarkably far before requiring complex distributed systems.

## Description

- Instagram's initial architecture is one of the most instructive case studies in software engineering because it challenges the instinct to reach for complex, distributed technologies from the start.
- When Instagram launched in October 2010, it was built by a team of just a few engineers using a standard Python/Django web application backed by PostgreSQL and Amazon S3 for photo storage. Within two years, this "boring" stack served 14 million users with only 13 engineers.
- The technology choices were deliberately conservative. Django provided a batteries-included web framework, PostgreSQL served as the single relational database for all data, S3 stored photos and thumbnails, and Redis/Memcached handled caching.
- This stack was well-understood, well-documented, and easy to operate.
- As the user base grew, the team scaled vertically first (bigger database servers) and then horizontally through database sharding by user ID.
- Instagram used a custom ID generation scheme that encoded the timestamp, shard ID, and a per-shard sequence number into a 64-bit integer, providing globally unique, time-ordered IDs without a central coordinator -- a design widely adopted across the industry.
- The key lesson is the value of minimizing infrastructure complexity. Every technology added increases operational burden, requires expertise, and introduces failure modes.
- By choosing well-known tools and focusing engineering effort on the product, Instagram achieved a speed of execution that would have been impossible with a more complex architecture.
- This case study is not an argument against distributed systems -- Instagram eventually needed them at hundreds of millions of users. It is an argument for deferring complexity until genuinely needed, and for choosing the simplest tool that meets current requirements.

## When to Use / When to Avoid

- **Use this pattern** when launching a new product where speed of iteration matters more than theoretical scalability.
- **Use this pattern** when the team is small and cannot afford the operational overhead of complex distributed systems.
- **Use this pattern** when you can scale vertically (bigger servers) or with simple sharding before needing a fundamentally different architecture.
- **Avoid this pattern** when you have known requirements that exceed single-machine capacity from day one.
- **Avoid this pattern** when regulatory or compliance requirements mandate multi-region deployment from the start.
- **Avoid this pattern** when the problem domain inherently requires distributed coordination (e.g., a distributed consensus system).

## Key Concepts

- **Django + PostgreSQL stack**: Instagram ran on a Python/Django web application with PostgreSQL as the primary database, demonstrating that a standard web framework can handle significant scale with proper tuning. Django's ORM, while not the fastest, was "fast enough" for Instagram's workload. The team optimized specific hot paths with raw SQL while keeping the rest of the application in high-productivity Django ORM code.

- **S3 for photo storage**: All uploaded photos were stored in Amazon S3, offloading blob storage from the application servers and leveraging S3's durability and CDN integration. S3 eliminated the need to manage a file storage system, handle replication, or worry about disk failures. Photos were served through a CDN (Amazon CloudFront initially) for low-latency delivery to users worldwide.

- **Database sharding**: As the user base grew, Instagram sharded PostgreSQL by user ID, pre-allocating ID ranges per shard to maintain globally unique, sortable IDs without a central coordinator. Each shard was a fully independent PostgreSQL instance. The application's data access layer routed queries to the correct shard based on the user ID extracted from the request. This approach scaled the database horizontally while keeping each shard simple and manageable.

- **Redis and Memcached for caching**: Hot data (feeds, sessions, counters) was cached in Redis and Memcached to reduce database load and keep response times low. Redis was used for structured data (sorted sets for feeds, hashes for user data), while Memcached handled simple key-value caching. The caching layer absorbed the vast majority of read traffic, keeping database query rates manageable.

- **Minimal infrastructure, maximum focus**: The team deliberately avoided premature optimization and exotic technologies, choosing well-known tools and scaling them vertically before sharding horizontally. This philosophy enabled a team of fewer than 15 engineers to build, scale, and operate a product serving tens of millions of users. The operational simplicity of the stack was a strategic advantage.

- **ID generation scheme**: Instagram's custom ID scheme encoded the timestamp, shard ID, and a per-shard sequence into a 64-bit integer, providing time-ordered, globally unique IDs without external dependencies. The timestamp component meant that IDs were roughly time-sorted, enabling efficient range queries and pagination. The shard ID component meant that the shard could be determined from the ID alone, simplifying routing. This design has been widely replicated across the industry.

## Diagram

Instagram's boring stack routed requests through Django, with PostgreSQL shards for data, S3 for photos, and a cache in front of the database.

```mermaid
flowchart LR
    C["Mobile client"] --> LB["Load balancer"]
    LB --> D1["Django app server 1"]
    LB --> D2["Django app server 2"]
    D1 --> CA["Redis / Memcached"]
    D2 --> CA
    D1 --> R["Shard router (user_id mod N)"]
    D2 --> R
    R --> S1[("PostgreSQL shard 1")]
    R --> S2[("PostgreSQL shard 2")]
    R --> S3x[("PostgreSQL shard N")]
    D1 --> S3["S3 photo storage"]
    D2 --> S3
    S3 --> CDN["CDN"]
    CDN --> C
```

## Sample Code

This sketch reproduces Instagram's 64-bit ID scheme (41-bit timestamp, 13-bit shard ID, 10-bit per-shard sequence), which yields time-ordered unique IDs with no central coordinator.

```python
import time

EPOCH_MS = 1_293_840_000_000   # custom epoch (Jan 1, 2011) keeps the timestamp small
SHARD_BITS, SEQ_BITS = 13, 10  # 41 + 13 + 10 = 64 bits

class ShardIdGenerator:
    def __init__(self, shard_id: int):
        assert 0 <= shard_id < (1 << SHARD_BITS)
        self.shard_id = shard_id
        self.seq = 0  # stands in for the per-table PostgreSQL sequence mod 1024

    def next_id(self) -> int:
        now_ms = int(time.time() * 1000) - EPOCH_MS
        self.seq = (self.seq + 1) % (1 << SEQ_BITS)
        return (now_ms << (SHARD_BITS + SEQ_BITS)) | (self.shard_id << SEQ_BITS) | self.seq

def decode(photo_id: int) -> dict:
    # Any app server can route a request from the ID alone.
    return {
        "created_ms": (photo_id >> (SHARD_BITS + SEQ_BITS)) + EPOCH_MS,
        "shard_id": (photo_id >> SEQ_BITS) & ((1 << SHARD_BITS) - 1),
        "seq": photo_id & ((1 << SEQ_BITS) - 1),
    }

gen = ShardIdGenerator(shard_id=1341)
a, b = gen.next_id(), gen.next_id()
print(a < b, decode(a))  # IDs sort by creation time
```

## Size metadata separately from image bytes

Use a hypothetical early photo service to test the architectural split. With one million uploads per day, estimate database growth for 600 bytes of metadata per photo and object growth for 1.5 MB of variants. These are exercise assumptions, independent of Instagram’s measured traffic.

```python
uploads = 1_000_000
for bytes_per_photo in (600, 1_500_000):
    print(uploads * bytes_per_photo / 1e9, "GB/day")
```

```text
0.6 GB/day
1500.0 GB/day
```

## Common Interview Questions

- What are the advantages and limitations of Instagram's initial architecture? At what scale would it break down?
- How does Instagram's ID generation scheme work? Why is embedding the shard ID in the ID itself useful?
- Compare Instagram's approach (scale simple tools) with a microservices-first approach. When is each appropriate?
- How would you evolve Instagram's architecture from a single PostgreSQL instance to a sharded setup without downtime?
- What lessons from Instagram's architecture apply to building a new startup product today?

## Real-World Examples

- **Instagram itself**: The canonical example of this architecture pattern -- a tiny team scaling a simple stack to millions of users, proving that boring technology is a competitive advantage for product-focused teams.
- **Basecamp/37signals**: Similarly built their products on a simple Ruby on Rails / PostgreSQL stack, scaling vertically and avoiding unnecessary architectural complexity, successfully serving millions of users for over a decade.
- **Shopify**: Started with a Ruby on Rails monolith backed by MySQL, scaling it through sharding and caching rather than rewriting, demonstrating the same principle at e-commerce scale.

## Review questions

**1. Why can the smaller metadata tier still become the bottleneck?**

Feed joins, secondary indexes and repeated lookups depend on read patterns and memory locality. Stored bytes alone cannot predict load.

**2. Which measurement would justify a cache?**

Look for a repeated, expensive query with a small hot working set and an acceptable freshness bound.

## Useful Links

- [Instagram Engineering -- What Powers Instagram](https://instagram-engineering.com/what-powers-instagram-hundreds-of-instances-dozens-of-technologies-adf26d848e8c)
- [Instagram Engineering -- Sharding and IDs at Instagram](https://instagram-engineering.com/sharding-ids-at-instagram-1cf5a71e5a5c)
- [High Scalability -- Instagram Architecture (14 Million Users)](http://highscalability.com/blog/2012/4/9/the-instagram-architecture-facebook-bought-for-a-cool-billio.html)
- [AWS S3 Documentation](https://docs.aws.amazon.com/s3/index.html)
- [Django Documentation](https://docs.djangoproject.com/)
