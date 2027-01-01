# Custom Binary File Format

> **TLDR:** A custom binary file format encodes structured data into a compact, efficiently parseable byte layout, minimizing parsing overhead and enabling direct offset-based access -- essential for high-performance storage engines.

## Description

- A custom binary file format encodes structured data into a compact, efficiently parseable byte layout tailored to a specific storage engine's needs.
- Unlike text-based formats like JSON or CSV, binary formats minimize parsing overhead, reduce file size, and enable direct offset-based access to individual records.
- The core idea is that every byte in the file has a well-defined meaning determined by the format specification. A typical record consists of a fixed-size header followed by variable-length data.
- The header contains metadata like key length, value length, flags (e.g., tombstone marker), a timestamp, and a CRC checksum. Because the header is fixed-size, the reader can compute exactly where the variable-length key and value bytes begin, and where the next record starts, without any parsing ambiguity.
- This deterministic layout enables both sequential scanning and random-access reads via byte offsets.
- Format evolution is a critical consideration. Production systems inevitably need to change their file format over time -- adding new fields, changing field sizes, or supporting new features.
- Magic bytes at the start of the file identify the format type, and a version field enables readers to handle multiple format versions gracefully. Well-designed formats support forward and backward compatibility through techniques like length-prefixed extensions or reserved fields.
- Data integrity is another essential concern. Every record typically includes a CRC-32 or similar checksum computed over its contents, allowing readers to detect corruption from partial writes, bit rot, or software bugs.
- Some formats also include checksums over the file header or footer to protect metadata. Without checksums, silent corruption can propagate through the system undetected.
- Performance considerations include endianness (byte order), alignment, and encoding choices. Consistent byte order (typically little-endian on modern hardware) ensures portability across architectures.
- Aligning fields to word boundaries avoids unaligned memory access penalties on some CPUs. The choice between fixed-width fields (which simplify random access but waste space) and variable-length encoding like varints (which save space but require sequential parsing) depends on the access pattern.

## Types / Categories

- **Record-oriented formats**: Each record is self-contained with a header and payload. Used in WAL files, SSTable data blocks, and Bitcask data files. Optimized for sequential writing and appending.
- **Page-oriented formats**: Data is organized into fixed-size pages (e.g., 4 KB or 8 KB) with a page header and slotted array of records. Used in B-tree databases like PostgreSQL and SQLite.
- **Columnar formats**: Data is organized by columns rather than rows, with column chunks, row group metadata, and a file footer. Used in Parquet, ORC, and Arrow IPC format for analytical workloads.
- **Serialization formats**: Schema-driven binary encoding for network transmission and storage. Includes Protocol Buffers (varints, tag-length-value), FlatBuffers (zero-copy access), and Apache Avro (schema-in-header).
- **Container formats**: Wrap multiple data segments with a table of contents. Examples include ZIP archives, SQLite file format, and HDF5 for scientific data.

## Key Concepts

- **Record layout**: Each record typically has a fixed-size header (key length, value length, flags, CRC) followed by variable-length key and value bytes. This deterministic layout enables direct offset calculation -- given a byte offset, a reader can jump directly to any record and parse it without scanning from the beginning.

- **Magic bytes and version fields**: Files begin with a magic number (a fixed byte sequence) for format identification and a version byte to support format evolution. Magic bytes prevent accidentally interpreting the wrong file type, and version fields enable backward and forward compatibility as the format evolves.

- **CRC checksums**: Each record includes a checksum (e.g., CRC-32) computed over its contents so readers can detect corruption from partial writes, bit rot, or truncation. Modern CPUs provide hardware-accelerated CRC instructions (SSE 4.2, ARM CRC) that make per-record checksumming practical at high throughput.

- **Fixed vs. variable encoding**: Fixed-width fields simplify random access because offsets are predictable, but waste space for small values. Variable-length encoding (e.g., Protocol Buffers varints) saves space but requires sequential parsing since field boundaries are not known in advance. The choice depends on whether the format needs random or sequential access.

- **Endianness convention**: Consistent byte order (typically little-endian on modern x86/ARM hardware, or big-endian/network byte order for cross-platform protocols) ensures portability. Mixing endianness within a format is a common source of bugs.

- **Alignment and padding**: Aligning fields to word boundaries (4-byte or 8-byte) avoids unaligned memory access penalties on some architectures and enables memory-mapped I/O with zero-copy reads. However, alignment padding can waste space, so it is a tradeoff.

## Diagram

