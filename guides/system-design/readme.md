# System Design — Fanout

> Source: [fanout.sh/system/overview](https://fanout.sh/system/overview)

A structured course covering concepts, case studies, and implementations across 18 modules and 200 lessons.

---

## Curriculum

| # | Module | Lessons |
|---|--------|---------|
| 01 | [Foundations](#01--foundations) | 13 |
| 02 | [APIs, services and protocols](#02--apis-services-and-protocols) | 13 |
| 03 | [Data modeling and SQL](#03--data-modeling-and-sql) | 13 |
| 04 | [NoSQL, partitioning and IDs](#04--nosql-partitioning-and-ids) | 14 |
| 05 | [Caching and fast reads](#05--caching-and-fast-reads) | 6 |
| 06 | [Distributed coordination](#06--distributed-coordination) | 13 |
| 07 | [Storage engines](#07--storage-engines) | 20 |
| 08 | [Async work and streams](#08--async-work-and-streams) | 10 |
| 09 | [Search and retrieval](#09--search-and-retrieval) | 17 |
| 10 | [Analytics and sketches](#10--analytics-and-sketches) | 13 |
| 11 | [Realtime, social and feeds](#11--realtime-social-and-feeds) | 10 |
| 12 | [Geo, matching and recs](#12--geo-matching-and-recs) | 8 |
| 13 | [Media, files and CDN](#13--media-files-and-cdn) | 11 |
| 14 | [Reliability and operations](#14--reliability-and-operations) | 13 |
| 15 | [Service and data designs](#15--service-and-data-designs) | 7 |
| 16 | [Product designs](#16--product-designs) | 8 |
| 17 | [Media and operations designs](#17--media-and-operations-designs) | 6 |
| 18 | [Engineering case studies](#18--engineering-case-studies) | 5 |

---

## 01 — Foundations

- 01.01 [Requirements clarification](01-foundations/01-requirements-clarification.md)
- 01.02 [Logical system design](01-foundations/02-logical-system-design.md)
- 01.03 [Non-functional requirements](01-foundations/03-non-functional-requirements.md)
- 01.04 [System design tradeoffs](01-foundations/04-system-design-tradeoffs.md)
- 01.05 [Availability, durability, consistency, cost](01-foundations/05-availability-durability-consistency-cost.md)
- 01.06 [Back-of-the-envelope capacity planning](01-foundations/06-back-of-the-envelope-capacity-planning.md)
- 01.07 [How a server handles many requests](01-foundations/07-how-a-server-handles-many-requests.md)
- 01.08 [Horizontal vs vertical scaling](01-foundations/08-horizontal-vs-vertical-scaling.md)
- 01.09 [Monolith vs microservices](01-foundations/09-monolith-vs-microservices.md)
- 01.10 [Repository pattern](01-foundations/10-repository-pattern.md)
- 01.11 [Extensible data modeling](01-foundations/11-extensible-data-modeling.md)
- 01.12 [Cost-aware architecture](01-foundations/12-cost-aware-architecture.md)
- 01.13 [When not to add infrastructure](01-foundations/13-when-not-to-add-infrastructure.md)

## 02 — APIs, Services and Protocols

- 02.01 [API design contracts](02-apis-services-and-protocols/01-api-design-contracts.md)
- 02.02 [Service-to-service communication](02-apis-services-and-protocols/02-service-to-service-communication.md)
- 02.03 [HTTP, REST, and gRPC](02-apis-services-and-protocols/03-http-rest-and-grpc.md)
- 02.04 [TCP vs UDP](02-apis-services-and-protocols/04-tcp-vs-udp.md)
- 02.05 [API gateway vs load balancer](02-apis-services-and-protocols/05-api-gateway-vs-load-balancer.md)
- 02.06 [Load balancers](02-apis-services-and-protocols/06-load-balancers.md) `nginx` `with code`
- 02.07 [Consistent-hashing load balancing](02-apis-services-and-protocols/07-consistent-hashing-load-balancing.md)
- 02.08 [Event contracts](02-apis-services-and-protocols/08-event-contracts.md)
- 02.09 [Retries, timeouts, and idempotency](02-apis-services-and-protocols/09-retries-timeouts-and-idempotency.md)
- 02.10 [Batching](02-apis-services-and-protocols/10-batching.md)
- 02.11 [Backpressure](02-apis-services-and-protocols/11-backpressure.md)
- 02.12 [Tail latency](02-apis-services-and-protocols/12-tail-latency.md)
- 02.13 [Load shedding](02-apis-services-and-protocols/13-load-shedding.md)

## 03 — Data Modeling and SQL

- 03.01 [Relational database design](03-data-modeling-and-sql/01-relational-database-design.md) `PostgreSQL`
- 03.02 [A key-value store on SQL](03-data-modeling-and-sql/02-key-value-store-on-sql.md) `PostgreSQL`
- 03.03 [Database indexing](03-data-modeling-and-sql/03-database-indexing.md) `PostgreSQL`
- 03.04 [B-tree](03-data-modeling-and-sql/04-b-tree.md) `PostgreSQL`
- 03.05 [Query planning](03-data-modeling-and-sql/05-query-planning.md) `PostgreSQL`
- 03.06 [Database locking and isolation](03-data-modeling-and-sql/06-database-locking-and-isolation.md) `PostgreSQL`
- 03.07 [MVCC](03-data-modeling-and-sql/07-mvcc.md) `PostgreSQL`
- 03.08 [Database WAL and recovery](03-data-modeling-and-sql/08-database-wal-and-recovery.md) `PostgreSQL` `with code`
- 03.09 [Database ticket servers](03-data-modeling-and-sql/09-database-ticket-servers.md)
- 03.10 [Relational database scaling](03-data-modeling-and-sql/10-relational-database-scaling.md)
- 03.11 [Online indexing](03-data-modeling-and-sql/11-online-indexing.md) `PostgreSQL`
- 03.12 [Schema evolution](03-data-modeling-and-sql/12-schema-evolution.md)
- 03.13 [Soft delete](03-data-modeling-and-sql/13-soft-delete.md)

## 04 — NoSQL, Partitioning and IDs

- 04.01 [NoSQL decision boundaries](04-nosql-partitioning-and-ids/01-nosql-decision-boundaries.md)
- 04.02 [Document vs key-value stores](04-nosql-partitioning-and-ids/02-document-vs-key-value-stores.md) `MongoDB` `Redis`
- 04.03 [Columnar vs wide-column stores](04-nosql-partitioning-and-ids/03-columnar-vs-wide-column-stores.md)
- 04.04 [Graph database decision boundary](04-nosql-partitioning-and-ids/04-graph-database-decision-boundary.md)
- 04.05 [Sharding and partitioning](04-nosql-partitioning-and-ids/05-sharding-and-partitioning.md)
- 04.06 [Hot partitions](04-nosql-partitioning-and-ids/06-hot-partitions.md)
- 04.07 [Consistent hashing](04-nosql-partitioning-and-ids/07-consistent-hashing.md) `with code`
- 04.08 [Distributed ID generation](04-nosql-partitioning-and-ids/08-distributed-id-generation.md)
- 04.09 [UUID, ObjectId, and Snowflake](04-nosql-partitioning-and-ids/09-uuid-objectid-and-snowflake.md) `MongoDB`
- 04.10 [Snowflake ID design](04-nosql-partitioning-and-ids/10-snowflake-id-design.md) `with code`
- 04.11 [Clock skew and ID ordering](04-nosql-partitioning-and-ids/11-clock-skew-and-id-ordering.md)
- 04.12 [Keyset pagination](04-nosql-partitioning-and-ids/12-keyset-pagination.md) `PostgreSQL` `with code`
- 04.13 [Bloom filters](04-nosql-partitioning-and-ids/13-bloom-filters.md) `with code`
- 04.14 [Hot and cold storage, archival](04-nosql-partitioning-and-ids/14-hot-and-cold-storage-archival.md)

## 05 — Caching and Fast Reads

- 05.01 [Caching layers](05-caching-and-fast-reads/01-caching-layers.md) `MySQL`
- 05.02 [Distributed cache design](05-caching-and-fast-reads/02-distributed-cache-design.md) `Redis`
- 05.03 [Cache eviction policies](05-caching-and-fast-reads/03-cache-eviction-policies.md) `with code`
- 05.04 [TTL expiration and cache reapers](05-caching-and-fast-reads/04-ttl-expiration-and-cache-reapers.md) `with code`
- 05.05 [Cache concurrency control](05-caching-and-fast-reads/05-cache-concurrency-control.md) `Redis`
- 05.06 [Cache availability and database fallback](05-caching-and-fast-reads/06-cache-availability-and-database-fallback.md)

## 06 — Distributed Coordination

- 06.01 [Distributed systems foundations](06-distributed-coordination/01-distributed-systems-foundations.md)
- 06.02 [Consistency models](06-distributed-coordination/02-consistency-models.md)
- 06.03 [Replication](06-distributed-coordination/03-replication.md)
- 06.04 [CAP and PACELC](06-distributed-coordination/04-cap-and-pacelc.md)
- 06.05 [Clocks and ordering](06-distributed-coordination/05-clocks-and-ordering.md)
- 06.06 [Consensus](06-distributed-coordination/06-consensus.md)
- 06.07 [Leader election](06-distributed-coordination/07-leader-election.md) `with code`
- 06.08 [Distributed locks and leases](06-distributed-coordination/08-distributed-locks-and-leases.md)
- 06.09 [Redis Redlock and fencing tokens](06-distributed-coordination/09-redis-redlock-and-fencing-tokens.md) `Redis`
- 06.10 [Circuit breakers and timeouts](06-distributed-coordination/10-circuit-breakers-and-timeouts.md)
- 06.11 [Gossip protocol](06-distributed-coordination/11-gossip-protocol.md) `with code`
- 06.12 [Metadata service and node discovery](06-distributed-coordination/12-metadata-service-and-node-discovery.md)
- 06.13 [Distributed hash tables](06-distributed-coordination/13-distributed-hash-tables.md)

## 07 — Storage Engines

- 07.01 [Storage engine design constraints](07-storage-engines/01-storage-engine-design-constraints.md)
- 07.02 [Storage engine tradeoffs](07-storage-engines/02-storage-engine-tradeoffs.md)
- 07.03 [A file-backed dictionary](07-storage-engines/03-a-file-backed-dictionary.md)
- 07.04 [Custom binary file format](07-storage-engines/04-custom-binary-file-format.md)
- 07.05 [Byte-range indexed object storage](07-storage-engines/05-byte-range-indexed-object-storage.md)
- 07.06 [Immutable versioned data files](07-storage-engines/06-immutable-versioned-data-files.md)
- 07.07 [Log-structured storage](07-storage-engines/07-log-structured-storage.md)
- 07.08 [Bitcask storage engine](07-storage-engines/08-bitcask-storage-engine.md)
- 07.09 [LSM-tree storage engine](07-storage-engines/09-lsm-tree-storage-engine.md) `RocksDB`
- 07.10 [Memtable, WAL, and SSTable](07-storage-engines/10-memtable-wal-and-sstable.md)
- 07.11 [LSM read path: Bloom filters and sparse index](07-storage-engines/11-lsm-read-path-bloom-filters-and-sparse-index.md) `RocksDB`
- 07.12 [Compaction and amplification](07-storage-engines/12-compaction-and-amplification.md)
- 07.13 [Object storage vs database](07-storage-engines/13-object-storage-vs-database.md)
- 07.14 [S3 object storage architecture](07-storage-engines/14-s3-object-storage-architecture.md) `S3`
- 07.15 [Range partitioning vs consistent hashing for storage](07-storage-engines/15-range-partitioning-vs-consistent-hashing-for-storage.md)
- 07.16 [Partition manager and map table](07-storage-engines/16-partition-manager-and-map-table.md)
- 07.17 [Metadata database for object storage](07-storage-engines/17-metadata-database-for-object-storage.md)
- 07.18 [Append-only stream layer](07-storage-engines/18-append-only-stream-layer.md)
- 07.19 [Durability and replication](07-storage-engines/19-durability-and-replication.md)
- 07.20 [End-to-end checksums](07-storage-engines/20-end-to-end-checksums.md)

## 08 — Async Work and Streams

- 08.01 [Delegation and async work](08-async-work-and-streams/01-delegation-and-async-work.md)
- 08.02 [Task queue vs event stream](08-async-work-and-streams/02-task-queue-vs-event-stream.md)
- 08.03 [Event bus for product events](08-async-work-and-streams/03-event-bus-for-product-events.md)
- 08.04 [Queue lag](08-async-work-and-streams/04-queue-lag.md)
- 08.05 [Distributed task scheduler](08-async-work-and-streams/05-distributed-task-scheduler.md)
- 08.06 [Postgres SKIP LOCKED work queue](08-async-work-and-streams/06-postgres-skip-locked-work-queue.md) `PostgreSQL`
- 08.07 [DAG workflow orchestration](08-async-work-and-streams/07-dag-workflow-orchestration.md)
- 08.08 [Rule engine and trigger framework](08-async-work-and-streams/08-rule-engine-and-trigger-framework.md)
- 08.09 [Fanout patterns](08-async-work-and-streams/09-fanout-patterns.md)
- 08.10 [Flash sale inventory locking](08-async-work-and-streams/10-flash-sale-inventory-locking.md)

## 09 — Search and Retrieval

- 09.01 [Information retrieval system design](09-search-and-retrieval/01-information-retrieval-system-design.md)
- 09.02 [Inverted index and posting lists](09-search-and-retrieval/02-inverted-index-and-posting-lists.md) `with code`
- 09.03 [Boolean and tiered search](09-search-and-retrieval/03-boolean-and-tiered-search.md)
- 09.04 [TF-IDF relevance scoring](09-search-and-retrieval/04-tf-idf-relevance-scoring.md)
- 09.05 [BM25 production ranking](09-search-and-retrieval/05-bm25-production-ranking.md) `Lucene`
- 09.06 [Stop words and champion lists](09-search-and-retrieval/06-stop-words-and-champion-lists.md)
- 09.07 [Query understanding pipeline](09-search-and-retrieval/07-query-understanding-pipeline.md)
- 09.08 [Search feedback and relevance signals](09-search-and-retrieval/08-search-feedback-and-relevance-signals.md)
- 09.09 [Search evaluation metrics](09-search-and-retrieval/09-search-evaluation-metrics.md)
- 09.10 [Search index synchronization](09-search-and-retrieval/10-search-index-synchronization.md)
- 09.11 [Search index sharding](09-search-and-retrieval/11-search-index-sharding.md)
- 09.12 [Crawler and indexing pipeline](09-search-and-retrieval/12-crawler-and-indexing-pipeline.md)
- 09.13 [Vector search and hybrid retrieval](09-search-and-retrieval/13-vector-search-and-hybrid-retrieval.md)
- 09.14 [Autocomplete](09-search-and-retrieval/14-autocomplete.md) _(asked in: Google, Amazon, LinkedIn)_
- 09.15 [Did-you-mean and spell correction](09-search-and-retrieval/15-did-you-mean-and-spell-correction.md) _(asked in: Google, Microsoft)_
- 09.16 [Related searches](09-search-and-retrieval/16-related-searches.md)
- 09.17 [Recent searches](09-search-and-retrieval/17-recent-searches.md)

## 10 — Analytics and Sketches

- 10.01 [Counting at scale](10-analytics-and-sketches/01-counting-at-scale.md)
- 10.02 [View counting at scale](10-analytics-and-sketches/02-view-counting-at-scale.md)
- 10.03 [Impression counting](10-analytics-and-sketches/03-impression-counting.md)
- 10.04 [HyperLogLog cardinality estimation](10-analytics-and-sketches/04-hyperloglog-cardinality-estimation.md)
- 10.05 [Mergeable sketches for analytics](10-analytics-and-sketches/05-mergeable-sketches-for-analytics.md)
- 10.06 [Bucketed time-window aggregation](10-analytics-and-sketches/06-bucketed-time-window-aggregation.md)
- 10.07 [Raw events vs derived analytics](10-analytics-and-sketches/07-raw-events-vs-derived-analytics.md)
- 10.08 [Count-min sketch](10-analytics-and-sketches/08-count-min-sketch.md)
- 10.09 [Top-k heavy hitters](10-analytics-and-sketches/09-top-k-heavy-hitters.md)
- 10.10 [Reservoir sampling](10-analytics-and-sketches/10-reservoir-sampling.md)
- 10.11 [t-digest quantile sketch](10-analytics-and-sketches/11-t-digest-quantile-sketch.md)
- 10.12 [Streaming percentile analytics](10-analytics-and-sketches/12-streaming-percentile-analytics.md)
- 10.13 [Live reactions at high throughput](10-analytics-and-sketches/13-live-reactions-at-high-throughput.md) _(asked in: Meta, Twitch)_

## 11 — Realtime, Social and Feeds

- 11.01 [Realtime database and WebSocket scaling](11-realtime-social-and-feeds/01-realtime-database-and-websocket-scaling.md)
- 11.02 [WebSockets vs SSE vs long polling](11-realtime-social-and-feeds/02-websockets-vs-sse-vs-long-polling.md)
- 11.03 [Social network database modeling](11-realtime-social-and-feeds/03-social-network-database-modeling.md)
- 11.04 [Social graph: follows and FlockDB](11-realtime-social-and-feeds/04-social-graph-follows-and-flockdb.md)
- 11.05 [Feed generation: push, pull, hybrid](11-realtime-social-and-feeds/05-feed-generation-push-pull-hybrid.md)
- 11.06 [A newly-unread indicator](11-realtime-social-and-feeds/06-newly-unread-indicator-redis.md) `Redis` _(asked in: Slack, Meta)_
- 11.07 [Hashtag extraction and tag store](11-realtime-social-and-feeds/07-hashtag-extraction-and-tag-store.md)
- 11.08 [Reaction modeling](11-realtime-social-and-feeds/08-reaction-modeling.md)
- 11.09 [Photo tagging coordinates](11-realtime-social-and-feeds/09-photo-tagging-coordinates.md)
- 11.10 [Live commentary](11-realtime-social-and-feeds/10-live-commentary.md) _(asked in: ESPN, Meta)_

## 12 — Geo, Matching and Recs

- 12.01 [Nearby geospatial search](12-geo-matching-and-recs/01-nearby-geospatial-search.md)
- 12.02 [Geohash prefix spatial index](12-geo-matching-and-recs/02-geohash-prefix-spatial-index.md)
- 12.03 [Grid systems: H3, S2, geohash](12-geo-matching-and-recs/03-grid-systems-h3-s2-geohash.md)
- 12.04 [Redis GEO hot path](12-geo-matching-and-recs/04-redis-geo-hot-path.md) `Redis`
- 12.05 [Geofencing: point in polygon](12-geo-matching-and-recs/05-geofencing-point-in-polygon.md)
- 12.06 [Ray casting point in polygon](12-geo-matching-and-recs/06-ray-casting-point-in-polygon.md)
- 12.07 [Seen filtering: Bloom vs exact sets](12-geo-matching-and-recs/07-seen-filtering-bloom-vs-exact-sets.md)
- 12.08 [Matching and recommendation algorithms](12-geo-matching-and-recs/08-matching-and-recommendation-algorithms.md)

## 13 — Media, Files and CDN

- 13.01 [Direct-to-object-storage upload](13-media-files-and-cdn/01-direct-to-object-storage-upload-s3.md) `S3`
- 13.02 [Image CDN and resizing](13-media-files-and-cdn/02-image-cdn-and-resizing.md)
- 13.03 [An avatar service](13-media-files-and-cdn/03-an-avatar-service.md)
- 13.04 [Video upload: signed URLs and multipart](13-media-files-and-cdn/04-video-upload-signed-urls-and-multipart-s3.md) `S3`
- 13.05 [Video transcoding pipeline](13-media-files-and-cdn/05-video-transcoding-pipeline.md)
- 13.06 [Adaptive bitrate and the CDN decider](13-media-files-and-cdn/06-adaptive-bitrate-and-the-cdn-decider.md)
- 13.07 [Signed URLs, DRM, and video security](13-media-files-and-cdn/07-signed-urls-drm-and-video-security.md)
- 13.08 [Live streaming, WebRTC, and latency](13-media-files-and-cdn/08-live-streaming-webrtc-and-latency.md)
- 13.09 [Remote file sync design](13-media-files-and-cdn/09-remote-file-sync-design.md)
- 13.10 [Fixed-block chunking and content addressing](13-media-files-and-cdn/10-fixed-block-chunking-and-content-addressing.md)
- 13.11 [Blocklist versioned file metadata](13-media-files-and-cdn/11-blocklist-versioned-file-metadata.md)

## 14 — Reliability and Operations

- 14.01 [Observability for distributed systems](14-reliability-and-operations/01-observability-for-distributed-systems.md)
- 14.02 [SLOs and error budgets](14-reliability-and-operations/02-slos-and-error-budgets.md)
- 14.03 [Incident response](14-reliability-and-operations/03-incident-response.md)
- 14.04 [Deployment and migration safety](14-reliability-and-operations/04-deployment-and-migration-safety.md)
- 14.05 [Database migration safety](14-reliability-and-operations/05-database-migration-safety.md)
- 14.06 [Parallel monolith read drain](14-reliability-and-operations/06-parallel-monolith-read-drain.md)
- 14.07 [Backups and restore](14-reliability-and-operations/07-backups-and-restore.md)
- 14.08 [Disaster recovery](14-reliability-and-operations/08-disaster-recovery.md)
- 14.09 [Data retention, deletion, and privacy](14-reliability-and-operations/09-data-retention-deletion-and-privacy.md)
- 14.10 [Security and abuse prevention](14-reliability-and-operations/10-security-and-abuse-prevention.md)
- 14.11 [Rate limiter placement and keys](14-reliability-and-operations/11-rate-limiter-placement-and-keys.md)
- 14.12 [Sliding window rate limiter](14-reliability-and-operations/12-sliding-window-rate-limiter.md) `with code`
- 14.13 [Multi-tenant design](14-reliability-and-operations/13-multi-tenant-design.md)

## 15 — Service and Data Designs

- 15.01 [A URL shortener, one machine](15-service-and-data-designs/01-url-shortener-one-machine.md) `PostgreSQL` _(asked in: Amazon, Google, Microsoft)_
- 15.02 [Rate limiting and abuse prevention](15-service-and-data-designs/02-rate-limiting-and-abuse-prevention.md) `PostgreSQL` _(asked in: Stripe, Cloudflare, Amazon)_
- 15.03 [A URL shortener at scale](15-service-and-data-designs/03-url-shortener-at-scale.md) `PostgreSQL` `Redis` _(asked in: Amazon, Google, Bloomberg)_
- 15.04 [A product listing](15-service-and-data-designs/04-product-listing.md) `PostgreSQL` _(asked in: Amazon, Flipkart, Shopify)_
- 15.05 [A collaborative editor](15-service-and-data-designs/05-collaborative-editor.md) _(asked in: Google, Figma, Notion)_
- 15.06 [An object store (S3)](15-service-and-data-designs/06-object-store-s3.md) `S3` _(asked in: Amazon, Dropbox, Microsoft)_
- 15.07 [A Kafka-style log](15-service-and-data-designs/07-kafka-style-log.md) `Kafka` _(asked in: LinkedIn, Confluent, Uber)_

## 16 — Product Designs

- 16.01 [A notification system](16-product-designs/01-notification-system.md) _(asked in: Meta, Uber, Airbnb)_
- 16.02 [A ticket booking system](16-product-designs/02-ticket-booking-system.md) _(asked in: Amazon, BookMyShow, Uber)_
- 16.03 [A payment system](16-product-designs/03-payment-system.md) `Stripe` _(asked in: Stripe, PayPal, Amazon)_
- 16.04 [A search service](16-product-designs/04-search-service.md) _(asked in: Google, Elastic, Amazon)_
- 16.05 [A recommendation system](16-product-designs/05-recommendation-system.md) _(asked in: Netflix, Spotify, Meta)_
- 16.06 [Chat and messaging](16-product-designs/06-chat-and-messaging.md) _(asked in: Meta, Slack, Discord)_
- 16.07 [A social feed](16-product-designs/07-social-feed.md) _(asked in: Meta, Twitter, LinkedIn)_
- 16.08 [Nearby search](16-product-designs/08-nearby-search.md) _(asked in: Uber, DoorDash, Yelp)_

## 17 — Media and Operations Designs

- 17.01 [Ride matching](17-media-and-operations-designs/01-ride-matching.md) _(asked in: Uber, Lyft, DoorDash)_
- 17.02 [A video platform](17-media-and-operations-designs/02-video-platform.md) _(asked in: YouTube, Netflix, Meta)_
- 17.03 [A file sync service](17-media-and-operations-designs/03-file-sync-service.md) _(asked in: Dropbox, Google, Microsoft)_
- 17.04 [Observability and SLOs](17-media-and-operations-designs/04-observability-and-slos.md) _(asked in: Datadog, Google, Netflix)_
- 17.05 [A database migration](17-media-and-operations-designs/05-database-migration.md) _(asked in: Stripe, GitLab, Shopify)_
- 17.06 [A photo-sharing interview](17-media-and-operations-designs/06-photo-sharing-interview.md) _(asked in: Meta, Pinterest, Snap)_

## 18 — Engineering Case Studies

- 18.01 [Instagram's first architecture](18-engineering-case-studies/01-instagrams-first-architecture.md) `PostgreSQL` `S3`
- 18.02 [Stripe's idempotency keys](18-engineering-case-studies/02-stripes-idempotency-keys.md) `Stripe`
- 18.03 [How Discord stores trillions of messages](18-engineering-case-studies/03-how-discord-stores-trillions-of-messages.md) `Cassandra`
- 18.04 [Amazon Dynamo, the paper](18-engineering-case-studies/04-amazon-dynamo-the-paper.md)
- 18.05 [GitLab's database incident](18-engineering-case-studies/05-gitlabs-database-incident.md) `PostgreSQL`

## Connect the modules in one design exercise

Use a photo feed as a running case. Start with daily users, sessions and pages, then estimate peak reads and requests reaching storage. Revisit the assumptions after studying caches, fan-out and reliability. These round numbers are for practice.

```python
users, sessions, pages = 864000, 2, 5
average = users * sessions * pages / 86400
peak = average * 6
for hit_percent in (95, 50, 0):
    print(hit_percent, peak * (100 - hit_percent) / 100)
```

```text
95 30.0
50 300.0
0 600.0
```

## Review questions

**1. Why start with demand before choosing a database?**

A cold cache increases the illustrative origin load from 30 to 600 reads per second. The system needs a plan for both states.

**2. How should you connect this estimate to operations?**

Set a user-visible latency objective, test the miss burst and watch queue depth, errors and recovery time.

**3. Which part should a mock interviewer challenge?**

Change the peak factor or follower distribution and ask which design assumption fails first. Defend a specific adjustment with a revised calculation.
