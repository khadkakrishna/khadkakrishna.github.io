# Fanout Patterns

> **TLDR:** Fanout distributes a single event or message to multiple downstream consumers -- the choice between fanout-on-write (push, precompute at write time) and fanout-on-read (pull, compute at read time) has major implications for latency, storage, and system complexity.

## Description

- Fanout is the pattern of distributing a single event or message to multiple downstream consumers or destinations. It appears everywhere in system design: pushing posts to followers' feeds, sending notifications to multiple channels, replicating writes, broadcasting cache invalidations, or routing events to multiple microservices.
- The central design question is when to do the fanout -- at write time or at read time -- and the answer has profound implications for latency, storage cost, and system complexity.
- Fanout-on-write (push) precomputes the result for every recipient at the time the event occurs. When a user tweets, the system immediately writes that tweet to every follower's timeline.
- Reads are extremely fast (just reading a pre-built list), but writes are expensive for high-fanout producers. A celebrity with 10 million followers would require 10 million write operations for a single tweet.
- Fanout-on-read (pull) defers the computation to read time. Instead of pre-materializing every follower's timeline, the system stores tweets only in the author's timeline. When a follower requests their feed, the system queries all followed users' timelines and merge-sorts the results.
- This makes writes trivially cheap (one write per tweet) but makes reads expensive, as each read involves querying potentially hundreds of source timelines.
- The hybrid approach, famously used by Twitter, combines both strategies based on the producer's fanout factor. Normal users use fanout-on-write; celebrity accounts use fanout-on-read because the write cost would be prohibitive.
- When a user loads their timeline, the system reads their pre-materialized timeline and merges in recent posts from celebrity accounts fetched on demand.
- Fanout also applies to infrastructure patterns. AWS SNS/SQS fanout publishes a message to an SNS topic, which fans out to multiple SQS queues, each serving a different downstream consumer.
- This provides durable, independent processing per consumer -- if one consumer is slow or fails, it does not affect the others. Kafka's consumer group model provides a similar pattern.

## Types / Categories

- **Fanout-on-write (push/eager)**: Pre-materialize results for all recipients at event time. Fast reads, expensive writes. Best for systems with low-to-moderate fanout factors and read-heavy access patterns.
- **Fanout-on-read (pull/lazy)**: Compute results for each recipient on demand at read time. Cheap writes, expensive reads. Best for high-fanout producers or when reads are infrequent.
- **Hybrid fanout**: Use write-based fanout for most producers and read-based fanout for high-fanout producers. Balances cost and performance. Used by Twitter and other social platforms.
- **Infrastructure fanout (SNS/SQS, Kafka)**: A messaging layer that replicates events to multiple independent consumer queues or groups. Each consumer processes independently at its own pace. Used for event-driven microservices.
- **Broadcast fanout**: Every node in a cluster receives the same message (e.g., cache invalidation, configuration update). Used for coordinating distributed state changes.

## Key Concepts

- **Fanout-on-write (push)**: When an event occurs, the system immediately writes to all recipients' data stores (e.g., writing a tweet to every follower's timeline). This pre-computes results for fast reads but is expensive for high-fanout producers. Write cost is proportional to the number of recipients.

