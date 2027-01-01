# Signed URLs, DRM, and Video Security

> **TLDR:** Signed URLs, encryption, and DRM form a layered defense that prevents unauthorized access to premium video content, ensuring only authenticated and entitled users can watch streams on approved devices.

## Description

- Protecting premium video content is a multi-layered challenge that spans access control, encryption, and device-level enforcement.
- At the most basic level, signed URLs and signed cookies ensure that only requests carrying a valid, time-limited cryptographic signature can fetch content from a CDN. This prevents hotlinking, direct URL sharing, and unauthorized scraping of video segments.
- The signature typically encodes the user's identity, the content identifier, an expiration timestamp, and sometimes an IP restriction, so even if a URL leaks, it becomes useless within minutes.
- Encryption adds a second layer by scrambling the actual video segments with AES-128 or SAMPLE-AES so that raw bytes downloaded from the CDN are meaningless without a decryption key.
- The player must contact a license server, authenticate the user, verify entitlements, and receive a short-lived key before playback can begin. This separation of concerns means the CDN never handles keys, and the license server never handles bulk video delivery, reducing the attack surface of each component.
- DRM (Digital Rights Management) systems such as Widevine, FairPlay, and PlayReady take this further by leveraging hardware-backed trusted execution environments on the device. The decryption key is delivered to a secure enclave in the device's chipset, where it is used to decrypt video frames without ever being exposed to user-space software.
- This makes screen-recording and key-extraction attacks significantly harder. Studios and content owners typically require at least one certified DRM system as a contractual condition for licensing premium content.
- Beyond these core mechanisms, forensic watermarking embeds an imperceptible, user-specific identifier directly into the video frames. If content leaks despite all protections, the watermark can be extracted to trace the leak back to a specific account and session.
- Token-based authentication, geo-restrictions, concurrent-stream limits, and device registration further harden the overall security posture. In a system design interview, demonstrating an understanding of these layers and how they complement each other is essential.

## Types / Categories

- **Signed URLs** -- Time-limited, cryptographically signed links that grant temporary access to a specific resource on a CDN; commonly used with CloudFront, Akamai, and GCP CDN.
- **Signed Cookies** -- Similar to signed URLs but applied at the cookie level, allowing access to multiple resources (e.g., all segments of a stream) without signing each URL individually.
- **AES Content Encryption** -- Symmetric encryption of HLS/DASH segments using AES-128 or SAMPLE-AES, where the key is fetched separately from a license server.
- **Hardware-Backed DRM** -- Systems like Widevine L1, FairPlay, and PlayReady SL3000 that decrypt content inside a hardware-secure enclave, preventing software-level key extraction.
- **Software-Only DRM** -- Lower-security DRM tiers (e.g., Widevine L3) that perform decryption in software; suitable for non-premium content where hardware enforcement is unavailable.
- **Forensic Watermarking** -- Invisible, per-session markers embedded in the video stream that allow content leaks to be traced back to the originating account.

## Key Concepts

- **Signed URLs / signed cookies** -- The CDN only serves content when the request carries a valid, time-limited signature. This prevents hotlinking and direct URL sharing. The signature is typically generated server-side using a private key, and the CDN validates it using the corresponding public key or shared secret. Signatures encode parameters like expiry time, allowed IP range, and content path.

- **AES-128 / SAMPLE-AES encryption** -- HLS and DASH segments are encrypted with AES before being placed on the CDN. The player fetches a decryption key from a separate license server before playback can begin. SAMPLE-AES encrypts only parts of each sample (e.g., NAL units in H.264), reducing CPU overhead while still making the content unplayable without the key.

- **DRM systems** -- Widevine (Google/Android/Chrome), FairPlay (Apple/Safari), and PlayReady (Microsoft/Edge) provide hardware-backed key protection and enforce playback policies. Each platform requires its own DRM integration, so a multi-platform streaming service must implement all three. The DRM client communicates with a license server using a challenge-response protocol to obtain content keys securely.

- **License server** -- A backend service that authenticates the user, checks subscription or rental entitlements, and issues a short-lived decryption key to the player. The key never touches the CDN or is stored on disk by the player. License servers must be highly available because any downtime directly blocks playback for all users.

- **Token-based authentication** -- A JWT or HMAC token is embedded in the manifest URL, encoding the user ID, content ID, expiry, and allowed IP range. The CDN or origin server validates this token before serving the manifest, providing an additional layer of access control before DRM even comes into play.

- **Watermarking** -- Forensic watermarking imperceptibly embeds a user-specific identifier into the video stream. This is the last line of defense: even if DRM is circumvented and content is screen-recorded, the watermark survives re-encoding and can be extracted to identify the source account. Services like Nagra and PallyCon provide server-side or client-side watermarking SDKs.

