# A URL Shortener, One Machine (PostgreSQL)

> **TLDR:** A single-machine URL shortener maps short codes to long URLs in one PostgreSQL table, and getting it right means choosing a code-generation scheme, an index that makes redirects a single point lookup, and the correct HTTP redirect semantics before any scaling is introduced.

## Why start on one machine

The URL shortener is the "hello world" of system design interviews. On the surface it is trivial: take a long URL, return a short code, redirect when the code is visited. Underneath it touches ID generation, encoding, schema and index design, read/write asymmetry, HTTP caching semantics and abuse.

Starting with one machine is deliberate. A single PostgreSQL instance on modest hardware can serve many thousands of indexed point lookups per second, which covers far more traffic than most shorteners ever see. Designing the single-node version first forces you to get correctness right (uniqueness, status codes, expiry) and gives you a baseline to argue from when the interviewer asks "what breaks first at 100x?" The scaled version is in [A URL Shortener at Scale](03-url-shortener-at-scale.md).

**Commonly asked at:** Amazon, Google, Microsoft

## Requirements and estimates

### Functional requirements

- `POST /shorten` with a long URL (and an optional custom alias and expiry) returns a short URL.
- `GET /{code}` redirects to the long URL, or returns 404 (never existed) / 410 (expired or removed).
- Optional: click counts per link.

### Non-functional requirements

- Redirects are the hot path: low latency and high availability matter far more than for creation.
- Codes must be unique forever (or until explicitly reclaimed); a code must never silently point at a different URL.
- Codes should be short, URL-safe and ideally not trivially enumerable.

### Back-of-envelope sizing

Use round numbers and show the reasoning rather than precise figures:

| Quantity | Assumption | Result |
| --- | --- | --- |
| New links | 1 million per day | about 12 writes/sec on average |
| Read:write ratio | 100:1 | about 1,200 redirects/sec average, a few times that at peak |
| Row size | ~500 bytes including index overhead | ~0.5 GB per day, ~180 GB per year |
| Code space | base-62, 7 characters | 62^7, about 3.5 trillion codes |

Every number here fits comfortably on one PostgreSQL node with the working set of hot links in memory. That is the point of the exercise: the first bottleneck is usually not storage, it is the read rate on viral links and the operational need for redundancy.

## API design

```http
POST /api/v1/links
Content-Type: application/json

{"long_url": "https://example.com/some/very/long/path?x=1", "alias": "launch", "expires_at": "2027-06-30T00:00:00Z"}
```

```http
HTTP/1.1 201 Created
Content-Type: application/json

{"code": "launch", "short_url": "https://sho.rt/launch"}
```

```http
GET /launch HTTP/1.1
Host: sho.rt

HTTP/1.1 302 Found
Location: https://example.com/some/very/long/path?x=1
Cache-Control: private, max-age=0
```

Design notes:

- Validate the long URL on write: scheme allowlist (`http`, `https`), maximum length, and optionally a check against a malware/phishing blocklist. Open redirectors are a well-known abuse vector.
- Return 409 Conflict if a requested alias is taken, rather than silently assigning a different code.
- Make creation idempotent for clients that retry by accepting an `Idempotency-Key` header (see [Retries, Timeouts and Idempotency](../02-apis-services-and-protocols/09-retries-timeouts-and-idempotency.md)).

## Generating short codes

There are three common families. The choice is the core of the interview.

| Approach | How it works | Pros | Cons |
| --- | --- | --- | --- |
| Sequence + base-62 | `nextval()` gives a unique integer, encode it | No collisions, shortest possible codes, trivially reversible | Codes are sequential and guessable; needs one counter |
| Random code | Generate 7 random base-62 chars, insert, retry on unique violation | Unguessable, no coordination | Collision retries grow as the space fills; needs the unique index anyway |
| Hash of URL | First N chars of e.g. SHA-256(long_url) in base-62 | Same URL yields same code (natural dedup) | Truncation collisions must be handled; cannot give two users separate codes for one URL |

### Why base-62

Base-62 uses `0-9`, `a-z` and `A-Z`, all of which are safe in a URL path without percent-encoding. Standard base-64 adds `+` and `/`, which have meaning in URLs; URL-safe base-64 uses `-` and `_`, which is fine technically but those characters are easy to mistype or lose when a link is copied from text. Each base-62 character carries log2(62), about 5.95 bits, so 6 characters cover about 56.8 billion values and 7 characters about 3.5 trillion.

### The enumeration problem

Sequential codes leak information: anyone can walk `.../1`, `.../2`, `.../3` and harvest every link, and competitors can read your creation rate from the codes. If links can be private (e.g. shared documents), this matters. Two mitigations:

