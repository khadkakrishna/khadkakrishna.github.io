# Autocomplete (asked in: Google, Amazon, LinkedIn)

> **TLDR:** Autocomplete predicts and displays query completions as the user types, reducing typing effort and guiding users toward popular, well-formed queries -- it is one of the most frequently asked system design interview topics.

## Description

- Autocomplete (also called typeahead or search suggestions) displays a dropdown of suggested query completions as a user types into a search box, reducing keystrokes and helping users formulate effective queries.
- It also serves to surface popular and trending searches and steer users away from queries that would return poor results.
- The feature appears deceptively simple, but designing it at scale involves substantial challenges in data structures, real-time data processing, ranking, personalization, and content safety.
- The classic data structure is the trie (prefix tree), where each node represents a character and paths from root to leaves represent complete query strings. Each node is augmented with a precomputed list of the top-k most popular completions for that prefix.
- Serving a suggestion request is an O(prefix-length) lookup followed by reading a precomputed list -- fast enough for the sub-50ms latency targets autocomplete requires. At scale, the trie must be sharded by prefix range with aggressive caching.
- Ranking is what separates a good autocomplete from a great one. Production systems blend historical query frequency, recency, trending score, personalization, geographic relevance, and business rules.
- The ranking model must be updated in near-real-time to reflect trending queries; a system that takes hours to surface breaking news in its suggestions provides a poor user experience.
- Safety and content filtering are critical since autocomplete proactively suggests queries. Suggestions must be filtered for offensive content, hate speech, legally restricted terms, and personally identifiable information.
- Companies like Google have faced public scrutiny over inappropriate autocomplete suggestions, making content safety a non-negotiable aspect of the system.
- The data pipeline ingests query logs from all users, aggregates them in near-real-time (using Kafka + Flink), and applies sampling and differential privacy techniques for user privacy.
- This pipeline must handle billions of queries per day and produce updated suggestions within minutes of a query pattern emerging.

## Types / Categories

- **Prefix-Based Autocomplete**: Matches queries that start with the typed prefix; the most common type, powered by tries or sorted arrays.
- **Infix / Substring Autocomplete**: Matches queries containing the typed string anywhere, not just at the beginning; useful for product names and entity search.
- **Personalized Autocomplete**: Blends global suggestion popularity with the individual user's search history and preferences.
- **Entity-Aware Autocomplete**: Recognizes typed text as references to known entities (people, places, products) and suggests entity cards rather than raw query strings.
- **Trending Autocomplete**: Prioritizes queries that are experiencing a sudden spike in popularity, surfacing breaking news and events.

## Key Concepts

- **Trie (prefix tree)**: The classic data structure for autocomplete. Each path from root to a node represents a prefix, and nodes store the top-k completions by frequency or score, enabling O(prefix-length) lookup. At scale, the trie is sharded across machines and heavily cached for popular short prefixes.

- **Precomputed top-k**: Rather than traversing the entire subtree at query time, each trie node stores a precomputed list of the most popular completions for that prefix. This makes lookups fast and cache-friendly, but requires periodic rebuilding as query popularity shifts.

