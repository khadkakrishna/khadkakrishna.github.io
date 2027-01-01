# Search Evaluation Metrics

> **TLDR:** Search evaluation metrics quantify how well a search system retrieves and ranks relevant results -- without rigorous measurement through both offline metrics (precision, recall, nDCG, MRR) and online metrics (CTR, dwell time, abandonment rate), it is impossible to know whether changes improve or degrade search quality.

## Description

Search evaluation metrics quantify how well a search system retrieves and ranks relevant results. Without rigorous measurement, it is impossible to know whether changes to indexing, ranking, or query processing improve or degrade the user experience. A change that improves results for navigational queries might simultaneously degrade results for informational queries, and only metrics can detect this. Both offline metrics (computed on labeled test sets) and online metrics (measured from real user behavior) are essential for a complete picture of search quality.

Offline metrics are computed on a test set of queries with known relevant documents (either from human relevance judgments or derived from click data). They provide controlled, reproducible measurements that can be computed before deploying any changes. The most important offline metrics are precision@k (what fraction of the top-k results are relevant), recall@k (what fraction of all relevant documents appear in the top-k results), Mean Reciprocal Rank (MRR, how quickly users find their first relevant result), and Normalized Discounted Cumulative Gain (nDCG, a graded relevance metric that rewards placing highly relevant results at the top).

nDCG is the standard metric for learning-to-rank evaluation because it handles graded relevance (not just binary relevant/not-relevant) and accounts for position effects (a relevant result at position 1 is worth more than the same result at position 10). The "normalized" part divides by the ideal DCG (what would be achieved by a perfect ranking), producing a score between 0 and 1. An nDCG@10 of 0.85 means the system achieves 85% of the quality of a perfect ranking in the top 10 positions.

Mean Average Precision (MAP) is another standard metric that balances precision and recall. It computes the average precision (area under the precision-recall curve) for each query and averages across all queries. MAP is particularly useful when recall matters -- in legal search, for example, finding all relevant documents is more important than just having a few good results at the top.

Online metrics capture real user satisfaction in production. Click-through rate, time-to-first-click, dwell time, query abandonment rate (the user searches but clicks nothing), pogo-sticking rate (the user clicks a result but immediately returns), and session success rate (the user finds what they need within a single session) all provide different views of search quality. A/B tests compare these metrics between the current ranking system and a proposed change, providing statistical evidence of improvement or degradation. Online metrics are the ultimate arbiter of search quality because they measure what actually matters -- user satisfaction -- but they require live traffic and careful experimental design.

## Types / Categories

- **Binary relevance metrics**: Treat relevance as yes/no (relevant or not). Include precision@k, recall@k, MAP, and MRR. Simpler to compute and interpret but lose information when relevance has grades.
- **Graded relevance metrics**: Assign relevance scores on a scale (e.g., 0-3: not relevant, marginally relevant, relevant, highly relevant). Include nDCG and ERR (Expected Reciprocal Rank). Better capture the nuanced quality of results.
- **Set-based metrics**: Evaluate the entire result set without considering order. Include precision, recall, and F1 score. Appropriate for retrieval tasks where order does not matter (e.g., document filtering).
- **Rank-based metrics**: Evaluate the quality of the ranking order. Include nDCG, MRR, MAP, and precision@k. Appropriate for search tasks where the order of results matters to the user.
- **Online behavioral metrics**: Measured from real user behavior in production. Include CTR, dwell time, abandonment rate, pogo-sticking, and session success rate. The gold standard for measuring actual user satisfaction.

## Key Concepts

- **Precision@k**: The fraction of results in the top-k positions that are relevant. It measures how many of the top results are useful and is the most intuitive metric for evaluating user-facing result pages. Precision@10 is commonly used because it corresponds to the first page of search results.

- **Recall@k**: The fraction of all relevant documents that appear in the top-k results. Critical for applications where missing a relevant result has high cost (legal discovery, medical literature search, security vulnerability detection). Often in tension with precision.

- **Mean Reciprocal Rank (MRR)**: The average of `1/rank-of-first-relevant-result` across queries. It captures how quickly users find their first relevant result. Ideal for navigational queries where the user wants a single specific result. An MRR of 0.5 means the first relevant result is at position 2 on average.

- **Normalized Discounted Cumulative Gain (nDCG)**: Measures ranking quality using graded relevance scores, discounted by position. It rewards placing highly relevant results at the top and is the standard metric for learning-to-rank evaluation. nDCG scores range from 0 to 1, with 1 being a perfect ranking.

- **Mean Average Precision (MAP)**: The mean of average precision scores across queries, where average precision is the average of precision values at each relevant document's rank. It balances precision and recall and is particularly useful for recall-oriented tasks.

- **Online metrics**: Click-through rate, time-to-first-click, abandonment rate, pogo-sticking rate, and session success rate measure real user satisfaction with search results. These metrics are measured through A/B tests and are the ultimate arbiter of search quality in production.

## Diagram

