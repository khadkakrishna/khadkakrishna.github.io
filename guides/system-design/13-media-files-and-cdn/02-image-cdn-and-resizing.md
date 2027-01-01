# Image CDN and Resizing

> **TLDR:** An image CDN combines content delivery with on-the-fly image transformation -- resizing, format conversion, and quality adjustment -- to serve optimized images globally with minimal latency and bandwidth cost.

## Description

- Images typically account for the largest share of bytes on a web page, often 50-70% of total payload. Serving unoptimized images -- the wrong size, format, or quality for the requesting device -- wastes bandwidth, slows page loads, and degrades user experience.
- An image CDN solves this by sitting between the origin storage (where the original full-resolution image lives) and the end user, applying transformations on the fly and caching the results at edge locations worldwide.
- The core idea is to encode the desired transformation parameters in the image URL itself. Instead of requesting `/images/photo.jpg`, the client requests `/images/photo.jpg?w=400&h=300&fmt=webp&q=80`.
- The CDN edge receives this request, checks its cache, and if it has the exact variant cached, serves it immediately. On a cache miss, the edge (or a designated origin shield) fetches the original image, applies the requested transformations, caches the result, and returns it.
- Modern image CDNs support a wide range of transformations: resizing (width, height, fit modes like crop, contain, cover), format conversion (JPEG, PNG, WebP, AVIF, JPEG XL), quality adjustment, blur, sharpen, watermarking, face detection for smart cropping, and even background removal.
- The most significant optimization comes from format conversion -- AVIF images are typically 50% smaller than JPEG at equivalent visual quality, and WebP offers 25-35% savings. Content negotiation via the `Accept` header allows the CDN to automatically serve the best format the browser supports without any client-side logic.
- The alternative to on-the-fly resizing is pre-generation: creating every needed size and format variant at upload time and storing them all. While this eliminates first-request latency for new variants, it has significant downsides.
- You must know all required sizes upfront, storage costs multiply with each variant, and adding a new size requires reprocessing the entire image catalog. On-the-fly resizing with caching gives you the flexibility of unlimited variants with the performance of pre-generation after the first request.
- Choosing between self-hosted and managed solutions is a key architectural decision. Self-hosted stacks (e.g., Thumbor, imgproxy, or Sharp behind Nginx) give you full control and avoid per-image pricing but require managing infrastructure, scaling, and security.
- Managed services (Cloudflare Image Resizing, imgix, Cloudinary, Fastly Image Optimizer) handle all of this but charge per-transformation or per-image fees that can become significant at scale.

## Types / Categories

- **Origin-side transformation** -- The origin server (or a service sitting in front of origin storage) performs resizing before the CDN caches the result. Examples include Thumbor, imgproxy, or a Lambda@Edge function. This keeps the CDN layer simple but adds origin processing load.
- **Edge-side transformation** -- The CDN itself performs image transformations at its edge PoPs, closer to the user. Cloudflare Image Resizing and Fastly Image Optimizer work this way. Reduces origin load but ties you to a specific CDN vendor.
- **Client-driven transformation** -- The client specifies exact dimensions and format via URL parameters or request headers. This gives frontend developers precise control over what they receive but requires careful URL construction.
- **Responsive breakpoint generation** -- Tools that automatically determine the optimal set of image widths to generate based on the image's content, reducing the number of variants while minimizing wasted bytes across viewport sizes.
- **Managed image platform** -- Full-service platforms like Cloudinary or imgix that combine storage, transformation, CDN delivery, and an asset management API into a single product.

## Key Concepts

- **URL-based transformations** -- Encode the desired width, height, quality, and format in the image URL (e.g., `/images/photo.jpg?w=400&fmt=webp`); the CDN edge or an origin service processes the parameters. This approach is stateless and cache-friendly because each unique parameter combination maps to a unique cache key. It also means you can change image dimensions by simply changing URLs in your templates, with no backend changes.

- **On-the-fly vs. pre-generation** -- On-the-fly resizing generates variants on first request and caches them; pre-generation creates all needed sizes at upload time, trading storage for zero first-request latency. Most modern systems use a hybrid: pre-generate the most common sizes (thumbnail, profile, feed) at upload time, and handle the long tail of less common sizes on the fly. This gives fast performance for hot paths while maintaining flexibility.

- **CDN caching** -- Transformed images are cached at edge PoPs (Points of Presence) with long TTLs (often 30 days or more); subsequent requests are served from cache without hitting the origin. Cache hit ratios for image CDNs typically exceed 95% in steady state. Using content-based cache keys (including a hash of the original image) ensures that updated originals automatically bust the cache.

- **Content negotiation** -- Serve the best format the browser supports by inspecting the `Accept` header (e.g., AVIF for Chrome, WebP for Safari 16+, JPEG as fallback). This is handled transparently by the CDN -- the client requests the image normally, and the `Vary: Accept` response header ensures caches store separate entries per format. This can reduce image payloads by 30-50% with zero client-side code changes.

