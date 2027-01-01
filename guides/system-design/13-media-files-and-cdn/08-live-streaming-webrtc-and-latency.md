# Live Streaming, WebRTC, and Latency

> **TLDR:** Live streaming protocols exist on a latency-vs-scalability spectrum, from sub-second WebRTC for interactive use cases to 10-30 second HLS/DASH for broadcast-scale delivery, and choosing the right protocol is a core system design decision.

## Description

- Live streaming is fundamentally about delivering audio and video from a source to one or more viewers in real time, but "real time" means very different things depending on the use case.
- A video call between two people demands sub-second latency so that conversation flows naturally. A live auction or sports betting platform needs latency under two seconds so that bids and wagers are meaningful. A concert livestream or gaming broadcast can tolerate several seconds of delay, while a 24/7 news stream can afford 10-30 seconds without degrading the experience.
- The protocol and architecture you choose directly determines where on this spectrum your system lands.
- WebRTC (Web Real-Time Communication) sits at the low-latency end. Built into modern browsers via standardized APIs, it uses SRTP for encrypted media transport, ICE for NAT traversal, and DTLS for key exchange. In peer-to-peer mode, WebRTC achieves sub-200ms latency, making it ideal for video conferencing.
- However, pure peer-to-peer does not scale beyond a handful of participants because each additional viewer requires the sender to encode and transmit another copy of the stream. Selective Forwarding Units (SFUs) solve this by receiving one stream from the sender and forwarding it to many viewers without transcoding, preserving low latency while scaling to hundreds or even thousands of viewers.
- For broadcast-scale delivery to millions of concurrent viewers, the industry standard is RTMP ingest combined with HLS or DASH delivery. The broadcaster sends an RTMP stream to an origin server, which transcodes it into multiple bitrate renditions and packages it into short segments (typically 2-6 seconds each). These segments are distributed via CDN to viewers worldwide.
- Traditional HLS adds 10-30 seconds of latency because players buffer multiple segments before starting playback. Apple's Low-Latency HLS (LL-HLS) and DASH's equivalent LL-DASH reduce this to 2-4 seconds by using partial segments and server-push mechanisms, striking a balance between latency and scale.
- The architecture for a live streaming system often involves a cascade topology. The origin server pushes the stream to regional relay servers, which in turn push to edge servers close to viewers. This tree structure minimizes load on the origin and reduces latency for geographically distributed audiences.
- For ultra-low-latency use cases at scale, companies combine WebRTC-based SFUs at the edge with a cascading relay backbone, achieving sub-second delivery to tens of thousands of viewers simultaneously.
- Adaptive bitrate (ABR) streaming is essential in all of these architectures. The player monitors network conditions and switches between quality tiers in real time, preventing buffering on slow connections while delivering the best possible quality on fast ones.
- In live streaming, ABR is more challenging than in VOD because the player cannot look ahead in the buffer -- it must make switching decisions with minimal data and react quickly to bandwidth fluctuations.

## Types / Categories

- **WebRTC (Peer-to-Peer)** -- Sub-200ms latency for direct communication between two or a few participants; built into browsers with no plugin required; ideal for video calls and small interactive sessions.
- **WebRTC via SFU** -- Sub-second latency scaled to hundreds or thousands of viewers by routing streams through a server that forwards without transcoding; used in platforms like Zoom and Clubhouse.
- **RTMP Ingest + HLS/DASH Delivery** -- The broadcaster sends RTMP to an origin; the origin transcodes and packages into HLS/DASH segments distributed via CDN; 10-30 second latency at massive scale.
- **Low-Latency HLS (LL-HLS) / LL-DASH** -- Extensions to HLS and DASH that use partial segments and blocking playlist reloads to reduce latency to 2-4 seconds while retaining CDN scalability.
- **CMAF (Common Media Application Format)** -- A unified container format that allows a single set of segments to serve both HLS and DASH players, simplifying the packaging pipeline for low-latency delivery.
- **WebTransport / QUIC-based Streaming** -- Emerging protocols that use QUIC for media transport, offering lower latency than TCP-based HLS while retaining better congestion control than raw UDP.

## Key Concepts

- **Latency spectrum** -- WebRTC achieves sub-second latency via peer-to-peer or SFU; RTMP/FLV delivers 2-5 seconds; LL-HLS and LL-DASH target 2-6 seconds; traditional HLS/DASH adds 10-30 seconds. The lower the latency, the higher the infrastructure complexity and cost, so matching protocol to use case is a critical design tradeoff.

- **WebRTC** -- A peer-to-peer protocol suite (SRTP, ICE, DTLS) built into browsers that enables real-time audio, video, and data channels. It handles NAT traversal via STUN/TURN servers and encrypts all media by default. While ideal for video conferencing, scaling beyond a few dozen participants requires server-side infrastructure like SFUs or MCUs.

- **SFU (Selective Forwarding Unit)** -- A server that receives one stream from a publisher and forwards it to many subscribers without transcoding, preserving low latency. Unlike an MCU (Multipoint Control Unit), the SFU does not mix streams, so each viewer receives individual streams and the client handles layout. This design is simpler, cheaper, and lower-latency than MCU-based architectures.

- **RTMP ingest + HLS delivery** -- The broadcaster sends RTMP to an origin server, which segments and packages the stream into HLS/DASH for CDN delivery. This is the most widely used architecture for large-scale live streaming (Twitch, YouTube Live, Facebook Live). RTMP is being gradually replaced by SRT and RIST for ingest, but the segmented-delivery model remains dominant.

