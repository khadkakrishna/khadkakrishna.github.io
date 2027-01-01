# Circuit Breakers and Timeouts

> **TLDR:** Circuit breakers and timeouts are resilience patterns that prevent cascading failures in distributed systems by failing fast when a downstream dependency is unhealthy, rather than letting failures propagate and exhaust resources.

## Description

- In a distributed system composed of many services communicating over the network, any downstream dependency can fail at any time. Without protective measures, a single slow or failing service can cascade into a system-wide outage.
- Consider a scenario where Service A calls Service B, which calls Service C. If Service C becomes slow, requests from B to C pile up, exhausting B's thread pool, then A's calls to B also time out, exhausting A's thread pool. Timeouts and circuit breakers are the primary defense against this cascading failure pattern.

- Timeouts are the most fundamental resilience mechanism: every network call should have a maximum duration the caller will wait before giving up. Without timeouts, a call to a hanging service blocks the calling thread indefinitely, and under load, all threads become blocked.
- Choosing the right timeout value is an art: too short and you get false failures during normal load spikes; too long and you accumulate blocked threads during real outages. A common approach is to set timeouts based on the 99th percentile latency with headroom, and to use separate connect timeouts and read timeouts.

- The circuit breaker pattern, popularized by Michael Nygard in "Release It!" and further described by Martin Fowler, adds intelligent failure management on top of timeouts. A circuit breaker wraps calls to a downstream service and tracks recent failures.
- It operates in three states: Closed (normal operation, requests pass through), Open (downstream considered unhealthy, requests fail immediately), and Half-Open (limited probe requests test if the downstream has recovered).
- When the failure rate exceeds a threshold in the Closed state, the circuit trips to Open. After a configured wait period, it transitions to Half-Open, and probe results determine whether it returns to Closed or goes back to Open.

- Circuit breakers provide several benefits beyond preventing cascading failures. They give the failing downstream time to recover by reducing load, improve user experience by failing fast with a meaningful error or fallback, and provide operational visibility through state change events and metrics.
- Complementary patterns include retry with exponential backoff and jitter, bulkhead isolation, and fallback strategies. Together, these form a comprehensive resilience toolkit. Libraries like Netflix Hystrix, Resilience4j, Polly, and Istio provide production-ready implementations.

## Types / Categories

- **Connect timeout**: The maximum time to wait for a TCP connection to be established with the downstream service. This is typically short (1-5 seconds) because connection establishment should be fast. A connect timeout failure usually indicates the downstream host is unreachable or overloaded at the OS level.

- **Read/response timeout**: The maximum time to wait for the downstream service to send a response after the connection is established. This should be tuned to the expected response time of the specific endpoint, typically based on latency percentiles. Different endpoints on the same service may warrant different read timeouts.

- **Circuit breaker (count-based)**: Trips to Open after a specified number of consecutive failures or when the failure rate exceeds a threshold within a sliding window of N requests. This is the simplest configuration and works well for services with consistent traffic volumes.

- **Circuit breaker (time-based)**: Evaluates the failure rate within a sliding time window (e.g., the last 30 seconds) rather than a fixed number of requests. This adapts better to varying traffic volumes but can be slow to trip during low-traffic periods when few requests are made within the window.

- **Bulkhead isolation**: Limits the number of concurrent calls to a particular downstream service, preventing it from consuming all available threads or connections. Named after ship bulkheads that contain flooding to one compartment, this pattern ensures that one failing dependency cannot take down calls to healthy dependencies that share the same thread pool.

- **Retry with exponential backoff and jitter**: Automatically retries failed requests with exponentially increasing delays (e.g., 100ms, 200ms, 400ms, 800ms) plus random jitter to prevent synchronized retry storms. This handles transient failures gracefully but must be combined with a circuit breaker to avoid endlessly retrying against a persistently failing service.

## Key Concepts

- **Timeout design**: Every network call must have a timeout, and the timeout value should be informed by the downstream service's actual latency distribution. A common practice is to set the timeout at the 99th or 99.9th percentile latency plus a safety margin. Separate connect and read timeouts allow finer-grained control: a short connect timeout catches unreachable hosts quickly, while a longer read timeout accommodates legitimate processing time. Timeout values should be revisited as downstream performance characteristics change.

- **Circuit breaker states (Closed, Open, Half-Open)**: In the Closed state, all requests flow through normally and the circuit breaker monitors for failures. When the failure rate exceeds the configured threshold, the circuit transitions to Open, and all subsequent requests fail immediately with a predetermined error or fallback response. After a configurable wait duration, the circuit moves to Half-Open, allowing a small number of test requests through. If these succeed, the circuit returns to Closed; if they fail, it returns to Open for another wait period.

