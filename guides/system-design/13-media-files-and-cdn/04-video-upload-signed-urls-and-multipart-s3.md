# Video Upload: Signed URLs and Multipart (S3)

> **TLDR:** Large video uploads use S3 multipart upload with pre-signed URLs to split files into independently uploadable, retryable chunks that go directly to storage -- enabling parallel transfers, resumability, and keeping the application server out of the data path.

## Description

- Video files are fundamentally different from images when it comes to uploads. While a profile photo might be 2 MB, a video can easily be 500 MB to several gigabytes.
- At this scale, a simple single-request upload is unreliable: any network interruption means starting over from scratch, a single HTTP connection cannot saturate the available bandwidth, and the upload could take minutes or even hours on slower connections. S3 multipart upload combined with pre-signed URLs solves all of these problems.
- The multipart upload protocol breaks the file into smaller parts (typically 10-50 MB each) that are uploaded independently and in parallel. The backend orchestrates this by first calling `CreateMultipartUpload` to obtain an upload ID, then generating a pre-signed URL for each part.
- The client uploads parts concurrently -- often 3-6 parts at a time -- directly to S3 using these URLs. Each successful part upload returns an ETag that the client stores. When all parts are uploaded, the backend calls `CompleteMultipartUpload` with the list of part numbers and ETags, and S3 assembles them into a single object. If any part fails during upload, only that part needs to be retried, not the entire file.
- The pre-signed URL mechanism is critical for security and scalability. Each URL is scoped to a specific upload ID, part number, and time window. The client never sees AWS credentials, yet it uploads directly to S3 without any file bytes touching the application server.
- This means your app tier can handle thousands of concurrent video uploads with minimal resource consumption -- it only processes lightweight API calls for URL generation and upload completion.
- Progress tracking requires coordination between the client and backend. As each part completes, the client can report progress to the backend, which updates a database record. The UI computes a progress bar from `parts_completed / total_parts`.
- For even finer granularity, the client can use the XHR `progress` event (or the Fetch API with ReadableStream) to report byte-level progress within each part.
- Resumability is the killer feature of this approach. If the user closes their browser, loses their network connection, or their device goes to sleep, the upload can resume from where it left off.
- The client queries the backend (or calls `ListParts` on the upload) to determine which parts were already uploaded successfully, then continues with the remaining parts. This makes the difference between a usable and unusable upload experience on mobile networks.
- The open-source tus protocol formalizes this resumable upload concept across providers.

## Types / Categories

- **Browser-based multipart upload** -- The JavaScript client (using Uppy, Evaporate.js, or custom code) handles chunking, parallel uploads, and retry logic in the browser. Pre-signed URLs are fetched from the backend as needed, often in batches to reduce round trips.
- **Mobile SDK multipart upload** -- Mobile apps (iOS/Android) use native AWS SDK transfer utilities or third-party libraries that handle multipart upload with background transfer support, so uploads continue even when the app is backgrounded.
- **Server-side multipart (proxy mode)** -- In some architectures, the server receives the file and performs multipart upload to S3 itself. This is simpler to implement but makes the server a bottleneck. Used when the server needs to process or transform the file before storing it.
- **tus protocol upload** -- An open protocol for resumable uploads that works across providers. The client uploads to a tus server (which can be backed by S3), and the protocol handles resumability, chunk sizing, and metadata. Popular in open-source stacks.
- **Accelerated transfer** -- AWS S3 Transfer Acceleration routes uploads through CloudFront edge locations using optimized network paths, improving upload speed for geographically distant clients. Useful for global platforms where users upload from all over the world.

## Key Concepts

- **Multipart upload flow** -- (1) Backend calls `CreateMultipartUpload` to get an upload ID; (2) backend generates a pre-signed URL for each part; (3) client uploads parts in parallel directly to S3; (4) backend calls `CompleteMultipartUpload` to assemble the parts into one object. If the upload is abandoned, a lifecycle policy on the bucket should automatically clean up incomplete multipart uploads after a configurable period (e.g., 7 days) to avoid accumulating orphaned parts that incur storage costs.

- **Resumability** -- If a part fails, only that part needs to be retried; the client tracks which parts have been uploaded using ETags returned by S3. For full resume-after-close functionality, the client persists the upload ID, part list, and progress to local storage (IndexedDB or SQLite on mobile). On resume, it queries `ListParts` to verify which parts S3 actually received, reconciles with local state, and continues uploading the remaining parts.

- **Part sizing** -- Parts must be at least 5 MB (S3 minimum) and at most 5 GB; a typical chunk size is 10-50 MB, balancing parallelism with per-request overhead. Smaller parts mean more parallelism and faster retry on failure, but also more HTTP requests and more pre-signed URLs to generate. Larger parts mean fewer requests but longer retry times if one fails. Adaptive part sizing -- starting small and increasing if the network is stable -- can optimize for both fast and slow connections.

- **Pre-signed URL security** -- Each part's URL is scoped to a specific upload ID, part number, and expiry time, preventing unauthorized uploads. URLs are typically valid for 15-60 minutes, long enough for the part to upload on a slow connection but short enough to limit exposure if leaked. For additional security, the backend can require that the client request URLs in order and validate that previous parts have been confirmed before issuing new URLs.

- **Progress tracking** -- The client reports per-part completion to the backend, which updates a progress record; the UI shows a progress bar computed from `(parts_done / total_parts)`. The backend can also expose a status API endpoint that returns the current upload state (in_progress, completing, completed, failed) along with progress percentage. This allows multiple UI clients (e.g., the user checking from another device) to see the upload status.

