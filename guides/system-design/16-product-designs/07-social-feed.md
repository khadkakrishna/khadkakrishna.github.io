# A Social Feed

> **TLDR:** A social feed aggregates and ranks content from users, pages, and groups that a person follows, presenting a personalized, continuously updating timeline that must solve fan-out, ranking, caching, and the chronological-vs-relevance tradeoff.

## Description

- The social feed is the central experience of every major social platform -- Facebook's News Feed, Twitter's timeline, Instagram's photo feed, LinkedIn's activity stream.
- It answers the question "what should I see right now?" for each user, aggregating content from their connections and ranking it for relevance. At scale, this seemingly simple feature requires solving some of the hardest problems in distributed systems and machine learning.
- The fundamental architectural decision is between fan-out on write (push model) and fan-out on read (pull model).
- In the push model, when a user publishes a post, it is immediately written to every follower's pre-computed feed. This makes reads fast but writes are expensive, especially for high-follower accounts where a celebrity with 100 million followers triggers 100 million feed entries.
- In the pull model, the feed is assembled on demand by fetching recent posts from all followed accounts and merging them. This makes writes cheap but reads expensive, requiring real-time aggregation across potentially thousands of sources.
- The hybrid approach, used by most production systems, combines both models. For normal users (under 10K followers), fan-out on write pre-computes feeds. For high-follower accounts, posts are stored centrally and merged into feeds at read time.
- This avoids the "celebrity problem" while keeping reads fast for the common case.
- Ranking transforms the feed from a simple reverse-chronological list into a personalized, engagement-optimized experience. A machine-learned ranking model scores each candidate post by predicting the probability of engagement (like, comment, share, click, dwell time).
- Features include the relationship between poster and viewer, the post's content type and topic, recency, historical engagement patterns, and real-time signals like trending topics. The ranking model is continuously trained on engagement data, creating a feedback loop that must be carefully managed to avoid filter bubbles.
- The feed cache is critical for performance. Each user's feed is pre-computed and stored in an in-memory cache (Redis, Memcached) with a fixed depth (e.g., the top 500 post IDs).
- When a user opens the app, the cached feed is served instantly; scrolling beyond the cache triggers a database query. Cache invalidation must handle new posts, deleted posts, and updated engagement counts without regenerating the entire feed.

**Commonly asked at:** Meta, Twitter, LinkedIn

## Key Concepts

- **Fan-out on write (push model)**: When a user publishes a post, it is immediately written to every follower's feed cache, making reads fast but writes expensive -- especially for users with millions of followers (celebrity problem). The write fan-out is typically performed asynchronously via a message queue, so the poster's publish request returns immediately. Feed workers consume the queue and update each follower's cached feed.

- **Fan-out on read (pull model)**: When a user opens their feed, the system fetches and merges recent posts from all followed accounts on the fly; writes are cheap but reads require aggregation across many sources. This approach works well for users who follow few accounts but becomes slow for users with thousands of follows. The merge operation must efficiently combine sorted lists from multiple sources.

- **Hybrid approach**: Using fan-out on write for most users and fan-out on read for high-follower accounts, combining the strengths of both models. The system maintains a threshold (e.g., 10,000 followers) above which posts are not fanned out on write. At feed read time, the pre-computed feed entries are merged with recent posts from high-follower accounts the user follows.

- **Ranking and relevance**: Applying a machine-learned ranking model that scores posts by predicted engagement (likes, comments, shares, dwell time) rather than showing them in pure chronological order. The ranking model considers hundreds of features: poster-viewer relationship strength, content type preference, post age, trending signals, and historical engagement patterns. A/B testing different ranking models is critical for optimizing engagement metrics.

- **Feed cache**: Pre-computing and caching each user's feed in an in-memory store (Redis, Memcached) with a fixed depth (e.g., the latest 500 post IDs), paginating beyond the cache from the database. The cache stores only post IDs, not full post content -- the actual post data is fetched separately and cached independently, enabling efficient invalidation when a post is edited or deleted.

- **Real-time updates**: Pushing new posts and engagement counts to the client via WebSockets or server-sent events, so the feed feels alive without requiring a manual refresh. Real-time updates include new posts appearing at the top of the feed, like/comment counts incrementing, and new-content indicators that prompt the user to scroll up. The update frequency is throttled to avoid overwhelming the client.

## Diagram

Normal authors fan out on write into follower feed caches, while celebrity posts are pulled and merged at read time (hybrid fan-out).

