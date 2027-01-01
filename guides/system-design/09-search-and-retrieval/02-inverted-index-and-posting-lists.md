# Inverted Index and Posting Lists

> **TLDR:** An inverted index is the core data structure of full-text search, mapping each unique term to a posting list of document IDs that contain that term -- enabling fast retrieval through set intersection (AND) and union (OR) operations on sorted lists.

## Description

An inverted index is the core data structure that makes full-text search possible. It reverses the natural document-to-term relationship: instead of storing "document D contains terms [t1, t2, t3]," it stores "term t1 appears in documents [D1, D5, D9]." This inversion enables the fundamental search operation -- given a query term, immediately find all documents containing that term -- without scanning every document in the collection.

The structure consists of two parts: a term dictionary and posting lists. The term dictionary is a sorted list (or hash map) of all unique terms in the corpus, typically stored as a trie, FST (finite state transducer), or sorted array for efficient lookup. Each entry in the dictionary points to a posting list -- a sorted list of document IDs (and optionally additional data like term frequencies, positions, and payloads) for all documents containing that term. The posting list is the workhorse of the inverted index: intersecting two posting lists answers AND queries, taking their union answers OR queries, and subtracting one from another answers NOT queries.

Building an inverted index requires a text analysis pipeline. Each document is tokenized (split into individual terms), and each term is normalized through lowercasing, stemming (reducing words to their root form, e.g., "running" -> "run"), and optionally lemmatization (using linguistic knowledge to reduce to dictionary form). The normalized terms are then added to the index. This analysis pipeline must be applied identically to both documents (at index time) and queries (at search time) to ensure matches -- if the index stems "running" to "run" but the query does not, the match will fail.

For large corpora that do not fit in memory, index construction uses blocked sort-based indexing (BSBI) or single-pass in-memory indexing (SPIMI). These algorithms process documents in batches, build partial inverted indexes in memory, flush them to disk as sorted runs, and then merge the sorted runs into a final index. This is essentially the same approach used in LSM-tree storage engines -- an interesting convergence of database and IR engineering.

Posting list compression is critical for both storage efficiency and query performance. Raw posting lists of 32-bit document IDs waste space because consecutive document IDs in a sorted list are often close together. Delta encoding (storing the difference between consecutive IDs rather than absolute values) produces small numbers, which are then compressed using variable-byte encoding, PForDelta, or Simple-9. Good compression can reduce posting list size by 4-8x while maintaining fast decompression speeds, which actually improves query performance by reducing I/O.

## Types / Categories

- **Basic inverted index**: Stores only document IDs per term. Supports boolean retrieval (which documents contain this term?) but not ranking or phrase queries.
- **Frequency-augmented index**: Stores document IDs and term frequencies (how many times the term appears in each document). Enables TF-IDF and BM25 scoring.
- **Positional index**: Stores document IDs, term frequencies, and the exact positions of each term occurrence within the document. Enables phrase queries ("New York") and proximity searches. Significantly larger than basic indexes.
- **Field-level index**: Maintains separate inverted indexes (or sub-indexes) for different document fields (title, body, tags, URL). Enables field-boosted scoring and field-specific queries.
- **Skip-list augmented index**: Adds skip pointers to posting lists, enabling faster intersection by skipping over large blocks of non-matching IDs. Particularly useful for intersecting lists of very different sizes.

## Key Concepts

- **Inverted index structure**: A dictionary of terms where each entry points to a posting list. The posting list stores document IDs (and optionally term frequencies, positions, and payloads) for documents containing that term. This structure enables sub-second search over billions of documents.

- **Posting list**: A sorted list of document IDs (often delta-encoded and compressed) that enables fast intersection (AND queries) and union (OR queries) using merge algorithms. The posting list is the fundamental unit of retrieval -- all search operations ultimately reduce to operations on posting lists.

- **Term normalization**: Before indexing, terms undergo lowercasing, stemming (e.g., "running" -> "run"), and possibly lemmatization to match different surface forms of the same concept. The same normalization must be applied to queries at search time to ensure matches.

- **Positional index**: Storing term positions within each document enables phrase queries ("New York") and proximity searches ("near" operator). The cost is significantly larger posting lists -- a positional index can be 2-4x larger than a frequency-only index.

- **Index construction**: For large corpora, in-memory indexing of batches followed by on-disk merge (BSBI or SPIMI algorithms) handles datasets larger than available RAM. This is the same merge-sort approach used by LSM-tree storage engines.

- **Compression**: Posting lists use variable-byte encoding, PForDelta, or Simple-9 compression to reduce disk and memory footprint while maintaining fast decompression during query evaluation. Good compression improves both storage efficiency and query speed (by reducing I/O).

## Diagram

