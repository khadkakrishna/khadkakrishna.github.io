# Realtime Database and WebSocket Scaling

> **TLDR:** A realtime database pushes data changes to connected clients the instant they happen, and scaling this requires managing millions of persistent WebSocket connections through horizontal scaling, pub/sub backbones, and careful connection routing.

## Description

- A realtime database automatically propagates changes to all connected clients the moment data is written or updated, unlike traditional request-response models where clients must poll.
- Persistent connections (typically WebSockets) push changes downstream immediately, powering collaborative editing tools, live dashboards, multiplayer games, and chat applications.
- The fundamental scaling challenge is that each WebSocket connection is a long-lived TCP connection consuming memory and a file descriptor on the server.
- A single server can typically handle tens of thousands of concurrent connections, but modern applications may need millions, requiring a fleet of WebSocket servers with a pub/sub backbone.
- The architecture typically consists of three tiers: a connection layer (WebSocket servers), a message routing layer (Redis Pub/Sub, NATS, or Kafka), and a persistence layer (the canonical database).
- When a client writes data, the write goes to the persistence layer, triggers a change event on the pub/sub backbone, and every WebSocket server with interested subscribers pushes the update to those clients.
- Operational concerns include connection draining during deploys, backpressure handling for slow clients, and presence tracking for online users.
- These concerns multiply in complexity at scale, making realtime databases one of the more demanding infrastructure components to operate reliably.
- Services like Firebase Realtime Database, Supabase Realtime, and Pusher abstract much of this complexity, but understanding the underlying mechanics is essential for system design interviews and custom deployments.

## Types / Categories

- **Document-oriented realtime databases** -- Store and sync JSON-like documents (e.g., Firebase Realtime Database, Firestore). Clients subscribe to document paths and receive granular updates when any field changes.
- **Row/table-oriented realtime databases** -- Built on top of relational databases, they stream row-level changes via Change Data Capture (e.g., Supabase Realtime on top of PostgreSQL logical replication).
- **Key-value pub/sub systems** -- Lightweight systems that broadcast messages to channels without persistence (e.g., Redis Pub/Sub, NATS). Useful when the realtime layer is decoupled from storage.
- **CRDT-based realtime databases** -- Use Conflict-Free Replicated Data Types to enable offline editing and automatic conflict resolution without a central coordinator (e.g., Yjs, Automerge).
- **Custom WebSocket layers** -- Purpose-built WebSocket servers with application-specific routing logic, used when off-the-shelf solutions do not meet performance or feature requirements.

## Key Concepts

- **Persistent connections** -- WebSockets (or SSE) keep a long-lived TCP connection open per client. Each connection consumes server memory (typically 10-50 KB per idle connection) and a file descriptor, so a single server tops out around 50K-100K connections depending on hardware. Horizontal scaling across many servers is therefore essential for any production deployment.

- **Connection routing layer** -- A load balancer (often L4/TCP-level) distributes new WebSocket connections across a fleet of servers. Sticky sessions (via IP hash or cookies) can keep a client on the same server across reconnections, which simplifies subscription state management. Some architectures use a separate "gateway" service that handles the TLS termination and protocol upgrade before forwarding to backend WebSocket servers.

- **Pub/sub backbone** -- A message bus such as Redis Pub/Sub, NATS, or Kafka distributes change events from the writer to every WebSocket server that has interested subscribers. The choice of pub/sub technology affects delivery guarantees: Redis Pub/Sub is fire-and-forget (fast but lossy under pressure), while Kafka provides durable, ordered streams at higher latency. NATS sits in between with optional JetStream persistence.

- **Subscription registry** -- Each WebSocket server maintains an in-memory registry of which clients are subscribed to which documents, channels, or queries. When a message arrives on the pub/sub backbone, the server filters it against this registry and only forwards relevant updates. Efficient data structures (hash maps, tries) for this registry are critical for low-latency fan-out.

- **Conflict resolution** -- When multiple clients write simultaneously to the same data, the system must resolve conflicts. Strategies range from simple last-writer-wins (using timestamps or vector clocks) to Operational Transformation (OT, used by Google Docs) to CRDTs (used by Figma and Yjs). The choice depends on the application's tolerance for data loss and the complexity of the data model.

- **Presence and heartbeats** -- Presence tracking tells users who else is online or viewing the same document. It works by requiring periodic heartbeat pings from clients; a TTL-based presence store (typically Redis with key expiration) detects disconnections when heartbeats stop. Presence data itself must be broadcast in realtime, creating a recursive scaling challenge for large rooms.

- **Backpressure and slow consumers** -- When a client cannot consume messages fast enough (due to a slow network or overwhelmed device), the server must decide whether to buffer, drop, or disconnect. Without backpressure handling, a single slow client can exhaust server memory. Common strategies include per-client send buffers with size limits, message coalescing (sending only the latest state), and graceful disconnection with a "catch-up" mechanism on reconnect.

