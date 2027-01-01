# Boolean and Tiered Search

> **TLDR:** Boolean search evaluates queries as logical AND/OR/NOT expressions over posting lists, while tiered search organizes the index into quality tiers and searches higher tiers first for faster results -- together they form the basis for understanding more sophisticated ranking models.

## Description

Boolean search is the foundational retrieval model that evaluates queries as logical expressions (AND, OR, NOT) over the inverted index, returning the set of documents that satisfy the boolean formula. It is the simplest and most fundamental retrieval model -- all other retrieval approaches build on top of it. When a user searches for "distributed systems," the search engine intersects the posting lists for "distributed" and "systems" to find documents containing both terms. This is pure boolean AND retrieval.

The elegance of boolean search lies in its reduction to set operations on sorted lists. AND maps to set intersection (find document IDs present in both posting lists). OR maps to set union (find document IDs present in either list). NOT maps to set difference (exclude document IDs present in the negated list). These operations can be implemented efficiently using a two-pointer merge algorithm that runs in O(n + m) time, where n and m are the lengths of the two posting lists. For AND queries, a critical optimization is to evaluate the smallest posting lists first, which minimizes intermediate result sizes and dramatically reduces computation.

However, pure boolean search has a significant limitation: it returns unranked sets. A document either matches the boolean formula or it does not -- there is no notion of "more relevant" or "less relevant." This is why real search systems layer relevance scoring (TF-IDF, BM25) on top of boolean matching. The boolean model serves as a fast pre-filter that identifies candidate documents, and the scoring model ranks them by relevance. This two-phase approach (boolean retrieval + scoring) is the standard architecture in systems like Elasticsearch and Solr.

Tiered search extends boolean retrieval by organizing the inverted index into quality tiers. Documents are pre-assigned to tiers based on static quality signals like PageRank, domain authority, or the field where the term appears (title vs. body vs. anchor text). Tier 1 might contain only documents where the query terms appear in the title; tier 2 might contain documents where terms appear in headings; tier 3 might contain body-text matches. The search engine evaluates the query against tier 1 first. If enough high-quality results are found, the search stops (early termination). Only if insufficient results are found does the engine proceed to lower tiers. This optimization dramatically reduces average query latency for popular queries that have abundant high-quality matches.

Tiered search is particularly effective for web search engines where the quality distribution is highly skewed -- a small fraction of web pages account for the vast majority of relevant results. For less common queries (the long tail), all tiers may need to be searched, but these queries are also less latency-sensitive because they typically have fewer posting list entries to process.

## Types / Categories

- **Pure boolean retrieval**: Strict AND/OR/NOT with no ranking. Returns an unranked set of matching documents. Used in specialized systems like patent search and legal databases where exhaustive matching is required.
- **Extended boolean model**: Adds proximity operators (NEAR, ADJ), field-specific matching (title:query), and wildcard terms. Provides more expressive queries while maintaining boolean semantics.
- **Boolean with scoring overlay**: Boolean matching identifies candidates, then TF-IDF/BM25 scores rank them. This is how Lucene/Elasticsearch/Solr actually work -- the bool query selects documents, and the similarity model ranks them.
- **Tiered/quality-stratified index**: Documents are organized into tiers by quality. Higher tiers are searched first, with early termination if enough results are found. Used in web search for latency optimization.
- **Zone index**: A variant of tiered search where different document fields (title, abstract, body) are treated as separate zones with different weights. Similar to tiered search but with field-level granularity.

## Key Concepts

- **Boolean operators**: AND narrows results by intersecting posting lists; OR broadens them by taking the union; NOT excludes documents from a set. These map directly to efficient set operations on sorted posting lists and are the fundamental building blocks of all query evaluation.

- **Posting list intersection**: The core operation for AND queries. Two sorted posting lists are merged in linear time using a two-pointer algorithm, making conjunctive queries efficient. Skip pointers can further speed up intersection when lists are of very different sizes.

- **Query evaluation order**: Evaluating the smallest posting lists first minimizes intermediate result sizes, dramatically reducing computation for multi-term AND queries. This optimization can reduce query time by orders of magnitude for queries with both common and rare terms.

- **Tiered index**: Documents are pre-assigned to quality tiers based on static signals (PageRank, document authority, field type). Search begins in the top tier and only proceeds to lower tiers if insufficient results are found. This exploits the power-law distribution of document quality.

- **Early termination**: If enough high-scoring documents are found in the top tier, lower tiers are skipped entirely, reducing query latency for popular or well-matched queries. This is one of the most impactful latency optimizations in production search engines.

- **Limitations of boolean model**: Pure boolean search returns unranked sets (a document either matches or not). Real search systems layer relevance scoring (TF-IDF, BM25) on top of boolean matching to provide ranked results that prioritize the most relevant documents.

