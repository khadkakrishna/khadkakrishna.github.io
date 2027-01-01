# Chat and Messaging

> **TLDR:** A chat and messaging system enables real-time, reliable message delivery between users in one-on-one and group conversations, handling millions of concurrent connections, message ordering, offline delivery, and end-to-end encryption.

## Description

- Chat and messaging systems are the connective tissue of modern digital communication, from WhatsApp's billions of daily messages to Slack's enterprise platform to Discord's gaming communities.
- These systems must deliver messages reliably, in order, in real time, and across every device a user owns. The design combines real-time networking (persistent connections), distributed storage (message history), and complex application logic (presence, typing indicators, read receipts, media sharing).
- The foundation is persistent connections. Unlike traditional HTTP request-response patterns, chat requires the server to push messages to clients the instant they arrive.
- WebSockets provide a full-duplex, persistent connection between each client and the server. For environments where WebSockets are not available, long polling provides a fallback.
- Connection management -- handling disconnects, reconnects, and maintaining session state -- is a significant engineering challenge at scale, where millions of connections must be distributed across a fleet of servers.
- Message ordering is critical for conversation coherence. Messages within a conversation must appear in a consistent order for all participants, achieved by assigning monotonically increasing IDs or server-side timestamps.
- Out-of-order delivery (caused by network delays or multi-server routing) is resolved at the client by sorting messages by their assigned sequence number. For group chats, ordering becomes more complex when messages arrive from multiple senders simultaneously.
- The fan-out decision -- whether to write the message to each recipient's inbox at send time (fan-out on write) or to a shared conversation log (fan-out on read) -- has significant architectural implications.
- Fan-out on write (WhatsApp model) pre-computes each user's message list, making reads fast but writes expensive for large groups. Fan-out on read makes writes cheap but requires aggregating from multiple conversations when loading a user's inbox. Most production systems use a hybrid based on group size.
- Offline message delivery ensures that messages sent to offline users are not lost. Messages are persisted to a durable store and associated with the recipient.
- When the user reconnects, the system delivers all queued messages in order. The sync protocol must handle the case where a user has been offline for days or weeks, efficiently fetching only the messages they have not yet seen.

**Commonly asked at:** Meta, Slack, Discord

## Key Concepts

- **Persistent connections**: Using WebSockets or long polling to maintain a real-time channel between each client and the server, enabling instant message push without repeated HTTP requests. Each WebSocket connection consumes server memory and file descriptors, so a single chat server might handle 100K-500K concurrent connections. A connection manager maps user IDs to the specific server and socket handling their connection.

- **Message ordering**: Assigning monotonically increasing IDs or timestamps per conversation to guarantee that messages appear in the correct order, even when network delays cause out-of-order delivery. Server-assigned sequence numbers within each conversation are the most reliable approach. Client-generated timestamps cannot be trusted due to clock skew between devices, but they can be used as a secondary sort for messages with the same server sequence.

- **Fan-out on write vs. read**: For group chats, deciding whether to write the message to each recipient's inbox at send time (fan-out on write, faster reads) or to a shared conversation log read by each member (fan-out on read, faster writes). Fan-out on write is optimal for small groups (under 100 members) and one-on-one chats. Fan-out on read scales better for large groups (Slack channels, Discord servers) where writing to thousands of inboxes per message is prohibitive.

- **Offline message queue**: Storing messages for offline users and delivering them in order when the user reconnects, using a per-user inbox backed by a durable store. The sync protocol must efficiently determine which messages the client has already received (using the last seen sequence number or timestamp) and fetch only the delta. For users who have been offline for extended periods, pagination ensures the reconnection is not overwhelmed.

- **Presence and typing indicators**: Tracking online/offline status and typing state, typically via heartbeat pings over the WebSocket connection, with eventual consistency acceptable. Presence is a challenging problem at scale because it requires tracking millions of users' online status and distributing that information to their contacts. Eventual consistency (a few seconds of staleness) is acceptable -- users tolerate seeing someone as "online" for a few seconds after they disconnect.

- **End-to-end encryption**: Encrypting messages on the sender's device and decrypting on the receiver's, so the server never sees plaintext -- implemented via protocols like Signal Protocol. E2E encryption means the server stores only ciphertext, which protects against server-side breaches but eliminates the ability to do server-side search, content moderation, or spam filtering on message content.

## Diagram

A message travels over the sender's WebSocket to a chat server, is persisted and sequenced, and is then pushed to the recipient's connection or queued for offline delivery.

