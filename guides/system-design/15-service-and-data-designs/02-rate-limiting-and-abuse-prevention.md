# Rate Limiting and Abuse Prevention (PostgreSQL)

> **TLDR:** A PostgreSQL-backed rate limiter keeps one token-bucket row per key and refills, checks and decrements it in a single atomic statement, giving durable, transactionally consistent throttling for moderate traffic without adding Redis, while a separate signals pipeline escalates abusers from warnings to blocks.

## Why rate limit, and why in PostgreSQL

Rate limiting protects a service from three different problems that are easy to conflate:

- **Overload protection**: a traffic spike (or a buggy client in a retry loop) should not take down the backend for everyone.
- **Fair use**: one tenant should not consume capacity that belongs to others; paid tiers buy higher limits.
- **Abuse**: credential stuffing, scraping, spam and enumeration are deliberate, adaptive and often spread across many IPs.

The first two are mostly solved by counting requests per key. The third needs pattern detection and escalation on top, because a determined attacker stays just under any single static limit.

Redis is the usual backing store because a counter update is a sub-millisecond in-memory operation. A PostgreSQL design is a reasonable choice when you already run PostgreSQL, traffic is moderate (hundreds to low thousands of checks per second per instance is a comfortable range, depending heavily on hardware and contention), and you value:

- **Atomicity**: the check and the decrement are one statement, so there is no read-then-write race.
- **Durability and auditability**: penalties, bans and appeals live in the same database as users and tiers, with foreign keys and history.
- **One fewer system to operate.**

The cost is that every check is a write: it generates WAL, creates a new row version under MVCC and needs vacuum. That write amplification, not query complexity, is what caps a PostgreSQL limiter. For where to put the limiter and how to pick keys, see [Rate Limiter Placement and Keys](../14-reliability-and-operations/11-rate-limiter-placement-and-keys.md); for a Redis sliding window, see [Sliding Window Rate Limiter](../14-reliability-and-operations/12-sliding-window-rate-limiter.md).

## Algorithms and trade-offs

| Algorithm | State per key | Bursts | Accuracy | Notes |
| --- | --- | --- | --- | --- |
| Fixed window counter | 1 counter per window | Up to 2x the limit across a window boundary | Coarse | Simplest; good for daily quotas |
| Sliding window log | 1 row per request | None beyond the limit | Exact | Memory and cleanup grow with traffic |
| Sliding window counter | 2 counters | Smoothed | Approximate | Weighted blend of current and previous window |
| Token bucket | tokens + last refill time | Up to capacity, then steady rate | Exact for its model | Most common for APIs |
| Leaky bucket (queue) | queue + drain rate | None, output is smooth | Exact | Adds queueing latency; good for outbound calls to a fragile dependency |

### Token bucket mechanics

A bucket has a `capacity` (maximum burst) and a `refill_rate` (tokens per second, the sustained rate). You do not need a timer to add tokens: store the token count and the time it was last computed, and on each request compute lazily:

```text
tokens = min(capacity, tokens + (now - last_refill) * refill_rate)
if tokens >= 1: allow, tokens -= 1
else:           reject, retry_after = (1 - tokens) / refill_rate
```

This is why token buckets map so well to a single database row: the whole algorithm is a pure function of two stored columns and the current time.

### Sliding window counter mechanics

Keep counts for the current and previous fixed windows and estimate the rolling count by weighting the previous window by how much of it still overlaps the rolling window:

```text
estimate = prev_count * (1 - elapsed_in_current / window) + curr_count
```

It assumes requests in the previous window were evenly spread, which is usually good enough and avoids storing every timestamp.

### Worked example: simulating both in Python

```python
from dataclasses import dataclass

@dataclass
class TokenBucket:
    capacity: float
    refill_rate: float          # tokens per second
    tokens: float
    last: float                 # timestamp of last refill, seconds

    def allow(self, now: float) -> tuple[bool, float]:
        """Return (allowed, retry_after_seconds)."""
        self.tokens = min(self.capacity, self.tokens + (now - self.last) * self.refill_rate)
        self.last = now
        if self.tokens >= 1:
            self.tokens -= 1
            return True, 0.0
        return False, (1 - self.tokens) / self.refill_rate

def sliding_window_estimate(prev_count: int, curr_count: int, elapsed: float, window: float) -> float:
    """Approximate count in the last `window` seconds from two fixed windows."""
    return prev_count * (1 - elapsed / window) + curr_count

bucket = TokenBucket(capacity=3, refill_rate=1.0, tokens=3, last=0.0)
for t in (0.0, 0.1, 0.2, 0.3, 0.8, 1.5, 5.0):
    ok, wait = bucket.allow(t)
    print(f"t={t:>3}  allowed={ok!s:<5}  tokens_left={bucket.tokens:.2f}  retry_after={wait:.2f}")

# 80 requests last minute, 30 so far this minute, 15 s into the current minute.
print(sliding_window_estimate(80, 30, elapsed=15, window=60))
```

