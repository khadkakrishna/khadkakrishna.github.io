# Repository Pattern

> **TLDR:** The repository pattern abstracts data persistence behind a collection-like interface, decoupling business logic from database details and making code easier to test, refactor, and migrate between storage backends.

## Description

- The repository pattern mediates between the domain/business logic layer and the data access layer by providing a clean, collection-like interface for accessing domain objects
- Instead of scattering SQL queries or ORM calls throughout service and controller code, all data access for a given entity is centralized in a repository class
- Business logic works with domain objects and repository interfaces, never directly with database connections or query builders
- Testability improves dramatically: unit tests can mock or stub the repository interface to test business logic without a database, making tests faster and more reliable
- The pattern enables technology migration -- if the team moves from PostgreSQL to DynamoDB, only the repository implementation changes; the business logic layer does not need modification
- Complex queries are encapsulated in one place with named methods like `findActiveUsersByRegion()` that express intent clearly, making queries easier to find, optimize, and review
- This centralization also prevents the proliferation of slightly different versions of the same query
- The pattern is often paired with the Unit of Work pattern, which coordinates writes across multiple repositories in a single transaction
- Together they provide a clean transactional boundary: the Unit of Work begins a transaction, business logic calls multiple repository methods, and the Unit of Work commits or rolls back

## When to Use / When to Avoid

- **Use** when the application has complex domain logic that benefits from separation from data access concerns.
- **Use** when testability is important and you want to mock data access in unit tests without touching the database.
- **Use** when there is a realistic possibility of changing the storage backend or when multiple storage backends must be supported simultaneously.
- **Avoid** in simple CRUD applications where the repository would be a thin pass-through to the ORM, adding indirection without meaningful abstraction.
- **Avoid** when the ORM already provides a sufficiently clean abstraction and adding a repository layer would create unnecessary boilerplate.

## Key Concepts

- **Abstraction layer** hides database queries, ORM details, and storage-specific logic behind a clean interface. The interface defines operations like `save()`, `findById()`, `findAll()`, and `delete()`, mirroring a collection. Implementations handle the translation to SQL, API calls, or file system operations.

- **Domain-centric design** lets business logic work with domain objects rather than raw SQL or database records. A `UserRepository.findActiveUsers()` method returns domain `User` objects, not database rows or dictionaries. This keeps the domain layer expressive and free from persistence concerns.

- **Testability** improves because repositories can be easily mocked or stubbed in unit tests without a real database. A test for the "place order" business logic can use an in-memory repository that stores orders in a list, running in milliseconds rather than the seconds needed for database round-trips.

- **Single responsibility** keeps data access concerns out of service and controller layers. Services orchestrate business logic; repositories handle persistence. This separation means a change to the database schema requires updating the repository implementation, not refactoring service code.

- **Query encapsulation** centralizes complex queries in one place, reducing duplication and making them easier to optimize. When a query needs tuning, there is exactly one place to look. Named methods like `findRecentOrdersByCustomer()` also serve as documentation of the query patterns the application uses.

- **Unit of Work** often pairs with the repository pattern to coordinate writes across multiple repositories in a single transaction. The Unit of Work tracks all changes made during a business operation and commits them atomically, ensuring that either all changes succeed or none do.

## Diagram

Business logic depends on a repository interface, which has interchangeable SQL and in-memory implementations.

```mermaid
classDiagram
    class OrderService {
        +place_order(customer_id, items)
    }
    class OrderRepository {
        <<interface>>
        +save(order)
        +find_by_id(order_id)
        +find_recent_by_customer(customer_id)
    }
    class PostgresOrderRepository {
        -connection
        +save(order)
        +find_by_id(order_id)
        +find_recent_by_customer(customer_id)
    }
    class InMemoryOrderRepository {
        -orders
        +save(order)
        +find_by_id(order_id)
        +find_recent_by_customer(customer_id)
    }
    OrderService --> OrderRepository : depends on
    OrderRepository <|.. PostgresOrderRepository
    OrderRepository <|.. InMemoryOrderRepository
```

