# Seen Filtering: Bloom vs Exact Sets

> **TLDR:** Seen filtering prevents showing users the same item twice by checking membership against previously-seen items, with the core trade-off being between Bloom filters (compact and probabilistic, allowing rare false positives) and exact sets (precise but memory-intensive).

## Description

- "Don't show the user the same item twice" is a deceptively simple requirement that appears in nearly every feed, recommendation, and ad-serving system.
- Whether it is a social media timeline, a dating app's swipe deck, a news feed, or a programmatic ad auction, the system must efficiently track which items each user has already seen and filter them from future results.
- At scale -- millions of users, each having seen thousands to millions of items -- this seen filtering becomes a significant engineering challenge involving trade-offs between memory usage, accuracy, latency, and system complexity.
- An exact set (hash set, bitmap, or sorted set) stores every seen item ID and provides deterministic membership answers: if an item has been seen, it will always be correctly identified, and if it has not, it will never be incorrectly marked as seen. The cost is memory: storing 64-bit item IDs in a hash set requires at least 64 bits per element plus hash table overhead, so a user who has seen 1 million items requires roughly 12-16 MB of storage.
- Bloom filters offer a radically more compact alternative. A Bloom filter is a probabilistic set that can answer "definitely not in set" or "possibly in set." False positives are possible (the filter may incorrectly report that an item has been seen), but false negatives are impossible (a truly seen item will always be correctly filtered).
- A Bloom filter configured for a 1% false positive rate uses approximately 10 bits per element regardless of element size, so the same 1-million-item seen set requires only about 1.2 MB -- a 10x reduction in memory compared to an exact set.
- The choice between Bloom filters and exact sets depends on the application's tolerance for errors and its memory budget.
- In a social media feed, a 1% false positive rate means roughly 1 in 100 new posts might be incorrectly suppressed -- generally acceptable since the user would never know they missed it.
- In an ad-serving system where every impression has revenue value, even a 0.1% false positive rate translates to lost revenue and might not be acceptable.
- In a dating app, missing a potential match due to a false positive could be a poor user experience, so exact sets may be preferred despite the higher memory cost.
- Seen filters are inherently per-user data structures that grow as users interact with more items. This growth must be managed through rotation and expiry policies: periodically discard old seen data, use time-windowed Bloom filters, or use counting Bloom filters or Cuckoo filters that support deletion of individual elements.
- Storage location matters for latency. The seen filter must be consulted on every feed load or recommendation request, so it needs to be fast. Common strategies include storing per-user Bloom filters in Redis (using the RedisBloom module), keeping them in application-server memory with periodic persistence, embedding them in cookies for client-side filtering, or caching them in a local LRU cache with a backing store in a database or object storage.

## Types / Categories

- **Bloom Filter** -- a bit array with multiple hash functions; supports insert and query but not deletion; false positives possible, false negatives impossible; approximately 10 bits per element at 1% FPR.
- **Counting Bloom Filter** -- replaces each bit with a counter, enabling deletion at the cost of 3-4x more memory; useful when items can be "unseen" (e.g., content retraction).
- **Cuckoo Filter** -- uses cuckoo hashing to store fingerprints; supports deletion, offers slightly better space efficiency than Bloom filters at low FPR, and provides faster lookups due to cache-friendly memory access patterns.
- **Exact Hash Set** -- stores every item ID in a hash table; deterministic answers with no false positives; requires 64+ bits per element plus overhead.
- **Bitmap / Bitset** -- assigns each item a sequential integer ID and uses a bit array; extremely space-efficient (1 bit per item in the global ID space) but requires a dense, sequential ID assignment scheme.
- **Time-windowed Hybrid** -- uses an exact set for recent items (last few hours) and a Bloom filter for older items, combining precision where it matters most with memory efficiency for the long tail.

## Key Concepts

- **Bloom filter** -- a space-efficient probabilistic set that can answer "possibly in set" or "definitely not in set"; false positives are possible (user might miss a genuinely new item), but false negatives are not. The filter consists of a bit array of m bits and k independent hash functions; inserting an element sets k bits, and querying an element checks whether all k bits are set.
- **Exact set (hash set / bitmap)** -- stores every seen item ID and returns precise membership answers; requires more memory but guarantees no false positives. Hash sets are the simplest to implement but have the highest per-element memory overhead; bitmaps are more efficient when IDs are dense integers.
- **Space trade-off** -- a Bloom filter with 1% false-positive rate uses approximately 10 bits per element; an exact set of 64-bit IDs uses 64 bits per element (6x more), plus hash-table overhead. At scale (millions of users, each with thousands of seen items), this difference translates to terabytes of storage savings.
- **Per-user vs. shared filter** -- each user has their own seen filter (stored in Redis, a cookie, or a local cache); shared global filters are used for content deduplication (e.g., detecting duplicate URLs in a news aggregator). The per-user filter is the dominant use case in recommendation systems.
- **Rotation and expiry** -- seen filters grow over time; periodically rotate (e.g., keep only the last 30 days) or use a counting Bloom filter that supports deletions. A common pattern is to maintain two Bloom filters (current and previous period), query both, insert into the current one, and discard the oldest when a new period begins.
- **Cuckoo filter alternative** -- supports deletion and offers slightly better space efficiency than a Bloom filter at low false-positive rates. Cuckoo filters use cuckoo hashing with fingerprints stored in a bucket array, achieving approximately 12 bits per element at 0.1% FPR, which is better than the 14.4 bits a Bloom filter would need at the same rate.
- **False positive impact analysis** -- the cost of a false positive varies dramatically by application. In a news feed, it means one missed post (low cost). In ad serving, it means lost ad revenue (medium cost). In a dating app, it could mean a missed match (high cost). The acceptable FPR should be set based on this impact analysis, not just on memory savings.

