# BM25 Production Ranking (Lucene)

> **TLDR:** BM25 (Best Matching 25) is the standard probabilistic ranking function in production search engines -- it improves on TF-IDF with term frequency saturation and configurable document-length normalization, and has been the default scoring model in Lucene/Elasticsearch since version 6.0.

## Description

BM25 (Best Matching 25) is the standard probabilistic ranking function used in production search engines, including Apache Lucene, Elasticsearch, and Solr. It improves on TF-IDF in two critical ways: term frequency saturation (diminishing returns for repeated terms) and configurable document-length normalization. BM25 has been the default relevance scoring model in Lucene since version 6.0, replacing TF-IDF, and it remains the backbone of first-stage retrieval in the vast majority of search systems today.

The key innovation of BM25 over TF-IDF is term frequency saturation. In TF-IDF, even with logarithmic dampening, the score continues to increase as term frequency grows. BM25 uses the formula `tf * (k1 + 1) / (tf + k1)`, which creates a hard saturation curve. As term frequency increases, the score approaches an asymptotic limit and stops growing. The parameter k1 (typically set to 1.2) controls the saturation rate: lower values saturate faster (additional term occurrences quickly stop mattering), while higher values delay saturation. This prevents documents with artificially stuffed keywords from dominating the results.

Document-length normalization in BM25 is controlled by the parameter b (typically 0.75). The formula adjusts term frequency based on how the document's length compares to the average document length in the corpus. When b=1, BM25 fully normalizes for document length -- a term appearing 10 times in a 1,000-word document is treated similarly to a term appearing 1 time in a 100-word document. When b=0, document length is ignored entirely. The default of b=0.75 provides moderate normalization, which works well for most corpora but can be tuned based on the specific characteristics of the content.

BM25's IDF component uses a smoothed formula: `log((N - df + 0.5) / (df + 0.5) + 1)`, where N is the total document count and df is the document frequency of the term. This formula has better behavior than the basic TF-IDF IDF formula for both very common and very rare terms. It avoids producing negative scores for terms that appear in more than half the documents, and it provides a smoother curve for rare terms.

In practice, BM25 is applied per-field in search engines like Lucene and Elasticsearch. A document has multiple fields (title, body, tags, URL), and each field gets its own BM25 score. Field-level boosts weight the contribution of each field -- a title match might be weighted 3x more than a body match. The final document score is typically a weighted sum of per-field BM25 scores plus any additional query boosts, function scores, or business rules. Lucene implements this in the `Similarity` class hierarchy, which can be customized per field.

## Types / Categories

- **Classic BM25**: The standard formulation with k1 and b parameters. The default in Lucene 6.0+ and Elasticsearch 5.0+.
- **BM25F (BM25 for structured documents)**: Extends BM25 to handle multiple fields natively, combining field weights directly in the BM25 formula rather than computing per-field scores and summing. Used in some academic systems and experimental Elasticsearch plugins.
- **BM25+ (BM25 with lower bound)**: Adds a small constant delta to prevent the score from approaching zero for documents with low term frequency. Addresses a theoretical flaw where BM25 can over-penalize long documents.
- **BM25L**: A variant that provides better length normalization for very long documents by modifying the TF component. Useful for corpora with extreme document length variation.

## Key Concepts

- **Term frequency saturation**: BM25 uses the formula `tf / (tf + k1)` where k1 controls how quickly the score saturates as term frequency increases. This prevents documents with artificially repeated terms from dominating results, which is a critical anti-spam measure.

- **Document-length normalization parameter (b)**: Controls how much document length affects scoring. b=1 fully normalizes for length, b=0 ignores length, and b=0.75 (the default) provides moderate normalization. Tuning b per corpus can meaningfully improve relevance.

- **IDF component**: BM25 uses a smoothed IDF formula `log((N - df + 0.5) / (df + 0.5) + 1)` that behaves well for both common and rare terms and avoids negative scores. This is a subtle but important improvement over the basic TF-IDF IDF formula.

- **Tunable parameters**: k1 (typically 1.2) and b (typically 0.75) can be tuned per field or per corpus to optimize for specific retrieval characteristics. k1 controls TF saturation; b controls length normalization. These defaults work well for most use cases but tuning can improve nDCG by 5-10% on specific corpora.

- **Per-field scoring**: In Lucene, BM25 is applied independently per field (title, body, tags), and field-level boosts weight the contribution of each field to the final score. A title match on the query term is typically 2-5x more valuable than a body match.

