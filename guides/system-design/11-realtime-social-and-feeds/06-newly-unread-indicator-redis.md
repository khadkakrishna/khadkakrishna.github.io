# A Newly-Unread Indicator (Redis)

> **TLDR:** An unread indicator tracks which messages a user has not yet seen by maintaining a per-user read cursor in Redis, enabling real-time badge updates across devices with sub-millisecond latency.

## Description

- The "unread" badge -- a red dot, bold conversation title, or numeric count -- is one of the most deceptively complex features in messaging and social platforms.
- It must be updated in real time across multiple devices, survive server restarts and client disconnects, and handle edge cases like marking-as-read in one tab while new messages arrive in another.
- Redis is the go-to backing store because it provides atomic operations, sub-millisecond latency, and rich data structures purpose-built for this work.
- The core idea is to store a "read cursor" per (user, channel) pair representing the last acknowledged message; any message after that cursor is considered unread.
- The real complexity emerges at scale: a user in hundreds of channels needs unread status computed for all of them in a single page load, requiring batch operations across Redis sorted sets with careful key design and pipeline usage.
- Race conditions arise frequently -- two devices may advance the cursor simultaneously, or a new message may arrive between cursor reads and writes -- requiring Lua scripts or Redis transactions for atomic, monotonic cursor updates.
- Cross-device synchronization is accomplished by publishing "mark-read" events through Redis Pub/Sub or a dedicated message bus, which WebSocket gateways relay to all active sessions.
- Durability must be balanced against cost: Redis is in-memory, so read cursor data should be periodically persisted to a durable database (PostgreSQL, DynamoDB) for disaster recovery.
- If Redis data is lost, the system rebuilds cursors from the durable store, though users may temporarily see stale unread counts.

## Types / Categories

- **Simple boolean indicator** -- a dot or bold text that signals "there is at least one unread message" without specifying how many. Cheapest to compute since it only requires comparing the cursor to the latest message timestamp.
- **Numeric unread count** -- displays the exact number of unread messages (e.g., "14 new"). Requires either maintaining an explicit counter or computing the difference between the cursor and the latest message ID, which can be expensive in channels with high message volume.
- **Mention-aware badge** -- shows a separate count for messages that directly mention or @-tag the user, often displayed with higher visual prominence. Requires a secondary index or cursor specifically for mention events.
- **Category-level rollup** -- aggregates unread status across multiple channels into a single indicator (e.g., "3 unread channels in #engineering"). Computed by scanning all channel cursors for a user and counting those that trail their channel's latest message.
- **Priority-based indicator** -- distinguishes between unread messages by importance, such as separating direct messages from group channel activity, or flagging unread messages from specific contacts.

## Key Concepts

- **Per-user read cursor** -- Store the timestamp or message ID of the last message the user has seen for each channel; any message after the cursor is "unread." This is the fundamental primitive. Using message IDs (monotonically increasing) is generally preferred over timestamps because IDs avoid clock-skew issues across distributed message-ingestion nodes.
- **Redis sorted sets** -- Use a sorted set per user keyed by channel ID with the score being the last-read timestamp or message ID. ZADD and ZRANGEBYSCORE make updates and queries O(log N). This structure also supports efficient batch queries like "give me all channels where the read cursor is behind the latest message" by comparing scores across two sorted sets.
- **Atomic compare-and-advance** -- Only advance the read cursor forward (never backward) using a Lua script or WATCH/MULTI transaction to avoid race conditions. The Lua script typically reads the current cursor, compares it to the proposed new value, and only writes if the new value is strictly greater. This prevents scenarios where an older "mark-read" event from a lagging device overwrites a more recent cursor.
- **Unread count** -- Subtract the read cursor from the latest message ID/timestamp to derive the count; alternatively, maintain an explicit counter incremented on new messages and reset on read. The counter approach is faster for reads but introduces complexity around counter drift if increments and resets race. Many systems use the cursor-difference approach for correctness and only cache the computed count briefly.
- **Cross-device sync** -- When the user reads on one device, publish a "mark-read" event via Pub/Sub so other devices update their badge immediately. The event payload typically includes (user_id, channel_id, new_cursor), and each connected WebSocket gateway forwards it to the user's active sessions. Pub/Sub is fire-and-forget, so devices that are offline will re-derive their unread state on reconnect by reading the cursor from Redis.
- **Batch computation** -- For the sidebar that shows all channels with unread status, batch-fetch all read cursors and compare against per-channel latest-message timestamps. This is done using Redis pipelines to issue many ZSCORE or HGET commands in a single round trip, keeping sidebar-load latency under a few milliseconds even for users in hundreds of channels.
- **TTL and memory management** -- For inactive channels or users, set a TTL on Redis keys to reclaim memory. When the key expires and the user returns, the system falls back to the durable store or treats all messages as read (depending on product requirements). This is important at scale where millions of users may have cursors for channels they no longer visit.