1. Scramble the integer with a bijection before encoding, e.g. multiply by an odd constant modulo 2^k, or use a small Feistel network. Uniqueness is preserved because the mapping is one-to-one. This is obfuscation, not security.
2. Use random codes for anything sensitive, and never treat a short code as an access token.

### Worked example: base-62 encode, decode and scramble

```python
ALPHABET = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"
BASE = len(ALPHABET)
INDEX = {c: i for i, c in enumerate(ALPHABET)}

def encode(n: int) -> str:
    if n == 0:
        return ALPHABET[0]
    out = []
    while n:
        n, r = divmod(n, BASE)
        out.append(ALPHABET[r])          # least-significant digit first
    return "".join(reversed(out))

def decode(code: str) -> int:
    n = 0
    for c in code:
        n = n * BASE + INDEX[c]
    return n

# Bijective scramble so consecutive ids do not produce consecutive codes.
BITS = 40                                # 2^40 ids, about 1.1 trillion
MASK = (1 << BITS) - 1
MULT = 0x9E3779B97F & MASK | 1           # any odd constant is invertible mod 2^BITS
INV = pow(MULT, -1, 1 << BITS)           # modular inverse (Python 3.8+)

def scramble(n: int) -> int:
    return (n * MULT) & MASK

def unscramble(n: int) -> int:
    return (n * INV) & MASK

for i in (1, 2, 3, 1_000_000):
    print(i, encode(i), encode(scramble(i)), unscramble(scramble(i)) == i)
print(decode("4c92"))
```

```text
1 1 bXK5WDd True
2 2 4zjT9rU True
3 3 gx3Z657 True
1000000 4c92 j8F9QwE True
1000000
```

Scrambled codes vary in length up to 7 characters (2^40 is less than 62^7); left-pad with `0` if you want a fixed length.

## Schema and indexes

```sql
CREATE TABLE urls (
    id         BIGSERIAL PRIMARY KEY,
    short_code TEXT NOT NULL UNIQUE,           -- unique B-tree index serves redirects
    long_url   TEXT NOT NULL CHECK (length(long_url) <= 4096),
    url_hash   BYTEA NOT NULL,                 -- sha256(long_url), for optional dedup
    is_custom  BOOLEAN NOT NULL DEFAULT false,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    expires_at TIMESTAMPTZ                     -- NULL means never expires
);

-- Dedup lookups go through a fixed-size hash, not the raw URL.
CREATE INDEX urls_url_hash_idx ON urls (url_hash);
-- Lets the cleanup job find expired rows without scanning the whole table.
CREATE INDEX urls_expires_idx ON urls (expires_at) WHERE expires_at IS NOT NULL;
```

Why each choice:

- **Unique index on `short_code`.** The redirect is a single B-tree descent, O(log n), and with hot pages cached in shared buffers it rarely touches disk. The unique constraint is also the final arbiter of correctness for custom aliases and random codes: the database, not the application, guarantees no two rows share a code.
- **Hash column instead of indexing `long_url`.** A B-tree entry must fit in roughly a third of an 8 KB page, so indexing arbitrary long URLs eventually fails with an "index row size exceeds maximum" error, and long keys make the index large anyway. A 32-byte digest is compact and fixed-size.
- **Could you skip storing `short_code`?** For pure sequence codes, yes: decode the code back to the id and look up by primary key, saving an index. Custom aliases break this, which is why most designs keep the explicit column.
- **Partial index on `expires_at`.** Most links never expire; a partial index stays small and only covers the rows the cleanup job cares about.

## Write path in SQL

```sql
CREATE FUNCTION base62(n BIGINT) RETURNS TEXT AS $$
DECLARE
    alphabet CONSTANT TEXT := '0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ';
    code TEXT := '';
BEGIN
    IF n = 0 THEN RETURN '0'; END IF;
    WHILE n > 0 LOOP
        code := substr(alphabet, (n % 62)::int + 1, 1) || code;  -- prepend least-significant digit
        n := n / 62;
    END LOOP;
    RETURN code;
END $$ LANGUAGE plpgsql IMMUTABLE;

-- Generated code: draw the id first so the code is stored in the same INSERT.
WITH n AS (SELECT nextval('urls_id_seq') AS id)
INSERT INTO urls (id, short_code, long_url, url_hash)
SELECT id, base62(id), $1, sha256(convert_to($1, 'UTF8')) FROM n
RETURNING short_code;

-- Custom alias: zero rows returned means the alias is taken (respond 409).
INSERT INTO urls (short_code, long_url, url_hash, is_custom)
VALUES ($1, $2, sha256(convert_to($2, 'UTF8')), true)
ON CONFLICT (short_code) DO NOTHING
RETURNING short_code;
```

