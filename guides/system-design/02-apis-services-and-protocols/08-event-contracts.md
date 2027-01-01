# Event Contracts

> **TLDR:** Event contracts define the schema, semantics, and guarantees of events exchanged between services, ensuring producers and consumers agree on structure and versioning to prevent integration failures in event-driven architectures.

## Description

- Event contracts are the asynchronous counterpart to API contracts -- in event-driven architectures, services communicate by producing and consuming events through message brokers like Kafka, RabbitMQ, or SNS/SQS.
- Without formal contracts, producers and consumers inevitably drift apart: fields get added, renamed, or semantics change without notification.
- An event contract specifies the schema (field names, types, validation rules using JSON Schema, Avro, or Protocol Buffers), the semantics (what the event means), the delivery guarantees (at-most-once, at-least-once, or exactly-once), and the ordering guarantees.
- Schema registries centralize event schema management and enforce compatibility rules.
- Confluent Schema Registry is the most widely used for Kafka-based architectures, checking new schema versions against compatibility rules before they can be published.
- Backward compatibility means new consumers can read old events; forward compatibility means old consumers can read new events; full compatibility means both.
- The CloudEvents specification (CNCF) standardizes the metadata envelope for events with fields like `source`, `type`, `id`, `time`, and `datacontenttype`.
- This standardization enables cross-system interoperability and simplifies the development of generic event processing tools.
- Event versioning is unavoidable as systems evolve -- the best practice is to make additive changes, maintain backward compatibility, and version schemas explicitly.
- When breaking changes are necessary, a new event type is often preferable to a new version of an existing type, allowing old consumers to continue without modification.

## Types / Categories

- **Notification events** signal that something happened but carry minimal data; consumers must query back for details (e.g., "OrderCreated" with only the order ID).
- **Event-carried state transfer** events include the full state of the entity, allowing consumers to build local projections without querying back.
- **Domain events** represent meaningful business occurrences (e.g., "PaymentReceived", "ShipmentDispatched") and drive business process choreography.
- **Integration events** are published specifically for cross-service communication, often simplified from the internal domain model.
- **Command events** instruct a consumer to take an action (e.g., "SendWelcomeEmail"); these blur the line between events and commands and should be used carefully.

## Key Concepts

- **Event schema** specifies the structure of an event payload, typically using formats like JSON Schema, Avro, or Protocol Buffers. Avro is especially popular in Kafka ecosystems because it supports schema evolution natively and its binary format is compact. JSON Schema is more accessible but lacks binary encoding benefits.

- **Schema registry** (e.g., Confluent Schema Registry) centralizes event schemas and enforces compatibility rules across versions. Producers register schemas before publishing, and consumers retrieve schemas to deserialize events. The registry becomes the single source of truth for event structure, preventing undocumented schema changes from causing deserialization failures.

- **Compatibility modes** (backward, forward, full) control how schemas can evolve without breaking existing consumers. Backward compatibility ensures new consumers can read old data (e.g., new fields have defaults). Forward compatibility ensures old consumers can read new data (e.g., consumers ignore unknown fields). Full compatibility requires both, providing the strongest guarantee.

- **CloudEvents** is a CNCF specification that standardizes event metadata (source, type, time, id) across systems and protocols. Adopting CloudEvents means that generic tools (routers, filters, loggers, dead letter handlers) can process events from any source without understanding the business payload.

- **Delivery guarantees** (at-most-once, at-least-once, exactly-once) define how the messaging system handles failures and duplicates. At-most-once is fire-and-forget. At-least-once guarantees delivery but may deliver duplicates, requiring idempotent consumers. Exactly-once is the strongest guarantee but the hardest to achieve, often requiring transactional integration between the broker and the consumer's state store.

- **Event envelope** separates metadata (routing, tracing, versioning) from the business payload for clean separation of concerns. The envelope carries information like correlation IDs, trace context, schema version, and content type. This separation allows infrastructure code (routers, loggers) to process events without deserializing the business payload.

## Diagram

The producer registers its schema before publishing, and consumers fetch the schema by ID so incompatible changes are rejected at the registry.

