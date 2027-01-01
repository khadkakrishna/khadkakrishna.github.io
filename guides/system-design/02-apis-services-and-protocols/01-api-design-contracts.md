# API Design Contracts

> **TLDR:** API design contracts define the formal agreement between a service and its consumers -- specifying endpoints, schemas, error codes, and versioning strategies -- enabling independent development and reducing integration failures.

## Description

- An API contract is the formal specification of how a service communicates with its consumers, defining endpoints, request/response shapes, error codes, authentication requirements, rate limits, and versioning rules.
- A well-designed API contract serves as living documentation, a development guide for client teams, and a testable artifact that catches integration bugs before deployment.
- Contract-first design (API-first design) has become the industry standard for service development, especially in microservices architectures.
- Instead of building implementation first and generating docs afterward, the team designs the contract collaboratively, reviews it with consumers, and uses it to generate server stubs and client libraries.
- This approach catches misunderstandings early when they are cheap to fix, rather than after implementation when changes are costly.
- Versioning is one of the hardest problems in API design -- APIs must evolve without breaking existing consumers.
- Strategies include URL path versioning (`/v1/users`, `/v2/users`), header versioning, and content negotiation via Accept headers.
- The safest approach is to make only additive, backward-compatible changes; breaking changes should be rare and require a new major version with a documented migration path.
- Error contracts are often overlooked but critically important -- consumers need enough information to understand what went wrong, whether it is retryable, and how to fix it.
- A standardized error format (HTTP status code, machine-readable error code, human-readable message, optional details) allows consumers to build robust error-handling logic.
- Pagination, rate limiting, and idempotency are cross-cutting concerns every API must address.
- Cursor-based pagination is generally preferred over offset-based because it is stable across concurrent modifications.
- Rate limits protect services from abuse and should be communicated via response headers.
- Idempotency keys allow clients to safely retry failed requests without causing duplicate side effects.

## Types / Categories

- **REST APIs** use HTTP verbs and resource-based URLs to model CRUD operations; the most common API style for public and web-facing services.
- **gRPC APIs** use Protocol Buffers for schema definition and binary serialization over HTTP/2; favored for internal service-to-service communication.
- **GraphQL APIs** let clients specify exactly which fields they need, reducing over-fetching; popular for client-facing APIs with diverse frontend needs.
- **AsyncAPI contracts** define the schema and semantics of event-driven interfaces, analogous to OpenAPI but for message brokers and event streams.
- **Webhook contracts** specify the callback URL, payload schema, and retry behavior for event notifications pushed from a service to a consumer.

## Key Concepts

- **Schema definition** uses formats like OpenAPI (Swagger), Protocol Buffers, or JSON Schema to describe the API surface precisely. A machine-readable schema enables code generation, automated validation, and documentation rendering. It is the single source of truth for what the API accepts and returns.

- **Versioning strategies** (URL path, header, query parameter) allow APIs to evolve without breaking existing consumers. URL path versioning is the most explicit and widely adopted. Regardless of strategy, the goal is to support multiple API versions simultaneously during a migration period, then deprecate old versions with clear timelines.

- **Backward compatibility** ensures new API versions do not break existing clients by only making additive changes. Adding a new optional field to a response is safe. Removing a field, changing a field's type, or altering error codes are breaking changes. Maintaining backward compatibility is the single most important discipline in API design.

- **Error contracts** standardize error responses (status codes, error codes, messages) so consumers can handle failures consistently. A good error response includes the HTTP status code, a stable machine-readable error code (like `INSUFFICIENT_FUNDS`), a human-readable message, and optionally a link to documentation. This allows consumers to build reliable error handling without reverse-engineering behavior.

- **Pagination** patterns (cursor-based, offset-based) define how large result sets are returned incrementally. Cursor-based pagination uses an opaque token pointing to the last item returned, making it stable across insertions and deletions. Offset-based pagination is simpler but can skip or duplicate items when data changes between pages.

- **Contract testing** (e.g., Pact) verifies that producers and consumers agree on the API shape before deployment. Unlike integration testing, which requires running both services, contract testing independently verifies each side against a shared contract. This catches breaking changes in CI before they reach production.

