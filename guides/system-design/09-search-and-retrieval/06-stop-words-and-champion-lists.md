# Stop Words and Champion Lists

> **TLDR:** Stop words are extremely common terms (like "the," "is," "and") that can be filtered to reduce index size and speed up queries, while champion lists precompute the top-scoring documents for each term to enable fast retrieval by skipping low-scoring postings.

## Description

Stop words and champion lists are two important optimization techniques in search engine design that reduce the cost of query evaluation without significantly impacting relevance. Stop words are extremely common terms that add little retrieval value and can be filtered to reduce index size and query processing time. Champion lists precompute the highest-scoring documents for each term, allowing the search engine to skip low-scoring entries and return results faster.

Stop words are terms that appear in a very large proportion of documents and carry little discriminative information. Words like "the," "is," "and," "of," "to," and "in" appear in virtually every English document and do not help distinguish relevant documents from irrelevant ones. Their posting lists are enormous (sometimes spanning the entire document collection), which makes them expensive to process during query evaluation. Removing stop words from the index reduces its size by roughly 25-30% and eliminates the largest posting lists, dramatically speeding up AND queries that would otherwise intersect a massive stop-word posting list with smaller, more informative lists.

However, stop word removal is not without risks. Removing stop words can break phrase queries like "to be or not to be" (where every word is a stop word), named entity recognition for names like "The Who" or "Let It Be," and queries where stop words carry meaning like "flights to London" (where "to" indicates direction). Modern search engines take a more nuanced approach: they index stop words (so phrase queries and exact matches still work) but give them very low or zero IDF weight in scoring. Some engines dynamically determine stop words based on corpus-specific document frequency thresholds rather than using a static list.

