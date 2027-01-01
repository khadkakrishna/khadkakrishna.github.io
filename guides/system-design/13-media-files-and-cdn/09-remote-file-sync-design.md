# Remote File Sync Design

> **TLDR:** Remote file sync keeps local folders on multiple devices consistent with a cloud copy by efficiently detecting changes, transferring only modified data, and resolving conflicts -- it is a classic system design problem exemplified by Dropbox, Google Drive, and OneDrive.

## Description

- Remote file synchronization is the backbone of cloud storage products like Dropbox, Google Drive, and OneDrive. The fundamental goal is deceptively simple: any change made to a file on one device should automatically appear on all other devices and in the cloud.
- In practice, this requires solving several hard distributed systems problems simultaneously -- change detection, bandwidth-efficient transfer, consistency, conflict resolution, and offline support.
- Change detection is the first challenge. The sync client must know when a file has been created, modified, renamed, moved, or deleted on the local file system. Modern operating systems provide file-system event APIs (inotify on Linux, FSEvents on macOS, ReadDirectoryChangesW on Windows), but these APIs have limitations: they can miss events if the queue overflows, they do not survive reboots, and they do not detect changes made while the sync client is not running.
- Therefore, a robust sync client supplements event-based watching with periodic full-tree scans that compare file hashes or modification timestamps against the last known state.
- Once a change is detected, the client must transfer it to the cloud efficiently. Uploading an entire multi-gigabyte file because one byte changed would be impractical, so file sync systems split files into chunks (typically 4-16 MB each) and only transfer the chunks that have changed.
- Content-defined chunking (using rolling hashes like Rabin fingerprints) makes this even more efficient by ensuring that insertions or deletions in a file shift as few chunk boundaries as possible. Combined with cross-user deduplication (identical chunks are stored only once in the cloud), this approach dramatically reduces both bandwidth and storage costs.
- The metadata service is the authoritative source of truth for the file tree. It stores the path, version, chunk list, permissions, and other attributes for every file and folder. Clients synchronize by polling or subscribing to the metadata service for changes.
- When a client detects a remote change, it diffs the remote metadata against its local state and computes the minimal set of operations needed: downloads for new or updated files, deletes for removed files, and renames or moves as appropriate. The notification mechanism (long polling, WebSockets, or server-sent events) is critical for making sync feel instant.
- Conflict resolution is unavoidable in any multi-device system that supports offline editing. If two devices edit the same file while disconnected and then both come online, the server detects that both new versions share the same parent version, indicating a fork.
- Strategies include last-writer-wins (simple but lossy), conflict copies (Dropbox creates a "conflicted copy" file for the user to manually merge), and operational-transform or CRDT-based merging for collaborative document formats. The choice depends on whether the file format supports semantic merging.
- Designing a file sync system for a system design interview requires discussing all of these components and their interactions: the client daemon, the metadata service, the block storage backend, the notification service, and the conflict resolution policy.
- Scalability concerns include handling millions of concurrent clients, billions of files, and petabytes of storage while keeping sync latency under a few seconds for typical file sizes.

## Types / Categories

- **Full-File Sync** -- The entire file is uploaded or downloaded on every change; simple but wasteful for large files. Suitable only for small files or systems where simplicity is prioritized over efficiency.
- **Block-Level Delta Sync** -- Files are split into chunks and only changed chunks are transferred. This is the approach used by Dropbox, rsync, and most production sync systems.
- **Streaming / Real-Time Sync** -- Changes are streamed as they happen (e.g., collaborative editors like Google Docs), using operational transforms or CRDTs to merge concurrent edits in real time.
- **Scheduled / Batch Sync** -- Sync runs on a timer rather than in response to events; common in backup systems where immediate consistency is not required.
- **Selective Sync** -- Only a subset of the cloud file tree is synced to a given device; the user chooses which folders to sync locally, reducing disk usage on devices with limited storage.
- **Smart Sync / Files On-Demand** -- Files appear in the local file system as placeholders; the actual content is downloaded only when the file is opened. Used by Dropbox Smart Sync, OneDrive Files On-Demand, and macOS Optimized Storage.

## Key Concepts

- **Change detection** -- The sync client monitors the local file system for modifications using OS-level watchers (inotify, FSEvents, ReadDirectoryChangesW) and compares file hashes or modification timestamps against the last synced state. Because OS watchers can miss events (queue overflow, reboot, app crash), a periodic full-scan reconciliation pass is essential as a safety net. Some clients also use file-system journals or USN (Update Sequence Number) logs on NTFS for more reliable change tracking.

- **Chunked sync** -- Files are split into fixed-size or content-defined chunks; only chunks that have changed are uploaded or downloaded. This drastically reduces bandwidth for large files with small edits. For example, editing one slide in a 500 MB PowerPoint file might require uploading only a single 4 MB chunk instead of the entire file.

- **Metadata service** -- A central server stores the authoritative file tree, including paths, versions, chunk lists, ACLs, and sharing metadata. Clients pull the latest metadata to discover remote changes. This service must be highly available and consistent, as it is the single source of truth that all clients rely on. In practice, it is often backed by a sharded relational database or a strongly consistent distributed store.

- **Conflict resolution** -- When two clients edit the same file offline, the server detects divergent versions (both share the same parent version) and applies a resolution strategy. Options include last-writer-wins (one edit is silently discarded), conflict copies (both versions are kept and the user decides), and CRDT-based merging for supported file formats. The choice is a product decision as much as a technical one.

