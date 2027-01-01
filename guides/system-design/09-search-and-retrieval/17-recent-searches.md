# Recent Searches

> **TLDR:** Recent searches display a user's past search queries for quick re-access, reducing friction for repeat searches and helping users resume interrupted sessions -- while conceptually simple, it involves per-user storage, privacy compliance, cross-device sync, and intelligent ranking at scale.

## Description

- Recent searches show a user's past search queries, typically in a dropdown when the search box is focused, allowing quick re-execution without retyping.
- It is one of the most universally expected features in any search-enabled product. Users frequently search for the same things repeatedly (stock prices, products, news topics), and recent searches eliminate the friction of retyping.
- The most fundamental design decision is storage architecture. For logged-in users, search history must be stored server-side (Redis, DynamoDB) to enable cross-device synchronization.
- For anonymous or logged-out users, history is typically stored client-side in localStorage or cookies. The hybrid approach -- merging client-side and server-side history on login -- requires careful deduplication and timestamp reconciliation.
- Each user's history is stored as a bounded list (typically 50-200 queries) keyed by user ID. The list must be deduplicated so that repeated searches appear once with the most recent timestamp.
- Normalization (lowercasing, trimming whitespace, collapsing synonymous queries) prevents near-duplicates from cluttering the list. The storage format includes the query string, timestamp, optional metadata, and a unique identifier for deletion.
- Privacy is a first-class concern. Users must be able to view, delete individual entries, and clear their entire history. Under GDPR and CCPA, deletion must purge data from all storage layers, backups, and analytics pipelines.
- Some systems provide a "pause history" mode that stops recording new searches without deleting existing ones. Search history data is valuable for personalization but must comply with consent preferences.
- Rather than a simple reverse-chronological list, modern implementations rank recent searches by recency, frequency, and contextual relevance.
- Time-sensitive queries (like "election results") can be suppressed after they become stale, and frequently repeated queries can be promoted.
- Some systems blend recent searches with trending searches and personalized recommendations into a unified "search start" experience that appears when the user focuses the search box.

## Types / Categories

- **Client-Side Recent Searches**: Stored in localStorage or cookies; works for anonymous users, requires no backend, but is device-specific and easily lost.
- **Server-Side Recent Searches**: Stored in a backend key-value store keyed by user ID; enables cross-device sync and richer features but requires authentication.
- **Hybrid Recent Searches**: Combines client-side storage for anonymous users with server-side sync for logged-in users; merges histories on login.
- **Contextual Recent Searches**: Filters or re-ranks the recent search list based on current context (e.g., showing food-related recent searches when the user is on a restaurant page).

## Key Concepts

- **Per-user storage**: Each user's recent search history is stored as a bounded list (e.g., last 100-200 queries) keyed by user ID, typically in a fast key-value store (Redis, DynamoDB) for sub-millisecond retrieval. The bounded size prevents unbounded storage growth and ensures the feature stays fast.

- **Deduplication and normalization**: Repeated identical or near-identical queries (after normalization -- lowercasing, trimming, collapsing whitespace) should be collapsed into a single entry with an updated timestamp, not shown as duplicate entries. This keeps the list clean and useful.

- **Privacy and deletion**: Users must be able to view and delete individual recent searches or clear their entire history. Compliance with privacy regulations (GDPR right to erasure, CCPA) requires robust deletion pipelines that purge data from all storage layers, including backups and derived analytics datasets.

- **Cross-device sync**: Recent searches should be available across devices for logged-in users, requiring server-side storage and synchronization rather than relying solely on local storage. Conflict resolution for concurrent updates from multiple devices typically uses last-write-wins semantics on a per-query basis.

- **Ranking and relevance**: Rather than pure reverse-chronological order, recent searches can be ranked by recency, frequency, and contextual relevance. Stale searches for time-sensitive topics can be suppressed, and frequently repeated searches can be promoted. This makes the feature more useful than a raw history list.

- **Client-side vs. server-side**: For anonymous users, recent searches are stored in the browser's localStorage or cookies. For logged-in users, server-side storage enables cross-device access and richer features. The merging strategy when an anonymous user logs in must handle deduplication and timestamp conflicts gracefully.

- **Search start experience**: Modern search UIs combine recent searches with trending queries, personalized suggestions, and quick access to saved items into a unified "search start" dropdown that appears when the search box receives focus. This turns the empty search box into a valuable discovery surface.

## Diagram