Champion lists (also called top-k lists or fancy lists) take a different approach to query optimization. For each term in the index, a precomputed list of the r highest-scoring documents (by a combination of static quality score like PageRank and the term's TF-IDF weight) is stored alongside the full posting list. During query evaluation, the engine first retrieves candidates using only the champion lists -- which are small and fast to process. If enough high-quality results are found in this first pass, the full posting lists are never consulted. Only for queries with insufficient champion-list results does the engine fall back to the complete index. This two-pass approach dramatically reduces average query latency.

Related optimizations include "fancy hits" (maintaining separate posting lists for title matches, anchor text matches, and body matches, and prioritizing higher-value hit types) and static index pruning (permanently removing low-quality entries from the index to reduce its size). These techniques work together in production search engines to keep query latency low while maintaining acceptable result quality.

## When to Use / When to Avoid

- **Use stop word filtering** when query latency is a concern and the largest posting lists are dominated by uninformative terms.
- **Use champion lists** when the index is very large and most queries can be satisfied by a small number of high-quality documents.
- **Avoid removing stop words** from the index entirely if you need to support phrase queries or exact-match searches.
- **Avoid champion lists** if the corpus changes rapidly and precomputed lists become stale, or if most queries are highly specific (long-tail) and do not benefit from champion-list shortcuts.
- **Prefer dynamic stop word detection** (based on document frequency thresholds) over static lists for domain-specific corpora where the common terms differ from standard English.

## Key Concepts

- **Stop word removal**: Filtering out high-frequency, low-information terms reduces inverted index size by 25-30% and speeds up query evaluation by eliminating the largest posting lists. The tradeoff is potential loss of phrase query accuracy and exact-match capability for stopped terms.

- **Dynamic stop words**: Rather than a static list, some systems dynamically treat terms with document frequency above a threshold as stop words, adapting to corpus characteristics. This is more robust for domain-specific corpora (e.g., medical, legal) where the common terms differ from standard English.

- **Risks of stop word removal**: Removing stop words can break phrase queries ("to be or not to be") and named entity recognition ("The Who", "Let It Be"). Modern engines often index them but skip them in scoring or give them near-zero IDF weight, getting the performance benefit without losing match capability.

- **Champion lists**: For each term, a precomputed list of the top-r highest-scoring documents (by static quality + term weight) is stored alongside the full posting list. This enables fast retrieval by searching only the champion lists first, falling back to the full index only when necessary.

- **Two-pass retrieval with champions**: The first pass retrieves candidates using only champion lists (fast, small posting lists). A second pass on the full index runs only if insufficient results are found. This reduces average query latency significantly for popular queries.

- **Fancy hits and index pruning**: Related optimizations include storing separate posting lists for title hits vs. body hits (fancy hits), allowing prioritized retrieval from high-value fields. Static index pruning permanently removes low-quality entries to reduce index size.

## Diagram

Queries first consult small precomputed champion lists and fall back to the full posting lists only when the champions yield too few results.

```mermaid
flowchart TD
    Q["Query terms"] --> SW{"Document frequency above threshold?"}
    SW -->|"yes: stop word"| Skip["Skip in scoring, keep in index"]
    SW -->|"no"| Champ["Pass 1: champion lists (top r per term)"]
    Champ --> Enough{"At least k results?"}
    Enough -->|"yes"| Out["Return top k"]
    Enough -->|"no"| Full["Pass 2: full posting lists"]
    Full --> Out
    Skip --> Champ
```

## Sample Code

Dynamic stop-word detection by document-frequency threshold plus a two-pass search that tries champion lists before the full postings.

```python
import heapq
from collections import defaultdict

def find_stop_words(index, n_docs, max_df_ratio=0.5):
    # Corpus-specific stop words: terms present in more than half of all documents
    return {t for t, post in index.items() if len(post) / n_docs > max_df_ratio}

def build_champions(index, r):
    # index: term -> {doc_id: weight}; keep only the r best docs per term
    return {t: dict(heapq.nlargest(r, post.items(), key=lambda kv: kv[1]))
            for t, post in index.items()}

def score(postings, terms, static_quality):
    scores = defaultdict(float)
    for t in terms:
        for doc_id, w in postings.get(t, {}).items():
            scores[doc_id] += w + static_quality.get(doc_id, 0.0)  # tf-idf weight + e.g. PageRank
    return scores

def search(query, index, champions, static_quality, stop_words, k=3):
    terms = [t for t in query.lower().split() if t not in stop_words]
    scores = score(champions, terms, static_quality)       # pass 1: small champion lists
    if len(scores) < k:                                    # too few hits -> fall back
        scores = score(index, terms, static_quality)       # pass 2: full posting lists
    return heapq.nlargest(k, scores, key=scores.get)

index = {
    "the":   {1: 0.01, 2: 0.01, 3: 0.01, 4: 0.01},
    "redis": {1: 2.0, 3: 1.2, 4: 0.3},
    "cache": {1: 1.0, 2: 1.5, 4: 0.4},
}
stop = find_stop_words(index, n_docs=4)                    # {"the"}
champs = build_champions(index, r=2)
print(search("the redis cache", index, champs, {1: 0.5}, stop))
```

## Find a candidate missed by two short lists

Keep only the highest scoring document per term. A document that ranks second for both terms can still have the best combined score. Compute both results for a two-term query.

```python
a = {"x": 9, "y": 8}
b = {"z": 9, "y": 8}
print(max(a, key=a.get), max(b, key=b.get))
print(max(sorted(set(a).union(b)), key=lambda d: a.get(d, 0) + b.get(d, 0)))
```

```text
x z
y
```

## Common Interview Questions

- What are stop words, and why might you want to remove them from a search index?
- What are the risks of stop word removal, and how do modern search engines mitigate them?
- Explain champion lists and how they optimize query evaluation.
- How would you implement a two-pass retrieval strategy using champion lists?
- What is the difference between static and dynamic stop word lists?

## Real-World Examples

- **Google Search**: Uses a combination of stop word handling, tiered indexing, and champion-list-like optimizations to serve queries in milliseconds across an index of hundreds of billions of pages. Terms like "the" and "is" are indexed but given minimal weight, preserving phrase query capability while avoiding performance degradation.
- **Elasticsearch**: Provides a configurable stop token filter that can remove stop words during analysis. By default, Elasticsearch indexes all terms (including stop words) and relies on BM25's IDF component to naturally downweight common terms. Users can add custom stop word lists for domain-specific corpora.
- **Apache Lucene**: Implements stop word filtering as an optional analyzer component and supports champion-list-like optimizations through its impact-sorted posting lists, where high-scoring entries are stored first in each posting list for fast early termination.

## Review questions

**1. Why does y disappear?**

Neither term puts it first individually, yet its combined score is sixteen.

**2. Why preserve common terms for phrase search?**

Removing a common word can erase a distinguishing part of a title or phrase. Retain positional evidence where needed.

## Useful Links

- [Introduction to Information Retrieval -- Dropping Common Terms (Stanford)](https://nlp.stanford.edu/IR-book/html/htmledition/dropping-common-terms-stop-words-1.html)
- [Introduction to Information Retrieval -- Champion Lists (Stanford)](https://nlp.stanford.edu/IR-book/html/htmledition/champion-lists-1.html)
- [Stop Words -- Wikipedia](https://en.wikipedia.org/wiki/Stop_word)
- [Elasticsearch -- Stop Token Filter](https://www.elastic.co/guide/en/elasticsearch/reference/current/analysis-stop-tokenfilter.html)
- [Lucene -- Index Pruning and Top-k Optimization](https://lucene.apache.org/core/)