## Diagram

A tiered search runs boolean matching against the highest-quality tier first and only descends to lower tiers when too few results are found.

```mermaid
flowchart TD
    Q["Query: distributed AND systems"] --> T1["Tier 1: title matches"]
    T1 --> C1{"Enough results?"}
    C1 -->|"yes"| Done["Return top k (early termination)"]
    C1 -->|"no"| T2["Tier 2: heading matches"]
    T2 --> C2{"Enough results?"}
    C2 -->|"yes"| Done
    C2 -->|"no"| T3["Tier 3: body matches"]
    T3 --> Done
```

## Sample Code

Boolean AND, OR and NOT as sorted-list merges (smallest list first for AND), wrapped in a tiered search that stops as soon as it has k hits.

```python
def and_(a, b):
    i = j = 0
    out = []
    while i < len(a) and j < len(b):
        if a[i] == b[j]:
            out.append(a[i]); i += 1; j += 1
        elif a[i] < b[j]:
            i += 1
        else:
            j += 1
    return out

def or_(a, b):
    return sorted(set(a) | set(b))

def not_(a, b):
    banned = set(b)
    return [d for d in a if d not in banned]

def and_all(lists):
    lists = sorted(lists, key=len)          # evaluate the rarest term first: tiny intermediates
    result = lists[0]
    for other in lists[1:]:
        if not result:                      # short-circuit once nothing can match
            break
        result = and_(result, other)
    return result

def tiered_search(tiers, terms, k):
    """tiers: list of inverted indexes ordered from best quality to worst."""
    hits = []
    for tier in tiers:
        postings = [tier.get(t, []) for t in terms]
        hits = sorted(set(hits) | set(and_all(postings)))
        if len(hits) >= k:                  # early termination: skip lower tiers
            return hits[:k]
    return hits

title_tier = {"distributed": [2, 9], "systems": [2, 9, 14]}
body_tier = {"distributed": [2, 5, 9, 14, 20], "systems": [1, 2, 5, 14, 20]}
print(tiered_search([title_tier, body_tier], ["distributed", "systems"], k=2))   # [2, 9]
print(tiered_search([title_tier, body_tier], ["distributed", "systems"], k=4))   # falls to body tier
```

## Check a tier before stopping

Suppose two matches are required. The first tier has plenty of postings per term but only one document satisfies both. Stop on verified matches rather than the length of an individual posting list.

```python
found = set()
for a, b in [({1, 2}, {2, 3}), ({4, 5}, {5, 6})]:
    found.update(a & b)
    print(sorted(found))
    if len(found) >= 2:
        break
```

```text
[2]
[2, 5]
```

## Common Interview Questions

- How does boolean AND query evaluation work using posting lists?
- Why does query evaluation order matter for multi-term AND queries?
- What is tiered search, and how does it improve query latency?
- What are the limitations of pure boolean retrieval, and how do real search engines address them?
- How would you implement a search engine that supports AND, OR, and NOT queries?

## Real-World Examples

- **Elasticsearch/Lucene**: Uses a boolean query model as the foundation. The `bool` query DSL supports `must` (AND), `should` (OR), and `must_not` (NOT) clauses. Matching documents are then scored using BM25 and additional boosting factors.
- **Google Search**: Uses tiered indexing extensively. The "base" index contains the highest-quality pages (billions) that are searched first. The "supplemental" index contains lower-quality pages that are consulted only when the base index does not provide enough results.
- **LexisNexis/Westlaw (legal search)**: Legal search systems use boolean retrieval as a primary interface because lawyers need precise, exhaustive retrieval (high recall) and want explicit control over what is included and excluded. Boolean operators like NEAR and W/n (within n words) provide this precision.

## Review questions

**1. Can you stop after two for exact ranked top two?**

Only if unseen tiers cannot beat the current cutoff. Otherwise this is an approximation.

**2. Why keep Boolean constraints during fallback?**

A lower tier expands coverage. Dropping required terms would change the query.

## Useful Links

- [Introduction to Information Retrieval -- Boolean Retrieval (Stanford)](https://nlp.stanford.edu/IR-book/html/htmledition/boolean-retrieval-1.html)
- [Introduction to Information Retrieval -- Tiered Indexes (Stanford)](https://nlp.stanford.edu/IR-book/html/htmledition/tiered-indexes-1.html)
- [Elasticsearch -- Boolean Query DSL](https://www.elastic.co/guide/en/elasticsearch/reference/current/query-dsl-bool-query.html)
- [Apache Lucene -- BooleanQuery](https://lucene.apache.org/core/)
- [Boolean Model of Information Retrieval -- Wikipedia](https://en.wikipedia.org/wiki/Boolean_model_of_information_retrieval)