Doing the insert as one statement avoids the common two-step mistake (INSERT, read back the id, then UPDATE the code), which doubles the writes and leaves a window where a row exists without a code. Note that sequences are not transactional: a rolled-back insert burns its id, so gaps in ids are normal and harmless.

### Custom aliases share the namespace

A subtle bug: if a user reserves the alias `4c92` and the sequence later reaches 1,000,000, the generated insert collides with the alias and fails. Options:

- Give custom aliases a disjoint format, e.g. require a `-` or a minimum length longer than generated codes ever reach, or route them under a different path (`/c/launch`).
- Or treat a unique violation on a generated code as "skip this id and draw another" (retry with a new `nextval`).

Also reject reserved words (`api`, `admin`, `login`, `static`) and apply a profanity/brand filter to user-chosen aliases.

## Read path: redirects

```sql
-- The application maps zero rows to 404 and an expired row to 410.
SELECT long_url, expires_at
FROM urls
WHERE short_code = $1;
```

```python
from datetime import datetime, timezone
import psycopg

def redirect(conn: psycopg.Connection, code: str) -> tuple[int, dict[str, str]]:
    row = conn.execute(
        "SELECT long_url, expires_at FROM urls WHERE short_code = %s", (code,)
    ).fetchone()
    if row is None:
        return 404, {}
    long_url, expires_at = row
    if expires_at is not None and expires_at <= datetime.now(timezone.utc):
        return 410, {}
    return 302, {"Location": long_url, "Cache-Control": "private, max-age=0"}
```

A small in-process LRU cache in front of this query (keyed by code, bounded in size and with a short TTL) removes most database reads, because link popularity is heavily skewed. Keep the TTL short or explicitly invalidate on delete, otherwise a removed link keeps redirecting.

### 301 vs 302 (and 307/308)

| Status | Meaning | Browser behaviour | Use when |
| --- | --- | --- | --- |
| 301 Moved Permanently | Permanent | May be cached indefinitely; later clicks may never reach you | You do not need analytics and links never change |
| 302 Found | Temporary | Not cached by default; every click hits the shortener | You count clicks, support edits or expiry |
| 307 / 308 | Temporary / permanent, method preserved | Like 302/301 but must not change POST to GET | Rarely needed for shorteners, since redirects are GETs |

The trade-off is server load versus control. A 301 is cheaper because browsers stop asking, but you lose click analytics and the ability to retarget or expire a link for anyone who already cached it. Most commercial shorteners use 302 (or 301 with explicit cache headers) because analytics and link management are the product.

## Expiry, deletion and analytics

### Expiration

Check `expires_at` on the read path so expiry is exact, and clean up physically in the background. Delete in small batches to avoid long-running transactions, large WAL bursts and lock pile-ups:

```sql
DELETE FROM urls
WHERE id IN (
    SELECT id FROM urls
    WHERE expires_at < now()
    ORDER BY expires_at
    LIMIT 5000
);
```

Return 410 Gone for expired links: it tells clients and crawlers that the resource existed and was deliberately removed, unlike 404. Be cautious about reusing expired codes: old copies of the short link live forever in emails and documents, and pointing them at someone else's URL is a trust and security problem. Most services never recycle codes; the code space is large enough not to need it.

### Click counting without hot rows

The naive `UPDATE urls SET clicks = clicks + 1 WHERE short_code = $1` on every redirect is a trap. Each update takes a row lock (so a viral link serializes all its redirects) and, under MVCC, writes a new row version, causing table and index bloat. Better options on one machine:

- Append-only `clicks(code, ts, referrer, country)` table, aggregated later. Cheap inserts, no contention.
- Aggregate in application memory and flush `code -> count` deltas every few seconds with one upsert per code. Loses at most a few seconds of counts on crash.

See [Counting at Scale](../10-analytics-and-sketches/01-counting-at-scale.md) for the general pattern.

## Diagram

The create path turns a sequence value into a base-62 code, while the read-heavy redirect path hits the unique index and answers with a 302.

```mermaid
flowchart TD
    C["Client"] -->|"POST /shorten"| A["App server"]
    A --> S["nextval('urls_id_seq')"]
    S --> B["base62(id) = short_code"]
    B --> I["INSERT INTO urls"]
    I --> R1["Return short URL"]
    C2["Browser"] -->|"GET /aZ3k9"| A
    A --> L{"In-process cache hit?"}
    L -->|"yes"| RD["302 Location: long_url"]
    L -->|"no"| Q["SELECT via unique index on short_code"]
    Q --> E{"Row found and not expired?"}
    E -->|"yes"| RD
    E -->|"expired"| G["410 Gone"]
    E -->|"missing"| N["404 Not Found"]
```