- **Responsive images** -- Use `<img srcset>` or `<picture>` to let the browser request the appropriate resolution for the device's viewport and pixel density. Combined with an image CDN, you can specify a range of widths in `srcset` and the browser picks the best one, while the CDN handles generating and caching each width on demand.

- **Image processing stack** -- Libraries like libvips, Sharp (Node.js), or Thumbor handle resizing; services like Cloudflare Image Resizing, imgix, and Cloudinary offer managed solutions. libvips is notably fast and memory-efficient compared to ImageMagick, processing images in a streaming fashion rather than loading the entire image into memory. For high-throughput systems, this performance difference matters significantly.

## Diagram

A request is served from the edge cache when possible; on a miss the origin resizes the original once, and the variant is cached for later requests.

```mermaid
flowchart TD
    B["Browser: GET /img/photo.jpg?w=400, Accept: image/avif,webp"] --> E{"Edge PoP cache hit?"}
    E -- "Yes" --> R["Return cached variant"]
    E -- "No" --> S["Origin shield"]
    S --> H{"Shield cache hit?"}
    H -- "Yes" --> C1["Cache at edge and return"]
    H -- "No" --> O["Resizer service (libvips)"]
    O --> G["Fetch original from object storage"]
    G --> T["Resize, pick format from Accept, set quality"]
    T --> C2["Store variant in shield and edge, Vary: Accept"]
    C2 --> R
    C1 --> R
```

## Sample Code

This Python (Pillow) resizer sketches the origin logic: whitelist widths, negotiate the format from the Accept header, and emit cache headers.

```python
from io import BytesIO
from PIL import Image

ALLOWED_WIDTHS = {100, 200, 400, 800, 1600}  # whitelist prevents cache-busting abuse


def pick_format(accept: str) -> tuple[str, str]:
    # Content negotiation: best format the client advertises
    if "image/avif" in accept:
        return "AVIF", "image/avif"
    if "image/webp" in accept:
        return "WEBP", "image/webp"
    return "JPEG", "image/jpeg"


def handle(original: bytes, width: int, accept: str):
    if width not in ALLOWED_WIDTHS:
        return 400, {}, b"unsupported width"

    img = Image.open(BytesIO(original)).convert("RGB")
    ratio = width / img.width
    img = img.resize((width, round(img.height * ratio)), Image.LANCZOS)

    fmt, mime = pick_format(accept)
    out = BytesIO()
    img.save(out, format=fmt, quality=80)

    headers = {
        "Content-Type": mime,
        "Cache-Control": "public, max-age=2592000, immutable",  # 30 days
        "Vary": "Accept",  # cache one variant per negotiated format
    }
    return 200, headers, out.getvalue()
```

## Limit derivative cardinality

Round requested widths up to predefined variants. Five distinct requests now share three files. Bound the largest source fetch and handle oversized requests through an explicit quality policy.

```python
widths = [160, 320, 640]
def variant(n):
    return next((w for w in widths if w >= n), widths[-1])
print([variant(w) for w in (150, 159, 161, 300, 700)])
```

```text
[160, 160, 320, 320, 640]
```

## Common Interview Questions

- How would you design an image service that serves billions of images per day across multiple device types and screen sizes?
- What is the tradeoff between on-the-fly image resizing and pre-generating all image variants at upload time?
- How does content negotiation work for serving modern image formats (WebP, AVIF), and what caching considerations does it introduce?
- How would you handle cache invalidation when a user updates their profile image but the CDN has the old version cached with a long TTL?
- What happens when a CDN edge receives a request for an image variant that has never been generated before -- walk me through the entire request path.

## Real-World Examples

- **Netflix** -- Uses a sophisticated image pipeline that generates personalized artwork for titles. Different users may see different promotional images for the same show, each resized and formatted per device. Their system pre-generates key variants and uses CDN caching for efficient delivery.
- **Shopify** -- Provides built-in image CDN capabilities for merchants, automatically serving product images at the optimal size and format for each shopper's device. URL parameters control dimensions, and the CDN handles format negotiation and caching at the edge.
- **Twitter/X** -- Processes billions of image views daily through its image service, converting uploaded images to multiple sizes (thumbnail, small, medium, large) and serving them via CDN with aggressive caching and WebP/AVIF support for modern browsers.

## Review questions

**1. What is the quality cost of the cap?**

A 700-pixel request receives only 640 pixels. A larger display may look soft.

**2. What belongs in the derivative key?**

Include source generation, width, crop, format and transformation version so distinct outputs cannot collide.

## Useful Links

- [Cloudflare -- Image Resizing](https://developers.cloudflare.com/images/transform-images/)
- [imgix -- Real-Time Image Processing](https://imgix.com/)
- [Thumbor -- Open-Source Image Service](https://thumbor.readthedocs.io/)
- [MDN -- Responsive Images](https://developer.mozilla.org/en-US/docs/Learn/HTML/Multimedia_and_embedding/Responsive_images)
- [web.dev -- Serve Images in Modern Formats](https://web.dev/articles/serve-images-webp)
