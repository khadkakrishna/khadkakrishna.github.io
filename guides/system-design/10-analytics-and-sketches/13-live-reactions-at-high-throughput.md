# Live Reactions at High Throughput

> **TLDR:** Live reactions (emoji bursts, real-time likes, live poll votes) require ingesting hundreds of thousands of events per second, aggregating them efficiently, and broadcasting updates to millions of concurrent viewers within milliseconds -- a classic system design challenge that combines write aggregation, sharded counters, and pub/sub fan-out.

## Description

- Live reactions are the real-time interactive overlays that appear during live streams, broadcasts, and events -- the flood of heart emojis on Instagram Live, emoji reactions on Facebook Live, real-time like counts on YouTube Live, or instant poll results during a live Q&A.
- These systems must handle extreme write throughput (hundreds of thousands of reactions per second during viral streams), aggregate events into displayable counts, and push updates to millions of concurrent viewers within a few hundred milliseconds.
- The fundamental challenge is write amplification: if every emoji tap generates a separate write to a central database, even the most performant database will buckle under peak load.
- The solution is multi-layered write aggregation. On the client side, rapid taps are batched into a single RPC (e.g., "user X sent 7 hearts in 500ms"). At the edge, an in-memory aggregation layer collects reactions and flushes summary counts every few hundred milliseconds. The backend itself may use sharded counters to distribute remaining write load.
- On the read side, the challenge is fan-out to millions of viewers. Aggregated reaction deltas (not absolute counts) are published to a pub/sub topic keyed by stream ID, and viewers subscribe through WebSocket or Server-Sent Events connections.
- A tiered hierarchy of pub/sub brokers distributes updates to all subscribers. Viewers do not need exact real-time counts -- showing "12.3K" instead of "12,347" is acceptable, enabling further aggregation and reducing update frequency.
- Rate limiting prevents abuse and controls costs. A single user should not send more than a few reactions per second, enforced at the edge with token buckets or leaky buckets. During viral moments, global rate limiting or sampling may be applied to protect the write pipeline.
- The architecture must handle the "thundering herd" problem: when a live stream begins and millions connect simultaneously, or when a popular moment triggers a reaction spike. Jittering connection times, using connection queues, and pre-warming infrastructure are common mitigations.

## When to Use / When to Avoid

**When to Use:**
- Live streaming platforms where real-time audience engagement is a core feature
- Live events (sports, concerts, conferences) with millions of concurrent viewers
- Real-time polling and voting systems during broadcasts
- Social media features like live comment counts, share counts, or reaction animations
- Any scenario where high-throughput, low-latency user interaction must be displayed to a large audience simultaneously

**When to Avoid:**
- Systems where exact counts are legally or financially required (e.g., financial transactions, regulated voting)
- Low-throughput applications where a simple database increment and polling would suffice
- Offline or batch analytics where real-time display is unnecessary
- Systems where data consistency is more important than latency (e.g., inventory management)

## Key Concepts

