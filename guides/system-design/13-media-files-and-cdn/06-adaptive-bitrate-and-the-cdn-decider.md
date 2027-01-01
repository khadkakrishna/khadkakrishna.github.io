# Adaptive Bitrate and the CDN Decider

> **TLDR:** Adaptive bitrate (ABR) streaming dynamically switches video quality during playback based on network conditions, while the CDN decider selects the optimal CDN or edge location for each segment request -- together they maximize video quality of experience across variable networks and global infrastructure.

## Description

- Adaptive bitrate streaming is the technology that makes modern video playback feel seamless despite wildly variable network conditions. Instead of downloading a single video file at a fixed quality, the player works with a manifest file that describes multiple renditions of the same video at different quality levels.
- The video is divided into short segments (typically 2-10 seconds each), and the player independently chooses which quality level to fetch for each segment. If the viewer's bandwidth drops, the player seamlessly switches to a lower quality rendition. When bandwidth recovers, it steps back up to higher quality. This all happens without the viewer needing to do anything, and ideally without them noticing.
- The two dominant ABR protocols are HLS (HTTP Live Streaming, developed by Apple) and MPEG-DASH (Dynamic Adaptive Streaming over HTTP). Both work on the same principle: a manifest file (`.m3u8` for HLS, `.mpd` for DASH) lists the available renditions with their bitrates, resolutions, and codec information, along with URLs for each segment of each rendition.
- The player fetches the manifest, selects an initial rendition (usually conservative to ensure fast startup), and then adaptively adjusts quality segment by segment. Both protocols use standard HTTP for segment delivery, making them fully compatible with existing CDN infrastructure and HTTP caches.
- The player-side ABR algorithm is where much of the intelligence lives. There are two primary approaches: throughput-based and buffer-based.
- Throughput-based algorithms measure the download speed of recent segments and select the highest quality rendition that can be downloaded faster than the segment duration. Buffer-based algorithms monitor the player's buffer level and increase quality when the buffer is healthy or decrease it when the buffer is draining. Modern algorithms combine both signals, along with heuristics for handling startup, seek, and bandwidth estimation noise.
- The CDN decider is the server-side counterpart that optimizes delivery infrastructure. Large streaming platforms do not rely on a single CDN -- Netflix uses its own Open Connect CDN alongside third-party CDNs, Disney+ distributes across Akamai, CloudFront, and others, and most major platforms run multi-CDN strategies.
- The CDN decider is a server-side component that, for each playback session or even each segment request, selects which CDN should serve the content. It makes this decision based on real-time performance data (throughput, error rates, latency per CDN per region), geographic proximity of the viewer to available edge PoPs, current load on each CDN, contractual cost tiers, and CDN health checks.
- The interplay between client-side ABR and server-side CDN selection creates a feedback loop: the CDN decider routes the viewer to the best-performing CDN, which improves throughput, which allows the ABR algorithm to select a higher quality rendition, which improves the viewer's experience.
- Conversely, if a CDN is degraded, the decider reroutes traffic, and the ABR algorithm adapts to the new throughput characteristics. Together, they optimize what the industry calls Quality of Experience (QoE): startup time, rebuffering ratio, average bitrate, and bitrate stability.

## Types / Categories

- **Throughput-based ABR** -- Estimates available bandwidth from recent segment download speeds and selects the highest rendition that can be downloaded in time. Simple and reactive, but can oscillate when bandwidth is variable and may overestimate bandwidth in networks with large buffers.
- **Buffer-based ABR** -- Makes quality decisions based on the current buffer level rather than bandwidth estimation. When the buffer is full, it selects higher quality; when it is draining, it selects lower quality. More stable than throughput-based but slower to react to sudden bandwidth changes.
- **Hybrid ABR** -- Combines throughput estimation and buffer level signals, often with machine-learning models trained on QoE data. Most production players use hybrid approaches that balance responsiveness with stability.
- **Server-side ABR (SSAI)** -- The server or CDN edge decides which rendition to serve, rather than the client. Used in some live streaming and ad-insertion scenarios where the server has better visibility into network conditions or needs to control the stream for business reasons.
- **Multi-CDN with active steering** -- A decider service dynamically routes segment requests across multiple CDNs based on real-time performance telemetry, geographic proximity, cost, and CDN health. This is the standard architecture for large-scale streaming platforms.
- **DNS-based CDN selection** -- A simpler form of CDN steering that uses DNS resolution to direct clients to the best CDN. Less granular than per-segment steering (changes take effect on DNS TTL boundaries) but requires no client-side changes.

