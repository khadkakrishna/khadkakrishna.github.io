# Bloom Filters (with Code)

> **TLDR:** A Bloom filter is a space-efficient probabilistic data structure that can definitively say an element is NOT in a set, but may produce false positives when saying an element IS in the set.

## Description

- A Bloom filter solves a deceptively simple problem: quickly determine whether a query item is a member of a large set, using dramatically less memory (often 10-100x less) at the cost of occasional false positives.
- Critically, Bloom filters never produce false negatives: if the filter says an item is not in the set, it is guaranteed to be absent, making them invaluable as a first-pass filter that prevents expensive lookups.
- The mechanism is straightforward: a bit array of m bits (initially all zeros) and k independent hash functions are used -- to add an element, compute all k hashes and set those bit positions to 1.
- To query membership, compute the same k hash functions and check if all k bit positions are 1; if any bit is 0, the element is definitely not in the set.
- The false positive rate depends on the ratio of bit array size to stored elements and can be precisely controlled by choosing appropriate values of m and k.
- The sizing math is well-understood: to store 1 million elements with a 1% false positive rate, you need approximately 1.2 MB and 7 hash functions, compared to 16 MB for the actual elements or 50+ MB for a hash set.
- Bloom filters are ubiquitous in storage systems: Bigtable and Cassandra use them to avoid reading SSTables that do not contain a requested key, Chrome's Safe Browsing checks URLs against known malicious sites, and CDNs check whether objects are cached locally.
- In each case, the Bloom filter serves as a cheap, fast negative filter that eliminates unnecessary work.
- A standard Bloom filter cannot delete elements because clearing a bit would affect other elements sharing that position.
- Counting Bloom filters replace each bit with a counter to allow decrements, Cuckoo filters support deletion with often better space efficiency, and Quotient filters provide better cache locality, though the classic Bloom filter remains most widely deployed due to its simplicity.

## Types / Categories

- **Standard Bloom Filter:** The classic implementation with a fixed-size bit array and k hash functions. Supports insert and query operations only -- no deletion. Optimal for static or append-only sets where the number of elements is approximately known in advance.
- **Counting Bloom Filter:** Replaces each bit with a small counter (typically 4 bits), enabling deletion by decrementing counters instead of clearing bits. Uses 4x more memory than a standard Bloom filter but supports dynamic sets where elements are removed. Counter overflow is possible but extremely rare with 4-bit counters.
- **Cuckoo Filter:** Uses cuckoo hashing with fingerprints stored in a bucket array. Supports insertion, deletion, and lookup. Often more space-efficient than Counting Bloom filters and can achieve lower false positive rates for the same memory budget. The trade-off is more complex implementation and a maximum capacity after which insertions fail.
- **Scalable Bloom Filter:** Dynamically grows by adding additional bit arrays as elements are inserted beyond the initial capacity. Each new layer has a tighter false positive rate to maintain the overall target. Useful when the total number of elements is unknown at creation time.
- **Partitioned (Blocked) Bloom Filter:** Divides the bit array into k partitions, with each hash function addressing only its own partition. This improves cache locality during lookups (each partition fits in a cache line) and simplifies parallel implementation, at a slight cost to false positive rate compared to the standard design.

## Key Concepts

