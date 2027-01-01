# A Search Service

> **TLDR:** A search service enables users to find relevant content across large datasets using keyword, phrase, and semantic queries with sub-second latency, built on inverted indexes, ranking algorithms, and horizontally sharded infrastructure.

## Description

- Search is one of the most complex and impactful features in any application. Users expect to type a few words and instantly find the most relevant result among billions of documents.
- Building a search service requires solving several hard problems simultaneously: building and maintaining an inverted index, parsing and understanding queries, scoring and ranking results, and scaling the infrastructure to handle both data volume and query throughput.
- The inverted index is the foundational data structure. Unlike a database that stores documents and indexes specific columns, an inverted index maps every distinct term to the list of documents containing it (the "postings list").
- When a user searches for "distributed systems," the engine intersects the postings lists for "distributed" and "systems" to find documents containing both. This structure enables full-text search with sub-millisecond lookup times, even across billions of documents.
- The indexing pipeline transforms raw documents into searchable terms through tokenization, normalization (lowercasing, removing diacritics), stemming ("running" becomes "run"), stop-word removal, and synonym expansion.
- These analysis steps run both at index time and query time to ensure consistent matching.
- Ranking determines which results appear first. The baseline algorithm, BM25 (an evolution of TF-IDF), scores documents based on term frequency (how often the search term appears) and inverse document frequency (how rare the term is across all documents).
- More advanced systems layer machine-learned ranking models on top that consider dozens of additional signals: click-through rates, freshness, authority scores, personalization features, and semantic similarity from vector embeddings.
- Scaling search requires sharding the index across multiple servers. Each shard contains a subset of the documents, and a coordinator sends each query to all shards, merges the results, and returns the top-N.
- Replicating each shard provides both availability and read scaling. Near-real-time indexing (adding new documents within seconds) is achieved through a two-phase index: a small in-memory index for recent writes merged with the larger on-disk index.

**Commonly asked at:** Google, Elastic, Amazon

## Key Concepts

- **Inverted index**: The core data structure that maps each term to the list of documents containing it (postings list), enabling fast full-text lookups; built during the indexing pipeline. Postings lists can include additional information beyond document IDs -- term positions (for phrase queries), term frequency (for ranking), and byte offsets (for highlighting). The index must be periodically compacted and optimized for query performance.

- **Tokenization and analysis**: Breaking raw text into tokens (lowercasing, stemming, stop-word removal, synonyms) at both index time and query time to improve recall and precision. The analysis chain must be identical at index and query time; a mismatch (e.g., stemming at index time but not query time) causes missed matches. Language-specific analyzers handle the differences between English, Chinese, Arabic, and other languages.

- **TF-IDF and BM25 ranking**: Scoring documents by term frequency and inverse document frequency to surface the most relevant results; BM25 is the standard baseline ranking function. BM25 improves on raw TF-IDF by adding term frequency saturation (diminishing returns for repeated terms) and document length normalization (avoiding bias toward longer documents). Modern systems combine BM25 with machine-learned re-ranking for the final result order.

- **Index sharding and replication**: Splitting the index across multiple shards for write throughput and query parallelism, and replicating each shard for availability and read scaling. A query is broadcast to all shards, each returns its local top-N results, and a coordinator merges and re-ranks. The number of shards affects query latency (more shards = more parallel work but more network overhead) and must be tuned to the dataset size and query volume.

- **Query parsing and intent**: Handling Boolean operators, phrase queries, filters, facets, autocomplete, and typo tolerance (edit-distance matching) in the query pipeline. Query parsing transforms the raw user input into a structured query tree that the engine can execute efficiently. Autocomplete and typo tolerance use techniques like prefix matching, n-gram indexing, and Levenshtein distance to handle incomplete and misspelled queries.

- **Near-real-time indexing**: Ingesting new or updated documents with minimal delay (seconds, not minutes) so search results stay fresh -- Elasticsearch's refresh interval is a classic example. NRT indexing uses a two-tier approach: new documents are written to a small in-memory segment that is searchable immediately, then periodically flushed and merged into the larger on-disk index. This provides both freshness and query performance.

## Diagram

Documents are analyzed into sharded inverted indexes at write time, and queries scatter to all shards, then merge and re-rank the top results.