- **Write aggregation** -- Batch individual reaction events in-memory at the edge before flushing aggregated counts to the backend, reducing per-event write cost. A typical edge aggregator collects all reactions for a given stream over a 200-500ms window and flushes a single aggregated count. This can reduce backend write load by 100x or more during peak traffic.
- **Sharded counters** -- Partition reaction counters by content ID and reaction type; each shard handles a slice of the write load. Instead of incrementing a single counter row, the system maintains N shards (e.g., 64) and randomly assigns each write to a shard. The total count is the sum across all shards. This eliminates write contention at the cost of slightly more complex reads.
- **Fan-out via pub/sub** -- Broadcast aggregated reaction deltas to viewers through a pub/sub system (e.g., Redis Pub/Sub, Kafka, or a custom WebSocket fan-out layer). The pub/sub system decouples the write path from the read path, allowing them to scale independently. Tiered fan-out (edge servers subscribe to regional brokers, which subscribe to a central broker) enables distribution to millions of clients.
- **Client-side batching** -- The client SDK groups rapid taps into a single RPC, reducing network overhead and server load. For example, if a user taps the heart button 5 times in 300ms, the client sends a single message: "5 hearts." This simple optimization alone can reduce server-side request volume by 5-10x.
- **Lossy display** -- Viewers do not need exact real-time counts; showing "12.3K" with a brief animation is sufficient and allows further aggregation. This relaxation is the key to making the system scalable -- if exact counts were required in real time, the architecture would be orders of magnitude more expensive.
- **Rate limiting** -- Cap the number of reactions per user per second to prevent abuse and reduce load during viral moments. Token buckets or leaky buckets per user-session are the standard approach. In extreme cases, global rate limiting or probabilistic sampling may be applied to the entire write pipeline.
- **Delta-based updates** -- Instead of broadcasting the absolute count with every update, the system sends deltas ("+347 hearts since last update"). Clients maintain a local counter and add the delta. This reduces payload size and makes updates idempotent (a missed delta slightly under-reports the count but doesn't cause inconsistency).
- **Connection management at scale** -- Maintaining millions of persistent WebSocket connections requires careful engineering: connection load balancing, graceful reconnection with jitter, heartbeat management, and memory-efficient per-connection state. A single server might handle 50,000-100,000 concurrent connections.

## Diagram

Reactions are batched on the client, aggregated at the edge, and published as deltas through pub/sub to viewers over WebSockets.

```mermaid
sequenceDiagram
    participant C as "Client"
    participant E as "Edge aggregator"
    participant K as "Stream backend"
    participant P as "Pub/sub (topic per stream)"
    participant V as "Viewers (WebSocket)"
    C->>C: "Batch taps (7 hearts in 500 ms)"
    C->>E: "POST reaction batch"
    E->>E: "Rate limit (token bucket per user)"
    E->>E: "Accumulate counts in memory"
    loop Every 200 ms
        E->>K: "Flush summed counts"
        E->>P: "Publish delta {heart: +1840}"
    end
    P-->>V: "Fan out delta"
    V->>V: "Render approximate count (12.3K)"
```

## Sample Code

An edge aggregator with per-user token buckets that flushes summed reaction deltas on a fixed interval.

```python
import asyncio
import time
from collections import defaultdict


class TokenBucket:
    def __init__(self, rate: float = 5, burst: int = 10):
        self.rate, self.burst = rate, burst
        self.tokens, self.last = burst, time.monotonic()

    def allow(self, n: int) -> bool:
        now = time.monotonic()
        self.tokens = min(self.burst, self.tokens + (now - self.last) * self.rate)
        self.last = now
        if self.tokens >= n:
            self.tokens -= n
            return True
        return False


class EdgeAggregator:
    def __init__(self, publish, flush_interval: float = 0.2):
        self.publish = publish                    # async callable(stream_id, deltas)
        self.flush_interval = flush_interval
        self.pending = defaultdict(lambda: defaultdict(int))   # stream -> emoji -> n
        self.buckets = defaultdict(TokenBucket)   # per-user rate limit

    def on_reaction(self, user: str, stream: str, emoji: str, n: int = 1) -> bool:
        if not self.buckets[user].allow(n):
            return False                          # drop abusive burst at the edge
        self.pending[stream][emoji] += n          # no DB write per tap
        return True

    async def run(self):
        while True:
            await asyncio.sleep(self.flush_interval)
            batch, self.pending = self.pending, defaultdict(lambda: defaultdict(int))
            for stream, deltas in batch.items():
                await self.publish(stream, dict(deltas))   # deltas, not totals
```

## Coalesce updates for slow viewers

A client can display only the latest total at each refresh. When messages carry cumulative counts, keep the newest sequence per window. A late frame should never move the displayed count backward within this increasing series.

```python
frames = [(2, 120), (4, 170), (3, 140), (4, 170)]
seq, shown = 0, 0
for version, total in frames:
    if version > seq:
        seq, shown = version, total
print(seq, shown)
```

```text
4 170
```

## Common Interview Questions

- Design a system that handles live emoji reactions for a streaming platform with 10 million concurrent viewers and peak reaction rates of 500,000 events per second. Walk through the architecture from client to backend.
- How would you ensure that the reaction count displayed to viewers is reasonably accurate without requiring strong consistency? What level of staleness is acceptable?
- A viral moment causes a 10x spike in reactions within seconds. How does your system handle this without dropping events or degrading viewer experience?
- Compare fan-out-on-write (push updates to all clients when a reaction arrives) vs. fan-out-on-read (clients poll for updates). When would you choose each?
- How would you implement rate limiting for reactions to prevent bot abuse while still allowing legitimate users to react rapidly during exciting moments?

## Real-World Examples

- **Meta (Facebook/Instagram Live)** -- Meta's live reaction system processes millions of reactions per second during popular broadcasts. They use edge aggregation, sharded counters, and a custom pub/sub fan-out layer to deliver reaction animations to viewers with sub-second latency. Their architecture is described in their engineering blog posts about live video infrastructure.
- **Twitch** -- Twitch handles massive chat and reaction volumes during popular streams (e.g., Twitch Plays Pokemon, major esports events). Their system uses a hierarchical fan-out architecture with edge servers that aggregate and distribute chat messages and reactions to hundreds of thousands of viewers per channel.
- **YouTube Live** -- YouTube's live chat and reaction system uses a combination of client-side batching, server-side aggregation, and adaptive rate limiting to handle reaction bursts during major live events (product launches, sports, music premieres) while serving millions of concurrent viewers globally.

## Review questions

**1. Why would dropping earlier deltas give a wrong total?**

Each delta contributes separate work. Only a replacement snapshot subsumes earlier frames.

**2. What happens at a window reset?**

Include the stream generation or window ID so an old frame cannot overwrite the new window.

## Useful Links

- [Meta Engineering -- Live Video Reactions](https://engineering.fb.com/2016/04/06/android/under-the-hood-broadcasting-live-video-to-millions/)
- [Twitch Engineering Blog](https://blog.twitch.tv/en/tags/engineering/)
- [Redis Pub/Sub Documentation](https://redis.io/docs/interact/pubsub/)
- [High Scalability -- Real-Time Reactions Architecture](http://highscalability.com/)
- [WebSocket API -- MDN](https://developer.mozilla.org/en-US/docs/Web/API/WebSockets_API)
