# A URL Shortener, One Machine (PostgreSQL)

> **TLDR:** A single-machine URL shortener maps short codes to long URLs using PostgreSQL, serving as a classic interview warm-up that tests understanding of base conversion, unique ID generation, and schema design before scaling concerns are introduced.

## Description

- The URL shortener is the "hello world" of system design interviews. It appears simple on the surface -- take a long URL, generate a short code, and redirect when that code is visited -- but it touches on several fundamental concepts: ID generation, encoding, database schema design, read/write ratio analysis, and HTTP semantics.
- Starting with a single-machine design forces the candidate to focus on correctness and efficiency before worrying about distributed systems.
- The core mechanism is straightforward: assign each URL a unique integer ID (using PostgreSQL's auto-incrementing sequence), convert that integer to a base-62 string (using characters a-z, A-Z, and 0-9), and use this short string as the URL code.
- Base-62 encoding produces compact, URL-safe strings -- a 6-character code can represent over 56 billion unique URLs. The mapping is stored in a simple PostgreSQL table with an index on the short code column for fast lookups.
- URL shorteners are overwhelmingly read-heavy. For every URL that is created, it may be redirected thousands or millions of times.
- The redirect lookup path must be optimized: a B-tree index on the short_code column ensures O(log n) lookups, and caching (even a simple in-process cache) can eliminate database hits for popular links. The write path is less performance-critical and can afford the overhead of an INSERT with a unique constraint check.
- The choice between HTTP 301 (permanent redirect) and 302 (temporary redirect) has significant implications. A 301 tells the browser to cache the redirect and never hit the shortener again -- great for server load but terrible for analytics tracking.
- A 302 forces the browser to visit the shortener on every click, enabling accurate click counting, geographic tracking, and referrer analysis. Most production URL shorteners use 302 for this reason.
- Custom aliases add complexity: when a user requests a specific short code (e.g., "my-brand"), the system must check for uniqueness before inserting. Collision handling, reserved words (e.g., "admin", "api"), and profanity filtering are real-world concerns that emerge even in this simple design.

**Commonly asked at:** Amazon, Google, Microsoft

## Key Concepts

- **Short code generation**: Converting an auto-incrementing integer primary key to a base-62 string (a-z, A-Z, 0-9) produces short, unique, URL-safe codes without collision. The conversion is deterministic and reversible -- given the code, you can recover the original integer, which enables efficient lookups by either the code or the ID. Base-62 is preferred over base-64 because it avoids URL-unsafe characters (+ and /).

- **Schema design**: A simple table with columns for the integer ID, the short code (unique index), the original URL, and a created-at timestamp. The short code column needs a unique B-tree index for fast redirect lookups. The original URL may also have an index if you want to prevent duplicate entries for the same URL (returning the existing short code instead of creating a new one).

- **Read vs. write ratio**: URL shorteners are overwhelmingly read-heavy; the redirect lookup must be fast, making an index on the short code critical. A typical ratio might be 100:1 reads to writes. This asymmetry informs every design decision -- the redirect path should be optimized for minimal latency, while the creation path can afford more overhead.

- **301 vs. 302 redirects**: A 301 (permanent) redirect lets browsers cache and skip the server; a 302 (temporary) allows analytics tracking on every click. The choice depends on the product requirements. If analytics (click counts, geographic distribution, referrer tracking) are a core feature, use 302. If minimizing server load is the priority, use 301.

- **Custom aliases**: Supporting user-chosen short codes requires a uniqueness check before insert and a fallback to generated codes on collision. Custom aliases should be validated against reserved words, filtered for inappropriate content, and constrained in length and character set. They compete for the same namespace as generated codes, so generated codes should use a different format (e.g., longer length) to avoid collisions.

- **Expiration**: Adding an optional TTL column and a background cleanup job to remove expired links and reclaim short codes. Expired links should return a 410 (Gone) status code rather than a 404, indicating that the resource existed but has been deliberately removed. The cleanup job should run during off-peak hours to minimize impact on production queries.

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

## Sample Code

A PostgreSQL schema with a base-62 encoder, an insert that derives the code from the sequence, and the redirect lookup.

```sql
CREATE TABLE urls (
    id         BIGSERIAL PRIMARY KEY,
    short_code TEXT NOT NULL UNIQUE,           -- unique B-tree index serves redirects
    long_url   TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    expires_at TIMESTAMPTZ                     -- NULL means never expires
);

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

-- Create: draw the id first so the code can be stored in the same INSERT.
WITH n AS (SELECT nextval('urls_id_seq') AS id)
INSERT INTO urls (id, short_code, long_url)
SELECT id, base62(id), $1 FROM n
RETURNING short_code;

-- Redirect: the application maps zero rows to 404 and an expired row to 410.
SELECT long_url, expires_at
FROM urls
WHERE short_code = $1;
```

## Common Interview Questions

- How would you generate a short URL code that is guaranteed to be unique without a central coordinator?
- What is the tradeoff between using base-62 encoding of an auto-incrementing ID versus using a random hash?
- How would you handle the case where two users submit the same long URL? Should they get the same short code?
- What HTTP status code would you use for the redirect, and why?
- How would you add analytics (click counting, geographic tracking) to this single-machine design?

## Real-World Examples

- **Bitly**: One of the most popular URL shortening services, handling billions of links and redirects. Their early architecture was a single-machine design similar to this before scaling to distributed systems.
- **TinyURL**: A pioneer of URL shortening, demonstrating that a simple service backed by a relational database can serve massive traffic with proper caching.
- **GitHub**: Uses short URLs (git.io, now deprecated) for repository links, implementing the same core pattern of ID-to-code mapping with PostgreSQL.

## Useful Links

- [System Design Primer -- Design a URL Shortener](https://github.com/donnemartin/system-design-primer)
- [PostgreSQL Documentation -- Sequences](https://www.postgresql.org/docs/current/sql-createsequence.html)
- [Wikipedia -- URL shortening](https://en.wikipedia.org/wiki/URL_shortening)
- [High Scalability -- How Bitly Lessons Learned Building a URL Shortener](http://highscalability.com/blog/2014/7/14/bitly-lessons-learned-building-a-distributed-system-that-han.html)
