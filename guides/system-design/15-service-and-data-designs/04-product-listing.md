# A Product Listing (PostgreSQL)

> **TLDR:** A product listing service serves browse, filter, sort and search over a catalog with wildly different attributes, and in PostgreSQL that comes down to a hybrid relational-plus-JSONB schema, indexes chosen from real query shapes, keyset pagination, precomputed facets, and caching with read replicas for the heavily read-dominated traffic.

## Problem and access patterns

A product listing is the read-heavy backbone of an e-commerce site. Before designing anything, list the access patterns, because in a relational catalog the indexes are the design:

| Pattern | Example | Typical frequency |
| --- | --- | --- |
| Browse a category, sorted | Laptops by price ascending | Very high |
| Filter by attributes | Laptops, RAM >= 16 GB, brand Acme | Very high |
| Facet counts | "Black (2), Silver (1)" next to filters | Every listing page |
| Text search | "acme pro" | High |
| Product detail page | `/p/123` | Highest, but a single-row lookup |
| Writes | Price changes, stock updates, new products | Low relative to reads, but bursty |

Two properties shape the whole design. Reads outnumber writes by orders of magnitude, and catalog data tolerates seconds of staleness for browsing but not at checkout, where price and stock must be authoritative.

**Commonly asked at:** Amazon, Flipkart, Shopify

## Schema design

### The heterogeneous attribute problem

A t-shirt has size and color; a laptop has RAM, CPU and screen size; a book has author and ISBN. There are three classic ways to model this:

| Approach | How | Pros | Cons |
| --- | --- | --- | --- |
| Wide table | One nullable column per possible attribute | Simple, typed, indexable | Hundreds of mostly-null columns; schema change per new attribute |
| EAV | Rows of `(product_id, attribute, value)` | Fully flexible | Every filter is a self-join; values lose types; queries get slow and hard to write |
| Hybrid relational + JSONB | Common fields as columns, the rest in a JSONB document | Flexible and indexable (GIN); one row per product | Weaker typing inside JSONB; needs validation in the app or with CHECK constraints |

The hybrid model is the usual PostgreSQL answer. The rule of thumb: anything you sort by, join on, or filter on in most queries (category, brand, price, status) is a real column; long-tail, category-specific attributes go in JSONB.

### Products, variants and fast-changing data

Real catalogs distinguish a **product** (the "Crew Tee" page) from its **variants or SKUs** (Crew Tee, size M, red), each with its own price, stock and barcode. Listing pages usually show products; carts and inventory work on SKUs. Model both when the interviewer's domain has sizes or colors.

Keep fast-changing data (inventory, sometimes price) in separate tables. Stock changes on every order; if it lived in the wide `products` row, each update would write a new version of the whole row (MVCC) and churn every index on it. A narrow `inventory` table isolates that write traffic.

### DDL

```sql
CREATE EXTENSION IF NOT EXISTS pg_trgm;

CREATE TABLE categories (
    id        BIGINT PRIMARY KEY,
    parent_id BIGINT REFERENCES categories(id),   -- tree: Electronics > Laptops
    name      TEXT NOT NULL
);

CREATE TABLE products (
    id          BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    category_id BIGINT NOT NULL REFERENCES categories(id),
    name        TEXT NOT NULL,
    brand       TEXT NOT NULL,
    price       NUMERIC(10,2) NOT NULL CHECK (price >= 0),
    attributes  JSONB NOT NULL DEFAULT '{}',       -- e.g. {"color": "red", "ram_gb": 16}
    search_tsv  tsvector GENERATED ALWAYS AS
                (to_tsvector('english', name || ' ' || brand)) STORED,
    updated_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE inventory (
    product_id BIGINT PRIMARY KEY REFERENCES products(id),
    quantity   INT NOT NULL CHECK (quantity >= 0)
);
```

### Diagram

The catalog keeps common fields as normalized columns and flexible attributes in a JSONB column, with inventory and price history split out.

```mermaid
erDiagram
    CATEGORY ||--o{ PRODUCT : contains
    CATEGORY ||--o{ CATEGORY : "has child"
    PRODUCT ||--|| INVENTORY : stocks
    PRODUCT ||--o{ PRICE_HISTORY : "priced over time"
    CATEGORY {
        bigint id PK
        bigint parent_id FK
        text name
    }
    PRODUCT {
        bigint id PK
        bigint category_id FK
        text name
        text brand
        numeric price
        jsonb attributes
    }
    INVENTORY {
        bigint product_id PK
        int quantity
    }
    PRICE_HISTORY {
        bigint product_id FK
        numeric price
        timestamptz changed_at
    }
```

