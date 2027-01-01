# Reservoir Sampling

> **TLDR:** Reservoir sampling is a family of randomized algorithms that selects a uniform random sample of k items from a stream of unknown or very large size in a single pass using O(k) memory, making it the standard technique for sampling from unbounded data.

## Description

- Reservoir sampling solves a deceptively simple problem: how do you pick k items uniformly at random from a stream when you do not know the stream's total size in advance?
- You cannot simply "pick randomly" because you do not know the denominator, and you cannot store the entire stream because it may be unbounded or far too large to fit in memory.
- The most well-known variant, Algorithm R by Jeffrey Vitter (1985), fills the reservoir with the first k items, then for each subsequent item at position i, generates a random integer j in [1, i] and replaces reservoir[j] if j <= k.
- At any point during the stream, the reservoir contains a perfectly uniform random sample of the items seen so far, with each of the i items having exactly k/i probability of being in the reservoir.
- Vitter later proposed optimized variants (Algorithm X, Algorithm Z) that skip large blocks of input items without generating a random number for each one, dramatically improving throughput for large streams. Algorithm Z achieves O(k(1 + log(N/k))) expected time.
- Reservoir sampling extends naturally to the weighted case, where each item has an importance weight and the goal is to sample with probability proportional to weight. The Efraimidis-Spirakis algorithm assigns each item a key equal to `random()^(1/weight)` and maintains the top-k keys in a priority queue.
- Weighted sampling is widely used for importance sampling in machine learning pipelines and stratified analytics.
- In distributed systems, reservoir sampling can be parallelized by having each partition maintain its own local reservoir and merging them at a coordinator with a weighted random selection that preserves the uniform guarantee.
- This pattern is used in frameworks like Apache Spark and Google's Dremel for approximate query processing.

## Types / Categories

- **Algorithm R (Simple Reservoir Sampling)** -- The classic O(N) algorithm that tests every incoming element with a random coin flip. Simple to implement and understand, but requires a random number generation for each stream element.
- **Algorithm Z (Optimized Skip-Based)** -- Computes the number of elements to skip before the next replacement, avoiding per-element random number generation. Achieves O(k * log(N/k)) expected time and is preferred for high-throughput streams.
- **Weighted Reservoir Sampling (Efraimidis-Spirakis)** -- Assigns each item a priority key based on its weight and maintains a min-heap of k items with the highest keys. Samples items with probability proportional to their weight, enabling importance sampling.
- **A-Res and A-ExpJ (Weighted with Jumps)** -- Improved weighted reservoir sampling algorithms that combine the skip-based optimization of Algorithm Z with weighted selection, achieving sub-linear time for weighted streams.
- **Distributed Reservoir Sampling** -- Each partition maintains a local reservoir of size k. A global sample is obtained by merging all local reservoirs with a weighted selection step that accounts for the number of items each partition processed.
- **Stratified Reservoir Sampling** -- Maintains separate reservoirs for different strata (categories) and combines them to ensure each stratum is represented in the final sample. Useful when rare categories must not be drowned out by common ones.

## Key Concepts

- **Algorithm R (Vitter)** -- Fill the reservoir with the first k items; for each subsequent item i, generate a random number j in [1, i]; if j <= k, replace reservoir[j] with the new item. This is the simplest correct algorithm and serves as the baseline for all reservoir sampling variants. Its simplicity makes it the default choice when throughput is not a bottleneck.
- **Uniform guarantee** -- Every item in the stream has exactly k/N probability of being in the final sample, regardless of arrival order. This is a strict mathematical guarantee, not an approximation, which distinguishes reservoir sampling from heuristic subsampling methods like "take every 100th element."
- **Weighted reservoir sampling** -- Assigns each item a weight and selects with probability proportional to weight, useful for importance sampling. The Efraimidis-Spirakis algorithm is the standard approach, using random keys raised to the inverse of the weight to prioritize high-weight items. This is critical when stream elements have unequal importance.
- **Distributed sampling** -- Each partition produces a local reservoir; a global sample is obtained by merging reservoirs with a weighted selection step. The weight for each local reservoir is the number of items that partition processed. This pattern is used in MapReduce, Spark, and other distributed frameworks.
- **Single-pass, constant memory** -- The algorithm needs only one pass over the data and O(k) memory, making it suitable for unbounded streams. This is especially valuable for streams that are too large to store (e.g., all network packets on a 100 Gbps link) or that arrive from external sources with no replay capability.
- **Applications** -- A/B test traffic sampling, log sampling for trace analysis, random audit selection, training-data subsampling, and approximate query processing. Any scenario where you need a "representative slice" of an unbounded stream is a candidate for reservoir sampling.

