# Relational Database Design (PostgreSQL)

> **TLDR:** Relational database design organizes data into tables with well-defined relationships, constraints, and normalization rules, and PostgreSQL is a powerful, standards-compliant implementation whose advanced features make good schema design critical for performance and data integrity.

## Description

- Relational database design structures data into tables (relations), defines relationships between them, and applies constraints that enforce data integrity
- The relational model, introduced by Edgar Codd in 1970, provides a mathematical foundation for data organization that has proven remarkably durable
- PostgreSQL is one of the most sophisticated open-source implementations, offering advanced features like JSONB, array types, range types, and full-text search that extend the relational model without abandoning its guarantees
- The design process begins with Entity-Relationship (ER) modeling, where domain concepts are mapped to entities (tables), attributes (columns), and relationships (foreign keys)
- A well-designed ER model captures the structure of the business domain, not the structure of any particular application
- The database often outlives the applications that use it, so a schema designed around domain concepts supports future applications and queries not anticipated at design time
- Normalization systematically eliminates data redundancy and update anomalies through progressive normal forms (1NF through 5NF)
- First Normal Form (1NF) ensures atomic column values; Second (2NF) eliminates partial dependencies on composite keys; Third (3NF) eliminates transitive dependencies
- In practice, most schemas are normalized to 3NF, which eliminates the most common data anomalies while remaining practical to query
- Denormalization deliberately introduces redundancy to optimize read performance -- for example, storing a customer's name directly in the orders table rather than requiring a join
- The tradeoff: reads become faster (no join needed), but writes become more complex and data consistency risk increases
- Denormalization should be a measured response to specific performance problems, not a default design choice
- PostgreSQL's type system is a major strength -- using the most specific type for each column (UUID, TIMESTAMPTZ, INET, JSONB, ARRAY) provides automatic validation, better indexing, and more efficient storage
- Constraints (NOT NULL, UNIQUE, CHECK, EXCLUDE) encode business rules directly in the schema, preventing invalid data at the database level rather than relying on application code

## Types / Categories

- **First Normal Form (1NF)** ensures each column contains atomic values and each row is unique; eliminates repeating groups.
- **Second Normal Form (2NF)** requires 1NF and eliminates partial dependencies on composite primary keys.
- **Third Normal Form (3NF)** requires 2NF and eliminates transitive dependencies, where a non-key column depends on another non-key column.
- **Boyce-Codd Normal Form (BCNF)** strengthens 3NF to handle cases where a non-trivial functional dependency has a left side that is not a superkey.
- **Denormalized schemas** intentionally introduce redundancy for read performance, trading write complexity for query speed.
- **Star/snowflake schemas** are denormalized patterns used in data warehousing, with fact tables surrounded by dimension tables.

## Key Concepts

- **Normalization** (1NF through 3NF and beyond) eliminates data redundancy and update anomalies by decomposing tables into smaller, focused relations. Update anomalies occur when the same data is stored in multiple places and becomes inconsistent during updates. Normalization eliminates these by ensuring each fact is stored in exactly one place.

- **Primary keys and foreign keys** enforce entity identity and referential integrity, ensuring relationships between tables remain valid. A primary key uniquely identifies each row. A foreign key references a primary key in another table, and the database ensures the referenced row exists. This prevents orphaned records and maintains relational integrity.

- **Data types** in PostgreSQL (UUID, JSONB, ARRAY, TIMESTAMPTZ, INET) go far beyond standard SQL and should be chosen to match the domain precisely. Using TIMESTAMPTZ instead of TIMESTAMP prevents timezone-related bugs. Using UUID instead of SERIAL prevents ID guessing in APIs. Using JSONB for semi-structured metadata avoids EAV complexity while maintaining queryability.

- **Constraints** (NOT NULL, UNIQUE, CHECK, EXCLUDE) encode business rules directly in the schema, preventing invalid data at the database level. A CHECK constraint like `CHECK (price > 0)` is more reliable than application-level validation because it cannot be bypassed by direct SQL access, data migrations, or bugs in validation code. Constraints are the last line of defense for data integrity.

- **Denormalization** intentionally introduces redundancy for read performance, trading write complexity for faster queries. Common denormalization techniques include materialized views, summary tables, and redundant columns. The decision to denormalize should be backed by query performance data showing that normalization is the bottleneck, not speculation.

- **Entity-Relationship (ER) modeling** is the design phase that maps domain concepts to tables, columns, and relationships before writing DDL. ER diagrams communicate the schema visually and are invaluable for design reviews. The notation captures cardinality (one-to-one, one-to-many, many-to-many) and participation constraints (mandatory vs. optional relationships).

## Diagram

An entity-relationship model for an e-commerce schema shows how a many-to-many relationship between orders and products is resolved through a junction table.

