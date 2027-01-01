# Search Index Sharding

> **TLDR:** Search index sharding distributes a large search index across multiple nodes to handle collections too large for a single server and to increase query throughput via parallelism, with document-partitioned sharding being the dominant approach in practice.

## Description

- When a search index grows beyond what a single machine can store or process with acceptable latency, it must be split across multiple nodes -- a process called sharding (or partitioning).
- Sharding is not just about storage capacity; it is also the primary mechanism for achieving horizontal scalability in query throughput, because queries can be processed in parallel across shards.
- Document-partitioned sharding assigns each document to exactly one shard, so each shard holds a complete inverted index for its subset of documents. A coordinator broadcasts queries to all shards (scatter) and merges results into a global ranking (gather).
- Document-partitioned sharding is the default strategy used by Elasticsearch, Solr, and virtually every production distributed search engine because it provides balanced indexing load and straightforward scaling.
- Term-partitioned sharding assigns each term in the vocabulary to a specific shard. Queries only hit the shards owning the query terms, but indexing requires writing to multiple shards per document, making it complex and rarely used in practice.
- Choosing the right number and size of shards is critical. In Elasticsearch, the number of primary shards is fixed at index creation time and cannot be changed without reindexing.
- Each shard is a Lucene index carrying overhead for file handles, memory, and cluster state. Too many small shards waste resources on coordination; too few large shards create hot spots and make rebalancing difficult.
- The general guidance is to keep each shard between 10 and 50 GB, though the optimal size depends on query patterns and hardware.
- Replication complements sharding for both availability and read throughput. Each primary shard has one or more replica shards on different nodes, serving read traffic and providing failover.
- For read-heavy workloads, increasing the replica count linearly increases query throughput at the cost of additional storage and indexing overhead.
- By default, documents are assigned to shards using a hash of their document ID, distributing them uniformly. Custom routing keys (such as tenant ID or geographic region) can co-locate related documents on the same shard.
- Custom routing enables single-shard queries for tenant-scoped searches, dramatically reducing fan-out and improving latency for multi-tenant systems.

## Types / Categories

- **Document-Partitioned Sharding**: Each shard holds a complete inverted index for a subset of documents; queries fan out to all shards (scatter-gather). This is the standard approach.
- **Term-Partitioned Sharding**: Each shard holds a subset of the vocabulary with full posting lists; queries route to specific shards but indexing requires multi-shard writes. Rarely used in practice.
- **Time-Based Sharding**: Documents are partitioned by time window (daily, weekly indexes); common for log and event search where queries are time-bounded and old data can be archived or deleted.
- **Routing-Based Sharding**: Documents are routed to shards by a custom key (tenant ID, region), ensuring co-location for scoped queries and reducing scatter-gather fan-out.

## Key Concepts

- **Document-partitioned sharding**: Each shard contains a complete inverted index for a subset of documents. Queries are broadcast to all shards and results are merged (scatter-gather), providing balanced indexing load. This is the universal default because it keeps indexing simple -- each document write touches exactly one shard.

- **Term-partitioned sharding**: Each shard owns a subset of terms and their full posting lists. Queries are routed to only the shards owning the query terms, reducing fan-out for selective queries. However, indexing requires multi-shard writes (one per distinct term in the document), making it impractical for high-throughput indexing.

- **Scatter-gather query flow**: In document-partitioned sharding, a coordinator sends the query to all shards, each returns its local top-k results, and the coordinator merges them into a global top-k ranking. The merge step must account for distributed scoring, and the coordinator is a potential bottleneck if shard count is very high.

- **Shard sizing**: Each shard should be small enough to fit in memory for fast queries (10-50 GB in Elasticsearch) but large enough to avoid excessive coordination overhead. The number of shards is set at index creation and cannot be changed without reindexing, so planning for growth is essential.

- **Replication for availability**: Each shard is replicated across multiple nodes. Replica shards serve read traffic and provide failover if the primary shard's node goes down. Increasing replica count scales read throughput linearly but increases storage and indexing costs proportionally.

- **Routing and co-location**: Documents can be routed to specific shards by a routing key (e.g., tenant ID), ensuring related documents are co-located for efficient queries within a tenant. This transforms a scatter-gather query into a single-shard query for tenant-scoped searches, dramatically reducing latency and resource usage.

- **Over-sharding and under-sharding**: Over-sharding (too many small shards) wastes memory and CPU on coordination, slows down cluster state management, and increases merge overhead. Under-sharding (too few large shards) creates uneven load distribution and makes it impossible to scale horizontally without reindexing.

## Diagram

