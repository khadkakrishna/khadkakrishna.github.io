# Fixed-Block Chunking and Content Addressing

> **TLDR:** Fixed-block chunking splits files into equal-sized blocks identified by cryptographic hashes, enabling deduplication, integrity verification, and efficient delta sync -- foundational techniques for any storage or file sync system.

## Description

- Fixed-block chunking and content addressing are foundational techniques in storage systems, file synchronization, backup tools, and version control.
- The core idea is simple but powerful: split a file into blocks of a fixed size (e.g., 4 MB), compute a cryptographic hash (SHA-256, BLAKE3) of each block, and use that hash as the block's unique identifier. Two blocks with the same content will always produce the same hash, regardless of which file they came from, which user uploaded them, or when they were created.
- This property -- content addressing -- unlocks deduplication, integrity verification, and bandwidth-efficient synchronization.
- In a content-addressed storage system, the block store is essentially a giant hash table: you put a block by its hash and get a block by its hash. Before uploading a new block, the client can ask the server "do you already have a block with this hash?" If yes, the upload is skipped entirely.
- This deduplication happens transparently at the storage layer and can be applied both within a single user's files (intra-user dedup) and across all users of the system (cross-user dedup). For enterprise file sync products, cross-user deduplication can reduce storage costs by 30-60%, since many users share the same documents, templates, and libraries.
- Fixed-size chunking is the simplest chunking strategy: the file is split at every N-th byte (e.g., every 4,194,304 bytes). This is trivial to implement and makes random access straightforward -- to read bytes at offset X, you compute block index X/N and byte offset X%N within that block.
- However, fixed-size chunking has a significant weakness: if data is inserted or deleted near the beginning of a file, all subsequent block boundaries shift, causing every downstream block to appear changed even though most of the content is identical. This "boundary shift" problem means that a one-byte insertion can invalidate every block in the file, defeating the purpose of delta sync.
- Content-defined chunking (CDC) solves this problem by using a rolling hash function (such as a Rabin fingerprint or Buzhash) to determine chunk boundaries based on the content itself rather than fixed byte offsets. A boundary is placed wherever the rolling hash meets a certain condition (e.g., the lowest 13 bits are all zero, giving an expected chunk size of 8 KB).
- Because boundaries are determined by local content, an insertion or deletion only affects the chunk where it occurs and its immediate neighbors -- all other chunk boundaries remain stable. Dropbox, restic, Borg, and many modern backup tools use CDC for this reason.
- Content addressing also enables Merkle trees: block hashes are combined into a tree structure where each parent node is the hash of its children. This allows efficient verification of large files (you only need the root hash to verify the entire file) and partial integrity checks (you can verify any subtree without downloading the whole file).
- Git uses a similar approach with its tree and blob objects, and IPFS is built entirely around content-addressed Merkle DAGs.

## Types / Categories

- **Fixed-Size Chunking** -- Files are split at fixed byte boundaries (e.g., every 4 MB). Simple to implement and provides O(1) random access, but suffers from the boundary-shift problem where insertions near the beginning invalidate all downstream blocks.
- **Content-Defined Chunking (CDC)** -- A rolling hash determines boundaries based on content patterns, making boundaries shift-resistant. Chunk sizes vary within a configured min/max range. Used by Dropbox, restic, and Borg.
- **Variable-Size Chunking with Anchoring** -- A refinement of CDC that uses additional constraints (minimum and maximum chunk size, gear-based rolling hash) to improve deduplication rates and reduce metadata overhead.
- **Rabin Fingerprint Chunking** -- A specific CDC implementation using Rabin polynomials as the rolling hash; widely used in academic literature and implemented in tools like LBFS (Low-Bandwidth File System).
- **FastCDC** -- A high-performance CDC algorithm that uses a simplified gear-based rolling hash and normalized chunking to achieve 10x faster boundary detection than traditional Rabin-based approaches.

## Key Concepts

- **Fixed-size blocks** -- The file is divided at fixed byte boundaries (e.g., every 4 MB). This is simple to implement and enables efficient random access, but an insert at the beginning shifts all block boundaries, causing every block to appear changed. This makes fixed-size chunking suboptimal for delta sync of files that undergo insertions, though it works well for append-only workloads and immutable objects.

- **Content-defined chunking (CDC)** -- An alternative that uses a rolling hash (Rabin fingerprint, Buzhash, or gear hash) to find chunk boundaries based on content patterns, making boundaries shift-resistant. Only the chunk where the edit occurred changes, while all other chunks remain identical. Dropbox, restic, and Borg use this approach. The tradeoff is variable-sized chunks, which complicates storage layout and random access.

- **Content addressing** -- Each block is stored and retrieved by its cryptographic hash (SHA-256 or BLAKE3). Two identical blocks anywhere in the system map to the same hash and are stored only once. This decouples the identity of data from its location, enabling a "store once, reference many times" model that simplifies both deduplication and replication.

- **Deduplication** -- Before uploading a block, the client checks whether the server already has a block with that hash. If so, the upload is skipped, saving both bandwidth and storage. Deduplication can be inline (checked before writing) or post-process (checked after writing and duplicates removed later). Inline dedup is more common in sync systems because it saves bandwidth in addition to storage.

- **Integrity verification** -- Downloading clients verify that the hash of each received block matches the expected hash, detecting corruption, bit rot, or tampering. This is a fundamental advantage of content-addressed storage: the address itself is a checksum. Any corruption is immediately detectable without a separate integrity metadata system.