- **Multi-key encryption** -- Different quality tiers (SD, HD, 4K) can be encrypted with different keys, allowing the license server to grant access only to the tiers the user has paid for, even though all tiers may be available on the same CDN edge.

## Diagram

Layered protection: the CDN checks a signed URL for encrypted segments, and the player must separately obtain a short-lived key from the license server after an entitlement check.

```mermaid
sequenceDiagram
    participant P as Player
    participant A as Auth and entitlement API
    participant L as License server
    participant C as CDN
    P->>A: Request playback (user token, video id)
    A->>A: Verify subscription and device
    A-->>P: Signed manifest URL (exp 5 min) + license token
    P->>C: GET manifest with signature
    C->>C: Validate signature and expiry
    C-->>P: Manifest, key URI points to license server
    P->>L: Key request with license token
    L->>L: Check entitlement, device security level
    L-->>P: Short-lived content key
    P->>C: GET encrypted segments (signed cookie)
    C-->>P: AES-encrypted segments
    P->>P: Decrypt in secure enclave and render
```

## Sample Code

This Python snippet creates and verifies an HMAC-signed, expiring CDN URL bound to a path and client IP, the same idea behind CloudFront and Akamai token auth.

```python
import hashlib
import hmac
import time
from urllib.parse import urlencode

SECRET = b"rotate-me-regularly"  # shared between the signer and CDN edge


def sign_url(path: str, ttl_s: int = 300, client_ip: str | None = None) -> str:
    expires = int(time.time()) + ttl_s
    msg = f"{path}|{expires}|{client_ip or ''}".encode()
    sig = hmac.new(SECRET, msg, hashlib.sha256).hexdigest()
    params = {"exp": expires, "sig": sig}
    if client_ip:
        params["ip"] = client_ip
    return f"https://cdn.example.com{path}?{urlencode(params)}"


def verify(path: str, exp: int, sig: str, client_ip: str | None, req_ip: str) -> bool:
    if time.time() > exp:
        return False  # expired: a leaked URL dies quickly
    if client_ip and client_ip != req_ip:
        return False  # bound to the original viewer's IP
    msg = f"{path}|{exp}|{client_ip or ''}".encode()
    expected = hmac.new(SECRET, msg, hashlib.sha256).hexdigest()
    return hmac.compare_digest(expected, sig)  # constant-time comparison


# Sign a manifest prefix so every segment under it is authorized
print(sign_url("/vod/movie42/master.m3u8", ttl_s=300))
```

## Budget renewal before playback stalls

A player needs fresh authorization for later segment requests. Schedule renewal early enough for expected request latency and a clock margin. This is a scheduling calculation. The serving platform still enforces [signed URL policy](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-signed-urls.html).

```python
expires, renew_time, margin = 120, 8, 4
renew_at = expires - renew_time - margin
for now in (100, 109, 121):
    print(now, now >= renew_at)
```

```text
100 False
109 True
121 True
```

## Common Interview Questions

- How would you design a system to prevent unauthorized sharing of streaming video URLs?
- What is the difference between DRM and simple AES encryption, and when do you need each?
- How does a license server interact with the CDN and the video player during playback?
- If a user shares their signed URL with someone else, what mechanisms prevent the second person from watching?
- How would you handle DRM across multiple platforms (iOS, Android, web) in a single streaming service architecture?

## Real-World Examples

- **Netflix** -- Uses Widevine for Android/Chrome, FairPlay for Apple devices, and PlayReady for Windows. Netflix also pioneered per-session forensic watermarking to trace leaks, and their Open Connect CDN serves encrypted segments validated by signed tokens.
- **AWS CloudFront + MediaConvert** -- AWS provides a turnkey pipeline where MediaConvert encrypts video with DRM, CloudFront serves it via signed URLs or signed cookies, and AWS Elemental MediaPackage handles DASH/HLS packaging with Widevine and FairPlay support.
- **Disney+** -- Requires hardware-backed DRM (Widevine L1 or FairPlay) for 4K HDR content. Devices that only support software DRM (Widevine L3) are restricted to lower resolutions, demonstrating tiered security based on DRM level.

## Review questions

**1. What if the viewer lost entitlement?**

The authorization service should refuse renewal. The client must handle the denial without exposing protected content.

**2. Why track license expiry separately?**

Delivery authorization governs retrieval. A playback license has its own restrictions and renewal timeline.

## Useful Links

- [Google Widevine DRM](https://www.widevine.com/)
- [Apple FairPlay Streaming](https://developer.apple.com/streaming/fps/)
- [AWS CloudFront — Signed URLs and Signed Cookies](https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/PrivateContent.html)
- [DASH-IF — Content Protection and Security](https://dashif.org/guidelines/)
- [Wikipedia — Digital Rights Management](https://en.wikipedia.org/wiki/Digital_rights_management)
