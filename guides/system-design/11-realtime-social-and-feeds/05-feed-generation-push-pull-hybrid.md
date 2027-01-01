# Feed Generation: Push, Pull, Hybrid

> **TLDR:** Feed generation assembles a personalized timeline for each user using one of three strategies -- fan-out-on-write (push) for fast reads, fan-out-on-read (pull) for cheap writes, or a hybrid approach that uses push for regular users and pull for high-follower accounts to balance both.

## Description

- The home feed or timeline is one of the hardest system design problems at scale, with the core question being when and how to assemble the list of posts a specific user should see.
- This decision has cascading implications for write amplification, read latency, storage costs, and system complexity.
- Fan-out-on-write (push) pre-computes each user's feed at write time by immediately writing a post's ID into every follower's feed inbox, making reads a fast single-key sequential operation.
- The downside of push is write amplification: a user with 10 million followers triggers 10 million inbox writes per post, and writes for inactive users are wasted.
- Fan-out-on-read (pull) defers feed assembly to read time -- no pre-computation happens at publish time, but reads require fetching the follow list, querying each followed account's recent posts, and merging/ranking the results.
- Pull makes writes cheap (store the post once) but reads expensive, requiring parallel queries across potentially hundreds of followed accounts within the latency budget of a page load.
- The hybrid approach, pioneered by Twitter, combines both strategies based on follower count: regular users (under a threshold like 10,000 followers) use push, while high-follower accounts use pull.
- This eliminates the pathological case of fanning out a single post to millions of inboxes while keeping feed reads fast for the majority of content.
- Modern feed systems also include a ranking layer that reorders candidate posts by predicted relevance (engagement history, content type, social closeness, freshness) rather than pure reverse chronological order.

## Types / Categories

- **Fan-out-on-write (push)** -- Pre-computes feeds at post time by writing to every follower's inbox. Optimizes for read latency at the cost of write amplification. Best when average follower counts are moderate and read-to-write ratio is high.
- **Fan-out-on-read (pull)** -- Assembles feeds at read time by querying followed accounts' posts. Optimizes for write simplicity at the cost of read latency. Best for systems with skewed follower distributions or low read frequency.
- **Hybrid push/pull** -- Uses push for regular users and pull for high-follower accounts, merging results at read time. The standard approach for large-scale social platforms. Requires a threshold-based routing decision and a merge layer.
- **Ranked feeds** -- Extends any of the above with a machine learning ranking layer that reorders candidates by predicted engagement or relevance. Nearly all modern social feeds use ranking rather than pure reverse chronological ordering.
- **Interest-based / algorithmic feeds** -- Goes beyond the follow graph to include content from accounts the user does not follow, based on interest signals, trending topics, or collaborative filtering. Examples include TikTok's For You page and Instagram's Explore feed.

## Key Concepts

- **Fan-out-on-write (push)** -- When a user publishes a post, the system reads their follower list and writes the post ID (and possibly a denormalized copy of the post) into each follower's feed inbox, typically stored in a sorted set in Redis or a wide-column table in Cassandra keyed by (user_id, timestamp). This makes feed reads trivially fast -- a single range query on the inbox -- but creates write amplification proportional to the author's follower count. For an author with N followers, a single post costs O(N) writes. The fan-out is typically performed asynchronously via a task queue (Celery, SQS, Kafka consumers) to avoid blocking the publishing API.

- **Fan-out-on-read (pull)** -- The feed is assembled at read time by fetching the user's follow list, issuing parallel queries to retrieve recent posts from each followed account, performing a k-way merge sort on the results, and applying ranking. Writes are O(1) -- just insert the post into the author's post table -- but reads are O(F) where F is the number of followed accounts. In practice, this is optimized with caching, limited lookback windows (only fetch posts from the last 48 hours), and early termination (stop once enough high-quality candidates are collected). Pull works well when follower count distributions are highly skewed, because it avoids the worst-case fan-out entirely.

