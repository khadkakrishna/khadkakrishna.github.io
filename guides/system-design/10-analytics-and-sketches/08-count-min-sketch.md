# Count-Min Sketch

> **TLDR:** A Count-Min Sketch (CMS) is a probabilistic data structure that estimates how often elements appear in a data stream using sub-linear space, trading a small, bounded over-count error for massive memory savings.

## Description

- The Count-Min Sketch is a probabilistic data structure introduced by Graham Cormode and S. Muthu Muthukrishnan in 2005 that answers the frequency estimation problem: given a stream of events, how many times has a particular element appeared?
- Exact counting requires memory proportional to the number of distinct elements (potentially billions), while a CMS answers the same question with a fixed amount of memory -- typically a few kilobytes to a few megabytes -- regardless of stream size.
- At its core, the CMS is a two-dimensional array of counters with width `w` and depth `d`. Each of the `d` rows uses a different hash function to map elements to columns.
- When an element arrives, it is hashed by each of the `d` functions and the corresponding counter in each row is incremented. To query an element's frequency, you hash it with all `d` functions and return the minimum of the `d` counter values.
- Because hash collisions can only inflate counts (never deflate them), the CMS provides a one-sided error guarantee: the returned estimate is always greater than or equal to the true count.
- The CMS shines in scenarios requiring approximate frequency counts over massive streams: rate limiting, anomaly detection, heavy-hitter identification (when paired with a heap), network traffic monitoring, and query optimization inside databases and stream-processing engines.
- The mathematical guarantees are well-defined and tunable. Setting width `w = ceil(e / epsilon)` and depth `d = ceil(ln(1 / delta))` lets you precisely dial in the accuracy-memory trade-off.
- A typical configuration of epsilon=0.001 and delta=0.01 gives a sketch of about 2,718 columns and 5 rows -- a mere 54 KB of 32-bit counters -- yet provides strong probabilistic guarantees over billions of events.
- One of the most operationally important properties is mergeability: two sketches with the same dimensions and hash functions can be merged by element-wise addition of their counter arrays, making the CMS ideal for distributed systems.

## Types / Categories

- **Standard CMS** -- The basic form with `d` independent hash functions and a 2D counter array. Provides a guaranteed upper bound on frequency estimates with tunable error and confidence.
- **Conservative Update CMS** -- An optimization where, upon inserting an element, only the counters that are currently at the minimum value among the `d` positions are incremented. This significantly reduces over-counting in practice without changing the worst-case guarantees.
- **Count-Min-Log Sketch** -- Replaces exact counters with logarithmic counters (inspired by Morris counting), further reducing memory at the cost of introducing a small multiplicative error on top of the additive error.
- **CMS with Heavy-Hitter Detection** -- Pairs the sketch with a min-heap of size k to maintain the current top-k elements. Each incoming element is counted in the CMS, and if its estimated count exceeds the smallest count in the heap, it replaces it.
- **CMS with Decay** -- Periodically multiplies all counters by a decay factor (e.g., 0.9) to give higher weight to recent events, making it suitable for sliding-window or time-decayed frequency estimation.

## Key Concepts

- **2D array of counters** -- The sketch is a matrix of width `w` and depth `d`; each of the `d` rows uses a different hash function to map elements to columns. The width controls the error magnitude and the depth controls the confidence level. Larger arrays give better accuracy but consume more memory.
- **Point query** -- To estimate the frequency of an element, hash it with each of the `d` functions and return the minimum of the `d` counter values. The minimum is taken because any individual counter may be inflated by collisions, but the true count is always a lower bound on every counter, so the minimum is the tightest upper bound we can extract.
- **One-sided error** -- The estimate is always >= the true count (never an undercount), with the overcount bounded by `epsilon * N` with probability `1 - delta`. This property makes the CMS safe to use in rate-limiting and anomaly detection where false negatives would be dangerous.
- **Space-accuracy trade-off** -- Width `w = ceil(e / epsilon)` and depth `d = ceil(ln(1 / delta))` let you dial in the desired accuracy and confidence. In practice, a sketch with 5-7 rows and a few thousand columns is sufficient for most production workloads.
- **Conservative update** -- An optimization that increments only the counters that are currently the minimum, reducing over-counting in practice. Empirical studies show this can reduce error by 50% or more compared to the standard update rule.
- **Mergeability** -- Two CMS with the same dimensions and hash functions can be merged by element-wise addition of their counter arrays. This is critical for distributed architectures where each node maintains a local sketch and a central aggregator combines them.
- **Deletions and negative counts** -- The standard CMS does not support deletions because decrementing a counter could violate the one-sided error guarantee. A variant called the Count-Min Sketch with deletions exists but weakens the error bounds.

