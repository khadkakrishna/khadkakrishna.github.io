# HTTP, REST, and gRPC

> **TLDR:** HTTP is the foundation protocol of the web, REST is an architectural style built on HTTP conventions, and gRPC is a high-performance RPC framework using HTTP/2 and Protocol Buffers -- choosing between them depends on whether you need browser compatibility or internal service performance.

## Description

- HTTP, REST, and gRPC represent three layers of abstraction for building networked APIs -- HTTP provides the transport protocol, REST provides architectural conventions, and gRPC optimizes for machine-to-machine communication.
- Understanding their relationships and tradeoffs is essential for system design.
- HTTP (Hypertext Transfer Protocol) is the application-layer protocol that powers the web, defining how clients and servers exchange messages using methods, status codes, headers, and bodies.
- HTTP/1.1 introduced persistent connections and chunked transfer encoding; HTTP/2 added binary framing, multiplexing, header compression, and server push; HTTP/3 (built on QUIC over UDP) further reduces connection setup latency.
- REST (Representational State Transfer) is an architectural style, not a protocol, defined by Roy Fielding in his 2000 dissertation.
- REST APIs model the world as resources identified by URLs and manipulated through HTTP methods (GET retrieves, POST creates, PUT replaces, DELETE removes).
- REST emphasizes statelessness, uniform interfaces, and hypermedia, making it the natural choice for public-facing APIs consumed by browsers and mobile clients.
- gRPC uses Protocol Buffers for schema definition and binary serialization, HTTP/2 for transport, and code generation for strongly-typed client and server interfaces.
- Protobuf messages are smaller and faster to serialize/deserialize than JSON, and HTTP/2 multiplexing eliminates head-of-line blocking.
- gRPC supports four communication patterns: unary, server streaming, client streaming, and bidirectional streaming -- making it ideal for internal service-to-service communication where performance and type safety matter more than browser compatibility.
- The choice between REST and gRPC is not absolute -- many architectures use both: REST for external APIs consumed by browsers and third-party developers, and gRPC for internal service communication where performance is critical.
- API gateways often translate between the two, accepting REST from external clients and forwarding gRPC to internal services.

## Types / Categories

- **REST over HTTP/1.1** is the most widely deployed API style, using JSON payloads and text-based HTTP; maximally compatible with browsers, proxies, and tooling.
- **REST over HTTP/2** gains multiplexing and header compression benefits while maintaining REST conventions and JSON payloads.
- **gRPC (unary)** provides simple request-response RPC with binary protobuf payloads, offering lower latency and smaller message sizes than REST/JSON.
- **gRPC streaming** supports server-streaming, client-streaming, and bidirectional-streaming RPCs for real-time data flows and long-lived connections.
- **gRPC-Web** is a browser-compatible variant of gRPC that uses an Envoy proxy to translate between browser-friendly HTTP/1.1 and native gRPC/HTTP/2.
- **JSON-RPC and XML-RPC** are simpler RPC protocols that use JSON or XML over HTTP; less commonly used in modern systems but still found in legacy architectures.

## Key Concepts

- **REST** uses HTTP verbs (GET, POST, PUT, DELETE) and resource-based URLs to model CRUD operations on entities. The REST constraint of statelessness means each request is self-contained, which simplifies horizontal scaling (any server can handle any request). REST's simplicity and ubiquity make it the default choice for APIs that need broad compatibility.

- **gRPC** uses Protocol Buffers for schema definition and binary serialization, providing smaller payloads and faster (de)serialization than JSON. A typical protobuf message is 3-10x smaller than its JSON equivalent, and serialization is 5-20x faster. For high-throughput internal services, these savings compound into significant performance improvements.

- **HTTP/2** enables multiplexing, header compression, and server push, which gRPC leverages for efficient bidirectional streaming. Multiplexing allows many requests to share a single TCP connection without head-of-line blocking, reducing connection management overhead. This is why gRPC requires HTTP/2 rather than HTTP/1.1.

- **Content negotiation** in REST lets clients request different representations (JSON, XML, Protocol Buffers) via Accept headers. This flexibility allows a single REST endpoint to serve multiple client types. In practice, JSON has become the dominant format for REST APIs, but content negotiation remains useful for backward compatibility.

- **Streaming** in gRPC supports unary, server-streaming, client-streaming, and bidirectional-streaming RPCs for real-time data flows. Server streaming is useful for pushing updates (like stock prices), client streaming for uploading large files in chunks, and bidirectional streaming for chat-like interactions. REST has no native streaming support, though Server-Sent Events and WebSockets fill this gap.

