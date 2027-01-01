# Top-K Heavy Hitters

> **TLDR:** The Top-K heavy hitters problem identifies the most frequently occurring elements in a data stream using approximate algorithms that provide bounded error guarantees with minimal memory, making exact tracking unnecessary at scale.

## Description

- The Top-K heavy hitters problem is one of the most fundamental problems in streaming analytics: given a continuous stream of elements, which k elements appear most frequently?
- In streams containing billions of events per hour -- search queries, network packets, ad impressions, product views -- keeping an exact count for every distinct element is prohibitively expensive in both memory and compute. Approximate algorithms solve this with compact data structures and provable accuracy guarantees.
- A "heavy hitter" is typically defined as any element whose frequency exceeds some fraction of the total stream size (e.g., appearing more than 1% of the time). The Top-K variant asks specifically for the k elements with the highest frequencies.
- Most practical algorithms address both formulations since identifying elements above a frequency threshold naturally yields the top-k when you sort the candidates.
- The challenge intensifies in distributed systems where each node sees only a partial view, so a locally infrequent element might be globally frequent. Mergeable sketches and algorithms solve this by computing local summaries that can be combined at a coordinator for the global top-k.
- Heavy-hitter detection has critical applications across many domains: identifying DDoS source IPs in network security, powering trending topics on content platforms, driving "most viewed" and "best selling" product rankings in e-commerce, and informing cache admission policies.
- The theoretical lower bound shows that any deterministic algorithm must use memory proportional to 1/epsilon to find all elements with frequency above epsilon*N. The key insight is that you do not need perfect accuracy -- correctly identifying most true heavy hitters with few false positives is sufficient.

## Types / Categories

- **Space-Saving Algorithm** -- Maintains a fixed-size map of (element, count) pairs. When a new element arrives and the map is full, it evicts the element with the smallest count and reassigns the slot to the newcomer, incrementing the evicted count. Provides strong guarantees with minimal overhead.
- **Count-Min Sketch + Heap** -- Uses a CMS to track all element frequencies and a min-heap of size k to maintain the top-k candidates. Elements are queried against the CMS, and if their estimated frequency exceeds the heap minimum, they are inserted. Simple to implement and widely used.
- **Lossy Counting** -- Divides the stream into fixed-size windows (epochs) and periodically prunes elements whose estimated count falls below a frequency threshold minus the current epoch number. Deterministic and provides strong guarantees but uses more memory than Space-Saving.
- **Misra-Gries Algorithm** -- A deterministic streaming algorithm that finds all elements with frequency greater than N/(k+1) using at most k counters. When a new element arrives and all counters are occupied by other elements, all counters are decremented by one and zeroed-out entries are removed.
- **Filtered Space-Saving** -- A hybrid approach that uses a Count-Min Sketch as a filter to decide whether an element is worth tracking in the Space-Saving data structure, reducing churn in the monitored set for streams with many low-frequency elements.
- **Distributed Top-K** -- Any of the above algorithms combined with a merge protocol. Local summaries are computed at each partition and merged at a coordinator. Both Space-Saving and CMS-based approaches support efficient merging.

## Key Concepts

- **Space-Saving algorithm** -- Maintains a fixed-size map of (element, count) pairs; when a new element arrives and the map is full, it evicts the element with the smallest count and reassigns the slot. The evicted count becomes a "floor" for the new element's true count, providing both an upper and lower bound on frequency. This makes it possible to report not just the top-k but also the maximum possible error for each element.
- **Count-Min Sketch + heap** -- Uses a CMS to track frequencies and a min-heap of size k to maintain the current top-k candidates. The CMS handles the frequency estimation with bounded error, while the heap ensures that only the k highest-frequency elements are retained. This decouples the frequency estimation problem from the top-k selection problem.
- **Lossy Counting** -- Divides the stream into fixed-size windows and periodically prunes elements whose estimated count falls below a threshold. While conceptually simple, it can use more memory than Space-Saving for the same error guarantee. Its main advantage is a straightforward implementation and well-understood theoretical properties.
- **Misra-Gries algorithm** -- A deterministic streaming algorithm that finds all elements with frequency > N/(k+1) using at most k counters. It is one of the earliest solutions to the heavy-hitter problem and serves as the theoretical foundation for the Space-Saving algorithm, which improves upon it by also tracking eviction counts.
- **Mergeable top-k** -- Both Space-Saving and CMS-based approaches can be merged across partitions, enabling distributed top-k computation. This is essential in production systems where data is sharded across multiple machines and a global view must be constructed from local summaries.
- **Applications** -- Trending topics, DDoS source detection, popular product ranking, cache admission policies, and search query analytics. Any system that needs to surface "the most popular X" in real time is effectively solving the heavy-hitters problem.

## Diagram

A frequency sketch estimates each item's count, and a small min-heap keeps only the current top-k candidates.

