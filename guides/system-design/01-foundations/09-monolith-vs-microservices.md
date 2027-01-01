# Monolith vs Microservices

> **TLDR:** Monoliths package all functionality into a single deployable unit for simplicity, while microservices decompose the system into independently deployable services for scaling and autonomy -- neither is universally better, and the right choice depends on team size and operational maturity.

## Description

- The monolith vs. microservices debate is one of the most consequential architectural decisions a team faces
- A monolith packages all application functionality into a single process that is built, tested, and deployed as one unit; microservices decompose the application into small, independently deployable services, each owning its own data
- Monoliths are simpler in nearly every dimension: faster development, easier testing, straightforward debugging with single stack traces, and single-artifact deployment
- For small teams and early-stage products, this simplicity is a massive productivity advantage -- companies like Basecamp, Shopify (initially), and Stack Overflow built or maintained monoliths long past conventional wisdom
- Microservices shine when organizational scale demands them -- when hundreds of engineers work on the same product, a monolith becomes a coordination bottleneck with merge conflicts, long test suites, and deployment queues
- Microservices allow each team to own, deploy, and scale their service independently, aligning with Conway's Law
- The cost of microservices is significant: every network call introduces latency, failure modes, and observability challenges that do not exist within a single process
- Distributed transactions, service discovery, circuit breakers, retries, distributed tracing, and per-service on-call rotations become necessary -- this "distributed systems tax" is often underestimated
- The modular monolith is a pragmatic middle ground: a single deployable unit with well-defined internal module boundaries, enforced through code organization and separate data ownership per module
- It provides most of the organizational benefits of microservices without the operational complexity, and modules can be extracted into services when genuinely needed

## Types / Categories

- **Monolith** packages all functionality into a single deployable unit; simplest to develop, test, and operate, but becomes a coordination bottleneck at organizational scale.
- **Modular monolith** is a single deployment with well-defined internal module boundaries and enforced separation; provides organizational benefits without distributed systems overhead.
- **Microservices** decompose the system into independently deployable services, each owning its data; enables team autonomy but introduces significant operational complexity.
- **Service-oriented architecture (SOA)** is the predecessor to microservices, typically involving larger, more heavyweight services with enterprise service bus (ESB) middleware.
- **Serverless / function-as-a-service (FaaS)** takes decomposition further, deploying individual functions that scale independently; introduces cold-start latency and vendor lock-in.

## Key Concepts

- **Monoliths** are simpler to develop, test, deploy, and debug, making them ideal for small teams and early-stage products. A single process means no network latency between components, no distributed transaction problems, and a single deployment pipeline. The complexity of a monolith is in the code; the complexity of microservices is in the infrastructure.

- **Microservices** enable independent deployment, scaling, and technology choice per service but add significant operational complexity. Each service needs its own CI/CD pipeline, monitoring, alerting, and on-call rotation. The organizational benefit is real but only materializes at sufficient team scale (typically 20+ engineers working on the same product).

- **Conway's Law** observes that system architecture mirrors the communication structure of the organization that builds it. A company with four teams will tend to produce a system with four major components. Microservices align with Conway's Law by giving each team a clearly bounded service to own.

- **The modular monolith** is a pragmatic middle ground: a single deployment with well-defined internal module boundaries. Modules communicate through in-process interfaces and own their own database tables. This provides organizational clarity without the distributed systems tax and makes future extraction into services straightforward.

- **Distributed systems tax** includes service discovery, network failures, distributed tracing, and data consistency challenges. It also includes the human cost: engineers must understand network protocols, failure modes, and eventual consistency. Teams that adopt microservices without adequate platform maturity often spend more time fighting infrastructure than building features.

- **Migration path** typically starts as a monolith and extracts services only when specific scaling or organizational needs arise. The "Strangler Fig" pattern wraps the monolith with new services that gradually take over functionality. Premature decomposition into microservices is one of the most expensive architectural mistakes, because merging services back together is much harder than splitting them apart.

## Diagram

The Strangler Fig migration routes traffic through a facade so functionality moves out of the monolith one module at a time.

