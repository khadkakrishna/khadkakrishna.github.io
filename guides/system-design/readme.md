# System Design — Fanout

> Source: [fanout.sh/system/overview](https://fanout.sh/system/overview)

A structured course covering concepts, case studies, and implementations across 18 modules and 200 lessons.

---

## Curriculum

| # | Module | Lessons |
|---|--------|---------|
| 01 | [Foundations](#01-foundations) | 13 |
| 02 | [APIs, services and protocols](#02-apis-services-and-protocols) | 13 |
| 03 | [Data modeling and SQL](#03-data-modeling-and-sql) | 13 |
| 04 | [NoSQL, partitioning and IDs](#04-nosql-partitioning-and-ids) | 14 |
| 05 | [Caching and fast reads](#05-caching-and-fast-reads) | 6 |
| 06 | [Distributed coordination](#06-distributed-coordination) | 13 |
| 07 | [Storage engines](#07-storage-engines) | 20 |
| 08 | [Async work and streams](#08-async-work-and-streams) | 10 |
| 09 | [Search and retrieval](#09-search-and-retrieval) | 17 |
| 10 | [Analytics and sketches](#10-analytics-and-sketches) | 13 |
| 11 | [Realtime, social and feeds](#11-realtime-social-and-feeds) | 10 |
| 12 | [Geo, matching and recs](#12-geo-matching-and-recs) | 8 |
| 13 | [Media, files and CDN](#13-media-files-and-cdn) | 11 |
| 14 | [Reliability and operations](#14-reliability-and-operations) | 13 |
| 15 | [Service and data designs](#15-service-and-data-designs) | 7 |
| 16 | [Product designs](#16-product-designs) | 8 |
| 17 | [Media and operations designs](#17-media-and-operations-designs) | 6 |
| 18 | [Engineering case studies](#18-engineering-case-studies) | 5 |

---

## 01 — Foundations

- 01.01 Requirements clarification
- 01.02 Logical system design
- 01.03 Non-functional requirements
- 01.04 System design tradeoffs
- 01.05 Availability, durability, consistency, cost
- 01.06 Back-of-the-envelope capacity planning
- 01.07 How a server handles many requests
- 01.08 Horizontal vs vertical scaling
- 01.09 Monolith vs microservices
- 01.10 Repository pattern
- 01.11 Extensible data modeling
- 01.12 Cost-aware architecture
- 01.13 When not to add infrastructure

## 02 — APIs, Services and Protocols

- 02.01 API design contracts
- 02.02 Service-to-service communication
- 02.03 HTTP, REST, and gRPC
- 02.04 TCP vs UDP
- 02.05 API gateway vs load balancer
- 02.06 Load balancers `nginx` `with code`
- 02.07 Consistent-hashing load balancing
- 02.08 Event contracts
- 02.09 Retries, timeouts, and idempotency
- 02.10 Batching
- 02.11 Backpressure
- 02.12 Tail latency
- 02.13 Load shedding

## 03 — Data Modeling and SQL

- 03.01 Relational database design `PostgreSQL`
- 03.02 A key-value store on SQL `PostgreSQL`
- 03.03 Database indexing `PostgreSQL`
- 03.04 B-tree `PostgreSQL`
- 03.05 Query planning `PostgreSQL`
- 03.06 Database locking and isolation `PostgreSQL`
- 03.07 MVCC `PostgreSQL`
- 03.08 Database WAL and recovery `PostgreSQL` `with code`
- 03.09 Database ticket servers
- 03.10 Relational database scaling
- 03.11 Online indexing `PostgreSQL`
- 03.12 Schema evolution
- 03.13 Soft delete

## 04 — NoSQL, Partitioning and IDs

- 04.01 NoSQL decision boundaries
- 04.02 Document vs key-value stores `MongoDB` `Redis`
- 04.03 Columnar vs wide-column stores
- 04.04 Graph database decision boundary
- 04.05 Sharding and partitioning
- 04.06 Hot partitions
- 04.07 Consistent hashing `with code`
- 04.08 Distributed ID generation
- 04.09 UUID, ObjectId, and Snowflake `MongoDB`
- 04.10 Snowflake ID design `with code`
- 04.11 Clock skew and ID ordering
- 04.12 Keyset pagination `PostgreSQL` `with code`
- 04.13 Bloom filters `with code`
- 04.14 Hot and cold storage, archival

## 05 — Caching and Fast Reads

- 05.01 Caching layers `MySQL`
- 05.02 Distributed cache design `Redis`
- 05.03 Cache eviction policies `with code`
- 05.04 TTL expiration and cache reapers `with code`
- 05.05 Cache concurrency control `Redis`
- 05.06 Cache availability and database fallback

## 06 — Distributed Coordination

- 06.01 Distributed systems foundations
- 06.02 Consistency models
- 06.03 Replication
- 06.04 CAP and PACELC
- 06.05 Clocks and ordering
- 06.06 Consensus
- 06.07 Leader election `with code`
- 06.08 Distributed locks and leases
- 06.09 Redis Redlock and fencing tokens `Redis`
- 06.10 Circuit breakers and timeouts
- 06.11 Gossip protocol `with code`
- 06.12 Metadata service and node discovery
- 06.13 Distributed hash tables

## 07 — Storage Engines

- 07.01 Storage engine design constraints
- 07.02 Storage engine tradeoffs
- 07.03 A file-backed dictionary
- 07.04 Custom binary file format
- 07.05 Byte-range indexed object storage
- 07.06 Immutable versioned data files
- 07.07 Log-structured storage
- 07.08 Bitcask storage engine
- 07.09 LSM-tree storage engine `RocksDB`
- 07.10 Memtable, WAL, and SSTable
- 07.11 LSM read path: Bloom filters and sparse index `RocksDB`
- 07.12 Compaction and amplification
- 07.13 Object storage vs database
- 07.14 S3 object storage architecture `S3`
- 07.15 Range partitioning vs consistent hashing for storage
- 07.16 Partition manager and map table
- 07.17 Metadata database for object storage
- 07.18 Append-only stream layer
- 07.19 Durability and replication
- 07.20 End-to-end checksums

## 08 — Async Work and Streams

- 08.01 Delegation and async work
- 08.02 Task queue vs event stream
- 08.03 Event bus for product events
- 08.04 Queue lag
- 08.05 Distributed task scheduler
- 08.06 Postgres SKIP LOCKED work queue `PostgreSQL`
- 08.07 DAG workflow orchestration
- 08.08 Rule engine and trigger framework
- 08.09 Fanout patterns
- 08.10 Flash sale inventory locking

## 09 — Search and Retrieval

- 09.01 Information retrieval system design
- 09.02 Inverted index and posting lists `with code`
- 09.03 Boolean and tiered search
- 09.04 TF-IDF relevance scoring
- 09.05 BM25 production ranking `Lucene`
- 09.06 Stop words and champion lists
- 09.07 Query understanding pipeline
- 09.08 Search feedback and relevance signals
- 09.09 Search evaluation metrics
- 09.10 Search index synchronization
- 09.11 Search index sharding
- 09.12 Crawler and indexing pipeline
- 09.13 Vector search and hybrid retrieval
- 09.14 Autocomplete _(asked in: Google, Amazon, LinkedIn)_
- 09.15 Did-you-mean and spell correction _(asked in: Google, Microsoft)_
- 09.16 Related searches
- 09.17 Recent searches

## 10 — Analytics and Sketches

- 10.01 Counting at scale
- 10.02 View counting at scale
- 10.03 Impression counting
- 10.04 HyperLogLog cardinality estimation
- 10.05 Mergeable sketches for analytics
- 10.06 Bucketed time-window aggregation
- 10.07 Raw events vs derived analytics
- 10.08 Count-min sketch
- 10.09 Top-k heavy hitters
- 10.10 Reservoir sampling
- 10.11 t-digest quantile sketch
- 10.12 Streaming percentile analytics
- 10.13 Live reactions at high throughput _(asked in: Meta, Twitch)_

## 11 — Realtime, Social and Feeds

- 11.01 Realtime database and WebSocket scaling
- 11.02 WebSockets vs SSE vs long polling
- 11.03 Social network database modeling
- 11.04 Social graph: follows and FlockDB
- 11.05 Feed generation: push, pull, hybrid
- 11.06 A newly-unread indicator `Redis` _(asked in: Slack, Meta)_
- 11.07 Hashtag extraction and tag store
- 11.08 Reaction modeling
- 11.09 Photo tagging coordinates
- 11.10 Live commentary _(asked in: ESPN, Meta)_

## 12 — Geo, Matching and Recs

- 12.01 Nearby geospatial search
- 12.02 Geohash prefix spatial index
- 12.03 Grid systems: H3, S2, geohash
- 12.04 Redis GEO hot path `Redis`
- 12.05 Geofencing: point in polygon
- 12.06 Ray casting point in polygon
- 12.07 Seen filtering: Bloom vs exact sets
- 12.08 Matching and recommendation algorithms

## 13 — Media, Files and CDN

- 13.01 Direct-to-object-storage upload `S3`
- 13.02 Image CDN and resizing
- 13.03 An avatar service
- 13.04 Video upload: signed URLs and multipart `S3`
- 13.05 Video transcoding pipeline
- 13.06 Adaptive bitrate and the CDN decider
- 13.07 Signed URLs, DRM, and video security
- 13.08 Live streaming, WebRTC, and latency
- 13.09 Remote file sync design
- 13.10 Fixed-block chunking and content addressing
- 13.11 Blocklist versioned file metadata

## 14 — Reliability and Operations

- 14.01 Observability for distributed systems
- 14.02 SLOs and error budgets
- 14.03 Incident response
- 14.04 Deployment and migration safety
- 14.05 Database migration safety
- 14.06 Parallel monolith read drain
- 14.07 Backups and restore
- 14.08 Disaster recovery
- 14.09 Data retention, deletion, and privacy
- 14.10 Security and abuse prevention
- 14.11 Rate limiter placement and keys
- 14.12 Sliding window rate limiter `with code`
- 14.13 Multi-tenant design

## 15 — Service and Data Designs

- 15.01 A URL shortener, one machine `PostgreSQL` _(asked in: Amazon, Google, Microsoft)_
- 15.02 Rate limiting and abuse prevention `PostgreSQL` _(asked in: Stripe, Cloudflare, Amazon)_
- 15.03 A URL shortener at scale `PostgreSQL` `Redis` _(asked in: Amazon, Google, Bloomberg)_
- 15.04 A product listing `PostgreSQL` _(asked in: Amazon, Flipkart, Shopify)_
- 15.05 A collaborative editor _(asked in: Google, Figma, Notion)_
- 15.06 An object store (S3) `S3` _(asked in: Amazon, Dropbox, Microsoft)_
- 15.07 A Kafka-style log `Kafka` _(asked in: LinkedIn, Confluent, Uber)_

## 16 — Product Designs

- 16.01 A notification system _(asked in: Meta, Uber, Airbnb)_
- 16.02 A ticket booking system _(asked in: Amazon, BookMyShow, Uber)_
- 16.03 A payment system `Stripe` _(asked in: Stripe, PayPal, Amazon)_
- 16.04 A search service _(asked in: Google, Elastic, Amazon)_
- 16.05 A recommendation system _(asked in: Netflix, Spotify, Meta)_
- 16.06 Chat and messaging _(asked in: Meta, Slack, Discord)_
- 16.07 A social feed _(asked in: Meta, Twitter, LinkedIn)_
- 16.08 Nearby search _(asked in: Uber, DoorDash, Yelp)_

## 17 — Media and Operations Designs

- 17.01 Ride matching _(asked in: Uber, Lyft, DoorDash)_
- 17.02 A video platform _(asked in: YouTube, Netflix, Meta)_
- 17.03 A file sync service _(asked in: Dropbox, Google, Microsoft)_
- 17.04 Observability and SLOs _(asked in: Datadog, Google, Netflix)_
- 17.05 A database migration _(asked in: Stripe, GitLab, Shopify)_
- 17.06 A photo-sharing interview _(asked in: Meta, Pinterest, Snap)_

## 18 — Engineering Case Studies

- 18.01 Instagram's first architecture `PostgreSQL` `S3`
- 18.02 Stripe's idempotency keys `Stripe`
- 18.03 How Discord stores trillions of messages `Cassandra`
- 18.04 Amazon Dynamo, the paper
- 18.05 GitLab's database incident `PostgreSQL`
