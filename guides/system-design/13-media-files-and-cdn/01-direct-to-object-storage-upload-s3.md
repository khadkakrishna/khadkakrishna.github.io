# Direct-to-Object-Storage Upload (S3)

> **TLDR:** Direct-to-storage upload uses pre-signed URLs to let clients send files straight to object storage (like S3), bypassing the application server to eliminate bandwidth bottlenecks and reduce latency.

## Description

- In traditional file upload architectures, the client sends a file to the application server, which then forwards it to object storage. This double-hop approach wastes bandwidth, ties up server threads, and turns the app tier into a bottleneck under heavy upload traffic.
- Direct-to-object-storage upload solves this by letting the client upload directly to the storage provider (Amazon S3, Google Cloud Storage, Azure Blob Storage), with the application server only involved in generating a short-lived, permission-scoped URL.
- The flow works as follows: the client requests an upload URL from the backend API, the backend validates the request (authentication, authorization, quota checks) and generates a pre-signed URL using the cloud provider's SDK.
- This URL encodes the target bucket, object key, allowed content type, maximum file size, and an expiration time -- typically 5 to 15 minutes. The client then performs an HTTP PUT directly to the storage service using this URL, without needing any cloud credentials.
- Once the file lands in the storage bucket, the system relies on event-driven processing to handle everything that comes after. S3 event notifications (or equivalent triggers in other providers) fire on object creation and can invoke Lambda functions, push messages to SQS queues, or publish to SNS topics.
- These events drive downstream workflows like virus scanning, content moderation, thumbnail generation, metadata extraction, and database record updates.
- This pattern is essential for any system that handles user-generated content at scale -- think social media photo uploads, document management systems, video platforms, and file-sharing services.
- It scales horizontally because the cloud provider's storage infrastructure absorbs all the upload bandwidth, and the application server only handles lightweight API calls. The tradeoff is increased client-side complexity (the client must handle the two-step flow and direct PUT) and the need for careful CORS and security configuration on the storage bucket.
- A critical security consideration is that pre-signed URLs should be as narrowly scoped as possible. Each URL should target a specific object key (often including a unique identifier like a UUID to prevent overwrites), restrict the content type, enforce a maximum content length, and expire quickly.
- Without these constraints, a leaked URL could be used to upload arbitrary or malicious content to your bucket.

## Types / Categories

- **Pre-signed PUT URL** -- The simplest form: the backend generates a single URL that the client uses with an HTTP PUT request to upload the entire file in one shot. Best for files under 100 MB.
- **Pre-signed POST (browser form upload)** -- Uses an HTTP POST with form fields and a policy document. More flexible than PUT because it supports additional conditions like content-length-range and key prefixes. Common in browser-based uploads.
- **Multipart pre-signed upload** -- For large files (100 MB+), the backend initiates a multipart upload and generates a pre-signed URL for each part. Parts upload in parallel, and only failed parts need retrying. Covered in more detail in the video upload section.
- **Resumable upload (GCS)** -- Google Cloud Storage offers a resumable upload protocol where the client initiates a session and receives a session URI that can resume from the last successfully uploaded byte after interruption.
- **Presigned URL with STS temporary credentials** -- Instead of signing individual URLs, the backend issues short-lived STS credentials scoped to a specific bucket prefix, allowing the client to use the full SDK for more complex upload scenarios.

## Key Concepts

