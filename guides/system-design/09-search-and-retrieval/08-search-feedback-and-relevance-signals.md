# Search Feedback and Relevance Signals

> **TLDR:** Relevance signals -- especially implicit feedback like clicks, dwell time, and query reformulations -- are the primary training data for learning-to-rank models, creating a flywheel where more usage leads to better search quality.

## Description

Search feedback and relevance signals are the data points that indicate whether search results are meeting user needs. These signals are essential for training and improving ranking models, and they create a powerful flywheel: better search quality drives more usage, which generates more feedback signals, which further improves search quality. Understanding what signals are available, how to collect them reliably, and how to correct for biases is core to building a search system that improves over time.

Explicit feedback -- where users directly rate results (thumbs up/down, star ratings, "was this helpful?") -- is the highest-quality signal but is extremely rare. Most users do not bother to rate results. Implicit feedback -- behavioral signals like clicks, dwell time, scroll depth, and query reformulations -- is far more abundant. Every search session generates implicit feedback, making it the primary data source for relevance optimization in practice.

Click-through rate (CTR) is the most commonly used implicit signal. It measures the ratio of clicks on a result to its impressions. However, raw CTR is heavily confounded by position bias -- users click on higher-ranked results simply because they are more visible, regardless of relevance. A result in position 1 gets 30-40% of all clicks, while the same result in position 5 might get only 5%. Debiasing techniques like propensity scoring (dividing observed CTR by the predicted probability of a click at that position) and randomized experiments (occasionally shuffling result order) are necessary to extract true relevance from click data.

Dwell time -- the time a user spends on a clicked result before returning to the search page -- provides a complementary signal. Long dwell time (30+ seconds) suggests the result was relevant and useful. Very short dwell time (under 5 seconds, known as "pogo-sticking") suggests the user clicked but quickly realized the result was not what they wanted. Combining CTR with dwell time gives a much richer picture of relevance than either signal alone.

Query reformulation patterns are another valuable signal. When a user searches for "python tutorial," clicks nothing, then searches for "python beginner guide," the reformulation indicates that the original results were unsatisfactory. The reformulation pattern can inform query understanding (the two queries are semantically related) and ranking (the results for the first query need improvement). Conversely, when a user searches, clicks a result, and ends the session (no further queries), it suggests satisfaction.

Learning-to-rank (LTR) models combine all these signals with features like BM25 score, document quality, freshness, and user context. Models like LambdaMART (gradient-boosted trees) and neural rankers (BERT-based cross-encoders) are trained on labeled data (from explicit judgments or derived from implicit feedback) to predict the optimal ranking. The model learns complex feature interactions that are impossible to capture with a simple BM25 formula.

## Types / Categories

- **Explicit feedback**: Direct user judgments (ratings, thumbs up/down, "was this helpful?"). High quality but very sparse. Used for evaluation benchmarks and calibrating implicit signals.
- **Implicit behavioral feedback**: Click-through data, dwell time, scroll depth, pogo-sticking, query abandonment. Abundant but noisy and biased. The primary signal for production ranking optimization.
- **Editorial judgments**: Professional search quality raters evaluate query-result pairs on a relevance scale. Used by Google (Search Quality Raters) and Bing for evaluation and training. Expensive but high quality.
- **A/B test metrics**: Online experiments that measure the impact of ranking changes on user behavior (CTR, session success, revenue). The gold standard for production decision-making.
- **Session-level signals**: Query reformulation patterns, click sequences within a session, and session abandonment rate. Capture user satisfaction at the session level rather than the individual result level.

## Key Concepts

- **Click-through rate (CTR)**: The ratio of clicks on a result to its impressions. Position-normalized CTR (accounting for the fact that higher positions get more clicks regardless of relevance) is a key relevance signal. Raw CTR is biased and must be corrected for position effects.

- **Dwell time**: The time a user spends on a clicked result before returning to the search page. Long dwell times suggest the result was relevant, while short returns (pogo-sticking) suggest irrelevance. Dwell time is one of the most reliable implicit relevance signals.

- **Query reformulation signals**: When a user immediately refines or restates their query, it signals that the original results were unsatisfactory. The reformulation pattern informs both query understanding and ranking improvement. Session-level analysis of reformulation chains provides rich diagnostic information.

- **Position bias**: Users click higher-ranked results more often regardless of relevance. Debiasing techniques (propensity scoring, randomized experiments) are needed to extract true relevance from click data. Ignoring position bias leads to self-reinforcing ranking errors.

- **Learning-to-rank (LTR)**: Machine learning models (LambdaMART, neural rankers) are trained on relevance signals to predict the optimal ranking, using features like BM25 score, document quality, user behavior, and freshness. LTR enables combining dozens of signals into a single ranking function.

- **Online vs. offline evaluation**: A/B tests measure real user impact (online). Labeled test sets with human relevance judgments measure ranking quality in controlled settings (offline). Both are necessary -- offline evaluation catches regressions before launch, online evaluation measures real-world impact.

