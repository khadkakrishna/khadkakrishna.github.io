# Extensible Data Modeling

> **TLDR:** Extensible data modeling designs schemas that can accommodate new fields, entities, and relationships without disruptive migrations, balancing schema evolution speed with query performance and data integrity.

## Description

- As products evolve, data models must change to accommodate new features, entities, and relationships
- Rigid schemas that require downtime-inducing migrations for every new field become bottlenecks to product velocity
- Extensible data modeling uses techniques like JSONB columns, Entity-Attribute-Value (EAV) patterns, and polymorphic associations to make schemas flexible enough to evolve without breaking existing functionality
- The core tension is between flexibility and structure: a fully rigid schema provides excellent query performance and validation but every change requires a migration; a fully flexible schema accommodates any data shape but sacrifices query simplicity and performance
- JSONB columns in PostgreSQL have become the most popular middle ground, combining SQL's transactional guarantees with document-store flexibility
- JSONB supports GIN indexing for efficient lookups, partial updates, and rich query operators -- a common pattern uses typed columns for frequently queried core fields and a JSONB column for extensible metadata
- The Entity-Attribute-Value (EAV) pattern stores arbitrary key-value pairs per entity, providing maximum flexibility but at significant cost: complex pivot queries, difficult validation, and performance degradation with many attributes
- EAV is most appropriate for truly dynamic, user-defined schemas such as product catalogs in e-commerce or custom fields in project management tools
- Versioned schemas and additive migrations are operational strategies that complement extensible modeling
- Additive migrations (adding columns and tables rather than modifying or removing existing ones) are safe to apply without coordinating with application deployments

## Types / Categories

- **JSONB columns** store semi-structured data within relational tables, supporting indexing and querying while allowing schema-free evolution.
- **Entity-Attribute-Value (EAV)** stores arbitrary key-value pairs per entity, offering maximum flexibility but complicating queries and validation.
- **Polymorphic associations** let a single foreign key reference multiple table types, useful for tagging, commenting, or activity feed systems.
- **Single Table Inheritance (STI)** stores multiple entity types in one table with a type discriminator column, using nullable columns for type-specific fields.
- **Table-per-type** creates a separate table for each entity type's unique fields, joined to a shared base table for common fields.
- **Schema-on-read** defers structural interpretation to read time (document stores, data lakes), maximizing write flexibility at the cost of read complexity.

## Key Concepts

- **Entity-Attribute-Value (EAV)** stores arbitrary key-value pairs per entity, offering maximum flexibility but complicating queries and validation. EAV tables typically have three columns: entity_id, attribute_name, and attribute_value. Querying requires pivoting rows into columns, which is slow and awkward. Use EAV only when the set of attributes is truly dynamic and user-defined.

- **JSONB columns** (in PostgreSQL) allow semi-structured data within a relational table, with indexing support for fast lookups. They offer a practical middle ground between rigid schemas and EAV. GIN indexes on JSONB enable efficient containment queries (`@>` operator), and partial indexes on JSONB expressions provide targeted performance optimization.

- **Schema-on-read vs. schema-on-write** determines whether data structure is enforced at write time (relational) or interpreted at read time (document stores). Schema-on-write catches errors early and ensures data quality. Schema-on-read allows faster ingestion and greater flexibility. Most production systems use a blend, with critical fields enforced at write time and extensible fields interpreted at read time.

- **Polymorphic associations** let a single foreign key reference multiple table types, useful for tagging, commenting, or activity feeds. For example, a `comments` table might have `commentable_type` and `commentable_id` columns that can point to either a `post` or a `photo`. The tradeoff is that referential integrity cannot be enforced by standard foreign key constraints.

- **Additive migrations** (adding columns/tables rather than modifying existing ones) minimize risk during schema evolution. They are backward-compatible by default because existing code does not reference new columns. This principle -- "only add, never remove or rename" -- is the foundation of zero-downtime schema changes.

- **Versioned schemas** track the structure of data over time so consumers can handle records from different schema generations. This is especially important for event-driven systems where old events may be replayed. Schema registries (like Confluent Schema Registry) formalize this practice for streaming data.

## Diagram

A hybrid model keeps core fields in typed columns, extensible attributes in JSONB, and optionally user-defined fields in an EAV table.

