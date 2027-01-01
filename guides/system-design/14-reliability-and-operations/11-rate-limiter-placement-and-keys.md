# Rate Limiter Placement and Keys

> **TLDR:** Rate limiter placement and key selection determine where in the request path limits are enforced and how requests are grouped for counting, directly affecting both protection effectiveness and user experience.

## Description

- Rate limiting is one of the most important protective mechanisms in any system that serves external traffic.
- It prevents abuse, protects backend resources from overload, and ensures fair access across users.
- The effectiveness of a rate limiter depends heavily on two design decisions: where it sits in the request path (placement) and what identifier it uses to group requests (key selection). Getting these wrong can mean the rate limiter either fails to catch abuse or unfairly throttles legitimate users.
- Placement determines the tradeoffs between latency, accuracy, and failure modes.
- Rate limiting at the edge (CDN or load balancer) catches abuse before it reaches backend services, is easy to deploy, but has limited visibility into user identity.
- Rate limiting at the API gateway has access to authentication context and can enforce per-user limits, but adds latency to every request.
- Rate limiting within each service provides the finest-grained control but duplicates logic across services and may not have a global view of usage.
- Key selection determines the granularity and fairness of rate limiting.
- IP-based limiting is simple and catches anonymous abuse, but it penalizes users behind shared IPs (NAT gateways, corporate proxies).
- User-based limiting is fairer for authenticated traffic but does not protect against pre-authentication abuse (like brute-force login attempts).
- Composite keys (e.g., user ID + endpoint) provide fine-grained control, preventing a single user from monopolizing expensive endpoints while allowing higher rates on cheap ones.
- The choice between local and distributed counting is a key architectural decision.
- Local counters (per-instance) are fast and have no network dependency, but they are inconsistent across instances -- a user hitting different instances might get a total rate higher than the intended limit.
- Distributed counters (typically backed by Redis) provide a globally accurate count but add a network round-trip to every request and introduce a dependency on the counter store.
- Many systems use a hybrid: local rate limiting for rough protection with distributed counting for accurate enforcement.

## Types / Categories

- **Edge/CDN Rate Limiting**: Applied at the CDN or load balancer level; catches volumetric attacks early but has limited application context.
- **API Gateway Rate Limiting**: Applied at the gateway with access to authentication and routing context; the most common placement for per-user limits.
- **Per-Service Rate Limiting**: Applied within individual services; provides endpoint-specific protection but can lead to inconsistent policies across services.
- **Middleware Rate Limiting**: Shared library or sidecar that applies consistent rate limiting logic across multiple services.
- **Database/Resource Rate Limiting**: Applied at the data layer to protect specific resources (e.g., connection pools, expensive queries) from overload.

## Key Concepts

- **Placement options**: Rate limiting can happen at the edge/CDN, at an API gateway, within each service, or in a shared middleware layer -- each with different latency, accuracy, and failure-mode tradeoffs. The optimal placement depends on what you are protecting against: DDoS attacks require edge-level limiting, API abuse requires gateway-level limiting, and resource protection requires service-level limiting. Many production systems implement rate limiting at multiple layers.

- **Key selection**: The rate limit key determines the granularity -- per IP address catches anonymous abuse, per user ID is fairer for authenticated traffic, and per endpoint prevents hot-path saturation. The key should be chosen based on the threat model: IP for anonymous abuse prevention, user ID for fair usage enforcement, API key for B2B rate limiting, and session token for pre-authentication rate limiting.

- **Composite keys**: Combining multiple dimensions (e.g., user ID + endpoint) provides finer-grained control and prevents a single user from monopolizing one expensive operation. For example, a user might be allowed 1000 read requests per minute overall but only 10 write requests per minute to a specific endpoint. Composite keys enable this without requiring separate rate limiters.

- **Local vs. distributed counting**: Local counters are fast but inconsistent across instances; distributed counters (e.g., Redis) provide global accuracy but add a network hop. In practice, local rate limiting is sufficient for coarse protection (e.g., any single instance rejecting more than 10,000 requests per second from one IP), while distributed counting is needed for accurate per-user enforcement at the specified limits.

- **Response signaling**: Returning HTTP 429 (Too Many Requests) with Retry-After headers lets well-behaved clients back off gracefully. The response should also include headers indicating the rate limit policy (X-RateLimit-Limit, X-RateLimit-Remaining, X-RateLimit-Reset) so clients can self-regulate. Clear signaling turns rate limiting from a frustrating user experience into a cooperative protocol.

- **Tiered limits**: Applying different rate limits to different user tiers (free, paid, internal) and different endpoints (read-heavy vs. write-heavy) to match resource allocation to business value. Tiered limits ensure that paying customers get a better experience than free users, internal services get higher limits than external ones, and cheap read endpoints allow more traffic than expensive write or search endpoints.

