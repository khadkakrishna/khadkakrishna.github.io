# Information Retrieval System Design

> **TLDR:** Information retrieval (IR) is the science and engineering of finding relevant documents from a large collection in response to a user query, involving an indexing pipeline, query processing layer, and ranking engine that together balance precision, recall, and latency.

## Description

Information retrieval (IR) is the science and engineering of finding relevant documents from a large collection in response to a user query. It underpins nearly every search feature users interact with -- from web search engines (Google, Bing) to e-commerce product search (Amazon, Shopify), enterprise search (Confluence, Slack), and content discovery (Netflix, Spotify). Designing an effective IR system requires deep understanding of indexing, query processing, ranking, and evaluation.

The core architecture of an IR system consists of three main components. The indexing pipeline ingests documents (web pages, product listings, emails, code files), processes them through tokenization, normalization (lowercasing, stemming, lemmatization), and analysis, and stores the results in an inverted index that maps each term to the list of documents containing it. The query processing layer takes a raw user query, applies the same normalization, performs spell correction and query expansion, and transforms it into a structured query that can be efficiently matched against the index. The ranking engine scores and orders the retrieved documents by relevance using statistical models (TF-IDF, BM25), machine learning models (learning-to-rank), or neural re-rankers.

Modern IR systems use a multi-stage retrieval architecture to balance quality and speed. The first stage is a fast candidate retrieval step that uses the inverted index (and increasingly, vector similarity search) to identify a broad set of potentially relevant documents -- perhaps 1,000 candidates from a corpus of billions. Successive stages apply increasingly expensive ranking models to refine the order. A second stage might use a feature-based learning-to-rank model (LambdaMART) with dozens of features. A final stage might use a neural cross-encoder that jointly processes the query and each candidate document for maximum relevance accuracy. Each stage trades computation for quality, and the funnel shape ensures that the expensive models only process a manageable number of candidates.

The precision-versus-recall tradeoff is central to IR system design. High precision means few irrelevant results in the top positions (users see mostly relevant results). High recall means few relevant documents are missed (the system finds everything that is relevant). These goals often conflict: aggressive filtering improves precision but hurts recall, while broader matching improves recall but degrades precision. The right balance depends on the use case -- web search prioritizes precision (users want the best results on the first page), while legal or medical search prioritizes recall (missing a relevant document can have serious consequences).

Evaluation is what closes the loop. Without rigorous measurement, changes to indexing, ranking, or query processing might improve some queries while degrading others. Offline metrics (precision@k, recall@k, nDCG, MRR) computed on labeled test sets provide controlled measurement. Online metrics (click-through rate, dwell time, query abandonment rate) measured through A/B tests capture real user satisfaction. Both are essential for a complete picture of search quality.

## Types / Categories

- **Web search engines**: Crawl and index the entire web, using link analysis (PageRank), content analysis, and user behavior signals. Examples: Google, Bing.
- **E-commerce/product search**: Search over structured product catalogs with faceted navigation, filters, and business-intent-aware ranking. Examples: Amazon, Shopify, eBay.
- **Enterprise/workplace search**: Search across multiple internal data sources (documents, emails, Slack messages, code) with access control and personalization. Examples: Google Workspace, Elasticsearch-based solutions.
- **Vertical/domain-specific search**: Specialized search for specific content types (images, videos, academic papers, code). Examples: Google Scholar, GitHub code search, Pinterest visual search.
- **Conversational/RAG search**: Retrieval-augmented generation systems that retrieve relevant documents and feed them to an LLM to generate synthesized answers. Examples: Perplexity, ChatGPT with browsing, enterprise RAG systems.

## Key Concepts

- **Indexing pipeline**: Documents are crawled or ingested, tokenized, normalized (lowercasing, stemming, lemmatization), and stored in an inverted index that maps terms to the documents containing them. The indexing pipeline determines what the search engine can find -- if a document is not properly indexed, it cannot be retrieved.

- **Query processing**: User queries are parsed, expanded (synonyms, spell correction), and transformed into a structured representation that can be efficiently matched against the index. Query processing is often the single biggest lever for improving search relevance.

- **Ranking**: Retrieved documents are scored and ordered by relevance using statistical models (TF-IDF, BM25), learning-to-rank models (LambdaMART), or neural re-rankers (BERT-based cross-encoders). The ranking model determines the quality of the results the user sees.

- **Precision vs. recall tradeoff**: High precision means few irrelevant results in the top positions; high recall means few relevant documents are missed. Tuning this balance depends on the use case and has direct impact on user satisfaction.

- **Multi-stage retrieval**: A fast first stage (inverted index lookup) retrieves a candidate set, then successively more expensive stages (feature-based re-ranking, neural scoring) refine the order. This funnel architecture makes it practical to use expensive models without scanning the entire corpus.