```mermaid
flowchart LR
    U["Clients"] --> F["Routing facade"]
    subgraph MONO["Modular monolith"]
        direction TB
        M1["Orders module"]
        M2["Billing module"]
        M3["Catalog module"]
    end
    subgraph SVC["Extracted services"]
        direction TB
        S1["Catalog service"]
        S1DB[("Catalog DB")]
        S1 --> S1DB
    end
    F -- "/orders, /billing" --> MONO
    F -- "/catalog" --> S1
    M1 -- "in-process call" --> M2
    M1 -. "network call" .-> S1
    MONO --> DB[("Monolith DB")]
```

## Sample Code

A modular monolith where Orders depends on an interface of the Inventory module, so Inventory can later be swapped for a network client without changing Orders.

```python
from typing import Protocol
import json
import urllib.request

class InventoryApi(Protocol):
    """The ONLY surface other modules may use (module boundary)."""
    def reserve(self, sku: str, qty: int) -> bool: ...

class LocalInventory:
    """Today: in-process, same database transaction, no network failure modes."""
    def __init__(self):
        self._stock = {"sku-1": 10}

    def reserve(self, sku: str, qty: int) -> bool:
        if self._stock.get(sku, 0) < qty:
            return False
        self._stock[sku] -= qty
        return True

class RemoteInventory:
    """Later: extracted service. Same interface, but now needs timeouts and retry policy."""
    def __init__(self, base_url: str):
        self.base_url = base_url

    def reserve(self, sku: str, qty: int) -> bool:
        body = json.dumps({"sku": sku, "qty": qty}).encode()
        req = urllib.request.Request(f"{self.base_url}/reserve", body,
                                     {"Content-Type": "application/json"})
        with urllib.request.urlopen(req, timeout=0.5) as resp:   # the distributed systems tax
            return json.load(resp)["ok"]

class OrdersModule:
    def __init__(self, inventory: InventoryApi):   # depends on the interface, not the module
        self.inventory = inventory

    def place_order(self, sku: str, qty: int) -> str:
        return "confirmed" if self.inventory.reserve(sku, qty) else "out_of_stock"

orders = OrdersModule(LocalInventory())   # swap in RemoteInventory(...) when extracting
print(orders.place_order("sku-1", 3))
```

## Measure a proposed service boundary

A checkout loop makes one inventory lookup per line. Moving that function behind a network introduces a round trip on every iteration. Batch the contract before separating deployment units.

```python
items, trip_ms, work_ms = 12, 4, 1
print(items * (trip_ms + work_ms))
print(trip_ms + items * work_ms)
```

```text
60
16
```

## Common Interview Questions

- When would you choose a monolith over microservices, and what signals would tell you it is time to decompose?
- What is Conway's Law, and how does it influence the choice between monolith and microservices?
- What are the operational challenges of running a microservices architecture?
- Describe the Strangler Fig pattern for migrating from a monolith to microservices.
- How does a modular monolith differ from microservices, and when is it the better choice?

## Real-World Examples

- **Shopify's modular monolith:** Shopify deliberately chose to keep their Ruby on Rails monolith rather than decompose into microservices, instead investing in modular architecture with clear component boundaries. This decision was driven by the observation that their team's productivity was higher with the monolith.
- **Amazon's microservices origin story:** Amazon famously mandated in the early 2000s that all teams must expose their data and functionality through service interfaces. This "API mandate" from Jeff Bezos is often cited as the canonical case for microservices at organizational scale.
- **Segment's return to the monolith:** Segment initially decomposed into microservices, found the operational overhead unsustainable for their team size, and migrated back to a monolith. Their blog post about this decision is one of the most cited cautionary tales about premature microservice adoption.

## Review questions

**1. Why can this estimate understate tail latency?**

Queueing and retries affect every remote call. A slow dependency can stall the entire loop.

**2. When is extraction worthwhile?**

An independent scaling need or release cadence can justify the network and operational cost.

## Useful Links

- [Martin Fowler — Microservices](https://martinfowler.com/articles/microservices.html)
- [Martin Fowler — Monolith First](https://martinfowler.com/bliki/MonolithFirst.html)
- [Sam Newman — Building Microservices (O'Reilly)](https://samnewman.io/books/building_microservices_2nd_edition/)
- [Wikipedia — Conway's Law](https://en.wikipedia.org/wiki/Conway%27s_law)
- [Google SRE Book — Managing Critical State (Chapter 23)](https://sre.google/sre-book/managing-critical-state/)