## Key Concepts

- **ABR protocols** -- HLS (Apple) and DASH (MPEG) define manifest files listing available renditions; the player fetches the manifest, then requests segments at the appropriate quality level. HLS uses `.m3u8` playlists with `.ts` or `.fmp4` segments, while DASH uses `.mpd` XML manifests with `.m4s` segments. HLS has historically had better Apple device support, while DASH is more flexible and standards-based. In practice, most platforms support both, sometimes using the CMAF (Common Media Application Format) container which is compatible with both protocols.

- **Player-side ABR logic** -- The client's ABR algorithm estimates available bandwidth (throughput-based) or monitors buffer level (buffer-based) and switches renditions up or down between segments. The algorithm must handle several edge cases: startup (when there is no bandwidth history), seeking (when the buffer is flushed), live streams (where buffer targets are much smaller), and bandwidth estimation noise (a single slow segment should not trigger an immediate quality drop). Production algorithms use exponential weighted moving averages, confidence intervals, and sometimes ML models trained on millions of playback sessions.

- **Bitrate ladder** -- A set of pre-encoded renditions at different resolution/bitrate combinations (e.g., 360p@500kbps, 720p@2Mbps, 1080p@5Mbps); per-title encoding tailors the ladder to each video's complexity. The ladder design is crucial: too few rungs and the player makes jarring quality jumps; too many and the CDN cache efficiency drops (more variants means more cache misses). A well-designed ladder has closely spaced rungs at common bandwidth ranges and wider gaps at extremes.

- **Multi-CDN strategy** -- Large platforms (Netflix, Disney+) distribute traffic across multiple CDNs (Akamai, CloudFront, Fastly) for redundancy and cost optimization. No single CDN performs best everywhere at all times -- one might be fastest in Europe while another leads in Asia. Multi-CDN also provides business leverage: if one provider raises prices or suffers an outage, traffic can shift seamlessly. The overhead is maintaining client-side logic or a decider service that can route between providers.

- **CDN decider / steering** -- A server-side component that, for each playback session or segment request, selects the optimal CDN based on real-time performance metrics, geographic proximity, cost tiers, and CDN health. The decider typically runs as a low-latency API that the player calls before starting playback (or periodically during playback) to get the current best CDN endpoint. More sophisticated systems embed steering in the manifest itself, listing CDN URLs in preference order, or use HTTP redirects at the segment level.

- **Quality of Experience (QoE)** -- Measured by startup time (time to first frame, ideally under 2 seconds), rebuffering ratio (percentage of playback time spent buffering, ideally under 0.5%), average bitrate (higher is better, indicating better visual quality), and bitrate stability (fewer quality switches means less visual disruption). The ABR algorithm and CDN decider jointly optimize these metrics, often with different priorities -- live sports streaming prioritizes low latency over quality, while movie streaming prioritizes sustained high quality over startup speed.

- **Segment duration and latency tradeoff** -- Shorter segments (2 seconds) allow the ABR algorithm to adapt more quickly to bandwidth changes and reduce end-to-end latency for live streams, but increase manifest size, CDN request rates, and per-segment overhead. Longer segments (10 seconds) are more efficient but slower to adapt. Most VOD platforms use 4-6 second segments; low-latency live streaming uses 1-2 second segments or even sub-second chunks (CMAF chunked transfer).

## Diagram

At session start the CDN decider picks a CDN, and during playback the player's ABR logic picks a rendition for each segment based on throughput and buffer level.

```mermaid
sequenceDiagram
    participant P as Player
    participant D as CDN decider
    participant M as Metrics store
    participant CA as CDN A
    participant CB as CDN B
    P->>D: Start playback (video, region, ISP)
    D->>M: Read CDN health, latency, cost
    D-->>P: Manifest with CDN A as primary, B as backup
    loop Every segment
        P->>P: Estimate throughput and buffer, choose rendition
        P->>CA: GET segment (720p)
        CA-->>P: Segment bytes
    end
    P->>CA: GET segment (times out)
    P->>CB: Failover, GET same segment
    P->>D: Report QoE (startup, rebuffer, bitrate)
    D->>M: Update CDN scores
```