- **Code generation** from .proto files gives gRPC clients and servers strongly-typed interfaces in multiple languages. A single .proto definition generates Java, Python, Go, C++, and other language bindings automatically. This eliminates the class of bugs caused by hand-crafting HTTP requests and parsing JSON responses, and keeps client and server in sync.

## Diagram

Browsers reach REST over HTTP/1.1 or HTTP/2, while internal services talk gRPC over multiplexed HTTP/2 streams on one TCP connection.

```mermaid
flowchart LR
    B["Browser"] -->|"REST + JSON (HTTP/1.1)"| GW["API gateway"]
    W["Web client (gRPC-Web)"] -->|"HTTP/1.1"| EP["Envoy proxy"]
    EP -->|"gRPC (HTTP/2)"| U
    GW -->|"gRPC (HTTP/2, protobuf)"| U["User service"]
    GW -->|"gRPC (HTTP/2, protobuf)"| O["Order service"]
    subgraph Conn["Single HTTP/2 connection"]
        S1["Stream 1: GetUser"]
        S2["Stream 3: ListOrders"]
        S3["Stream 5: WatchOrders (server streaming)"]
    end
    GW --- Conn
    Conn --- O
    P[".proto file"] -.->|"codegen"| U
    P -.->|"codegen"| O
```

## Sample Code

A Protocol Buffers service definition covering unary and server-streaming RPCs, the single source of truth for generated gRPC stubs.

```protobuf
syntax = "proto3";

package orders.v1;

import "google/protobuf/timestamp.proto";

service OrderService {
  // Unary: one request, one response (like GET /v1/orders/{id})
  rpc GetOrder(GetOrderRequest) returns (Order);

  // Server streaming: push status updates over one HTTP/2 stream
  rpc WatchOrders(WatchOrdersRequest) returns (stream OrderEvent);
}

message GetOrderRequest {
  string order_id = 1;
}

message WatchOrdersRequest {
  string customer_id = 1;
}

message Order {
  string order_id = 1;
  string customer_id = 2;
  Status status = 3;
  int64 total_cents = 4;          // integers avoid float rounding on money
  google.protobuf.Timestamp created_at = 5;

  enum Status {
    STATUS_UNSPECIFIED = 0;       // proto3 requires a zero default
    PENDING = 1;
    SHIPPED = 2;
    DELIVERED = 3;
  }
}

message OrderEvent {
  Order order = 1;
  string event_type = 2;
}
```

## Estimate serialization overhead

Compare two measured payload sizes under the same call rate. This isolates transfer volume. Encoding CPU, compression, framing and connection reuse can dominate elapsed time in a real comparison.

```python
calls = 2000
for payload in (900, 360):
    print(calls * payload / 1_000_000, "MB/s")
```

```text
1.8 MB/s
0.72 MB/s
```

## Common Interview Questions

- When would you choose gRPC over REST, and when would REST be the better choice?
- How does HTTP/2 multiplexing work, and why does gRPC depend on it?
- What are the tradeoffs of binary serialization (protobuf) versus text serialization (JSON)?
- How would you design an API that needs to support both browser clients and internal services?
- Explain the four streaming modes in gRPC and give a use case for each.

## Real-World Examples

- **Google Cloud APIs:** Google offers both REST and gRPC interfaces for most of their cloud services, allowing developers to choose the style that fits their needs. Internally, Google services communicate almost exclusively via gRPC (and its predecessor, Stubby).
- **Netflix:** Netflix uses gRPC for internal service-to-service communication (with protobuf schemas) while exposing REST APIs for their public-facing interfaces consumed by client applications on various devices.
- **Envoy proxy:** Envoy, widely used in service meshes, natively supports both HTTP/REST and gRPC, enabling transparent protocol translation. It can accept gRPC from clients and route to REST backends, or vice versa.

## Review questions

**1. Does the smaller message prove lower latency?**

No. Measure serialization, queueing and network time for the same schema and clients.

**2. Why might a public API still use JSON?**

Human inspection and broad client support can outweigh the bandwidth savings.

## Useful Links

- [Mozilla MDN — HTTP Overview](https://developer.mozilla.org/en-US/docs/Web/HTTP/Overview)
- [Roy Fielding — Architectural Styles and the Design of Network-based Software Architectures (REST Dissertation)](https://www.ics.uci.edu/~fielding/pubs/dissertation/rest_arch_style.htm)
- [gRPC Official Documentation](https://grpc.io/docs/)
- [Protocol Buffers Documentation](https://protobuf.dev/)
- [Google Cloud — Choosing Between REST and gRPC](https://cloud.google.com/blog/products/api-management/understanding-grpc-openapi-and-rest-and-when-to-use-them)