## Diagram

A write lands in the database, is published to the pub/sub backbone, and only the WebSocket servers holding interested subscribers push it to their clients.

```mermaid
flowchart LR
    W["Writer client"] -->|"1. write"| API["API server"]
    API -->|"2. persist"| DB[("Canonical database")]
    API -->|"3. publish change"| PS{{"Pub/Sub backbone (Redis / NATS / Kafka)"}}
    PS -->|"4. fan-out"| WS1["WebSocket server 1"]
    PS -->|"4. fan-out"| WS2["WebSocket server 2"]
    PS -.->|"no subscribers, skipped"| WS3["WebSocket server 3"]
    WS1 -->|"5. push"| C1["Client A"]
    WS1 -->|"5. push"| C2["Client B"]
    WS2 -->|"5. push"| C3["Client C"]
    LB["L4 load balancer"] --> WS1
    LB --> WS2
    LB --> WS3
```

## Sample Code

A minimal WebSocket server node that keeps a local subscription registry and relays Redis pub/sub messages only to clients subscribed to that channel, with a bounded queue for slow consumers.

```python
import asyncio, json
import redis.asyncio as redis
import websockets

registry: dict[str, set] = {}          # channel -> connected sockets on THIS server
MAX_QUEUE = 100                         # backpressure threshold per client

async def relay(r: redis.Redis):
    pubsub = r.pubsub()
    await pubsub.psubscribe("doc:*")    # one subscription per server, not per client
    async for msg in pubsub.listen():
        if msg["type"] != "pmessage":
            continue
        channel = msg["channel"].decode()
        for ws in list(registry.get(channel, ())):
            q = ws.outbox
            if q.qsize() >= MAX_QUEUE:  # slow consumer: drop connection instead of buffering forever
                await ws.close(code=1013, reason="slow consumer")
                continue
            q.put_nowait(msg["data"].decode())

async def handler(ws):
    ws.outbox = asyncio.Queue()
    subs = set()
    async def writer():
        while True:
            await ws.send(await ws.outbox.get())
    task = asyncio.create_task(writer())
    try:
        async for raw in ws:             # client sends {"op": "sub", "channel": "doc:42"}
            req = json.loads(raw)
            if req["op"] == "sub":
                registry.setdefault(req["channel"], set()).add(ws)
                subs.add(req["channel"])
    finally:                             # always clean up on disconnect
        task.cancel()
        for ch in subs:
            registry[ch].discard(ws)

async def main():
    r = redis.Redis()
    asyncio.create_task(relay(r))
    async with websockets.serve(handler, "0.0.0.0", 8080):
        await asyncio.Future()

asyncio.run(main())
```

## Count gateway deliveries separately

A room spans three socket gateways. Publish one copy to each occupied gateway, then let that gateway deliver locally. Network volume on the broker and the edge scale with different counts.

```python
members = {"a": 500, "b": 40, "c": 0, "d": 60}
size = 300
print(sum(n > 0 for n in members.values()) * size)
print(sum(members.values()) * size)
```

```text
900
180000
```

## Common Interview Questions

- How would you design a system to handle 10 million concurrent WebSocket connections for a chat application?
- What happens when a WebSocket server crashes -- how do clients recover their subscriptions and catch up on missed messages?
- How would you choose between Redis Pub/Sub, NATS, and Kafka as the message backbone for a realtime system?
- How do you handle conflict resolution when two users edit the same document field simultaneously?
- What strategies would you use to minimize latency in a globally distributed realtime database?

## Real-World Examples

- **Firebase Realtime Database (Google)** -- One of the earliest and most popular managed realtime databases. It stores data as a single large JSON tree and uses WebSockets to sync changes to all connected clients with sub-100ms latency. It is widely used in mobile apps for chat, presence, and collaborative features.
- **Supabase Realtime** -- Built on PostgreSQL's logical replication (WAL), Supabase streams row-level changes to subscribed clients over WebSockets. This approach lets developers use a familiar relational database while still getting realtime push updates.
- **Figma** -- Uses a custom CRDT-based realtime system to enable simultaneous multi-user editing of design files. Their architecture handles millions of concurrent editing sessions with conflict-free merging of vector graphics operations.

## Review questions

**1. What does the smaller number measure?**

Broker-to-gateway payload bytes for one message before framing. The larger number covers all client deliveries.

**2. What if a client moves between gateways?**

Resume from a sequence and replay missed messages while deduplicating overlap.

## Useful Links

- [Firebase Realtime Database — How It Works](https://firebase.google.com/docs/database)
- [Supabase Realtime — Architecture](https://supabase.com/docs/guides/realtime)
- [Pusher — WebSocket Scaling Lessons](https://pusher.com/blog/)
- [NATS — Scalable Messaging](https://nats.io/)
- [Wikipedia — WebSocket](https://en.wikipedia.org/wiki/WebSocket)