- **Evaluation metrics**: Metrics like Mean Reciprocal Rank (MRR), Normalized Discounted Cumulative Gain (nDCG), precision@k, and recall@k quantify search quality and enable data-driven improvement of the ranking system.

## Diagram

The indexing pipeline builds the inverted index offline, while each query is normalized, retrieved as a broad candidate set, and narrowed by progressively more expensive rankers.

```mermaid
flowchart LR
    Docs["Documents (web, products, emails)"] --> Analyze["Tokenize and normalize"]
    Analyze --> Index[("Inverted index")]
    Q["User query"] --> QP["Query processing: spell fix, expansion"]
    QP --> S1["Stage 1: index lookup, about 1000 candidates"]
    Index --> S1
    S1 --> S2["Stage 2: learning-to-rank, top 100"]
    S2 --> S3["Stage 3: neural cross-encoder, top 10"]
    S3 --> Res["Ranked results"]
    Res --> Eval["Evaluation: nDCG, MRR, CTR"]
    Eval -.->|"tune"| QP
    Eval -.->|"tune"| S2
```

## Sample Code

A tiny multi-stage retriever: a cheap inverted-index lookup produces candidates, then a costlier scorer (with a phrase bonus) re-ranks only that shortlist.

```python
from collections import defaultdict

DOCS = {
    1: "distributed systems design patterns",
    2: "systems programming in rust",
    3: "design of distributed databases and distributed systems",
    4: "cooking pasta at home",
}

def tokenize(text):
    return text.lower().split()  # index time and query time must use the same analysis

index = defaultdict(set)  # term -> set of doc ids (the inverted index)
for doc_id, text in DOCS.items():
    for term in tokenize(text):
        index[term].add(doc_id)

def stage1_candidates(query, limit=1000):
    # Cheap, recall-oriented: any doc matching at least one term, ranked by overlap count
    counts = defaultdict(int)
    for term in set(tokenize(query)):
        for doc_id in index.get(term, ()):
            counts[doc_id] += 1
    ranked = sorted(counts, key=lambda d: -counts[d])
    return ranked[:limit]

def stage2_rerank(query, candidates, k=3):
    # Expensive, precision-oriented: only runs on the shortlist
    q_terms = tokenize(query)
    def score(doc_id):
        words = tokenize(DOCS[doc_id])
        tf = sum(words.count(t) for t in q_terms)
        phrase_bonus = 5 if query.lower() in DOCS[doc_id] else 0  # exact phrase match
        return tf + phrase_bonus
    return sorted(candidates, key=score, reverse=True)[:k]

query = "distributed systems"
candidates = stage1_candidates(query)
print(candidates, "->", stage2_rerank(query, candidates))
```

## Measure the candidate ceiling

A reranker can reorder only the candidates it receives. Intersect judged relevant IDs with the first-stage result before trying a more expensive model. Assume complete judgments for this query.

```python
relevant = {1, 4, 7, 9}
for candidates in [[1, 2, 3], [1, 2, 3, 4, 7]]:
    print(len(relevant.intersection(candidates)) / len(relevant))
```

```text
0.25
0.75
```

## Common Interview Questions

- Design a search system for an e-commerce platform. What are the key components?
- Explain the multi-stage retrieval architecture. Why is it necessary?
- What is the difference between precision and recall, and when would you prioritize one over the other?
- How would you evaluate whether a change to the ranking model improved search quality?
- What is an inverted index, and how does it enable fast full-text search?

## Real-World Examples

- **Google Search**: The most sophisticated IR system ever built, combining a massive web crawler, multi-tiered inverted index, PageRank for authority, BERT/MUM for semantic understanding, and extensive A/B testing for quality measurement. Processes over 8.5 billion queries per day.
- **Amazon Product Search**: Combines keyword-based retrieval with structured filters (price, brand, category), behavioral signals (purchase history, click patterns), and business rules (sponsored products, Prime eligibility). The ranking model optimizes for purchase likelihood, not just relevance.
- **Elasticsearch/Lucene ecosystem**: The most widely deployed open-source IR infrastructure. Elasticsearch provides distributed indexing, BM25 ranking, and aggregation capabilities used by thousands of companies for application search, log analytics, and enterprise search.

## Review questions

**1. Can either list reach full recall?**

No. Document nine is absent from both lists.

**2. Why avoid returning every candidate?**

Scoring more documents increases compute and tail latency. Measure recall gains against that budget.

## Useful Links

- [Introduction to Information Retrieval -- Manning, Raghavan, Schutze (Stanford)](https://nlp.stanford.edu/IR-book/)
- [Elasticsearch -- The Definitive Guide](https://www.elastic.co/guide/en/elasticsearch/reference/current/index.html)
- [Information Retrieval -- Wikipedia](https://en.wikipedia.org/wiki/Information_retrieval)
- [Google Research -- How Search Works](https://www.google.com/search/howsearchworks/)
- [Apache Lucene Documentation](https://lucene.apache.org/core/)
