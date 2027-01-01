# Event Bus for Product Events

> **TLDR:** An event bus is a central messaging backbone that broadcasts product events (user signed up, order placed, payment processed) to all interested services in a decoupled, asynchronous manner, enabling an event-driven architecture where new features are built by subscribing to existing event streams.

## Description

- An event bus is a central messaging infrastructure that broadcasts product events to all interested services in a decoupled, asynchronous manner.
- When something significant happens in the system -- a user signs up, an order is placed, a payment is processed -- the originating service publishes an event to the bus. Any other service that cares subscribes to the relevant topic and reacts independently. The publisher does not know which services consume its events.
- This pattern enables an event-driven architecture (EDA) that fundamentally changes how systems are built and extended. In a traditional request-driven architecture, adding a new feature requires modifying the originating service.
- In an event-driven architecture, the user service simply publishes a `user.signup` event, and any new reactions (welcome email, free trial creation, analytics tracking) are added by subscribing -- no changes to the user service required. This decoupling dramatically reduces coordination between teams.
- The event bus is typically implemented using Apache Kafka, AWS EventBridge, Google Cloud Pub/Sub, or a similar platform. Events are published to named topics following a naming convention (e.g., `domain.entity.action`).
- Each event has a well-defined schema (typically Avro, Protobuf, or JSON Schema) registered in a schema registry, which enforces backward compatibility so producers can evolve schemas without breaking consumers.
- Every event should include a standard envelope of metadata alongside the business payload: a unique event ID (for idempotency), a timestamp, the source service name, a correlation ID (for distributed tracing), and a schema version.
- The correlation ID is particularly important because it lets you trace the full chain of actions triggered by a single user request across multiple services.
- At-least-once delivery is the standard guarantee for event buses. This means consumers may receive the same event more than once, so they must be idempotent.
- Common idempotency strategies include deduplication tables (storing processed event IDs), conditional writes, and naturally idempotent operations (setting a field to a value rather than incrementing it).

## Types / Categories

- **Log-based event bus (Kafka, Kinesis)**: Events are stored in a durable, ordered, partitioned log. Consumers manage their own offsets and can replay events. Best for high-throughput, event-sourced systems.
- **Broker-based event bus (RabbitMQ, ActiveMQ)**: Events are routed through a message broker with exchange/queue binding rules. Messages are deleted after consumption. Better for complex routing but without replay capability.
- **Cloud-native event bus (EventBridge, Pub/Sub)**: Managed services with built-in filtering, routing, and integration with cloud services. Lower operational overhead but less control.
- **In-process event bus**: Events are dispatched within a single application process using observer/pub-sub patterns. No network overhead but limited to single-process scope. Used in frameworks like Spring Events, MediatR.

## Key Concepts

- **Event schema and contracts**: Each event has a well-defined schema (typically in Avro, Protobuf, or JSON Schema) with a schema registry to enforce backward compatibility and enable safe evolution. Schema contracts are the API of an event-driven system -- breaking them breaks downstream consumers.

- **Topic-based routing**: Events are published to named topics (e.g., `orders.placed`, `users.signup`). Consumers subscribe to the topics relevant to their domain. Topic naming conventions and governance are critical for maintaining a navigable event ecosystem as the system grows.

- **At-least-once delivery**: The bus guarantees that events are delivered at least once. Consumers must be idempotent or use deduplication to handle redeliveries correctly. This is a fundamental design constraint that shapes how every consumer is built.

- **Event envelope**: Each event includes metadata (event ID, timestamp, source service, correlation ID, schema version) alongside the business payload. This metadata enables distributed tracing, debugging, audit logging, and replay.

- **Decoupled producers and consumers**: The publishing service does not know or care which services consume its events, enabling independent deployment and scaling. This decoupling is the primary benefit of the event bus pattern and the key enabler of autonomous team development.

- **Event sourcing synergy**: When combined with event sourcing, the event bus becomes the system of record. Downstream services build materialized views by replaying the event log, and the current state of any entity can be reconstructed from its event history.

## Diagram

The user service publishes a single `user.signup` event to a topic validated against the schema registry, and independent consumers react without the publisher knowing about them.

```mermaid
flowchart LR
    US["User service"] -->|"1. validate schema"| SR["Schema registry"]
    US -->|"2. publish user.signup"| T["Topic: users.signup"]
    T --> C1["Welcome email service"]
    T --> C2["Trial provisioning service"]
    T --> C3["Analytics pipeline"]
    C1 --> D1[("Dedup table: event_id")]
    C2 --> D2[("Dedup table: event_id")]
    T -.->|"after repeated failures"| DLQ["Dead-letter topic"]
```