```mermaid
erDiagram
    CUSTOMER ||--o{ ORDERS : places
    ORDERS ||--|{ ORDER_ITEM : contains
    PRODUCT ||--o{ ORDER_ITEM : "appears in"
    CUSTOMER {
        uuid id PK
        text email UK
        timestamptz created_at
    }
    ORDERS {
        uuid id PK
        uuid customer_id FK
        text status
        timestamptz placed_at
    }
    ORDER_ITEM {
        uuid order_id PK, FK
        uuid product_id PK, FK
        int quantity
        int unit_price_cents
    }
    PRODUCT {
        uuid id PK
        text name
        int price_cents
    }
```

## Sample Code

This DDL normalizes the e-commerce model to 3NF and uses PostgreSQL types and constraints to enforce business rules in the schema.

```sql
CREATE TABLE customers (
    id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    email      text NOT NULL UNIQUE,
    created_at timestamptz NOT NULL DEFAULT now()   -- TIMESTAMPTZ avoids timezone bugs
);

CREATE TABLE products (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name        text NOT NULL,
    price_cents integer NOT NULL CHECK (price_cents > 0),
    attributes  jsonb NOT NULL DEFAULT '{}'          -- semi-structured metadata without EAV
);

CREATE TABLE orders (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    customer_id uuid NOT NULL REFERENCES customers(id),
    status      text NOT NULL CHECK (status IN ('pending', 'paid', 'shipped', 'cancelled')),
    placed_at   timestamptz NOT NULL DEFAULT now()
);

-- Junction table resolves the many-to-many between orders and products
CREATE TABLE order_items (
    order_id         uuid NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
    product_id       uuid NOT NULL REFERENCES products(id),
    quantity         integer NOT NULL CHECK (quantity > 0),
    unit_price_cents integer NOT NULL CHECK (unit_price_cents > 0),  -- price at purchase time
    PRIMARY KEY (order_id, product_id)
);

-- Index the foreign key that Postgres does not index automatically
CREATE INDEX idx_orders_customer ON orders (customer_id, placed_at DESC);

-- Deliberate denormalization: a read-optimized summary kept fresh on a schedule
CREATE MATERIALIZED VIEW order_totals AS
SELECT o.id AS order_id, o.customer_id,
       sum(i.quantity * i.unit_price_cents) AS total_cents
FROM orders o JOIN order_items i ON i.order_id = o.id
GROUP BY o.id, o.customer_id;
```

## Enforce the grain of enrollment

A student may enroll in several courses, but only once per course. A composite key encodes that rule across concurrent callers. The fixture deliberately repeats one enrollment.

```python
import sqlite3
db = sqlite3.connect(":memory:")
db.execute("CREATE TABLE enrolled(student INT NOT NULL, course INT NOT NULL, PRIMARY KEY(student, course))")
for pair in [(1, 2), (1, 3), (1, 2)]:
    try:
        db.execute("INSERT INTO enrolled VALUES (?, ?)", pair)
    except sqlite3.IntegrityError:
        print("duplicate", pair)
```

```text
duplicate (1, 2)
```

## Common Interview Questions

- Explain the three normal forms with examples. When would you stop at 2NF instead of going to 3NF?
- When would you denormalize a schema, and what risks does denormalization introduce?
- How do you model a many-to-many relationship in a relational database?
- What is the difference between TIMESTAMP and TIMESTAMPTZ in PostgreSQL, and when does it matter?
- How would you design the schema for an e-commerce system with products, orders, and customers?

## Real-World Examples

- **Shopify's relational model:** Shopify uses MySQL (and increasingly PostgreSQL) with a carefully normalized schema for core entities (shops, products, orders, customers) and denormalized views for performance-critical read paths like the storefront.
- **GitHub's database design:** GitHub stores repositories, issues, pull requests, and comments in a relational database (MySQL). Their schema evolved over years with careful attention to normalization for write correctness and denormalization for read-heavy pages.
- **Instagram's PostgreSQL usage:** Instagram runs one of the largest PostgreSQL deployments, using features like JSONB for flexible metadata, partial indexes for efficient queries, and native table partitioning for scaling large tables.

## Review questions

**1. Why avoid uniqueness on student alone?**

It would reject the second course.

**2. How do retakes change the design?**

Include a term or attempt ID in the key. Keep the enrollment distinct from the underlying course.

## Useful Links

- [PostgreSQL Documentation — Data Definition](https://www.postgresql.org/docs/current/ddl.html)
- [Wikipedia — Database Normalization](https://en.wikipedia.org/wiki/Database_normalization)
- [PostgreSQL Tutorial — Complete PostgreSQL Tutorial](https://www.postgresqltutorial.com/)
- [Use The Index, Luke — SQL Indexing and Tuning](https://use-the-index-luke.com/)
- [Citus Data — Designing Your PostgreSQL Schema](https://www.citusdata.com/blog/2017/09/29/what-performance-can-you-expect-from-postgres/)