- **Post-upload processing** -- Once assembly is complete, an S3 event notification triggers the transcoding pipeline, virus scan, and metadata extraction. The backend marks the upload as "processing" and begins the asynchronous pipeline. The user sees their video in a "processing" state (with a placeholder thumbnail) until transcoding completes. A webhook or polling mechanism notifies the frontend when the video is ready for playback.

- **Upload lifecycle management** -- Incomplete multipart uploads accumulate orphaned parts in S3, which still incur storage costs. A bucket lifecycle rule should automatically abort multipart uploads that have not been completed within a set timeframe. Additionally, the backend should implement its own cleanup job to handle stale upload records in the database.

## Diagram

The backend starts a multipart upload and signs one URL per part; the client uploads parts in parallel, retries failures, then the backend completes the upload.

```mermaid
sequenceDiagram
    participant C as Client
    participant A as App API
    participant S as S3
    C->>A: Start upload (size 2 GB)
    A->>S: CreateMultipartUpload
    S-->>A: UploadId
    A-->>C: UploadId + signed URL per part
    par Parallel parts
        C->>S: PUT part 1
        S-->>C: ETag 1
    and
        C->>S: PUT part 2
        S-->>C: ETag 2
    and
        C->>S: PUT part N (retry on failure)
        S-->>C: ETag N
    end
    C->>A: Complete (list of part numbers + ETags)
    A->>S: CompleteMultipartUpload
    S-->>A: Object created
```

## Sample Code

This Python (boto3) code starts a multipart upload, signs a URL per part, and completes it with the ETags the client collected.

```python
import math
import boto3

s3 = boto3.client("s3")
BUCKET = "video-uploads"
PART_SIZE = 16 * 1024 * 1024  # S3 minimum is 5 MiB (except the last part), max 10,000 parts


def start_upload(key: str, file_size: int) -> dict:
    mpu = s3.create_multipart_upload(Bucket=BUCKET, Key=key, ContentType="video/mp4")
    n_parts = math.ceil(file_size / PART_SIZE)
    urls = [
        s3.generate_presigned_url(
            "upload_part",
            Params={"Bucket": BUCKET, "Key": key,
                    "UploadId": mpu["UploadId"], "PartNumber": i},
            ExpiresIn=3600,
        )
        for i in range(1, n_parts + 1)
    ]
    return {"upload_id": mpu["UploadId"], "part_size": PART_SIZE, "urls": urls}


def finish_upload(key: str, upload_id: str, parts: list[dict]) -> None:
    # parts = [{"PartNumber": 1, "ETag": '"abc..."'}, ...] from each PUT response
    s3.complete_multipart_upload(
        Bucket=BUCKET, Key=key, UploadId=upload_id,
        MultipartUpload={"Parts": sorted(parts, key=lambda p: p["PartNumber"])},
    )


def resume(key: str, upload_id: str) -> list[int]:
    # After a crash, ask S3 which parts already landed and upload only the rest
    done = s3.list_parts(Bucket=BUCKET, Key=key, UploadId=upload_id).get("Parts", [])
    return [p["PartNumber"] for p in done]
```

## Resume only missing parts

For a 130 MiB video and 32 MiB parts, the last part is shorter. Compare a saved upload manifest with confirmed part numbers from the same upload. See the [S3 multipart overview](https://docs.aws.amazon.com/AmazonS3/latest/userguide/mpuoverview.html).

```python
from math import ceil
total, size = 130, 32
done = {1, 2, 4}
for part in range(1, ceil(total / size) + 1):
    if part not in done:
        print(part, min(size, total - (part - 1) * size))
```

```text
3 32
5 2
```

## Common Interview Questions

- How would you design a video upload system that supports resumable uploads for files up to 10 GB over unreliable mobile networks?
- What happens if a user starts uploading a 2 GB video, closes the browser, and returns the next day -- how do you resume the upload?
- How do you handle the case where a multipart upload is started but never completed -- what are the cost and storage implications?
- Walk me through the security model for pre-signed URLs in a multipart upload flow. What prevents a malicious client from uploading to someone else's upload?
- How do you decide on the optimal part size for multipart upload given varying client network conditions?

## Real-World Examples

- **YouTube** -- Handles billions of video uploads, supporting resumable uploads through Google's proprietary resumable upload protocol. Users can pause and resume uploads, and the system is designed to handle everything from 30-second clips on mobile to multi-hour 4K recordings from professional creators.
- **Vimeo** -- Uses the tus protocol for resumable video uploads. Their open-source client libraries handle chunking, parallel upload, and resume, and the backend stitches chunks into the final file in object storage before kicking off the transcoding pipeline.
- **TikTok** -- Optimizes for mobile-first video uploads, typically shorter clips but from millions of concurrent users worldwide. Their upload system uses regional upload endpoints and aggressive connection pooling to minimize latency, with multipart upload for larger files.

## Review questions

**1. How many MiB need resending?**

Part three needs 32 and part five needs two, for 34 total.

**2. What should completion verify?**

Match the expected ordered part list and returned identifiers against the upload manifest and verify object integrity.

## Useful Links

- [AWS -- Multipart Upload Overview](https://docs.aws.amazon.com/AmazonS3/latest/userguide/mpuoverview.html)
- [AWS -- Pre-Signed URLs for Multipart Upload](https://docs.aws.amazon.com/AmazonS3/latest/userguide/PresignedUrlUploadObject.html)
- [tus.io -- Open Protocol for Resumable Uploads](https://tus.io/)
- [Google Cloud -- Resumable Uploads](https://cloud.google.com/storage/docs/resumable-uploads)
- [Uppy -- JavaScript File Uploader (supports S3 multipart)](https://uppy.io/)
