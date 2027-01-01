# Live Commentary

> **TLDR:** Live commentary systems ingest, order, and broadcast high-velocity streams of short messages to millions of concurrent viewers with sub-second latency, powering real-time text feeds during sporting events, breaking news, and live shows.

## Description

- Live commentary systems power real-time text feeds during sporting events, breaking news, and live shows -- think ESPN's play-by-play, Facebook Live comments, or Twitch chat during a major stream.
- The core challenge is ingesting a high-velocity stream of short messages, ordering them consistently, and broadcasting to millions of concurrent viewers with sub-second latency.
- The ingestion layer must handle extreme write bursts -- during a FIFA World Cup final, comment rates can spike from hundreds per second to tens of thousands per second when a goal is scored.
- An append-only event log like Apache Kafka is the standard approach: each comment is appended to a partitioned topic keyed by event ID, providing durable ordering and replay capability for late joiners.
- The fan-out layer is the key architectural challenge, with a WebSocket gateway sitting between the event log and connected clients, pushing new comments to all viewers.
- A tiered fan-out architecture is typical: a small number of Kafka consumer processes feed updates to a cluster of edge WebSocket servers, each handling tens of thousands of connections.
- Moderation is essential but must not introduce visible latency -- a common pattern displays comments immediately while running an asynchronous ML pipeline that can retract violating messages after the fact.
- Clients joining mid-event request the last N comments via a cursor-based API, render them, then switch to the live WebSocket stream, requiring careful stitching to avoid gaps or duplicates.
- Graceful degradation under extreme load is a defining characteristic: when comment rates exceed fan-out capacity, the server switches to periodic digests or samples a representative subset of comments.

## Types / Categories

- **Sports play-by-play** -- Structured commentary from official sources mixed with user comments, often with rich metadata (game time, player, event type). Systems like ESPN separate editorial commentary (which bypasses moderation) from user chat.
- **Live video comments** -- Comments overlaid on or beside a live video stream (e.g., Facebook Live, YouTube Live, Instagram Live). These must be synchronized with the video timeline and often include features like pinned comments and super-chats.
- **Chat-style commentary** -- High-volume, short-form messages in a scrolling feed (e.g., Twitch chat). The volume can be so high that individual messages are only visible for seconds. Emote reactions and subscriber-only modes are common features.
- **News ticker / breaking news** -- Curated commentary from journalists or official sources during breaking events, often with editorial control and verification workflows. Lower volume but higher quality requirements.
- **Second-screen experiences** -- Commentary that accompanies broadcast television, where users discuss a show or event in real time while watching on another screen. These require event-timeline synchronization and spoiler management.

## Key Concepts

- **Append-only event log** -- Each comment is appended to a partitioned log (Kafka topic or similar) keyed by the event/game ID, providing durable ordering. Partitioning by event ID ensures that all comments for a given event land in the same partition, preserving order. The log also serves as a replay source for clients joining late and for downstream consumers like analytics, moderation, and archival systems.
- **Fan-out to viewers** -- A WebSocket gateway subscribes to the event's partition and pushes new comments to all connected clients; connection counts can spike to millions during popular events. The architecture typically uses a tiered approach: a few Kafka consumers feed into a pub/sub layer (e.g., Redis Pub/Sub or an internal message bus), which distributes to edge WebSocket servers. Each edge server handles 10,000-50,000 connections, and autoscaling adds servers as connection counts rise.
- **Rate limiting and moderation** -- Cap comments per user per second; run an async moderation pipeline (ML classifier + human queue) that removes policy-violating messages after a short delay. Rate limits prevent spam and ensure fair participation. The moderation pipeline typically processes comments within 1-5 seconds, and retracted messages are removed from connected clients via a "delete" event pushed through the same WebSocket channel.
- **Cursor-based pagination** -- Clients that join mid-event fetch the last N comments via a cursor (message offset or timestamp) and then switch to the live stream. The cursor must be compatible with the live stream's offset system to ensure a seamless handoff with no gaps or duplicates. Some systems include an overlap window -- fetching a few extra historical messages that might also arrive via the live stream, and deduplicating client-side by message ID.
- **Pinned and highlighted messages** -- Editorial or system messages (e.g., "GOAL!") are marked with a priority flag and rendered differently; these may bypass the normal moderation queue. Pinned messages persist at the top of the feed regardless of new comments, and highlighted messages may have distinct styling or animation. The data model includes a `priority` or `type` field that the client uses for rendering decisions.
- **Graceful degradation** -- During extreme spikes, sample or batch comments on the server and send periodic digests (e.g., "1,200 comments in the last 10 seconds") instead of every individual message. This can be implemented as an adaptive strategy: when the comment rate exceeds a threshold, the edge server switches from forwarding every message to batching them into periodic summaries. Clients can also implement local throttling, displaying only a subset of received messages to keep the UI readable.
- **Event lifecycle management** -- Live commentary events have distinct phases: pre-event (building anticipation), live (active commentary), and post-event (wrap-up and archival). The system should support creating events ahead of time, transitioning between phases, and archiving comment data for replay or analysis after the event concludes.

## Diagram

Comments flow through an ordered log to a tiered WebSocket fan-out, while late joiners backfill from history and then switch to the live stream.