## Sample Code

A repository interface with PostgreSQL and in-memory implementations, showing how a service is unit-tested without a database.

```python
from dataclasses import dataclass
from typing import Protocol

@dataclass
class Order:
    id: str
    customer_id: str
    total_cents: int

class OrderRepository(Protocol):
    def save(self, order: Order) -> None: ...
    def find_by_id(self, order_id: str) -> Order | None: ...

class PostgresOrderRepository:
    def __init__(self, conn):                     # e.g. a psycopg connection
        self.conn = conn

    def save(self, order: Order) -> None:
        with self.conn.cursor() as cur:           # SQL is confined to this class
            cur.execute(
                "INSERT INTO orders (id, customer_id, total_cents) VALUES (%s, %s, %s) "
                "ON CONFLICT (id) DO UPDATE SET total_cents = EXCLUDED.total_cents",
                (order.id, order.customer_id, order.total_cents))

    def find_by_id(self, order_id: str) -> Order | None:
        with self.conn.cursor() as cur:
            cur.execute("SELECT id, customer_id, total_cents FROM orders WHERE id = %s",
                        (order_id,))
            row = cur.fetchone()
            return Order(*row) if row else None

class InMemoryOrderRepository:
    def __init__(self):
        self._orders: dict[str, Order] = {}

    def save(self, order: Order) -> None:
        self._orders[order.id] = order

    def find_by_id(self, order_id: str) -> Order | None:
        return self._orders.get(order_id)

# Unit test: pure business logic, runs in microseconds, no database
repo = InMemoryOrderRepository()
repo.save(Order("o-1", "c-9", 4_999))
assert repo.find_by_id("o-1").total_cents == 4_999
```

## Test the repository contract

A fake repository that returns a mutable internal object can make a missing save look correct. Model a detached read and check the stored record after editing the returned copy.

```python
store = {7: {"status": "open"}}
def load(key):
    return store[key].copy()
ticket = load(7)
ticket["status"] = "closed"
print(load(7)["status"])
```

```text
open
```

## Common Interview Questions

- What problem does the repository pattern solve, and when is it overkill?
- How does the repository pattern improve testability compared to direct database access in service code?
- What is the relationship between the repository pattern and the Unit of Work pattern?
- How would you implement the repository pattern in a language or framework you are familiar with?
- What are the drawbacks of the repository pattern, and when might you choose not to use it?

## Real-World Examples

- **Spring Data (Java):** Spring Data's `JpaRepository` interface is one of the most widely used implementations of the repository pattern. Developers define an interface extending `JpaRepository`, and Spring auto-generates the implementation, including standard CRUD operations and derived query methods from method names.
- **Django (Python):** Django's Manager and QuerySet API serves a similar role to the repository pattern, providing a collection-like interface for model objects. Custom managers encapsulate query logic in a way that mirrors the repository pattern.
- **Clean Architecture (Uncle Bob):** Robert C. Martin's Clean Architecture explicitly places repository interfaces at the boundary between the domain layer and the infrastructure layer, making the repository pattern a first-class architectural concept.

## Review questions

**1. What should a save test verify?**

Load the record again through a fresh repository and verify the persisted change.

**2. Which behavior needs a real database?**

Concurrent updates, unique constraints and transaction rollback depend on actual storage semantics.

## Useful Links

- [Martin Fowler — Repository Pattern](https://martinfowler.com/eaaCatalog/repository.html)
- [Microsoft — Repository Pattern Documentation](https://docs.microsoft.com/en-us/dotnet/architecture/microservices/microservice-ddd-cqrs-patterns/infrastructure-persistence-layer-design)
- [Wikipedia — Domain-Driven Design](https://en.wikipedia.org/wiki/Domain-driven_design)
- [Eric Evans — Domain-Driven Design Reference](https://www.domainlanguage.com/ddd/reference/)
