# HyperLogLog Cardinality Estimation

> **TLDR:** HyperLogLog (HLL) is a probabilistic data structure that estimates the number of distinct elements in a dataset using only kilobytes of memory, achieving roughly 0.81% standard error -- making it the go-to solution for counting unique visitors, IPs, or queries at scale.

## Description

- HyperLogLog (HLL) is a probabilistic data structure designed to answer one question efficiently: "How many distinct elements are in this dataset?" This problem -- called cardinality estimation -- arises constantly in analytics for counting unique visitors, distinct queries, or unique IPs.
- With exact counting, you would need to store every element in a set, consuming memory proportional to the number of distinct elements. For billions of distinct values, that is terabytes of RAM. HyperLogLog solves this with roughly 12 KB of memory.
- The algorithm works by hashing each element and observing patterns in the hash bits. The first few bits select one of many "registers" (buckets), and the remaining bits are examined for the longest run of leading zeros.
- The intuition is statistical: if you observe a run of k leading zeros, you have likely seen around 2^k distinct elements in that register's bucket. By maintaining the maximum observed run length in each register and combining estimates using a harmonic mean, HLL produces a surprisingly accurate cardinality estimate.
- The precision parameter p controls the number of registers (2^p). A commonly used default of p=14 creates 16,384 registers, each storing 6 bits, totaling about 12 KB, and achieves a standard error of approximately 0.81%.
- For most analytics use cases, this level of accuracy is more than sufficient -- the difference between "14,237,000 unique visitors" and "approximately 14,120,000" is operationally irrelevant.
- One of HLL's most powerful properties is mergeability. Two HLL sketches can be merged by taking the element-wise maximum of their registers, producing a result equivalent to one computed over the union of both subsets.
- This means you can compute sketches on each server, each time window, or each partition independently, and merge them at query time to answer questions about any combination -- making HLL practical in distributed systems and time-windowed analytics.
- Modern implementations include additional optimizations: sparse representation stores only non-zero registers when the sketch is mostly empty, and bias correction addresses systematic errors at low and high cardinality ends.
- Google's "HyperLogLog in Practice" paper introduced further improvements including an empirical bias-correction table for the medium range and 64-bit hashing to eliminate the large-range correction.

## Types / Categories

- **Standard HyperLogLog** -- The original algorithm by Flajolet et al. (2007) using 2^p registers with harmonic-mean estimation and basic bias correction; the foundation that all variants build upon.
- **HyperLogLog++** -- Google's enhanced version (2013) that adds sparse representation for small cardinalities, an empirical bias-correction table for the medium range, and 64-bit hashing to eliminate the large-range correction.
- **Streaming HLL** -- HLL used in streaming frameworks (Flink, Kafka Streams) where each event is added to the sketch as it arrives; the sketch provides a running approximate distinct count without storing individual elements.
- **Redis HyperLogLog** -- Redis's built-in HLL implementation exposed via PFADD/PFCOUNT/PFMERGE commands, using a dual sparse/dense representation with 12 KB maximum per key; widely used for real-time unique counting.
- **Composable HLL (Theta/Tuple sketches)** -- Extensions from the Apache DataSketches library that support not just union but also intersection and difference of sets, enabling more complex analytics like funnel overlap analysis.

## Key Concepts

- **Hash-based bucketing** -- Each element is hashed; the first p bits choose a register (bucket), and the remaining bits determine the longest run of leading zeros observed. The hash function must be high-quality (e.g., MurmurHash3 or xxHash) to ensure uniform distribution across registers. Poor hash functions produce biased estimates.

- **Harmonic mean estimator** -- The raw estimate is the harmonic mean of per-register estimates, which reduces the impact of outliers compared to a simple arithmetic mean. The harmonic mean naturally down-weights registers with unusually large values, producing a more robust estimate.

- **Bias correction** -- Small-range and large-range corrections handle edge cases where the raw estimator diverges. LinearCounting is used for small sets (when many registers are still at zero), and a hash-collision correction is applied for very large cardinalities. HyperLogLog++ adds an empirical correction for the problematic medium range.

- **Mergeability** -- Two HLL sketches can be merged by taking the max of each register, enabling distributed or time-windowed aggregation. This is the property that makes HLL indispensable in distributed systems: compute a sketch per shard, per server, or per minute, and merge them to answer any aggregated query. Merging is associative, commutative, and idempotent.

- **Space-accuracy trade-off** -- More registers (higher precision parameter p) yield lower error at the cost of more memory; p=14 (16,384 registers) is a common default giving ~0.81% standard error in ~12 KB. Doubling the number of registers (increasing p by 1) reduces the standard error by a factor of sqrt(2). Most systems find p=14 to be the sweet spot.

- **Sparse representation** -- Many implementations store only non-zero registers initially, switching to a dense array once the sketch fills up. This optimization dramatically reduces memory usage for small cardinalities (when counting, say, 100 distinct values in a sketch that has 16,384 registers). The transition is seamless and transparent to the user.