## Common pitfalls

- Indexing the raw long URL (index row size limits, bloated index) instead of a hash.
- Updating a click counter column on every redirect (row-lock contention and MVCC bloat).
- Letting custom aliases and generated codes collide in one namespace.
- Using 301 and then discovering you cannot count clicks or expire links that browsers have cached.
- Treating short codes as secrets; sequential codes are enumerable.
- No URL validation, turning the service into an open redirector for phishing.

## Real-World Examples

- **Bitly**: One of the most widely used shorteners; its engineering talks describe growing from a simple core design into a distributed system as traffic grew.
- **TinyURL**: An early shortener that showed a simple mapping service can serve heavy traffic with caching.
- **git.io**: GitHub's former shortener for GitHub URLs, since retired, which is a reminder that link longevity is a product commitment, not just a technical one.

## Review questions

**1. Why is base-62 of a sequence id collision-free, and what does it cost you?**
The sequence never returns the same value twice and base-62 encoding is a bijection between non-negative integers and code strings, so distinct ids always yield distinct codes with no retries. The cost is that codes are sequential: they are enumerable, they leak creation volume, and they depend on a single counter, which becomes a coordination point when you scale out.

**2. How many links can 7 base-62 characters address, and how does that compare to random codes?**
62^7 is about 3.5 trillion. With sequential ids you can use the space almost fully. With random codes, collisions become likely long before the space fills (birthday effect: noticeable once you have used on the order of the square root of the space), so random schemes need a unique constraint and a retry loop, and often an extra character of headroom.

**3. Two users shorten the same long URL. Should they get the same code?**
It depends on the product. Sharing a code saves space and is natural with hash-based codes, but it couples the two users: per-user analytics, expiry, deletion and later edits all conflict. Most products give each request its own code and, if dedup is wanted, scope it per user using a `(user_id, url_hash)` lookup.

**4. Why not just put a B-tree index on `long_url` for dedup?**
B-tree entries must fit in about a third of a page, so very long URLs cause insert errors, and long keys make the index large and slow. Index a fixed-size digest such as SHA-256 of the URL instead and compare the full URL on a hash match.

**5. When would you choose 301 over 302?**
Choose 301 only when you do not need per-click analytics and the mapping will never change, because browsers and proxies may cache it indefinitely and stop contacting you. Choose 302 when you count clicks, support link edits, expiry or abuse takedowns. Analytics-driven shorteners use 302.

**6. Why is incrementing a `clicks` column on every redirect a bad idea in PostgreSQL?**
Each UPDATE locks the row, so concurrent redirects of a popular link serialize behind each other, and MVCC writes a new tuple version per update, bloating the table and requiring heavy vacuuming. Append click events or aggregate in memory and flush batched deltas instead.

**7. How can a custom alias break generated-code inserts, and how do you prevent it?**
If a user takes an alias that equals the base-62 encoding of a future sequence value, the generated insert will hit the unique constraint when the sequence gets there. Keep the namespaces disjoint (different length, a required character, or a different path) or retry generated inserts with a fresh id on a unique violation.

**8. What should happen when an expired code is requested, and should codes be recycled?**
Return 410 Gone, which signals intentional removal. Avoid recycling: old copies of the link persist in documents and emails, and silently redirecting them to a new owner's URL is a trust and phishing risk. The code space is large enough that recycling is rarely necessary.

**9. What is the first thing that breaks if traffic grows 100x, and what is your first fix?**
Typically the read rate on hot links and the lack of redundancy, not storage. First add a shared cache (e.g. Redis) and read replicas, plus a standby for failover; then address ID generation and sharding. This is covered in [A URL Shortener at Scale](03-url-shortener-at-scale.md).

## Useful Links

- [System Design Primer](https://github.com/donnemartin/system-design-primer)
- [PostgreSQL Documentation -- CREATE SEQUENCE](https://www.postgresql.org/docs/current/sql-createsequence.html)
- [PostgreSQL Documentation -- INSERT ... ON CONFLICT](https://www.postgresql.org/docs/current/sql-insert.html)
- [MDN -- HTTP redirections](https://developer.mozilla.org/en-US/docs/Web/HTTP/Redirections)
- [Wikipedia -- URL shortening](https://en.wikipedia.org/wiki/URL_shortening)
- [High Scalability -- Bitly: Lessons Learned Building a Distributed System](http://highscalability.com/blog/2014/7/14/bitly-lessons-learned-building-a-distributed-system-that-han.html)