```mermaid
flowchart TD
    S["Event stream"] --> CMS["Count-Min Sketch: update counters"]
    CMS --> EST["Estimate count of item"]
    EST --> IN{"Item already in heap?"}
    IN -->|"yes"| UPD["Update its count"]
    IN -->|"no"| CMP{"Estimate > heap minimum?"}
    CMP -->|"yes"| SWAP["Evict minimum, insert item"]
    CMP -->|"no"| DROP["Ignore item"]
    UPD --> HEAP["Min-heap of size k"]
    SWAP --> HEAP
    HEAP --> OUT["Top-k report (merge per window or shard)"]
```

## Sample Code

The Space-Saving algorithm tracks k counters and replaces the smallest one when a new item arrives, guaranteeing true heavy hitters survive.

```python
import heapq


class SpaceSaving:
    def __init__(self, k: int):
        self.k = k
        self.counts: dict[str, int] = {}

    def add(self, item: str) -> None:
        if item in self.counts:
            self.counts[item] += 1
        elif len(self.counts) < self.k:
            self.counts[item] = 1
        else:
            # Evict the minimum counter; the newcomer inherits its count + 1,
            # so counts are overestimates by at most the evicted minimum
            victim = min(self.counts, key=self.counts.get)
            floor = self.counts.pop(victim)
            self.counts[item] = floor + 1

    def top(self, n: int):
        return heapq.nlargest(n, self.counts.items(), key=lambda kv: kv[1])


if __name__ == "__main__":
    import random

    random.seed(1)
    stream = ["a"] * 5000 + ["b"] * 3000 + ["c"] * 1500
    stream += [f"noise{i}" for i in range(5000)]   # long tail of rare items
    random.shuffle(stream)

    ss = SpaceSaving(k=10)
    for x in stream:
        ss.add(x)
    print(ss.top(3))   # a, b, c with counts at or slightly above the truth
```

## Lose the global winner in local rankings

Each shard returns only its most frequent item. A common runner-up can beat both local winners when counts are added. Preserve a wider candidate set before calculating exact global counts.

```python
from collections import Counter
a = Counter(x=9, z=8)
b = Counter(y=9, z=8)
print(a.most_common(1), b.most_common(1))
print((a + b).most_common(1))
```

```text
[('x', 9)] [('y', 9)]
[('z', 16)]
```

## Common Interview Questions

- Design a system to show the top 10 trending hashtags on a social media platform in real time. What data structures and algorithms would you use?
- Why is averaging top-k lists from multiple partitions incorrect? How do mergeable algorithms solve this?
- Compare the Space-Saving algorithm to the Count-Min Sketch + heap approach. What are the trade-offs in terms of memory, accuracy, and implementation complexity?
- How would you detect a DDoS attack using a heavy-hitters algorithm? What threshold would you set, and how would you handle the time dimension?
- An interviewer says "just use a hash map and sort." Why does that not work at scale, and what are the memory and latency implications?

## Real-World Examples

- **Twitter / X Trending Topics** -- Twitter's trending topics system uses a variant of heavy-hitter detection to identify hashtags and phrases that are experiencing a sudden surge in frequency relative to their baseline, combining frequency estimation with time-decay.
- **Cloudflare DDoS Protection** -- Cloudflare's edge network uses heavy-hitter algorithms to rapidly identify source IPs or request patterns responsible for volumetric attacks, enabling automatic mitigation within seconds of attack onset.
- **Redis Top-K (RedisBloom)** -- Redis provides a native Top-K probabilistic data structure via the RedisBloom module. It implements a variant of the Space-Saving algorithm, allowing developers to maintain a running top-k list with simple `TOPK.ADD` and `TOPK.LIST` commands.

## Review questions

**1. Why can a second counting pass still miss z?**

It cannot count a candidate omitted by every shard unless it revisits candidate discovery.

**2. What do larger candidate lists cost?**

More memory and network traffic. Compare recall against exact counts on a representative sample.

## Useful Links

- [Metwally et al. -- Efficient Computation of Frequent and Top-k Elements in Data Streams (Space-Saving paper)](https://www.cs.ucsb.edu/~suri/cs290/SpaceSaving.pdf)
- [Wikipedia -- Streaming Algorithm (Heavy Hitters)](https://en.wikipedia.org/wiki/Streaming_algorithm#Heavy_hitters)
- [Redis -- Top-K Filter in RedisBloom](https://redis.io/docs/data-types/probabilistic/top-k/)
- [Apache DataSketches -- Frequent Items](https://datasketches.apache.org/docs/Frequency/FrequentItemsOverview.html)
- [Cormode & Hadjieleftheriou -- Finding Frequent Items in Data Streams](https://dimacs.rutgers.edu/~graham/pubs/papers/cmencyc.pdf)