- **Lucene's practical scoring**: Lucene combines BM25 with coordination factors, field norms, and optional query boosts into a final score, implementing the full ranking in the `Similarity` class. Understanding this scoring pipeline is essential for tuning Elasticsearch relevance.

## Diagram

For each query term and each field, BM25 combines a smoothed IDF with a saturated, length-normalized term frequency, and the per-field scores are boosted and summed.

```mermaid
flowchart TD
    Q["Query term"] --> F1["Field: title"]
    Q --> F2["Field: body"]
    F1 --> S1["Saturated TF: tf times k1 plus 1 over tf plus K"]
    F2 --> S2["Saturated TF: tf times k1 plus 1 over tf plus K"]
    LN["K = k1 times 1 minus b plus b times dl over avgdl"] --> S1
    LN --> S2
    IDF["Smoothed IDF"] --> M1["Multiply"]
    S1 --> M1
    IDF --> M2["Multiply"]
    S2 --> M2
    M1 -->|"boost 3"| Sum["Sum across fields"]
    M2 -->|"boost 1"| Sum
    Sum --> Score["Final document score"]
```

## Sample Code

An Elasticsearch (Lucene) index that tunes BM25 `k1` and `b` per field, followed by a query that boosts title matches over body matches.

```json
// PUT /articles   (Kibana Dev Tools syntax; // comments are allowed there)
{
  "settings": {
    "index": {
      "similarity": {
        "title_bm25": { "type": "BM25", "k1": 1.2, "b": 0.3 },
        "body_bm25":  { "type": "BM25", "k1": 1.5, "b": 0.75 }
      }
    }
  },
  "mappings": {
    "properties": {
      "title": { "type": "text", "similarity": "title_bm25" },
      "body":  { "type": "text", "similarity": "body_bm25" }
    }
  }
}

// GET /articles/_search?explain=true   (explain shows idf, tf and length norm per term)
{
  "query": {
    "multi_match": {
      "query": "distributed consensus",
      "fields": ["title^3", "body"],
      "type": "best_fields"
    }
  }
}
```

## Isolate term saturation in BM25

Hold document length at the collection average and IDF fixed at one. The length normalization cancels, leaving a saturating term-frequency factor. Compare the gain from the first repetition with the gain from ten more.

```python
k = 1.2
for tf in (1, 2, 10, 20):
    print(tf, round(tf * (k + 1) / (tf + k), 3))
```

```text
1 1.0
2 1.375
10 1.964
20 2.075
```

## Common Interview Questions

- How does BM25 improve on TF-IDF?
- Explain the k1 and b parameters in BM25. What do they control?
- What is term frequency saturation, and why is it important?
- How is BM25 applied in a multi-field document (e.g., title, body, tags)?
- Why did Lucene switch from TF-IDF to BM25 as the default scoring model?

## Real-World Examples

- **Elasticsearch**: Uses BM25 as its default similarity model. When you run a `match` query in Elasticsearch, the relevance score is computed using BM25 with configurable k1 and b parameters per index. The `explain` API reveals the full BM25 scoring breakdown for debugging relevance issues.
- **Apache Solr**: Also uses BM25 as its default similarity, configurable per field in the schema. Solr's `debugQuery=true` parameter exposes the BM25 score calculation, making it a valuable tool for understanding and tuning ranking.
- **Lucene (foundation)**: Implements BM25 in the `BM25Similarity` class, which is the default `Similarity` for all Lucene-based systems. The implementation handles edge cases like zero-length documents and single-term queries robustly.

## Review questions

**1. Where does this factor level off?**

As frequency grows the ratio approaches 2.2. Repeated terms bring diminishing gains.

**2. What else changes for a longer document?**

With positive length normalization its denominator increases at a fixed term count, reducing the contribution.

## Useful Links

- [Okapi BM25 -- Wikipedia](https://en.wikipedia.org/wiki/Okapi_BM25)
- [Apache Lucene -- BM25Similarity](https://lucene.apache.org/core/9_0_0/core/org/apache/lucene/search/similarities/BM25Similarity.html)
- [Elasticsearch -- Practical BM25 (Elasticsearch: The Definitive Guide)](https://www.elastic.co/guide/en/elasticsearch/guide/current/pluggable-similarites.html)
- [Introduction to Information Retrieval -- Probabilistic IR (Stanford)](https://nlp.stanford.edu/IR-book/html/htmledition/probabilistic-information-retrieval-1.html)
- [The Probabilistic Relevance Framework: BM25 and Beyond (Robertson & Zaragoza)](https://www.staff.city.ac.uk/~sbrp622/papers/foundations_bm25_review.pdf)
