# Database Ticket Servers

> **TLDR:** Database ticket servers use auto-increment sequences on dedicated database instances to generate globally unique, roughly ordered IDs, providing a simple alternative to UUIDs or distributed ID generators when ordering and simplicity matter more than maximum throughput.

## Description

- Generating globally unique identifiers is a fundamental problem in distributed systems -- every user, order, message, and event needs an ID unique across all services and databases
- Database ticket servers are one of the simplest solutions: dedicate one or more database instances whose sole job is to issue sequential IDs using the database's auto-increment capability
- The approach was popularized by Flickr's engineering team in 2010 and remains relevant because of its simplicity
- The basic design uses a table with a single auto-increment column as the ID generator; a client requests a new ID by inserting a row (or calling a sequence) and reading the generated value
- PostgreSQL sequences are particularly efficient: `SELECT nextval('my_sequence')` returns the next value without inserting a row, and sequences can be configured with specific starting values and increments
- To avoid a single point of failure, the classic pattern uses multiple ticket servers with staggered increments -- Server 1 issues odd IDs (1, 3, 5, ...) and Server 2 issues even IDs (2, 4, 6, ...)
- Extending to N servers is straightforward: each server starts at a different value (1 through N) and increments by N
- The ordering guarantee distinguishes ticket servers from UUIDs -- ticket server IDs are roughly monotonically increasing, making them excellent for B-tree index performance, cursor-based pagination, and rough temporal ordering
- UUIDv4, by contrast, is random, causing random B-tree inserts (more page splits, worse cache behavior) and providing no ordering information
- The primary drawback is the centralized dependency: every service needing an ID must make a network call to the ticket server, and if it is unavailable, ID-dependent operations are blocked
- Batched ticket allocation mitigates this by fetching a range of IDs (e.g., 1000 at a time) to use locally, reducing round-trip frequency and providing a buffer against outages at the cost of strictly sequential ordering

## Types / Categories

- **Single ticket server** is the simplest implementation -- one database instance with an auto-increment sequence; has a single point of failure.
- **Multi-server with staggered increments** uses N database instances, each incrementing by N from a different starting value; provides redundancy without collisions.
- **Snowflake ID** (Twitter) embeds timestamp, machine ID, and sequence number into a 64-bit integer; fully distributed with no central dependency.
- **ULID (Universally Unique Lexicographically Sortable Identifier)** combines a timestamp prefix with random bits; sortable like ticket server IDs but fully decentralized.
- **UUIDv7** (RFC 9562) embeds a Unix timestamp in the UUID, providing both global uniqueness and rough ordering; emerging as a standard alternative to ticket servers.
- **Batched allocation** has clients fetch ranges of IDs from the ticket server, reducing network round-trips and providing resilience during short outages.

## Key Concepts

- **Auto-increment sequences** in PostgreSQL (or MySQL) serve as the core mechanism, issuing monotonically increasing integers with high throughput. PostgreSQL sequences are independent objects that can be shared across tables, incremented without locks (using `nextval()`), and configured with specific start values, increments, and caches. A cached sequence (e.g., `CACHE 100`) pre-allocates blocks of values for even higher throughput.

- **Multiple ticket servers** with staggered increments (e.g., server 1 issues odd IDs, server 2 issues even IDs) provide redundancy without ID collisions. This pattern scales to any number of servers by setting the increment to N and the start value to the server's ordinal. The tradeoff is that IDs are no longer strictly sequential (they interleave), but they remain roughly ordered.

- **Ordering guarantees** allow IDs to encode rough temporal ordering, which is useful for pagination, sorting, and time-series queries. A query like `SELECT * FROM messages WHERE id > $last_id ORDER BY id LIMIT 50` provides efficient, consistent cursor-based pagination. This is not possible with random UUIDs, which require a separate timestamp column for ordering.

- **Single point of failure** is the primary risk: if the ticket server is down, no IDs can be issued, making high availability critical. This risk is mitigated by multiple ticket servers, batched allocation, and client-side fallback to locally generated IDs (UUIDs) during outages. The operational simplicity of the ticket server must be weighed against its availability requirements.

- **Batched ticket allocation** has clients fetch ranges of IDs at once to reduce round-trips and improve throughput. A client requests 1000 IDs, uses them locally without further network calls, and requests another batch when exhausted. This reduces ticket server load by 1000x and provides a buffer during brief outages. The tradeoff is potential ID gaps if a client crashes before using its entire batch.