Searches are written to a bounded per-user Redis sorted set, read back when the search box gains focus, and merged with the anonymous client-side history on login.

```mermaid
sequenceDiagram
    participant B as Browser
    participant API as Search API
    participant R as Redis sorted set
    B->>API: search "Running Shoes"
    API->>API: normalize to "running shoes"
    API->>R: ZADD recent:user42 timestamp query
    API->>R: ZREMRANGEBYRANK recent:user42 0 -101
    API-->>B: results
    B->>API: focus search box
    API->>R: ZREVRANGE recent:user42 0 9
    R-->>API: ten most recent queries
    API-->>B: dropdown list
    B->>API: DELETE one entry or clear all
    API->>R: ZREM or DEL recent:user42
```

## Sample Code

A Redis-backed recent-search store that normalizes and deduplicates queries, bounds the list, and supports delete and clear for privacy.

```python
import time
import redis

r = redis.Redis(decode_responses=True)
MAX_ENTRIES = 100

def key(user_id):
    return f"recent:{user_id}"

def normalize(q):
    return " ".join(q.lower().split())       # lowercase, trim, collapse whitespace

def record_search(user_id, query, now=None):
    q = normalize(query)
    if not q:
        return
    ts = now or time.time()
    pipe = r.pipeline()
    pipe.zadd(key(user_id), {q: ts})         # same member again just refreshes its timestamp: dedup for free
    pipe.zremrangebyrank(key(user_id), 0, -(MAX_ENTRIES + 1))   # trim oldest beyond the bound
    pipe.execute()

def recent_searches(user_id, limit=10):
    return r.zrevrange(key(user_id), 0, limit - 1)              # newest first

def delete_search(user_id, query):
    r.zrem(key(user_id), normalize(query))

def clear_history(user_id):
    r.delete(key(user_id))                   # GDPR/CCPA: also purge backups and analytics separately

def merge_anonymous(user_id, local_history):
    """local_history: list of (query, timestamp) from localStorage; keep the newest timestamp per query."""
    for q, ts in local_history:
        r.zadd(key(user_id), {normalize(q): ts}, gt=True)       # gt=True: only update if newer (Redis 6.2+)
    r.zremrangebyrank(key(user_id), 0, -(MAX_ENTRIES + 1))
```

## Move a repeated query to the front

A recent-search list should contain unique entries in last-use order. Remove the previous occurrence before trimming. Otherwise a repeated term can waste a slot and displace a useful query.

```python
recent = []
for q in ["red", "blue", "red", "green"]:
    recent = ([q] + [x for x in recent if x != q])[:3]
print(recent)
```

```text
['green', 'red', 'blue']
```

## Common Interview Questions

- How would you design a recent searches feature that works across devices with sub-millisecond latency?
- How would you handle the merging of client-side and server-side search history when a user logs in?
- How do you ensure GDPR-compliant deletion of search history across all storage layers?
- How would you rank recent searches beyond simple reverse-chronological order?
- What storage system would you use for per-user search history at a scale of hundreds of millions of users?

## Real-World Examples

- **Google Search History**: Google stores complete search history for logged-in users, synced across all devices and accessible through the My Activity dashboard. Users can delete individual entries, delete by date range, or set up auto-delete policies (e.g., delete searches older than 3 months).
- **Amazon Recent Searches**: Amazon shows recent product searches in the search dropdown, combining them with trending and personalized suggestions. The history persists across devices for logged-in users and influences product recommendations.
- **Spotify Search**: Spotify displays recent searches (artists, songs, playlists, podcasts) when the search screen is opened, using a blend of recency and frequency ranking. The feature is critical for users who repeatedly search for the same artists or playlists.

## Review questions

**1. What if devices report updates out of order?**

Use a defined order such as server-assigned sequence and merge by the latest version per query.

**2. How can a cleared history stay cleared?**

Retain a per-account deletion watermark so delayed older events cannot repopulate the list.

## Useful Links

- [Google -- Managing Your Search History](https://support.google.com/websearch/answer/6096136)
- [Apple Human Interface Guidelines -- Search Patterns](https://developer.apple.com/design/human-interface-guidelines/searching)
- [Material Design -- Search Component Patterns (Google)](https://m3.material.io/components/search/overview)
- [Redis Documentation -- Lists and Sorted Sets for Recent Items](https://redis.io/docs/data-types/)
- [GDPR and the Right to Erasure -- European Commission](https://commission.europa.eu/law/law-topic/data-protection_en)
