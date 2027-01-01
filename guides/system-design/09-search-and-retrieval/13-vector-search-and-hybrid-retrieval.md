# Vector Search and Hybrid Retrieval

> **TLDR:** Vector search finds semantically similar documents using dense neural embeddings, and hybrid retrieval combines it with traditional keyword search (BM25) to get the best of both worlds -- this is the backbone of modern search and RAG systems.

## Description

- Traditional keyword-based search relies on exact term matching through inverted indexes and BM25 scoring, but fails when users express the same concept with different words (the vocabulary mismatch problem).
- Vector search addresses this by encoding documents and queries into dense vector embeddings using neural models, so semantically similar items are close together regardless of the exact words used.
- A neural encoder (such as a sentence-transformer or an embedding API) maps text into a fixed-dimensional vector (typically 384 to 1536 dimensions). At query time, the system finds the nearest document vectors using cosine similarity, dot product, or Euclidean distance.
- Exact nearest-neighbor search over millions or billions of vectors is computationally prohibitive (O(n) per query), so Approximate Nearest Neighbor (ANN) algorithms are used instead, trading a small amount of recall for massive speedups.
- The most popular ANN index structure is HNSW (Hierarchical Navigable Small World graphs), which builds a multi-layer proximity graph and performs greedy search from coarse to fine layers. It is used by Faiss, Pinecone, Weaviate, Milvus, Qdrant, and pgvector.
- Other ANN approaches include IVF (Inverted File Index, which partitions the vector space into clusters) and ScaNN (which uses quantization for compression and speed).
- Neither keyword search nor vector search alone is optimal. Keyword search excels at exact matches, proper nouns, and rare terms, while vector search handles semantic similarity and paraphrasing.
- Hybrid retrieval combines both: a BM25 retriever searches the inverted index, a vector retriever searches the ANN index, and results are fused using techniques like Reciprocal Rank Fusion (RRF) or weighted linear combination.
- Research and industry experience consistently show that hybrid retrieval outperforms either approach in isolation.
- For the highest accuracy, hybrid retrieval is often followed by a re-ranking stage using a cross-encoder model that processes each query-document pair jointly and produces a relevance score.
- Cross-encoders are much more accurate than bi-encoder embeddings but too slow for full-collection search, hence the two-stage architecture where hybrid retrieval narrows candidates and the cross-encoder re-ranks the top 20-100 results.

## Types / Categories

- **Pure Vector Search**: Uses only dense embeddings and ANN search; best for semantic similarity tasks like image search, recommendation, and finding paraphrases.
- **Sparse-Dense Hybrid**: Combines BM25 (sparse) with vector search (dense) using score fusion; the most common production approach for text search.
- **Learned Sparse Retrieval**: Models like SPLADE generate sparse representations that combine the efficiency of inverted indexes with learned semantic matching.
- **Multi-Stage Retrieval (with Re-ranking)**: Initial hybrid retrieval followed by cross-encoder re-ranking for maximum accuracy; standard in RAG pipelines and high-quality search systems.
- **Multi-Vector Retrieval**: Methods like ColBERT use multiple vectors per document (one per token) for fine-grained matching, offering higher accuracy than single-vector approaches at the cost of more storage.

## Key Concepts

- **Dense embeddings**: Neural models (sentence-transformers, OpenAI embeddings, Cohere Embed) encode documents and queries into fixed-dimensional vectors where semantic similarity corresponds to vector proximity (cosine similarity or dot product). The quality of embeddings directly determines retrieval quality, and domain-specific fine-tuning often provides significant improvements.

- **Approximate Nearest Neighbor (ANN) search**: Exact nearest-neighbor search is O(n) and too slow for large collections. ANN algorithms (HNSW, IVF, ScaNN) trade a small accuracy loss for orders-of-magnitude speedup, typically achieving 95%+ recall while being 100-1000x faster than brute-force search.

- **HNSW index**: Hierarchical Navigable Small World graphs are the most popular ANN index structure, offering excellent recall-speed tradeoffs. HNSW builds a multi-layer proximity graph and performs greedy search from coarse to fine layers. It is used in Faiss, Pinecone, Weaviate, pgvector, and Elasticsearch's kNN search.

- **Hybrid retrieval fusion**: Results from sparse (BM25) and dense (vector) retrievers are combined using score fusion. Reciprocal Rank Fusion (RRF) is the most common method because it is parameter-free and works well without tuning. Weighted linear combination allows more control but requires calibrating the weights between the two score distributions.

- **Re-ranking with cross-encoders**: After initial hybrid retrieval, a cross-encoder model processes each query-document pair jointly and produces a relevance score. Cross-encoders are much more accurate than bi-encoders but too slow for full-collection search, so they are applied only to the top 20-100 candidates.

- **Trade-offs**: Vector search adds embedding computation cost (both at indexing and query time), requires vector storage (4 bytes per float x dimensions x documents -- a 768-dim index over 100M documents needs roughly 300 GB), and ANN indexes must fit in memory for low-latency queries. These costs must be weighed against the relevance improvements.