## Sample Code

A JSON event envelope plus an idempotent Kafka consumer that deduplicates on `event_id` so at-least-once redelivery is harmless.

```python
import json, uuid, sqlite3
from datetime import datetime, timezone
from confluent_kafka import Producer, Consumer

def make_event(event_type: str, payload: dict, correlation_id: str) -> dict:
    return {
        "event_id": str(uuid.uuid4()),               # idempotency key
        "type": event_type,                          # domain.entity.action
        "schema_version": 2,
        "source": "user-service",
        "correlation_id": correlation_id,            # ties together a request across services
        "occurred_at": datetime.now(timezone.utc).isoformat(),
        "data": payload,
    }

producer = Producer({"bootstrap.servers": "kafka:9092", "enable.idempotence": True})
evt = make_event("user.signup", {"user_id": 42, "plan": "trial"}, "req-9f3a")
producer.produce("users.signup", key="42", value=json.dumps(evt))  # key keeps per-user order
producer.flush()

db = sqlite3.connect("processed.db")
db.execute("CREATE TABLE IF NOT EXISTS processed (event_id TEXT PRIMARY KEY)")

consumer = Consumer({"bootstrap.servers": "kafka:9092", "group.id": "welcome-email",
                     "enable.auto.commit": False, "auto.offset.reset": "earliest"})
consumer.subscribe(["users.signup"])

while True:
    msg = consumer.poll(1.0)
    if msg is None or msg.error():
        continue
    event = json.loads(msg.value())
    try:
        db.execute("INSERT INTO processed VALUES (?)", (event["event_id"],))
        # ... send the welcome email here ...
        db.commit()
    except sqlite3.IntegrityError:
        pass                                         # duplicate delivery: skip silently
    consumer.commit(msg)                             # commit offset only after handling
```

## Distinguish a fan-out from a duplicate

A purchase event must reach both a receipt sender and an analytics consumer. Global deduplication by event alone would suppress one subscriber. Scope the receipt to the subscriber performing the effect.

```python
seen = set()
for consumer in ["mail", "stats", "mail"]:
    receipt = (consumer, "order-9")
    if receipt not in seen:
        seen.add(receipt)
        print(receipt)
```

```text
('mail', 'order-9')
('stats', 'order-9')
```

## Common Interview Questions

- What is the difference between an event bus and direct service-to-service calls?
- How do you ensure backward compatibility when evolving event schemas?
- Explain idempotency in the context of event consumers. Why is it necessary?
- How would you design an event bus for a microservices architecture?
- What is the difference between event notification, event-carried state transfer, and event sourcing?

## Real-World Examples

- **Uber**: Uses Kafka as its central event bus. Every ride request, driver location update, surge pricing change, and trip completion is published as an event. Dozens of services (pricing, matching, ETAs, analytics, fraud detection) consume these events independently, enabling Uber's complex real-time system.
- **Netflix**: Uses an event-driven architecture with Kafka for broadcasting events like "user started watching," "playback quality changed," and "content added to catalog." These events feed recommendation engines, A/B testing platforms, content delivery optimization, and real-time analytics dashboards.
- **Segment (Twilio)**: A customer data platform built entirely around an event bus. Customer events (page views, purchases, signups) are published to a central bus and fanned out to hundreds of integration destinations (analytics tools, marketing platforms, data warehouses).

## Review questions

**1. Where should the receipt live?**

Persist it with each consumer’s effect or use a destination that accepts the same stable operation ID.

**2. Can one consumer acknowledge for the others?**

Only if it durably records their pending work. Otherwise an outage in one subscriber can lose delivery.

## Useful Links

- [Designing Event-Driven Systems -- Ben Stopford (Confluent)](https://www.confluent.io/designing-event-driven-systems/)
- [Apache Kafka Documentation -- Use Cases](https://kafka.apache.org/documentation/#uses)
- [Martin Fowler -- What do you mean by "Event-Driven"?](https://martinfowler.com/articles/201701-event-driven.html)
- [Amazon EventBridge -- Event Bus for AWS](https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-event-bus.html)
- [Confluent Schema Registry](https://docs.confluent.io/platform/current/schema-registry/index.html)