```mermaid
sequenceDiagram
    participant A as Alice client
    participant GA as Gateway A
    participant MS as Message service
    participant DB as Message store
    participant GB as Gateway B
    participant B as Bob client
    participant PN as Push service
    A->>GA: "WebSocket send(msg, client_msg_id)"
    GA->>MS: "Forward message"
    MS->>DB: "Persist with per-conversation sequence number"
    MS-->>GA: "ack(seq)"
    GA-->>A: "Delivered to server (single tick)"
    MS->>MS: "Look up Bob's gateway in presence store"
    alt "Bob online"
        MS->>GB: "Route message"
        GB->>B: "Push over WebSocket"
        B-->>MS: "Delivery receipt"
        MS-->>A: "Delivered (double tick)"
    else "Bob offline"
        MS->>PN: "Send push notification"
        B->>MS: "On reconnect: sync since last_seq"
    end
```

## Sample Code

A minimal WebSocket chat server that assigns per-conversation sequence numbers, acks the sender, and supports reconnect sync from a last-seen sequence.

```python
import asyncio
import json
from collections import defaultdict
import websockets  # pip install websockets

history = defaultdict(list)       # conversation_id -> [{seq, from, text}]
conns = defaultdict(set)          # user_id -> open sockets (multi-device)

async def handler(ws):
    user = (await ws.recv())      # first frame is the user id (auth omitted here)
    conns[user].add(ws)
    try:
        async for raw in ws:
            m = json.loads(raw)
            if m["type"] == "sync":   # reconnect: replay everything after last_seq
                for msg in history[m["conv"]]:
                    if msg["seq"] > m["last_seq"]:
                        await ws.send(json.dumps({"type": "msg", **msg}))
                continue
            conv = history[m["conv"]]
            msg = {"conv": m["conv"], "seq": len(conv) + 1,   # monotonic per conversation
                   "from": user, "text": m["text"]}
            conv.append(msg)
            await ws.send(json.dumps({"type": "ack", "client_id": m["client_id"],
                                      "seq": msg["seq"]}))
            for peer in m["to"]:                 # online peers get it immediately
                for peer_ws in conns[peer]:
                    await peer_ws.send(json.dumps({"type": "msg", **msg}))
            # offline peers: a real system would enqueue a push notification here
    finally:
        conns[user].discard(ws)

async def main():
    async with websockets.serve(handler, "localhost", 8765):
        await asyncio.Future()  # run forever

if __name__ == "__main__":
    asyncio.run(main())
```

## Advance a contiguous read receipt

A device receives message four before message three. Acknowledging four as the high-water mark would hide the gap after reconnect. Advance only across a contiguous sequence of received messages.

```python
seen = set()
cursor = 0
for seq in [1, 2, 4, 4, 3]:
    seen.add(seq)
    while cursor + 1 in seen:
        cursor += 1
        seen.remove(cursor)
    print(cursor)
```

```text
1
2
2
2
4
```

## Common Interview Questions

- Design a chat system that supports 100 million concurrent users with sub-second message delivery.
- How would you handle message delivery to a user who is connected on three devices simultaneously?
- Explain the fan-out on write vs. fan-out on read tradeoff for group messaging. At what group size would you switch strategies?
- How would you implement end-to-end encryption for group chats where members can be added or removed?
- Design the offline message sync protocol. How does the client determine which messages it has missed?

## Real-World Examples

- **WhatsApp**: Handles over 100 billion messages per day using Erlang-based servers, with end-to-end encryption via Signal Protocol and a fan-out on write architecture optimized for one-on-one and small group chats.
- **Discord**: Migrated message storage from MongoDB to Cassandra to ScyllaDB to handle trillions of messages, using a channel-based architecture where messages are stored per-channel rather than per-user.
- **Slack**: Built an enterprise messaging platform that handles persistent connections for millions of concurrent users, with channels that support thousands of members, threaded replies, and rich message formatting.

## Review questions

**1. Why does the cursor jump from two to four?**

Message four was already buffered. Receiving three closes the only gap.

**2. How do deleted messages affect this rule?**

Provide an explicit tombstone or server-confirmed skip so a permanently missing position cannot stall recovery.

## Useful Links

- [Meta Engineering -- Building Real-Time Infrastructure at Facebook](https://engineering.fb.com/2014/10/09/production-engineering/building-mobile-first-infrastructure-for-messenger/)
- [Discord Engineering -- How Discord Stores Trillions of Messages](https://discord.com/blog/how-discord-stores-trillions-of-messages)
- [Slack Engineering -- Scaling Slack](https://slack.engineering/)
- [Signal Protocol -- Technical Documentation](https://signal.org/docs/)
- [Wikipedia -- Instant messaging](https://en.wikipedia.org/wiki/Instant_messaging)
