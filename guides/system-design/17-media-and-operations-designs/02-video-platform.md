# A Video Platform

> **TLDR:** A video platform ingests, processes, stores, and streams video content to millions of concurrent viewers with adaptive quality and low buffering, spanning the upload pipeline, CDN delivery, adaptive bitrate streaming, and content discovery layers.

## Description

- Video platforms are among the most technically demanding systems to build and operate. YouTube serves over a billion hours of video per day, Netflix accounts for a significant percentage of all internet bandwidth, and TikTok processes millions of video uploads daily.
- The engineering challenges span the entire pipeline: accepting uploads of arbitrary size, transcoding video into multiple formats, storing petabytes of content, delivering it globally with minimal buffering, and helping users discover content.
- The upload and transcoding pipeline is the first major component. Uploaded files are received in chunks (enabling resumable uploads) and stored in object storage.
- A transcoding job queue processes the video into multiple resolutions (360p, 720p, 1080p, 4K) and codecs (H.264 for compatibility, VP9/AV1 for efficiency), generating thumbnail images and preview clips. A single uploaded video might produce 20-30 renditions.
- Transcoding is computationally expensive and is typically distributed across GPU-enabled worker pools.
- Adaptive bitrate streaming (ABR) enables smooth playback across varying network conditions. Protocols like HLS and DASH divide each rendition into small segments (typically 2-10 seconds).
- The video manifest file lists all available quality levels and their segment URLs. The player monitors download speed and buffer level, switching between quality levels segment by segment as bandwidth fluctuates.
- Content delivery through CDN is essential for global reach. Popular videos are cached at edge servers close to viewers, reducing latency and backbone bandwidth costs, with CDN cache hit rates typically 90%+ for popular content.
- Long-tail content may need to be fetched from origin storage, so CDN architecture must handle both hot cache hits and cold origin fetches efficiently. Multi-CDN strategies use multiple providers for resilience and cost optimization.
- Content moderation is a critical and often underestimated component. Automated classifiers scan uploaded content for nudity, violence, copyright violations, and policy-violating material before or shortly after publishing.
- At YouTube's scale, millions of videos are reviewed daily, making automation essential while maintaining accuracy to avoid both harmful content slipping through and legitimate content being incorrectly removed.

**Commonly asked at:** YouTube, Netflix, Meta

## Key Concepts

- **Transcoding pipeline**: Converting uploaded videos into multiple resolutions and codecs (H.264, VP9, AV1) using a distributed job queue; each resolution-codec combination is a separate rendition stored in object storage. AV1 provides 30-50% better compression than H.264 but is much slower to encode, so platforms typically use AV1 for popular content (worth the encoding cost) and H.264 for long-tail content. The pipeline also generates thumbnails, preview animations, and subtitle tracks.

- **Adaptive bitrate streaming (ABR)**: Protocols like HLS and DASH that let the player switch between quality levels segment by segment based on the viewer's bandwidth and device capabilities. ABR is what makes video streaming work over the unpredictable internet -- the player continuously adapts to network conditions, providing the highest quality possible without buffering. Buffer-based algorithms (using buffer level rather than bandwidth estimation) have proven more robust in practice.

- **CDN and edge caching**: Serving video segments from geographically distributed edge servers to minimize latency and backbone bandwidth; popular content is cached at the edge, while long-tail content is fetched from origin. CDN configuration for video involves optimizing cache key design (including resolution and segment number), TTL policies, and origin shield layers that prevent thundering herd on origin when a video goes viral.

- **Chunked upload and resumability**: Splitting large video files into chunks on the client side, uploading in parallel with retry per chunk, and assembling on the server for a robust upload experience. Each chunk is independently checksummed and acknowledged. If the upload is interrupted, the client queries the server for which chunks were received and resumes from where it left off. This is essential for mobile uploads on unreliable networks.

- **Content moderation**: Running automated classifiers (nudity, violence, copyright) on uploaded content before or shortly after publishing, with human review escalation paths. Copyright detection typically uses fingerprinting (audio/video hashing) to match against a database of copyrighted content. The moderation pipeline must balance speed (removing harmful content quickly) with accuracy (avoiding false removals of legitimate content).

- **Live streaming**: Ingesting real-time video via RTMP or SRT, transcoding with ultra-low latency, and distributing via CDN with segment sizes tuned for seconds-scale delay. Live streaming adds the constraint that the content does not exist yet -- it must be transcoded and distributed in real time. Segment sizes are reduced (1-2 seconds instead of 6-10 seconds) to minimize latency, at the cost of slightly less efficient compression.

