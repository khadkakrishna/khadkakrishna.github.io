# Mergeable Sketches for Analytics

> **TLDR:** Mergeable sketches are probabilistic data structures whose partial results can be combined without losing accuracy guarantees, enabling distributed analytics where each node computes a local sketch and a coordinator merges them into a global answer without shipping raw data.

## Description

- In distributed analytics, data lives across many partitions, servers, and time windows. Answering a query like "How many unique users visited our site across all regions in the last 30 days?" traditionally requires gathering and deduplicating raw data from every node -- a massive, expensive data movement.
- Mergeable sketches eliminate this problem by allowing each node to compute a compact summary (a sketch) locally, then combining those summaries into a global answer that is mathematically equivalent to having processed all the data in one place.
- The key property is the merge algebra: combining two sketches must produce the same result as if a single sketch had seen the union of both input streams. This operation must be associative and commutative, enabling hierarchical merge trees, parallel merges, and incremental additions.
- Several families of mergeable sketches exist, each targeting a different analytical function: HyperLogLog for distinct counts, Count-Min Sketch for element frequencies, Theta/Tuple Sketch for full set operations, and T-Digest/KLL Sketch for quantile estimation.
- Each sketch trades a small, bounded amount of accuracy for dramatic savings in memory and network bandwidth.
- The practical impact is enormous: instead of shipping terabytes of raw event data, each partition ships a sketch of a few kilobytes. A query over billions of rows can be answered by merging a few thousand sketches in milliseconds.
- This is why systems like Apache Druid, Apache Pinot, and ClickHouse store pre-computed sketches as first-class column types, merging them at query time for sub-second response times on petabyte-scale datasets.
- Time-windowed analytics benefit particularly from mergeability. You can store per-minute sketches and merge them on the fly for any time range, avoiding the combinatorial explosion of pre-computing aggregates for every possible range.
- When the time window slides forward, you simply drop the oldest sketch and add the newest one.

## Types / Categories

- **Distinct count sketches** -- HyperLogLog and Theta Sketch estimate the number of unique elements; Theta additionally supports intersection and difference operations for set-based analytics.
- **Frequency sketches** -- Count-Min Sketch and Frequent Items (Space-Saving) estimate how often individual elements appear in a stream; used for heavy-hitter detection and top-K queries.
- **Quantile sketches** -- T-Digest, KLL, and REQ sketch estimate percentiles (p50, p99, p99.9) of numeric distributions with bounded error; critical for latency monitoring and SLA reporting.
- **Sampling sketches** -- Reservoir sampling and VarOpt sampling maintain a representative sample of a stream that can be merged across partitions; useful when you need actual example records, not just aggregates.
- **Set-operation sketches** -- Theta and Tuple sketches support union, intersection, and difference, enabling funnel analysis, audience overlap computation, and A/B test segment comparison.

## Key Concepts

- **Merge algebra** -- A sketch is mergeable if combining two sketches produces the same result as sketching the union of their inputs (associative and commutative). This algebraic property means merges can happen in any order, hierarchically, incrementally, or in parallel, and the result is always correct. It also means partial aggregations can be cached, checkpointed, and reused across queries.

- **Distributed aggregation** -- Each partition or time window builds its own sketch; sketches are merged at query time or during roll-up, drastically reducing data movement. In a system with N partitions, the data transferred is N times the sketch size (often kilobytes), rather than the raw data size (potentially terabytes). This is what makes interactive analytics over massive distributed datasets feasible.

- **Common mergeable sketches** -- HyperLogLog (distinct count), Count-Min Sketch (frequency), Theta Sketch (set operations), T-Digest (quantiles), and KLL (quantiles). Each has different accuracy characteristics: HLL provides relative error for cardinality, CMS provides absolute error for frequencies, and T-Digest provides high accuracy at the tails of the distribution. Choosing the right sketch depends on the query type and error tolerance.

- **Apache DataSketches** -- A mature open-source library (originally from Yahoo, now an Apache project) that provides production-ready implementations of many mergeable sketches. It includes Theta, HLL, KLL, Frequent Items, and sampling sketches with rigorous mathematical accuracy guarantees. The library is battle-tested at Yahoo (processing trillions of events daily) and integrated into Druid, Spark, and other big-data frameworks.

- **Time-window roll-ups** -- Store per-minute sketches and merge them on the fly to answer hourly, daily, or custom-range queries. This pattern decouples storage granularity from query granularity: you store at the finest level and aggregate upward. Roll-ups can also be pre-computed (e.g., pre-merge minute sketches into hourly sketches) to speed up the most common queries.

- **Set operations** -- Some sketch families (Theta, Tuple) support intersection, union, and difference, enabling funnel and overlap analytics. For example, "how many users visited Page A AND Page B?" requires an intersection of two distinct-count sketches. Theta Sketch handles this natively, while HyperLogLog can only approximate intersection via inclusion-exclusion, which degrades for small intersections of large sets.