```mermaid
flowchart TB
    SRC["Source data (DB, CDC stream)"] --> ING["Indexing pipeline: tokenize, analyze"]
    ING --> S1["Shard 1 inverted index"]
    ING --> S2["Shard 2 inverted index"]
    ING --> S3["Shard 3 inverted index"]
    Q["User query"] --> QP["Query parser: spell-check, synonyms"]
    QP --> COORD["Coordinator"]
    COORD -- "scatter" --> S1
    COORD -- "scatter" --> S2
    COORD -- "scatter" --> S3
    S1 -- "top-k by BM25" --> MERGE["Merge top-k"]
    S2 -- "top-k by BM25" --> MERGE
    S3 -- "top-k by BM25" --> MERGE
    MERGE --> RERANK["Re-ranker: popularity, freshness, ML"]
    RERANK --> RES["Results"]
```

## Sample Code

A minimal inverted index with BM25 scoring, showing how tokens map to postings and how documents are ranked.

```python
import math
import re
from collections import defaultdict, Counter

K1, B = 1.5, 0.75  # standard BM25 parameters

class Index:
    def __init__(self):
        self.postings = defaultdict(dict)   # term -> {doc_id: term_frequency}
        self.doc_len = {}

    @staticmethod
    def tokenize(text: str) -> list[str]:
        return re.findall(r"[a-z0-9]+", text.lower())

    def add(self, doc_id: int, text: str) -> None:
        tokens = self.tokenize(text)
        self.doc_len[doc_id] = len(tokens)
        for term, tf in Counter(tokens).items():
            self.postings[term][doc_id] = tf

    def search(self, query: str, k: int = 10) -> list[tuple[int, float]]:
        n = len(self.doc_len)
        avg_len = sum(self.doc_len.values()) / n
        scores = defaultdict(float)
        for term in self.tokenize(query):
            docs = self.postings.get(term, {})
            idf = math.log(1 + (n - len(docs) + 0.5) / (len(docs) + 0.5))
            for doc_id, tf in docs.items():
                norm = tf + K1 * (1 - B + B * self.doc_len[doc_id] / avg_len)
                scores[doc_id] += idf * tf * (K1 + 1) / norm
        return sorted(scores.items(), key=lambda x: -x[1])[:k]

idx = Index()
idx.add(1, "distributed systems design interview")
idx.add(2, "design a search service with inverted index")
idx.add(3, "cooking pasta at home")
print(idx.search("search design"))  # doc 2 ranks first
```

## Surface incomplete shard responses

The search coordinator times out waiting for one shard. It can still return a sorted page, but the missing shard might contain every better match. Make coverage part of the result contract.

```python
expected = {"east", "west", "north"}
responses = {"east": [91, 88], "west": [95]}
scores = sorted((s for group in responses.values() for s in group), reverse=True)
print(scores[:2], sorted(expected - responses.keys()))
```

```text
[95, 91] ['north']
```

## Common Interview Questions

- Design a search engine that can handle 10 billion documents with sub-100ms query latency. How would you shard and replicate the index?
- Explain how an inverted index works. How is it different from a database B-tree index?
- How would you implement autocomplete with typo tolerance for a search bar?
- Describe the BM25 ranking algorithm. What are its advantages over raw TF-IDF?
- How do you handle search index updates in near real time without degrading query performance?

## Real-World Examples

- **Google**: Operates the world's largest search engine, using inverted indexes across millions of servers with sophisticated ranking algorithms (PageRank, BERT, neural models) to serve billions of queries per day.
- **Elasticsearch**: The most popular open-source search engine, built on Apache Lucene, used by thousands of companies for application search, log analytics, and security intelligence with near-real-time indexing.
- **Amazon**: Uses search as a core feature of their e-commerce platform, combining traditional text search with product attribute filtering, personalized ranking, and sponsored result placement.

## Review questions

**1. Can this be called exact top two?**

Only if a trusted bound on the missing shard rules out any higher result.

**2. Why separate partial results in the cache?**

A response generated during an outage should not replace a complete entry under the same freshness policy.

## Useful Links

- [Elasticsearch -- Definitive Guide](https://www.elastic.co/guide/en/elasticsearch/reference/current/index.html)
- [Google Research -- The Anatomy of a Large-Scale Hypertextual Web Search Engine](https://research.google/pubs/pub334/)
- [Doug Turnbull -- Relevant Search (Manning)](https://www.manning.com/books/relevant-search)
- [Lucene Documentation](https://lucene.apache.org/core/)
- [Wikipedia -- Inverted index](https://en.wikipedia.org/wiki/Inverted_index)