## Indexing strategy

```sql
-- Sorted browsing inside a category; id makes the sort key unique for keyset paging.
CREATE INDEX products_cat_price_idx ON products (category_id, price, id);
-- Containment filters on arbitrary attributes: attributes @> '{"color": "red"}'.
CREATE INDEX products_attrs_gin ON products USING GIN (attributes jsonb_path_ops);
-- Substring and fuzzy matching on the name: ILIKE '%tee%', name % 'hoody'.
CREATE INDEX products_name_trgm ON products USING GIN (name gin_trgm_ops);
-- Full-text search over name and brand.
CREATE INDEX products_search_idx ON products USING GIN (search_tsv);
```

What each index is for, and its limits:

- **Composite B-tree `(category_id, price, id)`**: serves "category = X ORDER BY price" by walking the index in order and stopping after the page size, with no sort step. Column order matters: equality columns first, then the sort columns.
- **GIN with `jsonb_path_ops`**: smaller and faster than the default `jsonb_ops`, but it only supports containment (`@>`) and JSONPath operators, not key-existence (`?`). Range filters such as `ram_gb >= 16` are not served by either GIN opclass; if a JSONB attribute is range-filtered constantly, promote it to a column or add an expression index such as `((attributes->>'ram_gb')::int)`.
- **Trigram GIN**: makes `ILIKE '%term%'` and similarity search indexable, which plain B-trees cannot do for a leading wildcard. Good for autocomplete and typo tolerance on short fields.
- **Full-text GIN on a generated `tsvector`**: stemming and ranking for word search. A stored generated column keeps the vector in sync automatically.

The cost side: every index is updated on every insert and on updates that touch indexed columns, and GIN indexes are comparatively expensive to maintain. Add indexes for measured query shapes, verify with `EXPLAIN (ANALYZE, BUFFERS)`, and drop unused ones (`pg_stat_user_indexes.idx_scan`). See [Database Indexing](../03-data-modeling-and-sql/03-database-indexing.md) and [Query Planning](../03-data-modeling-and-sql/05-query-planning.md).

A planner subtlety: for "category + attribute filter + sort by price", PostgreSQL may either walk the B-tree in price order and filter rows against the JSONB condition, or use the GIN index to find matching rows and then sort them. Which is faster depends on how selective the filter is, and the planner's estimates for JSONB conditions are often rough. Check plans for both common and rare filters.

## Pagination

### Why OFFSET degrades

`ORDER BY price LIMIT 20 OFFSET 20000` must produce and discard 20,000 rows before returning 20, so cost grows linearly with page depth. It also shifts under concurrent writes: a product inserted on an earlier page pushes items forward, so users see duplicates or skip items.

### Keyset pagination

Remember the sort key of the last row and ask for rows after it. With a composite index this is an index seek plus a short scan: cost is O(log n + page size) regardless of depth.

```sql
-- First page: no cursor condition.
SELECT id, name, price
FROM products
WHERE category_id = $1
ORDER BY price, id
LIMIT 20;

-- Next pages: pass the last row's (price, id).
SELECT id, name, price
FROM products
WHERE category_id = $1
  AND (price, id) > ($2, $3)                   -- row comparison, no OFFSET scan
ORDER BY price, id
LIMIT 20;
```

On a table with 200,000 rows, the plan confirms the row comparison is pushed into the index:

```text
 Limit
   ->  Index Scan using products_cat_price_idx on products
         Index Cond: ((category_id = 3) AND (ROW(price, id) > ROW('500'::numeric, 1000)))
```

Rules that make keyset paging correct:

- The sort key must be unique, so append the primary key as a tie-breaker. Without `id`, products with equal prices could be skipped or repeated across pages.
- Row comparison works when all sort columns go the same direction. For `ORDER BY price DESC, id DESC` use `(price, id) < ($2, $3)` with the index read backwards. Mixed directions (price ascending, rating descending) need an expanded predicate (`price > $p OR (price = $p AND rating < $r)`) and a matching index.
- Encode the cursor as an opaque token (e.g. base64 of `{"price": "999.00", "id": 1}`) so clients cannot depend on its structure.
- You cannot jump to page 500. That is usually acceptable for infinite scroll and "next" links; when a product genuinely needs page numbers, cap the depth and use OFFSET for shallow pages only. More detail in [Keyset Pagination](../04-nosql-partitioning-and-ids/12-keyset-pagination.md).

