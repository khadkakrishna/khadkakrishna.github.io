# Retries, Timeouts, and Idempotency

> **TLDR:** Timeouts prevent indefinite waiting, retries recover from transient failures, and idempotency ensures repeated requests produce the same result -- together they form the foundation of fault-tolerant distributed communication.

## Description

- In distributed systems, network calls fail -- servers crash, networks partition, packets are lost, and services become temporarily overloaded.
- Retries, timeouts, and idempotency are the three complementary mechanisms that make service-to-service communication resilient, and without them a single slow or failed dependency can cascade into a system-wide outage.
- Timeouts set an upper bound on how long a caller waits for a response, preventing a slow or hung service from blocking the caller's threads or connections indefinitely and eventually exhausting its resource pools.
- Setting appropriate timeouts is surprisingly difficult: too short and you abandon requests that would have succeeded; too long and you waste resources waiting.
- Timeouts should be informed by the downstream service's measured latency distribution, typically set at the p99 or p99.9 plus a small buffer.
- Retries handle transient failures -- temporary conditions like network blips, server restarts, or brief overloads that resolve themselves.
- Key design decisions include how many times to retry, how long to wait between retries, and which errors are retryable.
- Exponential backoff (doubling the wait time between retries) prevents hammering a recovering service, and adding jitter prevents the thundering herd problem where many clients retry simultaneously.
- Idempotency is the property that performing an operation multiple times produces the same result as performing it once.
- GET, PUT, and DELETE are idempotent by HTTP specification, but POST is not -- which is why creating a payment or placing an order via POST requires explicit idempotency design using idempotency keys.
- The server records which keys it has processed and returns the stored result for duplicate keys, preventing double charges, duplicate orders, or repeated side effects.
- Retry budgets are an important refinement that limits the total retry rate across all clients, ensuring that a failing service does not receive more retry traffic than original traffic and making the overload worse.

## Types / Categories

- **Connection timeout** limits how long the client waits to establish a TCP connection to the server; detects unreachable servers quickly.
- **Read/response timeout** limits how long the client waits for a response after the connection is established; detects slow or hung servers.
- **Immediate retry** retries failed requests without delay; appropriate only for errors that are very likely transient (e.g., connection reset).
- **Exponential backoff with jitter** increases wait time exponentially between retries with random variation; prevents thundering herds.
- **Retry budget** limits the aggregate retry rate across all clients to prevent retry storms from overwhelming a recovering service.
- **Idempotency key** is a client-generated unique token that allows the server to detect and deduplicate repeated requests.

## Key Concepts

- **Timeouts** set an upper bound on how long a caller waits for a response, preventing resource exhaustion from slow or unresponsive services. There are typically two timeouts to configure: a connection timeout (how long to wait for the TCP handshake) and a response timeout (how long to wait for the response after connecting). Both should be set based on measured latency distributions, not arbitrary round numbers.

- **Exponential backoff with jitter** spaces out retry attempts exponentially and adds randomness to prevent thundering herd problems when many clients retry simultaneously. A typical implementation: wait 100ms, then 200ms, then 400ms, each with +/- 50% random jitter. This spreads retry load over time, giving the recovering service breathing room.

- **Idempotency keys** (client-generated unique tokens) allow servers to detect and deduplicate repeated requests safely. The server stores the result associated with each idempotency key. When it receives a request with a key it has seen before, it returns the stored result without re-executing the operation. Stripe popularized this pattern for payment APIs, where double-charging is unacceptable.

- **Retry budgets** limit the total number or rate of retries across all clients to prevent retry storms from overwhelming a recovering service. If a service is down and 1,000 clients each retry 3 times, the recovering service sees 4,000 requests instead of 1,000. Retry budgets cap the retry-to-original ratio (e.g., 10%), limiting total traffic to 1,100 requests.

- **Circuit breakers** complement retries by stopping calls entirely when a service is consistently failing, giving it time to recover. A circuit breaker tracks the failure rate of calls to a downstream service. When failures exceed a threshold, the circuit "opens" and all calls fail immediately (fast-fail) for a configurable duration. This prevents resource exhaustion and gives the downstream service space to recover.

- **Safe vs. unsafe HTTP methods** distinguish operations that are inherently idempotent (GET, PUT, DELETE) from those that are not (POST) without explicit design. GET is safe and idempotent: it can be retried freely. PUT is idempotent by definition: setting a resource to a specific state multiple times has the same effect. POST creates a new resource each time unless the server implements idempotency key checking.