```mermaid
flowchart TB
    POST["Author creates post"] --> PS["Post service"]
    PS --> PDB[("Posts DB")]
    PS --> FQ["Fan-out queue"]
    FQ --> CHK{"Follower count above threshold?"}
    CHK -- "no (push)" --> FW["Fan-out workers"]
    FW --> FC[("Per-user feed cache: Redis sorted set")]
    CHK -- "yes (celebrity, skip push)" --> CEL[("Celebrity posts index")]
    READ["User opens feed"] --> FS["Feed service"]
    FS --> FC
    FS --> CEL
    FS --> MERGE["Merge, rank, hydrate posts"]
    PDB --> MERGE
    MERGE --> RESP["Feed page"]
```

## Sample Code

Hybrid fan-out using Redis sorted sets: push posts to follower feeds for normal users, and merge celebrity posts at read time.

```python
import time
import redis

r = redis.Redis(decode_responses=True)
CELEB_THRESHOLD = 100_000
FEED_MAX = 800   # keep only the newest N entries per user feed

def publish(author_id: str, post_id: str) -> None:
    ts = time.time()
    followers_key = f"followers:{author_id}"
    if r.scard(followers_key) >= CELEB_THRESHOLD:
        # Celebrity: avoid writing millions of feed entries; store once
        r.zadd(f"celeb_posts:{author_id}", {post_id: ts})
        return
    pipe = r.pipeline()
    for follower in r.sscan_iter(followers_key):
        pipe.zadd(f"feed:{follower}", {post_id: ts})
        pipe.zremrangebyrank(f"feed:{follower}", 0, -FEED_MAX - 1)  # trim oldest
    pipe.execute()

def read_feed(user_id: str, limit: int = 20) -> list[str]:
    # Precomputed part: newest entries from the user's own feed cache
    entries = r.zrevrange(f"feed:{user_id}", 0, limit - 1, withscores=True)
    # Pull part: celebrities this user follows, fetched at read time
    for celeb in r.smembers(f"following_celebs:{user_id}"):
        entries += r.zrevrange(f"celeb_posts:{celeb}", 0, limit - 1, withscores=True)
    entries.sort(key=lambda e: -e[1])             # newest first; swap in a ranker here
    seen, out = set(), []
    for post_id, _ in entries:
        if post_id not in seen:
            seen.add(post_id)
            out.append(post_id)
    return out[:limit]
```

## Merge push and pull candidates

A creator moves from push delivery to read-time fan-out. During migration the same post can arrive from both paths. Deduplicate by post identity before truncating the page, then apply a stable tie breaker.

```python
pushed = [(8, "a"), (7, "b")]
pulled = [(8, "a"), (8, "c")]
by_id = {post: t for t, post in pushed + pulled}
print(sorted(by_id, key=lambda p: (-by_id[p], p))[:3])
```

```text
['a', 'c', 'b']
```

## Common Interview Questions

- Design a news feed system that serves 1 billion daily active users. Walk through the fan-out strategy and caching layers.
- How do you handle the "celebrity problem" where a single user has 100 million followers?
- Explain the tradeoffs between chronological ordering and relevance-based ranking for a social feed.
- How would you implement real-time feed updates without overwhelming the server or the client?
- Design the storage layer for a social feed. How do you handle posts, likes, comments, and shares at scale?

## Real-World Examples

- **Facebook/Meta**: Pioneered the ranked News Feed, using a hybrid fan-out approach with a deep learning ranking model that considers thousands of features to personalize the feed for each of their billions of users.
- **Twitter/X**: Originally used a pure fan-out on write architecture, pre-computing timelines for all users, but evolved to a hybrid approach for high-follower accounts after experiencing the celebrity problem at scale.
- **Instagram**: Uses a ranking-based feed (replacing chronological in 2016) built on a hybrid fan-out architecture, with the ranking model optimizing for a combination of interest, timeliness, and relationship strength.

## Review questions

**1. Why deduplicate before taking three?**

The duplicate could occupy a slot and leave only two distinct posts.

**2. What else must happen before display?**

Recheck visibility, deletion and blocking rules against current state regardless of which path provided a candidate.

## Useful Links

- [Meta Engineering -- Serving a Billion Personalized News Feeds](https://engineering.fb.com/2015/03/10/production-engineering/serving-a-billion-personalized-news-feeds/)
- [Twitter Engineering -- The Infrastructure Behind Twitter Scale](https://blog.twitter.com/engineering/en_us/topics/infrastructure/2017/the-infrastructure-behind-twitter-scale)
- [Instagram Engineering -- Sharding and IDs at Instagram](https://instagram-engineering.com/sharding-ids-at-instagram-1cf5a71e5a5c)
- [System Design Primer -- Design a News Feed](https://github.com/donnemartin/system-design-primer)
- [Wikipedia -- News feed](https://en.wikipedia.org/wiki/News_feed)