```mermaid
sequenceDiagram
    participant P as Producer
    participant R as Schema Registry
    participant K as Broker topic
    participant C as Consumer
    P->>R: Register OrderCreated v2
    R->>R: Check compatibility with v1 (BACKWARD)
    alt Compatible
        R-->>P: schema id 42
    else Breaking change
        R-->>P: 409 rejected
    end
    P->>K: Publish envelope + payload (schema id 42)
    K->>C: Deliver event
    C->>R: Fetch schema 42 (cached after first call)
    R-->>C: OrderCreated v2
    C->>C: Deserialize and process (dedupe by event id)
```

## Sample Code

A CloudEvents-style envelope with a versioned payload, and a small consumer that validates the event and deduplicates by ID for at-least-once delivery.

```python
import json
import uuid
from datetime import datetime, timezone

def make_order_created(order_id: str, total_cents: int) -> dict:
    return {
        # Envelope: routing, tracing, versioning metadata (CloudEvents attributes)
        "specversion": "1.0",
        "id": str(uuid.uuid4()),
        "source": "/services/orders",
        "type": "com.example.order.created.v2",
        "time": datetime.now(timezone.utc).isoformat(),
        "datacontenttype": "application/json",
        "correlationid": str(uuid.uuid4()),
        # Payload: event-carried state transfer, consumers need no call back
        "data": {
            "order_id": order_id,
            "total_cents": total_cents,
            "currency": "USD",
            "coupon": None,        # added in v2 as optional: backward compatible
        },
    }

REQUIRED = {"specversion", "id", "source", "type", "time", "data"}
seen_ids: set[str] = set()         # use a durable store in production

def handle(raw: bytes) -> None:
    event = json.loads(raw)
    missing = REQUIRED - event.keys()
    if missing:
        raise ValueError(f"invalid event, missing {sorted(missing)}")
    if event["id"] in seen_ids:    # at-least-once delivery means duplicates happen
        return
    seen_ids.add(event["id"])
    print("processing", event["type"], event["data"]["order_id"])

evt = json.dumps(make_order_created("o-1001", 4599)).encode()
handle(evt)
handle(evt)                        # duplicate delivery is ignored
```

## Detect a semantic schema break

An integer price field survives a type check when its unit changes. Require an explicit unit and reject ambiguous events before aggregation. Persist the original event for controlled replay.

```python
events = [{"amount": 125, "unit": "cents"}, {"amount": 125}]
print([e["amount"] for e in events if e.get("unit") == "cents"])
```

```text
[125]
```

## Common Interview Questions

- How do you handle schema evolution in an event-driven architecture without breaking existing consumers?
- What is the difference between backward and forward compatibility in event schemas?
- Explain the role of a schema registry and how it prevents integration failures.
- What are the tradeoffs between notification events and event-carried state transfer?
- How would you implement exactly-once event processing in a system using Kafka?

## Real-World Examples

- **Confluent Platform and Kafka:** Confluent Schema Registry is the industry standard for managing Avro, Protobuf, and JSON Schema in Kafka-based architectures. Companies like LinkedIn, Uber, and Netflix use it to enforce schema compatibility across thousands of event topics.
- **Amazon EventBridge:** AWS EventBridge uses event schema registries and the CloudEvents-inspired event format to route events between AWS services, SaaS applications, and custom applications with schema discovery and validation.
- **Shopify's event-driven architecture:** Shopify publishes domain events for order, product, and customer changes that power their webhook system and third-party app ecosystem. Their event contracts define the schema and delivery semantics that thousands of app developers depend on.

## Review questions

**1. Why avoid defaulting the missing unit?**

Two producers may interpret the same value a hundredfold differently.

**2. How can a migration preserve history?**

Version the schema, retain the old conversion and test replay from both versions against a shared fixture.

## Useful Links

- [CloudEvents Specification](https://cloudevents.io/)
- [Confluent Schema Registry Documentation](https://docs.confluent.io/platform/current/schema-registry/)
- [Apache Avro Specification](https://avro.apache.org/docs/current/specification/)
- [Martin Fowler — What Do You Mean by "Event-Driven"?](https://martinfowler.com/articles/201701-event-driven.html)
- [AsyncAPI Specification](https://www.asyncapi.com/)
