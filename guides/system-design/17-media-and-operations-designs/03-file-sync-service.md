# A File Sync Service

> **TLDR:** A file sync service keeps files consistent across multiple devices and users by detecting local changes, uploading diffs efficiently, resolving conflicts, and propagating updates in near real time, while handling large files and intermittent connectivity.

## Description

- File sync services like Dropbox, Google Drive, and OneDrive solve a deceptively complex problem: keeping files identical across multiple devices in near real time.
- When a user edits a file on their laptop, the changes should appear on their phone and desktop within seconds. When two users edit the same file offline, the system must detect the conflict and resolve it without losing either user's work.
- When a user uploads a 10 GB video, the system should use bandwidth efficiently and resume if the connection drops.
- The foundation of efficient file sync is block-level deduplication and chunking. Rather than uploading entire files on every change, the system splits files into chunks (typically 1-4 MB), computes a hash of each chunk, and uploads only new or changed chunks.
- Content-defined chunking uses rolling hashes (like Rabin fingerprinting) to find chunk boundaries based on content rather than fixed positions, handling insertions and deletions gracefully so only affected chunks change.
- Change detection determines when a file has been modified. Desktop sync clients use filesystem event APIs (inotify on Linux, FSEvents on macOS, ReadDirectoryChangesW on Windows) to receive immediate notifications of file changes.
- These events trigger a comparison of the file's current chunk hashes against the stored version, identifying exactly which chunks have changed for upload.
- Conflict resolution is the hardest part of file sync. When the same file is edited on two devices while both are offline, the system faces a conflict that cannot be automatically merged for arbitrary binary files.
- The standard approach is to detect the conflict via divergent version vectors, preserve both versions by creating a "conflict copy" for manual resolution, and notify the user.
- The metadata service is the central coordinator that tracks the file tree, version history, chunk manifests, sharing permissions, and sync state for every device.
- A notification channel (WebSocket or long poll) alerts devices of remote changes, triggering them to fetch updated chunk lists and download missing chunks.

**Commonly asked at:** Dropbox, Google, Microsoft

## Key Concepts

- **Block-level deduplication and chunking**: Splitting files into fixed-size or content-defined chunks (using rolling hashes like Rabin fingerprinting), hashing each chunk, and uploading only new or changed chunks to minimize bandwidth. Content-defined chunking is superior to fixed-size chunking because inserting a single byte at the beginning of a file only changes the first chunk boundary, whereas fixed-size chunking would shift all subsequent chunk boundaries and require re-uploading the entire file.

- **Change detection**: Using filesystem event APIs (inotify, FSEvents, ReadDirectoryChangesW) to detect local modifications immediately rather than polling, and comparing chunk hashes to identify which parts changed. Event-driven detection provides near-instant awareness of changes, but filesystem events can be unreliable (missed events, duplicate events), so periodic full-tree scanning serves as a reconciliation backstop.

- **Conflict resolution**: When the same file is edited on two devices while offline, the system must detect the conflict (divergent version vectors) and either auto-merge (for compatible changes) or create a conflict copy for the user to resolve. For plain text files, three-way merge algorithms can automatically resolve many conflicts. For binary files (images, videos, Office documents), automatic merging is generally impossible, and the system creates named conflict copies (e.g., "report (Krishna's conflicted copy).docx").

- **Metadata service**: A central service that tracks file trees, versions, chunk manifests, and sharing permissions; it coordinates sync state across devices and serves as the source of truth for the latest version. The metadata service must be highly available and consistent -- an inconsistency in metadata can cause data loss or phantom files. It typically uses a relational database (PostgreSQL) with per-user sharding.