- **Hybrid approach** -- The system maintains a follower-count threshold (e.g., 10,000 or 100,000 followers). Authors below the threshold use push: their posts are fanned out to follower inboxes. Authors above the threshold use pull: their posts remain only in the author's post table. At read time, the system fetches the user's pushed inbox and merges it with pulled posts from any high-follower accounts the user follows. This merge step adds read-time complexity but eliminates the pathological fan-out case. Twitter reported that this hybrid approach reduced fan-out write volume by over 90% while adding only modest read latency.

- **Feed ranking** -- After collecting candidate posts (whether pushed, pulled, or both), a ranking model scores each candidate and reorders them. The model typically uses features like: the user's engagement history with the author, content type (photo, video, text), post age, predicted engagement probability (will the user like/comment/share?), and social graph signals (how close is the author in the user's network?). Ranking transforms the feed from a simple reverse-chronological list into a relevance-optimized experience. Training and serving these models at scale (scoring thousands of candidates per feed request in under 100ms) is itself a major engineering challenge.

- **Feed cache** -- Store pre-computed feeds in Redis or Memcached with a TTL (typically 5-15 minutes). When a new post is published, either append it to cached feeds (efficient but may miss users whose caches have already been populated) or invalidate affected caches (simple but causes cache stampedes). Many systems use a hybrid: append to hot caches and let cold caches rebuild naturally. The cache hit rate for feeds is typically high because users check their feeds frequently, making caching highly effective for reducing backend load.

- **Consistency and ordering** -- Establishing a total order of posts across a distributed system requires globally unique, roughly time-ordered IDs such as Twitter's Snowflake IDs (timestamp + worker ID + sequence). Late-arriving posts (due to async fan-out delays or clock skew) may appear out of order in feeds. Systems handle this by either injecting late posts retroactively (which can cause "jumping" in the UI), dropping posts outside a freshness window, or using the ranking layer to smooth out ordering artifacts. Exactly-once delivery of posts to feed inboxes is difficult; most systems design for at-least-once delivery with deduplication at read time.

- **Feed pagination and infinite scroll** -- Users consume feeds by scrolling, which requires stable pagination. Cursor-based pagination (using the last-seen post ID as a cursor) is preferred over offset-based pagination because it handles insertions and deletions between pages correctly. However, when the feed is ranked rather than chronological, pagination becomes more complex because the ranking may change between page fetches. Some systems snapshot the ranked candidate set and paginate against the snapshot.

## Diagram

On publish, regular authors are fanned out to follower inboxes while celebrity posts are stored once and merged in at read time.

```mermaid
flowchart TB
    P["Author publishes post"] --> PS[("Post store")]
    P --> D{"Followers over threshold?"}
    D -->|"no: push"| FO["Fan-out workers"]
    FO --> I1[("Inbox: follower 1")]
    FO --> I2[("Inbox: follower 2")]
    D -->|"yes: pull"| CP[("Celebrity posts index")]
    R["Reader opens feed"] --> M["Merge and rank"]
    I1 --> M
    CP -->|"fetch recent posts of followed celebrities"| M
    M --> OUT["Ranked feed page (cursor paginated)"]
```

## Sample Code

A hybrid feed in Python with Redis: push for normal authors via a per-follower sorted set, pull for celebrities, and a merge at read time.

