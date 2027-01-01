# An Avatar Service

> **TLDR:** An avatar service stores, processes, and serves user profile images at scale -- a deceptively complex system design problem because avatars are loaded on nearly every page view and must render instantly at multiple sizes for millions of users.

## Description

- At first glance, an avatar service seems trivial: store a user's profile picture and serve it when needed. But avatars are among the most frequently requested resources in any social or collaborative application.
- Every comment, every chat message, every user listing, every notification includes an avatar. A platform with 100 million users might serve billions of avatar requests per day, with extreme read amplification -- a single popular user's avatar could be requested millions of times daily.
- The upload side of the service must handle image validation (rejecting corrupt files, enforcing size limits, verifying MIME types), content moderation (flagging or blocking inappropriate images using ML-based classifiers or human review queues), and normalization (cropping to a square aspect ratio, resizing to a canonical resolution, stripping EXIF metadata that might contain GPS coordinates or other sensitive information, and converting to a standard format).
- All of this must happen quickly enough that the user sees their new avatar within seconds of uploading.
- On the serving side, avatars need to be available in multiple sizes -- a tiny 32x32 pixel version for inline mentions, a medium 128x128 for comment threads, and a larger 256x256 or 512x512 for profile pages.
- There are two strategies: pre-generate all sizes at upload time and store them separately, or store only the original and use an image CDN to resize on the fly. Pre-generation gives predictable latency but requires reprocessing every avatar if you add a new size. On-the-fly resizing is more flexible but introduces a cold-start penalty for the first request of each size.
- A critical design challenge is cache invalidation. When a user updates their avatar, every cached copy at every CDN edge, in every browser cache, and in every mobile app's local cache needs to be invalidated.
- The standard approach is to include a version identifier in the avatar URL -- either a hash of the image content or a monotonically increasing version number. When the avatar changes, the URL changes, and all caches naturally serve the new version on the next request. This is far more reliable than attempting to purge caches explicitly.
- Default avatars for users who have not uploaded a photo are another important consideration. Options include generic silhouette icons, deterministic identicons (geometric patterns derived from the user's ID), letter-based avatars (the user's initials on a colored background), and Gravatar-style hashed email lookups.
- Deterministic defaults are preferred because they provide visual distinction between users without requiring any storage per user, and they are computed purely from the user ID, making them cache-friendly and consistent across the platform.

## Types / Categories

- **Pre-generated multi-size avatars** -- All standard sizes (32px, 64px, 128px, 256px) are created at upload time and stored separately. Offers the lowest serving latency but higher storage cost and inflexibility when adding new sizes.
- **CDN-resized avatars** -- Only the original (canonical) resolution is stored; an image CDN generates other sizes on the fly and caches them. More flexible and storage-efficient, with a one-time latency penalty per new size.
- **Deterministic default avatars** -- Generated algorithmically from the user ID or email hash (identicons, initials, geometric patterns). Requires no storage and is fully cacheable, providing visual uniqueness even for users without an uploaded photo.
- **Gravatar / federated avatars** -- A globally shared avatar service keyed by email hash. Users set their avatar once and it appears across all participating sites. Useful for reducing onboarding friction but introduces an external dependency.
- **Animated avatars** -- Some platforms (Discord, Slack) support animated GIF or APNG avatars for premium users. These require special handling for encoding, file size limits, and playback performance on lower-end devices.

## Key Concepts

- **Upload and validation** -- Accept image uploads (JPEG, PNG, WebP), validate file type and size (both via headers and magic bytes to prevent spoofing), scan for malware, and reject inappropriate content via a moderation pipeline. Validation should happen in two stages: a fast synchronous check at upload time (file type, size) and an asynchronous deep check afterward (content moderation, virus scan). The user sees their avatar immediately but it can be reverted if the async check fails.

- **Normalization** -- Crop to a square, resize to a canonical resolution (e.g., 512x512), strip EXIF metadata (which can contain GPS coordinates, camera info, and other private data), and convert to a standard format for consistent storage. Some services also apply a subtle sharpening filter after downscaling to keep avatars crisp. Normalization ensures that all downstream processing and serving works with a predictable input format.

- **Multi-size generation** -- Pre-generate common sizes (32x32, 64x64, 128x128, 256x256) at upload time, or resize on the fly via an image CDN and cache at the edge. The choice depends on your read-to-write ratio: if avatars are read millions of times but updated rarely, pre-generation amortizes processing cost over many reads. If you have many sizes or frequently add new breakpoints, on-the-fly resizing is more practical.

- **Default avatars** -- Generate deterministic placeholder images (initials on colored backgrounds, identicons, Gravatar-style geometric hashes) for users who have not uploaded a photo. The key property is determinism: given the same user ID, you always produce the same default avatar, so it can be cached just as aggressively as a real avatar. Many implementations hash the user ID to select a background color, making each default avatar visually distinct.

- **Cache-friendly URLs** -- Include a version hash or ETag in the avatar URL (e.g., `/avatars/user123_v7.jpg`) so browsers and CDNs cache aggressively but invalidate on update. This pattern is called cache-busting and is far more reliable than attempting to purge CDN caches, which can take minutes and is unreliable across all edge locations. The version identifier should change atomically -- either the new avatar is served everywhere or the old one is, never a mix.