## Diagram

A timed-out charge is retried with the same idempotency key, so the server returns the stored result instead of charging twice.

```mermaid
sequenceDiagram
    participant C as Client
    participant S as Server
    participant D as Idempotency store
    C->>S: POST /charges (Idempotency-Key: k1)
    S->>D: Lookup k1
    D-->>S: Not found
    S->>S: Charge card once
    S->>D: Save result for k1
    S--xC: Response lost (client timeout)
    Note over C: Wait backoff = random(0, base * 2^attempt)
    C->>S: Retry POST /charges (Idempotency-Key: k1)
    S->>D: Lookup k1
    D-->>S: Stored result
    S-->>C: 201 Created (same result, no second charge)
```

## Sample Code

A retry helper with per-call timeout, exponential backoff with full jitter, a retry budget, and an idempotency key reused across attempts.

```python
import random
import time
import uuid
import requests

RETRYABLE = {429, 500, 502, 503, 504}

class RetryBudget:
    """Allow retries only up to a fraction of recent requests."""
    def __init__(self, ratio=0.1):
        self.ratio, self.requests, self.retries = ratio, 0, 0
    def can_retry(self):
        return self.retries < max(1, self.requests * self.ratio)

budget = RetryBudget()

def post_with_retries(url, payload, max_attempts=4, base=0.2, cap=5.0):
    key = str(uuid.uuid4())                    # same key for every attempt
    budget.requests += 1
    for attempt in range(max_attempts):
        try:
            resp = requests.post(
                url, json=payload,
                headers={"Idempotency-Key": key},
                timeout=(1.0, 3.0),            # (connect, read) timeouts
            )
            if resp.status_code not in RETRYABLE:
                return resp
        except (requests.ConnectionError, requests.Timeout):
            pass
        if attempt == max_attempts - 1 or not budget.can_retry():
            break
        budget.retries += 1
        # Full jitter spreads retries so clients do not stampede together
        time.sleep(random.uniform(0, min(cap, base * 2 ** attempt)))
    raise RuntimeError("request failed after retries")
```

## Replay a lost response

An order commits but its acknowledgment disappears. The retry carries the same operation key. Associate it with both the original arguments and outcome so a changed request cannot inherit a previous result.

```python
saved = {}
for key, amount in [("r1", 40), ("r1", 40), ("r1", 60)]:
    old = saved.setdefault(key, (amount, len(saved) + 1))
    print(old[1] if old[0] == amount else "conflict")
```

```text
1
1
conflict
```

## Common Interview Questions

- How would you implement an idempotent payment API that can safely handle retries?
- What is the thundering herd problem, and how do exponential backoff and jitter mitigate it?
- How do you choose appropriate timeout values for a service-to-service call?
- Explain the relationship between retries, circuit breakers, and retry budgets.
- What happens when retry logic is implemented at multiple layers of a system (e.g., client, gateway, and service)?

## Real-World Examples

- **Stripe's idempotency:** Stripe requires idempotency keys for all POST requests that create charges, transfers, or refunds. Their implementation stores results for 24 hours, allowing clients to safely retry failed payment requests without risk of double-charging.
- **AWS SDK retry behavior:** AWS SDKs implement exponential backoff with jitter by default for all API calls. The retry configuration is tunable per client, and AWS publishes best-practice guidance for retry strategies specific to each service.
- **Google SRE's approach to overload:** Google's SRE team uses per-service retry budgets and adaptive circuit breakers to prevent retry amplification across their service mesh, ensuring that a single service's failure does not cascade into a system-wide outage.

## Review questions

**1. What must be atomic in production?**

The effect and its receipt need a shared commit or an equivalent downstream deduplication guarantee.

**2. How long must receipts live?**

Cover the supported retry and redelivery horizon. Define what happens beyond it.

## Useful Links

- [AWS — Exponential Backoff and Jitter](https://aws.amazon.com/blogs/architecture/exponential-backoff-and-jitter/)
- [Stripe — Designing Robust and Predictable APIs with Idempotency](https://stripe.com/blog/idempotency)
- [Google SRE Book — Handling Overload (Chapter 21)](https://sre.google/sre-book/handling-overload/)
- [Martin Fowler — Circuit Breaker](https://martinfowler.com/bliki/CircuitBreaker.html)
- [Microsoft — Retry Pattern](https://docs.microsoft.com/en-us/azure/architecture/patterns/retry)
