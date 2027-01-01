# Service-to-Service Communication

> **TLDR:** Service-to-service communication covers the patterns and protocols services use to exchange data in distributed systems, with synchronous (request-response) and asynchronous (event-driven) styles offering distinct tradeoffs in coupling, latency, and failure handling.

## Description

- In a distributed system, services must communicate to fulfill user requests that span multiple bounded contexts.
- The two primary communication styles -- synchronous and asynchronous -- represent fundamentally different design philosophies with profound implications for coupling, latency, failure handling, and system complexity.
- Synchronous communication (typically HTTP or gRPC) follows the request-response pattern where a caller sends a request and blocks until a response arrives.
- It is the simplest model to reason about but creates temporal coupling -- both services must be running simultaneously, and the caller's latency includes the callee's processing time plus network overhead.
- If the downstream service is slow or unavailable, the caller is directly affected.
- Asynchronous communication (message queues, event streams) decouples services in time -- a producer publishes a message and continues without waiting for a response.
- This decoupling improves resilience, enables independent scaling, and smooths traffic spikes since the queue acts as a buffer.
- The tradeoff is increased complexity: eventual consistency, message ordering, duplicate handling, and dead letter management must all be addressed.
- Service discovery is a critical supporting concern in dynamic environments like Kubernetes and cloud auto-scaling, where service instances come and go.
- Mechanisms like DNS, Consul, Kubernetes Services, and Eureka maintain a registry of available instances so callers can find endpoints without hard-coded addresses.
- Client-side discovery (the caller queries the registry) and server-side discovery (a load balancer queries the registry) are the two main approaches.
- Circuit breakers, retries, timeouts, and bulkheads form the resilience layer of service-to-service communication.
- A circuit breaker detects consistently failing downstream services and short-circuits calls to prevent cascading failures.
- Retries with exponential backoff handle transient failures, timeouts prevent indefinite blocking, and bulkheads isolate failures by partitioning resources so a problem with one downstream does not affect calls to others.

## Types / Categories

- **Synchronous request-response** (HTTP, gRPC) provides immediate responses and simple programming models but creates temporal coupling between services.
- **Asynchronous messaging** (RabbitMQ, SQS) uses queues to decouple producers from consumers, with guaranteed delivery and independent scaling.
- **Event streaming** (Kafka, Kinesis) provides an ordered, replayable log of events that multiple consumers can process independently.
- **Choreography** lets services react to events independently without a central coordinator, enabling loose coupling but making the overall flow harder to trace.
- **Orchestration** uses a central coordinator (saga orchestrator) to drive multi-service workflows, making the flow explicit but introducing a single point of control.
- **Service mesh** (Istio, Linkerd) provides infrastructure-level communication features like mTLS, retries, and observability transparently to application code.

## Key Concepts

- **Synchronous communication** (HTTP, gRPC) provides immediate responses but creates temporal coupling between services. When service A calls service B synchronously, A's availability is bounded by B's availability. Fan-out patterns (A calls B, C, and D) compound this risk, as the probability of at least one failure grows with each dependency.

- **Asynchronous communication** (message queues, event streams) decouples services in time, improving resilience but adding eventual consistency complexity. The producer does not know when (or if) the consumer processes the message. This means the system must handle cases where data is temporarily inconsistent, messages arrive out of order, or messages are delivered more than once.

- **Service discovery** (DNS, Consul, Kubernetes services) lets services find each other dynamically without hard-coded addresses. In a Kubernetes environment, a Service resource provides a stable DNS name that routes to healthy pods. In non-Kubernetes environments, tools like Consul or Eureka maintain a registry that services query to find instances.

- **Circuit breakers** prevent cascading failures by detecting when a downstream service is unhealthy and short-circuiting calls. After a configurable number of failures, the circuit "opens" and all calls fail immediately (fast-fail) rather than waiting for timeouts. After a cooldown period, the circuit moves to "half-open" and allows a probe request to test if the service has recovered.

- **Saga pattern** coordinates multi-service transactions through a sequence of local transactions with compensating actions for rollback. Since distributed transactions (two-phase commit) are impractical in microservices, sagas break a workflow into steps. If step 3 fails, compensating actions undo steps 1 and 2. Choreography-based and orchestration-based sagas are the two implementation approaches.

