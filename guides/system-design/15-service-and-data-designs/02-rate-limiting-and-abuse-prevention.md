# Rate Limiting and Abuse Prevention (PostgreSQL)

> **TLDR:** This design builds a rate limiting and abuse prevention service backed by PostgreSQL, providing durable, transactionally consistent counters for APIs that need reliable request throttling without introducing an additional data store like Redis.

## Description

- Rate limiting is a critical defense mechanism for any API exposed to the internet. It protects backend services from being overwhelmed by traffic spikes, prevents individual users from consuming disproportionate resources, and blocks automated abuse patterns like credential stuffing, scraping, and spam.
- While Redis is the most common backing store for rate limiters due to its speed, a PostgreSQL-backed design is a pragmatic choice for moderate-scale services that want to avoid introducing an additional infrastructure dependency.
- PostgreSQL-backed rate limiting offers several advantages: transactional consistency (the counter update and the limit check are atomic within a database transaction), durability (counters survive restarts), and integration with existing relational data (user tiers, configuration tables, and abuse records can all live in the same database with foreign key integrity).
- The main tradeoff is latency -- a PostgreSQL round-trip is slower than a Redis command -- which makes this approach suitable for services handling thousands to tens of thousands of requests per second rather than millions.
- The token bucket algorithm adapts naturally to SQL. Each rate limit key (user, IP, API key) has a row with columns for remaining tokens and the last refill timestamp.
- On each request, the application calculates how many tokens should have been added since the last refill, adds them (up to the bucket capacity), then decrements by one. If the remaining tokens are zero, the request is rejected. This entire operation can be performed in a single UPDATE statement with a RETURNING clause, making it both atomic and efficient.
- Beyond simple rate counting, abuse prevention involves pattern detection. Credential stuffing shows up as many failed login attempts from diverse IPs against diverse accounts. Scraping appears as high read volume with low engagement metrics. API abuse manifests as unusual call patterns or parameter distributions.
- These signals can be tracked in PostgreSQL tables and evaluated by background jobs or trigger-based rules, escalating from soft warnings to temporary blocks to permanent bans.

## Types / Categories

- **Token Bucket**: Refills tokens at a constant rate up to a maximum capacity; allows controlled bursts while enforcing an average rate.
- **Sliding Window Counter**: Counts requests in a rolling time window using PostgreSQL timestamp queries; no burst-at-boundary problem.
- **Fixed Window Counter**: Simplest implementation with a counter that resets at fixed intervals; vulnerable to boundary bursts but easy to implement.
- **Leaky Bucket**: Processes requests at a fixed rate with a queue for excess; smooths traffic completely but adds latency.
- **Adaptive Rate Limiting**: Dynamically adjusts limits based on system load, user behavior, or abuse signals; requires more complex logic.

## Key Concepts

- **Token bucket in SQL**: Storing a bucket per key (user, IP, API key) with columns for remaining tokens and last-refill timestamp; on each request, calculate tokens to add based on elapsed time, then decrement. The entire operation can be a single atomic SQL statement: `UPDATE rate_limits SET tokens = LEAST(max_tokens, tokens + (EXTRACT(EPOCH FROM now() - last_refill) * refill_rate)) - 1, last_refill = now() WHERE key = $1 AND tokens > 0 RETURNING tokens`.

- **Sliding window with PostgreSQL**: Using a table of request timestamps and a query with `WHERE created_at > now() - interval '1 minute'` to count recent requests per key. This approach is perfectly accurate but requires periodic cleanup of old rows. For moderate-scale systems, a partial index on recent timestamps keeps queries fast.

- **Row-level locking**: Using `SELECT ... FOR UPDATE` or advisory locks to prevent race conditions when multiple concurrent requests update the same counter. Advisory locks are lighter-weight and do not hold row locks for the duration of the transaction, making them preferable for high-concurrency scenarios. `SELECT ... FOR UPDATE SKIP LOCKED` can be used to avoid blocking when contention is acceptable.

- **Tiered limits**: Different rate limits for different user tiers (free, paid, enterprise) stored in a configuration table and joined at check time. The rate limit check joins the user's tier with the configuration table to determine the applicable limit, allowing changes to tier limits without code deployment. This pattern also supports per-endpoint limits by including the endpoint in the join.