### Worked example with a tiny catalog

With four laptops priced 499, 999, 1499 and 1499 (ids 3, 1, 2, 4) and a page size of 2:

```sql
SELECT id, name, price FROM products WHERE category_id = 2 ORDER BY price, id LIMIT 2;
-- cursor = last row (999.00, 1)
SELECT id, name, price FROM products
WHERE category_id = 2 AND (price, id) > (999.00, 1)
ORDER BY price, id LIMIT 2;
```

```text
 id |   name    | price
----+-----------+---------
  3 | Budget 15 |  499.00
  1 | Air 13    |  999.00

 id |   name    | price
----+-----------+---------
  2 | Pro 14    | 1499.00
  4 | Gamer 16  | 1499.00
```

The two 1499.00 laptops are ordered by `id`, so the tie never causes a skipped or repeated item.

## Filtering, facets and search

### Facet counts

Facets are the counts next to each filter option. They are expensive because they aggregate over the whole filtered result set, not just one page, and they must be computed for every filter dimension. Small categories can compute them live in one pass with `FILTER` clauses:

```sql
SELECT count(*) FILTER (WHERE attributes->>'color' = 'black')        AS black,
       count(*) FILTER (WHERE attributes->>'color' = 'silver')       AS silver,
       count(*) FILTER (WHERE (attributes->>'ram_gb')::int >= 16)   AS ram_16_plus
FROM products
WHERE category_id = 2;
```

```text
 black | silver | ram_16_plus
-------+--------+-------------
     2 |      1 |           3
```

For large categories, precompute unfiltered facets per category and refresh them periodically. `REFRESH ... CONCURRENTLY` needs a unique index but does not block readers:

```sql
CREATE MATERIALIZED VIEW category_facets AS
SELECT category_id, 'color' AS facet, attributes->>'color' AS value, count(*) AS n
FROM products
WHERE attributes ? 'color'
GROUP BY category_id, attributes->>'color';

CREATE UNIQUE INDEX ON category_facets (category_id, facet, value);
REFRESH MATERIALIZED VIEW CONCURRENTLY category_facets;   -- e.g. every few minutes
```

Precomputed facets are exact only for the unfiltered category. Once users combine several filters, the number of combinations explodes, and this is the point where teams usually move listing and search to a search engine (Elasticsearch, OpenSearch, Solr), which computes aggregations over inverted indexes efficiently. PostgreSQL remains the source of truth, and changes are streamed to the search index. See [Search Index Synchronization](../09-search-and-retrieval/10-search-index-synchronization.md) and [Search Service](../16-product-designs/04-search-service.md).

### Text search in PostgreSQL

```sql
-- websearch_to_tsquery accepts user-style syntax: quotes, OR, -exclusion.
SELECT id, name
FROM products, websearch_to_tsquery('english', 'acme pro') AS q
WHERE search_tsv @@ q
ORDER BY ts_rank(search_tsv, q) DESC, id
LIMIT 20;

-- Typo-tolerant fallback on the name using trigrams.
SELECT name, round(similarity(name, 'hoody')::numeric, 2) AS sim
FROM products
WHERE name % 'hoody'
ORDER BY sim DESC;
```

```text
 id |  name
----+--------
  2 | Pro 14

  name  | sim
--------+------
 Hoodie | 0.44
```

A pitfall: by default every search term must match. `'acme laptop pro'` returns nothing here, because the word "laptop" does not appear in the name or brand. Index category names and key attributes into the `tsvector` too, or fall back to OR semantics when the strict query returns few results.

### Category trees

Browsing "Electronics" should include its subcategories. A recursive CTE expands the subtree; for deep or hot trees, cache the expansion or store a materialized path (or the `ltree` extension) so it is a single indexed predicate.

```sql
WITH RECURSIVE subtree AS (
    SELECT id FROM categories WHERE id = $1
    UNION ALL
    SELECT c.id FROM categories c JOIN subtree s ON c.parent_id = s.id
)
SELECT count(*) FROM products WHERE category_id IN (SELECT id FROM subtree);
```

## Scaling reads

### Read replicas

Route browse and search queries to streaming replicas and keep writes and checkout reads on the primary. Replication lag is usually small but unbounded under load, so the rule is: browse can be stale, **checkout must read price and stock from the primary** (and lock or conditionally decrement inventory there). A merchant who just edited a product may want read-your-writes; route that merchant's requests to the primary for a short window after a write.

### Caching and invalidation