## Diagram

The first k items fill the reservoir; each later item i replaces a random slot with probability k/i, keeping every item equally likely to be sampled.

```mermaid
flowchart TD
    S["Next stream item (index i)"] --> F{"i <= k?"}
    F -->|"yes"| FILL["Append to reservoir"]
    F -->|"no"| RND["Draw j uniformly from 1..i"]
    RND --> C{"j <= k?"}
    C -->|"yes (probability k/i)"| REP["Replace reservoir slot j"]
    C -->|"no"| SKIP["Discard item"]
    FILL --> NEXT["Continue stream"]
    REP --> NEXT
    SKIP --> NEXT
    NEXT --> S
```

## Sample Code

Algorithm R, which keeps a uniform sample of k items from a stream of unknown length in O(k) memory.

```python
import random
from collections import Counter


def reservoir_sample(stream, k: int, rng=random):
    reservoir = []
    for i, item in enumerate(stream, start=1):   # i is 1-based position
        if i <= k:
            reservoir.append(item)               # fill phase
        else:
            j = rng.randint(1, i)                # inclusive on both ends
            if j <= k:                           # happens with probability k/i
                reservoir[j - 1] = item
    return reservoir


if __name__ == "__main__":
    # Sanity check: each of 10 items should land in a size-3 sample ~30% of runs
    hits = Counter()
    trials = 50_000
    for _ in range(trials):
        for x in reservoir_sample(range(10), 3):
            hits[x] += 1
    for x in range(10):
        print(x, round(hits[x] / trials, 3))     # all close to 0.300
```

## Prove a one-slot reservoir is uniform

On arrival i replace the current item with probability 1/i. An earlier item survives each later replacement with probability (j−1)/j. Multiply the fractions exactly for a five-element stream.

```python
from fractions import Fraction
for i in range(1, 6):
    p = Fraction(1, i)
    for j in range(i + 1, 6):
        p *= Fraction(j - 1, j)
    print(i, p)
```

```text
1 1/5
2 1/5
3 1/5
4 1/5
5 1/5
```

## Common Interview Questions

- Prove that Algorithm R produces a uniform random sample. Walk through the inductive argument.
- You have a stream of log events from 1000 servers and you want a 0.1% sample for debugging. How would you implement this in a distributed system using reservoir sampling?
- What is the difference between reservoir sampling and simple random sampling with a fixed probability (e.g., keep each element with probability 0.001)? When would you prefer one over the other?
- How would you adapt reservoir sampling to handle a weighted stream where some events are more important than others?
- Your system processes 10 million events per second. Standard Algorithm R is too slow due to per-element random number generation. What optimization would you apply?

## Real-World Examples

- **Apache Spark (DataFrame.sample)** -- Spark uses reservoir sampling internally when performing approximate sampling on DataFrames and RDDs, particularly when the input size is unknown or when exact Bernoulli sampling is not feasible.
- **Google Dapper (Distributed Tracing)** -- Google's distributed tracing system uses reservoir sampling to select a representative sample of request traces from billions of daily requests, ensuring that rare but important traces (like high-latency outliers) can be captured without storing everything.
- **Machine Learning Data Pipelines** -- Training pipelines for large language models and recommendation systems commonly use weighted reservoir sampling to construct balanced training batches from massive, imbalanced datasets streamed from data lakes.

## Review questions

**1. Why does the first item get no special advantage?**

Its initial probability one is multiplied by four survival probabilities, leaving one fifth.

**2. How does a reservoir of size k differ?**

Fill the first k slots. Admit later item i with probability k/i and replace a uniformly selected slot.

## Useful Links

- [Vitter -- Random Sampling with a Reservoir (original paper)](https://www.cs.umd.edu/~samir/498/vitter.pdf)
- [Wikipedia -- Reservoir Sampling](https://en.wikipedia.org/wiki/Reservoir_sampling)
- [Google Research -- Weighted Reservoir Sampling](https://research.google/pubs/)
- [Spark -- DataFrame.sample() (uses reservoir sampling internally)](https://spark.apache.org/docs/latest/api/python/reference/pyspark.sql/api/pyspark.sql.DataFrame.sample.html)
