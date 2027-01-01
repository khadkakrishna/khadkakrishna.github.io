# Load Shedding

> **TLDR:** Load shedding intentionally drops or rejects requests when a system is overloaded, sacrificing some requests to maintain acceptable service quality for the rest and preventing cascading failures.

## Description

- Load shedding is the practice of intentionally rejecting requests when a system detects it cannot serve all incoming traffic without degrading quality for everyone.
- Rather than attempting to process every request -- which under overload leads to slow responses, timeouts, retransmissions, and cascading failures -- load shedding sacrifices some requests to preserve capacity for work that can be completed successfully.
- The key insight is that overloaded systems exhibit counterintuitive behavior: as load increases beyond capacity, goodput (the rate of successfully completed requests) actually decreases.
- This happens because the system spends resources on requests that will eventually time out, retries compound the load, and resource contention causes all requests to slow down.
- Admission control is the mechanism that decides which requests to accept and which to reject.
- The simplest approach rejects requests when a system metric (CPU utilization, queue depth, concurrent request count, response latency) exceeds a threshold.
- More sophisticated approaches use priority-based shedding: low-priority requests (analytics pings, prefetches) are shed first, while high-priority requests (health checks, payments, authentication) are protected.
- Graceful degradation is a related but distinct concept -- instead of rejecting requests entirely, it serves reduced-quality responses such as cached data, simplified pages, or approximate results.
- Graceful degradation and load shedding are often used together: the system first degrades to reduce per-request cost, and if overload continues, it begins shedding excess requests entirely.
- Signaling overload to clients is critical for the feedback loop to work -- HTTP 429 (Too Many Requests) indicates rate limiting, while HTTP 503 (Service Unavailable) indicates temporary inability to handle requests.
- Both should include a `Retry-After` header, and well-behaved clients respect these signals and back off, while poorly behaved clients that ignore them are exactly the traffic that should be shed most aggressively.

## Types / Categories

- **Threshold-based shedding** rejects requests when a system metric (CPU, queue depth, concurrent requests) exceeds a configured limit.
- **Priority-based shedding** assigns priorities to request types and sheds low-priority requests first, preserving capacity for critical traffic.
- **CoDel (Controlled Delay)** drops requests based on how long they have waited in the queue (sojourn time) rather than queue length, preventing bufferbloat.
- **Token bucket / leaky bucket** limits the rate of accepted requests, smoothing out traffic bursts and providing a natural shedding mechanism.
- **Cooperative load shedding** propagates overload signals across services so upstream callers stop sending work that will be rejected downstream.
- **Adaptive shedding** dynamically adjusts rejection thresholds based on real-time system health metrics rather than static configuration.

## Key Concepts

- **Admission control** decides at the entry point whether to accept or reject a request based on current system load, queue depth, or resource utilization. The decision must be cheap to make -- if the admission control check itself is expensive, it defeats the purpose. Common signals include the number of in-flight requests, CPU utilization, response latency percentiles, and error rates.

- **Priority-based shedding** drops low-priority requests first, ensuring that critical traffic (health checks, payments) is served even during overload. This requires a priority classification system. Requests can be classified by endpoint (payment vs. analytics), by customer tier (premium vs. free), or by request type (read vs. write). The classification must be evaluated quickly at the admission point.

- **Graceful degradation** reduces functionality (e.g., serving cached data, disabling non-essential features) rather than failing entirely. Netflix's approach during outages is a classic example: when the recommendation service is overloaded, the homepage shows a generic "top 10" list instead of personalized recommendations. The user sees slightly worse content, but the service remains available.

- **HTTP 429 (Too Many Requests)** and **503 (Service Unavailable)** are the standard signals to clients that load shedding is active. The distinction matters: 429 typically means the client is sending too many requests (per-client rate limit), while 503 means the server is generally overloaded. Both should include `Retry-After` headers to guide client backoff behavior.

- **Cooperative load shedding** propagates overload signals across services so that upstream callers stop sending work that will be rejected downstream. If service B starts returning 503s, service A should stop sending requests to B (circuit breaker), shedding any new work destined for B. Without cooperation, rejected traffic simply retries, amplifying the overload.

- **CoDel (Controlled Delay)** is a queue management algorithm that drops packets based on sojourn time rather than queue length, preventing bufferbloat. Traditional queue-based shedding drops when the queue is full, but a full queue can contain stale requests that will time out anyway. CoDel drops requests that have been in the queue longer than a target delay, ensuring that served requests are still fresh and useful.

## Diagram