- **Efficient sync protocol**: Using a notification channel (long poll or WebSocket) to alert devices of remote changes, then fetching only the changed chunk list and downloading missing chunks. The protocol must handle partial syncs (user closes laptop mid-sync), prioritization (sync the file the user just opened first), and bandwidth throttling (do not saturate the user's network connection).

- **Compression and bandwidth optimization**: Compressing chunks before upload, batching small-file metadata updates, and using delta sync (transmitting only the binary diff between old and new versions of a chunk). Delta sync is particularly effective for large files with small changes -- editing one cell in a 100 MB spreadsheet should transfer kilobytes, not megabytes. LZ4 or zstd compression reduces chunk size by 30-60% for compressible content.

## Diagram

A client chunks and hashes a changed file, asks the metadata service which chunks are missing, uploads only those, and then notifies other devices to pull the update.

```mermaid
sequenceDiagram
    participant A as Device A
    participant M as Metadata service
    participant S as Chunk store
    participant N as Notification channel
    participant B as Device B
    A->>A: FSEvents fires, re-chunk file, hash chunks
    A->>M: commit(path, base_version, chunk hashes)
    M-->>A: missing chunks: h2, h5
    A->>S: upload h2, h5
    A->>M: commit complete
    M->>M: check base_version, bump version vector
    M->>N: file changed
    N-->>B: push (WebSocket)
    B->>M: fetch manifest
    B->>S: download missing chunks
```

## Sample Code

This example performs content-defined chunking with a rolling hash and shows that inserting a byte early in a file changes only the nearby chunks.

```python
import hashlib, os

MASK = (1 << 12) - 1            # boundary when low 12 bits are 0 -> ~4 KB average chunks
MIN, MAX = 1024, 16384

def chunks(data: bytes):
    start, h = 0, 0
    for i, byte in enumerate(data):
        # Cheap rolling-style hash: old bytes shift out of the 32-bit state
        h = ((h << 1) + byte * 2654435761) & 0xFFFFFFFF
        size = i - start + 1
        if (size >= MIN and (h & MASK) == 0) or size >= MAX:
            yield data[start:i + 1]
            start, h = i + 1, 0
    if start < len(data):
        yield data[start:]

def manifest(data: bytes) -> list[str]:
    return [hashlib.sha256(c).hexdigest()[:8] for c in chunks(data)]

original = os.urandom(200_000)
edited = b"X" + original         # insert one byte at the front

old, new = manifest(original), manifest(edited)
to_upload = [h for h in new if h not in set(old)]  # server dedups by hash
print(f"{len(new)} chunks, upload only {len(to_upload)}")
```

## Resume an interrupted file revision

A device has the blocks for revision one and receives a manifest requiring two new blocks. Download missing identities, verify them and switch the visible file only after the new manifest can be reconstructed.

```python
local = {"a", "b"}
manifest = ["b", "c", "d", "b"]
for received in ["d", "c"]:
    local.add(received)
    print(sorted(set(manifest) - local), all(x in local for x in manifest))
```

```text
['c'] False
[] True
```

## Common Interview Questions

- Design a file sync service like Dropbox. Walk through the architecture from client to cloud.
- How does content-defined chunking work, and why is it superior to fixed-size chunking for file sync?
- How would you handle a conflict where the same file is edited on two devices while both are offline?
- Design the metadata service for a file sync system. What data does it store, and how do you shard it?
- How do you make file sync efficient for a user on a slow mobile connection editing a large file?

## Real-World Examples

- **Dropbox**: Pioneered the modern file sync service architecture, using content-defined chunking, delta sync, and a centralized metadata service. Their "streaming sync" protocol reduced sync times significantly by starting chunk downloads before the full file tree diff is computed.
- **Google Drive**: Implements file sync across desktop, web, and mobile with real-time collaboration integration, handling both file-level sync and document-level operational transformation for Google Docs.
- **rsync**: The foundational algorithm (Tridgell's rolling checksum) that inspired modern file sync. rsync's approach of computing rolling checksums to identify matching blocks is the basis for content-defined chunking in Dropbox and similar services.

## Review questions

**1. Why is b fetched zero times but used twice?**

The local cache already contains its bytes. The ordered manifest references them in two positions.

**2. What if sync stops after d?**

Keep the earlier revision visible and resume with c. Publishing a partial file would violate atomic replacement.

## Useful Links

- [Dropbox Tech Blog -- Streaming File Synchronization](https://dropbox.tech/infrastructure/streaming-file-synchronization)
- [Dropbox Tech Blog -- How We've Scaled Dropbox](https://dropbox.tech/)
- [Google Drive API Documentation](https://developers.google.com/drive)
- [rsync Algorithm -- Andrew Tridgell's Thesis](https://rsync.samba.org/tech_report/)
- [Wikipedia -- File synchronization](https://en.wikipedia.org/wiki/File_synchronization)
