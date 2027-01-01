# End-to-End Checksums

> **TLDR:** End-to-end checksums verify data integrity from the writing application all the way to the reading application, detecting silent corruption at any layer (network, controller, firmware, software) that intermediate checksums like TCP or disk ECC would miss.

## Description

- End-to-end checksums verify data integrity from the point of origin (the writing application) all the way to the final consumer (the reading application), detecting corruption introduced at any layer in between -- network, storage controller, disk firmware, file system, or software bugs.
- Unlike checksums applied only at a single layer (e.g., TCP checksums or disk controller ECC), end-to-end checksums protect against "silent data corruption" -- the insidious failure mode where an intermediate layer silently delivers incorrect data without reporting an error.
- The theoretical foundation comes from the end-to-end argument in system design, articulated by Saltzer, Reed, and Clark in 1984. Their key insight is that functions placed at low levels of a system may be redundant when a complete, correct implementation can only be done at the application level.
- TCP checksums detect corruption in transit, but they do not protect against bugs in the TCP stack, corruption in kernel buffers, bit flips in DRAM, firmware bugs in the disk controller, or software bugs that write incorrect data. Only an application-level checksum provides a true end-to-end integrity guarantee.
- Silent data corruption is more common than most engineers realize. Studies by CERN, Google, and NetApp have documented that storage media can spontaneously flip bits (bit rot), disk controllers can misdirect writes, and software bugs can corrupt data in memory.
- A 2008 study at CERN found that 1 in 10^7 files experienced silent corruption. At the scale of systems like S3 (trillions of objects), even extremely low per-file corruption rates translate into significant absolute numbers.
- The implementation involves computing a checksum (CRC-32C, xxHash, SHA-256, or similar) over the data payload at write time and storing it alongside the data. At read time, the checksum is recomputed and compared to the stored value.
- The checksum should travel with the data through every layer of the system -- if data passes through a proxy, a replication pipeline, or a compaction process, each hop should verify the incoming checksum.
- Modern CPUs provide hardware-accelerated CRC-32C instructions (via SSE 4.2 on x86 and CRC extensions on ARM) that can compute checksums at memory bandwidth speeds, making per-block checksumming practical even for high-throughput storage systems.
- ZFS computes a checksum for every block and verifies it on every read. S3 allows clients to provide a Content-MD5 or Content-SHA256 checksum with uploads, which S3 verifies and stores for retrieval-time verification.

## Types / Categories

- **Per-block checksums**: A checksum for each storage block (e.g., 4 KB or 128 KB). Fine-grained detection that pinpoints the exact corrupted block. Used by ZFS, Btrfs, and many database engines.
- **Per-record checksums**: A checksum for each logical record (key-value pair, row, message). Common in storage engines like RocksDB (CRC per block), Kafka (CRC per message batch), and WAL entries.
- **Per-object/file checksums**: A single checksum for the entire object or file. Coarser granularity -- detects corruption but does not pinpoint where. Used by S3 (Content-MD5, CRC32C), Git (SHA-1 per object).
- **Merkle tree checksums**: A tree of hashes where leaf nodes are checksums of data blocks and parent nodes are hashes of their children. Enables efficient verification of subtrees and incremental consistency checking. Used by ZFS, HDFS, and blockchain systems.
- **Application-level checksums**: Checksums computed and verified entirely in application code, independent of any storage or network layer. The purest form of end-to-end integrity.

## Key Concepts

- **End-to-end argument**: Integrity checks at intermediate layers (TCP checksums, disk controller ECC) are insufficient alone because bugs at any layer can produce undetected corruption. Only application-level verification provides true end-to-end guarantees. This principle, articulated by Saltzer et al. in 1984, is one of the most important design principles in systems engineering.

- **Content checksums**: Algorithms like CRC-32C, xxHash, or SHA-256 are computed over the data payload at write time and verified at read time. The choice balances speed versus collision resistance: CRC-32C is hardware-accelerated and extremely fast; SHA-256 is cryptographically strong but slower. For integrity checking (not security), CRC-32C or xxHash is usually sufficient.

- **Per-block vs. per-object checksums**: Checking every block (e.g., ZFS's per-block checksums) catches fine-grained corruption and pinpoints the exact location. Per-object checksums (e.g., S3's Content-MD5) verify whole-object integrity on retrieval but cannot pinpoint which block is corrupted.

- **Bit rot detection**: Storage media can spontaneously flip bits over time. Periodic scrubbing reads all data and verifies checksums to catch and repair silent corruption before it affects multiple replicas. Without scrubbing, bit rot in one replica goes undetected until the other replicas also degrade, at which point recovery may be impossible.

- **Checksum propagation**: In a pipeline (client -> proxy -> storage node -> disk), the checksum must travel with the data and be verified at each hop to pinpoint where corruption was introduced. If a hop modifies the data (e.g., compression, encryption), it must re-compute the checksum over the transformed output.

- **Performance considerations**: Modern CPUs provide hardware-accelerated CRC-32C (SSE 4.2 / ARM CRC) that can checksum data at memory bandwidth speeds, making per-block checksums practical even for high-throughput storage. The overhead is typically less than 1% of total I/O time.

## Diagram

