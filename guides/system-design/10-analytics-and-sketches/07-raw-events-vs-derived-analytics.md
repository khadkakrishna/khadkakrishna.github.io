# Raw Events vs Derived Analytics

> **TLDR:** Choosing between storing every raw event and storing only pre-computed aggregates is a fundamental architecture decision -- raw events maximize flexibility for ad-hoc queries and reprocessing, while derived analytics minimize storage and speed up dashboards, and most production systems use a hybrid of both.

## Description

- Every analytics system faces a foundational question: should you store every raw event, or should you pre-compute and store only the aggregated summaries that your dashboards and reports need?
- The answer has profound implications for cost, query performance, flexibility, and operational complexity. In practice, the answer is almost always "both," but understanding the trade-offs is essential.
- Raw event stores retain every individual event as it occurred (every click, page view, API call, log line) in append-only systems like data lakes, event stores, or columnar warehouses.
- The raw event store is the system of record and source of truth. Its power lies in flexibility: when a new question arises, you can answer it by querying the raw events without having anticipated it in advance. When business logic changes, you can reprocess raw events to backfill new derived tables.
- Derived analytics are pre-computed summaries optimized for specific query patterns, such as total page views per day per country or p99 latency per service per 5-minute bucket.
- These materializations are stored in fast query engines (Druid, Pinot, ClickHouse) and can answer their target queries in milliseconds rather than the seconds or minutes a full scan would take. The trade-off is rigidity: they can only answer the questions they were designed for.
- The Lambda architecture formalizes this duality by maintaining a batch layer (raw events processed periodically) and a speed layer (streaming pipeline for approximate real-time aggregates). The Kappa architecture simplifies this by using a single streaming pipeline that can be replayed from the event log.
- Both architectures rely on the raw event log as the foundation from which all derived views are computed.
- Cost management drives much of the practical decision-making. Raw events are cheap to write (append-only, no indexes) but expensive to query at scale (full scans of terabytes). Derived analytics are expensive to compute initially but cheap to query repeatedly.
- Retention policies bridge the gap: raw events live in hot storage for 7-30 days, warm storage for 90 days, and cold storage for years, while derived analytics stay in hot storage indefinitely because they are compact. Downsampling raw events after a retention period is another common strategy.

## When to Use / When to Avoid

- **Store raw events when** you need ad-hoc query flexibility, the ability to backfill new metrics, auditability for compliance, debugging capability down to individual events, or the option to train ML models on historical data.
- **Store derived analytics when** you need sub-second dashboard queries, cost-efficient long-term storage, or when the query patterns are well-known and stable.
- **Avoid raw-event-only architectures when** query latency matters and the data volume makes full scans impractical (terabytes per day or more).
- **Avoid derived-only architectures when** business requirements change frequently, you need to debug data quality issues at the event level, or regulatory audits require access to original records.
- **Use a hybrid approach** (the most common pattern) where raw events feed a streaming or batch pipeline that produces derived tables, and the raw events are retained in tiered storage for backfill, ad-hoc analysis, and compliance.

## Key Concepts

- **Raw event store** -- An append-only log (data lake, event store, or columnar warehouse) that retains every event for replay, debugging, and ad-hoc exploration. The key requirement is immutability: raw events are never modified in place. Formats like Parquet or ORC with columnar compression make storage cost-effective while supporting efficient analytical queries through predicate pushdown and column pruning. Partitioning by date and event type enables targeted scans rather than full table scans.

- **Derived materializations** -- Pre-aggregated tables, cubes, or sketches computed from raw events and optimized for specific query patterns. These range from simple roll-up tables (daily counts by dimension) to complex materialized views with joins and filters. The materialization pipeline must be idempotent so that reruns produce the same results, and it should be monitored for data quality (row counts, null rates, freshness SLAs).

- **Lambda / Kappa architecture** -- Lambda keeps both a batch (raw) and speed (derived) layer, merging results at query time. The batch layer provides a correctness guarantee -- even if the streaming layer has bugs, batch reprocessing will fix them. Kappa simplifies by using a single streaming system that reprocesses from the event log when corrections are needed, eliminating the operational complexity of maintaining two parallel code paths. Most modern systems lean toward Kappa-like designs with strong exactly-once streaming guarantees.

- **Backfill and reprocessing** -- When business logic changes, having raw events lets you recompute derived tables from scratch. This is one of the strongest arguments for retaining raw events. Examples include changing the definition of a "conversion," adding a new dimension to an existing metric, fixing a bug in the aggregation logic, or retroactively applying a new fraud-detection model. Without raw events, these changes can only take effect going forward.

- **Cost vs. query latency** -- Raw events are cheap to write but expensive to query at scale; derived tables flip the trade-off. A full scan of 1 TB of raw events in BigQuery might cost $5 and take 30 seconds, while querying a pre-aggregated table might cost $0.01 and take 200ms. For dashboards with frequent refreshes and many concurrent users, this difference is decisive.

- **Retention policies** -- Raw events may be downsampled or moved to cold storage (e.g., S3 Glacier) after a retention period, while hot aggregates stay in a fast store. A typical policy keeps raw events in hot storage for 7 days (for debugging and incident response), warm storage for 90 days (for ad-hoc analysis and backfill), and cold storage for 1-7 years (for compliance and rare historical queries). Derived analytics are small enough to keep in hot storage indefinitely.

