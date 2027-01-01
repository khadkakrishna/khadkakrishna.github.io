# Video Transcoding Pipeline

> **TLDR:** A video transcoding pipeline re-encodes uploaded source videos into multiple resolutions, bitrates, and codecs through a parallelized worker fleet, producing the renditions needed for adaptive bitrate streaming across every device and network condition.

## Description

- When a user uploads a video, it could arrive in any of hundreds of format combinations -- an iPhone shooting in H.265/HEVC, a screen recorder producing VP9 in WebM, a camera outputting MPEG-4 with AAC audio.
- The transcoding pipeline's job is to normalize this chaotic input into a standardized set of output renditions that the platform's player can consume. This means producing multiple resolution/bitrate pairs (e.g., 360p, 480p, 720p, 1080p, sometimes 4K) in one or more codecs (H.264 for broad compatibility, H.265 for efficiency, VP9/AV1 for royalty-free options), packaged for adaptive bitrate streaming protocols like HLS or DASH.
- Transcoding is among the most computationally intensive operations in software engineering. Encoding a single minute of 1080p video can take several minutes of CPU time. For a platform like YouTube that receives over 500 hours of video every minute, this requires a massive distributed processing fleet.
- The key to making this tractable is chunked parallel encoding: the source video is split into short segments (typically 2-6 second GOP-aligned chunks), each segment is encoded independently on a different worker machine, and the results are reassembled into the final output. This approach turns a serial 30-minute encoding job into hundreds of parallel 5-second jobs.
- The pipeline is typically orchestrated by a job queue and state machine. When a new video arrives in object storage, an S3 event triggers the pipeline.
- A controller service creates the transcode job, determines the appropriate bitrate ladder (which renditions to produce), splits the source into segments, and enqueues an encoding task for each segment at each quality level. A pool of stateless worker instances -- often running on spot or preemptible instances to minimize cost -- pulls tasks from the queue, performs the encoding using FFmpeg or a hardware encoder, and writes the output segment to storage.
- The controller monitors progress, handles failures and retries, and triggers the assembly step once all segments for a rendition are complete.
- Quality-aware encoding is a significant area of optimization. Simple pipelines use a fixed bitrate ladder (the same resolution/bitrate pairs for every video). But a video of a static presentation slide needs far fewer bits than an action movie scene at the same resolution.
- Netflix pioneered "per-title encoding," which analyzes each video's complexity and generates a custom bitrate ladder that optimizes quality at every resolution. This can reduce bandwidth by 20-50% while maintaining the same perceptual quality, measured by metrics like VMAF (Video Multimethod Assessment Fusion).
- Post-transcoding, the pipeline generates the manifest files (HLS .m3u8 or DASH .mpd) that list all available renditions and their segment URLs, extracts a poster thumbnail and spritesheet for preview scrubbing, updates the video's database record with metadata (duration, resolution, codec), and notifies the user that their video is ready for playback.
- The entire process -- from upload complete to playable -- should ideally take minutes, not hours, which requires careful capacity planning and queue management.

## Types / Categories

- **Fixed bitrate ladder** -- Every video is encoded to the same set of resolution/bitrate pairs (e.g., 360p@600kbps, 720p@2.5Mbps, 1080p@5Mbps). Simple to implement and reason about, but wastes bits on simple content and starves complex content.
- **Per-title encoding** -- Each video gets a custom bitrate ladder based on an analysis of its complexity (scene motion, detail, grain). Produces better quality at lower bitrates but requires a pre-analysis pass and more sophisticated pipeline logic.
- **Just-in-time transcoding** -- Encoding happens on first playback rather than at upload. Reduces wasted compute for videos that are never watched, but introduces playback startup latency. Used by some platforms for long-tail content.
- **Live transcoding** -- Real-time encoding of live streams into multiple renditions for adaptive bitrate delivery. Requires ultra-low latency (sub-second encoding per segment) and dedicated, always-on encoder capacity, unlike the batch-oriented VOD pipeline.
- **GPU-accelerated encoding** -- Uses hardware encoders (NVIDIA NVENC, AMD AMF, Intel QuickSync) for dramatically faster encoding. Trades some quality and codec flexibility for 5-10x speed improvement. Cost-effective for latency-sensitive workloads.
- **Cloud-managed transcoding** -- Services like AWS Elemental MediaConvert, Google Transcoder API, and Azure Media Services handle the infrastructure. Easier to operate but less customizable and more expensive per-minute at scale.