## Diagram

Each candidate item is checked against the user's seen filter before display; a Bloom miss is a guaranteed new item, while a hit may rarely be a false positive.

```mermaid
flowchart TD
    CAND["Candidate items from ranker"] --> CHK{"In user's seen filter?"}
    CHK -- "definitely not" --> SHOW["Show item"]
    CHK -- "possibly yes" --> SKIP["Skip item (rare false positive loses a new item)"]
    SHOW --> ADD["Add item ID to seen filter"]
    ADD --> STORE[("Per-user filter in Redis")]
    STORE --> ROT{"Filter older than window?"}
    ROT -- yes --> NEW["Rotate: drop oldest filter, start new one"]
    ROT -- no --> CHK
    NEW --> CHK
```

## Sample Code

A minimal Bloom filter sized from the target false-positive rate, with an empirical check against an exact set.

```python
import hashlib
import math

class BloomFilter:
    def __init__(self, expected_items: int, fp_rate: float = 0.01):
        # Optimal bits m = -n ln(p) / (ln 2)^2 ; optimal hashes k = (m/n) ln 2
        self.m = math.ceil(-expected_items * math.log(fp_rate) / math.log(2) ** 2)
        self.k = max(1, round(self.m / expected_items * math.log(2)))
        self.bits = bytearray((self.m + 7) // 8)

    def _positions(self, item: str):
        digest = hashlib.blake2b(item.encode(), digest_size=16).digest()
        h1 = int.from_bytes(digest[:8], "big")
        h2 = int.from_bytes(digest[8:], "big") | 1  # odd step avoids degenerate cycles
        return ((h1 + i * h2) % self.m for i in range(self.k))  # double hashing

    def add(self, item: str):
        for p in self._positions(item):
            self.bits[p >> 3] |= 1 << (p & 7)

    def __contains__(self, item: str):
        return all(self.bits[p >> 3] & (1 << (p & 7)) for p in self._positions(item))

N = 20_000
seen_exact = {f"post:{i}" for i in range(N)}   # exact set: ~64+ bits per ID plus overhead
bloom = BloomFilter(N, fp_rate=0.01)
for item in seen_exact:
    bloom.add(item)

assert all(item in bloom for item in seen_exact)  # no false negatives, ever
unseen = [f"post:{i}" for i in range(N, N + N)]
fp = sum(item in bloom for item in unseen) / len(unseen)
print(f"bits/item={bloom.m / N:.1f}, k={bloom.k}, false-positive rate={fp:.3%}")
```

## Quantify a mistaken suppression

A feed has four candidates and one previously viewed item. A probabilistic filter reports an extra positive. Compare suppressing all positives with verifying them against an exact recent-history set.

```python
items = [1, 2, 3, 4]
seen, maybe = {1}, {1, 3}
print([x for x in items if x not in maybe])
print([x for x in items if x not in maybe or x not in seen])
```

```text
[2, 4]
[2, 3, 4]
```

## Common Interview Questions

- You are designing a social media feed for 500 million users. Each user has seen an average of 10,000 posts. How would you implement seen filtering, and what data structure would you choose?
- Compare Bloom filters and Cuckoo filters for seen filtering -- when would you choose each?
- How would you handle the growth of per-user Bloom filters over time? Describe your rotation and expiry strategy.
- What is the impact of a 1% false positive rate in a recommendation system, and how would you measure it?
- How would you design a seen-filtering system that works across multiple microservices in a distributed architecture?

## Real-World Examples

- **Instagram** -- uses seen filtering in its Explore feed to avoid showing users content they have already interacted with, employing Bloom filters stored in a distributed cache to efficiently check millions of seen-item sets with minimal memory overhead.
- **LinkedIn** -- implements a multi-layer seen-filtering architecture for its news feed, combining short-term exact sets (for items seen in the current session) with longer-term Bloom filters (for items seen in previous sessions) to balance precision and memory usage.
- **Twitter/X** -- uses probabilistic data structures for timeline deduplication, ensuring that when a tweet appears in multiple relevance buckets (chronological, algorithmic, topic-based), it is shown to the user only once.

## Review questions

**1. What did the false positive cost?**

Item three lost a legitimate first exposure.

**2. When should you pay for exact verification?**

When missing an unseen item has significant impact, such as a required notice, or the candidate pool is very small.

## Useful Links

- [Wikipedia -- Bloom Filter](https://en.wikipedia.org/wiki/Bloom_filter)
- [Redis -- Bloom Filter in RedisBloom](https://redis.io/docs/data-types/probabilistic/bloom-filter/)
- [Instagram Engineering -- Feed Deduplication](https://instagram-engineering.com/)
- [Fan et al. -- Cuckoo Filter (paper)](https://www.cs.cmu.edu/~dga/papers/cuckoo-conext2014.pdf)
- [Apache DataSketches -- Theta Sketch (set operations)](https://datasketches.apache.org/docs/Theta/ThetaSketchFramework.html)