```mermaid
flowchart LR
    U["Commenters"] --> RL["Rate limiter"]
    ED["Editorial feed (play-by-play)"] --> K
    RL --> K[("Kafka topic keyed by event id")]
    K --> MOD["Async moderation (ML plus human queue)"]
    MOD -.->|"retract"| K
    K --> FC["Fan-out consumers"]
    FC --> E1["Edge WS server 1"]
    FC --> E2["Edge WS server 2"]
    E1 --> V1["Viewers"]
    E2 --> V2["Viewers"]
    LJ["Late joiner"] -->|"1. GET last N, cursor"| HS[("Recent comments store")]
    LJ -->|"2. subscribe from cursor"| E1
    K --> HS
```

## Sample Code

A broadcaster that stitches history to the live stream using offsets and degrades to periodic digests when the comment rate exceeds fan-out capacity.

```python
import time
from collections import deque

MAX_PER_SEC = 500           # fan-out budget before switching to digest mode
HISTORY = 200

class EventRoom:
    def __init__(self):
        self.log = deque(maxlen=HISTORY)   # (offset, text); offsets are monotonically increasing
        self.next_offset = 0
        self.subscribers = []              # callables taking a payload dict
        self.window_start = time.monotonic()
        self.window_count = 0
        self.digest_count = 0

    def append(self, text: str):
        self.log.append((self.next_offset, text))
        self.next_offset += 1

        now = time.monotonic()
        if now - self.window_start >= 1.0:           # new 1s window
            self.window_start, self.window_count = now, 0
        self.window_count += 1

        if self.window_count <= MAX_PER_SEC:
            self._broadcast({"type": "comment", "offset": self.next_offset - 1, "text": text})
        else:
            self.digest_count += 1                   # degrade: count instead of sending each message

    def flush_digest(self):                          # called by a 10s timer
        if self.digest_count:
            self._broadcast({"type": "digest", "count": self.digest_count})
            self.digest_count = 0

    def join(self, callback, last_n: int = 50):
        # Snapshot history, then subscribe; clients dedupe by offset to avoid gaps/duplicates
        backlog = list(self.log)[-last_n:]
        self.subscribers.append(callback)
        return [{"type": "comment", "offset": o, "text": t} for o, t in backlog]

    def _broadcast(self, payload):
        for cb in self.subscribers:
            cb(payload)
```

## Replay corrections in live commentary

A goal is corrected after a later play appears. Keep display sequence separate from edit revision so a correction updates its original slot. Ignore delayed earlier revisions.

```python
plays = {}
for seq, rev, text in [(1, 1, "goal"), (2, 1, "restart"), (1, 2, "no goal"), (1, 1, "goal")]:
    if rev > plays.get(seq, (0, ""))[0]:
        plays[seq] = (rev, text)
print([plays[i][1] for i in sorted(plays)])
```

```text
['no goal', 'restart']
```

## Common Interview Questions

- How would you architect a system to handle 10 million concurrent viewers during a World Cup final, each receiving comments in under 500ms?
- What happens when the comment rate exceeds 50,000 per second -- how does the system degrade gracefully without losing critical messages?
- How do you design the client handoff from historical comment loading to the live WebSocket stream without missing or duplicating messages?
- How would you implement a moderation pipeline that removes toxic comments within 2 seconds while keeping the overall comment delivery latency under 500ms?
- How do you handle the "thundering herd" problem when an event starts and millions of clients connect to the WebSocket gateway simultaneously?

## Real-World Examples

- **ESPN** -- Powers real-time play-by-play commentary for major sporting events, combining editorial commentary from analysts with user-generated reactions. Their system handles massive traffic spikes correlated with game events (touchdowns, goals, buzzer-beaters) and must keep editorial content visible above the noise.
- **Twitch** -- Handles millions of concurrent chat participants across thousands of live streams. Their chat system uses IRC-derived protocols and supports features like subscriber-only mode, slow mode (rate limiting), emote-only mode, and channel-specific custom emotes. During peak events, individual channels can have hundreds of thousands of concurrent chatters.
- **Facebook/Meta Live** -- Powers live video comments at scale, synchronizing comment display with video playback. Their system uses a combination of MQTT for mobile push and WebSockets for web, with a fan-out architecture that scales to millions of concurrent viewers per stream.

## Review questions

**1. Why avoid sorting by last edit time?**

The correction belongs at the original play time. Moving it rewrites the chronology.

**2. How can a reconnecting client see an old edit?**

Resume from an update log cursor covering edits as well as new plays, or fetch a fresh snapshot.

## Useful Links

- [ESPN Engineering -- Real-Time Data at ESPN](https://www.espn.com/)
- [Meta Engineering -- Live Video Comments at Scale](https://engineering.fb.com/2016/04/06/android/under-the-hood-broadcasting-live-video-to-millions/)
- [Pusher -- Building Live Comment Feeds](https://pusher.com/tutorials/)
- [Apache Kafka -- Use Cases (Event Streaming)](https://kafka.apache.org/uses)
- [WebSocket API -- MDN](https://developer.mozilla.org/en-US/docs/Web/API/WebSockets_API)