- **RAG integration**: Vector search and hybrid retrieval are the foundation of Retrieval-Augmented Generation, where relevant documents are retrieved and injected into the context of a large language model. The quality of the retrieval stage directly determines the quality of the generated output.

## Diagram

A query is run through both a BM25 retriever and an embedding-based ANN retriever, the two ranked lists are fused with Reciprocal Rank Fusion, and a cross-encoder re-ranks the shortlist.

```mermaid
flowchart TD
    Q["User query"] --> BM["Sparse retriever: BM25 on inverted index"]
    Q --> Enc["Bi-encoder: query embedding"]
    Enc --> ANN["Dense retriever: HNSW ANN index"]
    BM -->|"ranked list A"| RRF["Reciprocal Rank Fusion"]
    ANN -->|"ranked list B"| RRF
    RRF -->|"top 100"| CE["Cross-encoder re-ranker"]
    CE -->|"top 10"| Out["Results or RAG context"]
```

## Sample Code

Reciprocal Rank Fusion of a keyword ranking and a vector ranking, with brute-force cosine similarity standing in for the ANN index.

```python
import math

def cosine(a, b):
    dot = sum(x * y for x, y in zip(a, b))
    return dot / (math.sqrt(sum(x * x for x in a)) * math.sqrt(sum(y * y for y in b)))

def vector_search(query_vec, doc_vecs, k):
    # Brute force is O(n); production systems replace this with HNSW/IVF (approximate, ~95%+ recall)
    scored = sorted(doc_vecs, key=lambda d: cosine(query_vec, doc_vecs[d]), reverse=True)
    return scored[:k]

def rrf(rankings, k=60):
    """score(d) = sum over rankers of 1 / (k + rank). Needs no score calibration between rankers."""
    fused = {}
    for ranking in rankings:
        for rank, doc_id in enumerate(ranking, start=1):
            fused[doc_id] = fused.get(doc_id, 0.0) + 1.0 / (k + rank)
    return sorted(fused, key=fused.get, reverse=True)

# Toy 3-d "embeddings" for four documents
doc_vecs = {
    "d1": [0.9, 0.1, 0.0],   # semantically close to the query
    "d2": [0.1, 0.9, 0.1],
    "d3": [0.7, 0.3, 0.1],
    "d4": [0.0, 0.1, 0.9],
}
bm25_ranking = ["d2", "d3", "d4"]                       # d1 shares no keywords with the query
dense_ranking = vector_search([1.0, 0.2, 0.0], doc_vecs, k=3)

print(dense_ranking)
print(rrf([bm25_ranking, dense_ranking]))               # d1 and d3 rise thanks to both signals
```

## Fuse rankings with different score scales

A keyword engine and an embedding model disagree on the winner but both rank b second. [Reciprocal rank fusion](https://www.elastic.co/docs/reference/elasticsearch/rest-apis/reciprocal-rank-fusion) accumulates evidence from rank positions without comparing raw scores.

```python
from collections import Counter
scores = Counter()
for ranking in ["abc", "dbe"]:
    for rank, doc in enumerate(ranking, 1):
        scores[doc] += 1 / (60 + rank)
print(scores.most_common(1))
```

```text
[('b', 0.03225806451612903)]
```

## Common Interview Questions

- What is the vocabulary mismatch problem, and how does vector search solve it?
- How would you design a hybrid search system that combines BM25 and vector search?
- What are the trade-offs between HNSW, IVF, and other ANN index types?
- How would you handle vector search at a scale of billions of documents?
- When would you use a cross-encoder re-ranker, and what are its latency implications?

## Real-World Examples

- **Google Search**: Uses a hybrid approach where traditional inverted index retrieval is combined with neural embeddings (through systems like the Neural Matching model and MUM) to understand semantic intent behind queries.
- **Spotify**: Uses vector search for podcast and music discovery, encoding audio features and metadata into embeddings to find semantically similar content for recommendations.
- **Notion AI / ChatGPT Retrieval**: Modern RAG-powered applications use hybrid retrieval (BM25 + vector search) to find relevant documents from a user's knowledge base before generating answers with an LLM.

## Review questions

**1. Why does b win?**

Two contributions of 1/62 exceed a single contribution of 1/61.

**2. What if the two indexes use different IDs?**

Map both to a canonical document identity before fusion or shared evidence will split.

## Useful Links

- [Faiss -- A Library for Efficient Similarity Search (Meta AI)](https://github.com/facebookresearch/faiss)
- [Pinecone -- Vector Database Documentation](https://docs.pinecone.io/)
- [Elasticsearch -- Dense Vector and kNN Search](https://www.elastic.co/guide/en/elasticsearch/reference/current/knn-search.html)
- [Sentence-Transformers -- Semantic Search (Hugging Face)](https://www.sbert.net/)
- [Reciprocal Rank Fusion -- Cormack, Clarke, Buettcher (SIGIR 2009)](https://dl.acm.org/doi/10.1145/1571941.1572114)
