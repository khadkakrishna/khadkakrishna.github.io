# TF-IDF Relevance Scoring

> **TLDR:** TF-IDF (Term Frequency-Inverse Document Frequency) measures how important a word is to a document within a collection -- terms that appear frequently in a document but rarely across the corpus receive the highest scores, capturing the intuition that distinctive, content-specific terms are the most relevant.

## Description

TF-IDF (Term Frequency -- Inverse Document Frequency) is a numerical statistic that measures how important a word is to a document within a collection. It is the foundational relevance scoring model in information retrieval and the conceptual basis for understanding more sophisticated models like BM25. The core insight is simple yet powerful: a term is important to a document if it appears frequently in that document (high TF) but rarely across the entire corpus (high IDF). This captures the intuition that distinctive, content-specific terms are more relevant than common, corpus-wide terms.

Term Frequency (TF) measures how often a term appears in a particular document. A document about "machine learning" that mentions "gradient" 20 times is likely more focused on gradients than a document that mentions it once. However, raw term frequency has a problem: a term appearing 20 times is not 20 times more relevant than a term appearing once. Diminishing returns apply. This is why TF is typically dampened using a logarithmic function: `log(1 + tf)`. This sublinear scaling means the first occurrence of a term matters the most, and additional occurrences contribute progressively less.

Inverse Document Frequency (IDF) measures how rare a term is across the entire corpus. Common terms like "the," "is," and "and" appear in virtually every document and carry little discriminative value -- they do not help distinguish one document from another. Rare terms like "mitochondria" or "kubernetes" appear in relatively few documents and carry much more information. IDF is computed as `log(N / df)`, where N is the total number of documents and df is the number of documents containing the term. Terms appearing in all documents get an IDF near zero; terms appearing in few documents get a high IDF.

The TF-IDF score for a term in a document is simply the product of TF and IDF. A query's relevance score for a document is the sum of TF-IDF scores across all query terms. This gives the highest scores to documents that contain many of the query terms, especially the rare and distinctive ones. The Vector Space Model extends this by representing both documents and queries as vectors in a high-dimensional term space (one dimension per unique term), with TF-IDF weights as coordinates. Relevance is then measured as the cosine similarity between the query vector and each document vector.

Document-length normalization is an important refinement. Longer documents naturally have higher term frequencies simply because they contain more text. Without normalization, long documents would systematically outscore short documents regardless of actual relevance. Cosine normalization divides the TF-IDF vector by its magnitude, and pivoted length normalization provides a more tunable approach. BM25 replaces TF-IDF with a formulation that handles document length normalization more elegantly.

## Types / Categories

- **Raw TF-IDF**: TF is the raw count, IDF is `log(N/df)`. Simple but sensitive to document length and extreme term frequencies.
- **Log-normalized TF-IDF**: TF uses `log(1 + tf)` to dampen frequency effects. The most common variant in textbooks and basic implementations.
- **Double normalization TF-IDF**: TF is normalized to `0.5 + 0.5 * (tf / max_tf)`, where max_tf is the highest frequency of any term in the document. Bounds TF between 0.5 and 1.0.
- **Cosine-normalized TF-IDF (Vector Space Model)**: Document vectors are L2-normalized, and similarity is computed via dot product (equivalent to cosine similarity). Standard approach for document similarity and clustering.
- **BM25 (probabilistic extension)**: Adds term frequency saturation and explicit document-length normalization parameters. Replaces TF-IDF as the standard scoring model in production search engines.

## Key Concepts

- **Term Frequency (TF)**: The number of times a term appears in a document, often normalized (e.g., `log(1 + tf)`) to dampen the effect of very high-frequency terms. Raw frequency exaggerates the importance of terms that are repeated many times, so logarithmic scaling provides a more balanced signal.

- **Inverse Document Frequency (IDF)**: `log(N / df)`, where N is the total number of documents and df is the number of documents containing the term. Rare terms get higher IDF scores because they carry more discriminative information. Common terms get low IDF scores because they do not help distinguish documents.

- **TF-IDF score**: The product of TF and IDF for a term in a document. A query's relevance score is the sum of TF-IDF scores across all query terms. This gives the highest scores to documents that contain many distinctive query terms.

- **Document-length normalization**: Longer documents naturally have higher term frequencies. Normalizing by document length (cosine normalization or pivoted length normalization) prevents systematic bias toward longer documents. This is one of the key areas where BM25 improves over basic TF-IDF.

- **Vector space model**: Documents and queries are represented as TF-IDF weight vectors in a high-dimensional term space. Relevance is measured by cosine similarity between the query and document vectors. This geometric interpretation is powerful for understanding document similarity, clustering, and nearest-neighbor retrieval.