- **Schema evolution** -- Raw event schemas evolve over time as new fields are added, old fields are deprecated, and types change. Using schema registries (Confluent Schema Registry, AWS Glue) and forward/backward-compatible formats (Avro, Protobuf) ensures that old events remain readable as the schema evolves. This future-proofs the raw event store: you can derive new analytics from fields that were captured years ago but never used.

## Diagram

Raw events land in an append-only store and feed pipelines that build derived tables, which can be rebuilt by replaying the raw log.

```mermaid
flowchart LR
    SRC["Producers"] --> LOG["Event log (Kafka)"]
    LOG --> RAW["Raw store: data lake / Parquet"]
    LOG --> SP["Speed layer: streaming aggregation"]
    RAW --> BP["Batch layer: periodic aggregation"]
    SP --> DER["Derived tables (Druid / ClickHouse)"]
    BP --> DER
    DER --> DASH["Dashboards (milliseconds)"]
    RAW --> ADHOC["Ad-hoc queries (seconds to minutes)"]
    RAW -->|"replay / backfill"| BP
    RAW --> TIER["Tiering: hot 30d, warm 90d, cold years"]
```

## Sample Code

SQL that keeps a derived daily rollup in sync with a raw event table, so dashboards read the small table and backfills rerun from raw.

```sql
-- Raw events: append-only, system of record
CREATE TABLE events_raw (
    event_id    UUID PRIMARY KEY,
    event_time  TIMESTAMPTZ NOT NULL,
    user_id     BIGINT      NOT NULL,
    country     TEXT        NOT NULL,
    event_type  TEXT        NOT NULL
);

-- Derived: compact, answers one known query shape quickly
CREATE TABLE page_views_daily (
    day      DATE NOT NULL,
    country  TEXT NOT NULL,
    views    BIGINT NOT NULL,
    PRIMARY KEY (day, country)
);

-- Idempotent rebuild for one day: safe to rerun for backfills or logic changes
INSERT INTO page_views_daily (day, country, views)
SELECT event_time::date, country, COUNT(*)
FROM events_raw
WHERE event_type = 'page_view'
  AND event_time >= DATE '2025-01-15'
  AND event_time <  DATE '2025-01-16'
GROUP BY 1, 2
ON CONFLICT (day, country) DO UPDATE SET views = EXCLUDED.views;

-- Dashboard query hits the derived table, not a scan of raw events
SELECT country, SUM(views) AS views
FROM page_views_daily
WHERE day >= CURRENT_DATE - 7
GROUP BY country
ORDER BY views DESC;
```

## Recompute a changed business definition

A dashboard originally counted paid orders. The new definition excludes orders later refunded. A daily count alone cannot associate refunds with individual sales. Retained event identities support reconstruction.

```python
events = [(1, "paid"), (2, "paid"), (1, "refund")]
paid = {i for i, e in events if e == "paid"}
refunded = {i for i, e in events if e == "refund"}
print(len(paid), len(paid - refunded))
```

```text
2 1
```

## Common Interview Questions

- Should you store raw events or pre-computed aggregates for a real-time analytics dashboard? What are the trade-offs?
- How would you handle a situation where the definition of a key business metric changes and you need to recompute it for the last 6 months?
- What is the Lambda architecture, and what problem does it solve? How does Kappa simplify it?
- How would you design retention policies for a system that ingests 10 TB of raw events per day?
- When is it acceptable to lose raw events and rely solely on derived analytics?

## Real-World Examples

- **Netflix** -- Maintains a massive data lake of raw streaming events (play starts, pauses, quality switches, errors) in S3 using Parquet format, while serving real-time dashboards from pre-aggregated tables in Druid and Elasticsearch. When they change a streaming quality algorithm, they reprocess months of raw events to evaluate the impact.
- **Uber** -- Uses a Kappa-like architecture with Apache Kafka as the event log and Apache Flink for stream processing. Raw ride events feed derived tables for surge pricing, ETA estimation, and driver dispatch. Raw events are retained in HDFS for ML model training and regulatory compliance.
- **Snowflake / BigQuery** -- Cloud data warehouses that make the hybrid approach practical by offering cheap columnar storage for raw events (pennies per GB/month) with powerful SQL engines for both ad-hoc queries on raw data and fast queries on materialized views, blurring the line between raw and derived storage.

## Review questions

**1. Why version the derived table?**

Historical reports need to identify which definition produced their numbers.

**2. What changes for partial refunds?**

Model amounts and refund identities. Set subtraction treats every refund as complete.

## Useful Links

- [Martin Kleppmann -- Designing Data-Intensive Applications (Chapters 10-11)](https://dataintensive.net/)
- [Jay Kreps -- Questioning the Lambda Architecture](https://www.oreilly.com/radar/questioning-the-lambda-architecture/)
- [Apache Druid -- Roll-Up and Pre-Aggregation](https://druid.apache.org/docs/latest/ingestion/rollup)
- [Uber Engineering -- Choosing the Right OLAP Store](https://www.uber.com/blog/engineering/)
- [Snowflake -- Materialized Views](https://docs.snowflake.com/en/user-guide/views-materialized)
