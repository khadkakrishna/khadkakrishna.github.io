# A Product Listing (PostgreSQL)

> **TLDR:** A product listing service manages an e-commerce catalog supporting browsing, searching, filtering, and sorting across millions of products, emphasizing schema design, indexing strategies, and high-read-traffic patterns in PostgreSQL.

## Description

- A product listing service is the backbone of any e-commerce platform. It must support a wide range of access patterns: browsing by category, full-text search, filtering by attributes (brand, price range, color, size), sorting by relevance or price, and serving individual product detail pages.
- Designing this service well requires careful attention to schema modeling, indexing, pagination, and caching -- all while handling potentially millions of concurrent shoppers.
- Schema design for product catalogs is challenging because products have vastly different attributes. A t-shirt has size and color; a laptop has screen size, processor, and RAM; a book has author and ISBN.
- The Entity-Attribute-Value (EAV) pattern handles this flexibility by storing attributes as key-value rows, but it makes queries complex and slow. PostgreSQL's JSONB column type offers a better approach: store structured attributes in a JSONB column alongside normalized columns for common fields (name, price, category). JSONB supports GIN indexing, enabling efficient queries on arbitrary attribute combinations.
- Indexing strategy is critical for a product listing service. B-tree indexes handle equality and range queries (exact category match, price between $10 and $50). GIN indexes enable fast lookups within JSONB columns (products where attributes->>'color' = 'red'). Trigram indexes (pg_trgm) support fuzzy text search and autocomplete.
- Composite indexes on (category_id, price) enable efficient sorted browsing within a category. The challenge is balancing index count (each one slows writes) against query performance.
- Pagination at scale requires cursor-based (keyset) pagination rather than OFFSET-based pagination. With OFFSET, fetching page 1000 requires the database to scan and discard 999 pages of results.
- Keyset pagination uses a WHERE clause like `WHERE id > last_seen_id ORDER BY id LIMIT 20`, making every page equally fast regardless of depth. This is essential for services where users might browse deep into category listings or search results.
- High read traffic is handled through a combination of read replicas and caching. PostgreSQL read replicas serve browse and search queries while the primary handles writes (price updates, stock changes).
- Product detail pages and search results are cached in Redis or a CDN with event-driven invalidation -- when a product's price or stock changes, a message is published to invalidate the relevant cache entries.

**Commonly asked at:** Amazon, Flipkart, Shopify

## Key Concepts

- **Schema design**: A normalized schema with products, categories, attributes (EAV or JSONB), pricing, and inventory tables; using JSONB columns for flexible, schema-less product attributes. The JSONB approach allows each product category to have different attributes without schema changes, while still supporting indexed queries. Commonly queried attributes (name, price, category) are stored as regular columns for optimal index performance.

- **Indexing strategies**: B-tree indexes for equality and range queries (price, date), GIN indexes for JSONB attribute filtering, and trigram indexes for text search. Index design must be driven by actual query patterns -- creating indexes speculatively wastes write performance and storage. PostgreSQL's EXPLAIN ANALYZE is the essential tool for validating that queries use the intended indexes.

- **Pagination**: Cursor-based pagination (keyset pagination using `WHERE id > last_seen_id ORDER BY id LIMIT N`) instead of OFFSET for stable, performant page traversal. Keyset pagination is O(1) per page regardless of depth, while OFFSET is O(page_number * page_size). For product listings where users might browse hundreds of pages, this performance difference is dramatic.

- **Faceted filtering**: Efficiently computing available filter values (brand, size, color) and their counts for the current result set, often requiring denormalized aggregation tables or materialized views. Facet computation is expensive because it requires counting distinct values across the filtered result set. Pre-computed facet tables updated by background jobs or materialized views refreshed on a schedule provide acceptable freshness with much better performance.

- **Read replicas**: Routing read queries to PostgreSQL replicas to handle high browse traffic without overloading the primary, with acceptable staleness for catalog data. Product catalog data has natural staleness tolerance -- a price update being visible 30 seconds later is usually acceptable. This makes read replicas highly effective for scaling browse and search traffic.

- **Cache invalidation**: Caching product detail pages and search results with event-driven invalidation (e.g., on price change or stock update) to keep data fresh. Event-driven invalidation (publishing an invalidation message when data changes) is more responsive than TTL-based expiration. Cache keys should be designed so that a product update invalidates only the affected product page, not all search results that might contain it.

## Diagram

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

## Sample Code

PostgreSQL DDL with B-tree, GIN and trigram indexes, plus a keyset-paginated, attribute-filtered browse query.

```sql
CREATE EXTENSION IF NOT EXISTS pg_trgm;

CREATE TABLE products (
    id          BIGSERIAL PRIMARY KEY,
    category_id BIGINT NOT NULL,
    name        TEXT NOT NULL,
    price       NUMERIC(10,2) NOT NULL,
    attributes  JSONB NOT NULL DEFAULT '{}'    -- e.g. {"color": "red", "ram_gb": 16}
);

-- Sorted browsing inside a category; id makes the sort key unique for keyset paging.
CREATE INDEX products_cat_price_idx ON products (category_id, price, id);
-- Containment filters on arbitrary attributes.
CREATE INDEX products_attrs_gin ON products USING GIN (attributes jsonb_path_ops);
-- Fuzzy search and autocomplete on the name.
CREATE INDEX products_name_trgm ON products USING GIN (name gin_trgm_ops);

-- Page 1 passes (0, 0) as the cursor; later pages pass the last row's (price, id).
SELECT id, name, price
FROM products
WHERE category_id = $1
  AND attributes @> '{"color": "red"}'         -- uses the GIN index
  AND (price, id) > ($2, $3)                   -- row comparison, no OFFSET scan
ORDER BY price, id
LIMIT 20;

-- Facet counts for the current filter, a candidate for a materialized view.
SELECT attributes->>'color' AS color, count(*)
FROM products
WHERE category_id = $1
GROUP BY 1;
```

## Common Interview Questions

- How would you design a product catalog schema that supports products with wildly different attributes (electronics, clothing, books)?
- What indexing strategy would you use to support filtering products by arbitrary attribute combinations?
- Compare OFFSET-based and cursor-based pagination. When would you still use OFFSET?
- How would you implement faceted search (showing filter options with counts) without making the database compute them on every request?
- How do you handle a flash sale that generates 10x normal read traffic on a small subset of products?

## Real-World Examples

- **Amazon**: Operates one of the largest product catalog systems in the world, using a combination of DynamoDB, Elasticsearch, and caching layers to serve billions of product page views per day.
- **Shopify**: Provides product listing infrastructure for millions of merchants, using PostgreSQL with extensive read replicas and CDN caching to handle traffic spikes during events like Black Friday.
- **Etsy**: Uses PostgreSQL with Elasticsearch for their product search and discovery features, employing sophisticated faceted filtering for handmade and vintage item attributes.

## Useful Links

- [PostgreSQL Documentation -- JSONB Indexing](https://www.postgresql.org/docs/current/datatype-json.html#JSON-INDEXING)
- [Shopify Engineering -- Scaling the Storefront](https://shopify.engineering/)
- [Use The Index, Luke -- Pagination Done the Right Way](https://use-the-index-luke.com/no-offset)
- [Wikipedia -- Entity-attribute-value model](https://en.wikipedia.org/wiki/Entity%E2%80%93attribute%E2%80%93value_model)