```text
t=0.0  allowed=True   tokens_left=2.00  retry_after=0.00
t=0.1  allowed=True   tokens_left=1.10  retry_after=0.00
t=0.2  allowed=True   tokens_left=0.20  retry_after=0.00
t=0.3  allowed=False  tokens_left=0.30  retry_after=0.70
t=0.8  allowed=False  tokens_left=0.80  retry_after=0.20
t=1.5  allowed=True   tokens_left=0.50  retry_after=0.00
t=5.0  allowed=True   tokens_left=2.00  retry_after=0.00
90.0
```

The burst of three is allowed immediately, the fourth request is rejected with a precise `Retry-After`, and after an idle period the bucket refills only up to capacity.

## Token bucket in PostgreSQL

### Schema

```sql
CREATE TABLE tiers (
    tier        TEXT PRIMARY KEY,
    capacity    INT NOT NULL,                  -- max burst size
    refill_rate DOUBLE PRECISION NOT NULL      -- tokens added per second
);

INSERT INTO tiers VALUES ('free', 60, 1.0), ('paid', 600, 10.0);

-- UNLOGGED: no WAL, much cheaper writes; the table is emptied after a crash,
-- which for rate-limit state just means every bucket starts full again.
CREATE UNLOGGED TABLE rate_limits (
    key         TEXT PRIMARY KEY,              -- e.g. 'user:42', 'ip:203.0.113.7', 'key:abc'
    capacity    INT NOT NULL,                  -- copied from the tier: no join on the hot path
    refill_rate DOUBLE PRECISION NOT NULL,
    tokens      DOUBLE PRECISION NOT NULL,
    last_refill TIMESTAMPTZ NOT NULL
) WITH (fillfactor = 70);                      -- leave room on pages for HOT updates
```

Two physical-design choices matter more than the SQL:

- **UNLOGGED** skips WAL, which removes most of the write cost. The trade-off is that the table is truncated after a crash and is not replicated to standbys. For buckets that refill within seconds that is usually acceptable; keep penalties and bans in normal logged tables.
- **fillfactor** below 100 leaves free space on each page. Because the updated columns (`tokens`, `last_refill`) are not indexed, PostgreSQL can perform heap-only tuple (HOT) updates that write the new row version on the same page without touching the primary key index, which keeps bloat and vacuum cost down.

### One round trip: upsert, refill, check, decrement

```sql
-- $1 = key, $2 = capacity, $3 = refill_rate (from the cached tier config).
-- One row returned = allowed (tokens left); zero rows = reject with 429.
INSERT INTO rate_limits AS r (key, capacity, refill_rate, tokens, last_refill)
VALUES ($1, $2, $3, $2 - 1, now())                 -- first request: full bucket minus one
ON CONFLICT (key) DO UPDATE
SET tokens = LEAST(r.capacity,
                   r.tokens + EXTRACT(EPOCH FROM now() - r.last_refill) * r.refill_rate) - 1,
    last_refill = now()
WHERE LEAST(r.capacity,
            r.tokens + EXTRACT(EPOCH FROM now() - r.last_refill) * r.refill_rate) >= 1
RETURNING r.tokens;
```

Why this is correct under concurrency:

- The conflicting row is locked for the update, so concurrent requests for the same key serialize on that row. Under READ COMMITTED, a waiting statement re-reads the latest committed version before evaluating its `WHERE`, so two requests cannot both spend the last token.
- When the `WHERE` is false the row is neither updated nor returned, and `last_refill` stays put, so the partial token keeps accumulating correctly.
- `now()` is the transaction start time. That is fine for a single autocommit statement; if you run the check inside a longer transaction, use `clock_timestamp()` or the elapsed time will be wrong.

A common mistake is the shorter form `... SET tokens = tokens - 1 WHERE key = $1 AND tokens > 0`: it checks the stored token count before refilling, so an idle bucket that should have refilled is rejected, and `tokens > 0` lets a bucket holding 0.3 tokens go negative.