The file starts with magic bytes and a version, followed by records whose fixed header lets a reader compute where the key, value, and next record begin.

```mermaid
flowchart LR
    subgraph FH["File header"]
        Magic["Magic bytes (4)"] --> Ver["Version (1)"]
    end
    subgraph REC["Record"]
        CRC["CRC32 (4)"] --> Flags["Flags (1)"]
        Flags --> KL["Key length (4)"]
        KL --> VL["Value length (4)"]
        VL --> Key["Key bytes"]
        Key --> Val["Value bytes"]
    end
    Ver --> CRC
    Val --> Next["Next record at offset + 13 + klen + vlen"]
```

## Sample Code

This module encodes and decodes records with a magic header, versioning, a tombstone flag, and a CRC-32 checksum using little-endian `struct` packing.

```python
import struct, zlib, io

MAGIC, VERSION = b"KVF1", 1
HEADER = struct.Struct("<IBII")  # crc32, flags, key_len, val_len (little-endian)
FLAG_TOMBSTONE = 0x01

def encode_record(key: bytes, value: bytes, flags=0) -> bytes:
    body = struct.pack("<BII", flags, len(key), len(value)) + key + value
    crc = zlib.crc32(body)  # checksum covers everything after the CRC field
    return struct.pack("<I", crc) + body

def decode_record(buf: io.BytesIO):
    head = buf.read(HEADER.size)
    if len(head) < HEADER.size:
        return None  # clean EOF or truncated header
    crc, flags, klen, vlen = HEADER.unpack(head)
    key, value = buf.read(klen), buf.read(vlen)
    body = struct.pack("<BII", flags, klen, vlen) + key + value
    if len(key) != klen or len(value) != vlen or zlib.crc32(body) != crc:
        raise ValueError("corrupt or partially written record")
    return key, value, bool(flags & FLAG_TOMBSTONE)

blob = io.BytesIO()
blob.write(MAGIC + bytes([VERSION]))
blob.write(encode_record(b"user:1", b"alice"))
blob.write(encode_record(b"user:2", b"", FLAG_TOMBSTONE))
blob.seek(0)
assert blob.read(4) == MAGIC and blob.read(1)[0] == VERSION
while (rec := decode_record(blob)) is not None:
    print(rec)
```

## Decode a length-prefixed record

A multibyte string exposes the difference between character count and encoded byte count. Prefix the encoded payload with a two-byte unsigned big-endian length and check for truncation before decoding.

```python
import struct
payload = "café".encode("utf-8")
record = struct.pack(">H", len(payload)) + payload
size, = struct.unpack(">H", record[:2])
assert len(record[2:]) == size
print(size, record[2:].decode("utf-8"))
```

```text
5 café
```

## Common Interview Questions

- Why use a binary format instead of JSON or CSV for a storage engine?
- How do you handle format evolution and backward compatibility in a binary file format?
- What role do CRC checksums play, and where should they be placed in the record layout?
- Explain the tradeoff between fixed-width and variable-length encoding.
- How would you design a binary format that supports both sequential scanning and random-access reads?

## Real-World Examples

- **Apache Parquet**: A columnar binary format that stores data in row groups with per-column chunks, min/max statistics, and a file footer containing schema and offset metadata. Its format enables predicate pushdown and efficient analytical scans across petabyte-scale datasets.
- **SQLite file format**: Organizes data into B-tree pages with a well-documented binary layout including a file header (magic string, page size, format versions), page headers, cell pointers, and overflow pages. It is one of the most widely deployed file formats in the world.
- **Protocol Buffers (Google)**: A schema-driven binary serialization format using tag-length-value encoding with varints for compact representation. It supports forward and backward compatibility through field numbering and unknown field preservation.

## Review questions

**1. What breaks if the header says four?**

The slice cuts the final UTF-8 character in half and misaligns the next record.

**2. What limit does this header impose?**

Two unsigned bytes represent at most 65,535 payload bytes. Reject longer inputs or version the format.

## Useful Links

- [Protocol Buffers Encoding -- Google Developers](https://protobuf.dev/programming-guides/encoding/)
- [Apache Parquet Format Specification](https://parquet.apache.org/documentation/latest/)
- [SQLite File Format -- Official Documentation](https://www.sqlite.org/fileformat2.html)
- [Designing File Formats -- Hacker News Discussion on Best Practices](https://news.ycombinator.com/item?id=30800038)
- [FlatBuffers: Memory Efficient Serialization Library -- Google](https://flatbuffers.dev/)