## Diagram

Contract-first workflow: one reviewed schema drives generated stubs, mocks, docs, and contract tests on both sides.

```mermaid
flowchart LR
    A["Design contract (OpenAPI)"] --> B["Review with consumers"]
    B --> C["Contract repo (versioned)"]
    C --> D["Generate server stubs"]
    C --> E["Generate client SDKs"]
    C --> F["Render docs and mocks"]
    D --> G["Provider verification (CI)"]
    E --> H["Consumer contract tests (CI)"]
    G --> I{"Breaking change?"}
    H --> I
    I -->|"No: additive only"| J["Deploy"]
    I -->|"Yes"| K["New major version /v2"]
    K --> L["Migration path and deprecation timeline"]
```

## Sample Code

An OpenAPI 3 fragment showing cursor pagination, an idempotency key header, rate-limit headers, and a standard error contract.

```yaml
openapi: 3.0.3
info: { title: Payments API, version: "1.0.0" }
paths:
  /v1/charges:
    post:
      operationId: createCharge
      parameters:
        - name: Idempotency-Key       # lets clients retry safely
          in: header
          required: true
          schema: { type: string, maxLength: 64 }
      responses:
        "201": { description: Created }
        "402":
          description: Business rule failure
          content:
            application/json:
              schema: { $ref: "#/components/schemas/Error" }
    get:
      operationId: listCharges
      parameters:
        - { name: limit, in: query, schema: { type: integer, maximum: 100, default: 20 } }
        - { name: starting_after, in: query, schema: { type: string } }  # opaque cursor
      responses:
        "200":
          description: One page of charges
          headers:
            X-RateLimit-Remaining: { schema: { type: integer } }
          content:
            application/json:
              schema:
                type: object
                properties:
                  data: { type: array, items: { type: object } }
                  next_cursor: { type: string, nullable: true }
components:
  schemas:
    Error:
      type: object
      required: [code, message, retryable]
      properties:
        code: { type: string, example: INSUFFICIENT_FUNDS }  # stable, machine-readable
        message: { type: string }
        retryable: { type: boolean }
        doc_url: { type: string, format: uri }
```

## Distinguish omission from an explicit null

A profile update can leave a nickname unchanged or clear it. Reading both through a default of None collapses two user intentions. Make presence part of the patch contract.

```python
for patch in [{}, {"name": None}, {"name": "Jo"}]:
    name = "Sam"
    if "name" in patch:
        name = patch["name"]
    print(name)
```

```text
Sam
None
Jo
```

## Common Interview Questions

- How would you design a versioning strategy for a public REST API that needs to evolve over time?
- What is the difference between backward-compatible and breaking API changes? Give examples of each.
- How does contract testing differ from integration testing, and when would you use each?
- Describe how you would design pagination for an API that serves a rapidly changing dataset.
- How do idempotency keys work, and why are they important for API reliability?

## Real-World Examples

- **Stripe's API:** Widely regarded as the gold standard for API design. Stripe uses URL path versioning, provides exhaustive error codes with documentation links, uses cursor-based pagination, and supports idempotency keys on all mutating endpoints.
- **Google Cloud APIs:** Google publishes an API Design Guide that standardizes patterns across all of their cloud services, including resource naming, error handling, pagination, and long-running operations. This consistency reduces the learning curve across their many services.
- **Twilio:** Twilio's API design emphasizes simplicity and predictability, with consistent URL patterns, clear HTTP status code usage, and webhook contracts that make integration straightforward for developers of varying skill levels.

## Review questions

**1. Why avoid a truthiness check?**

An empty string and explicit null would be silently ignored.

**2. What should clients test across versions?**

Replay all three payloads and verify persisted state and returned representation.

## Useful Links

- [OpenAPI Specification](https://spec.openapis.org/oas/latest.html)
- [Google API Design Guide](https://cloud.google.com/apis/design)
- [Microsoft REST API Guidelines](https://github.com/microsoft/api-guidelines)
- [Martin Fowler — Consumer-Driven Contracts](https://martinfowler.com/articles/consumerDrivenContracts.html)
- [Pact — Contract Testing](https://docs.pact.io/)
