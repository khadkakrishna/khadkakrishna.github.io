# Week 1 — Data Architecture & Modeling

> **Theme:** Build a rock-solid foundation in data modeling paradigms and architectural thinking  
> **Schedule:** 8 hours/day, Monday–Friday | Weekend project sessions  
> **Tools needed:** PostgreSQL (local), dbdiagram.io or draw.io, pen & paper

---

## Day 1 (Mon) — Role of the Data Architect & Enterprise Data Strategy

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** What is Data Architecture? Read DAMA-DMBOK2 Chapter 1 — understand the 11 knowledge areas of data management. Define the difference between Data Architect, Data Engineer, Analytics Engineer, and Data Scientist roles. |
| **Hour 2** | 60 min | **Theory:** Enterprise Data Strategy — study the pillars: data governance, data quality, data integration, master data management, metadata management. Read "Fundamentals of Data Engineering" Ch.1–2 (Reis & Housley). |
| **Hour 3** | 60 min | **Theory:** Data Architecture Frameworks — TOGAF data architecture, Zachman Framework overview. Understand how data architecture fits into enterprise architecture. Study reference architectures from major cloud providers. |
| **Hour 4** | 60 min | **Theory:** Data Lifecycle — ingestion → storage → transformation → serving → archival. Understand the concept of data lineage, data provenance, and metadata. Study data cataloging concepts. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Map out a fictional company's data landscape. Identify all data sources (CRM, ERP, web analytics, IoT sensors, third-party APIs). Create a data source inventory spreadsheet. |
| **Hour 6** | 60 min | **Hands-on:** Draw a high-level architecture diagram using draw.io — show data flow from sources through processing to consumers. Include batch and real-time paths. |
| **Hour 7** | 60 min | **Hands-on:** Create a data governance charter document for the fictional company. Define data ownership, stewardship roles, quality KPIs, and classification levels (public, internal, confidential, restricted). |
| **Hour 8** | 60 min | **Review & Notes:** Summarize key concepts in your own words. Create flashcards for key terms: data steward, data owner, metadata, lineage, provenance, MDM. Write down 5 questions you still have. |