```python
import redis

r = redis.Redis(decode_responses=True)
CELEB_THRESHOLD = 10_000
INBOX_MAX = 800                      # cap inbox size to bound memory

def publish(author_id: int, post_id: int, ts: float):
    r.zadd(f"posts:{author_id}", {post_id: ts})        # source of truth per author
    followers_n = r.scard(f"followers:{author_id}")
    if followers_n >= CELEB_THRESHOLD:
        r.sadd("celebrities", author_id)               # pull model: nothing else to write
        return
    pipe = r.pipeline()
    for f in r.sscan_iter(f"followers:{author_id}"):   # fan-out-on-write
        pipe.zadd(f"inbox:{f}", {post_id: ts})
        pipe.zremrangebyrank(f"inbox:{f}", 0, -INBOX_MAX - 1)  # trim oldest
    pipe.execute()

def read_feed(user_id: int, cursor: float = float("inf"), limit: int = 20):
    # 1. Pushed posts from the precomputed inbox, strictly older than the cursor
    candidates = r.zrevrangebyscore(f"inbox:{user_id}", f"({cursor}", "-inf",
                                    start=0, num=limit, withscores=True)
    # 2. Pull recent posts from celebrities this user follows
    followed = r.smembers(f"following:{user_id}")
    for celeb in followed & r.smembers("celebrities"):
        candidates += r.zrevrangebyscore(f"posts:{celeb}", f"({cursor}", "-inf",
                                         start=0, num=limit, withscores=True)
    # 3. Merge by time (a ranking model would replace this sort)
    candidates.sort(key=lambda x: x[1], reverse=True)
    page = candidates[:limit]
    next_cursor = page[-1][1] if page else None        # cursor = last-seen timestamp
    return [pid for pid, _ in page], next_cursor
```

## Budget fan-out per active reader

One author has a million followers but only five percent read today. Materializing one entry per active reader can save writes if inactive readers can rebuild on return. Account for the later read cost too.

```python
followers, active = 1_000_000, 50000
posts = 4
print(followers * posts, active * posts)
```

```text
4000000 200000
```

## Common Interview Questions

- How would you design the home feed for a Twitter-like application with 500 million users, where some accounts have over 50 million followers?
- What are the trade-offs between fan-out-on-write and fan-out-on-read, and when would you choose each?
- How would you determine the follower-count threshold for the hybrid approach? What factors influence this decision?
- How do you handle feed ranking without adding unacceptable latency to feed serving?
- A celebrity with 20 million followers posts a breaking news update -- walk through how this post reaches followers under a hybrid model.

## Real-World Examples

- **Twitter / X** -- Pioneered the hybrid push/pull approach for timeline generation. Regular users' tweets are fanned out to follower timelines (stored in Redis), while tweets from high-follower accounts are pulled and merged at read time. Twitter's timeline service processes millions of feed requests per second, each merging pushed and pulled content before applying a ranking model. Their move from pure chronological to ranked timelines significantly increased engagement.
- **Instagram** -- Transitioned from a pure reverse-chronological feed to a ranked feed in 2016. Instagram uses a combination of fan-out-on-write for content from followed accounts and a separate "Explore" feed that uses collaborative filtering to surface content from accounts the user does not follow. Their ranking model considers hundreds of signals including relationship closeness, content type, and timeliness.
- **Facebook (Meta)** -- Uses a sophisticated multi-stage feed ranking pipeline. Candidates are first collected from friends' posts, group posts, page posts, and ads. A lightweight first-pass model filters down thousands of candidates to hundreds, and a heavier model performs final ranking. The News Feed system is one of the most computationally intensive services at Meta, processing billions of ranking requests daily.

## Review questions

**1. Why can read-time merging still be expensive?**

Readers following many high-volume authors may need many candidate lookups and a global sort.

**2. How does an inactive reader catch up?**

Keep an author history and merge recent posts from the last known position when the reader returns.

## Useful Links

- [Twitter Engineering — The Infrastructure Behind Twitter: Scale](https://blog.twitter.com/engineering/en_us/topics/infrastructure/2017/the-infrastructure-behind-twitter-scale)
- [Instagram Engineering — Scaling Instagram's Explore Feed](https://instagram-engineering.com/)
- [Meta Engineering — News Feed Ranking](https://engineering.fb.com/2021/01/26/ml-applications/news-feed-ranking/)
- [High Scalability — How Twitter Uses Redis for Timeline](http://highscalability.com/)
- [Martin Kleppmann — Designing Data-Intensive Applications (Chapter 11 — Stream Processing)](https://dataintensive.net/)