To compute `Retry-After` on a reject, read the row (no lock needed) and compute `(1 - refilled_tokens) / refill_rate` in the application, or simply return the refill interval `1 / refill_rate` rounded up.

### Fixed window counter in SQL

For coarse quotas ("10,000 calls per day"), a counter keyed by window start is simpler and needs no floating point:

```sql
CREATE UNLOGGED TABLE window_counts (
    key          TEXT NOT NULL,
    window_start TIMESTAMPTZ NOT NULL,
    count        INT NOT NULL,
    PRIMARY KEY (key, window_start)
);

INSERT INTO window_counts (key, window_start, count)
VALUES ($1, date_trunc('minute', now()), 1)
ON CONFLICT (key, window_start) DO UPDATE SET count = window_counts.count + 1
RETURNING count;       -- application rejects if count > limit
```

Old windows are deleted by a periodic job (or the table is partitioned by time and old partitions dropped).

### Hot keys and limits of this design

Because each key is one row, a single very hot key (a big tenant, or an attacker hammering one IP) serializes on one row lock. Mitigations:

- Shard the bucket: split one logical bucket into N rows (`key:0..N-1`), each with capacity/N and rate/N, and pick a shard at random per request. Accuracy drops slightly, contention drops N-fold.
- Do a cheap local pre-check in the application (an in-memory bucket per instance with a fraction of the limit) and only consult the database when the local bucket allows.
- When load exceeds what one primary can absorb, move counters to Redis and keep PostgreSQL for configuration, penalties and audit.

### Fail open or fail closed

If the database is slow or down, the limiter must decide. Fail open (allow) for general API traffic so a limiter outage does not become a full outage; fail closed (deny) for sensitive endpoints such as login, password reset or payments, where abuse is costlier than a brief denial. Always put a tight timeout on the limiter query.

## Abuse prevention

### Signals beyond request counts

| Abuse | What it looks like | Useful key |
| --- | --- | --- |
| Credential stuffing | Many failed logins, many distinct usernames, many IPs, low success rate | IP, ASN, device fingerprint, target account |
| Password spraying | A few common passwords tried against many accounts | Target account, password hash bucket |
| Scraping | High read volume, deep pagination, no static asset loads | API key, session, IP range |
| Signup / spam | Bursts of new accounts sharing traits | Email domain, IP range, device |

Attackers rotate IPs, so per-IP limits alone are weak. Combine dimensions: limit per account (protects the victim), per IP (slows a single source), and globally per endpoint (caps total damage).

### Detection query

```sql
CREATE TABLE login_attempts (
    id       BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    ip       INET NOT NULL,
    username TEXT NOT NULL,
    success  BOOLEAN NOT NULL,
    ts       TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX login_attempts_ts_idx ON login_attempts (ts);

-- IPs that failed against many different accounts in the last 10 minutes.
SELECT ip,
       count(*)                 AS failures,
       count(DISTINCT username) AS accounts_targeted
FROM login_attempts
WHERE NOT success
  AND ts > now() - interval '10 minutes'
GROUP BY ip
HAVING count(DISTINCT username) >= 20
ORDER BY accounts_targeted DESC;
```

Run detection asynchronously (a scheduled job or a stream consumer) so it never sits on the request path; it writes its verdicts into a penalties table that the request path reads.

### Penalty escalation

```sql
CREATE TYPE penalty_state AS ENUM ('warned', 'temp_blocked', 'banned');

CREATE TABLE penalties (
    key        TEXT PRIMARY KEY,
    state      penalty_state NOT NULL,
    reason     TEXT NOT NULL,
    until      TIMESTAMPTZ,                      -- NULL for permanent bans
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Request path: is this key currently blocked?
SELECT state, until FROM penalties
WHERE key = $1
  AND state IN ('temp_blocked', 'banned')
  AND (until IS NULL OR until > now());
```

Escalation should be gradual and reversible: a `Retry-After` header first, then CAPTCHA or step-up authentication, then a time-boxed block with exponential growth on repeat, then a ban with human review. Keep every transition in an audit table so appeals can be handled and false positives measured.

## Diagram

A request either consumes a token in one atomic statement or is rejected, and repeated rejections escalate through penalty states.

