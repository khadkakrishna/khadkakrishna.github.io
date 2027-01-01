# Logical System Design

> **TLDR:** Logical system design translates requirements into an abstract architecture of components, data flows, and interfaces without committing to specific technologies, bridging the gap between "what" and "how."

## Description

- Logical system design is the process of decomposing a system into its major building blocks and defining how they interact, all while remaining independent of specific technology choices
- It sits between requirements clarification (which defines the "what") and physical design (which commits to the "how"), producing diagrams and descriptions that any engineer can use as a blueprint
- The power of logical design lies in its abstraction -- by drawing a box labeled "message queue" rather than "Kafka," the designer can reason about the role without being constrained by a specific product's limitations
- This allows the team to evaluate technology choices separately and swap implementations without redesigning the architecture
- A logical design typically starts with component decomposition, breaking the system into services, data stores, queues, and external interfaces, each with a single, well-defined responsibility
- Data flow diagrams then show how information moves between these components, capturing both the happy path and error flows
- Interface contracts specify what each component exposes: its inputs, outputs, and the protocols it uses
- Layered architecture is a common organizing principle -- presentation, business logic, and data access tiers create clear separation of concerns, making the system easier to reason about, test, and modify independently
- More complex systems may use hexagonal architecture or clean architecture patterns to further decouple core logic from infrastructure
- The C4 model (Context, Containers, Components, Code) provides a practical framework for creating logical designs at different levels of zoom
- A context diagram shows the system as a single box within its environment; container diagrams break it into deployable units; component diagrams go one level deeper into container internals

## Types / Categories

- **Data flow diagrams (DFDs)** show how data moves through the system from sources to sinks, highlighting transformations and storage along the way.
- **Component diagrams** identify the major building blocks of the system and their dependencies, focusing on responsibilities and interfaces.
- **Sequence diagrams** illustrate the order of interactions between components for specific use cases, making timing and coordination explicit.
- **Entity-relationship diagrams** model the data structures and their relationships at a conceptual level before committing to a specific database schema.
- **Deployment diagrams** (at the logical level) show how components map to execution environments without specifying exact hardware or cloud services.

## Key Concepts

- **Component decomposition** breaks the system into logical modules such as services, data stores, and queues, each with clear responsibilities. The goal is high cohesion within each component and loose coupling between them, so that changes to one component have minimal impact on others.

- **Data flow diagrams** show how data moves between components, users, and external systems. They make implicit data dependencies explicit, which is critical for identifying bottlenecks, single points of failure, and security boundaries.

- **Interface contracts** define the inputs, outputs, and protocols each component exposes. These contracts act as the "seams" of the system, enabling independent development and testing. A well-defined interface allows teams to work on different components in parallel.

- **Separation of concerns** ensures each component handles one well-defined piece of the problem. When a single component handles authentication, business logic, and database access, changes to any one concern risk breaking the others. Separation makes the system easier to test, debug, and evolve.

- **Layered architecture** organizes components into tiers (presentation, business logic, data) to manage complexity. Each layer depends only on the layer below it, creating a clear dependency chain. This pattern has been the backbone of enterprise software for decades.

- **Technology-agnostic modeling** keeps the design independent of vendor choices so decisions can be deferred to when the most information is available. Naming a component "object store" rather than "S3" allows the team to evaluate options based on the interface requirements the logical design defines.

## Diagram

A technology-agnostic logical design shows layered components, their data stores, and an async path, with no vendor names.

```mermaid
flowchart LR
    U["Client"] --> API["API layer"]
    subgraph Logic["Business logic tier"]
        ORD["Order service"]
        PAY["Payment service"]
        NOTIF["Notification worker"]
    end
    subgraph Data["Data tier"]
        DB[("Relational store")]
        OBJ[("Object store")]
        Q["Message queue"]
    end
    API --> ORD
    ORD --> PAY
    ORD --> DB
    ORD --> OBJ
    ORD -- "publishes OrderPlaced" --> Q
    Q --> NOTIF
    NOTIF --> EXT["External email provider"]
```

## Sample Code

An interface sketch of the logical design: the business service depends only on abstract roles (queue, store), so the physical technology can be chosen later.

```python
from typing import Protocol
from dataclasses import dataclass

@dataclass(frozen=True)
class Order:
    id: str
    customer_id: str
    total_cents: int

# Logical components are described by role, not by product
class MessageQueue(Protocol):
    def publish(self, topic: str, payload: dict) -> None: ...

class OrderStore(Protocol):
    def save(self, order: Order) -> None: ...

class PaymentGateway(Protocol):
    def charge(self, customer_id: str, amount_cents: int) -> bool: ...

class OrderService:
    """Business-logic tier: orchestrates, owns no infrastructure details."""

    def __init__(self, store: OrderStore, payments: PaymentGateway, queue: MessageQueue):
        self.store, self.payments, self.queue = store, payments, queue

    def place(self, order: Order) -> bool:
        if not self.payments.charge(order.customer_id, order.total_cents):
            return False                      # error flow is part of the design
        self.store.save(order)
        # Downstream consumers (email, analytics) react asynchronously
        self.queue.publish("order.placed", {"order_id": order.id})
        return True

# Physical design later binds these roles: Postgres/DynamoDB, Kafka/SQS, Stripe/Adyen...
```

## Find a dependency on the critical path

Checkout requires both inventory and pricing before charging. If both reads are independent, their slower branch determines when payment can start. Drawing both downstream of payment would change the business guarantee.

```python
stock, price, charge = 40, 60, 80
print(stock + price + charge)
print(max(stock, price) + charge)
```

```text
180
140
```

## Common Interview Questions

- How would you decompose a ride-sharing application into logical components?
- What is the difference between logical and physical system design, and why does the distinction matter?
- How do you decide the right level of granularity when decomposing a system into components?
- Walk me through how you would create a data flow diagram for a payment processing system.
- How does the C4 model help communicate architecture to different audiences?

## Real-World Examples

- **Netflix's microservices architecture:** Netflix's logical design decomposes the streaming platform into hundreds of services (API gateway, recommendation engine, encoding pipeline, CDN routing), each with clear interfaces, before mapping them to specific AWS services.
- **Uber's domain-oriented microservice architecture (DOMA):** Uber evolved from a monolith to microservices by first creating a logical decomposition organized around business domains, with explicit gateway layers mediating cross-domain communication.
- **The C4 model in practice:** Many organizations, including the UK Government Digital Service, use the C4 model to create layered architecture diagrams that communicate system structure to both engineers and non-technical stakeholders.

## Review questions

**1. When is parallel execution invalid?**

If pricing depends on the warehouse selected by inventory, it must wait for that decision.

**2. What belongs off this path?**

A receipt can follow a durable payment event if checkout promises only confirmation.

## Useful Links

- [Wikipedia — Systems Design](https://en.wikipedia.org/wiki/Systems_design)
- [Martin Fowler — Patterns of Enterprise Application Architecture](https://martinfowler.com/books/eaa.html)
- [C4 Model for Software Architecture](https://c4model.com/)
- [The System Design Primer — How to Approach a System Design Interview](https://github.com/donnemartin/system-design-primer#how-to-approach-a-system-design-interview-question)
