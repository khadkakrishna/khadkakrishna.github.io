# WebSockets vs SSE vs Long Polling

> **TLDR:** WebSockets provide full-duplex bidirectional communication, SSE offers simple server-to-client push over HTTP, and long polling is a widely compatible fallback -- choosing the right one depends on your directionality needs, infrastructure constraints, and scalability requirements.

## Description

- Real-time communication between client and server is a fundamental requirement for modern web applications, from live notifications to collaborative editing.
- The three primary techniques are WebSockets, Server-Sent Events (SSE), and long polling, each representing a different trade-off between complexity, performance, compatibility, and capability.
- WebSockets establish a full-duplex, bidirectional communication channel over a single TCP connection after an initial HTTP "Upgrade" handshake.
- WebSockets are ideal for chat, gaming, and collaborative editing where both parties send data frequently with minimal latency, but they require explicit connection management and can be blocked by corporate proxies.
- Server-Sent Events (SSE) provide a simpler, unidirectional channel from server to client over a standard HTTP connection using the `text/event-stream` content type.
- SSE is excellent for server-to-client push (notifications, live feeds, dashboards) because it works with HTTP/2 multiplexing, standard proxies, and existing HTTP infrastructure, with automatic reconnection via the `EventSource` API.
- Long polling is the oldest technique: the client sends an HTTP request, the server holds it open until new data is available, and the client immediately sends another request upon receiving a response.
- Long polling works through virtually any proxy or firewall but has higher per-message overhead due to repeated HTTP headers and connection setup, with uneven load patterns.
- Many production systems use a hybrid approach -- libraries like Socket.IO negotiate the best available transport, starting with long polling and upgrading to WebSockets when possible.

## Types / Categories

- **Full-duplex bidirectional (WebSockets)** -- Both client and server can independently send messages at any time over a single persistent TCP connection. Best for chat, gaming, and real-time collaboration.
- **Unidirectional server push (SSE)** -- Server streams events to the client over a standard HTTP connection. Best for notifications, live feeds, and dashboards where the client only reads.
- **Simulated push via polling (Long Polling)** -- Client repeatedly requests data; the server holds each request open until data is available. Best as a fallback when other techniques are unavailable.
- **Hybrid/adaptive transports (Socket.IO, SockJS)** -- Libraries that automatically negotiate the best available transport, providing a unified API regardless of the underlying mechanism.
- **HTTP/2 and HTTP/3 streaming** -- Modern HTTP protocols enable server push and multiplexed streams that blur the line between SSE and WebSockets, offering new options for real-time communication without protocol switching.

## Key Concepts

- **WebSockets** -- A full-duplex, bidirectional protocol (RFC 6455) over a single TCP connection. After the initial HTTP Upgrade handshake, both client and server can send frames independently with very low overhead (as little as 2-6 bytes of framing per message). WebSockets support both text and binary data, making them suitable for everything from JSON-based chat messages to binary game state synchronization. The trade-off is operational complexity: you need dedicated WebSocket server infrastructure, custom health checking, and explicit handling of connection lifecycle events.

- **Server-Sent Events (SSE)** -- A unidirectional, server-to-client push mechanism using the `text/event-stream` MIME type over a standard HTTP connection. The browser's native `EventSource` API automatically handles reconnection with exponential backoff and supports a `Last-Event-ID` header for resuming from where the client left off. SSE works naturally with HTTP/2 multiplexing (avoiding the browser's per-domain connection limit), integrates with standard HTTP middleware (compression, authentication, caching), and traverses virtually all proxies. Its limitations are text-only data (binary requires Base64 encoding) and unidirectional flow.

- **Long polling** -- The client sends an HTTP request that the server holds open until new data is available or a timeout expires. Once the client receives a response, it immediately sends a new request. This creates the illusion of server push using only standard HTTP request-response semantics. While widely compatible, long polling has significant overhead: each response-request cycle includes full HTTP headers (potentially kilobytes of cookies and headers), TCP connection setup costs, and uneven server load patterns. It also introduces higher latency because there is always a round-trip delay between receiving data and establishing the next listening connection.

- **Proxy and firewall compatibility** -- SSE and long polling work over standard HTTP/HTTPS and traverse virtually all proxies, load balancers, and firewalls without special configuration. WebSockets require the proxy to support the HTTP Upgrade mechanism, which some corporate proxies, CDNs, and older load balancers do not handle correctly. Using WSS (WebSocket Secure, over TLS) improves compatibility since most proxies pass through encrypted traffic without inspecting it.

- **Scalability considerations** -- All three techniques consume server resources differently. WebSockets and SSE each hold a persistent connection per client, consuming memory and file descriptors on the server. WebSockets are slightly more expensive because the server must also handle incoming messages. Long polling releases connections between messages but generates more HTTP overhead and can create thundering-herd problems when many clients reconnect simultaneously after a broadcast. Under HTTP/2, SSE connections are multiplexed over a single TCP connection per origin, dramatically reducing connection overhead compared to HTTP/1.1.