## Diagram

Uploaded chunks flow through object storage and a transcoding queue into renditions, which a CDN serves to an adaptive-bitrate player.

```mermaid
flowchart LR
    U["Client (chunked upload)"] --> API["Upload API"]
    API --> RAW["Object storage (raw)"]
    RAW --> Q["Transcode job queue"]
    Q --> W["GPU worker pool"]
    W --> R["Object storage (renditions + segments)"]
    RAW --> MOD["Moderation classifiers"]
    MOD -->|"approved"| PUB["Publish + manifest"]
    R --> PUB
    PUB --> O["Origin shield"]
    O --> CDN["CDN edge cache"]
    CDN --> P["ABR player (HLS or DASH)"]
    P -->|"switch quality per segment"| CDN
```

## Sample Code

This script builds an HLS master playlist for a rendition ladder and implements a simple buffer-based ABR choice like a player would make per segment.

```python
# Rendition ladder: (name, bandwidth in bits/s, resolution)
LADDER = [
    ("360p",  800_000,   "640x360"),
    ("720p",  2_800_000, "1280x720"),
    ("1080p", 5_000_000, "1920x1080"),
]

def master_playlist(video_id: str) -> str:
    """Manifest listing every quality level the player may switch between."""
    lines = ["#EXTM3U", "#EXT-X-VERSION:3"]
    for name, bw, res in LADDER:
        lines.append(f"#EXT-X-STREAM-INF:BANDWIDTH={bw},RESOLUTION={res}")
        lines.append(f"/v/{video_id}/{name}/index.m3u8")  # per-rendition segment list
    return "\n".join(lines)

def pick_rendition(buffer_s: float, current: int) -> int:
    """Buffer-based ABR: use buffer level, not bandwidth estimates."""
    if buffer_s < 5 and current > 0:
        return current - 1            # near stall: step down immediately
    if buffer_s > 20 and current < len(LADDER) - 1:
        return current + 1            # comfortable buffer: step up one level
    return current                    # otherwise stay put to avoid flapping

print(master_playlist("abc123"))
level = 2
for buf in [25, 12, 4, 3, 18, 22]:    # buffer seconds after each segment
    level = pick_rendition(buf, level)
    print(f"buffer={buf:>2}s -> {LADDER[level][0]}")
```

## Calculate rendition storage versus delivery

A ten-minute upload produces three bitrate variants. Storage includes every variant while a viewer selects one per segment. Estimate decimal megabytes, ignoring audio, headers and bitrate variation.

```python
seconds = 600
rates = [1, 3, 6]
print(seconds * sum(rates) / 8)
print((300 * rates[0] + 300 * rates[2]) / 8)
```

```text
750.0
262.5
```

## Common Interview Questions

- Design the video upload and transcoding pipeline for a platform that receives 100,000 video uploads per hour.
- How does adaptive bitrate streaming work? Walk through what happens when a viewer's bandwidth drops mid-video.
- How would you design the CDN caching strategy for a video platform with both viral content and a long tail?
- Describe how you would handle live streaming at scale, including the tradeoff between latency and quality.
- How do you implement content moderation for a video platform that receives millions of uploads per day?

## Real-World Examples

- **YouTube**: The world's largest video platform, serving over a billion hours of video daily, using a global CDN, sophisticated transcoding pipeline (supporting AV1), and AI-powered content moderation at massive scale.
- **Netflix**: Invested heavily in video encoding optimization (including per-scene encoding that adjusts bitrate based on content complexity) and operates Open Connect, their own CDN with servers embedded in ISP networks worldwide.
- **TikTok**: Processes millions of short-form video uploads daily with automated moderation, using efficient mobile-optimized encoding and a global CDN to deliver content with minimal latency.

## Review questions

**1. Why does the viewer consume only 262.5 MB?**

Half the playback uses 1 Mbps and half uses 6 Mbps. The middle variant is stored but never fetched.

**2. Which metric justifies adding a variant?**

Compare reduced rebuffering or startup delay for affected viewers with extra encoding and storage cost.

## Useful Links

- [YouTube Engineering -- Serving Video at Scale](https://research.google/pubs/)
- [Netflix Tech Blog -- Optimizing the Netflix Streaming Experience](https://netflixtechblog.com/)
- [Apple -- HTTP Live Streaming (HLS) Documentation](https://developer.apple.com/streaming/)
- [FFmpeg Documentation](https://ffmpeg.org/documentation.html)
- [Wikipedia -- Adaptive bitrate streaming](https://en.wikipedia.org/wiki/Adaptive_bitrate_streaming)