- **Limitations**: TF-IDF treats terms as independent (bag-of-words), ignores word order and semantics, and does not account for term proximity or query-specific context. It cannot capture synonyms ("car" vs. "automobile") or semantic relationships. These limitations motivate BM25, learning-to-rank, and vector search approaches.

## Diagram

TF-IDF combines a dampened in-document term count with a corpus-wide rarity weight, and the Vector Space Model compares the resulting query and document vectors by cosine similarity.

```mermaid
flowchart LR
    Corpus["Corpus of N documents"] --> DF["Document frequency df per term"]
    DF --> IDF["IDF = log of N over df"]
    Doc["Document text"] --> TF["TF = log of 1 plus count"]
    TF --> W["Weight = TF times IDF"]
    IDF --> W
    W --> DV["Document vector (L2 normalized)"]
    Query["Query text"] --> QV["Query vector"]
    DV --> Cos["Cosine similarity"]
    QV --> Cos
    Cos --> Rank["Ranked documents"]
```

## Sample Code

A from-scratch TF-IDF vector space model using log-dampened TF, `log(N/df)` IDF and cosine similarity.

```python
import math
from collections import Counter

DOCS = [
    "kubernetes schedules containers across a cluster",
    "the cluster of servers runs the database",
    "the cat sat on the mat",
]
tokenized = [d.split() for d in DOCS]
N = len(DOCS)
df = Counter(t for doc in tokenized for t in set(doc))      # in how many docs does each term occur?

def idf(term):
    return math.log(N / df[term]) if df[term] else 0.0      # unseen terms contribute nothing

def vectorize(tokens):
    tf = Counter(tokens)
    vec = {t: math.log(1 + c) * idf(t) for t, c in tf.items()}   # dampened TF x IDF
    norm = math.sqrt(sum(w * w for w in vec.values())) or 1.0     # cosine (L2) length normalization
    return {t: w / norm for t, w in vec.items()}

def cosine(a, b):
    return sum(w * b.get(t, 0.0) for t, w in a.items())     # vectors are already unit length

doc_vecs = [vectorize(t) for t in tokenized]
query_vec = vectorize("kubernetes cluster".split())
ranked = sorted(range(N), key=lambda i: cosine(query_vec, doc_vecs[i]), reverse=True)
for i in ranked:
    print(round(cosine(query_vec, doc_vecs[i]), 3), DOCS[i])
```

## Separate rarity from repetition

Compare one occurrence of a rare term with five of a frequent term in equally long documents. This variant uses raw term counts and natural log inverse document frequency without smoothing.

```python
from math import log
for count, docs in [(1, 10), (5, 900), (1, 1000)]:
    print(round(count * log(1000 / docs), 3))
```

```text
4.605
0.527
0.0
```

## Common Interview Questions

- Explain TF-IDF in simple terms. What does each component measure?
- Why is IDF necessary? What happens if you use only term frequency for scoring?
- How does document-length normalization affect TF-IDF scoring?
- What are the limitations of TF-IDF, and how does BM25 address them?
- How would you use TF-IDF for document similarity or clustering?

## Real-World Examples

- **Elasticsearch (pre-v5)**: Used TF-IDF as its default similarity model before switching to BM25 in version 5.0. Understanding TF-IDF remains essential because BM25 is a refinement of the same core ideas.
- **scikit-learn TfidfVectorizer**: Widely used in machine learning pipelines for text feature extraction. TF-IDF vectors are used as input features for text classification, clustering, and similarity search in countless NLP applications.
- **Apache Solr**: Supported TF-IDF as a pluggable similarity model alongside BM25, DFR (Divergence From Randomness), and other models. The TF-IDF implementation in Solr demonstrates how the theoretical model translates to production code.

## Review questions

**1. Why does the final term contribute zero?**

Its document frequency equals the collection size, so the logarithm is zero.

**2. What if an unseen term has frequency zero?**

Skip out-of-vocabulary terms or adopt an explicitly smoothed formula. Never divide by zero.

## Useful Links

- [Introduction to Information Retrieval -- TF-IDF Weighting (Stanford)](https://nlp.stanford.edu/IR-book/html/htmledition/tf-idf-weighting-1.html)
- [TF-IDF -- Wikipedia](https://en.wikipedia.org/wiki/Tf%E2%80%93idf)
- [Elasticsearch -- Relevance Scoring and TF-IDF](https://www.elastic.co/guide/en/elasticsearch/guide/current/scoring-theory.html)
- [A Mathematical Introduction to Information Retrieval (Salton & McGill)](https://dl.acm.org/doi/book/10.5555/576628)
- [scikit-learn -- TfidfVectorizer Documentation](https://scikit-learn.org/stable/modules/generated/sklearn.feature_extraction.text.TfidfVectorizer.html)