## Diagram

Rate limiting can run at several layers, with coarse IP-keyed limits at the edge and finer user-and-endpoint keyed limits at the gateway backed by a shared counter store.

```mermaid
flowchart LR
    C["Client"] --> E["Edge / CDN: key = IP"]
    E -->|"over limit"| R1["429 volumetric block"]
    E --> G["API gateway: key = user_id + endpoint"]
    G <--> RD[("Redis: shared counters")]
    G -->|"over limit"| R2["429 with Retry-After"]
    G --> S["Service"]
    S --> L["Local limiter: protects expensive resource"]
    L -->|"over limit"| R3["503 shed load"]
    L --> DB[("Database")]
```

## Sample Code

This Python sketch builds composite rate-limit keys, applies tier-based limits, and returns the standard 429 headers.

```python
import time
from dataclasses import dataclass

# Limits per tier and endpoint class: (requests, window seconds)
LIMITS = {
    ("free", "read"): (60, 60),
    ("free", "write"): (10, 60),
    ("pro", "read"): (600, 60),
    ("pro", "write"): (100, 60),
}

def rate_key(user_id: str | None, ip: str, endpoint: str) -> str:
    # Authenticated traffic is keyed by user; anonymous falls back to IP
    subject = f"user:{user_id}" if user_id else f"ip:{ip}"
    return f"rl:{subject}:{endpoint}"          # composite: per user and per endpoint

@dataclass
class Decision:
    allowed: bool
    headers: dict

def check(redis, user_id, ip, tier, endpoint, method) -> Decision:
    kind = "read" if method == "GET" else "write"
    limit, window = LIMITS[(tier if user_id else "free", kind)]
    now = int(time.time())
    bucket = now // window
    key = f"{rate_key(user_id, ip, endpoint)}:{bucket}"
    count = redis.incr(key)
    if count == 1:
        redis.expire(key, window)              # auto-cleanup of old windows
    reset = (bucket + 1) * window
    headers = {
        "X-RateLimit-Limit": str(limit),
        "X-RateLimit-Remaining": str(max(0, limit - count)),
        "X-RateLimit-Reset": str(reset),
    }
    if count > limit:
        headers["Retry-After"] = str(reset - now)   # lets clients back off
        return Decision(False, headers)             # caller returns HTTP 429
    return Decision(True, headers)
```

## Compare local and shared limits

Three replicas each permit ten operations per minute for one tenant. A balanced request stream can consume three independent allowances. A shared counter enforces the intended aggregate budget at the cost of coordination.

```python
arrivals = [8, 9, 7]
limit = 10
print(sum(min(n, limit) for n in arrivals), min(sum(arrivals), limit))
```

```text
24 10
```

## Common Interview Questions

- Where would you place a rate limiter in a system with an API gateway, multiple microservices, and a CDN? Why?
- What rate limit key would you use for a public API that supports both authenticated and anonymous access?
- How do you handle rate limiting when users are behind a shared NAT gateway, making IP-based limiting unfair?
- What are the tradeoffs between local and distributed rate limiting? When would you use each?
- How would you implement tiered rate limits where enterprise customers get higher limits than free users?

## Real-World Examples

- **Stripe**: Uses a sophisticated multi-tier rate limiting system with separate limits per API key and endpoint, with clear response headers that enable client-side backoff and retry logic.
- **Cloudflare**: Implements rate limiting at the edge for millions of websites, using machine learning to distinguish between legitimate traffic spikes and abusive patterns.
- **GitHub**: Applies different rate limits for authenticated versus unauthenticated API requests, with higher limits for authenticated users and even higher limits for GitHub Apps using installation tokens.

## Review questions

**1. Why might a per-IP limit be unfair?**

Many unrelated users can share one network address. Use an authenticated tenant or account identity when that is the intended budget owner.

**2. Where can a local limiter still help?**

Protect each worker from overload while a shared policy controls total customer usage.

## Useful Links

- [Stripe -- Rate Limiting (Engineering Blog)](https://stripe.com/blog/rate-limiters)
- [Cloudflare -- What is Rate Limiting?](https://www.cloudflare.com/learning/bots/what-is-rate-limiting/)
- [Google Cloud -- API Design Guide: Errors (Rate Limiting)](https://cloud.google.com/apis/design/errors#handling_errors)
- [NGINX -- Rate Limiting Documentation](https://www.nginx.com/blog/rate-limiting-nginx/)
- [Wikipedia -- Rate limiting](https://en.wikipedia.org/wiki/Rate_limiting)