## Sample Code

This Python sketch combines a throughput-plus-buffer ABR choice with a weighted CDN picker that avoids unhealthy CDNs.

```python
import random

LADDER_KBPS = [500, 1200, 2800, 5000]  # 360p, 480p, 720p, 1080p


def choose_rendition(throughput_kbps: float, buffer_s: float, current: int) -> int:
    """Return the index into LADDER_KBPS for the next segment."""
    if buffer_s < 5:
        return 0  # panic: avoid a rebuffer at all costs
    safe = throughput_kbps * 0.8  # keep headroom for variance
    best = max((i for i, b in enumerate(LADDER_KBPS) if b <= safe), default=0)
    if best > current and buffer_s < 15:
        return current  # only step up once the buffer is comfortable
    return best


CDNS = {
    # name: (cost per GB, recent error rate, p95 latency ms)
    "cdn_a": (0.02, 0.001, 80),
    "cdn_b": (0.03, 0.002, 60),
    "cdn_c": (0.015, 0.05, 120),
}


def pick_cdn() -> str:
    weights = {}
    for name, (cost, err, p95) in CDNS.items():
        if err > 0.02:
            continue  # health check: skip degraded CDNs
        weights[name] = 1.0 / (cost * (1 + p95 / 100))  # favor cheap and fast
    names = list(weights)
    return random.choices(names, [weights[n] for n in names])[0]
```

## Forecast stalls from download time

A four-second segment encoded at 6 Mbps contains roughly 24 megabits. On a 4 Mbps path it needs six seconds to arrive. Compare download time against three seconds of buffered playback before choosing a rendition.

```python
for bitrate in (2, 4, 6):
    download = 4 * bitrate / 4
    print(bitrate, max(0, download - 3))
```

```text
2 0
4 1.0
6 3.0
```

## Common Interview Questions

- How does adaptive bitrate streaming work end to end, from the manifest file to the player's quality selection algorithm?
- What are the tradeoffs between throughput-based and buffer-based ABR algorithms, and how do modern players combine both?
- Why would a streaming platform use multiple CDNs instead of a single provider, and how does the CDN decider select between them?
- How would you design a system that detects CDN degradation in real time and reroutes traffic within seconds?
- What metrics define video Quality of Experience, and how do the ABR algorithm and CDN decider work together to optimize them?

## Real-World Examples

- **Netflix** -- Operates the Open Connect CDN, a global network of dedicated appliances placed inside ISP networks, alongside third-party CDNs. Their CDN steering system uses real-time telemetry from player clients (throughput, error rates, startup times) to route new sessions to the best-performing CDN for that viewer's network. Their ABR algorithm is tuned to maximize average bitrate while keeping rebuffering under 0.1%.
- **YouTube** -- Uses Google's global network infrastructure for video delivery, with ABR logic in their custom player that handles everything from 144p on feature phones to 8K on high-end displays. They implement sophisticated bandwidth estimation that accounts for shared network connections and cross-device variability, and use server-side quality hints when the server has better information than the client.
- **Disney+** -- Runs a multi-CDN strategy across Akamai, AWS CloudFront, and other providers. During major launch events (like Marvel premieres that draw tens of millions of concurrent viewers), their CDN decider dynamically rebalances traffic across providers to prevent any single CDN from becoming overloaded, while their ABR algorithm starts conservatively to ensure fast startup during traffic spikes.

## Review questions

**1. Why can a 4 Mbps rendition still stall?**

Matching sustained bandwidth leaves no room for a short buffer, startup or network variation.

**2. What should influence CDN selection besides throughput?**

Consider startup delay, recent failures, regional performance and available segment replicas.

## Useful Links

- [Apple -- HTTP Live Streaming (HLS) Overview](https://developer.apple.com/documentation/http-live-streaming)
- [DASH Industry Forum -- MPEG-DASH](https://dashif.org/)
- [Netflix Tech Blog -- Open Connect CDN](https://netflixtechblog.com/open-connect-overview-baf0a4b6e3c0)
- [Mux -- ABR Streaming Explained](https://www.mux.com/articles/adaptive-bitrate-streaming)
- [Akamai -- Adaptive Bitrate Delivery](https://www.akamai.com/)