```mermaid
erDiagram
    CATEGORY ||--o{ PRODUCT : contains
    PRODUCT ||--o{ PRODUCT_ATTRIBUTE : "has custom"
    PRODUCT {
        bigint id PK
        text sku
        text name
        int price_cents
        bigint category_id FK
        jsonb attrs "extensible metadata, GIN indexed"
    }
    CATEGORY {
        bigint id PK
        text name
        jsonb attr_schema "validation rules per category"
    }
    PRODUCT_ATTRIBUTE {
        bigint product_id FK
        text attr_name
        text attr_value
    }
```

## Sample Code

PostgreSQL DDL and queries for a product catalog that mixes typed columns with a JSONB column, plus an additive migration.

```sql
CREATE TABLE products (
    id          BIGSERIAL PRIMARY KEY,
    sku         TEXT NOT NULL UNIQUE,
    name        TEXT NOT NULL,
    price_cents INT  NOT NULL CHECK (price_cents >= 0),   -- core fields stay typed and validated
    category_id BIGINT NOT NULL,
    attrs       JSONB NOT NULL DEFAULT '{}'::jsonb         -- category-specific, schema-free
);

-- GIN index makes containment (@>) queries fast across arbitrary keys
CREATE INDEX idx_products_attrs ON products USING GIN (attrs jsonb_path_ops);

-- Partial expression index for one hot attribute
CREATE INDEX idx_products_laptop_ram ON products (((attrs->>'ram_gb')::int))
    WHERE category_id = 1;

INSERT INTO products (sku, name, price_cents, category_id, attrs) VALUES
  ('LT-100', 'UltraBook 14', 129900, 1, '{"ram_gb": 16, "cpu": "M3", "color": "silver"}'),
  ('SH-200', 'Trail Runner', 8900,   2, '{"size_eu": 42, "waterproof": true}');

-- Find laptops by attribute; served by the GIN index
SELECT sku, name FROM products WHERE attrs @> '{"cpu": "M3"}';

-- Additive migration: new attribute needs no ALTER TABLE and no downtime
UPDATE products SET attrs = attrs || '{"warranty_months": 24}' WHERE category_id = 1;

-- EAV fallback for truly user-defined fields (slow to pivot, use sparingly)
CREATE TABLE product_attributes (
    product_id BIGINT REFERENCES products(id),
    attr_name  TEXT NOT NULL,
    attr_value TEXT,
    PRIMARY KEY (product_id, attr_name)
);
```

## Promote a frequently queried attribute

A flexible attribute bag contains strings, numbers and missing fields. Before promoting size into an indexed integer column, count incompatible rows and define a conversion policy.

```python
items = [{"size": 9}, {"size": "9"}, {}, {"size": True}]
print([i for i, row in enumerate(items) if type(row.get("size")) is not int])
```

```text
[1, 2, 3]
```

## Common Interview Questions

- How would you design a schema for a product catalog where different product categories have different attributes?
- What are the tradeoffs between using JSONB columns and a separate EAV table for extensible data?
- How do you handle schema evolution in an event-driven system where old events need to be replayable?
- When would you choose polymorphic associations over separate join tables, and what are the risks?
- How do additive migrations enable zero-downtime deployments?

## Real-World Examples

- **Shopify's product catalog:** Shopify uses a form of EAV (metafields) to allow merchants to add custom attributes to products, orders, and customers without schema changes. Each custom attribute is stored as a row in a metafields table with type validation at the application layer.
- **WordPress post meta:** WordPress stores extensible post metadata in a key-value `postmeta` table, allowing plugins to add arbitrary data to posts without modifying the core schema. This EAV approach is central to WordPress's extensibility.
- **Stripe's API:** Stripe allows a `metadata` field (a JSON key-value map) on most API objects, letting customers attach arbitrary data without Stripe needing to model every possible business use case in their schema.

## Review questions

**1. Why reject True?**

Python treats booleans as integer subclasses. A product size should obey the domain contract.

**2. How do old writers coexist?**

Derive the typed field during ingestion, backfill, compare reads and retire the legacy attribute only after migration.

## Useful Links

- [Wikipedia — Entity-Attribute-Value Model](https://en.wikipedia.org/wiki/Entity%E2%80%93attribute%E2%80%93value_model)
- [PostgreSQL Documentation — JSON Types](https://www.postgresql.org/docs/current/datatype-json.html)
- [Martin Fowler — Evolutionary Database Design](https://martinfowler.com/articles/evodb.html)
- [Martin Kleppmann — Designing Data-Intensive Applications (Chapter 4: Encoding and Evolution)](https://dataintensive.net/)