The writer computes the checksum once, it travels with the data through every layer, and the reader or a background scrubber verifies it against the stored value.

```mermaid
flowchart LR
    W["Writer app: compute SHA-256"] --> Net["Network (TCP checksum)"]
    Net --> FE["Front-end"]
    FE --> Disk["Disk with ECC"]
    W -. "checksum travels with data" .-> Meta["Metadata: stored checksum"]
    Disk --> Rd["Reader app: recompute"]
    Meta --> Cmp{"Match?"}
    Rd --> Cmp
    Cmp -->|"yes"| OK["Return data"]
    Cmp -->|"no"| Rep["Reject, repair from replica"]
    Scrub["Background scrubber"] -->|"periodic re-verify (bit rot)"| Disk
```

## Sample Code

This script stores per-block CRC-32C-style checksums with an object checksum, verifies reads, and runs a scrubber that detects and repairs a flipped bit from a replica.

```python
import hashlib, zlib

BLOCK = 4096

def write_object(data: bytes):
    blocks = [data[i:i + BLOCK] for i in range(0, len(data), BLOCK)]
    return {
        "blocks": blocks,
        "block_crc": [zlib.crc32(b) for b in blocks],   # cheap, per block
        "sha256": hashlib.sha256(data).hexdigest(),      # end-to-end, per object
    }

def read_block(obj, i):
    b = obj["blocks"][i]
    if zlib.crc32(b) != obj["block_crc"][i]:
        raise IOError(f"block {i} failed checksum")      # detect before returning
    return b

def read_object(obj):
    data = b"".join(read_block(obj, i) for i in range(len(obj["blocks"])))
    if hashlib.sha256(data).hexdigest() != obj["sha256"]:
        raise IOError("end-to-end checksum mismatch")    # caught anywhere in the path
    return data

def scrub(primary, replica):
    """Background pass: find bit rot and repair from a healthy replica."""
    repaired = 0
    for i in range(len(primary["blocks"])):
        if zlib.crc32(primary["blocks"][i]) != primary["block_crc"][i]:
            primary["blocks"][i] = replica["blocks"][i]
            repaired += 1
    return repaired

payload = bytes(range(256)) * 64
primary, replica = write_object(payload), write_object(payload)
primary["blocks"][2] = b"\x01" + primary["blocks"][2][1:]   # simulate silent bit rot
try:
    read_object(primary)
except IOError as e:
    print("detected:", e)
print("scrub repaired", scrub(primary, replica), "block(s);", read_object(primary) == payload)
```

## Verify bytes after reconstruction

Each chunk can arrive intact while the reader concatenates chunks in the wrong order. Compare the reconstructed byte stream against a digest captured at ingestion using Python’s standard library.

```python
from hashlib import sha256
parts = [b"first", b"second"]
expected = sha256(b"firstsecond").digest()
for order in [parts, parts[::-1]]:
    print(sha256(b"".join(order)).digest() == expected)
```

```text
True
False
```

## Common Interview Questions

- What is the end-to-end argument, and how does it apply to data integrity?
- Why are TCP checksums and disk ECC not sufficient to prevent data corruption?
- Compare CRC-32C and SHA-256 for data integrity checking. When would you use each?
- What is bit rot, and how do storage systems detect and recover from it?
- How would you implement end-to-end checksums in a distributed storage system with multiple hops?

## Real-World Examples

- **ZFS**: Computes a checksum (SHA-256 or Fletcher4) for every block (128 KB by default) and stores it in the parent block pointer (Merkle tree structure). Every read verifies the checksum, and ZFS can automatically repair corrupted blocks using redundant copies from mirrors or RAID-Z parity. ZFS's approach is the gold standard for end-to-end data integrity.
- **Amazon S3**: Supports multiple checksum algorithms (CRC-32, CRC-32C, SHA-1, SHA-256) that clients can provide with uploads. S3 verifies the checksum on upload, stores it, and provides it on download for client-side verification. S3 also performs continuous background scrubbing to detect and repair bit rot.
- **Apache Kafka**: Each message batch includes a CRC-32C checksum that is verified by brokers on receipt and by consumers on read. This end-to-end checksum protects against network corruption, disk corruption, and software bugs in the broker.

## Review questions

**1. What do per-part checks still buy?**

They localize a damaged transfer so only the affected part needs to be fetched again.

**2. Why preserve the original expected digest?**

Recomputing both sides from the same reconstructed data would compare the output with itself.

## Useful Links

- [End-to-End Arguments in System Design (Saltzer, Reed, Clark, 1984)](https://web.mit.edu/Saltzer/www/publications/endtoend/endtoend.pdf)
- [ZFS Data Integrity -- Wikipedia](https://en.wikipedia.org/wiki/ZFS#Data_integrity)
- [Amazon S3 -- Checking Object Integrity](https://docs.aws.amazon.com/AmazonS3/latest/userguide/checking-object-integrity.html)
- [Protocol Aware Recovery for Consensus-Based Storage (FAST 2018)](https://www.usenix.org/conference/fast18/presentation/alagappan)
- [An Analysis of Data Corruption in the Storage Stack (FAST 2008)](https://www.usenix.org/legacy/event/fast08/tech/full_papers/bairavasundaram/bairavasundaram.pdf)