- **Fanout-on-read (pull)**: Recipients fetch and merge data from producers at read time (e.g., assembling a timeline by querying followed users' posts). This is cheaper to write but slower to read, and read cost is proportional to the number of sources being merged.

- **Hybrid approach**: High-follower accounts use fanout-on-read while normal accounts use fanout-on-write, balancing the cost of both extremes. This is the Twitter approach and is the standard solution for social media feed systems.

- **SNS/SQS fanout**: AWS SNS publishes to an SNS topic, which fans out to multiple SQS queues, each serving a different downstream consumer. This provides durable, independent processing per consumer with automatic retry and dead-letter handling.

- **Fanout factor**: The ratio of output messages to input messages. A post by a user with 1M followers has a fanout factor of 1M. The fanout factor is the key input for deciding between push and pull strategies -- above a threshold (typically a few thousand), pull becomes more efficient.

- **Ordered vs. unordered fanout**: Some consumers need strict ordering (e.g., event sourcing replicas, CDC streams). Others can tolerate out-of-order delivery (e.g., notification services, analytics). The ordering requirement affects the choice of fanout mechanism and limits parallelism.

## Diagram

A new post is pushed into follower timelines for normal authors but only stored for celebrity authors, whose posts are merged in at read time.

```mermaid
flowchart TD
    POST["New post by author"] --> CHK{"Follower count above threshold?"}
    CHK -->|"no: fanout-on-write"| FQ["Fanout queue"]
    FQ --> WK["Fanout workers"]
    WK --> TL[("Follower timelines cache")]
    CHK -->|"yes: fanout-on-read"| AT[("Author timeline only")]
    READ["Follower opens feed"] --> RD["Read pre-built timeline"]
    TL --> RD
    READ --> CEL["Fetch recent posts from followed celebrities"]
    AT --> CEL
    RD --> MRG["Merge and rank"]
    CEL --> MRG
    MRG --> FEED["Feed response"]
```

## Sample Code

A hybrid fanout implementation using Redis sorted sets: push for normal authors, pull-and-merge for celebrities.

```python
import redis

r = redis.Redis(decode_responses=True)
CELEB_THRESHOLD = 10_000          # fanout factor above which push gets too expensive
TIMELINE_MAX = 800

def publish_post(author_id: str, post_id: str, ts: float) -> None:
    r.zadd(f"posts:{author_id}", {post_id: ts})          # always store in author's timeline
    followers = r.scard(f"followers:{author_id}")
    if followers >= CELEB_THRESHOLD:
        r.sadd("celebrities", author_id)                 # skip push; readers will pull
        return
    pipe = r.pipeline()
    for follower_id in r.sscan_iter(f"followers:{author_id}", count=500):
        key = f"timeline:{follower_id}"
        pipe.zadd(key, {post_id: ts})                    # fanout-on-write
        pipe.zremrangebyrank(key, 0, -TIMELINE_MAX - 1)  # cap memory per timeline
    pipe.execute()

def read_feed(user_id: str, limit: int = 50) -> list[str]:
    # 1. pre-materialized timeline (cheap read)
    entries = r.zrevrange(f"timeline:{user_id}", 0, limit - 1, withscores=True)
    # 2. merge in recent posts from followed celebrities (fanout-on-read)
    for author_id in r.sinter(f"following:{user_id}", "celebrities"):
        entries += r.zrevrange(f"posts:{author_id}", 0, limit - 1, withscores=True)
    entries.sort(key=lambda e: e[1], reverse=True)       # newest first by timestamp
    seen, feed = set(), []
    for post_id, _ in entries:
        if post_id not in seen:
            seen.add(post_id)
            feed.append(post_id)
    return feed[:limit]
```

## Estimate the work behind one event

One product update has ten thousand subscribers. Batches of 400 reduce queue messages but still require one delivery decision per subscriber. Size downstream capacity separately from queue capacity.

```python
from math import ceil
audience, batch, rate = 10000, 400, 500
print(ceil(audience / batch), ceil(audience / rate))
```

```text
25 20
```

## Common Interview Questions

- Explain fanout-on-write vs. fanout-on-read. What are the tradeoffs?
- How did Twitter design its timeline system to handle both normal users and celebrities?
- How would you design a notification system that fans out to millions of users?
- What is the SNS/SQS fanout pattern, and when would you use it?
- How do you handle the thundering herd problem in a high-fanout system?

## Real-World Examples

- **Twitter**: Uses a hybrid fanout approach. Tweets from normal users are fanned out on write to followers' pre-materialized timelines (stored in Redis). Tweets from celebrity accounts (high follower count) are merged in at read time. This hybrid approach handles the extreme variance in follower counts across their user base.
- **Instagram**: Uses a similar hybrid approach for the feed, with fanout-on-write for most users and read-time merging for accounts with very large followings. Push notifications use a separate fanout pipeline through a messaging system.
- **AWS SNS/SQS**: Used by thousands of companies for event-driven microservice architectures. An order-placed event published to SNS fans out to separate SQS queues for inventory management, payment processing, notification sending, and analytics -- each consumer operates independently.

## Review questions

**1. Does doubling batch size halve delivery time?**

It reduces dispatch overhead. The downstream rate still imposes a twenty-second floor here.

**2. How do partial retries avoid repeating successful effects?**

Track delivery by event and recipient, then requeue only unfinished recipients.

## Useful Links

- [Designing Data-Intensive Applications -- Describing Load (Twitter Fanout Example)](https://dataintensive.net/)
- [AWS -- Fanout Pattern with SNS and SQS](https://docs.aws.amazon.com/sns/latest/dg/sns-common-scenarios.html)
- [Instagram Engineering -- Handling Millions of Followers](https://instagram-engineering.com/)
- [System Design Interview -- Design a News Feed (Alex Xu)](https://bytebytego.com/)
- [Martin Fowler -- Event-Driven Architecture Patterns](https://martinfowler.com/articles/201701-event-driven.html)