- **Product detail pages**: cache by product id in Redis or at the CDN. On a price or stock change, publish an event and purge `product:{id}`. Cheap and precise.
- **Listing and search pages**: a single product appears in many cached result pages, so precise invalidation is impractical. Use short TTLs (seconds to a minute) and accept slight staleness, or cache only product id lists and hydrate prices from the per-product cache, which is invalidated precisely.
- **Stock display**: show coarse availability ("in stock", "only a few left") from cache; the authoritative check happens at checkout.

See [Caching Layers](../05-caching-and-fast-reads/01-caching-layers.md).

### Flash sales

A flash sale concentrates traffic on a few products. Pre-warm caches before the sale, serve product pages from the CDN, use the in-process cache for the hottest keys, and protect inventory with an atomic conditional decrement or a reservation system rather than read-then-write. See [Flash Sale Inventory Locking](../08-async-work-and-streams/10-flash-sale-inventory-locking.md).

## Real-World Examples

- **Amazon**: Operates one of the largest catalogs in the world; the Dynamo paper lists the product catalog among services that only need primary-key access to a highly available key-value store, a reminder that detail-page reads and listing/search are often served by different systems.
- **Shopify**: Serves storefronts for millions of merchants and has written about the work needed to absorb flash-sale and Black Friday traffic, including heavy use of caching.
- **Etsy**: Has written extensively about search ranking and faceted discovery over a catalog of highly varied, handmade items.

## Review questions

**1. Why is a hybrid relational + JSONB schema usually better than EAV for a catalog?**
Each product stays one row, so there are no self-joins per filter; values keep their JSON types; and GIN indexes make containment filters fast. Common filter and sort fields stay as typed, B-tree-indexed columns. EAV is maximally flexible but turns every attribute filter into a join and loses type information.

**2. What does `jsonb_path_ops` give up compared to the default `jsonb_ops`?**
It indexes hashes of paths and values, which makes it smaller and usually faster for containment (`@>`) queries, but it cannot answer key-existence operators such as `?`, `?|` and `?&`. Neither GIN opclass serves numeric range comparisons on extracted values; use an expression index or promote the field to a column.

**3. Why must keyset pagination include the primary key in the sort?**
Keyset paging resumes "after" the last row's sort key. If that key is not unique, several rows can share it and some will be skipped or duplicated at page boundaries. Appending `id` makes the order total, so every row has exactly one position.

**4. When would you still use OFFSET pagination?**
For shallow, small result sets where users truly need to jump to page N, such as an admin table, or when the total is small enough that scanning is cheap. Cap the maximum offset so deep pages cannot be used to load the database.

**5. Why put inventory in its own table?**
Stock changes far more often than descriptive data. In PostgreSQL every update writes a new row version and, unless it qualifies as a HOT update, new index entries; updating a wide product row with several GIN indexes on each sale would be expensive and cause bloat. A narrow inventory table isolates that churn and allows separate locking at checkout.

**6. How would you compute facet counts without hammering the database on every request?**
Precompute per-category facets in a materialized view or a summary table refreshed by a background job or by change events, and cache the results. For arbitrary filter combinations at scale, move listing search into a search engine that computes aggregations from inverted indexes, with PostgreSQL as the source of truth.

**7. Read replicas serve browsing. Where must you not use them?**
At checkout and in any flow that makes a decision based on price or stock, because replicas can lag. Read authoritative price and inventory from the primary and decrement stock atomically there. Also route a merchant's own reads to the primary briefly after edits for read-your-writes.

**8. A search for "acme laptop pro" returns nothing even though Acme sells a Pro laptop. Why?**
`websearch_to_tsquery` combines terms with AND, and "laptop" is not in the indexed text (only name and brand are). Include category names and key attributes in the `tsvector`, or relax to OR semantics with ranking when the strict query returns too few results.

## Useful Links

- [PostgreSQL Documentation -- JSONB Indexing](https://www.postgresql.org/docs/current/datatype-json.html#JSON-INDEXING)
- [PostgreSQL Documentation -- pg_trgm](https://www.postgresql.org/docs/current/pgtrgm.html)
- [PostgreSQL Documentation -- Full Text Search](https://www.postgresql.org/docs/current/textsearch.html)
- [Use The Index, Luke -- Pagination Done the Right Way](https://use-the-index-luke.com/no-offset)
- [Shopify Engineering Blog](https://shopify.engineering/)
- [Wikipedia -- Entity-attribute-value model](https://en.wikipedia.org/wiki/Entity%E2%80%93attribute%E2%80%93value_model)
