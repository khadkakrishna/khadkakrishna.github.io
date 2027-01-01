# A Photo-Sharing Interview

> **TLDR:** A photo-sharing platform lets users upload, store, and share photos with followers, combining media storage and processing pipelines with social features like feeds, likes, and comments -- testing the candidate's ability to design at the intersection of media infrastructure and social networking.

## Description

- The photo-sharing system design interview is a perennial favorite because it touches nearly every major area of system design: media upload and processing, object storage, CDN delivery, social graph management, feed generation, search and discovery, and real-time engagement features.
- Designing a platform like Instagram, Pinterest, or Snapchat requires understanding how these components interact and making principled tradeoffs at each layer.
- The upload and processing pipeline is the entry point. The system must accept the file (potentially over a slow mobile connection), generate multiple resolutions and thumbnails, optionally handle EXIF metadata, and store everything in durable object storage.
- Processing is inherently asynchronous -- the user should not wait for all thumbnails to be generated before the upload is confirmed. A job queue (SQS, Kafka) dispatches processing tasks to worker pools.
- Image serving through CDN is where the platform spends most of its bandwidth budget. Photos are served from edge servers close to the user, using content-addressable URLs for maximum cache efficiency.
- The CDN must handle both viral photos viewed millions of times and old photos viewed rarely. An image proxy service can generate on-the-fly transformations via URL parameters, reducing the need to pre-generate every variant.
- Feed generation is the social layer that makes photo sharing engaging. It requires solving the fan-out problem (push to followers' feeds vs. pull at read time) and ranking (chronological vs. relevance-ordered).
- The hybrid approach -- fan-out on write for most users, fan-out on read for celebrity accounts -- is the standard solution, combined with a machine-learned ranking model.
- Storage cost optimization becomes critical at scale. Instagram stores billions of photos, and the storage bill is a significant operational cost.
- Tiering storage (hot for recent photos, cold for old ones), using modern compression codecs (WebP, AVIF), and deduplicating identical uploads all contribute to managing costs.

**Commonly asked at:** Meta, Pinterest, Snap

## Key Concepts

- **Upload and processing pipeline**: Accepting photo uploads, generating multiple resolutions and thumbnails, stripping or preserving EXIF metadata, and storing originals and derivatives in object storage (S3); processing is typically asynchronous via a job queue. The pipeline should generate at least 3-5 renditions: original, high-res display (1080p), medium (640px), thumbnail (150px), and optionally a blurred placeholder for progressive loading.

- **CDN-based image serving**: Serving photos from edge servers close to the user, using cache-friendly URL schemes (content-addressable hashes) for high hit rates and low origin load. Content-addressable URLs (where the URL contains the image hash) ensure that the same image always has the same URL, maximizing CDN cache hit rates. Cache invalidation is unnecessary because updating an image creates a new hash and thus a new URL.

- **Feed generation**: Building a personalized feed of photos from followed users using fan-out on write (push to follower feeds) or fan-out on read (pull and merge at query time), with ranking for relevance. The feed typically stores only photo IDs and metadata references, not the actual images. Feed entries are assembled at read time by joining with photo metadata and user profile data from their respective caches.

- **Metadata and social graph storage**: Storing photo metadata (captions, tags, location), user profiles, and the follow graph in a relational or graph database, with efficient queries for feed assembly. The social graph (who follows whom) is a critical data structure that powers feed generation, suggestions, and privacy enforcement. It is typically stored in a specialized graph database or a sharded relational table with indexes on both follower and following directions.

- **Image transformations on the fly**: Using a CDN or image proxy (Imgix, Cloudinary-style) to resize, crop, and apply filters at request time via URL parameters, reducing the need to pre-generate every variant. On-the-fly transformation reduces storage costs (no need to store every size) and provides flexibility for new device sizes and display formats without re-processing existing images.

- **Storage cost optimization**: Tiering storage (hot for recent photos, warm/cold for older ones), compressing images with modern codecs (WebP, AVIF), and deduplicating identical uploads. A lifecycle policy automatically moves photos from hot storage (SSD-backed, low latency) to cold storage (HDD-backed, cheaper) after a configurable period (e.g., 90 days since last access). Deduplication detects perceptually identical images using perceptual hashes, avoiding storing the same meme or viral photo millions of times.

## Diagram

Uploads are stored and processed asynchronously, while the feed uses hybrid fan-out and images are served through a CDN.

```mermaid
flowchart TB
    U["Mobile client"] -->|"upload"| API["Upload API"]
    API --> S3[("Object storage (originals)")]
    API --> Q["Processing queue"]
    Q --> W["Workers: thumbnails, WebP/AVIF"]
    W --> S3
    API --> META[("Photo metadata DB")]
    META --> F{"Author has many followers?"}
    F -->|"no: fan-out on write"| FC[("Follower feed caches")]
    F -->|"yes: celebrity"| PULL["Pull at read time"]
    FC --> FEED["Feed service + ranking"]
    PULL --> FEED
    FEED --> U
    U -->|"image URL (hash)"| CDN["CDN / image proxy"]
    CDN --> S3
```

## Sample Code

This schema and these queries cover photo metadata, the follow graph, and a push-based feed table that stores only photo IDs.

```sql
CREATE TABLE photos (
    photo_id     BIGINT PRIMARY KEY,           -- time-sortable ID (Snowflake style)
    owner_id     BIGINT NOT NULL,
    content_hash CHAR(64) NOT NULL,            -- drives content-addressable CDN URLs and dedup
    caption      TEXT,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX photos_owner_idx ON photos (owner_id, photo_id DESC);

CREATE TABLE follows (
    follower_id BIGINT NOT NULL,
    followee_id BIGINT NOT NULL,
    PRIMARY KEY (follower_id, followee_id)
);
-- Reverse index: "who follows X?" is needed for fan-out on write
CREATE INDEX follows_followee_idx ON follows (followee_id, follower_id);

-- Materialised feed: IDs only, joined with photo metadata at read time
CREATE TABLE feed_entries (
    user_id  BIGINT NOT NULL,
    photo_id BIGINT NOT NULL,
    PRIMARY KEY (user_id, photo_id)
);

-- Fan-out on write for a non-celebrity author (:author_id, :photo_id bound by the app)
INSERT INTO feed_entries (user_id, photo_id)
SELECT follower_id, :photo_id FROM follows WHERE followee_id = :author_id;

-- Read path: pushed entries only; merge celebrity photos at query time in the app
SELECT p.photo_id, p.content_hash, p.caption
FROM feed_entries f JOIN photos p USING (photo_id)
WHERE f.user_id = :viewer_id
ORDER BY f.photo_id DESC
LIMIT 20;
```

## Choose the first visible photo state

A post can become discoverable before every derivative is complete. Require at least the display thumbnail, approved visibility and a committed metadata row. Defer full-size processing only if the client can handle it.

```python
required = {"thumb", "approved", "metadata"}
done = set()
for step in ["metadata", "thumb", "approved", "large"]:
    done.add(step)
    print(step, required <= done)
```

```text
metadata False
thumb False
approved True
large True
```

## Common Interview Questions

- Design a photo-sharing platform like Instagram. Walk through the upload, storage, and serving architecture.
- How would you build the feed for a photo-sharing app with 1 billion users? Discuss the fan-out strategy.
- How do you handle a photo that goes viral and receives 100 million views in an hour?
- Design the image processing pipeline. How do you generate thumbnails and multiple resolutions efficiently?
- How would you optimize storage costs for a platform that stores 100 billion photos?

## Real-World Examples

- **Instagram**: Launched with a simple Django/PostgreSQL/S3 stack and scaled to billions of photos, using sharded PostgreSQL for metadata, S3 for storage, CDN for delivery, and a hybrid fan-out approach for feed generation.
- **Pinterest**: Built a visual discovery platform that stores billions of pins (images with metadata), using a combination of object storage, CDN delivery, and content-based recommendation algorithms for visual search.
- **Facebook/Meta**: Developed Haystack, a specialized photo storage system optimized for serving billions of small images with minimal metadata overhead, replacing a traditional POSIX filesystem approach that could not handle the volume.

## Review questions

**1. Why avoid pushing a feed entry immediately on upload?**

Upload completion proves neither content readiness nor permission to display it.

**2. What if the author deletes the post during processing?**

Check the current generation and deletion state before publication. Discard obsolete job results.

## Useful Links

- [Instagram Engineering -- What Powers Instagram](https://instagram-engineering.com/what-powers-instagram-hundreds-of-instances-dozens-of-technologies-adf26d848e8c)
- [Pinterest Engineering Blog](https://medium.com/pinterest-engineering)
- [Meta Engineering -- Haystack: Facebook's Photo Storage](https://engineering.fb.com/2009/04/30/core-infra/needle-in-a-haystack-efficient-storage-of-billions-of-photos/)
- [Cloudinary -- Image Optimization Best Practices](https://cloudinary.com/documentation/image_optimization)
- [Wikipedia -- Image sharing](https://en.wikipedia.org/wiki/Image_sharing)