- **Failure detection thresholds**: The circuit breaker must be configured with criteria for what constitutes a "failure" (timeouts, 5xx errors, connection refusals, specific exceptions) and what failure rate triggers the circuit to open. Too sensitive and the circuit trips on normal variance; too insensitive and it fails to protect against real outages. Typical configurations use a sliding window of 10-100 requests with a failure threshold of 50%, but these values must be tuned to the specific service's characteristics and the cost of false positives vs. false negatives.

- **Fallback strategies**: When a circuit is open, the caller needs an alternative behavior. Options include returning cached data (stale but functional), returning a default value (e.g., an empty list or a generic recommendation), calling an alternative service (a secondary or simplified version), or gracefully degrading functionality (e.g., showing a product page without personalized recommendations). The best fallback depends on the business context and what the end user can tolerate.

- **Retry with backoff**: Retries handle transient failures like momentary network glitches or brief service restarts. Exponential backoff prevents retry storms by spreading retries over time. Adding random jitter (typically between 0 and the full backoff interval) prevents multiple callers from retrying in lockstep after a shared failure. Retries must be limited to idempotent operations to avoid duplicating side effects, and the total retry budget should be bounded by a circuit breaker to prevent infinite retries against a persistently failing service.

- **Bulkhead isolation**: Named after watertight compartments in ships, bulkheads limit the blast radius of a failing dependency. By allocating a dedicated thread pool or semaphore to each downstream service, a slow or failing dependency can only exhaust its own allocated resources, not the shared resources used by calls to other services. This prevents the common failure mode where one slow dependency consumes all threads, causing timeouts to every other dependency even though they are healthy.

- **Thundering herd problem**: When a circuit breaker transitions from Open to Half-Open, or when a failed service comes back online, a sudden flood of requests can overwhelm the recovering service. Rate limiting the Half-Open state (allowing only a small number of probe requests) and implementing gradual ramp-up (slowly increasing traffic to a recovered service) help prevent this problem.

## Diagram

The circuit breaker opens after repeated failures, rejects calls fast, then probes with limited traffic in a half-open state before closing again.

```mermaid
stateDiagram-v2
    [*] --> Closed
    Closed --> Open: failures exceed threshold
    Closed --> Closed: success, reset counter
    Open --> HalfOpen: cool-down timer elapsed
    Open --> Open: reject immediately, fail fast
    HalfOpen --> Closed: probe calls succeed
    HalfOpen --> Open: any probe fails
```

## Sample Code

A thread-safe circuit breaker combined with a per-call timeout and a fallback.

```python
import threading
import time
from concurrent.futures import ThreadPoolExecutor, TimeoutError as FutureTimeout

class CircuitOpenError(Exception):
    pass

class CircuitBreaker:
    def __init__(self, failure_threshold=3, reset_timeout=5.0, call_timeout=0.5):
        self.threshold, self.reset_timeout, self.call_timeout = failure_threshold, reset_timeout, call_timeout
        self.failures, self.opened_at, self.state = 0, 0.0, "closed"
        self.lock = threading.Lock()
        self.pool = ThreadPoolExecutor(max_workers=8)   # bulkhead: bounded concurrency

    def call(self, fn, *args, fallback=None):
        with self.lock:
            if self.state == "open":
                if time.monotonic() - self.opened_at < self.reset_timeout:
                    if fallback: return fallback()
                    raise CircuitOpenError("failing fast")
                self.state = "half_open"                # let a probe through
        try:
            result = self.pool.submit(fn, *args).result(timeout=self.call_timeout)
        except (FutureTimeout, Exception):
            self._record_failure()
            if fallback: return fallback()
            raise
        self._record_success()
        return result

    def _record_failure(self):
        with self.lock:
            self.failures += 1
            if self.state == "half_open" or self.failures >= self.threshold:
                self.state, self.opened_at = "open", time.monotonic()

    def _record_success(self):
        with self.lock:
            self.failures, self.state = 0, "closed"

breaker = CircuitBreaker()
def slow_dependency():
    time.sleep(2)                                       # exceeds the 0.5s timeout
for _ in range(5):
    print(breaker.call(slow_dependency, fallback=lambda: "cached default"))
```

## Limit half-open probes

After a failure threshold the breaker suppresses ordinary calls. A cooldown enables one trial. If every caller probes at once, a recovering dependency can immediately overload again.