A coordinator scatters the query to one replica of every shard, each shard returns its local top-k, and the coordinator gathers and merges them into a global top-k.

```mermaid
flowchart TD
    Client["Client query"] --> Coord["Coordinator node"]
    Coord -->|"scatter"| S0["Shard 0 (replica A)"]
    Coord -->|"scatter"| S1["Shard 1 (replica B)"]
    Coord -->|"scatter"| S2["Shard 2 (replica A)"]
    S0 -->|"local top k"| Merge["Merge and re-rank"]
    S1 -->|"local top k"| Merge
    S2 -->|"local top k"| Merge
    Merge --> Resp["Global top k"]
    Doc["Index request, id or routing key"] -->|"hash modulo shards"| S1
```

## Sample Code

Hash-based document routing (with an optional tenant routing key) and a scatter-gather query that merges per-shard top-k lists.

```python
import hashlib
import heapq

NUM_SHARDS = 3  # fixed at index creation, as in Elasticsearch primary shards

def shard_for(doc_id, routing=None):
    key = routing or doc_id                     # a routing key co-locates a tenant's documents
    h = int(hashlib.md5(key.encode()).hexdigest(), 16)
    return h % NUM_SHARDS

class Shard:
    def __init__(self):
        self.docs = {}                          # doc_id -> (text, static score)

    def index(self, doc_id, text, score):
        self.docs[doc_id] = (text, score)

    def search(self, term, k):
        hits = [(score, doc_id) for doc_id, (text, score) in self.docs.items()
                if term in text.split()]
        return heapq.nlargest(k, hits)          # local top-k only

shards = [Shard() for _ in range(NUM_SHARDS)]

def index_doc(doc_id, text, score, tenant=None):
    shards[shard_for(doc_id, tenant)].index(doc_id, text, score)

def search(term, k=3, tenant=None):
    # Tenant-scoped queries hit one shard; others fan out to all shards (scatter)
    targets = [shards[shard_for("", tenant)]] if tenant else shards
    partials = [s.search(term, k) for s in targets]
    return heapq.nlargest(k, (h for p in partials for h in p))   # gather and merge

for i in range(10):
    index_doc(f"doc{i}", "search engine sharding", score=i / 10, tenant="acme" if i % 2 else None)
print(search("sharding"))
print(search("sharding", tenant="acme"))        # single-shard query
```

## Merge shard-local winners

For a common score and deterministic tie order, exact global top three can be recovered from the top three on each shard. A document below third locally already has at least three better competitors.

```python
shards = [[91, 90, 89, 80], [70, 65, 60]]
for depth in (1, 3):
    print(sorted([v for s in shards for v in s[:depth]], reverse=True)[:3])
```

```text
[91, 70]
[91, 90, 89]
```

## Common Interview Questions

- What are the trade-offs between document-partitioned and term-partitioned sharding?
- How would you determine the optimal number of shards for an Elasticsearch index?
- How does scatter-gather work, and what are its latency implications as shard count increases?
- How would you handle multi-tenant search to avoid noisy-neighbor problems across shards?
- What happens when a shard becomes a hot spot, and how would you rebalance?

## Real-World Examples

- **Elasticsearch at Netflix**: Netflix uses hundreds of Elasticsearch shards to index and search device logs, application metrics, and streaming event data, relying on time-based index sharding so that old indexes can be archived to cold storage.
- **Google Web Search**: Google's search infrastructure pioneered document-partitioned sharding across thousands of machines, with each shard serving a portion of the web index and a coordinator merging results from all shards.
- **Slack**: Uses routing-based sharding to co-locate messages by workspace, so that workspace-scoped searches hit a single shard rather than fanning out across the entire cluster.

## Review questions

**1. Why can one result per shard fail?**

All three winners live on the first shard.

**2. What if term statistics vary by shard?**

Local scores may no longer be comparable. Use shared statistics or a consistent reranking step.

## Useful Links

- [Elasticsearch -- Scalability and Resilience: Clusters, Nodes, and Shards](https://www.elastic.co/guide/en/elasticsearch/reference/current/scalability.html)
- [Introduction to Information Retrieval -- Distributed Indexing (Stanford)](https://nlp.stanford.edu/IR-book/html/htmledition/distributed-indexing-1.html)
- [Apache Solr -- Shards and Indexing in SolrCloud](https://solr.apache.org/guide/solr/latest/deployment-guide/cluster-types.html)
- [Elasticsearch -- Choosing the Number of Shards](https://www.elastic.co/blog/how-many-shards-should-i-have-in-my-elasticsearch-cluster)
- [Designing Data-Intensive Applications -- Partitioning (Martin Kleppmann)](https://dataintensive.net/)
