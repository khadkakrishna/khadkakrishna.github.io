# t-digest Quantile Sketch

> **TLDR:** The t-digest is a compact, mergeable data structure that estimates quantiles (percentiles) from streaming data with especially high accuracy at the distribution tails (p99, p99.9), making it the go-to choice for latency monitoring and SLA enforcement.

## Description

- The t-digest, created by Ted Dunning in 2019, is a data structure designed to answer one of the most operationally important questions in production systems: "What is the Nth percentile of this metric?"
- Knowing the p50, p95, p99, and p99.9 values for API response times, queue depths, or payment durations is essential for understanding user experience and enforcing SLAs. The t-digest solves this in bounded memory with a single pass over the data.
- The t-digest represents a distribution as an ordered collection of "centroids," each characterized by a mean value and a weight (the number of data points it represents).
- Centroids near the extremes (the tails) are kept small for fine-grained tail accuracy, while centroids near the median are allowed to grow large, trading mid-range resolution for compactness. This behavior is controlled by a "scale function" using an arcsin-based formula.
- The compression parameter delta (typically 100-300) controls the total number of centroids. A delta of 200 yields approximately 200 centroids consuming about 3-4 KB of memory.
- Despite this tiny footprint, the t-digest achieves relative errors below 0.01% at p99.9 for typical workloads. At the median the error is higher (around 0.5-1%), but the exact median matters less for operational monitoring than the tails.
- One of the t-digest's most powerful properties is mergeability: two t-digests can be merged by concatenating their centroid lists and re-compressing. The merged result maintains the same accuracy guarantees, enabling each server or partition to maintain its own local sketch for aggregation at a central coordinator.
- This is mathematically sound, unlike the common but incorrect practice of averaging percentiles across instances.
- The t-digest supports online updates with O(1) amortized cost per insertion, inserting data points one at a time or in buffered batches and periodically re-compressing the centroid list.

## Types / Categories

- **Merging Digest** -- The most commonly used variant. Buffers incoming data points and periodically sorts and merges them into the existing centroid list. Offers the best balance of speed and accuracy for most use cases. This is the default implementation in most libraries.
- **AVL Tree Digest** -- Uses a self-balancing binary tree to maintain centroids in sorted order, allowing real-time insertion without buffering. Provides lower latency per insertion but higher constant-factor overhead. Preferred for low-latency, real-time applications.
- **Clustering Digest** -- An alternative formulation that treats centroid management as a streaming k-means problem. Produces slightly different accuracy characteristics but is useful for theoretical analysis.
- **Sparse Digest** -- Optimized for distributions with many repeated values (e.g., discrete distributions). Collapses identical values into single centroids, reducing memory further in cases like HTTP status codes or small integer counts.

## Key Concepts

- **Centroid-based representation** -- The t-digest maintains a sorted collection of centroids, each with a mean and a weight (count); centroids near the extremes are kept small for tail accuracy. This representation is the fundamental innovation: by controlling centroid size as a function of quantile position, the t-digest can guarantee tail accuracy far beyond what uniform-resolution histograms can achieve.
- **Scale function** -- A compression function controls how centroid sizes vary across the quantile range; the default (k1) allocates more resolution to the tails. Other scale functions (k2, k3) provide different accuracy profiles. The choice of scale function can be tuned based on whether you care more about tail accuracy or uniform accuracy across the distribution.
- **Compression parameter (delta)** -- Controls the trade-off between accuracy and memory; typical values are 100-300, yielding a few KB of storage. Higher delta values produce more centroids and better accuracy, especially near the median, but consume more memory. For most production monitoring, delta=200 is a good default.
- **Mergeability** -- Two t-digests can be merged by concatenating and re-compressing their centroids, enabling distributed percentile computation. This is the property that makes the t-digest practical for distributed systems. The merge operation preserves the accuracy guarantees of the original digests.
- **Online updates** -- New data points are inserted one at a time (or in buffered batches) and centroids are re-balanced, keeping the sketch current with O(1) amortized cost per insert. The buffered variant (merging digest) accumulates points in a temporary buffer and periodically flushes, which is more cache-friendly and faster in practice.
- **Accuracy profile** -- Relative error is lowest at the extremes (p0, p100) and highest around the median, which is the inverse of most other quantile sketches. This profile is ideal for latency monitoring where the tail percentiles (p99, p99.9) are the most actionable metrics.
- **Inverse CDF queries** -- The t-digest supports both quantile queries ("what is the value at the 99th percentile?") and CDF queries ("what percentile does the value 500ms correspond to?"). Both are answered by interpolating between adjacent centroids.

## Diagram

Values are buffered, sorted, and compressed into centroids whose allowed size is small near the tails and larger near the median.