- **Pre-signed URL** -- The backend generates a time-limited, scoped URL (via S3's `createPresignedPost` or `getSignedUrl`) that grants the client permission to PUT a specific object without exposing AWS credentials. The URL embeds a signature computed from the secret key, request parameters, and expiration time, so tampering with any parameter invalidates it. Typically these URLs expire within 5-15 minutes to limit the window of misuse.

- **Upload flow** -- (1) Client requests an upload URL from the backend; (2) backend authenticates the user, validates the request, and creates a pre-signed URL with size limits, content-type restrictions, and an expiry; (3) client PUTs the file directly to S3; (4) S3 sends an event notification to trigger post-processing. The backend never touches the file bytes, which is the key architectural win.

- **S3 event notifications** -- Configure S3 to emit events (via SNS, SQS, or Lambda) on `s3:ObjectCreated` to trigger validation, virus scanning, thumbnail generation, or metadata indexing. These events include the bucket name, object key, and size, giving downstream processors everything they need to locate and process the new file. Event fan-out via SNS allows multiple consumers to process the same upload event in parallel.

- **Content-type and size enforcement** -- The pre-signed policy can constrain the allowed content type (e.g., `image/*`) and maximum file size to prevent abuse. This is your first line of defense against users uploading executables disguised as images or consuming excessive storage. Server-side validation after upload provides a second layer of protection.

- **CORS configuration** -- The S3 bucket must allow cross-origin requests from the client's domain so the browser can PUT directly. This requires configuring `AllowedOrigins`, `AllowedMethods` (PUT, POST), and `AllowedHeaders` (Content-Type, x-amz-*) on the bucket. Misconfigured CORS is one of the most common issues when setting up direct uploads.

- **Multipart upload** -- For files larger than ~100 MB, use S3's multipart upload API (or a pre-signed multipart flow) to upload in parallel chunks with per-part retry. Each part gets its own pre-signed URL and can be uploaded independently, enabling parallelism and resilience against network failures. The minimum part size is 5 MB (except for the last part).

- **Idempotency and deduplication** -- Using content-addressable storage keys (e.g., SHA-256 hash of the file) or UUIDs as object keys prevents accidental overwrites and enables deduplication. The backend can check if an object with the same hash already exists before generating an upload URL.

## Diagram

The client gets a short-lived pre-signed URL from the API, uploads straight to S3, and an S3 event drives asynchronous post-processing.

```mermaid
sequenceDiagram
    participant C as Client
    participant A as App API
    participant S as S3 bucket
    participant Q as SQS queue
    participant W as Worker
    C->>A: POST /uploads (filename, type, size)
    A->>A: Authenticate, check quota
    A-->>C: Pre-signed PUT URL (expires in 10 min)
    C->>S: PUT file bytes using the URL
    S-->>C: 200 OK
    S->>Q: ObjectCreated event
    Q->>W: Deliver message
    W->>S: Scan, thumbnail, extract metadata
    W->>A: Mark upload as processed
```

## Sample Code

This Python (boto3) snippet issues a pre-signed PUT URL that pins the content type and expiry, then shows how the client uses it.

```python
import uuid
import boto3
from botocore.config import Config

s3 = boto3.client("s3", config=Config(signature_version="s3v4"))
BUCKET = "user-uploads-prod"
ALLOWED = {"image/jpeg", "image/png", "application/pdf"}


def create_upload_url(user_id: str, content_type: str) -> dict:
    if content_type not in ALLOWED:
        raise ValueError("unsupported content type")

    # Server-chosen key: the client never controls the object path
    key = f"incoming/{user_id}/{uuid.uuid4()}"
    url = s3.generate_presigned_url(
        "put_object",
        Params={"Bucket": BUCKET, "Key": key, "ContentType": content_type},
        ExpiresIn=600,  # 10 minutes
        HttpMethod="PUT",
    )
    return {"upload_url": url, "key": key}


# Client side (any HTTP library). The Content-Type header must match the
# one that was signed, otherwise S3 rejects the request with 403.
#   requests.put(upload_url, data=f, headers={"Content-Type": "image/png"})
#
# Size limits cannot be enforced on a PUT URL; use generate_presigned_post
# with a content-length-range condition, or validate in the S3 event handler.
```

## Reconcile uploads before publication

A client finishes sending bytes but its completion callback disappears. Compare pending upload intents against verified storage metadata. Treat a size match as one check before validation, never as proof of content or ownership.

```python
expected = {"a": 10, "b": 8, "c": 7}
stored = {"a": 10, "b": 3}
for key, size in expected.items():
    print(key, "missing" if key not in stored else stored[key] == size)
```

```text
a True
b False
c missing
```

## Common Interview Questions

- How would you design a file upload service that handles millions of concurrent uploads without overwhelming the application servers?
- What are the security implications of pre-signed URLs, and how do you prevent abuse (e.g., uploading malicious files, URL sharing)?
- How do you handle upload failures and retries in a direct-to-storage upload flow?
- Walk me through the end-to-end flow from when a user clicks "upload" to when the file is available for download.
- How would you implement upload progress tracking when the file goes directly to S3 and bypasses your servers?

## Real-World Examples

- **Slack** -- Uses direct-to-S3 uploads for file sharing in channels. When a user drags a file into a chat, the Slack client requests a pre-signed URL, uploads directly to S3, and then notifies the backend to create the file message and trigger preview generation.
- **Dropbox** -- Employs direct upload patterns for its desktop and mobile clients, with chunked uploads for large files and server-side deduplication using content hashing to avoid storing the same file twice.
- **Instagram** -- Photo and video uploads go directly to object storage with pre-signed URLs, triggering an event-driven pipeline for filtering, resizing, and content moderation before the post becomes visible.

## Review questions

**1. Which object can proceed to content validation?**

Only a has the expected size. Investigate b and give c a bounded retry window.

**2. Why maintain a separate publication state?**

An object may exist before validation finishes. Readers should resolve only approved versions.

## Useful Links

- [AWS -- Uploading Objects Using Pre-Signed URLs](https://docs.aws.amazon.com/AmazonS3/latest/userguide/PresignedUrlUploadObject.html)
- [AWS -- S3 Event Notifications](https://docs.aws.amazon.com/AmazonS3/latest/userguide/EventNotifications.html)
- [Google Cloud -- Signed URLs for Upload](https://cloud.google.com/storage/docs/access-control/signed-urls)
- [MDN -- CORS (Cross-Origin Resource Sharing)](https://developer.mozilla.org/en-US/docs/Web/HTTP/CORS)