- **Ranking signals**: Suggestions are ranked by a combination of query frequency, recency, personalization (user's past queries), trending score, geographic relevance, and business rules (promoted or suppressed queries). The ranking formula is the primary differentiator between basic and high-quality autocomplete systems.

- **Data collection and aggregation**: Query logs are aggregated in near-real-time (using Kafka + Flink or similar) to update suggestion frequencies. Sampling and differential privacy techniques protect individual user privacy while maintaining aggregate accuracy. The pipeline must handle billions of queries per day.

- **Freshness for trending queries**: A real-time pipeline detects rapidly rising queries (e.g., breaking news, viral events) and injects them into the suggestion model within minutes, not hours. This typically uses a separate fast path that bypasses the normal batch aggregation.

- **Filtering and safety**: Suggestions must be filtered for offensive content, legally restricted terms, and personally identifiable information before being shown to users. Because autocomplete proactively suggests queries, the content safety bar is higher than for reactive search results.

- **Latency requirements**: Autocomplete must respond in under 50ms to feel instantaneous. This drives architectural decisions: aggressive caching (CDN-level and application-level), prefix-based sharding, and serving from in-memory data structures. Every keystroke triggers a new request, so the system must handle extremely high QPS.

## Diagram

Keystrokes are served from a cache or an in-memory prefix trie with precomputed top-k lists, while a streaming pipeline aggregates query logs and rebuilds the trie in the background.

```mermaid
flowchart LR
    User["User types a prefix"] --> CDN["CDN and app cache"]
    CDN -->|"miss"| Trie["Trie shard by prefix range (in memory)"]
    Trie --> Filter["Safety and blocklist filter"]
    Filter --> User
    User -.->|"submitted queries"| Kafka["Kafka query log"]
    Kafka --> Flink["Flink: aggregate counts, detect trends"]
    Flink --> Build["Trie builder: top-k per node"]
    Build -->|"swap snapshot"| Trie
```

## Sample Code

A trie where every node stores a precomputed top-k list of completions, so a lookup is O(prefix length) with no subtree traversal.

```python
import heapq

class Node:
    __slots__ = ("children", "top")
    def __init__(self):
        self.children = {}
        self.top = []                        # min-heap of (score, query), size <= k

class AutocompleteTrie:
    def __init__(self, k=3):
        self.root = Node()
        self.k = k

    def insert(self, query, score):
        node = self.root
        for ch in query:
            node = node.children.setdefault(ch, Node())
            self._offer(node, score, query)  # update top-k on every node along the path

    def _offer(self, node, score, query):
        # Drop any older entry for the same query, then keep only the k best
        node.top = [(s, q) for s, q in node.top if q != query]
        heapq.heappush(node.top, (score, query))
        if len(node.top) > self.k:
            heapq.heappop(node.top)          # evict the lowest score

    def suggest(self, prefix):
        node = self.root
        for ch in prefix:
            node = node.children.get(ch)
            if node is None:
                return []
        return [q for _, q in sorted(node.top, reverse=True)]

trie = AutocompleteTrie(k=3)
for q, freq in [("system design", 900), ("system design interview", 700),
                ("systemd", 300), ("sysadmin", 150), ("system of a down", 500)]:
    trie.insert(q, freq)
print(trie.suggest("sys"))   # three most popular completions
print(trie.suggest("syst"))
```

## Reuse the previous prefix range

Sorted terms with the same prefix are adjacent. As the user types another letter, search only the previous candidate range. This small reference implementation filters directly so the narrowing is easy to see.

```python
terms = ["car", "card", "cat", "dog"]
for prefix in ["c", "ca", "car", "card"]:
    terms = [t for t in terms if t.startswith(prefix)]
    print(prefix, terms)
```

```text
c ['car', 'card', 'cat']
ca ['car', 'card', 'cat']
car ['car', 'card']
card ['card']
```

## Common Interview Questions

- How would you design an autocomplete system that serves suggestions in under 50 milliseconds for billions of queries per day?
- How do you update autocomplete suggestions in near-real-time to reflect trending queries?
- What data structure would you use for prefix matching at scale, and how would you shard it?
- How would you add personalization to autocomplete without compromising latency?
- How do you handle offensive or inappropriate autocomplete suggestions?

## Real-World Examples

- **Google Search Autocomplete**: Serves suggestions for billions of queries per day, combining historical frequency, trending signals, personalization, and geographic relevance. Google uses a real-time pipeline to inject trending queries within minutes of a spike in search volume.
- **Amazon Product Search**: Autocomplete suggests product names, categories, and brands as users type, using product catalog data and purchase signals in addition to query frequency to rank suggestions.
- **LinkedIn Typeahead**: Suggests people, companies, jobs, and skills as users type, combining entity-aware autocomplete (recognizing known entities) with traditional query suggestion based on search logs.

## Review questions

**1. Why does backspace require special handling?**

A shorter prefix can bring back discarded terms. Restore an earlier range or query the full index.

**2. What if responses arrive out of order?**

Associate results with the active query revision and discard superseded responses.

## Useful Links

- [System Design Interview -- Design Autocomplete / Typeahead (Alex Xu)](https://bytebytego.com/)
- [Google -- How Autocomplete Works in Google Search](https://blog.google/products/search/how-google-autocomplete-works-search/)
- [Trie -- Wikipedia](https://en.wikipedia.org/wiki/Trie)
- [Prefixy -- Building Autocomplete at Scale (Engineering Blog)](https://medium.com/@prefixy/how-we-built-prefixy-a-scalable-prefix-search-service-for-powering-autocomplete-c20f98e2eff1)
- [LinkedIn Engineering -- Building Typeahead Search](https://engineering.linkedin.com/search/did-you-mean-search)