```mermaid
flowchart TD
    V["Incoming value"] --> BUF["Unsorted buffer"]
    BUF -->|"buffer full"| SORT["Sort buffer + existing centroids"]
    SORT --> SCAN["Scan left to right"]
    SCAN --> LIM{"Fits size limit at this quantile?"}
    LIM -->|"yes (wide near median)"| MERGE["Merge into current centroid"]
    LIM -->|"no (tiny at tails)"| NEW["Start new centroid"]
    MERGE --> CENT["Centroids: (mean, weight)"]
    NEW --> CENT
    CENT --> Q["Query q: walk cumulative weight, interpolate"]
    OTHER["Other t-digest"] -->|"concatenate and recompress"| SORT
```

## Sample Code

A simplified merging t-digest that compresses to at most about `compression` centroids and answers quantile queries by interpolation.

```python
import math


class TDigest:
    def __init__(self, compression: int = 100):
        self.delta = compression
        self.centroids: list[list[float]] = []   # [mean, weight], sorted by mean
        self.buffer: list[float] = []

    def add(self, x: float) -> None:
        self.buffer.append(x)
        if len(self.buffer) >= 10 * self.delta:
            self._compress()

    def _k_limit(self, q: float, total: float) -> float:
        # Max centroid weight at quantile q: tiny near 0 and 1, large near 0.5
        return 4 * total * q * (1 - q) / self.delta

    def _compress(self) -> None:
        pts = sorted(self.centroids + [[x, 1.0] for x in self.buffer])
        self.buffer = []
        total = sum(w for _, w in pts)
        out, cum = [pts[0][:]], 0.0
        for m, w in pts[1:]:
            cur = out[-1]
            q = (cum + cur[1] / 2) / total
            if cur[1] + w <= max(1.0, self._k_limit(q, total)):
                cur[0] = (cur[0] * cur[1] + m * w) / (cur[1] + w)   # weighted mean
                cur[1] += w
            else:
                cum += cur[1]
                out.append([m, w])
        self.centroids = out

    def quantile(self, q: float) -> float:
        self._compress()
        total = sum(w for _, w in self.centroids)
        target, cum = q * total, 0.0
        for m, w in self.centroids:
            if cum + w >= target:
                return m
            cum += w
        return self.centroids[-1][0]


if __name__ == "__main__":
    import random
    td = TDigest()
    for _ in range(100_000):
        td.add(random.lognormvariate(3, 0.5))    # latency-like skewed data
    print(round(td.quantile(0.5), 1), round(td.quantile(0.99), 1), len(td.centroids))
```

## See what a centroid forgets

A centroid records a mean and weight. Two different samples can yield the same centroid while having very different maxima. This illustrates the information lost by compression, independent of any particular [t-digest implementation](https://github.com/tdunning/t-digest).

```python
from statistics import mean
for values in [[1, 2, 9], [3, 4, 5]]:
    print((mean(values), len(values)), max(values))
```

```text
(4, 3) 9
(4, 3) 5
```

## Common Interview Questions

- You need to monitor p99 latency across 500 microservices, each handling 10,000 requests per second. How would you use t-digests to compute a global p99, and why can't you just average the per-service p99 values?
- Explain the trade-off between accuracy at the tails and accuracy at the median in a t-digest. Why is this trade-off desirable for latency monitoring?
- Compare the t-digest to a fixed-bucket histogram (like Prometheus uses). What are the advantages and disadvantages of each approach?
- How does the compression parameter delta affect memory usage and accuracy? If you needed to monitor p99.99, how would you adjust delta?
- Design an alerting system that triggers when p99 latency exceeds 500ms for more than 5 minutes. What data structures and windowing strategy would you use?

## Real-World Examples

- **Elasticsearch** -- Elasticsearch uses the t-digest as the default implementation for its `percentile` aggregation. When you query for percentiles over millions of documents, Elasticsearch builds a t-digest per shard and merges them at the coordinating node.
- **Apache Spark** -- Spark's `approxQuantile` function uses a variant of the t-digest algorithm for computing approximate percentiles over DataFrames, enabling percentile computation on datasets too large to sort.
- **Datadog** -- Datadog's distribution metrics feature uses the DDSketch (a relative-error quantile sketch inspired by similar principles to the t-digest) to compute global percentiles from metrics reported by thousands of agents, merging sketches at ingestion time.

## Review questions

**1. Why allocate smaller centroids near the tails?**

A few extreme observations can determine a high percentile. Mixing them into a large average loses that detail.

**2. How would you validate a compression setting?**

Compare against exact quantiles on a retained sample, including skewed inputs and multiple merge orders.

## Useful Links

- [Ted Dunning -- The t-digest (original paper)](https://arxiv.org/abs/1902.04023)
- [GitHub -- tdunning/t-digest (reference implementation)](https://github.com/tdunning/t-digest)
- [Elasticsearch -- Percentile Aggregation (uses t-digest)](https://www.elastic.co/guide/en/elasticsearch/reference/current/search-aggregations-metrics-percentile-aggregation.html)
- [Apache DataSketches -- Quantile Sketches Overview](https://datasketches.apache.org/docs/Quantiles/QuantilesOverview.html)
- [Wikipedia -- Quantile Function](https://en.wikipedia.org/wiki/Quantile_function)