- **Comparison with alternatives** (UUID, Snowflake, ULID) highlights tradeoffs: ticket servers are simpler but require network calls and introduce a centralized dependency. Snowflake IDs (Twitter) are fully distributed but require clock synchronization and machine ID assignment. UUIDv4 requires no coordination but provides no ordering. UUIDv7 and ULIDs combine timestamp-based ordering with distributed generation, making them increasingly popular alternatives.

## Diagram

Two ticket servers issue interleaved odd and even IDs, and clients fetch whole batches to cut round-trips and survive short outages.

```mermaid
flowchart LR
    C1["App server 1"] -->|"batch of 1000"| LB["Round-robin"]
    C2["App server 2"] -->|"batch of 1000"| LB
    LB --> T1[("Ticket server A: 1, 3, 5, ...")]
    LB --> T2[("Ticket server B: 2, 4, 6, ...")]
    T1 -.->|"if A is down"| T2
    C1 --> B1["Local buffer, no network per ID"]
    C2 --> B2["Local buffer, no network per ID"]
```

## Sample Code

This Python client allocates IDs in batches from several PostgreSQL ticket servers and fails over when one is unavailable.

```python
import itertools
import threading
from collections import deque

# Run once per ticket server (N = 2): same increment, different start.
#   server A: CREATE SEQUENCE ticket START 1 INCREMENT 2 CACHE 100;
#   server B: CREATE SEQUENCE ticket START 2 INCREMENT 2 CACHE 100;

class TicketClient:
    def __init__(self, connections, batch_size=1000):
        self.conns = connections                      # one DB-API connection per ticket server
        self.batch_size = batch_size
        self.buffer = deque()
        self.lock = threading.Lock()
        self.turn = itertools.cycle(range(len(connections)))

    def _refill(self):
        for _ in self.conns:                          # try each server at most once
            conn = self.conns[next(self.turn)]
            try:
                with conn.cursor() as cur:
                    # nextval is non-transactional, so IDs are never handed out twice
                    cur.execute(
                        "SELECT nextval('ticket') FROM generate_series(1, %s)",
                        (self.batch_size,),
                    )
                    self.buffer.extend(row[0] for row in cur.fetchall())
                conn.commit()
                return
            except Exception:
                conn.rollback()                       # fall through to the next server
        raise RuntimeError("all ticket servers are unavailable")

    def next_id(self) -> int:
        with self.lock:
            if not self.buffer:
                self._refill()
            return self.buffer.popleft()              # IDs from a crashed client are lost (gaps)
```

## Explain gaps after a ticket server restart

A worker reserves a block of ten IDs by advancing a durable counter. It publishes only three before crashing. The successor begins beyond the entire reserved block because it cannot prove which IDs escaped.

```python
reserved = range(100, 110)
published = list(reserved[:3])
next_id = reserved.stop
print(published, next_id, next_id - published[-1] - 1)
```

```text
[100, 101, 102] 110 7
```

## Common Interview Questions

- Compare ticket servers, Snowflake IDs, UUIDs, and ULIDs for generating unique IDs in a distributed system.
- What are the availability concerns with a centralized ticket server, and how would you mitigate them?
- Why is ID ordering important for database performance, and how do ticket servers provide it?
- How does batched ticket allocation work, and what tradeoffs does it introduce?
- Design an ID generation system for a social media platform that generates 100,000 IDs per second.

## Real-World Examples

- **Flickr's ticket servers:** Flickr's original implementation used two MySQL servers with staggered auto-increment values to generate unique photo IDs. This design ran reliably for years and inspired many similar implementations.
- **Twitter's Snowflake:** Twitter built Snowflake as a fully distributed alternative to ticket servers, generating 64-bit IDs that embed timestamp, datacenter ID, machine ID, and a sequence number. Snowflake was later open-sourced and influenced ID generation designs at many companies.
- **Instagram's ID generation:** Instagram combined the ticket server concept with timestamp-based ordering, generating IDs that embed a timestamp component (for ordering), a shard ID (for routing), and a sequence number (for uniqueness within the same millisecond).

## Review questions

**1. What do larger blocks buy?**

Fewer trips to the allocator at the cost of larger possible gaps.

**2. Does issuance order match commit order?**

No. A slow worker can commit an older ticket after a newer one.

## Useful Links

- [Flickr Engineering — Ticket Servers: Distributed Unique Primary Keys on the Cheap](https://code.flickr.net/2010/02/08/ticket-servers-distributed-unique-primary-keys-on-the-cheap/)
- [Wikipedia — Snowflake ID](https://en.wikipedia.org/wiki/Snowflake_ID)
- [PostgreSQL Documentation — Sequences](https://www.postgresql.org/docs/current/sql-createsequence.html)
- [Stripe — Designing Unique ID Generation at Scale](https://stripe.com/blog/engineering)
