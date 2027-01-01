# Keyset Pagination (PostgreSQL, with Code)

> **TLDR:** Keyset pagination (also called cursor-based or seek pagination) uses the last seen row's sort key to fetch the next page, avoiding the performance degradation of OFFSET/LIMIT on large datasets.

## Description

- OFFSET/LIMIT pagination tells the database to skip N rows and return the next M, but performance degrades linearly because the database must scan and discard all N skipped rows before returning results.
- On page 1,000 of a million-row table, the database scans 999,000 rows just to throw them away, and for tables with millions or billions of rows, deep pagination can take seconds or minutes.
- Keyset pagination eliminates this by using the sort key of the last item on the current page as a filter: "give me the first 20 rows where the sort key is greater than X."
- When the sort key columns are indexed, the database seeks directly to the correct position in O(log n) time and scans forward, making every page equally fast regardless of depth.
- The implementation requires a deterministic, unique sort order -- if two rows share the same timestamp, the cursor position is ambiguous.
- The standard solution is a compound sort key with the primary key as tiebreaker: `WHERE (created_at, id) > ($last_created_at, $last_id) ORDER BY created_at, id LIMIT 20`.
- PostgreSQL's row-value comparison syntax `(a, b) > (x, y)` is particularly elegant and uses a composite index on `(created_at, id)` efficiently.
- In API design, keyset cursors are typically encoded as opaque, base64-encoded strings to prevent cursor fabrication, allow format changes without breaking clients, and discourage interpretation as page numbers.
- The GraphQL Relay Connections API formalizes this pattern, and Slack, Stripe, and most modern APIs use some variant of this approach.
- Keyset pagination does not support random access (cannot jump to page 50), requires a stable sort order, and backward pagination adds implementation complexity, but it is overwhelmingly the right choice for paginating large datasets.

## When to Use / When to Avoid

