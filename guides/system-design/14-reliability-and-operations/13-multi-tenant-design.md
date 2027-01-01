# Multi-Tenant Design

> **TLDR:** Multi-tenant design is the architectural approach where a single software instance serves multiple customers (tenants) while keeping their data and configuration isolated, balancing resource efficiency against isolation and customization needs.

## Description

- Multi-tenancy is the dominant architecture for SaaS products, cloud platforms, and any system that serves multiple organizations from shared infrastructure.
- Rather than deploying a separate instance for each customer -- which is operationally expensive and wasteful of resources -- multi-tenant systems share compute, storage, and networking while maintaining logical separation between tenants.
- The key challenge is providing the isolation, security, and performance guarantees that each tenant expects while retaining the cost and operational efficiency of shared infrastructure.
- The spectrum of multi-tenant isolation ranges from fully shared (all tenants in the same database tables, distinguished by a tenant_id column) to fully isolated (separate databases, separate compute, separate networks per tenant).
- Most production systems land somewhere in between, using shared application tiers with isolated data stores, or shared databases with per-tenant schemas.
- The right choice depends on the sensitivity of the data, the regulatory requirements, the size variance between tenants, and the operational complexity the team can manage.
- The noisy neighbor problem is the defining operational challenge of multi-tenancy.
- When one tenant's workload (a large data export, a traffic spike, a runaway query) consumes disproportionate resources, other tenants experience degraded performance.
- Solutions include per-tenant resource quotas, request-rate limiting, workload scheduling, and resource tagging that enables monitoring and throttling at the tenant level. In extreme cases, large tenants may be migrated to dedicated infrastructure (a "silo" model) while smaller tenants remain on shared pools.
- Tenant-aware routing is the mechanism that directs each request to the correct data partition and applies the correct configuration.
- The tenant identifier may come from a subdomain (acme.app.com), an HTTP header, a claim in a JWT token, or an API key. This identifier propagates through the entire request path, determining which database shard to query, which rate limits to apply, which feature flags are active, and which configuration to use.
- Getting this routing wrong is a critical security vulnerability -- cross-tenant data leakage is one of the most severe bugs in a multi-tenant system.

## Types / Categories

- **Shared Everything (Pool Model)**: All tenants share the same database, tables, and compute; rows are distinguished by tenant_id. Lowest cost, highest density, weakest isolation.
- **Shared Database, Separate Schemas**: Each tenant gets its own database schema within a shared database instance; stronger isolation than pool model with moderate overhead.
- **Separate Databases (Silo Model)**: Each tenant gets a dedicated database instance; strong isolation and performance guarantees but higher cost and operational complexity.
- **Hybrid (Bridge Model)**: Small tenants share pools, large tenants get dedicated resources; balances efficiency with isolation for high-value customers.
- **Cell-Based Architecture**: Tenants are grouped into cells (independent infrastructure units), with each cell serving multiple tenants but isolated from other cells.

## Key Concepts

- **Isolation models**: Shared-everything (single database, shared schema), shared-database with separate schemas, and separate databases per tenant -- each trading cost efficiency for stronger isolation. The choice affects security posture, performance isolation, data management complexity, and migration flexibility. Regulatory requirements may mandate specific isolation levels -- healthcare tenants might require separate databases for HIPAA compliance.

- **Noisy neighbor problem**: One tenant's heavy workload can degrade performance for others; solved with per-tenant resource quotas, rate limiting, and workload scheduling. Detection requires tenant-level monitoring -- metrics must be tagged with tenant IDs so that resource consumption can be attributed and quotas enforced. Without this visibility, noisy neighbor issues are difficult to diagnose and resolve.

- **Tenant-aware routing**: Using a tenant identifier in the request (header, subdomain, or token claim) to route to the correct data partition and apply tenant-specific configuration. Routing must be consistent and secure -- a bug that routes one tenant's request to another tenant's data partition is a critical security incident. The tenant context should be established at the system edge and propagated immutably through the entire request chain.

- **Data partitioning**: Sharding by tenant ID is natural for multi-tenant systems; it aligns isolation boundaries with partition boundaries and simplifies per-tenant operations like backup and deletion. Tenant-based sharding also makes it straightforward to migrate a tenant between shards or to a dedicated instance, which is valuable for handling tenant growth or compliance requirements.

- **Per-tenant configuration and feature flags**: Allowing tenants to have different feature sets, rate limits, and SLAs without forking the codebase. A configuration service maintains per-tenant settings that the application reads at request time. This enables different product tiers (free, pro, enterprise), gradual feature rollouts to specific tenants, and custom integrations for key customers.

- **Compliance and data residency**: Some tenants require data to stay in specific regions; multi-tenant systems must support per-tenant placement policies. European tenants might require data to remain in the EU, while government tenants might require dedicated infrastructure in specific jurisdictions. Cell-based architectures handle this naturally by deploying cells in the required regions.