- **Low-Latency HLS (LL-HLS)** -- Apple's extension to HLS that uses partial segments (sub-second fragments published before the full segment is complete) and blocking playlist reloads (the server holds the playlist request until a new segment is ready). This eliminates polling delays and reduces glass-to-glass latency to approximately 2-4 seconds while remaining fully compatible with CDN infrastructure.

- **Edge compute and cascading** -- For global audiences, the stream is cascaded through a tree of relay servers or edge SFUs to minimize both latency and origin load. Each layer of the cascade adds a small amount of latency, so the tree depth is kept shallow (typically 2-3 levels). Edge compute can also be used for per-viewer watermarking, ad insertion, and ABR packaging.

- **Adaptive Bitrate (ABR) in live** -- The encoder produces multiple renditions (e.g., 360p, 720p, 1080p), and the player dynamically switches between them based on measured bandwidth and buffer health. In live streaming, ABR algorithms must be more aggressive than in VOD because there is no large buffer to absorb bandwidth drops.

## Diagram

A broadcaster ingests once, then viewers are served over different paths that trade latency against scalability.

```mermaid
flowchart LR
    B["Broadcaster (OBS)"] -- "RTMP / SRT / WHIP" --> I["Ingest server"]
    I --> T["Live transcoder: ABR ladder"]
    T --> PK["Packager: 2s CMAF chunks"]
    PK --> CDN["CDN edge cache"]
    CDN -- "LL-HLS / DASH, 3-8 s" --> V1["Large audience viewers"]
    PK -- "HLS 6s segments, 15-30 s" --> CDN
    I --> SFU["WebRTC SFU cluster"]
    SFU -- "WebRTC, under 500 ms" --> V2["Interactive viewers (auctions, calls)"]
    T --> REC[("Recording to object storage")]
```

## Sample Code

This Python helper estimates glass-to-glass latency per protocol from its component delays, which makes the latency-versus-scale tradeoff concrete.

```python
from dataclasses import dataclass


@dataclass
class Protocol:
    name: str
    segment_s: float      # packaging unit (0 for frame-based protocols)
    player_buffer: int    # segments (or chunks) buffered before playback
    fixed_ms: int         # encode + ingest + network + CDN overhead
    max_viewers_per_node: int


PROTOCOLS = [
    Protocol("WebRTC (SFU)",    0.0, 0, 300,    1_000),
    Protocol("LL-HLS (CMAF)",   0.5, 3, 1_500,  50_000),
    Protocol("HLS (6s segs)",   6.0, 3, 2_000, 100_000),
]


def latency_s(p: Protocol) -> float:
    # The player must buffer N segments plus one being produced
    return p.fixed_ms / 1000 + p.segment_s * (p.player_buffer + 1)


def nodes_needed(p: Protocol, viewers: int) -> int:
    return -(-viewers // p.max_viewers_per_node)  # ceiling division


for p in PROTOCOLS:
    print(f"{p.name:16} latency ~{latency_s(p):5.1f}s  "
          f"nodes for 1M viewers: {nodes_needed(p, 1_000_000):>5}")
```

## Trade jitter tolerance for latency

A receiver schedules playback a fixed time after capture. Larger buffers absorb more variation while pushing every frame later. Count arrivals past each deadline assuming the clocks have been aligned.

```python
delays = [40, 45, 92, 48, 155]
for buffer_ms in (60, 100, 160):
    print(buffer_ms, sum(d > buffer_ms for d in delays))
```

```text
60 2
100 1
160 0
```

## Common Interview Questions

- How would you design a live streaming system that supports both a low-latency interactive mode and a broadcast mode for millions of viewers?
- What are the tradeoffs between using WebRTC-based SFUs and LL-HLS for a live sports streaming platform?
- How does an SFU differ from an MCU, and when would you choose each?
- How would you handle a sudden spike in viewers (e.g., a viral live event) without degrading latency?
- Explain how Low-Latency HLS reduces latency compared to traditional HLS. What are the infrastructure requirements?

## Real-World Examples

- **Twitch** -- Uses RTMP ingest from broadcasters, transcodes into multiple HLS renditions, and delivers via a global CDN. Twitch has invested heavily in reducing latency, offering a "Low Latency" mode that achieves approximately 2 seconds using proprietary optimizations on top of HLS.
- **Zoom** -- Built on a global network of SFUs that forward WebRTC streams between participants. Zoom's architecture uses geographically distributed data centers with cascading relays to minimize latency for international calls, achieving sub-300ms glass-to-glass latency for most users.
- **YouTube Live** -- Supports both traditional HLS delivery (10-15 second latency) and an ultra-low-latency mode (~2 seconds) using WebRTC-based delivery for smaller streams, demonstrating a hybrid architecture that adapts the protocol to the scale and latency needs of each stream.

## Review questions

**1. What does moving from 60 to 100 ms buy?**

One fewer late frame at the cost of 40 ms extra scheduled delay for all frames.

**2. When is retransmission useful?**

Only if detection, feedback and delivery can finish before the playout deadline.

## Useful Links

- [WebRTC.org — Official WebRTC Project](https://webrtc.org/)
- [Twitch Engineering — Low-Latency Video](https://blog.twitch.tv/en/tags/engineering/)
- [Apple — Low-Latency HLS](https://developer.apple.com/documentation/http-live-streaming/enabling-low-latency-http-live-streaming-ll-hls)
- [Mux — Live Streaming Protocols Compared](https://www.mux.com/articles/live-streaming-latency)
- [Wikipedia — Real-Time Messaging Protocol (RTMP)](https://en.wikipedia.org/wiki/Real-Time_Messaging_Protocol)