- **Use when paginating large datasets (>10,000 rows):** Keyset pagination maintains constant-time performance regardless of page depth, making it essential for any endpoint that might need to traverse deep into a large collection. If your table has millions of rows and users or automated processes might reach page 1,000+, OFFSET will be unacceptably slow.
- **Use for infinite scroll and feed-style UIs:** Social media feeds, activity logs, and chat histories are natural fits for keyset pagination because users always scroll forward from where they left off, never jump to page 437. The "load more" pattern maps directly to "fetch the next N items after this cursor."
- **Use for API endpoints consumed by automated clients:** Bots, data pipelines, and synchronization processes that need to iterate through entire collections will hit deep offsets. Keyset pagination ensures these processes complete in predictable time regardless of collection size.
- **Avoid when random page access is required:** If users need to jump directly to page 50 or see a total page count, keyset pagination cannot satisfy this without additional infrastructure. Consider hybrid approaches: use OFFSET for the first N pages (where performance is acceptable) and switch to keyset for deep pagination.
- **Avoid when sort order changes frequently:** Each sort order requires a corresponding database index for keyset pagination to be efficient. If users can sort by any of 20 columns, maintaining 20 composite indexes may be impractical. In this case, OFFSET with a reasonable maximum (e.g., limit to the first 10,000 results) may be a better trade-off.
- **Avoid for small, bounded datasets:** If the total collection is guaranteed to be small (e.g., a user's list of saved addresses, capped at 100), OFFSET/LIMIT is simpler and performs fine. The added complexity of keyset pagination is not justified.

## Key Concepts

- **OFFSET/LIMIT problem:** The fundamental issue with OFFSET is that databases implement it by scanning and discarding rows from the beginning of the result set. `SELECT * FROM orders ORDER BY id LIMIT 20 OFFSET 100000` requires the database to read 100,020 rows, discard 100,000, and return 20. Even with an index on `id`, the database must traverse 100,000 index entries. This O(N) cost per page means total iteration cost is O(N^2) to page through an entire table, compared to O(N) for keyset pagination. Additionally, OFFSET is unstable: if rows are inserted or deleted between page requests, items can be skipped or duplicated.
- **Keyset cursor mechanics:** The keyset cursor encodes the exact position in the sorted result set where the last page ended. For a query `ORDER BY created_at DESC, id DESC`, the cursor contains the `created_at` and `id` values of the last returned row. The next page query uses `WHERE (created_at, id) < ($cursor_created_at, $cursor_id)` to start exactly after that row. The database's B-tree index on `(created_at, id)` enables it to seek directly to this position in O(log n) time, then scan forward for the page size. This makes every page request equally fast, regardless of depth.
- **Index requirement:** Keyset pagination's performance guarantee depends entirely on having an index that matches the sort order. Without an index, the database falls back to a full table scan with a sort, which is even slower than OFFSET for large tables. The index must cover the complete sort key -- for `ORDER BY created_at, id`, a composite index on `(created_at, id)` is required. A single-column index on `created_at` alone would still require a sort step for the `id` tiebreaker. In PostgreSQL, the `EXPLAIN ANALYZE` command should show an "Index Scan" or "Index Only Scan" for a properly optimized keyset query.
- **Opaque cursors in APIs:** Production APIs encode cursor values as opaque strings (typically base64-encoded JSON or binary) rather than exposing raw database values. For example, `{"created_at": "2024-01-15T10:30:00Z", "id": 12345}` becomes `eyJjcmVhdGVkX2F0IjoiMjAyNC0wMS...`. This prevents clients from constructing arbitrary cursors, allows the server to change the cursor format in future versions, and makes it clear to API consumers that cursors should be treated as opaque tokens passed between requests. The GraphQL Relay specification standardizes this pattern.
- **Limitations and workarounds:** Keyset pagination cannot directly support "jump to page N" because computing the cursor for page N requires knowing the last row of page N-1. Workarounds include: maintaining a separate page-boundary table for popular queries, using approximate OFFSET for random access with keyset for sequential access, or displaying a time-based navigation (e.g., "jump to January 2024") instead of page numbers. Backward pagination requires reversing the comparison and sort direction: `WHERE (created_at, id) > ($cursor_at, $cursor_id) ORDER BY created_at ASC, id ASC LIMIT 20`, then reversing the results client-side.
- **Consistency under concurrent writes:** Unlike OFFSET, which can skip or duplicate rows when data changes between page requests, keyset pagination provides a stable iteration: rows inserted after the current cursor position will appear on future pages, and rows deleted before the cursor have no effect. However, rows inserted before the cursor will be missed entirely. For use cases requiring a complete snapshot (e.g., data export), combine keyset pagination with a snapshot isolation transaction or a "created_before" timestamp filter.

## Diagram

Each page request carries the last seen sort key as a cursor, so the database seeks directly into the index instead of scanning and discarding OFFSET rows.

```mermaid
sequenceDiagram
    participant C as Client
    participant API as API
    participant DB as PostgreSQL with index on created_at and id
    C->>API: GET /posts?limit=20
    API->>DB: ORDER BY created_at DESC, id DESC LIMIT 21
    DB-->>API: 21 rows
    API-->>C: 20 rows + next_cursor (created_at, id of row 20)
    C->>API: GET /posts?limit=20&cursor=...
    API->>DB: WHERE (created_at, id) < (cursor) LIMIT 21
    Note over DB: Index seek, cost independent of page depth
    DB-->>API: 21 rows
    API-->>C: 20 rows + next_cursor
```

## Sample Code

This SQL and Python pair shows the supporting composite index and a keyset page query using a row-value comparison.

```sql
-- Composite index matching the ORDER BY; id breaks ties so the order is total
CREATE INDEX idx_posts_created_id ON posts (created_at DESC, id DESC);

-- Page 1
SELECT id, title, created_at
FROM posts
ORDER BY created_at DESC, id DESC
LIMIT 21;                      -- fetch limit + 1 to know if a next page exists

-- Next page: row-value comparison seeks straight into the index
SELECT id, title, created_at
FROM posts
WHERE (created_at, id) < ('2025-03-01 12:00:00+00', 98765)
ORDER BY created_at DESC, id DESC
LIMIT 21;
```

```python
import base64, json

def encode_cursor(row) -> str:
    # Opaque cursor so clients cannot depend on its internal structure
    payload = {"t": row["created_at"].isoformat(), "id": row["id"]}
    return base64.urlsafe_b64encode(json.dumps(payload).encode()).decode()

def decode_cursor(cursor: str) -> tuple[str, int]:
    p = json.loads(base64.urlsafe_b64decode(cursor))
    return p["t"], p["id"]
```

## Resume after a tied sort key

A page ends with the first of two records at time ten. A timestamp-only cursor skips its neighbor. Include a unique ID in both the ordering and the continuation predicate.

```python
rows = [(9, 2), (10, 3), (10, 7), (11, 1)]
last = rows[1]
print([r for r in rows if r[0] > last[0]])
print([r for r in rows if r > last])
```

```text
[(11, 1)]
[(10, 7), (11, 1)]
```

## Common Interview Questions

- **"Explain why OFFSET/LIMIT is slow for deep pages and how keyset pagination solves it."** OFFSET requires scanning and discarding N rows, making page N cost O(N). Keyset pagination uses a WHERE clause on indexed sort columns to seek directly to the starting point, making every page cost O(log N + page_size). For a table with 10 million rows, page 500,000 with OFFSET scans 10 million rows; with keyset pagination it performs an index seek and reads 20 rows. The total cost to iterate the entire table is O(N^2) with OFFSET vs O(N log N) with keyset.
- **"How would you implement cursor-based pagination for an API that returns results sorted by popularity score?"** Use a composite cursor of `(popularity_score, id)` with a descending sort. The cursor from the last item on each page is base64-encoded and returned to the client as an opaque `next_cursor` field. The query becomes `WHERE (popularity_score, id) < ($cursor_score, $cursor_id) ORDER BY popularity_score DESC, id DESC LIMIT 20`. The `id` tiebreaker is essential because multiple items can have the same popularity score. An index on `(popularity_score DESC, id DESC)` makes this efficient.
- **"A product manager wants page numbers in the UI. How do you handle this with keyset pagination?"** Acknowledge the tension: page numbers require random access, which keyset pagination does not natively support. Options: (1) Use OFFSET for pages 1-100 (where performance is acceptable) and switch to cursor-based for deeper access; (2) Pre-compute page boundaries for common queries; (3) Replace page numbers with a "load more" pattern or time-based navigation; (4) Show estimated page numbers derived from a COUNT query but use keyset internally. Most modern UIs have moved away from page numbers to infinite scroll.
- **"How would you paginate a table where the sort column has many duplicate values?"** If `sort_column` has many duplicates (e.g., `status` with only 5 possible values), a cursor on `sort_column` alone would skip all rows with the same value. The solution is always to include a unique tiebreaker column (typically the primary key) in the sort and cursor: `ORDER BY status, id` with cursor `(status, id)`. This guarantees every row has a unique position in the sort order.
- **"Design the pagination for a chat application where users scroll up to load older messages."** Messages are naturally ordered by Snowflake ID (which is time-ordered). The initial load fetches the most recent N messages. Scrolling up triggers a request with cursor set to the oldest visible message's ID: `WHERE id < $cursor_id ORDER BY id DESC LIMIT 50`. The DESC order with a < comparison fetches the next older batch. This query uses the primary key index directly. For jumping to a specific date, convert the date to an approximate Snowflake ID (using the timestamp component) and seek from there.

## Real-World Examples

- **Slack's API Pagination Evolution:** Slack's engineering blog documents their migration from OFFSET-based pagination to cursor-based pagination across their APIs. They found that OFFSET pagination caused severe database performance issues as channels grew to contain millions of messages. Their cursor implementation uses opaque tokens that encode the message timestamp (Slack's `ts` field serves as both timestamp and unique identifier), and their API returns `response_metadata.next_cursor` for clients to pass in subsequent requests. The migration required a careful deprecation period where both pagination styles were supported.
- **Stripe's List API:** Stripe's API is widely regarded as a model of good API design, and their list endpoints use cursor-based pagination with `starting_after` and `ending_before` parameters. For example, `GET /v1/charges?limit=10&starting_after=ch_abc123` returns the next 10 charges after the specified charge ID. Because Stripe IDs are time-ordered, this naturally provides chronological pagination. Their API explicitly documents that the `has_more` boolean indicates whether additional results exist beyond the current page.
- **PostgreSQL Row Value Comparisons:** PostgreSQL natively supports tuple comparisons like `WHERE (created_at, id) > ('2024-01-15', 12345)`, which the query planner optimizes into an efficient index range scan on a composite `(created_at, id)` index. This is more efficient than the equivalent `WHERE created_at > '2024-01-15' OR (created_at = '2024-01-15' AND id > 12345)` because the tuple comparison maps directly to a single index boundary condition. This PostgreSQL feature makes keyset pagination particularly clean to implement compared to databases that require the expanded OR form.

## Review questions

**1. Which record is lost in the first query?**

The row with ID seven shares the cursor timestamp.

**2. What if the sort field changes while paging?**

A row can cross the cursor. Use immutable ordering or a stable snapshot for a complete export.

## Useful Links

- [Use The Index, Luke: No Offset](https://use-the-index-luke.com/no-offset)
- [PostgreSQL Documentation: LIMIT and OFFSET](https://www.postgresql.org/docs/current/queries-limit.html)
- [Slack Engineering: Evolving API Pagination](https://slack.engineering/evolving-api-pagination-at-slack/)
- [Wikipedia: Pagination](https://en.wikipedia.org/wiki/Pagination)
- [GraphQL Relay Cursor Connections Specification](https://relay.dev/graphql/connections.htm)