## Diagram

Each item increments one counter per row using independent hashes, and a query returns the minimum across rows to limit overcounting.

```mermaid
flowchart LR
    X["Item x"] --> H1["hash 1"]
    X --> H2["hash 2"]
    X --> H3["hash 3"]
    H1 --> R1["Row 1: counters, col h1(x) += 1"]
    H2 --> R2["Row 2: counters, col h2(x) += 1"]
    H3 --> R3["Row 3: counters, col h3(x) += 1"]
    R1 --> MIN["Query: min of the d counters"]
    R2 --> MIN
    R3 --> MIN
    MIN --> EST["Estimated frequency (never below true count)"]
```

## Sample Code

A Count-Min Sketch sized from error bounds epsilon and delta.

```python
import hashlib
import math


class CountMinSketch:
    def __init__(self, epsilon: float = 0.001, delta: float = 0.01):
        self.w = math.ceil(math.e / epsilon)      # width: error <= epsilon * N
        self.d = math.ceil(math.log(1 / delta))   # depth: failure prob <= delta
        self.table = [[0] * self.w for _ in range(self.d)]

    def _cols(self, item: str):
        for row in range(self.d):
            # Salt with the row number to get d independent-ish hash functions
            h = hashlib.blake2b(item.encode(), salt=row.to_bytes(8, "big")).digest()
            yield row, int.from_bytes(h[:8], "big") % self.w

    def add(self, item: str, count: int = 1) -> None:
        for row, col in self._cols(item):
            self.table[row][col] += count

    def estimate(self, item: str) -> int:
        # Collisions only add, so every row overestimates; take the least inflated
        return min(self.table[row][col] for row, col in self._cols(item))

    def merge(self, other: "CountMinSketch") -> None:
        for r in range(self.d):                   # same dims required
            for c in range(self.w):
                self.table[r][c] += other.table[r][c]


if __name__ == "__main__":
    cms = CountMinSketch()
    for _ in range(5000):
        cms.add("hot-key")
    for i in range(20000):
        cms.add(f"key{i}")
    print(cms.estimate("hot-key"), "(true: 5000)")
```

## Read a count through collisions

A key occurs three times. In one row its bucket also receives five unrelated increments, and in another it receives one. Taking the smallest counter reduces collision noise without removing it completely.

```python
actual = 3
for noise in [(5, 1), (5, 0)]:
    counters = [actual + n for n in noise]
    print(counters, min(counters))
```

```text
[8, 4] 4
[8, 3] 3
```

## Common Interview Questions

- How does a Count-Min Sketch differ from a hash map for frequency counting, and when would you choose one over the other?
- Explain the one-sided error property. Why can the CMS overcount but never undercount?
- You need to build a distributed rate limiter that checks if an IP has sent more than 1000 requests per minute. How would you use a CMS, and how would you handle merging across nodes?
- How would you configure the width and depth of a CMS if you need at most 0.1% error with 99% confidence over a stream of 1 billion events?
- What is the conservative update optimization, and why does it improve accuracy in practice?

## Real-World Examples

- **Redis (RedisBloom module)** -- Redis provides a native Count-Min Sketch implementation in its RedisBloom module, allowing developers to run `CMS.INCRBY` and `CMS.QUERY` commands for real-time frequency estimation in caching and rate-limiting scenarios.
- **Google's Bigtable and network monitoring** -- Google uses CMS-based structures in its network infrastructure to monitor traffic flow frequencies across its backbone, identifying heavy-hitter flows without storing per-flow state for billions of concurrent flows.
- **Apache Spark and Flink** -- Both stream-processing frameworks use Count-Min Sketches internally for approximate frequency estimation in streaming queries, and expose them as library primitives for user-defined analytics.

## Review questions

**1. Why is the first estimate four?**

Both rows contain extra increments. Even the cleaner row overcounts by one.

**2. Can this rule underestimate with nonnegative updates?**

With consistent indexing, full updates and no overflow, each selected counter includes every occurrence of the key.

## Useful Links

- [Cormode & Muthukrishnan -- An Improved Data Stream Summary: The Count-Min Sketch (original paper)](https://www.cs.rutgers.edu/~muthu/cm-latin.pdf)
- [Wikipedia -- Count-Min Sketch](https://en.wikipedia.org/wiki/Count%E2%80%93min_sketch)
- [Redis -- Top-K and Count-Min Sketch in RedisBloom](https://redis.io/docs/data-types/probabilistic/count-min-sketch/)
- [Apache DataSketches -- Frequency Estimation](https://datasketches.apache.org/docs/Frequency/FrequencySketchesOverview.html)