Offline metrics run a candidate ranker over a judged query set as a pre-launch gate, and online A/B tests then confirm the change with real user behavior.

```mermaid
flowchart TD
    Judged["Judged query set: graded relevance 0 to 3"] --> Run["Run candidate ranker"]
    Run --> Off["Offline metrics: P@k, R@k, MRR, MAP, nDCG"]
    Off --> Gate{"Better than baseline?"}
    Gate -->|"no"| Iterate["Iterate on ranking"]
    Iterate --> Run
    Gate -->|"yes"| AB["Online A/B test"]
    AB --> On["Online metrics: CTR, dwell, abandonment, session success"]
    On --> Ship{"Significant lift?"}
    Ship -->|"yes"| Launch["Launch"]
    Ship -->|"no"| Iterate
```

## Sample Code

Standard ranking metrics (precision@k, recall@k, MRR and nDCG@k) computed for a single query from graded relevance judgments.

```python
import math

def precision_at_k(rels, k):
    return sum(1 for r in rels[:k] if r > 0) / k

def recall_at_k(rels, k, total_relevant):
    return sum(1 for r in rels[:k] if r > 0) / total_relevant

def mrr(rels):
    for rank, r in enumerate(rels, start=1):
        if r > 0:
            return 1.0 / rank                     # reciprocal rank of the first relevant hit
    return 0.0

def dcg(rels, k):
    # gain (2^rel - 1) rewards highly relevant docs; log2 discount penalizes lower positions
    return sum((2 ** r - 1) / math.log2(i + 2) for i, r in enumerate(rels[:k]))

def ndcg_at_k(rels, k):
    ideal = dcg(sorted(rels, reverse=True), k)    # best possible ordering of the same docs
    return dcg(rels, k) / ideal if ideal else 0.0

# Graded labels of the ranked results returned for one query (0 = irrelevant, 3 = perfect)
ranked_rels = [0, 3, 1, 0, 2]
total_relevant_in_corpus = 4                      # includes one the system never returned

print("P@5     ", precision_at_k(ranked_rels, 5))                       # 0.6
print("R@5     ", recall_at_k(ranked_rels, 5, total_relevant_in_corpus))  # 0.75
print("MRR     ", mrr(ranked_rels))                                     # 0.5
print("nDCG@5  ", round(ndcg_at_k(ranked_rels, 5), 3))
```

## Compare equal recall with different rankings

Both result lists contain two relevant documents out of three possible. Precision at three and recall at three tie. Reciprocal rank exposes the cost of making the user skip the first result.

```python
gold = {"a", "b", "c"}
for result in ["axb", "xab"]:
    hits = [i for i, d in enumerate(result, 1) if d in gold]
    print(len(hits) / len(gold), 1 / hits[0] if hits else 0)
```

```text
0.6666666666666666 1.0
0.6666666666666666 0.5
```

## Common Interview Questions

- What is nDCG, and why is it the standard metric for search evaluation?
- Explain the difference between precision@k and recall@k. When would you prioritize each?
- How does MRR differ from MAP, and when is each appropriate?
- What are the limitations of offline metrics, and how do online metrics complement them?
- How would you design an A/B test to evaluate a new ranking model?

## Real-World Examples

- **TREC (Text REtrieval Conference)**: An annual evaluation workshop run by NIST where search systems are evaluated on standard test collections with human relevance judgments. TREC has been the primary venue for search evaluation research since 1992, and its metrics (MAP, nDCG, precision@k) have become the standard for the field.
- **Google Search**: Uses a combination of offline metrics (nDCG computed on queries judged by quality raters), live experiments (A/B tests on a percentage of traffic), and long-term metrics (user retention, query volume) to evaluate every ranking change. Thousands of experiments run simultaneously.
- **Elasticsearch Ranking Evaluation API**: Provides built-in support for computing precision@k, recall@k, MRR, and nDCG against a labeled test set, making it practical for application developers to measure search quality without building custom evaluation infrastructure.

## Review questions

**1. Which result wins for a single-answer task?**

The first list places a relevant result at rank one, giving reciprocal rank one.

**2. Which metric captures graded usefulness deeper down?**

Use discounted cumulative gain normalized against an ideal ordering at the same cutoff.

## Useful Links

- [Introduction to Information Retrieval -- Evaluation of Search Systems (Stanford)](https://nlp.stanford.edu/IR-book/html/htmledition/evaluation-in-information-retrieval-1.html)
- [nDCG -- Wikipedia](https://en.wikipedia.org/wiki/Discounted_cumulative_gain)
- [TREC -- Text REtrieval Conference (NIST)](https://trec.nist.gov/)
- [Elasticsearch -- Ranking Evaluation API](https://www.elastic.co/guide/en/elasticsearch/reference/current/search-rank-eval.html)
- [Google -- Evaluation Measures in Information Retrieval (IR Book)](https://nlp.stanford.edu/IR-book/html/htmledition/evaluation-of-ranked-retrieval-results-1.html)