## Key Concepts

- **Transcoding** -- Converting the source video from one codec/container to another (e.g., H.264 in MP4, H.265, VP9, AV1) at various quality levels (1080p, 720p, 480p, 360p). Each codec offers different compression efficiency and compatibility tradeoffs: H.264 is universally supported but less efficient; H.265 offers ~40% bitrate savings but has licensing costs; AV1 is royalty-free with the best compression but demands significant encoding compute.

- **Chunked parallel encoding** -- Split the source into short segments (e.g., 4-second GOPs, or Groups of Pictures), encode each segment independently on different machines, and reassemble the output for massive parallelism. This approach is possible because each GOP starts with a keyframe that can be decoded independently. The challenge is ensuring seamless reassembly -- audio/video sync, consistent quality across chunk boundaries, and correct timestamps.

- **Adaptive bitrate (ABR) ladder** -- Produce a set of renditions at different bitrate/resolution pairs; the player switches between them based on the viewer's bandwidth (HLS, DASH). A typical ladder might include 6-8 renditions ranging from 240p for the worst connections to 4K for the best. The convex hull optimization approach (pioneered by Netflix) identifies the set of renditions that maximizes quality per bit, discarding renditions where a lower resolution at higher bitrate looks better than a higher resolution at its minimum viable bitrate.

- **Job queue and orchestration** -- A message queue (SQS, Kafka) dispatches encoding jobs to a pool of stateless workers; an orchestrator tracks job state, retries failures, and assembles the final output. The orchestrator is typically implemented as a state machine (AWS Step Functions, Temporal, or a custom solution) that tracks the lifecycle: source_received -> analyzing -> splitting -> encoding -> assembling -> manifesting -> complete. Idempotent workers and at-least-once delivery ensure no work is lost.

- **Cost optimization** -- Use spot/preemptible instances for encoding workers; hardware encoders (NVENC, AWS Elemental) can reduce cost-per-minute but limit codec flexibility. Spot instances can be interrupted, so workers must be designed for graceful shutdown: they save progress, release the current chunk back to the queue, and another worker picks it up. At scale, this can reduce encoding costs by 60-80% compared to on-demand pricing.

