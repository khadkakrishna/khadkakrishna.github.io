# Hashtag Extraction and Tag Store

> **TLDR:** Hashtag extraction parses user-generated content to identify tags, stores them in inverted and forward indexes, and enables features like trending topics, tag-based exploration, and autocomplete at scale.

## Description

- Hashtags turn unstructured text into navigable, searchable categories and are now a fundamental feature of nearly every social platform since originating on Twitter in 2007.
- The system must extract hashtags from user-generated content in real time, store the tag-to-content mapping efficiently, and support queries like "trending tags" and "all posts with #systemdesign" at scale.
- The extraction pipeline scans post text for `#word` patterns using a regex or NLP tokenizer, normalizes them (lowercasing, stripping punctuation, handling Unicode), and emits (tag, post_id) pairs.
- Normalization is critical for merging variants like `#SystemDesign`, `#systemdesign`, and `#SYSTEMDESIGN` into a single canonical tag, with additional complexity for non-Latin scripts and word-boundary detection.
- Storage involves two complementary indexes: an inverted index mapping each tag to an ordered list of post IDs (for the "explore tag" page), and a forward index storing tags per post (for display and editing).
- These indexes can live in different storage systems -- the inverted index in Elasticsearch or Cassandra, while the forward index is co-located with the post record in the primary database.
- Trending computation counts tag occurrences in a sliding time window, but the most useful algorithms rank by velocity (rate of increase relative to baseline) rather than absolute count.
- Streaming counters, Count-Min Sketches, and time-decayed counters are common approaches for trending computation at scale.
- Hot tags like `#WorldCup` can generate millions of writes per minute to a single partition, requiring mitigation through sharding by tag hash, aggressive caching, and write-behind buffers.
- Read-side caching is equally important -- a trending tag page may receive millions of views per second, so serving from cache with periodic refresh is essential.

## Types / Categories

- **User-created hashtags** -- Manually typed by users in post text (e.g., `#travel`). These are the most common type and require extraction, normalization, and deduplication.
- **System-generated tags** -- Automatically inferred from content using NLP, image recognition, or topic modeling. These are not visible as `#` tags in the text but power recommendation and discovery features.
- **Branded/promoted hashtags** -- Tags associated with advertising campaigns (e.g., `#JustDoIt`). These may have special rendering, landing pages, or analytics dashboards and are often pre-registered in the system.
- **Event hashtags** -- Tags associated with live events (e.g., `#SuperBowl2026`). These have extremely bursty traffic patterns and require special handling for trending and capacity planning.
- **Location hashtags** -- Tags that encode geographic information (e.g., `#NYC`, `#Tokyo`). Some platforms link these to location-based explore pages.
- **Challenge/trend hashtags** -- Tags associated with viral challenges (e.g., `#IceBucketChallenge`). These combine high velocity with user-generated-content moderation concerns.

## Key Concepts

- **Extraction pipeline** -- A regex or NLP tokenizer scans post text for `#word` patterns, normalizes them (lowercase, strip punctuation, handle Unicode), and emits (tag, post_id) pairs. The pipeline must handle edge cases like hashtags at the end of sentences, hashtags with numbers, and nested or concatenated words (CamelCase parsing is sometimes used for accessibility). This pipeline typically runs as a synchronous step during post creation, with results written to both the forward and inverted indexes.
- **Tag-to-post inverted index** -- Stores a mapping from each tag to an ordered list of post IDs (by recency); this powers the "explore tag" page. The index must support efficient pagination (cursor-based, not offset-based) and may be partitioned by tag hash for write scalability. For extremely popular tags, the index can grow to billions of entries, so time-windowed partitioning (e.g., one partition per day) enables efficient pruning.
- **Post-to-tags forward index** -- Stores the set of tags for each post alongside the post record for display and editing. When a user edits a post and adds or removes a tag, the forward index is updated first, and then the inverted index is patched asynchronously. This two-index approach avoids costly joins at read time.
- **Trending computation** -- Count tag occurrences in a sliding time window (e.g., last hour) using a streaming counter or sketch; rank by velocity (rate of increase) rather than absolute count. Count-Min Sketches provide approximate counts with bounded error using sub-linear memory, making them practical for tracking millions of tags. Time-decayed scoring (exponential decay with a half-life) smooths out spikes and avoids stale tags lingering on the trending list.
- **Autocomplete** -- A prefix trie or search index over known tags powers the typeahead when a user types `#sys...`. The index is weighted by tag popularity so that common tags rank higher. Updates flow asynchronously from the tag store, and the autocomplete index is typically served from an in-memory data structure or a dedicated low-latency search cluster.
- **Hot-tag mitigation** -- A viral tag can generate massive write and read load on a single partition. Shard the inverted index by tag hash, use write-behind buffers to batch updates, and cache popular tag pages aggressively. Some systems also implement rate limiting on tag-page queries and use pre-computed snapshots for the top-N posts under a trending tag.