- **Bit array and hash functions:** The Bloom filter's core data structure is an array of m bits and k hash functions, each mapping an element to a position in the bit array (0 to m-1). In practice, you do not need k independent hash functions -- Kirsch and Mitzenmacher proved that two hash functions (e.g., MurmurHash and xxHash) can be linearly combined as `h_i(x) = h1(x) + i * h2(x)` to generate k derived hashes with no increase in false positive rate. This "double hashing" technique simplifies implementation and improves performance.
- **False positive rate:** The probability of a false positive after inserting n elements into a Bloom filter with m bits and k hash functions is approximately `(1 - e^(-kn/m))^k`. This formula enables precise capacity planning: a system architect can calculate exactly how much memory is needed for a desired false positive rate and expected element count. For example, 10 bits per element with 7 hash functions yields approximately a 0.82% false positive rate. Doubling the bits per element (to 20) reduces the false positive rate to approximately 0.007%.
- **No deletion in standard Bloom filters:** A bit set to 1 may have been set by multiple different elements. Clearing it when one element is "removed" would create false negatives for the other elements that also hash to that position. False negatives violate the Bloom filter's fundamental guarantee and can cause correctness bugs in systems that rely on the "definitely not in set" property. This is why Counting Bloom filters exist -- they track how many elements contributed to each position and only clear it when the count reaches zero.
- **Real-world applications and deployment:** In Apache Cassandra, each SSTable has an associated Bloom filter stored in memory. When a read request arrives, Cassandra checks the Bloom filter for each SSTable before performing a disk read. With a 1% false positive rate, 99% of unnecessary disk reads are eliminated, and the remaining 1% incur only the cost of a wasted disk seek. Google's Bigtable uses the same pattern. In networking, Bloom filters are used in routing tables, duplicate detection, and distributed caching coordination. Redis provides a native Bloom filter module for applications that need a shared, networked Bloom filter.
- **Sizing and capacity planning:** Proper sizing is critical because an undersized Bloom filter has an unacceptably high false positive rate, while an oversized one wastes memory. The sizing formula gives a clear relationship: to halve the false positive rate, add approximately 1.44 bits per element. A practical rule of thumb is 10 bits per element for a ~1% false positive rate. For a system expecting 100 million elements at 1% FPR, the Bloom filter requires approximately 120 MB -- a tiny fraction of the memory that would be needed to store the elements themselves, and easily held in RAM even on modest hardware.
- **Hash function selection and performance:** The hash functions used in a Bloom filter must be fast and produce well-distributed outputs, but they do not need to be cryptographically secure. MurmurHash3, xxHash, and FNV-1a are common choices. Since a single lookup evaluates k hash functions and checks k bit positions, the total lookup cost is O(k) -- typically 3-10 hash computations and memory accesses. For cache-optimized implementations, the bit positions should be computed to fall within the same cache line when possible, which is the motivation behind partitioned (blocked) Bloom filter designs.

## Diagram

Inserting sets k bits in a bit array, and a lookup reports "definitely not present" if any of its k bits is zero.

```mermaid
flowchart LR
    subgraph INS["Insert 'apple'"]
        I["apple"] --> H1["h1 = 1"]
        I --> H2["h2 = 4"]
        I --> H3["h3 = 7"]
    end
    subgraph ARR["Bit array (m = 10)"]
        direction LR
        B0["0: 0"] --- B1["1: 1"] --- B2["2: 0"] --- B3["3: 0"] --- B4["4: 1"] --- B5["5: 0"] --- B7["7: 1"]
    end
    H1 --> B1
    H2 --> B4
    H3 --> B7
    Q["Query 'pear': bits 2, 4, 7"] --> B2
    B2 -->|"bit 2 is 0"| NO["Definitely not present"]
```

## Sample Code

This Python Bloom filter sizes itself from the expected item count and target false-positive rate using the standard formulas.

```python
import hashlib
import math

class BloomFilter:
    def __init__(self, expected_items: int, fp_rate: float = 0.01):
        # m = -n ln(p) / (ln 2)^2 ; k = (m / n) ln 2
        self.m = math.ceil(-expected_items * math.log(fp_rate) / math.log(2) ** 2)
        self.k = max(1, round(self.m / expected_items * math.log(2)))
        self.bits = bytearray((self.m + 7) // 8)

    def _positions(self, item: str):
        # Double hashing: derive k indexes from two base hashes
        d = hashlib.sha256(item.encode()).digest()
        h1 = int.from_bytes(d[:8], "big")
        h2 = int.from_bytes(d[8:16], "big") | 1
        return ((h1 + i * h2) % self.m for i in range(self.k))

    def add(self, item: str) -> None:
        for p in self._positions(item):
            self.bits[p >> 3] |= 1 << (p & 7)

    def might_contain(self, item: str) -> bool:
        return all(self.bits[p >> 3] & (1 << (p & 7)) for p in self._positions(item))

if __name__ == "__main__":
    bf = BloomFilter(expected_items=100_000, fp_rate=0.01)
    for i in range(100_000):
        bf.add(f"user{i}")
    print(f"{bf.m / 8 / 1024:.0f} KiB, k={bf.k}")                # ~117 KiB, k=7
    fp = sum(bf.might_contain(f"other{i}") for i in range(10_000)) / 10_000
    print(f"measured false positive rate: {fp:.2%}")           # close to 1%
```

## Construct a false positive by hand

Use precomputed bit positions to isolate the membership test. Two inserted keys collectively set every bit required by an absent third key. A positive answer must be verified when exact membership matters.

```python
bits = set()
for positions in [(1, 4), (2, 5)]:
    bits.update(positions)
for query in [(1, 5), (1, 6)]:
    print(set(query).issubset(bits))
```

```text
True
False
```

## Common Interview Questions