- **Service mesh** (Istio, Linkerd) provides infrastructure-level communication features like mTLS, retries, and observability without changing application code. A sidecar proxy (Envoy) is injected alongside each service instance, handling all network communication. This moves cross-cutting concerns from application libraries to infrastructure, enabling consistent policies across polyglot services.

## Diagram

A synchronous call guarded by a circuit breaker, contrasted with an asynchronous event published to a broker.

```mermaid
sequenceDiagram
    participant O as Order Service
    participant CB as Circuit Breaker
    participant P as Payment Service
    participant K as Event Broker
    participant S as Shipping Service
    O->>CB: charge(order)
    CB->>P: POST /charges
    P-->>CB: 200 OK
    CB-->>O: success
    O->>K: publish OrderPaid
    K-->>O: ack
    Note over K,S: Consumer processes later, independently
    K->>S: deliver OrderPaid
    S->>S: create shipment
    S-->>K: ack
    Note over CB,P: After N failures the circuit opens and calls fail fast
```

## Sample Code

A minimal circuit breaker that fails fast after repeated downstream failures and probes for recovery after a cool-down.

```python
import time

class CircuitOpen(Exception):
    pass

class CircuitBreaker:
    def __init__(self, max_failures=3, reset_after=10.0):
        self.max_failures = max_failures
        self.reset_after = reset_after
        self.failures = 0
        self.opened_at = None          # None means the circuit is closed

    def call(self, fn, *args, **kwargs):
        if self.opened_at is not None:
            if time.monotonic() - self.opened_at < self.reset_after:
                raise CircuitOpen("failing fast")   # protect the downstream
            # Half-open: allow one trial call through
        try:
            result = fn(*args, **kwargs)
        except Exception:
            self.failures += 1
            if self.failures >= self.max_failures:
                self.opened_at = time.monotonic()   # (re)open the circuit
            raise
        self.failures = 0              # success closes the circuit
        self.opened_at = None
        return result

def flaky_payment_service():
    raise ConnectionError("payment service down")

breaker = CircuitBreaker()
for i in range(5):
    try:
        breaker.call(flaky_payment_service)
    except CircuitOpen:
        print(f"call {i}: short-circuited")
    except ConnectionError as e:
        print(f"call {i}: downstream error: {e}")
```

## Pass a shrinking deadline

A caller spends part of its budget before invoking inventory. Giving inventory the original timeout lets work continue after the client has left. Keep a reserve for response processing.

```python
budget, reserve = 300, 40
for elapsed in [80, 280]:
    print(max(0, budget - elapsed - reserve))
```

```text
180
0
```

## Common Interview Questions

- When would you choose synchronous communication over asynchronous, and vice versa?
- How does a circuit breaker prevent cascading failures in a microservices architecture?
- Explain the saga pattern and compare choreography-based and orchestration-based approaches.
- What is a service mesh, and when does the complexity of deploying one become justified?
- How does service discovery work in a Kubernetes environment compared to a traditional VM-based environment?

## Real-World Examples

- **Netflix's Hystrix (now Resilience4j):** Netflix pioneered the circuit breaker pattern at scale with Hystrix, which provided circuit breaking, bulkheading, and fallback mechanisms for their hundreds of microservices communicating over HTTP.
- **Uber's saga orchestration:** Uber uses a centralized saga orchestrator called Cadence (now Temporal) to coordinate complex multi-service workflows like ride booking, which involves matching, pricing, payment, and notification services.
- **LinkedIn's event-driven architecture:** LinkedIn processes trillions of events per day through Kafka, using event streaming to decouple services that power the feed, notifications, analytics, and recommendation systems.

## Review questions

**1. What should happen at zero?**

Skip the call and return the agreed degraded result or timeout.

**2. Why avoid sending a raw local monotonic timestamp?**

Its origin is process or machine specific. Propagate remaining time with transit costs accounted for.

## Useful Links

- [Martin Fowler — Microservices: Inter-Process Communication](https://martinfowler.com/articles/microservices.html)
- [Microsoft — Communication in a Microservice Architecture](https://docs.microsoft.com/en-us/dotnet/architecture/microservices/architect-microservice-container-applications/communication-in-microservice-architecture)
- [Chris Richardson — Microservices Patterns (Saga Pattern)](https://microservices.io/patterns/data/saga.html)
- [Istio Documentation](https://istio.io/latest/docs/)
- [Netflix — Fault Tolerance in a High Volume, Distributed System](https://netflixtechblog.com/fault-tolerance-in-a-high-volume-distributed-system-91ab4faae74a)