## Diagram

A tenant-aware router resolves the tenant from the token and sends small tenants to a shared pool and large or regulated tenants to dedicated silos, with per-tenant quotas applied first.

```mermaid
flowchart TD
    R["Request with tenant claim"] --> TR["Tenant router"]
    TR --> CFG[("Tenant config: tier, region, flags")]
    TR --> Q{"Within tenant quota?"}
    Q -->|"no"| TH["429 throttle noisy neighbor"]
    Q -->|"yes"| P{"Isolation model"}
    P -->|"pool"| POOL[("Shared DB: tenant_id column plus RLS")]
    P -->|"bridge: large tenant"| SIL1[("Dedicated DB: tenant 7")]
    P -->|"silo: EU residency"| SIL2[("EU region DB: tenant 12")]
    POOL --> CELL1["Cell 1"]
    SIL1 --> CELL2["Cell 2"]
```

## Sample Code

This PostgreSQL DDL implements the pool model with a `tenant_id` column and row-level security so a missing `WHERE tenant_id = ...` cannot leak data across tenants.

```sql
CREATE TABLE tenants (
    id          uuid PRIMARY KEY,
    name        text NOT NULL,
    tier        text NOT NULL CHECK (tier IN ('free', 'pro', 'enterprise')),
    region      text NOT NULL DEFAULT 'us-east-1',      -- data residency
    max_rps     int  NOT NULL DEFAULT 50                 -- per-tenant quota
);

CREATE TABLE documents (
    tenant_id   uuid NOT NULL REFERENCES tenants(id),
    id          bigint GENERATED ALWAYS AS IDENTITY,
    title       text NOT NULL,
    PRIMARY KEY (tenant_id, id)                          -- tenant first: partition-friendly, index locality
);

ALTER TABLE documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE documents FORCE ROW LEVEL SECURITY;          -- applies to the table owner too

-- Every query sees only the tenant set for the session
CREATE POLICY tenant_isolation ON documents
    USING (tenant_id = current_setting('app.tenant_id')::uuid)
    WITH CHECK (tenant_id = current_setting('app.tenant_id')::uuid);

-- Application sets the tenant per transaction after resolving it from the token
BEGIN;
SELECT set_config('app.tenant_id', '0b5f1c1e-7a0e-4f55-9d6c-2f3a9b1d8c11', true);
SELECT * FROM documents;                                 -- only this tenant's rows
COMMIT;
```

## Test isolation in the cache key

Two tenants each own invoice seven. A key made from the invoice number alone collapses the records. Include verified tenant identity in the namespace and separately authorize the read.

```python
rows = [("east", 7, 200), ("west", 7, 500)]
shared = {i: n for t, i, n in rows}
scoped = {(t, i): n for t, i, n in rows}
print(len(shared), len(scoped), scoped["east", 7])
```

```text
1 2 200
```

## Common Interview Questions

- How would you design a multi-tenant SaaS application that serves both small startups and Fortune 500 companies?
- What is the noisy neighbor problem, and how would you prevent one tenant from degrading performance for others?
- How do you handle data residency requirements in a multi-tenant system where different tenants have different geographic constraints?
- Describe the tradeoffs between shared-everything and separate-database multi-tenancy models.
- How would you migrate a large tenant from a shared pool to a dedicated instance without downtime?

## Real-World Examples

- **Salesforce**: One of the earliest and largest multi-tenant SaaS platforms, serving thousands of enterprise customers from a shared infrastructure using a metadata-driven architecture that supports extensive per-tenant customization.
- **Slack**: Uses a cell-based multi-tenant architecture where groups of workspaces are assigned to cells, providing isolation between cell populations while maintaining operational efficiency within each cell.
- **AWS**: Provides multi-tenant architecture guidance through their SaaS Factory program, including reference architectures for pool, silo, and bridge tenancy models on AWS infrastructure.

## Review questions

**1. Where else can this collision occur?**

Search document IDs, job receipts and storage paths can all reuse local business identifiers.

**2. What if different roles see different invoice fields?**

Cache a canonical record behind authorization or include the relevant policy scope and revision in derived response keys.

## Useful Links

- [Microsoft Azure -- Tenancy Models for SaaS Applications](https://learn.microsoft.com/en-us/azure/architecture/guide/multitenant/considerations/tenancy-models)
- [AWS SaaS Factory -- Multi-Tenant Architecture](https://aws.amazon.com/partners/programs/saas-factory/)
- [Martin Fowler -- Multi-Tenancy](https://martinfowler.com/articles/patterns-of-distributed-systems/partitioned-write-ahead-log.html)
- [Wikipedia -- Multitenancy](https://en.wikipedia.org/wiki/Multitenancy)
- [Salesforce Engineering -- The Force.com Multitenant Architecture](https://developer.salesforce.com/wiki/multi_tenant_architecture)