### Resources
- 📖 *Fundamentals of Data Engineering* — Ch. 1–2 (Reis & Housley)
- 📖 *DAMA-DMBOK2* — Ch. 1: Data Management Overview
- 🎥 [What Does a Data Architect Do?](https://www.youtube.com/results?search_query=what+does+a+data+architect+do) — YouTube
- 🔗 [TOGAF Data Architecture](https://pubs.opengroup.org/togaf-standard/)
- 🔗 [AWS Well-Architected Data Analytics Lens](https://docs.aws.amazon.com/wellarchitected/latest/analytics-lens/analytics-lens.html)

---

## Day 2 (Tue) — Relational Data Modeling Fundamentals

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** Entity-Relationship (ER) modeling fundamentals. Entities, attributes (simple, composite, derived, multi-valued), primary keys, foreign keys. Study Chen notation vs. Crow's Foot notation. |
| **Hour 2** | 60 min | **Theory:** Relationships — one-to-one, one-to-many, many-to-many. Cardinality and participation constraints (total vs. partial). Weak entities and identifying relationships. Recursive relationships. |
| **Hour 3** | 60 min | **Theory:** Normalization deep dive — 1NF (atomic values), 2NF (no partial dependencies), 3NF (no transitive dependencies), BCNF (every determinant is a candidate key). Study functional dependencies and Armstrong's axioms. |
| **Hour 4** | 60 min | **Theory:** Beyond BCNF — 4NF (no multi-valued dependencies), 5NF (no join dependencies). Denormalization: when and why. Trade-offs between normalization and query performance. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Design an ER diagram for an e-commerce platform. Entities: User, Product, Category, Order, OrderItem, Review, Address, Payment. Define all relationships and cardinalities using Crow's Foot notation on dbdiagram.io. |
| **Hour 6** | 60 min | **Hands-on:** Normalize the e-commerce schema step by step. Start with a denormalized flat table, then progressively normalize to 1NF → 2NF → 3NF → BCNF. Document each step and the functional dependencies resolved. |
| **Hour 7** | 60 min | **Hands-on:** Implement the normalized schema in PostgreSQL. Write CREATE TABLE statements with proper constraints (PK, FK, UNIQUE, CHECK, NOT NULL, DEFAULT). Insert sample data (20+ rows per table). |
| **Hour 8** | 60 min | **Practice & Review:** Write 10 SQL queries against your schema: joins across 3+ tables, aggregations, subqueries. Identify any design issues. Review: could you explain normalization to a junior engineer? Write a 1-page summary. |

### Resources
- 📖 *Database Design for Mere Mortals* — Michael Hernandez (Ch. 1–8)
- 📖 *Fundamentals of Data Engineering* — Ch. 6: Storage
- 🎥 [Database Normalization Explained](https://www.youtube.com/results?search_query=database+normalization+explained) — YouTube
- 🔗 [dbdiagram.io](https://dbdiagram.io/) — Free ER diagram tool
- 🔗 [PostgreSQL Tutorial](https://www.postgresqltutorial.com/)
- 📝 Practice: [HackerRank SQL](https://www.hackerrank.com/domains/sql) — Basic & Intermediate

---

## Day 3 (Wed) — Dimensional Modeling (Kimball Methodology)

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** Introduction to dimensional modeling — Ralph Kimball's approach. OLTP vs. OLAP. Why dimensional models exist: query performance, business user accessibility. The dimensional modeling lifecycle. |
| **Hour 2** | 60 min | **Theory:** Fact tables deep dive — grain definition (most critical decision), types of facts (additive, semi-additive, non-additive). Fact table types: transaction fact, periodic snapshot, accumulating snapshot, factless fact tables. |
| **Hour 3** | 60 min | **Theory:** Dimension tables deep dive — descriptive attributes, dimension hierarchies, degenerate dimensions, junk dimensions, role-playing dimensions. Slowly Changing Dimensions: Type 0 (fixed), Type 1 (overwrite), Type 2 (history tracking with surrogate keys), Type 3 (previous value column), Type 4 (mini-dimension), Type 6 (hybrid). |
| **Hour 4** | 60 min | **Theory:** Star schema vs. Snowflake schema — structure, trade-offs, query performance implications. The enterprise data bus matrix and conformed dimensions. Bridge tables for multi-valued dimensions. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Design a star schema for a retail sales data warehouse. Define the grain: one row per product per transaction. Design fact_sales with measures: quantity, unit_price, discount, total_amount, cost. Design dimensions: dim_date, dim_product, dim_store, dim_customer, dim_promotion. |
| **Hour 6** | 60 min | **Hands-on:** Implement SCD Type 2 for dim_customer. Add surrogate_key, effective_date, end_date, is_current columns. Write SQL to handle new customers, changed customers (new row + close old row), and unchanged customers. |
| **Hour 7** | 60 min | **Hands-on:** Implement the full star schema in PostgreSQL. Load sample data (generate with Python/Faker or use sample datasets). Write 5 analytical queries: sales by region over time, top products, customer segmentation, YoY comparison. |
| **Hour 8** | 60 min | **Practice & Review:** Build the enterprise data bus matrix for a retail company with 4 business processes (sales, inventory, purchasing, returns). Identify conformed dimensions. Summarize Kimball's 4-step design process in your notes. |

### Resources
- 📖 *The Data Warehouse Toolkit* — Ralph Kimball (Ch. 1–4) ⭐ Essential
- 📖 *Star Schema: The Complete Reference* — Christopher Adamson
- 🎥 [Kimball Dimensional Modeling](https://www.youtube.com/results?search_query=kimball+dimensional+modeling+tutorial) — YouTube
- 🔗 [Kimball Group Design Tips](https://www.kimballgroup.com/data-warehouse-business-intelligence-resources/kimball-techniques/dimensional-modeling-techniques/)
- 🔗 [SCD Types Explained](https://en.wikipedia.org/wiki/Slowly_changing_dimension)
- 📝 Practice: Design star schemas for 3 different industries (healthcare, banking, e-commerce)

---

## Day 4 (Thu) — Data Vault 2.0 & Inmon Approach

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** Bill Inmon's Corporate Information Factory (CIF). Top-down approach: enterprise data warehouse → data marts. 3NF enterprise data warehouse design. Compare Inmon's philosophy vs. Kimball's bottom-up approach. |
| **Hour 2** | 60 min | **Theory:** Data Vault 2.0 fundamentals — created by Dan Linstedt. The three core entity types: **Hubs** (business keys), **Links** (relationships), **Satellites** (descriptive context with history). Hash keys and load dates. |
| **Hour 3** | 60 min | **Theory:** Advanced Data Vault concepts — same-as links, hierarchical links, non-historized links. Point-in-time (PIT) tables and bridge tables for query performance. Business Vault: calculated satellites, computed values. Data Vault loading patterns: parallel loading, multi-active satellites. |
| **Hour 4** | 60 min | **Theory:** Comparing approaches — Kimball vs. Inmon vs. Data Vault decision framework. When to use each: agility requirements, team size, data complexity, regulatory needs. Hybrid approaches in practice. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Convert the retail star schema from Day 3 into a Data Vault model. Identify business keys → create hubs (hub_customer, hub_product, hub_store). Create links (link_sale connecting hubs). Create satellites (sat_customer_details, sat_product_details). |
| **Hour 6** | 60 min | **Hands-on:** Implement the Data Vault model in PostgreSQL. Write CREATE TABLE statements with hash keys (MD5/SHA-256), load_date, record_source columns. Implement the loading pattern: stage → hub → link → satellite. |
| **Hour 7** | 60 min | **Hands-on:** Load sample data into the Data Vault. Write SQL to handle: new records, changed records (new satellite rows), deleted records (soft delete satellites). Create a PIT table for dim_customer to simplify queries. |
| **Hour 8** | 60 min | **Practice & Review:** Write a comparison document: Kimball vs. Data Vault for 3 scenarios (startup analytics, regulated enterprise, IoT platform). Include pros, cons, and your recommendation for each. Update flashcards. |

### Resources
- 📖 *Building a Scalable Data Warehouse with Data Vault 2.0* — Dan Linstedt & Michael Olschimke
- 📖 *The Data Warehouse Toolkit* — Kimball (for comparison)
- 🎥 [Data Vault 2.0 Explained](https://www.youtube.com/results?search_query=data+vault+2.0+explained) — YouTube
- 🔗 [Data Vault Alliance](https://datavaultalliance.com/)
- 🔗 [Inmon vs Kimball vs Data Vault](https://www.analytics.today/blog/inmon-vs-kimball)
- 📝 [Data Vault dbt Package](https://github.com/Datavault-UK/automate-dv)

---

## Day 5 (Fri) — Advanced Modeling Patterns & Specialized Models

### Schedule

| Time Block | Duration | Activity |
|------------|----------|----------|
| **Hour 1** | 60 min | **Theory:** Wide tables and One Big Table (OBT) pattern. When denormalization wins: analytics workloads on columnar stores. Pre-joined, pre-aggregated tables. Trade-offs: storage cost vs. query simplicity. OBT in modern data warehouses (Snowflake, BigQuery). |
| **Hour 2** | 60 min | **Theory:** Activity schema pattern — modeling user events and clickstreams. Event modeling: subject-verb-object pattern. Activity streams and the activity schema (entity_id, activity, timestamp, feature_json). Compare with traditional dimensional models for event data. |
| **Hour 3** | 60 min | **Theory:** Temporal data modeling — valid time (business time) vs. transaction time (system time). Bi-temporal tables: tracking both when something was true in reality AND when it was recorded. Allen's interval algebra for temporal queries. AS OF queries and temporal joins. |
| **Hour 4** | 60 min | **Theory:** Graph data modeling — property graph model (nodes, edges, properties). When to use graph models: social networks, fraud detection, knowledge graphs, recommendation engines. Neo4j and Amazon Neptune. Introduction to RDF and knowledge graphs. |
| **Break** | 30 min | — |
| **Hour 5** | 60 min | **Hands-on:** Design a temporal order tracking model. Create tables with valid_from, valid_to (business time) and sys_start, sys_end (system time). Implement bi-temporal tracking for an order's lifecycle (placed → confirmed → shipped → delivered → returned). |
| **Hour 6** | 60 min | **Hands-on:** Implement the bi-temporal model in PostgreSQL. Write queries: "What was the order status on date X?" (point-in-time query), "When did we learn about status change Y?" (transaction-time query), "Show me the full history of corrections." |
| **Hour 7** | 60 min | **Hands-on:** Design and implement an activity schema for a SaaS product. Model events: user_signup, page_view, feature_use, subscription_change. Use JSONB for flexible feature columns. Write analytical queries: user journey analysis, feature adoption funnel, cohort retention. |
| **Hour 8** | 60 min | **Practice & Review:** Create a decision matrix: for a given business scenario, which modeling pattern fits best? Cover 5 scenarios: IoT telemetry, financial trading, social media, healthcare records, supply chain. Write your Week 1 daily summary. |

### Resources
- 📖 *Designing Data-Intensive Applications* — Martin Kleppmann (Ch. 2: Data Models)
- 📖 *Graph Databases* — Ian Robinson, Jim Webber (O'Reilly, free online)
- 🎥 [One Big Table Pattern](https://www.youtube.com/results?search_query=one+big+table+data+modeling) — YouTube
- 🎥 [Temporal Data Modeling](https://www.youtube.com/results?search_query=bi-temporal+data+modeling) — YouTube
- 🔗 [Activity Schema Spec](https://github.com/ActivitySchema/ActivitySchema)
- 🔗 [Neo4j Graph Data Modeling](https://neo4j.com/developer/data-modeling/)
- 📝 Practice: Model a movie recommendation system using both star schema and graph model

---

## Weekend — Review & Capstone Mini-Project

### Saturday (4–6 hours) — Build

**Project: Design a Complete Data Model for a Ride-Sharing Application**

| Time Block | Activity |
|------------|----------|
| **Hours 1–2** | Requirements gathering: List all business processes (ride booking, driver matching, pricing, payments, ratings, surge pricing). Identify all entities and their relationships. Define business questions the model must answer. |
| **Hours 3–4** | OLTP schema design: Normalized (3NF) operational database. Include: users, drivers, vehicles, rides, ride_events, payments, ratings, locations, promotions. Implement in PostgreSQL with constraints. |
| **Hours 5–6** | OLAP schema design: Dimensional model (star schema) for analytics. fact_ride, fact_payment, dim_rider, dim_driver, dim_location, dim_date, dim_time, dim_vehicle. Include SCD Type 2 for dim_driver (status changes). |

### Sunday (3–4 hours) — Document & Review

| Time Block | Activity |
|------------|----------|
| **Hours 1–2** | Documentation: Write up all design decisions and trade-offs. Create an architecture diagram showing OLTP → ETL → OLAP flow. Build the enterprise data bus matrix. |
| **Hours 3–4** | Week 1 retrospective: Review all notes, fill knowledge gaps. Quiz yourself on key concepts. Prepare for Week 2 by installing PostgreSQL, setting up sample databases. |

---

## Week 1 Checklist

- [ ] Can explain the difference between Data Architect, Data Engineer, and Analytics Engineer
- [ ] Can design a normalized ER model up to BCNF
- [ ] Can design a Kimball star schema with proper grain definition
- [ ] Can implement SCD Type 2 in SQL
- [ ] Can explain Data Vault 2.0 hubs, links, and satellites
- [ ] Understand when to use Kimball vs. Inmon vs. Data Vault
- [ ] Can design bi-temporal tables and write point-in-time queries
- [ ] Completed the ride-sharing data model capstone project
- [ ] Created flashcards for all key terms
- [ ] All schemas implemented in PostgreSQL with sample data

---

## Choose the grain before a join

An order has two lines and three payments. Joining both child tables through the order ID yields six rows. Every line appears once per payment, inflating revenue even though every foreign key is valid.

```python
lines = [40, 60]
payments = [20, 30, 50]
joined = [(l, p) for l in lines for p in payments]
print(len(joined), sum(l for l, p in joined))
print(sum(lines), sum(payments))
```

```text
6 300
100 100
```

## Scenario-Based Interview Questions — Week 1

### Q1. You're designing the data model for a new e-commerce marketplace. The product team tells you that a single product can belong to multiple categories, and categories form a hierarchy (e.g., Electronics → Phones → Smartphones). How would you model this?

**Answer:** I would use a **closure table** or **adjacency list** pattern for the category hierarchy combined with a **many-to-many bridge table** for product-category assignments.

- `categories` table: `category_id (PK)`, `category_name`, `parent_category_id (FK → categories)` — adjacency list for the hierarchy.
- `product_categories` bridge table: `product_id (FK)`, `category_id (FK)` — supports many-to-many.
- For fast hierarchical queries (e.g., "all products in Electronics and its sub-categories"), I'd add a `category_closure` table: `ancestor_id`, `descendant_id`, `depth` — this allows a single join to find all descendants at any depth.
- Alternative: If the hierarchy is shallow and stable (≤4 levels), a **materialized path** column (`/1/5/12/`) with LIKE queries can be simpler.
- In the data warehouse, I'd flatten this into a **dimension table** with level columns: `dim_category (level1_name, level2_name, level3_name)` for easy BI tool consumption.

---

### Q2. Your company's data warehouse uses a star schema with a `fact_orders` table. The business wants to track order status changes over time (placed → paid → shipped → delivered → returned). How would you model this?

**Answer:** I would create an **accumulating snapshot fact table** called `fact_order_lifecycle`:

- **Grain:** One row per order.
- **Date FKs:** `order_placed_date_key`, `payment_received_date_key`, `shipped_date_key`, `delivered_date_key`, `returned_date_key` — each initially NULL, populated as the order progresses.
- **Lag measures:** `days_to_payment`, `days_to_ship`, `days_to_deliver` — computed as differences between milestone dates.
- **Current status:** `current_status` column updated as the order moves through stages.

This differs from a **transaction fact** (one row per event) or **periodic snapshot** (one row per order per day). The accumulating snapshot is ideal because the business cares about the complete lifecycle and time between milestones. I'd also keep a separate `fact_order_events` transaction fact table for detailed event-level analysis (e.g., "how many orders were shipped today?").

---

### Q3. A retail company has 500 stores and wants to track inventory levels daily. They also want to query "what was the inventory of product X at store Y on any historical date." What fact table type do you recommend?

**Answer:** A **periodic snapshot fact table** — `fact_daily_inventory`:

- **Grain:** One row per product per store per day.
- **Dimensions:** `dim_date`, `dim_product`, `dim_store`.
- **Facts:** `quantity_on_hand` (semi-additive — can sum across products and stores but NOT across dates), `quantity_on_order`, `quantity_reserved`, `days_of_supply`.
- Semi-additive handling: For a "total inventory on Jan 15" query, I'd sum across products/stores for that one date. For "average inventory over January," I'd average the daily snapshots.
- **Storage consideration:** 500 stores × 10,000 products × 365 days = ~1.8B rows/year. I'd partition by date (monthly) and cluster by store_id. In a columnar warehouse like Snowflake, compression makes this very manageable (~50–100GB/year).

---

### Q4. You're asked to implement SCD Type 2 for a customer dimension. A customer moves from New York to San Francisco. Walk through exactly what happens in the database.

**Answer:** Before the change, the `dim_customer` table has:

| surrogate_key | customer_id | name | city | effective_date | end_date | is_current |
|---|---|---|---|---|---|---|
| 1001 | C-123 | Jane Doe | New York | 2023-01-15 | 9999-12-31 | true |

When the address change is detected (via CDC or batch comparison):

**Step 1:** Close the current record — update the existing row:
```sql
UPDATE dim_customer SET end_date = '2024-03-10', is_current = false WHERE surrogate_key = 1001;
```

**Step 2:** Insert a new record with new values:
```sql
INSERT INTO dim_customer (surrogate_key, customer_id, name, city, effective_date, end_date, is_current)
VALUES (1002, 'C-123', 'Jane Doe', 'San Francisco', '2024-03-10', '9999-12-31', true);
```

Now `fact_orders` rows with `customer_key = 1001` are associated with "New York" Jane, and new orders get `customer_key = 1002` (San Francisco). This preserves historical accuracy: "Orders placed while Jane lived in New York" returns correct results. The `customer_id` natural key still links all versions of the same customer.

---

### Q5. Your team is debating between Kimball star schema and Data Vault 2.0 for a new enterprise data warehouse. The company is in a regulated industry (banking) with 50+ source systems that change frequently. What do you recommend and why?

**Answer:** I'd recommend **Data Vault 2.0** for the raw/integration layer, with **Kimball star schemas** for the presentation/consumption layer. Reasoning:

**Why Data Vault for integration:**
- **50+ source systems with frequent changes:** Data Vault's hub-satellite structure handles source changes gracefully — adding a new source just means adding new satellite records, not restructuring the model.
- **Regulated industry:** Data Vault preserves full history by default (every satellite row is timestamped and source-tagged), providing the audit trail regulators require.
- **Parallel loading:** Hubs, links, and satellites can be loaded independently, enabling high-throughput parallel ETL.
- **Agility:** No restructuring needed when business rules change — those are applied in the Business Vault layer.

**Why Kimball for consumption:**
- Business users and BI tools perform best with denormalized star schemas.
- Star schemas are intuitive for analysts who think in terms of measures and dimensions.

**Architecture:** Sources → Stage → Raw Data Vault (hubs, links, satellites) → Business Vault (computed satellites, bridge tables) → Information Marts (star schemas for specific business processes). This is the hybrid approach most large enterprises use.

---

### Q6. A data analyst reports that the same customer appears in two different rows in a report with different addresses. The analyst expected one row per customer. What's likely happening and how do you fix the report?

**Answer:** This is almost certainly an **SCD Type 2** dimension causing a fan-out in the join. The `dim_customer` table has multiple rows for the same customer (historical versions), and the fact table is joining to all of them.

**Root cause diagnosis:**
```sql
SELECT customer_id, COUNT(*) FROM dim_customer GROUP BY customer_id HAVING COUNT(*) > 1;
```

**Fixes depending on the business need:**
1. **Current state only:** Add `WHERE is_current = true` to the dimension join. This gives one row per customer with their latest attributes.
2. **Point-in-time accuracy:** Join using the fact's date falling between `effective_date` and `end_date`:

   ```sql
   JOIN dim_customer d ON f.customer_key = d.surrogate_key
   -- OR for natural key joins:
   JOIN dim_customer d ON f.customer_id = d.customer_id
     AND f.order_date BETWEEN d.effective_date AND d.end_date
   ```
3. **Educate the analyst:** Explain why the dimension has multiple rows and when to use `is_current` vs. date-range joins. This is a common SCD Type 2 pitfall — the ETL is working correctly, the query needs to account for history.

---

### Q7. You're modeling a university enrollment system. A student can enroll in many courses, a course can have many students, and each enrollment has a grade. Additionally, a course can have prerequisite courses. How do you model this?

**Answer:**

**Entities and relationships:**
- `students (student_id PK, name, email, enrollment_date)`
- `courses (course_id PK, course_name, department, credits)`
- `enrollments (enrollment_id PK, student_id FK, course_id FK, semester, year, grade)` — resolves the M:N between students and courses, with grade as an intersection attribute.
- `course_prerequisites (course_id FK, prerequisite_course_id FK, PK(course_id, prerequisite_course_id))` — self-referencing M:N on courses (recursive relationship).

**Key design decisions:**
- `enrollments` is a **fact table** in dimensional terms — the grain is one row per student per course per semester.
- `course_prerequisites` is a **self-referencing many-to-many** — both FKs point to `courses`.
- To query "all prerequisites for Advanced DB including transitive prerequisites" (i.e., prerequisites of prerequisites), I'd use a **recursive CTE**.
- For the warehouse, I'd create a **bridge table** `bridge_prerequisites` with a `prerequisite_chain` field for easy filtering.

---

### Q8. Your company acquires another company. You need to integrate their customer data into your data warehouse. Their customer IDs overlap with yours (both use sequential integers). How do you handle this?

**Answer:** This is a classic **surrogate key** and **data integration** problem:

1. **Never use natural keys as warehouse PKs** — this is exactly why Kimball advocates surrogate keys. My `dim_customer` already uses `surrogate_key` (auto-increment or hash), with `customer_id` as a natural key.

2. **Add a source system identifier:**

   ```sql
   ALTER TABLE dim_customer ADD COLUMN source_system VARCHAR(50);
   -- Existing: source_system = 'company_a'
   -- Acquired: source_system = 'company_b'
   ```

3. **Create a composite natural key:** `(source_system, customer_id)` — this guarantees uniqueness even with overlapping IDs.

4. **Customer matching/deduplication:** Run a matching process to identify the same real-world customer in both systems (match on email, phone, name+address). Create a `master_customer_id` that links matched records. This is an **MDM (Master Data Management)** problem.

5. **In Data Vault terms:** Both source customers get their own `hub_customer` records (different business keys: `company_a|12345` vs. `company_b|12345`). A **same-as link** connects matched customers. Each source feeds its own satellite.

---

### Q9. You're designing a fact table for a banking system. A customer transfers $500 from their checking account to their savings account. How many fact rows does this create and what do they look like?

**Answer:** This creates **two fact rows** in `fact_account_transactions` (or possibly three, depending on the grain):

| transaction_id | account_key | transaction_type | amount | balance_after |
|---|---|---|---|---|
| TXN-001a | checking_acct_key | DEBIT | -500.00 | 4,500.00 |
| TXN-001b | savings_acct_key | CREDIT | +500.00 | 10,500.00 |

**Key modeling decisions:**
- **Grain:** One row per account per transaction — not one row per transfer. A transfer is a business concept that touches two accounts.
- **Amount sign convention:** Debits are negative, credits are positive. This makes SUM(amount) give the correct net change.
- **Transfer linkage:** Both rows share a `transfer_group_id` (degenerate dimension) so they can be linked. Alternatively, a separate `fact_transfers` table with source/destination accounts.
- **Balance after:** This is a **semi-additive** fact — it's meaningful for one account at one point in time, but you can't sum balances across accounts for a "total balance" (that would double-count inter-account transfers). Instead, use the latest balance per account.
- **Regulatory note:** Banks must maintain double-entry bookkeeping — every debit has a corresponding credit. The two-row design naturally enforces this.

---

### Q10. The marketing team wants a "Customer 360" view that combines data from CRM (Salesforce), web analytics (Google Analytics), support tickets (Zendesk), and the transactional database. How do you architect this?

**Answer:**

**Architecture — Identity Resolution + Conformed Dimension:**

1. **Ingestion:** Fivetran/Airbyte for SaaS sources (Salesforce, GA, Zendesk) → raw tables in the warehouse. Custom CDC for the transactional DB → warehouse.

2. **Identity resolution:** The core challenge is matching the same person across systems with different identifiers:
   - Salesforce: `salesforce_contact_id`, email
   - GA: `ga_client_id` (cookie-based), user_id (if logged in)
   - Zendesk: `zendesk_user_id`, email
   - Transactional DB: `customer_id`, email

   Create a `map_customer_identity` table that links all identifiers to a single `master_customer_id`. Match on: email (exact), phone (normalized), name + address (fuzzy). Use deterministic matching first, then probabilistic for harder cases.

3. **Conformed customer dimension:**

   ```sql
   dim_customer_360 (
     master_customer_id, -- unified ID
     name, email, phone, -- golden record (pick best source per attribute)
     salesforce_contact_id, ga_client_id, zendesk_user_id, customer_id,
     first_purchase_date, lifetime_value, -- from transactional DB
     lead_score, account_owner, -- from Salesforce
     total_support_tickets, avg_resolution_time, -- from Zendesk
     last_website_visit, pages_per_session -- from GA
   )
   ```

4. **Materialization:** This is a dbt mart model that joins across staging models from all four sources. Refresh daily. Use incremental materialization with `master_customer_id` as the unique key.

---

### Q11. You have a `dim_date` table. What columns would you include beyond the obvious date, month, year? Why?

**Answer:** A well-designed `dim_date` includes 30+ columns for analytical convenience:

**Standard hierarchies:** `date_key (PK, int YYYYMMDD)`, `full_date`, `day_of_week (1-7)`, `day_name`, `day_of_month`, `day_of_year`, `week_of_year (ISO)`, `month_number`, `month_name`, `month_short_name`, `quarter`, `year`, `year_month (202401)`, `year_quarter (2024Q1)`.

**Business calendar:** `is_weekend`, `is_weekday`, `is_holiday`, `holiday_name`, `is_business_day`, `fiscal_year`, `fiscal_quarter`, `fiscal_month` — critical for companies whose fiscal year doesn't align with the calendar year.

**Relative flags (updated daily by a job):** `is_current_day`, `is_current_month`, `is_prior_month`, `is_ytd (year to date)`, `days_ago` — these make BI filters trivial: `WHERE is_current_month = true`.

**Analytics helpers:** `week_start_date (Monday)`, `week_end_date`, `month_start_date`, `month_end_date`, `prior_year_same_day` (for YoY comparison), `days_in_month`.

**Why so many columns?** BI tools filter and group by these columns. Without them, analysts write complex date functions in every query. A rich date dimension lets them simply drag "Quarter" into a pivot table or filter by "Is Holiday = Yes." It's one of the highest-ROI dimensions to build thoroughly.

---

### Q12. A healthcare company wants to track patient diagnoses. A patient can have multiple diagnoses at the same time, each diagnosis has a start date and potentially an end date, and diagnosis codes change over ICD version updates. How do you model this?

**Answer:** This requires a combination of **multi-valued dimensions** and **temporal tracking:**

**OLTP model:**
```
patients (patient_id PK, name, dob, ...)
diagnoses (diagnosis_id PK, patient_id FK, icd_code, icd_version, 
           diagnosis_date, resolution_date, diagnosing_physician_id FK,
           status ENUM('active','resolved','chronic'))
icd_codes (icd_code, icd_version, description, category, is_current)
```

**Warehouse model:**
- **Fact table:** `fact_patient_diagnosis` — grain: one row per patient per diagnosis per day (periodic snapshot) or per diagnosis event (transaction).
- **Bridge table for multi-valued:** `bridge_active_diagnoses` — for any given date, what diagnoses does a patient have? This links `dim_patient` to multiple `dim_diagnosis` rows. Include a `weighting_factor` (1/N where N = number of active diagnoses) to avoid double-counting in aggregations.
- **ICD code versioning:** `dim_icd_code` with SCD Type 2 tracks code changes across versions. Include a mapping table `icd_code_crosswalk` to map between ICD-9 and ICD-10.
- **Temporal queries:** "What were this patient's active diagnoses on March 1?" → filter `fact_patient_diagnosis` where `diagnosis_date <= '2024-03-01'` AND (`resolution_date IS NULL` OR `resolution_date > '2024-03-01'`).

---

### Q13. Your star schema has a `fact_sales` table with 2 billion rows. A dashboard query joining it with 5 dimensions is running slowly (45 seconds). Walk through your optimization approach.

**Answer:** Systematic optimization approach:

1. **Check the query plan** — identify the bottleneck: is it scan time? join time? aggregation? network transfer?

2. **Partition the fact table** by `order_date` (monthly range partitions). Most dashboard queries filter by date → partition pruning eliminates 90%+ of data scanned.

3. **Cluster/sort** by the most frequently filtered dimension key (e.g., `store_key` or `product_key`) within each partition.

4. **Pre-aggregate** — create a summary fact table at a higher grain. If the dashboard shows monthly revenue by region, create `fact_monthly_sales_by_region` (12 months × 50 regions = 600 rows vs. 2B).

5. **Materialized views** — in Snowflake/BigQuery, create auto-refreshing materialized views for the exact dashboard query patterns.

6. **Reduce dimension joins** — if you only need `store_name` from `dim_store`, consider denormalizing it into the fact table (trade-off: storage vs. query speed).

7. **Column pruning** — ensure `SELECT *` is not being used. Only select needed columns (columnar stores benefit massively from this).

8. **Warehouse sizing** — in Snowflake, try a larger warehouse (M or L) for the dashboard's virtual warehouse. In BigQuery, consider BI Engine for sub-second caching.

In my experience, steps 1 (partitioning) and 4 (pre-aggregation) together solve 90% of slow dashboard queries.

---

### Q14. You're asked to model a hotel reservation system. A reservation can include multiple rooms, each room has a rate that varies by date, and guests can modify or cancel reservations. What's your approach?

**Answer:**

**OLTP model (3NF):**
```
guests (guest_id PK, name, email, loyalty_tier)
reservations (reservation_id PK, guest_id FK, status, created_at, modified_at)
reservation_rooms (reservation_room_id PK, reservation_id FK, room_id FK, 
                   check_in_date, check_out_date)
room_rates (room_id FK, date, rate_amount, rate_type) -- one row per room per night
rooms (room_id PK, room_type, floor, capacity)
reservation_modifications (mod_id PK, reservation_id FK, mod_type, 
                           old_values JSONB, new_values JSONB, mod_timestamp)
```

**Warehouse model:**
- **`fact_reservation_room_night`** — grain: one row per reservation per room per night. This is the most granular grain and allows: revenue by night, occupancy by date, ADR (average daily rate) calculations.
- **`fact_reservation`** (accumulating snapshot) — grain: one row per reservation. Date keys: `booking_date_key`, `check_in_date_key`, `check_out_date_key`, `cancellation_date_key`. Measures: `total_revenue`, `nights_booked`, `modification_count`.
- **Dimensions:** `dim_room` (room type, capacity, floor, amenities), `dim_guest` (SCD Type 2 for loyalty tier changes), `dim_date`, `dim_rate_type`.
- **Modifications:** Tracked in `reservation_modifications` in OLTP. In the warehouse, modifications update the accumulating snapshot and are also available as a transaction fact for "modification rate" analysis.

---

### Q15. Your company stores user events in a normalized relational schema. The data science team says queries are too slow for their analytics and wants a wide denormalized table. The data engineering team says denormalization creates data quality issues. How do you resolve this?

**Answer:** Both teams have valid concerns. The resolution is a **layered architecture:**

1. **Keep the normalized OLTP schema** — this is the source of truth for data integrity, used by applications.

2. **Create a denormalized analytical table in the warehouse** (the "One Big Table" or OBT pattern). This is what data scientists query:

   ```sql
   -- dbt model: analytics.wide_user_events
   SELECT 
     e.event_id, e.event_type, e.timestamp,
     u.name, u.email, u.signup_date, u.plan_tier,
     p.product_name, p.category, p.price,
     s.session_id, s.device, s.browser, s.country
   FROM events e
   JOIN users u ON e.user_id = u.id
   JOIN products p ON e.product_id = p.id
   JOIN sessions s ON e.session_id = s.id
   ```

3. **Quality is maintained through dbt tests** on the wide table: uniqueness on event_id, not_null on required columns, referential integrity tests, accepted_values for event_type.

4. **Key principle:** Denormalization in the warehouse is not a data quality issue — it's a performance optimization. Quality issues arise from duplicating data in OLTP systems. In the warehouse, the wide table is a **derived artifact** built from the normalized source — if the source is correct, the derived table is correct (enforced by tests).

5. **Materialization:** Use `incremental` in dbt with `unique_key='event_id'` so it's efficient for daily updates.

---

### Q16. You need to design a schema for a multi-currency e-commerce platform. Products are priced in local currencies, but all financial reporting must be in USD. How do you handle this?

**Answer:**

**OLTP model:**
- Store transactions in the **original currency:** `orders.amount`, `orders.currency_code`.
- Maintain a `currency_exchange_rates` table: `(from_currency, to_currency, rate_date, exchange_rate)` — daily rates from an API (Open Exchange Rates, ECB).

**Warehouse model:**
- `fact_orders` includes **both amounts:**
  - `local_amount` — the actual transaction amount in the customer's currency.
  - `local_currency_code` — e.g., 'EUR', 'GBP'.
  - `usd_amount` — converted using the exchange rate on the order date.
  - `exchange_rate_used` — for auditability.

- **`dim_currency`:** `currency_code`, `currency_name`, `symbol`, `decimal_places`.

- **Exchange rate fact table:** `fact_daily_exchange_rates (date_key, from_currency, to_currency, rate)` — useful for "what if we'd used today's rate" analysis.

- **Conversion logic in dbt:**

  ```sql
  SELECT amount * exchange_rate AS usd_amount
  FROM stg_orders o
  JOIN dim_exchange_rates r 
    ON o.currency_code = r.from_currency 
    AND o.order_date = r.rate_date 
    AND r.to_currency = 'USD'
  ```

- **Important:** Revenue metrics (SUM of `usd_amount`) are semi-additive across currencies — you should only sum amounts already converted to a common currency. Never sum local amounts across different currencies.

---

### Q17. Your data warehouse has been running for 3 years. A new business unit is added with completely different data semantics — their "customer" is actually a "business account" with multiple users. How do you integrate them without breaking existing reports?

**Answer:**

**Approach: Conformed dimension with abstraction, NOT retrofitting:**

1. **Don't rename or restructure `dim_customer`** — existing reports and trained analysts depend on it.

2. **Create a new dimension `dim_account`** for the business unit, with `account_id`, `account_name`, `account_type`, `industry`, etc. Under each account: a bridge table `bridge_account_users` linking accounts to individual users.

3. **Create a conformed super-dimension `dim_party`** (following the Party model pattern):
   - `party_id (PK)`, `party_type ('individual', 'business_account')`, `party_name`
   - Both `dim_customer` and `dim_account` reference `dim_party`
   - Cross-business-unit reports join through `dim_party`

4. **Fact tables:** New business unit gets its own fact tables (`fact_account_transactions`). Cross-business reporting uses `dim_party` as the conformed dimension.

5. **dbt implementation:** Create a `dim_party` model that UNIONs customers and accounts:

   ```sql
   SELECT customer_id AS party_id, 'individual' AS party_type, name AS party_name FROM dim_customer WHERE is_current
   UNION ALL
   SELECT account_id AS party_id, 'business' AS party_type, account_name AS party_name FROM dim_account
   ```

6. **Key principle:** Add, don't modify. Extend the model rather than break existing contracts.

---

### Q18. You discover that your Data Vault hub_customer has been loaded with business keys from source system A, but system A occasionally reuses customer IDs (when a customer is deleted, the ID is recycled). How do you fix this?

**Answer:** This is a **business key integrity problem** — the most critical issue in Data Vault because hubs depend on stable, unique business keys.

**Immediate fix:**
1. Change the business key in the hub to a **composite key**: `(source_system + customer_id)` or `(customer_id + creation_date)` to ensure uniqueness.
2. Rehash all hash keys in the hub (since hash keys are derived from business keys).
3. Repoint all links and satellites to the corrected hub hash keys.
4. This requires a **full reload** of the affected hub, links, and satellites — a major operation.

**Prevention for the future:**
1. Never use recyclable IDs as business keys. If the source system recycles IDs, create a composite business key: `source_system || '|' || customer_id || '|' || creation_timestamp`.
2. Add a **data quality check at ingestion:** detect when a business key appears with different attributes than previously seen (e.g., same customer_id but different name/email → possible recycled ID).
3. Discuss with the source system team: request non-recyclable UUIDs instead of sequential integers.

**Lesson:** Business key selection is the most critical Data Vault design decision. Always validate that business keys are truly persistent and unique across time.

---

### Q19. A business user asks: "Show me all customers who bought product A and then bought product B within 30 days." How would you design the data model and write the query to support this efficiently?

**Answer:**

**Data model:** This is a **sequential event analysis** pattern. The standard star schema supports this, but needs the right grain:

- `fact_purchases` — grain: one row per customer per product per purchase date.
- Key columns: `customer_key`, `product_key`, `purchase_date_key`, `order_id`.

**Query using a self-join with window functions:**
```sql
WITH product_purchases AS (
  SELECT 
    customer_key,
    product_key,
    purchase_date,
    LEAD(product_key) OVER (PARTITION BY customer_key ORDER BY purchase_date) AS next_product,
    LEAD(purchase_date) OVER (PARTITION BY customer_key ORDER BY purchase_date) AS next_purchase_date
  FROM fact_purchases
  WHERE product_key IN (key_for_A, key_for_B)
)
SELECT DISTINCT customer_key
FROM product_purchases
WHERE product_key = key_for_A
  AND next_product = key_for_B
  AND DATEDIFF(day, purchase_date, next_purchase_date) <= 30;
```

**For frequent pattern mining queries,** I'd pre-compute a **customer journey table:**
```sql
fact_customer_product_sequence (
  customer_key, product_key, purchase_date, 
  sequence_number, -- nth purchase by this customer
  days_since_last_purchase, prev_product_key
)
```
This makes sequential analysis queries simple single-table scans.

---

### Q20. You're designing a dimensional model for an airline. A flight has a departure airport and an arrival airport. Both need to join to the same airport dimension. How do you handle this?

**Answer:** This is the **role-playing dimension** pattern:

```sql
-- Single physical dimension table
dim_airport (airport_key PK, airport_code, airport_name, city, country, timezone, latitude, longitude)

-- Fact table with two FKs to the same dimension
fact_flight (
  flight_key PK,
  departure_airport_key FK → dim_airport,
  arrival_airport_key FK → dim_airport,
  departure_date_key FK → dim_date,
  arrival_date_key FK → dim_date,  -- also role-playing!
  airline_key FK,
  passengers, revenue, flight_duration_minutes
)
```

**In SQL queries, alias the dimension:**
```sql
SELECT 
  dep.airport_name AS departure_airport,
  arr.airport_name AS arrival_airport,
  SUM(f.passengers) AS total_passengers
FROM fact_flight f
JOIN dim_airport dep ON f.departure_airport_key = dep.airport_key
JOIN dim_airport arr ON f.arrival_airport_key = arr.airport_key
GROUP BY dep.airport_name, arr.airport_name;
```

**In BI tools:** Create **views** or **virtual dimensions** named `dim_departure_airport` and `dim_arrival_airport`, both pointing to the same physical table. This makes the BI semantic layer clear. Same pattern applies to `dim_date` (departure date vs. arrival date) — two role-playing uses of the same dimension.

---

### Q21. Your team modeled a subscription SaaS product using a transaction fact table for subscription events (created, upgraded, downgraded, cancelled). The CFO now wants monthly recurring revenue (MRR) metrics. Can you use the existing model?

**Answer:** The transaction fact table captures **events** but not **state**. MRR requires knowing "how many active subscriptions at what price on the last day of each month" — this is a **periodic snapshot** problem.

**Solution: Build a `fact_mrr_monthly` periodic snapshot:**
```sql
-- dbt model
WITH subscription_months AS (
  SELECT 
    customer_id, subscription_id, plan_id,
    month_date,
    mrr_amount,
    CASE 
      WHEN prev_mrr IS NULL THEN 'new'
      WHEN mrr_amount > prev_mrr THEN 'expansion'
      WHEN mrr_amount < prev_mrr AND mrr_amount > 0 THEN 'contraction'
      WHEN mrr_amount = 0 AND prev_mrr > 0 THEN 'churn'
      WHEN mrr_amount > 0 AND prev_mrr = 0 THEN 'resurrection'
      ELSE 'retention'
    END AS mrr_movement_type
  FROM spine_joined_subscriptions
)
```

**Grain:** One row per subscription per month.
**Key insight:** You need a **date spine** (generate one row per month from min to max date) cross-joined with subscriptions, then filter to months where the subscription was active. This converts the event-based model to a state-based model. The transaction fact is used as an input to derive this snapshot — it's not replaced, it's complemented.

---

### Q22. You inherit a legacy data warehouse where everything is in 3NF (Inmon-style). Business users complain that queries require 15+ table joins. You can't rebuild from scratch. What do you do?

**Answer:** **Create a semantic/presentation layer without touching the existing model:**

1. **Build star schema views or materialized views** on top of the 3NF tables. Each view pre-joins the normalized tables into a denormalized star:

   ```sql
   CREATE MATERIALIZED VIEW mart_sales AS
   SELECT o.order_id, o.order_date, 
          c.customer_name, c.segment,
          p.product_name, p.category,
          s.store_name, s.region,
          oi.quantity, oi.unit_price, oi.quantity * oi.unit_price AS revenue
   FROM orders o
   JOIN order_items oi ON o.order_id = oi.order_id
   JOIN customers c ON o.customer_id = c.customer_id
   JOIN products p ON oi.product_id = p.product_id
   JOIN stores s ON o.store_id = s.store_id;
   ```

2. **Introduce dbt** as the transformation layer — models in `/models/marts/` that create star schemas from the 3NF sources. This is non-destructive: the 3NF tables remain as-is.

3. **Point BI tools at the mart views**, not the 3NF tables.

4. **Gradually migrate:** Over time, replace the most-used 3NF tables with proper dimensional models as source schemas change or new requirements arise.

**Key principle:** You don't need to choose between Inmon and Kimball — use Inmon for integration (which you already have) and Kimball for presentation (which you add on top).

---

### Q23. A fact table has a foreign key to a dimension, but sometimes the dimension key is unknown (e.g., an order with no customer account — guest checkout). How do you handle this?

**Answer:** Use a **default/unknown dimension row** — never allow NULL foreign keys in fact tables.

**Implementation:**
1. Insert a default row in `dim_customer` with a well-known surrogate key (e.g., `-1` or `0`):

   ```sql
   INSERT INTO dim_customer (surrogate_key, customer_id, name, ...) 
   VALUES (-1, 'UNKNOWN', 'Unknown/Guest Customer', ...);
   ```

2. In the ETL, map NULL or unresolvable customer references to surrogate_key `-1`:

   ```sql
   COALESCE(dim_customer.surrogate_key, -1) AS customer_key
   ```

3. **Why not NULL?** (a) INNER JOINs would drop fact rows with NULL FKs — silently losing data. (b) GROUP BY on NULL gives confusing results in some databases. (c) BI tools handle a "Unknown" dimension value better than NULL. (d) Referential integrity is maintained — every fact row joins to exactly one dimension row.

4. **Variations:** Some teams use `-1` for "Unknown" (we know the customer exists but can't identify them) and `-2` for "Not Applicable" (the concept doesn't apply, e.g., no customer for an internal inventory adjustment). This distinction improves analytical clarity.

---

### Q24. Your company uses a third-party SaaS tool that changes its API schema without notice. Last week they added new fields and renamed an existing field, breaking your ingestion pipeline. How do you design for resilience?

**Answer:**

**Defensive ingestion pattern:**

1. **Schema-on-read at Bronze layer:** Store the raw API response as-is (JSON/JSONB) in the Bronze layer. Never parse into rigid columns at ingestion time.

   ```sql
   raw_api_responses (response_id, endpoint, raw_json JSONB, ingested_at)
   ```

2. **Schema validation at Silver layer:** Use dbt or Great Expectations to validate the JSON structure before extracting into typed columns. If schema changes, the Bronze layer still has all data — only the Silver transformation needs updating.

3. **Explicit field extraction with fallbacks:**

   ```sql
   -- dbt model
   SELECT
     raw_json->>'customer_id' AS customer_id,
     COALESCE(raw_json->>'full_name', raw_json->>'name') AS customer_name,  -- handle rename
     raw_json->>'new_field' AS new_field  -- NULL until the field appears
   FROM raw_api_responses
   ```

4. **Schema change detection:** Run a daily check comparing the current response schema against the expected schema. Alert on: new fields (info), removed fields (warning), renamed/type-changed fields (critical).

5. **Contract with the vendor:** Request a versioned API (v1, v2) with a deprecation timeline. If not available, pin to a specific API version if the option exists.

---

### Q25. You're designing a data model for a supply chain system. A product is assembled from components, and each component can itself be assembled from sub-components (recursive BOM — Bill of Materials). How do you model this for both OLTP and analytics?

**Answer:**

**OLTP model (adjacency list):**
```sql
products (product_id PK, product_name, product_type ENUM('finished','component','raw_material'))
bill_of_materials (parent_product_id FK, child_product_id FK, quantity_required, 
                   PK(parent_product_id, child_product_id))
```

**Querying the full BOM (recursive CTE):**
```sql
WITH RECURSIVE bom_explosion AS (
  SELECT child_product_id, parent_product_id, quantity_required, 1 AS level
  FROM bill_of_materials WHERE parent_product_id = 'BIKE-001'
  UNION ALL
  SELECT b.child_product_id, b.parent_product_id, 
         b.quantity_required * be.quantity_required, be.level + 1
  FROM bill_of_materials b
  JOIN bom_explosion be ON b.parent_product_id = be.child_product_id
)
SELECT * FROM bom_explosion;
```

**Warehouse model (flattened bridge table):**
```sql
bridge_bom (
  ancestor_product_key,   -- top-level finished product
  descendant_product_key, -- component at any level
  depth,                  -- levels deep (1=direct child, 2=grandchild, etc.)
  quantity_needed,        -- total quantity needed (multiplied through levels)
  path                    -- 'BIKE-001/FRAME-001/TUBE-STEEL-001'
)
```

This pre-computed bridge table enables single-join queries: "What raw materials do I need for 100 bikes?" → `SELECT descendant, SUM(quantity_needed * 100) FROM bridge_bom WHERE ancestor = 'BIKE-001' AND descendant_type = 'raw_material'`. The bridge table is rebuilt nightly by running the recursive CTE and materializing the results.

---

### Q26. A government agency asks your team to design a data warehouse for census data. The data has 300 million person records with 200+ attributes. They want to support ad-hoc demographic analysis. What are your top modeling and performance concerns?

**Answer:**

**Modeling:**
- **Wide table approach** (not star schema): With 200+ attributes on a single entity (person), creating separate dimensions is artificial. Use a wide `fact_census_person` table with all attributes as columns. Columnar storage handles this efficiently — queries only read the columns they need.
- **Group attributes logically** using naming conventions: `demo_age`, `demo_gender`, `demo_ethnicity`, `housing_type`, `housing_rooms`, `income_bracket`, `edu_level` — this helps analysts discover relevant columns.
- **Geographic hierarchy dimension:** `dim_geography (state → county → census_tract → block_group → block)` — this is the primary analytical axis.

**Performance (300M rows × 200 columns):**
1. **Partitioning** by state (50 partitions) — most queries filter by geography.
2. **Clustering** by county within each state partition.
3. **Pre-aggregated tables** at common grain levels: county-level summaries, tract-level summaries.
4. **Approximate query processing:** For exploratory analysis, use `APPROX_COUNT_DISTINCT`, `APPROX_PERCENTILE` — 10x faster with <2% error.
5. **Column pruning discipline:** With 200 columns, SELECT * is catastrophic. Enforce through views that expose only relevant column subsets per use case.

**Privacy:** Census data requires disclosure avoidance. Apply differential privacy noise to small cells (groups <5 people). Suppress cells that could identify individuals (cross-tabulation suppression).

---

### Q27. You're building a data warehouse and the source system has no reliable `updated_at` timestamp. How do you detect which rows have changed for incremental loading?

**Answer:** Several strategies in order of preference:

1. **CDC (Change Data Capture):** Use Debezium on the source database's transaction log (WAL in PostgreSQL, binlog in MySQL). This captures every change reliably without needing timestamps. **Best approach if you have access to the source database.**

2. **Hash-based comparison:** During each load, compute a hash of all non-key columns:

   ```sql
   MD5(CONCAT(col1, '|', col2, '|', col3, ...)) AS row_hash
   ```
   Store the hash in your staging table. On next load, compare hashes: changed hash = modified row, missing hash = deleted row, new key = new row.
   
   **Trade-off:** Requires full table scan of the source every time, but only transfers changed rows.

3. **Full table snapshot with EXCEPT:**

   ```sql
   -- New/changed rows
   SELECT * FROM source_current EXCEPT SELECT * FROM staging_previous;
   -- Deleted rows
   SELECT key FROM staging_previous EXCEPT SELECT key FROM source_current;
   ```
   **Trade-off:** Transfers the full table every time. Works for small-medium tables.

4. **Audit columns fallback:** Check if there's a `created_at`, `id` (auto-increment), or `version` column that increases monotonically — these can serve as a high-water mark even without `updated_at`.

5. **Request the source team add `updated_at`** — this is the right long-term fix. A trigger or application-level default:

   ```sql
   ALTER TABLE orders ADD COLUMN updated_at TIMESTAMP DEFAULT NOW();
   CREATE TRIGGER set_updated_at BEFORE UPDATE ON orders 
   FOR EACH ROW EXECUTE FUNCTION update_modified_column();
   ```

---

### Q28. You designed a Data Vault model, but the business intelligence team says queries require too many joins (hub → link → hub → satellite → satellite) and performance is unacceptable for dashboards. How do you address this?

**Answer:** This is expected — Data Vault is an **integration model**, not a **presentation model.** The solution is **Point-in-Time (PIT) tables** and **Bridge tables** for query performance:

1. **PIT (Point-in-Time) tables:** Pre-join a hub with all its satellites for a given effective date:

   ```sql
   pit_customer (
     hub_customer_hashkey,
     snapshot_date,
     sat_customer_personal_hashkey,  -- FK to sat at that point in time
     sat_customer_demographics_hashkey,
     sat_customer_preferences_hashkey
   )
   ```
   PIT tables are loaded daily and eliminate the need for complex temporal joins in queries.

2. **Bridge tables:** Pre-join hubs through links:

   ```sql
   bridge_customer_order (
     hub_customer_hashkey,
     link_customer_order_hashkey,
     hub_order_hashkey
   )
   ```

3. **Information Marts (star schemas):** Build Kimball-style star schemas on top of the Data Vault. These are the BI-facing layer:

   ```
   Data Vault (Raw + Business Vault) → dbt models → Star Schema Marts → BI Tools
   ```

4. **Architecture:** Data Vault is the persistence layer (raw vault = immutable history). Star schemas are disposable and rebuildable — if business requirements change, rebuild the mart from the vault without re-ingesting from source.

---

### Q29. Your company has both a B2C website (millions of consumers) and a B2B portal (thousands of businesses). Each has different "customer" semantics. How do you design a unified data warehouse?

**Answer:**

**Separate dimensions with a conformed super-type:**

```
dim_consumer (consumer_key PK, consumer_id, name, email, age, segment)
dim_business_account (account_key PK, account_id, company_name, industry, size, account_manager)
dim_business_user (user_key PK, user_id, account_key FK, name, role)
```

**Conformed party dimension:**
```sql
dim_party (
  party_key PK,
  party_type ENUM('consumer', 'business_account', 'business_user'),
  party_id,  -- source system ID
  display_name,
  consumer_key FK NULL,  -- populated for consumers
  account_key FK NULL,   -- populated for businesses
)
```

**Fact tables:**
- `fact_b2c_orders` → `consumer_key FK → dim_consumer`
- `fact_b2b_orders` → `account_key FK → dim_business_account`, `user_key FK → dim_business_user`
- `fact_all_revenue` → `party_key FK → dim_party` (for cross-channel reporting)

**Key design principles:**
- Don't force B2C and B2B into one `dim_customer` — their attributes are too different. You'd end up with 50% NULL columns.
- Use `dim_party` only for cross-channel metrics (total company revenue, party-agnostic reporting).
- Keep separate fact tables for channel-specific analysis (B2C conversion funnels vs. B2B sales cycles have completely different metrics).

---

### Q30. You're tasked with migrating a legacy Oracle data warehouse to Snowflake. The Oracle warehouse has 500 tables, stored procedures for all transformations, and reports built on top. What's your migration strategy?

**Answer:**

**Phased migration approach (NOT big-bang):**

**Phase 1 — Assessment (2 weeks):**
- Inventory all 500 tables: size, row count, dependencies, last access date.
- Map all stored procedures: inputs, outputs, business logic, scheduling.
- Catalog all reports/dashboards and their source tables.
- Identify quick wins: tables that can migrate as-is. Identify complex cases: Oracle-specific SQL (CONNECT BY, MODEL clause, PL/SQL packages).
- Prioritize: start with the most business-critical but least complex domain.

**Phase 2 — Parallel load (4 weeks):**
- Set up data replication from Oracle to Snowflake (AWS DMS, Fivetran, or custom). Load all 500 tables as raw mirror tables in Snowflake.
- Run both warehouses in parallel — Oracle is still primary.
- Validate row counts, checksums, and sample data between Oracle and Snowflake.

**Phase 3 — Transform migration (8 weeks):**
- Convert stored procedures to **dbt models** — this is the major effort. Don't translate PL/SQL → Snowflake SQL 1:1. Instead, re-implement the logic using dbt best practices (staging → intermediate → marts).
- Convert Oracle-specific syntax: `NVL` → `COALESCE`, `CONNECT BY` → recursive CTE, `SYSDATE` → `CURRENT_TIMESTAMP()`, `DECODE` → `CASE`.
- Add dbt tests that didn't exist before — this improves quality.
- Validate outputs: compare dbt model outputs against Oracle stored procedure outputs. Use the `audit_helper` dbt package for column-level comparison.

**Phase 4 — Report migration (4 weeks):**
- Repoint BI tools from Oracle to Snowflake. Start with least-used reports, validate, then migrate critical reports.
- Run both in parallel for 2 weeks — compare report outputs.

**Phase 5 — Cutover:**
- Switch primary to Snowflake. Keep Oracle read-only for 30 days as fallback.
- Decommission Oracle after validation period.

**Key risk mitigations:** Never migrate all at once. Always run parallel with validation. Convert transformations to dbt (not Snowflake stored procedures) to avoid vendor lock-in again.

## Review questions

**1. Where should payments be joined?**

Aggregate both children to one row per order before joining for an order-level report.

**2. Why can a distinct sum still fail?**

Two legitimate lines can carry the same amount. Deduplicate by business identity.

**3. What if analysis needs payments by product?**

Define an explicit allocation rule and reconcile allocated amounts to payment totals.