## Diagram

A new post is parsed for hashtags, written to the forward and inverted indexes, and streamed into a windowed counter that feeds trending and autocomplete.

```mermaid
flowchart LR
    POST["New post"] --> EX["Extractor: regex and normalize"]
    EX -->|"tags per post"| FWD[("Forward index: post to tags")]
    EX -->|"tag, post_id pairs"| Q["Event stream"]
    Q --> INV[("Inverted index: tag to post ids (sharded by tag hash)")]
    Q --> CNT["Sliding-window counter"]
    CNT --> TR["Trending: velocity vs baseline"]
    Q --> AC["Autocomplete trie / search index"]
    INV --> EXPLORE["Explore tag page (cached)"]
    TR --> CACHE["Trending cache"]
```

## Sample Code

Hashtag extraction with Unicode-aware normalization, plus a simple velocity-based trending score over time buckets.

```python
import re
import unicodedata
from collections import Counter, defaultdict

# '#' preceded by start or non-word char, followed by Unicode letters/digits/underscore
HASHTAG = re.compile(r"(?:^|(?<=\W))#(\w{1,100})", re.UNICODE)

def extract_tags(text: str) -> set[str]:
    tags = set()
    for m in HASHTAG.finditer(text):
        tag = unicodedata.normalize("NFKC", m.group(1)).casefold()  # merge #SystemDesign / #systemdesign
        if not tag.isdigit():                                       # ignore "#1"
            tags.add(tag)
    return tags

# bucket (minute) -> Counter of tags; a real system would use a stream processor or sketch
buckets: dict[int, Counter] = defaultdict(Counter)

def ingest(post_id: int, text: str, minute: int):
    for tag in extract_tags(text):
        buckets[minute][tag] += 1       # inverted index write would also happen here

def velocity(tag: str, now: int, window: int = 5, baseline: int = 60) -> float:
    recent = sum(buckets[m][tag] for m in range(now - window + 1, now + 1)) / window
    base = sum(buckets[m][tag] for m in range(now - baseline, now - window + 1)) / (baseline - window)
    return recent / (base + 1.0)        # +1 smoothing so new tags don't divide by zero

ingest(1, "Loving the #WorldCup! #worldcup2026 #1", 100)
ingest(2, "Goal!!! #WorldCup", 100)
print(extract_tags("Prep for #SystemDesign interviews, #systemdesign."))  # {'systemdesign'}
print(velocity("worldcup", 100))
```

## Deduplicate tags within one post

A post spells the same tag twice and uses mixed case. Count distinct post-tag relationships before updating a trending index. This deliberately small tokenizer supports word characters after a hash.

```python
import re
posts = ["#Spark #spark", "#SQL #Spark"]
pairs = {(tag.casefold(), i) for i, text in enumerate(posts) for tag in re.findall(r"#(\w+)", text)}
print(sorted(pairs))
```

```text
[('spark', 0), ('spark', 1), ('sql', 1)]
```

## Common Interview Questions

- How would you design a real-time trending hashtags feature that distinguishes genuinely emerging trends from perpetually popular tags?
- What storage system would you choose for the inverted index, and how would you handle a tag with billions of associated posts?
- How do you keep the inverted index consistent with the forward index when posts are edited or deleted?
- How would you implement hashtag autocomplete with sub-50ms latency for a global user base?
- What strategies would you use to prevent a single viral hashtag from overwhelming your write pipeline?

## Real-World Examples

- **Twitter/X** -- Pioneered hashtags as a discovery mechanism and built a sophisticated trending algorithm that considers geographic location, personalization, and velocity. Their system processes billions of tweets and computes per-region trending topics in near real time.
- **Instagram** -- Uses hashtags as a primary discovery tool on the Explore page. Users can follow hashtags, which requires the system to maintain per-user subscription lists on top of the tag indexes. Instagram's tag pages blend algorithmic ranking with recency.
- **TikTok** -- Hashtags drive challenge-based content discovery, where a single trending tag can generate millions of video submissions. Their system must handle extreme write bursts when a challenge goes viral and must integrate tag signals into the recommendation algorithm.

## Review questions

**1. Why include the post ID?**

It suppresses repeated mentions within a post while retaining support from different posts.

**2. What happens when the author edits the post?**

Compare old and new tag sets and remove obsolete relationships as well as adding new ones.

## Useful Links

- [Twitter Engineering -- Trends and Hashtags](https://blog.twitter.com/engineering/)
- [Elasticsearch -- Inverted Index Concepts](https://www.elastic.co/guide/en/elasticsearch/reference/current/documents-indices.html)
- [Instagram Engineering -- Explore and Hashtags](https://instagram-engineering.com/)
- [Wikipedia -- Hashtag](https://en.wikipedia.org/wiki/Hashtag)