- **Storage tiering** -- Store originals in durable object storage (S3) and serve resized variants from a CDN; a warm cache layer (Redis, Varnish) can absorb read hot-spots for celebrity profiles. For very large platforms, you might also have a tiered storage strategy where active users' avatars are in hot storage and inactive users' avatars move to cheaper cold storage with a lazy-loading mechanism.

- **Hotspot handling** -- Celebrity and influencer avatars can generate disproportionate traffic. A dedicated caching layer or CDN origin shield can absorb these hot spots without overloading the origin. Some systems preemptively push high-profile users' avatars to all CDN edges rather than waiting for demand-driven caching.

## Diagram

An avatar upload is validated and normalized once, stored with a version number, and then served through the CDN using a version-stamped URL.

```mermaid
flowchart LR
    U["User uploads photo"] --> V["Validate: magic bytes, size, moderation"]
    V --> N["Normalize: square crop, strip EXIF, 512px"]
    N --> O[("Object storage: originals")]
    N --> D[("User DB: avatar_version + 1")]
    O --> P["Pre-generate 32/64/128/256 sizes"]
    P --> X[("Object storage: variants")]
    D --> URL["Avatar URL: /avatars/u123_v7_128.webp"]
    URL --> CDN["CDN edge (long TTL)"]
    CDN -- "miss" --> X
    CDN --> PG["Page view"]
    NA["No upload yet"] --> DEF["Deterministic default: initials on color from hash"]
    DEF --> PG
```

## Sample Code

This Python sketch builds cache-busting avatar URLs and deterministic default avatars, the two pieces that keep reads cheap and cacheable.

```python
import hashlib

CDN = "https://cdn.example.com"
SIZES = (32, 64, 128, 256)
PALETTE = ["#e57373", "#64b5f6", "#81c784", "#ffb74d", "#ba68c8", "#4db6ac"]


def avatar_url(user_id: str, version: int | None, size: int = 128) -> str:
    size = min(SIZES, key=lambda s: abs(s - size))  # snap to a generated size
    if version is None:
        # Never uploaded: serve a deterministic placeholder
        return default_avatar_url(user_id, size)
    # Version in the path means a new upload gets a new URL, so we can
    # cache with max-age=1y, immutable and never purge the CDN.
    return f"{CDN}/avatars/{user_id}_v{version}_{size}.webp"


def default_avatar_url(user_id: str, size: int) -> str:
    # Hash -> stable color, so the same user always gets the same placeholder
    digest = hashlib.sha256(user_id.encode()).digest()
    color = PALETTE[digest[0] % len(PALETTE)].lstrip("#")
    return f"{CDN}/defaults/{color}_{size}.svg"


def on_upload(db, user_id: str) -> int:
    # Atomic bump; the new version is baked into every future URL
    row = db.execute(
        "UPDATE users SET avatar_version = COALESCE(avatar_version, 0) + 1 "
        "WHERE id = %s RETURNING avatar_version", (user_id,)
    ).fetchone()
    return row[0]
```

## Avoid an old resize winning a race

A user replaces a photo twice. A worker for the earlier upload finishes last. Publish a generated thumbnail only if its source generation still matches the active avatar.

```python
current = 12
published = None
for version in [12, 11]:
    if version == current:
        published = f"avatar-{version}.webp"
print(published)
```

```text
avatar-12.webp
```

## Common Interview Questions

- How would you design an avatar service for a social network with 500 million users, ensuring sub-100ms latency globally?
- How do you handle cache invalidation when a user changes their avatar and you need the update to propagate quickly?
- What is the tradeoff between pre-generating avatar sizes at upload time vs. resizing on the fly?
- How would you handle the "thundering herd" problem when a celebrity changes their avatar and millions of clients request the new version simultaneously?
- How do you design default avatars that are deterministic, visually distinct, and do not require any storage?

## Real-World Examples

- **GitHub** -- Uses identicons as default avatars, generated from a hash of the user's ID. Uploaded avatars are served via their CDN with content-hash-based URLs for cache invalidation. GitHub also integrates with Gravatar as a fallback for users who have a Gravatar account but have not uploaded a GitHub-specific avatar.
- **Slack** -- Serves profile photos at massive scale across workspaces. Their avatar service pre-generates multiple sizes at upload time and serves them through a CDN. They use workspace-scoped URLs so that CDN caching is efficient within each workspace's access patterns.
- **Discord** -- Supports both static and animated (GIF) avatars, with animated avatars reserved for premium (Nitro) subscribers. They serve avatars through their own CDN with size parameters in the URL, and use a content hash in the URL path for efficient cache invalidation.

## Review questions

**1. Why use a versioned filename?**

A new avatar gets a new cache key while older responses can finish without overwriting it.

**2. Where should the version check happen?**

In the atomic metadata update that names the published derivative. Checking only at job start leaves a race.

## Useful Links

- [Gravatar -- Globally Recognized Avatars](https://gravatar.com/)
- [Slack Engineering -- Serving Profile Photos at Scale](https://slack.engineering/)
- [Cloudflare -- Image Delivery](https://developers.cloudflare.com/images/)
- [GitHub -- Identicons](https://github.blog/changelog/2013-08-14-identicons/)