Admission control checks load and priority at the entry point, rejecting cheaply before any expensive work starts.

```mermaid
flowchart TD
    R["Incoming request"] --> C["Classify priority"]
    C --> L{"Load level"}
    L -->|"Normal (queue < 50%)"| A["Accept all priorities"]
    L -->|"High (50-80%)"| H{"Priority"}
    L -->|"Critical (> 80%)"| K{"Priority"}
    H -->|"Low"| X["Reject: 429 + Retry-After"]
    H -->|"Medium, high"| A
    K -->|"High only"| A
    K -->|"Low, medium"| Y["Reject: 503"]
    A --> W["Process request"]
    X --> Z["Cheap response, no backend work"]
    Y --> Z
```

## Sample Code

A priority-aware admission controller that sheds low-priority requests first as in-flight concurrency approaches the limit, with CoDel-style queue-delay shedding.

```python
import time
from enum import IntEnum

class Priority(IntEnum):
    LOW = 0        # e.g. batch exports
    MEDIUM = 1     # e.g. normal API traffic
    HIGH = 2       # e.g. payments, health checks

class AdmissionController:
    def __init__(self, max_concurrent=100, max_queue_delay=0.1):
        self.max_concurrent = max_concurrent
        self.max_queue_delay = max_queue_delay   # seconds a request may wait
        self.in_flight = 0

    def _min_priority(self) -> Priority:
        load = self.in_flight / self.max_concurrent
        if load > 0.8:
            return Priority.HIGH
        if load > 0.5:
            return Priority.MEDIUM
        return Priority.LOW

    def try_admit(self, priority: Priority, enqueued_at: float):
        # Drop requests that waited too long: the caller has likely timed out already
        if time.monotonic() - enqueued_at > self.max_queue_delay:
            return False, 503
        if priority < self._min_priority():
            return False, 429                    # cheap rejection, no backend work
        self.in_flight += 1
        return True, 200

    def release(self):
        self.in_flight -= 1

ac = AdmissionController(max_concurrent=10)
ac.in_flight = 6                                 # simulate 60% load
now = time.monotonic()
for p in Priority:
    print(p.name, ac.try_admit(p, now))
```

## Protect a reserved lane

A service with ten slots reserves three for checkout. Restrict optional work first and let checkout use all remaining slots. The example admits one batch with no completions during selection.

```python
for optional, critical in [(10, 3), (2, 8), (20, 0)]:
    low = min(optional, 7)
    print(low, min(critical, 10 - low))
```

```text
7 3
2 8
7 0
```

## Common Interview Questions

- What is the difference between load shedding and rate limiting?
- How would you implement priority-based load shedding in a payment processing system?
- Explain why an overloaded system's goodput decreases, and how load shedding reverses this effect.
- What is CoDel, and why is it better than simple queue-length-based shedding?
- How does cooperative load shedding work across multiple services in a microservices architecture?

## Real-World Examples

- **Netflix's prioritized load shedding:** Netflix classifies all API requests into priority levels and sheds lowest-priority requests first during overload (e.g., analytics and logging calls before playback and authentication). This ensures that even during severe outages, users can still watch content.
- **Google's approach in the SRE Book:** Google's SRE team implements load shedding at multiple layers, including at the RPC framework level (gRPC), at the application level (per-service admission control), and at the load balancer level (global traffic management). Their Handling Overload chapter is the definitive reference.
- **Stripe's rate limiters:** Stripe uses a multi-tier rate limiting system that includes per-customer rate limits (to prevent abuse) and global load shedding (to protect service health during traffic spikes). Their system distinguishes between different API endpoints, prioritizing payment creation over list operations.

## Review questions

**1. Why leave capacity idle in the last case?**

The strict reservation protects new arrivals even when optional work cannot be preempted.

**2. How do clients avoid defeating shedding?**

Bound retries by a deadline and back off with jitter so rejections do not immediately recreate the same load.

## Useful Links

- [Google SRE Book — Handling Overload (Chapter 21)](https://sre.google/sre-book/handling-overload/)
- [AWS — Using Load Shedding to Avoid Overload](https://aws.amazon.com/builders-library/using-load-shedding-to-avoid-overload/)
- [Stripe — Scaling Reliability with Load Shedding](https://stripe.com/blog/rate-limiters)
- [Wikipedia — CoDel](https://en.wikipedia.org/wiki/CoDel)
- [Netflix — Keeping Netflix Reliable Using Prioritized Load Shedding](https://netflixtechblog.com/keeping-netflix-reliable-using-prioritized-load-shedding-6cc827b02f94)