## Diagram

User interactions are logged as implicit feedback, debiased for position, turned into relevance labels, and used to train a learning-to-rank model that improves the next round of results.

```mermaid
flowchart LR
    SERP["Search results page"] --> Log["Event log: impressions, clicks, dwell, reformulations"]
    Log --> Debias["Position-bias correction (propensity weighting)"]
    Log --> Dwell["Dwell time: satisfied vs pogo-stick"]
    Debias --> Labels["Relevance labels"]
    Dwell --> Labels
    Labels --> LTR["Train LTR model: LambdaMART"]
    BM25["Features: BM25, freshness, quality"] --> LTR
    LTR --> Deploy["A/B test and deploy"]
    Deploy --> SERP
```

## Sample Code

Debiasing click-through rate with inverse propensity weighting and combining it with dwell time to produce a relevance label per document.

```python
from collections import defaultdict

# P(user examines position p); in practice estimated from randomized swaps
EXAMINATION = {1: 0.9, 2: 0.6, 3: 0.4, 4: 0.25, 5: 0.15}

events = [  # (doc_id, position, clicked, dwell_seconds)
    ("a", 1, True, 45), ("a", 1, True, 3), ("a", 1, False, 0), ("a", 1, True, 60),
    ("b", 5, True, 80), ("b", 5, False, 0), ("b", 5, False, 0), ("b", 5, True, 50),
]

def relevance_labels(events, min_dwell=30):
    clicks = defaultdict(float)
    imps = defaultdict(float)
    for doc, pos, clicked, dwell in events:
        imps[doc] += EXAMINATION[pos]              # expected examinations, not raw impressions
        if clicked and dwell >= min_dwell:         # ignore pogo-sticking (very short dwell)
            clicks[doc] += 1.0 / EXAMINATION[pos]  # inverse propensity weight
    return {d: clicks[d] / max(imps[d], 1e-9) for d in imps}

raw_ctr = defaultdict(lambda: [0, 0])
for doc, _, clicked, _ in events:
    raw_ctr[doc][0] += clicked
    raw_ctr[doc][1] += 1

print({d: c / n for d, (c, n) in raw_ctr.items()})   # raw CTR favors the doc shown at position 1
print(relevance_labels(events))                      # debiased: doc "b" is competitive
```

## Compare clicks at matched positions

Two items receive the same number of clicks at different ranks. A position seen by fewer users gives fewer opportunities for clicks. Divide by estimated examinations as a diagnostic, assuming comparable query intent.

```python
for clicks, shown, examined in [(30, 100, 1.0), (30, 100, 0.5)]:
    print(clicks / shown, clicks / (shown * examined))
```

```text
0.3 0.3
0.3 0.6
```

## Common Interview Questions

- What are implicit relevance signals, and why are they preferred over explicit feedback?
- Explain position bias and how it affects click-through data.
- How would you design a learning-to-rank system for a search engine?
- What is the difference between online and offline evaluation of search quality?
- How do you use dwell time and pogo-sticking to measure result relevance?

## Real-World Examples

- **Google Search Quality Raters**: Google employs thousands of search quality raters worldwide who evaluate query-result pairs using detailed guidelines. Their judgments are used to train and evaluate ranking models, supplementing the implicit feedback from billions of daily searches.
- **Airbnb Search**: Uses a learning-to-rank model trained on booking signals (not just clicks) to rank search results. Features include listing quality scores, host response rate, price competitiveness, and personalization signals based on the searcher's booking history and preferences.
- **Netflix Recommendation/Search**: Collects implicit feedback signals including viewing time, completion rate, thumbs up/down ratings, and browse-to-play conversion. These signals feed into recommendation models that determine what content is shown in search results and on the home page.

## Review questions

**1. Where do examination estimates come from?**

Use controlled position swaps or randomized exposure, with enough observations per rank.

**2. Why avoid treating this adjustment as truth?**

Exposure estimates can be noisy and snippets can attract clicks despite poor downstream satisfaction.

## Useful Links

- [Joachims -- Optimizing Search Engines Using Clickthrough Data (KDD 2002)](https://www.cs.cornell.edu/people/tj/publications/joachims_02c.pdf)
- [Microsoft -- Learning to Rank for Information Retrieval (Tutorial)](https://www.microsoft.com/en-us/research/publication/learning-to-rank-for-information-retrieval/)
- [Google -- How Search Quality Raters Help Improve Search](https://blog.google/products/search/how-search-quality-raters-help/)
- [Airbnb -- Search Ranking with Machine Learning](https://medium.com/airbnb-engineering/machine-learning-powered-search-ranking-of-airbnb-experiences-110b4b1a0789)
- [Introduction to Information Retrieval -- Relevance Feedback (Stanford)](https://nlp.stanford.edu/IR-book/html/htmledition/relevance-feedback-and-query-expansion-1.html)