- **Sync protocol** -- Clients poll or subscribe (long poll, WebSocket, SSE) for metadata changes from the server. On notification, they diff the remote tree against the local tree and compute the minimal set of operations (upload, download, rename, delete). The protocol must handle partial failures gracefully -- a client might crash mid-sync and must resume without corrupting state. Idempotent operations and version checks (optimistic concurrency control) are key design patterns.

- **Compression and deduplication** -- Chunks are compressed before upload (typically with LZ4 or zstd for speed) and deduplicated across all users: if two users upload the same file, the chunks are stored only once in the backend. Cross-user deduplication can save 30-60% of storage in enterprise environments where documents are frequently shared and copied.

- **Bandwidth throttling and prioritization** -- Sync clients must be good network citizens, throttling upload/download bandwidth to avoid saturating the user's connection. Active user-initiated operations (opening a file) should be prioritized over background sync of newly detected changes.

## Diagram

A client detects a local change, uploads only the missing chunks, commits new metadata, and other devices are notified to pull the change.

```mermaid
sequenceDiagram
    participant A as Device A
    participant M as Metadata service
    participant B as Block store
    participant N as Notification channel
    participant D as Device B
    A->>A: File watcher detects edit, re-chunk and hash
    A->>M: Commit(file, parent_version, blocklist)
    M-->>A: Missing block hashes
    A->>B: Upload only missing blocks
    A->>M: Commit again, all blocks present
    M->>M: Check parent_version, create new version
    M->>N: Publish change event
    N-->>D: Long-poll or WebSocket wakeup
    D->>M: List changes since cursor
    M-->>D: New version and blocklist
    D->>B: Download blocks not held locally
    D->>D: Reassemble file
```

## Sample Code

This Python sketch shows the core of the sync client: diff a local blocklist against the server, upload only the missing blocks, and commit with the parent version for conflict detection.

```python
import hashlib

BLOCK = 4 * 1024 * 1024  # 4 MiB blocks


def blocklist(path: str) -> list[str]:
    hashes = []
    with open(path, "rb") as f:
        while chunk := f.read(BLOCK):
            hashes.append(hashlib.sha256(chunk).hexdigest())
    return hashes


def sync_file(api, store, path: str, file_id: str, base_version: int) -> str:
    local = blocklist(path)
    # Server tells us which hashes it does not already have (dedup across users)
    missing = set(api.missing_blocks(local))

    with open(path, "rb") as f:
        for h in local:
            data = f.read(BLOCK)
            if h in missing:
                store.put(h, data)
                missing.discard(h)  # identical blocks in one file upload once

    # Optimistic concurrency: commit succeeds only if base_version is still head
    res = api.commit(file_id, parent_version=base_version, blocklist=local)
    if res["status"] == "conflict":
        # Another device committed first: keep both edits as a conflict copy
        api.commit(f"{file_id}.conflict-{res['device']}", parent_version=0, blocklist=local)
        return "conflict"
    return "ok"
```

## Detect a concurrent edit with a common base

A laptop and phone sync from the same version. Compare both local and remote content to that base. A changed remote file alone requires a download. Divergent edits on both sides require reconciliation.

```python
def conflict(base, local, remote):
    return local != base and remote != base and local != remote
for pair in [("a", "b"), ("b", "b"), ("b", "c")]:
    print(conflict("a", *pair))
```

```text
False
False
True
```

## Common Interview Questions

- Walk me through the high-level architecture of a Dropbox-like file sync system. What are the major components?
- How would you detect that a file has changed on the local file system? What are the limitations of file-system watchers?
- How does chunked sync reduce bandwidth usage, and how do you choose the chunk size?
- How would you handle conflict resolution when two devices edit the same file offline?
- How would you design the notification system so that synced changes appear on other devices within seconds?

## Real-World Examples

- **Dropbox** -- Pioneered block-level delta sync with content-defined chunking and cross-user deduplication. Dropbox's sync engine maintains a local SQLite database of file metadata and uses a combination of OS file-system events and periodic scans for change detection. Their server-side metadata is stored in a sharded MySQL database with a custom notification service for real-time sync.
- **Google Drive** -- Uses a change-feed API that clients poll for updates. Google Drive supports real-time collaborative editing for Google Docs formats (using OT-based merging) while treating binary files (PDFs, images) as opaque blobs with last-writer-wins conflict resolution.
- **OneDrive (Files On-Demand)** -- Implements smart sync at the OS level using cloud file providers (Windows Cloud Files API, macOS File Provider). Files appear as placeholders in the file system and are hydrated (downloaded) on demand when opened, saving disk space on devices with limited storage.

## Review questions

**1. Why accept identical concurrent changes?**

Their resulting bytes agree. Preserve version history while avoiding a needless conflict copy.

**2. What about a delete racing with an edit?**

Represent deletion as an explicit version and preserve the competing edit until the conflict policy resolves it.

## Useful Links

- [Dropbox Tech Blog — Streaming File Synchronization](https://dropbox.tech/)
- [Dropbox — How Dropbox Works (Architecture)](https://dropbox.tech/infrastructure)
- [Google Drive API — Change Notifications](https://developers.google.com/drive/api/guides/push)
- [rsync Algorithm (foundation for delta sync)](https://rsync.samba.org/tech_report/)
- [Wikipedia — File Synchronization](https://en.wikipedia.org/wiki/File_synchronization)
