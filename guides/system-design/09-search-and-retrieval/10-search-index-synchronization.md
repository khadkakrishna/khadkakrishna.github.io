# Search Index Synchronization

> **TLDR:** Search index synchronization is the process of keeping a search index consistent with the primary data store as documents are created, updated, and deleted, ensuring users always find current results without sacrificing write performance.

## Description

- The search index is a derived data structure, not the source of truth; the primary data lives in a transactional database (PostgreSQL, MySQL, DynamoDB), and the index (Elasticsearch, Solr, Typesense) is a read-optimized projection of that data.
- Whenever a document is created, modified, or deleted in the primary store, the change must propagate to the search index. If the two fall out of sync, users experience stale results, phantom hits, or missed documents.
- The dual-write approach -- where application code writes to both the database and the search index -- is the simplest but most dangerous pattern. If one write fails, the systems diverge with no built-in reconciliation mechanism.
- Network partitions, timeouts, and partial failures make dual writes unreliable at scale, so production systems almost universally treat the database as the single source of truth and use asynchronous pipelines to propagate changes.
- Change Data Capture (CDC) has emerged as the gold standard for synchronization. Tools like Debezium tail the database's write-ahead log (WAL) and emit a stream of row-level change events to a message broker (Kafka, Kinesis).
- CDC operates at the database level, capturing every committed change -- including those from batch jobs, migrations, or direct SQL -- without requiring application code changes.
- Even with CDC, drift can accumulate due to bugs, schema changes, or infrastructure failures, so most systems implement periodic full reindexing as a safety net.
- A full reindex reads every document from the primary store, transforms it, and writes it into a brand-new index. Using index aliases, the new index is built in the background and atomically swapped in for zero-downtime reindexing.
- Full reindexing also enables schema migrations and scoring model changes that require reprocessing every document.
- The choice of synchronization strategy depends on freshness requirements. E-commerce product search might tolerate minutes of lag, while real-time messaging search (like Slack) needs sub-second freshness.
- Systems that need near-real-time sync often combine CDC for streaming updates with periodic full reindexes for consistency checks, creating a layered synchronization architecture.

## Types / Categories

- **Dual-Write (Anti-Pattern)**: Application writes to both the database and the index; simple but fragile and prone to divergence on partial failures.
- **Change Data Capture (CDC)**: Tails the database WAL to emit ordered change events; captures all committed changes regardless of their origin.
- **Event-Driven Indexing**: Domain events published to a message bus trigger index updates, decoupling the write path from the indexing pipeline.
- **Periodic Full Reindex**: Rebuilds the entire index from the primary store on a schedule; corrects drift and enables schema changes.
- **Hybrid (CDC + Full Reindex)**: Streaming CDC for real-time updates combined with scheduled full reindexes for consistency guarantees.

## Key Concepts

- **Dual-write anti-pattern**: Writing to both the database and search index in application code is fragile. If one write fails, the systems diverge, and there is no built-in mechanism to reconcile them. This becomes especially problematic under network partitions, where retries can cause ordering issues and further inconsistencies.

- **Change Data Capture (CDC)**: Streaming the database's write-ahead log using tools like Debezium, Maxwell, or DynamoDB Streams ensures that every committed change is captured in order. CDC operates below the application layer, so it catches changes from batch jobs, migrations, and manual queries -- not just application writes. The event stream can also be replayed for debugging or backfilling.

- **Event-driven indexing**: Domain events published to a message bus (Kafka, SQS, RabbitMQ) trigger index updates, decoupling the indexing pipeline from the write path. This approach works well when the application already publishes rich domain events, but it requires careful handling of event ordering and at-least-once delivery guarantees.

- **Reindexing from source**: Periodically rebuilding the entire index from the primary data store (full reindex) corrects any drift and allows schema changes. The key challenge is managing the switchover without downtime, which is typically solved with index aliases and atomic swaps.

- **Index versioning (aliases)**: Using index aliases (e.g., in Elasticsearch) allows building a new index in the background and atomically swapping it in, enabling zero-downtime reindexing. The old index continues serving queries until the new one is ready, and rollback is as simple as swapping the alias back.

- **Consistency guarantees**: Most systems accept eventual consistency between the database and search index, with lag measured in seconds to minutes. Stricter guarantees require synchronous indexing at the cost of write latency, which is rarely justified outside specialized use cases.