- **"Explain how a Bloom filter works and when you would use one."** A Bloom filter uses a bit array and multiple hash functions to test set membership. Inserting an element sets k bit positions; querying checks those same positions. If any bit is 0, the element is definitely absent. If all are 1, it is probably present (with a configurable false positive rate). Use cases include database read optimization (avoiding disk reads for absent keys), deduplication (detecting already-seen items in a stream), and security (checking URLs against blocklists). The key value proposition is extreme space efficiency for membership testing.
- **"A Bloom filter says an element is in the set. Can you be sure?"** No -- this is the fundamental property of Bloom filters. A positive result means "probably in the set" with a false positive probability determined by the filter's size and load. The only certain result is a negative: if the filter says an element is absent, it is guaranteed to be absent. This asymmetry is why Bloom filters are used as negative filters (eliminating definitely-absent queries) rather than as authoritative membership tests.
- **"How would you size a Bloom filter for 10 billion elements with a 0.1% false positive rate?"** Using the formula m = -(n * ln(p)) / (ln(2))^2: m = -(10^10 * ln(0.001)) / (0.693)^2 = approximately 143.8 billion bits = 17.97 GB. The optimal number of hash functions is k = (m/n) * ln(2) = approximately 10. This is a significant amount of memory but still orders of magnitude less than storing 10 billion actual elements. If 18 GB is too much, you could accept a higher false positive rate (1% would require only 12 GB) or partition the Bloom filter across multiple machines.
- **"Why can you not delete elements from a standard Bloom filter? What alternatives exist?"** Deletion requires clearing bits, but multiple elements may hash to the same bit position. Clearing a bit could create a false negative for another element, violating the Bloom filter's core guarantee. Alternatives: Counting Bloom filters replace bits with counters (allowing decrement), Cuckoo filters store fingerprints in a hash table that supports deletion, and rebuilding the Bloom filter periodically from the source of truth (if one exists) effectively handles deletions at the cost of a periodic rebuild.
- **"How does Cassandra use Bloom filters to optimize reads?"** Each SSTable (immutable sorted file) in Cassandra has an associated Bloom filter loaded in memory. When a read query arrives for a key, Cassandra checks the Bloom filter for each SSTable. If the Bloom filter says the key is not in an SSTable, that SSTable is skipped entirely (no disk I/O). Only SSTables whose Bloom filters return positive are actually read from disk. With a 1% false positive rate and hundreds of SSTables, this eliminates the vast majority of unnecessary disk reads, transforming what would be a costly multi-file scan into typically 1-2 targeted disk reads.

## Real-World Examples

- **Google Bigtable's SSTable Filters:** Google's Bigtable paper describes using Bloom filters to reduce the number of disk accesses for read operations. Each SSTable is paired with an in-memory Bloom filter. When a tablet server handles a read, it checks Bloom filters to identify which SSTables might contain the requested row. Google reported that Bloom filters significantly reduced the number of disk seeks, particularly for rows that do not exist -- a common case in many workloads. This optimization has been adopted by virtually every LSM-tree-based storage system, including LevelDB, RocksDB, HBase, and Cassandra.
- **Chrome Safe Browsing:** Google Chrome uses a local Bloom filter to check every URL the user visits against a set of known malicious URLs. The Bloom filter is downloaded and updated periodically (it compresses to a few megabytes). If a URL tests negative against the Bloom filter, it is guaranteed safe and no network request is needed. Only URLs that test positive (including false positives) are sent to Google's servers for a full check. This design protects user privacy (most URLs are never sent to Google) while maintaining security (no malicious URL is missed).
- **Medium's Recommendation Deduplication:** Medium uses Bloom filters to track which articles a user has already seen, preventing the recommendation system from showing the same article twice. Each user has a Bloom filter that is updated as they view articles. When generating recommendations, candidate articles are checked against the user's Bloom filter, and any that test positive (already seen or false positive) are filtered out. The occasional false positive means a user might miss a recommendation they have not seen, but this is far less disruptive than showing duplicates, and the memory savings over maintaining a full set per user are enormous at scale.

## Review questions

**1. Why can the second lookup skip storage?**

Bit six is unset. With complete insertion and no unsafe deletions an inserted key could not lack that bit.

**2. Why avoid clearing shared bits on delete?**

Another key may depend on them. Use counts with correct deletion bookkeeping or rebuild from live records.

## Useful Links

- [Wikipedia: Bloom filter](https://en.wikipedia.org/wiki/Bloom_filter)
- [Google Bigtable Paper (Bloom filter usage)](https://research.google/pubs/pub27898/)
- [Medium: Bloom Filters by Example](https://llimllib.github.io/bloomfilter-tutorial/)
- [Redis: Bloom Filter Module](https://redis.io/docs/data-types/probabilistic/bloom-filter/)
- [Cassandra: Bloom Filters](https://cassandra.apache.org/doc/latest/cassandra/operating/bloom_filters.html)