```python
next_probe = 10
for now in [9, 10, 10, 11, 15]:
    if now >= next_probe:
        print("probe", now)
        next_probe = now + 5
```

```text
probe 10
probe 15
```

## Common Interview Questions

- **Explain the circuit breaker pattern and its three states. Why is the Half-Open state important?** The circuit breaker monitors calls to a downstream service. In the Closed state, calls proceed normally. When failures exceed a threshold, the circuit Opens and all calls fail immediately. After a wait period, it enters Half-Open to test recovery with a few probe requests. The Half-Open state is critical because without it, the circuit would either stay open forever (requiring manual intervention) or transition directly to Closed (potentially overwhelming a still-recovering service).

- **How do you choose the right timeout value for a service call?** Measure the downstream service's latency distribution under normal conditions. Set the read timeout at the 99th or 99.9th percentile plus a safety margin. Use a short connect timeout (1-3 seconds) since TCP handshakes should be fast. Consider that different endpoints may need different timeouts. Avoid setting timeouts too low (causes false failures under load) or too high (accumulates blocked threads during outages). Monitor and adjust as the downstream service's performance evolves.

- **How do circuit breakers prevent cascading failures? Walk through a concrete example.** Service A calls Service B, which calls Service C. Service C begins responding slowly (e.g., due to a database issue). Without circuit breakers, B's threads block waiting for C, then A's threads block waiting for B, and the entire chain fails. With a circuit breaker on B's calls to C, after enough timeouts the circuit opens, B immediately returns a fallback response to A, and both A and B remain functional. C also benefits because the reduced load gives it a chance to recover.

- **What is the difference between a circuit breaker and a retry policy? How do they work together?** A retry policy handles transient failures by repeating failed requests, while a circuit breaker handles persistent failures by stopping requests entirely. They complement each other: retries handle brief glitches, and the circuit breaker prevents retries from continuing endlessly when a service is persistently down. The typical composition is: request goes through the circuit breaker, and if allowed, the retry policy handles transient failures within the circuit breaker's scope.

- **What is bulkhead isolation and when would you use it?** Bulkhead isolation assigns separate resource pools (thread pools, connection pools, semaphores) to each downstream dependency. You would use it when your service calls multiple downstream services and you want to ensure that a failure in one dependency cannot exhaust resources shared with others. For example, if your service calls both a payment service and a recommendation service, bulkhead isolation ensures that a slow recommendation service cannot consume all threads and prevent payment processing.

## Real-World Examples

- **Netflix Hystrix**: Netflix pioneered the circuit breaker pattern at scale with Hystrix, which wrapped every inter-service call in their microservice architecture with circuit breaker, timeout, bulkhead, and fallback logic. Hystrix enabled Netflix to maintain a functional streaming experience even when individual microservices failed, by gracefully degrading features like personalized recommendations while keeping core playback working. Though now in maintenance mode, Hystrix's design influenced virtually every subsequent resilience library.

- **AWS SDK retry and backoff**: The AWS SDKs implement exponential backoff with jitter for all API calls by default. When an API call to a service like DynamoDB or S3 returns a throttling error (HTTP 429) or a transient server error (HTTP 500/503), the SDK automatically retries with increasing delays. The jitter prevents thousands of clients from retrying simultaneously after a service blip. This is built into the SDK so that application developers get resilient behavior without explicit configuration.

- **Istio service mesh circuit breaking**: Istio implements circuit breaking at the infrastructure layer, transparently wrapping service-to-service calls with configurable circuit breaker policies. This moves resilience logic out of application code and into the service mesh proxy (Envoy). Operators can configure connection pool limits (bulkheads), outlier detection (circuit breaking based on consecutive errors), and retry policies centrally, providing consistent resilience across services written in different languages and frameworks.

## Review questions

**1. Why does only one call at second ten pass?**

The first advances the deadline. A concurrent implementation needs an atomic reservation.

**2. What does a failed probe change?**

Reopen the breaker and start a new cooldown. Bound the probe itself with a timeout.

## Useful Links

- [Martin Fowler: Circuit Breaker](https://martinfowler.com/bliki/CircuitBreaker.html)
- [Netflix Hystrix (Archived)](https://github.com/Netflix/Hystrix/wiki)
- [Resilience4j Documentation](https://resilience4j.readme.io/docs)
- [AWS: Timeouts, Retries, and Backoff with Jitter](https://aws.amazon.com/builders-library/timeouts-retries-and-backoff-with-jitter/)
- [Wikipedia: Circuit breaker design pattern](https://en.wikipedia.org/wiki/Circuit_breaker_design_pattern)