- **Hybrid approaches** -- Libraries like Socket.IO and SockJS provide a transport abstraction layer. Socket.IO, for example, first establishes a long-polling connection (for instant connectivity), then attempts to upgrade to WebSockets in the background. If the upgrade succeeds, it switches transparently; if it fails, long polling continues. This provides the best balance of instant connectivity, broad compatibility, and optimal performance, at the cost of a larger client-side library and server-side complexity.

## Diagram

The three techniques differ in how the connection is established and who may send data after it is open.

```mermaid
sequenceDiagram
    participant C as Client
    participant S as Server
    Note over C,S: Long polling
    C->>S: GET /poll
    Note right of S: holds request until data or timeout
    S-->>C: 200 with event
    C->>S: GET /poll (immediately again)
    Note over C,S: SSE
    C->>S: GET /stream (Accept: text/event-stream)
    S-->>C: event: msg (stays open)
    S-->>C: event: msg
    Note over C,S: WebSocket
    C->>S: GET / Upgrade: websocket
    S-->>C: 101 Switching Protocols
    C->>S: frame (client to server)
    S-->>C: frame (server to client)
```

## Sample Code

A single Node/TypeScript Express endpoint serving an SSE stream, with the browser-side `EventSource` that reconnects automatically and resumes using `Last-Event-ID`.

```typescript
import express from "express";

const app = express();
let nextId = 0;
const clients = new Set<express.Response>();

app.get("/stream", (req, res) => {
  res.set({
    "Content-Type": "text/event-stream", // marks the response as an SSE stream
    "Cache-Control": "no-cache",
    Connection: "keep-alive",
  });
  res.flushHeaders();

  // On reconnect the browser sends the last id it saw; replay from there if needed
  const lastId = Number(req.header("Last-Event-ID") ?? 0);
  res.write(`retry: 3000\n\n`);        // reconnect delay hint in ms
  console.log(`client connected, resume after ${lastId}`);

  clients.add(res);
  req.on("close", () => clients.delete(res));
});

// Broadcast a notification to every connected client every 2 seconds
setInterval(() => {
  const id = ++nextId;
  const payload = JSON.stringify({ at: Date.now() });
  for (const res of clients) {
    // Each SSE message: optional id/event lines, data line, blank line terminator
    res.write(`id: ${id}\nevent: tick\ndata: ${payload}\n\n`);
  }
}, 2000);

app.listen(3000);

// Browser side:
//   const es = new EventSource("/stream");
//   es.addEventListener("tick", (e) => console.log(JSON.parse(e.data)));
```

## Estimate long-poll turnover

An idle connection renews a long poll every 25 seconds. Even when no events arrive, a large population generates setup work. Compare with a persistent stream where renewals instead follow disconnects.

```python
clients = 50000
for timeout in (10, 25, 50):
    print(timeout, clients / timeout)
```

```text
10 5000.0
25 2000.0
50 1000.0
```

## Common Interview Questions

- When would you choose SSE over WebSockets, and vice versa? What are the deciding factors?
- How does Socket.IO handle transport negotiation, and what are the trade-offs of using it versus raw WebSockets?
- How does HTTP/2 multiplexing change the scalability characteristics of SSE compared to HTTP/1.1?
- You are building a live sports score application -- which real-time technology would you choose and why?
- How would you handle reconnection and message ordering guarantees with each of these three approaches?

## Real-World Examples

- **Slack** -- Uses WebSockets for its real-time messaging interface, allowing bidirectional communication for sending and receiving messages, typing indicators, and presence updates. Falls back to long polling in restrictive network environments.
- **GitHub** -- Uses SSE for its notification system and live-updating pull request pages. Since these are server-to-client updates (new comments, CI status changes), SSE's simplicity and HTTP compatibility make it a natural fit.
- **Trello** -- Uses WebSockets (via Socket.IO) for real-time board updates. When one user moves a card, all other users viewing the same board see the change instantly without refreshing.

## Review questions

**1. Why can observed request rate be higher?**

An event may finish a poll early and cause immediate renewal.

**2. When would a one-way stream suffice?**

A notification channel can use server-sent events with occasional independent client requests. Frequent bidirectional frames favor a duplex channel.

## Useful Links

- [MDN — WebSocket API](https://developer.mozilla.org/en-US/docs/Web/API/WebSockets_API)
- [MDN — Server-Sent Events](https://developer.mozilla.org/en-US/docs/Web/API/Server-sent_events)
- [HTML Living Standard — EventSource](https://html.spec.whatwg.org/multipage/server-sent-events.html)
- [Socket.IO — How It Works](https://socket.io/docs/v4/how-it-works)
- [RFC 6455 — The WebSocket Protocol](https://datatracker.ietf.org/doc/html/rfc6455)