- **Idempotent index operations**: Index update operations should be idempotent so that retrying a failed or duplicate event does not corrupt the index. This is critical when using at-least-once message delivery, which is the default for most message brokers.

## Diagram

Debezium tails the database write-ahead log into Kafka, an indexer applies the change events idempotently to Elasticsearch, and a periodic full reindex swaps in a fresh index through an alias.

```mermaid
sequenceDiagram
    participant App as Application
    participant DB as PostgreSQL
    participant CDC as Debezium
    participant K as Kafka
    participant Idx as Indexer
    participant ES as Elasticsearch
    App->>DB: UPDATE product (committed)
    DB-->>CDC: WAL change event
    CDC->>K: publish row change
    K->>Idx: consume event (at-least-once)
    Idx->>ES: index with external version = LSN
    ES-->>Idx: ok or version conflict (safe to ignore)
    Note over Idx,ES: Nightly full reindex builds products_v2
    Idx->>ES: atomically swap alias products to products_v2
```

## Sample Code

An idempotent CDC consumer that uses the log sequence number as an external version so duplicate or out-of-order events cannot corrupt the index, plus the alias swap for zero-downtime reindexing.

```python
from elasticsearch import Elasticsearch, NotFoundError
from elasticsearch.exceptions import ConflictError

es = Elasticsearch("http://localhost:9200")

def apply_change(event):
    """event is a simplified Debezium envelope: op, source.lsn, before, after."""
    lsn = event["source"]["lsn"]
    op = event["op"]                       # c = create, u = update, d = delete
    try:
        if op in ("c", "u"):
            row = event["after"]
            es.index(index="products", id=row["id"], document=row,
                     version=lsn, version_type="external")      # rejects stale or duplicate versions
        elif op == "d":
            es.delete(index="products", id=event["before"]["id"],
                      version=lsn, version_type="external")
    except ConflictError:
        pass                               # an equal or newer version is already indexed: idempotent
    except NotFoundError:
        pass                               # delete for a doc that was never indexed

def swap_alias(old_index, new_index, alias="products"):
    # Both actions run atomically, so readers never see a missing or half-built index
    es.indices.update_aliases(actions=[
        {"remove": {"index": old_index, "alias": alias}},
        {"add":    {"index": new_index, "alias": alias}},
    ])
```

## Keep a deletion ahead of a delayed update

A search document is deleted at revision nine. A delayed revision eight arrives after the deletion. Persist the high-water mark independently of visible content, otherwise the old text can reappear.

```python
revision, text = 0, None
for rev, body in [(7, "old"), (9, None), (8, "edit")]:
    if rev > revision:
        revision, text = rev, body
print(revision, text)
```

```text
9 None
```

## Common Interview Questions

- How would you keep a search index consistent with a primary database without using dual writes?
- What happens if the indexing pipeline falls behind -- how do you detect and recover from index lag?
- How would you implement zero-downtime reindexing when the index schema needs to change?
- What are the trade-offs between CDC-based synchronization and event-driven indexing?
- How would you handle deletes in the search index, especially soft deletes in the primary database?

## Real-World Examples

- **LinkedIn**: Uses Kafka-based CDC pipelines to synchronize its people search index with profile data, processing millions of profile updates per day with sub-minute index freshness.
- **Shopify**: Employs a combination of CDC and periodic full reindexing to keep product search indexes in sync across millions of merchant stores, using Elasticsearch aliases for zero-downtime schema migrations.
- **Slack**: Uses near-real-time event-driven indexing so that messages are searchable within seconds of being sent, relying on Kafka to buffer and order message events before indexing.

## Review questions

**1. When may you discard the tombstone?**

Only when older updates cannot be replayed into this generation or another durable version check remains.

**2. How do you test synchronization beyond lag?**

Compare source IDs and versions against searchable documents, including known deletions.

## Useful Links

- [Debezium -- Change Data Capture for Databases](https://debezium.io/)
- [Elasticsearch -- Index Aliases](https://www.elastic.co/guide/en/elasticsearch/reference/current/indices-aliases.html)
- [Designing Data-Intensive Applications -- Keeping Systems in Sync (Martin Kleppmann)](https://dataintensive.net/)
- [Confluent -- Building a Real-Time Search Index with Kafka and Elasticsearch](https://www.confluent.io/blog/kafka-elasticsearch-connector-tutorial/)
- [DynamoDB Streams -- AWS Documentation](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/Streams.html)