Documents are analyzed into terms, each term in the dictionary points to a sorted posting list, and an AND query intersects the lists for its terms.

```mermaid
flowchart LR
    D1["Doc 1: the quick fox"] --> A["Analyzer: lowercase, stem"]
    D2["Doc 2: quick brown dog"] --> A
    D3["Doc 3: lazy dog"] --> A
    A --> T1["Term: quick"]
    A --> T2["Term: dog"]
    A --> T3["Term: fox"]
    T1 --> P1["Postings: 1, 2"]
    T2 --> P2["Postings: 2, 3"]
    T3 --> P3["Postings: 1"]
    P1 --> I{"AND: merge intersect"}
    P2 --> I
    I --> R["Result: doc 2"]
```

## Sample Code

This builds a small inverted index, compresses a posting list with delta plus variable-byte encoding, and answers an AND query with a two-pointer merge.

```python
from collections import defaultdict

def analyze(text):
    return [t.lower().rstrip("s") for t in text.split()]  # toy stemmer: drop plural "s"

def build_index(docs):
    index = defaultdict(list)           # term -> sorted list of doc ids
    for doc_id in sorted(docs):         # ascending ids keep every list sorted
        for term in set(analyze(docs[doc_id])):
            index[term].append(doc_id)
    return index

def delta_encode(postings):
    prev, gaps = 0, []
    for doc_id in postings:             # [3, 7, 9, 20] -> [3, 4, 2, 11]
        gaps.append(doc_id - prev)
        prev = doc_id
    return gaps

def varint(n):
    out = bytearray()
    while n >= 128:
        out.append((n & 0x7F) | 0x80)   # high bit means "more bytes follow"
        n >>= 7
    out.append(n)
    return bytes(out)

def intersect(a, b):
    i = j = 0
    out = []
    while i < len(a) and j < len(b):    # O(n + m) merge of two sorted lists
        if a[i] == b[j]:
            out.append(a[i]); i += 1; j += 1
        elif a[i] < b[j]:
            i += 1
        else:
            j += 1
    return out

docs = {1: "distributed systems", 2: "distributed databases", 3: "operating systems"}
idx = build_index(docs)
print(intersect(idx["distributed"], idx["system"]))            # AND query -> [1]
print(b"".join(varint(g) for g in delta_encode([3, 7, 9, 2000])).hex())
```

## Distinguish a phrase from a conjunction

Document IDs alone establish co-occurrence. To find a phrase, check whether one position in the second list is exactly one beyond a position in the first. Keep tokenization consistent between index and query.

```python
red = {1: [2, 7], 2: [5]}
fox = {1: [8], 2: [3]}
for doc in sorted(red.keys() & fox.keys()):
    print(doc, any(p + 1 in fox[doc] for p in red[doc]))
```

```text
1 True
2 False
```

## Common Interview Questions

- What is an inverted index, and how does it differ from a forward index?
- How does posting list intersection work for AND queries? What is its time complexity?
- Why is term normalization important, and what happens if the index and query use different normalization?
- Explain how phrase queries work with a positional index.
- How do you build an inverted index that does not fit in memory?

## Real-World Examples

- **Apache Lucene**: The most widely used inverted index implementation, powering Elasticsearch and Solr. Lucene uses an FST (finite state transducer) for the term dictionary and block-compressed posting lists with skip pointers. It supports positional indexes, per-field analyzers, and real-time indexing.
- **Google Search**: Uses a massively distributed inverted index that spans thousands of servers. The index is sharded by document (each shard contains a complete inverted index for a subset of the web) and replicated for availability. Google's index covers hundreds of billions of web pages.
- **GitHub Code Search**: Built a custom inverted index (using trigrams as index terms) to enable fast code search across hundreds of millions of repositories. The trigram approach allows substring matching without requiring exact word boundaries.

## Review questions

**1. Why keep every occurrence of red?**

Its first occurrence in document one fails but its second forms the phrase.

**2. What does the extra capability cost?**

Position lists occupy more index bytes and require additional decoding during phrase evaluation.

## Useful Links

- [Introduction to Information Retrieval -- Index Construction (Stanford)](https://nlp.stanford.edu/IR-book/html/htmledition/index-construction-1.html)
- [Apache Lucene -- Index File Formats](https://lucene.apache.org/core/9_0_0/core/org/apache/lucene/codecs/lucene90/package-summary.html)
- [Inverted Index -- Wikipedia](https://en.wikipedia.org/wiki/Inverted_index)
- [Elasticsearch -- Anatomy of an Analyzer](https://www.elastic.co/guide/en/elasticsearch/reference/current/analyzer-anatomy.html)
- [Fast Searching with Posting List Compression (WSDM Tutorial)](https://dl.acm.org/doi/10.1145/3289600.3291376)