- **Merkle tree** -- Block hashes are organized into a tree where each parent is the hash of its children. This enables efficient verification of large files (verify any subtree independently), efficient diff computation between file versions (only descend into subtrees where hashes differ), and tamper-evident storage (any modification changes the root hash). Git, IPFS, and blockchain systems all rely on Merkle trees.

- **Hash collision considerations** -- While SHA-256 collisions are computationally infeasible, the choice of hash function affects performance. BLAKE3 offers similar security to SHA-256 but is significantly faster due to parallelism. Some systems use a fast hash (xxHash) for dedup checks and a cryptographic hash (SHA-256) for storage, balancing speed and security.

## Diagram

A file is cut into fixed-size blocks, each block is named by its hash, and only blocks the store has never seen are written.

```mermaid
flowchart TD
    F["File v1: 10 MB"] --> S["Split into 4 MB blocks"]
    S --> B1["Block 1"]
    S --> B2["Block 2"]
    S --> B3["Block 3 (2 MB)"]
    B1 --> H1["SHA-256: a1f..."]
    B2 --> H2["SHA-256: 9c3..."]
    B3 --> H3["SHA-256: 5de..."]
    H1 --> X{"Hash already in store?"}
    H2 --> X
    H3 --> X
    X -- "No" --> W["Write block under its hash"]
    X -- "Yes" --> SK["Skip upload, add reference"]
    W --> BL["Blocklist: a1f, 9c3, 5de"]
    SK --> BL
```

## Sample Code

This Python module implements a tiny content-addressed block store with fixed-size chunking, deduplication, and integrity verification on read.

```python
import hashlib
import os

BLOCK_SIZE = 4 * 1024 * 1024


class BlockStore:
    def __init__(self, root: str):
        self.root = root
        os.makedirs(root, exist_ok=True)

    def _path(self, h: str) -> str:
        return os.path.join(self.root, h[:2], h)  # fan-out dirs avoid huge folders

    def put(self, data: bytes) -> tuple[str, bool]:
        h = hashlib.sha256(data).hexdigest()
        p = self._path(h)
        if os.path.exists(p):
            return h, False  # dedup hit: nothing to write
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, "wb") as f:
            f.write(data)
        return h, True

    def get(self, h: str) -> bytes:
        with open(self._path(h), "rb") as f:
            data = f.read()
        if hashlib.sha256(data).hexdigest() != h:
            raise IOError(f"block {h} is corrupt")  # self-verifying storage
        return data


def store_file(store: BlockStore, path: str) -> list[str]:
    blocks = []
    with open(path, "rb") as f:
        while chunk := f.read(BLOCK_SIZE):
            blocks.append(store.put(chunk)[0])
    return blocks  # the blocklist is the file's recipe
```

## Measure boundary drift after insertion

A one-byte insertion at the front shifts every downstream fixed block. Use the bytes themselves as exact identities in this toy example to isolate the chunking effect from content fingerprinting.

```python
def chunks(data):
    return [data[i:i+4] for i in range(0, len(data), 4)]
old = chunks(b"abcdefghijkl")
for change in [b"abcdEfghijkl", b"Xabcdefghijkl"]:
    print(sum(chunk in old for chunk in chunks(change)))
```

```text
2
0
```

## Common Interview Questions

- What is the difference between fixed-size chunking and content-defined chunking? When would you choose each?
- How does content addressing enable deduplication across users in a cloud storage system?
- Explain the boundary-shift problem in fixed-size chunking and how CDC solves it.
- How would you use a Merkle tree to efficiently compute the diff between two versions of a large file?
- What are the tradeoffs in choosing chunk size (e.g., 1 MB vs. 16 MB) for a file sync system?

## Real-World Examples

- **Dropbox** -- Uses content-defined chunking with a proprietary rolling hash to split files into variable-sized blocks. Cross-user deduplication means that if a million users upload the same installer file, it is stored only once. Dropbox's sync engine sends only the changed blocks when a file is modified, reducing sync time for large files from minutes to seconds.
- **Git** -- Uses content addressing to store every file version (blob), directory tree, and commit as an object identified by its SHA-1 hash. This makes Git's object store a content-addressed DAG, enabling efficient branching, merging, and integrity verification. Git is migrating to SHA-256 for stronger collision resistance.
- **IPFS (InterPlanetary File System)** -- A distributed file system built entirely on content addressing and Merkle DAGs. Every piece of content has a unique Content Identifier (CID) derived from its hash. Nodes in the network retrieve content by CID from any peer that has it, enabling decentralized, censorship-resistant content distribution.

## Review questions

**1. Why does replacement reuse two blocks?**

It preserves alignment. Only the middle four bytes contain the change.

**2. How could variable boundaries help?**

Boundaries selected from local content can resynchronize after the insertion and recover later matches.

## Useful Links

- [Dropbox Tech Blog — Content-Defined Chunking](https://dropbox.tech/)
- [restic — Content Defined Chunking in Backup](https://restic.readthedocs.io/en/stable/100_references.html)
- [Wikipedia — Content-Addressable Storage](https://en.wikipedia.org/wiki/Content-addressable_storage)
- [Git Internals — Content Addressing with SHA-1](https://git-scm.com/book/en/v2/Git-Internals-Git-Objects)
- [IPFS — Content Addressing](https://docs.ipfs.tech/concepts/content-addressing/)