```mermaid
flowchart TD
    R["Incoming request"] --> PB0{"Active penalty for key?"}
    PB0 -->|"yes"| X["403 or 429"]
    PB0 -->|"no"| K["Resolve key and tier limits"]
    K --> U["Upsert rate_limits: refill then take 1 token"]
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

## Responses and client behaviour

- Return **429 Too Many Requests** (RFC 6585) with a `Retry-After` header in seconds.
- Many APIs also return remaining-quota headers (e.g. `X-RateLimit-Limit`, `X-RateLimit-Remaining`, `X-RateLimit-Reset`); an IETF draft standardises `RateLimit` header fields. Pick one convention and document it.
- Well-behaved clients should back off with jitter on 429; your SDKs should do this by default so your own clients do not cause retry storms.

## Real-World Examples

- **Stripe**: Its engineering blog describes layered limiters: a per-user request rate limiter, a concurrent-request limiter, and load shedders that protect critical traffic, implemented with token buckets in Redis.
- **Cloudflare**: Described counting request rates across a global edge network with approximate sliding-window counters, trading exactness for memory and speed.
- **GitHub**: Its REST API documents tiered limits that differ for unauthenticated requests, authenticated users and GitHub Apps, and exposes remaining quota in response headers.

## Review questions

**1. Why is the token bucket the default choice for API rate limiting?**
It enforces a sustained average rate while permitting short bursts up to a configurable capacity, which matches how real clients behave (page loads fire several calls at once). Its state is just two numbers per key and refill is computed lazily from elapsed time, so it needs no timers and fits in one row or one Redis hash.

**2. What is the boundary problem with fixed windows?**
A client can send the full limit at the end of one window and the full limit again at the start of the next, so within a short span it gets up to twice the limit. Sliding window logs remove this exactly; sliding window counters remove most of it approximately.

**3. How does the single-statement upsert avoid race conditions?**
The conflicting row is locked for the duration of the update, so concurrent requests for the same key serialize. Under READ COMMITTED a blocked statement re-evaluates its `WHERE` against the newly committed row version, so only requests that still find at least one token succeed. There is no separate read, so no read-then-write window exists.

**4. What is wrong with `UPDATE ... SET tokens = tokens - 1 WHERE key = $1 AND tokens > 0`?**
It tests the stale stored token count before any refill, so a bucket that should have refilled while idle is wrongly rejected, and `tokens > 0` allows a fractional balance such as 0.3 to be spent and go negative. Refill first, then compare the refilled value against 1.

**5. Why make the `rate_limits` table UNLOGGED, and what do you lose?**
Every check is a write; skipping WAL removes most of that write cost and replication traffic. You lose crash safety (the table is emptied after a crash) and the table does not exist on physical replicas. For short-lived buckets, resetting to full after a crash is acceptable. Penalties and bans must stay in logged tables.

**6. When would you move from PostgreSQL to Redis for counters?**
When check volume or hot-key contention makes the per-check write cost (WAL, MVCC versions, vacuum, row locks) dominate primary load, or when you need sub-millisecond checks across many app instances. Keep PostgreSQL for tier configuration, penalties and audit history.

**7. Should a rate limiter fail open or fail closed when its store is unavailable?**
It depends on the endpoint. Fail open for general traffic so a limiter outage does not cause a full outage; fail closed for high-risk endpoints (login, password reset, payments) where unthrottled abuse is worse than brief unavailability. In both cases use a short timeout so a slow store does not add latency to every request.

**8. Why are per-IP limits insufficient against credential stuffing?**
Attackers distribute attempts across large pools of residential proxies, so each IP stays under the limit. Effective defences combine per-account limits, global failure-rate monitoring, distinct-username-per-source detection, breached-password checks and step-up challenges such as CAPTCHA or MFA.

**9. How would you handle one extremely hot key in a row-per-key design?**
Split the logical bucket into several physical rows, each with a proportional share of capacity and rate, and choose one at random per request; or pre-filter with a local in-memory bucket per app instance. Both reduce contention on a single row lock at the cost of some accuracy.

## Useful Links

- [Stripe -- Scaling your API with rate limiters](https://stripe.com/blog/rate-limiters)
- [Cloudflare -- How we built rate limiting capable of scaling to millions of domains](https://blog.cloudflare.com/counting-things-a-lot-of-different-things/)
- [PostgreSQL Documentation -- INSERT ... ON CONFLICT](https://www.postgresql.org/docs/current/sql-insert.html)
- [PostgreSQL Documentation -- Explicit Locking and Advisory Locks](https://www.postgresql.org/docs/current/explicit-locking.html#ADVISORY-LOCKS)
- [IETF RFC 6585 -- 429 Too Many Requests](https://datatracker.ietf.org/doc/html/rfc6585#section-4)
- [Wikipedia -- Token bucket](https://en.wikipedia.org/wiki/Token_bucket)