- **Error budget planning** -- When designing a sketch-based analytics system, you must plan the error budget: how much inaccuracy is acceptable for each metric? Distinct counts with HLL at p=14 give approximately 0.81% standard error. Frequency estimates with CMS depend on table width and depth parameters. Quantile estimates with T-Digest are most accurate at the distribution tails. Understanding these error profiles lets you size sketches appropriately and communicate accuracy bounds to stakeholders.

## Diagram

Each node and time bucket builds its own sketch, and sketches are merged up the roll-up hierarchy instead of recomputing from raw events.

```mermaid
flowchart TD
    N1["Node A: 1-min sketch"] --> M1["Merge across nodes (minute 1)"]
    N2["Node B: 1-min sketch"] --> M1
    N3["Node C: 1-min sketch"] --> M1
    N4["Node A: 1-min sketch (minute 2)"] --> M2["Merge across nodes (minute 2)"]
    N5["Node B: 1-min sketch (minute 2)"] --> M2
    M1 --> H["Hourly sketch"]
    M2 --> H
    H --> D["Daily sketch"]
    D --> Q["Query: distinct users, quantiles, top-k"]
    Note1["Merge is associative and commutative: any order, any grouping"] -.-> H
```

## Sample Code

A mergeable distinct-count sketch (K-minimum-values) showing that merging partial sketches equals sketching the union.

```python
import hashlib
import heapq

K = 256  # sketch size; relative error is about 1/sqrt(K)


def _h(item: str) -> float:
    d = hashlib.sha1(item.encode()).digest()
    return int.from_bytes(d[:8], "big") / 2**64  # uniform in [0, 1)


class KMV:
    def __init__(self):
        self.mins: list[float] = []  # K smallest hashes, kept sorted

    def add(self, item: str) -> None:
        self.mins = sorted(set(self.mins) | {_h(item)})[:K]

    def merge(self, other: "KMV") -> "KMV":
        out = KMV()
        # Union of two sketches = K smallest of the combined hashes.
        # Associative + commutative, so merge order does not matter.
        out.mins = heapq.nsmallest(K, set(self.mins) | set(other.mins))
        return out

    def estimate(self) -> float:
        if len(self.mins) < K:
            return len(self.mins)           # exact while under capacity
        return (K - 1) / self.mins[-1]      # density of the K-th smallest hash


if __name__ == "__main__":
    shards = [KMV() for _ in range(4)]
    for i in range(40_000):
        shards[i % 4].add(f"user{i % 30_000}")   # overlapping users
    total = shards[0]
    for s in shards[1:]:
        total = total.merge(s)
    print(round(total.estimate()), "(true: 30000)")
```

## Test whether replay changes a summary

Mergeability lets workers combine summaries in a tree. Duplicate delivery is a separate property. Compare a frequency vector merged by addition with a register vector merged by maximum.

```python
v = [2, 4, 1]
print([a + b for a, b in zip(v, v)])
print(list(map(max, v, v)))
```

```text
[4, 8, 2]
[2, 4, 1]
```

## Common Interview Questions

- What does it mean for a data structure to be "mergeable," and why is that property essential for distributed analytics?
- How would you compute the number of distinct users across 100 server shards without sending all user IDs to a central node?
- Compare HyperLogLog and Theta Sketch for distinct-count use cases. When would you prefer one over the other?
- How would you design a system that lets analysts query unique visitors for any arbitrary date range using pre-computed sketches?
- What are the limitations of sketch-based analytics, and when should you fall back to exact computation?

## Real-World Examples

- **Yahoo / Verizon Media** -- Built and open-sourced Apache DataSketches to power their advertising analytics platform, processing trillions of impressions and computing distinct reach, frequency distributions, and audience overlap using mergeable sketches across thousands of Hadoop nodes.
- **Apache Druid** -- Uses mergeable sketches (HLL, Theta, quantile sketches) as first-class aggregation types, enabling sub-second analytical queries over billions of rows. Sketches are built at ingestion time and merged at query time, supporting arbitrary dimension filters and time ranges.
- **Spotify** -- Uses mergeable HLL sketches for audience analytics, computing metrics like monthly unique listeners per artist by merging daily sketches. This allows flexible date-range queries without re-scanning the raw streaming event log.

## Review questions

**1. Which merge tolerates a duplicate shard here?**

Maximum is idempotent. Repeating a vector under addition doubles its counts.

**2. How do you correct a bad input window?**

Keep versioned source summaries per window and recompute the affected merge when subtraction is unsupported.

## Useful Links

- [Apache DataSketches -- Overview](https://datasketches.apache.org/)
- [Druid -- Sketch-Based Aggregations](https://druid.apache.org/docs/latest/querying/hll-old)
- [Flajolet et al. -- HyperLogLog (foundational mergeable sketch)](http://algo.inria.fr/flajolet/Publications/FlFuGaMe07.pdf)
- [Yahoo Engineering -- Sketches for Analytics](https://yahooeng.tumblr.com/post/135390948446/data-sketches)
- [Wikipedia -- Streaming Algorithm](https://en.wikipedia.org/wiki/Streaming_algorithm)