- **Abuse signals**: Beyond simple rate counts, tracking patterns like credential stuffing (many failed logins) or scraping (high read volume with low session duration) for escalation. Abuse detection queries can run as background jobs analyzing recent request patterns, flagging accounts that match known abuse profiles. These signals feed into the penalty system for escalated enforcement.

- **Penalty and backoff**: Escalating responses from soft warnings (Retry-After headers) to temporary blocks to permanent bans, stored as state transitions in the database. Each penalty level has a duration and escalation condition. The state machine is stored in PostgreSQL, making it durable and auditable. Appealed bans can be reversed by updating the state.

## Diagram

A request either consumes a token in one atomic UPDATE or is rejected, and repeated rejections escalate through penalty states.

```mermaid
flowchart TD
    R["Incoming request"] --> K["Resolve key and tier limits"]
    K --> U["UPDATE rate_limits: refill then take 1 token"]
    U --> T{"Row returned?"}
    T -->|"yes"| OK["Forward to API"]
    T -->|"no"| D["429 with Retry-After"]
    D --> V["Record violation in abuse_events"]
    V --> P{"Violations in last hour"}
    P -->|"fewer than 10"| W["State: warned"]
    P -->|"10 to 50"| TB["State: temp_blocked"]
    P -->|"more than 50"| PB["State: banned"]
    TB -->|"block expires"| W
```

## Sample Code

A token bucket stored per key in PostgreSQL, where refill, check and decrement happen in a single atomic UPDATE.

```sql
CREATE TABLE tiers (
    tier        TEXT PRIMARY KEY,
    capacity    INT NOT NULL,                  -- max burst size
    refill_rate DOUBLE PRECISION NOT NULL      -- tokens added per second
);

CREATE TABLE rate_limits (
    key         TEXT PRIMARY KEY,              -- user id, IP or API key
    tier        TEXT NOT NULL REFERENCES tiers(tier),
    tokens      DOUBLE PRECISION NOT NULL,
    last_refill TIMESTAMPTZ NOT NULL DEFAULT now()
);

INSERT INTO tiers VALUES ('free', 60, 1.0), ('paid', 600, 10.0);

-- Create the bucket full on first sight of a key.
INSERT INTO rate_limits (key, tier, tokens)
SELECT $1, 'free', capacity FROM tiers WHERE tier = 'free'
ON CONFLICT (key) DO NOTHING;

-- Check: zero rows returned means "reject with 429".
-- The UPDATE takes the row lock, so concurrent requests for one key serialize.
UPDATE rate_limits r
SET tokens = LEAST(t.capacity, r.tokens + EXTRACT(EPOCH FROM now() - r.last_refill) * t.refill_rate) - 1,
    last_refill = now()
FROM tiers t
WHERE r.key = $1
  AND t.tier = r.tier
  AND LEAST(t.capacity, r.tokens + EXTRACT(EPOCH FROM now() - r.last_refill) * t.refill_rate) >= 1
RETURNING r.tokens;
```

## Common Interview Questions

- How would you implement a rate limiter using PostgreSQL that can handle 10,000 requests per second?
- What are the advantages of a PostgreSQL-backed rate limiter over a Redis-backed one? When would you choose each?
- How do you handle race conditions in a token bucket implementation with concurrent requests?
- Design an abuse detection system that escalates from rate limiting to temporary bans to permanent bans.
- How would you implement different rate limits for different API endpoints and user tiers?

## Real-World Examples

- **Stripe**: Uses a sophisticated rate limiting system that combines per-API-key limits with endpoint-specific limits, backed by durable storage for consistency in financial operations.
- **Cloudflare**: Built a globally distributed rate limiting system that processes millions of checks per second, documented in their engineering blog about counting unique things at scale.
- **GitHub**: Implements tiered rate limiting for their API, with different limits for unauthenticated requests, authenticated users, and GitHub Apps, using PostgreSQL for durable state.

## Useful Links

- [Stripe -- Rate Limiters (Engineering Blog)](https://stripe.com/blog/rate-limiters)
- [Cloudflare -- How We Built Rate Limiting](https://blog.cloudflare.com/counting-things-a-lot-of-different-things/)
- [PostgreSQL Documentation -- Advisory Locks](https://www.postgresql.org/docs/current/explicit-locking.html#ADVISORY-LOCKS)
- [IETF RFC 6585 -- 429 Too Many Requests](https://datatracker.ietf.org/doc/html/rfc6585#section-4)
- [Wikipedia -- Rate limiting](https://en.wikipedia.org/wiki/Rate_limiting)