## Diagram

Each item is hashed, the hash picks a register, and the register keeps the longest run of leading zeros seen; the estimate comes from all registers.

```mermaid
flowchart LR
    I["Item (user_id)"] --> H["64-bit hash"]
    H --> P["First p bits: register index"]
    H --> Z["Remaining bits: count leading zeros + 1"]
    P --> R["Registers array (m = 2^p)"]
    Z -->|"keep max per register"| R
    R --> E["Harmonic mean estimate"]
    E --> X["Corrections (small and large range)"]
    X --> O["Approximate distinct count"]
    R2["Other HLL sketch"] -->|"merge: register-wise max"| R
```

## Sample Code

A compact HyperLogLog with 2^12 registers (about 1.6 percent standard error) including register-wise merge.

```python
import hashlib
import math


class HyperLogLog:
    def __init__(self, p: int = 12):
        self.p = p
        self.m = 1 << p                      # number of registers
        self.reg = [0] * self.m
        self.alpha = 0.7213 / (1 + 1.079 / self.m)  # bias constant for m >= 128

    def add(self, item: str) -> None:
        h = int.from_bytes(hashlib.sha1(item.encode()).digest()[:8], "big")
        idx = h >> (64 - self.p)                       # top p bits pick the register
        rest = h & ((1 << (64 - self.p)) - 1)          # remaining bits
        rank = (64 - self.p) - rest.bit_length() + 1   # position of first 1-bit
        self.reg[idx] = max(self.reg[idx], rank)

    def count(self) -> int:
        est = self.alpha * self.m ** 2 / sum(2.0 ** -r for r in self.reg)
        zeros = self.reg.count(0)
        if est <= 2.5 * self.m and zeros:              # small-range correction
            est = self.m * math.log(self.m / zeros)    # linear counting
        return round(est)

    def merge(self, other: "HyperLogLog") -> None:
        # Union of two streams = element-wise max of registers
        self.reg = [max(a, b) for a, b in zip(self.reg, other.reg)]


if __name__ == "__main__":
    a, b = HyperLogLog(), HyperLogLog()
    for i in range(100_000):
        a.add(f"user{i}")
    for i in range(50_000, 150_000):
        b.add(f"user{i}")
    a.merge(b)
    print(a.count(), "(true: 150000)")
```

## Trace a register merge

A HyperLogLog register retains the largest observed rank in its bucket. Merging compatible shards takes the maximum at each position. Repeating one shard has no effect on that merged state.

```python
a, b = [0, 3, 2, 1], [2, 1, 2, 4]
merged = list(map(max, a, b))
print(merged)
assert list(map(max, merged, b)) == merged
```

```text
[2, 3, 2, 4]
```

## Common Interview Questions

- Explain how HyperLogLog works at a high level. Why does counting leading zeros give you a cardinality estimate?
- You need to count unique visitors across 1,000 web servers in real time. How would you use HyperLogLog to do this?
- What is the space-accuracy trade-off in HLL? How would you choose the precision parameter for a given use case?
- How does mergeability enable time-windowed analytics (e.g., "unique visitors in the last 7 days")?
- When would you NOT use HyperLogLog and opt for exact counting instead?

## Real-World Examples

- **Redis** -- Provides native HyperLogLog support via PFADD, PFCOUNT, and PFMERGE commands. A single Redis key uses at most 12 KB regardless of cardinality. Widely used in production for real-time unique visitor counting, unique event tracking, and anomaly detection.
- **Google BigQuery** -- The `APPROX_COUNT_DISTINCT` function uses HLL++ internally, allowing analysts to get approximate unique counts over petabyte-scale datasets in seconds rather than the minutes or hours an exact `COUNT(DISTINCT ...)` would require.
- **Apache Druid** -- Stores HLL sketches as a first-class column type during ingestion. Queries that compute approximate distinct counts across billions of rows return in sub-second time because Druid merges pre-computed sketches rather than scanning raw data.

## Review questions

**1. Why avoid adding cardinality estimates?**

The same entity may occur on both shards. Summation double counts the overlap.

**2. What must agree across sketches?**

Use compatible precision, hashing and input encoding so corresponding buckets represent the same partition.

## Useful Links

- [Flajolet et al. -- HyperLogLog: The Analysis of a Near-Optimal Cardinality Estimation Algorithm (original paper)](http://algo.inria.fr/flajolet/Publications/FlFuGaMe07.pdf)
- [Redis HyperLogLog Commands](https://redis.io/commands/pfadd/)
- [Google -- HyperLogLog in Practice (paper)](https://research.google/pubs/pub40671/)
- [Wikipedia -- HyperLogLog](https://en.wikipedia.org/wiki/HyperLogLog)
- [Presto / Trino -- approx_distinct Function](https://trino.io/docs/current/functions/aggregate.html#approx_distinct)