## Diagram

Marking a channel read on one device advances the cursor atomically in Redis and publishes an event so the user's other devices clear their badge.

```mermaid
sequenceDiagram
    participant D1 as Device 1
    participant G1 as WS gateway A
    participant R as Redis
    participant G2 as WS gateway B
    participant D2 as Device 2
    Note over R: new message id 120 in channel C
    D1->>G1: mark_read(C, 120)
    G1->>R: EVAL advance_cursor(user, C, 120)
    R-->>G1: cursor now 120
    G1->>R: PUBLISH user:42:events
    R-->>G2: mark-read event (user, C, 120)
    G2->>D2: badge update, unread = 0
    D2->>G2: mark_read(C, 110) from stale tab
    G2->>R: EVAL advance_cursor(user, C, 110)
    R-->>G2: ignored, cursor stays 120
```

## Sample Code

A Lua script makes the read cursor monotonic (never moves backward), and Python helpers publish the event and compute unread state for a batch of channels in one pipeline.

```python
import json
import redis

r = redis.Redis(decode_responses=True)

# Only advance the cursor forward; returns the effective cursor
ADVANCE = r.register_script("""
local cur = tonumber(redis.call('ZSCORE', KEYS[1], ARGV[1]) or '0')
local new = tonumber(ARGV[2])
if new > cur then
  redis.call('ZADD', KEYS[1], new, ARGV[1])
  return new
end
return cur
""")

def mark_read(user_id: int, channel: str, message_id: int) -> int:
    cursor = ADVANCE(keys=[f"cursors:{user_id}"], args=[channel, message_id])
    # Tell the user's other devices (via their WebSocket gateways) to clear the badge
    r.publish(f"user:{user_id}:events",
              json.dumps({"type": "mark_read", "channel": channel, "cursor": cursor}))
    return int(cursor)

def unread_flags(user_id: int, channels: list[str]) -> dict[str, bool]:
    pipe = r.pipeline(transaction=False)          # one round trip for the whole sidebar
    for ch in channels:
        pipe.zscore(f"cursors:{user_id}", ch)     # user's read cursor
        pipe.get(f"latest:{ch}")                  # latest message id in channel
    res = pipe.execute()
    flags = {}
    for i, ch in enumerate(channels):
        cursor = float(res[2 * i] or 0)
        latest = float(res[2 * i + 1] or 0)
        flags[ch] = latest > cursor               # boolean unread indicator
    return flags
```

## Avoid clearing a concurrent notification

The client renders feed sequence 50 while sequence 51 arrives. Mark only what the client actually saw. A delayed acknowledgment from another device must never decrease the read position.

```python
latest, read = 51, 45
for displayed in (50, 48, 51):
    read = max(read, displayed)
    print(read, latest > read)
```

```text
50 True
50 True
51 False
```

## Common Interview Questions

- How would you design the unread indicator to handle a user who is in 500+ channels and needs to see the sidebar load in under 100ms?
- What happens if Redis goes down -- how do you recover unread state, and what degraded experience do users see in the meantime?
- How do you prevent the read cursor from moving backward when two devices send competing mark-read requests?
- How would you extend the system to show separate counts for mentions vs. regular messages?
- What is the memory footprint per user, and how do you manage Redis memory as the user base scales to tens of millions?

## Real-World Examples

- **Slack** -- Uses Redis-backed read cursors per (user, channel) pair to power unread counts and bold-channel indicators. Their system handles billions of cursor updates daily and synchronizes across desktop, mobile, and web clients in near real time.
- **Discord** -- Maintains per-user, per-channel read state to drive unread indicators and mention badges across servers. Given that users can be members of many servers with many channels each, Discord uses aggressive batching and caching to keep the channel list responsive.
- **WhatsApp** -- Uses dual-check-mark indicators (delivered vs. read) that require per-message read receipts, a more granular variant of the read cursor pattern where the cursor is effectively per-message rather than per-channel.

## Review questions

**1. Why avoid a single resettable Boolean?**

A late clear can erase the signal for an item the user never saw.

**2. How should the update behave across clients?**

Apply the maximum atomically in the shared store. Define whether read state is per device or per account.

## Useful Links

- [Slack Engineering -- Scaling Slack's Messaging](https://slack.engineering/)
- [Redis Sorted Set Commands](https://redis.io/commands/?group=sorted-set)
- [Discord Engineering -- How Discord Stores Trillions of Messages](https://discord.com/blog/how-discord-stores-trillions-of-messages)
- [Redis Lua Scripting](https://redis.io/docs/interact/programmability/eval-intro/)