- **Quality metrics** -- Use VMAF, SSIM, or PSNR to evaluate output quality and optimize the bitrate ladder (per-title encoding chooses the best bitrate for each video's complexity). VMAF (Video Multimethod Assessment Fusion), developed by Netflix, is the industry standard for perceptual quality measurement. It correlates highly with human perception and is used to validate that each rendition meets minimum quality thresholds and to optimize the bitrate ladder across the entire video catalog.

- **Thumbnail and sprite generation** -- The pipeline also generates poster thumbnails (used before playback starts), animated preview thumbnails (used on hover in Netflix-style UIs), and sprite sheets (tiled images used for scrubber preview during seek). These are generated from keyframes at regular intervals throughout the video and are relatively cheap to produce compared to full transcoding.

## Diagram

The source video is split into segments that are transcoded in parallel across a worker fleet for every rung of the bitrate ladder, then stitched into manifests.

```mermaid
flowchart TD
    UP["Source upload completes"] --> Q1["Job queue"]
    Q1 --> PRE["Probe and validate (ffprobe)"]
    PRE --> SPLIT["Split into GOP-aligned segments"]
    SPLIT --> T1["Worker: 1080p segments"]
    SPLIT --> T2["Worker: 720p segments"]
    SPLIT --> T3["Worker: 480p segments"]
    SPLIT --> T4["Worker: audio tracks"]
    T1 --> JOIN["Join: all segments done?"]
    T2 --> JOIN
    T3 --> JOIN
    T4 --> JOIN
    JOIN --> PKG["Package HLS/DASH, write manifests"]
    PKG --> ST[("Object storage")]
    PKG --> PUB["Mark video as ready"]
    T1 -. "failure: retry segment" .-> Q1
```

## Sample Code

This Python script builds the ffmpeg commands for a bitrate ladder, which a worker or queue consumer would run per rendition.

```python
import subprocess
from dataclasses import dataclass


@dataclass(frozen=True)
class Rendition:
    name: str
    height: int
    video_kbps: int
    audio_kbps: int


LADDER = [
    Rendition("1080p", 1080, 5000, 192),
    Rendition("720p", 720, 2800, 128),
    Rendition("480p", 480, 1200, 96),
    Rendition("360p", 360, 600, 64),
]


def ffmpeg_cmd(src: str, out_dir: str, r: Rendition) -> list[str]:
    return [
        "ffmpeg", "-y", "-i", src,
        "-vf", f"scale=-2:{r.height}",           # keep aspect ratio, even width
        "-c:v", "libx264", "-b:v", f"{r.video_kbps}k",
        "-maxrate", f"{int(r.video_kbps * 1.07)}k", "-bufsize", f"{r.video_kbps * 2}k",
        "-g", "96", "-keyint_min", "96", "-sc_threshold", "0",  # fixed GOP so renditions align
        "-c:a", "aac", "-b:a", f"{r.audio_kbps}k",
        "-f", "hls", "-hls_time", "4", "-hls_playlist_type", "vod",
        f"{out_dir}/{r.name}/index.m3u8",
    ]


def transcode(src: str, out_dir: str) -> None:
    for r in LADDER:  # in production each rendition is its own queued task
        subprocess.run(ffmpeg_cmd(src, out_dir, r), check=True)
```

## Publish a playable rendition set

A retry can report the same rendition twice. Counting successful events can make the video appear ready before a required resolution exists. Check the set of verified outputs per source generation.

```python
required = {360, 720, 1080}
ready = set()
for height in [360, 720, 720, 1080]:
    ready.add(height)
    print(height, required <= ready)
```

```text
360 False
720 False
720 False
1080 True
```

## Common Interview Questions

- How would you design a video processing pipeline that can handle 1000 video uploads per minute with each video needing 8 different renditions?
- What is per-title encoding and why does it produce better results than a fixed bitrate ladder?
- How do you handle encoding failures in a distributed transcoding pipeline -- what if a worker crashes halfway through encoding a segment?
- What are the tradeoffs between H.264, H.265, VP9, and AV1 for a video streaming platform, and how do you decide which codecs to support?
- How would you optimize the cost of a transcoding pipeline that runs thousands of encoding jobs per hour?

## Real-World Examples

- **Netflix** -- Pioneered per-title encoding optimization, analyzing each piece of content to generate a custom bitrate ladder that minimizes bandwidth while maximizing perceptual quality. Their pipeline processes thousands of hours of content using a distributed encoding fleet, producing renditions in H.264, H.265, VP9, and AV1 depending on device support.
- **YouTube** -- Operates one of the world's largest transcoding pipelines, processing over 500 hours of video uploaded every minute. They use a combination of software and hardware encoders, with a priority system that quickly generates lower-quality renditions for immediate playback and produces higher-quality versions (VP9, AV1) asynchronously over hours.
- **Twitch** -- Handles both live transcoding (real-time encoding of live streams into multiple quality levels) and VOD transcoding (re-encoding recorded streams for later playback). Their live pipeline must encode segments in less than the segment duration to maintain real-time delivery, using dedicated GPU-accelerated encoder fleets.

## Review questions

**1. When can the manifest appear earlier?**

A progressive policy may publish a verified subset if every listed segment is available and references align.

**2. Why include the source generation?**

An obsolete job could complete after replacement and mix two different videos in one manifest.

## Useful Links

- [Netflix Tech Blog -- Per-Title Encode Optimization](https://netflixtechblog.com/per-title-encode-optimization-7e99442b62a2)
- [FFmpeg Documentation](https://ffmpeg.org/ffmpeg.html)
- [AWS Elemental MediaConvert](https://aws.amazon.com/mediaconvert/)
- [YouTube -- How YouTube Processes Video](https://blog.youtube/inside-youtube/)
- [Apple -- HTTP Live Streaming (HLS)](https://developer.apple.com/documentation/http-live-streaming)
