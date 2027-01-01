# Load Balancers (Nginx, with Code)

> **TLDR:** Load balancers distribute incoming traffic across multiple backend servers to improve availability, reliability, and performance, with Nginx being one of the most widely used implementations due to its high performance and flexible configuration.

## Description

- Load balancers are a fundamental component of scalable web architectures, sitting between clients and a pool of backend servers to distribute incoming requests so no single server bears too much load.
- When a server fails, the load balancer routes traffic to remaining healthy servers; when demand increases, new servers can be added to the pool.
- This abstraction allows backend infrastructure to scale independently of client behavior.
- Nginx is one of the most widely deployed load balancers and reverse proxies, known for its event-driven architecture, low memory footprint, and ability to handle hundreds of thousands of concurrent connections.
- Its configuration is declarative: an `upstream` block defines the server pool and balancing algorithm, while `server` and `location` blocks define request routing.
- Load balancing algorithms determine how traffic is distributed -- round-robin sends requests in sequence, least connections favors the server with fewest active connections, and IP hash consistently routes the same client IP to the same backend.
- Weighted variants allow more powerful servers to receive proportionally more traffic.
- Health checking is the mechanism that makes load balancing reliable -- without it, a load balancer would continue sending traffic to crashed, overloaded, or error-returning servers.
- Passive health checks monitor real traffic and mark a server as unhealthy after a threshold of failures; active health checks send periodic probe requests to detect failures proactively.
- Nginx Plus offers active health checks natively, while open-source Nginx relies on passive checks and third-party modules.
- The choice between Layer 4 and Layer 7 load balancing depends on requirements -- L4 operates at the transport layer (fast, no packet inspection), while L7 operates at the application layer (inspects HTTP headers, URLs, and cookies).
- L7 enables features like path-based routing, canary deployments, A/B testing, and request transformation, but at higher computational cost.

## Types / Categories

- **Round-robin** distributes requests sequentially across servers; simplest algorithm, works well when servers are homogeneous and requests have similar processing costs.
- **Least connections** routes to the server with the fewest active connections; better for workloads with variable request durations.
- **IP hash** consistently routes requests from the same client IP to the same backend; provides session affinity without cookies.
- **Weighted round-robin/least connections** assigns more traffic to servers with higher capacity weights.
- **Random with two choices** picks two random servers and sends the request to the one with fewer connections; provides good balance with minimal state.
- **Consistent hashing** maps requests to servers using a hash ring, minimizing redistribution when servers are added or removed; covered in depth in the next topic.

## Key Concepts

- **Load balancing algorithms** include round-robin, least connections, IP hash, and weighted variants that control how traffic is distributed. The choice of algorithm depends on the workload: round-robin for homogeneous requests, least connections for variable processing times, and IP hash for session persistence. Understanding when to use each is essential for effective traffic management.

- **Health checks** (passive and active) detect unhealthy backends and remove them from the rotation until they recover. Passive checks observe real traffic failures (e.g., 3 consecutive 502 errors). Active checks send periodic probes to a health endpoint. Both are important: passive checks are lightweight, while active checks detect failures even when there is no traffic to the backend.

- **Upstream configuration** in Nginx defines the pool of backend servers and the balancing strategy using the `upstream` directive. A basic configuration lists server addresses, optional weights, and health check parameters. This declarative approach makes it easy to add or remove servers and change balancing strategies without modifying application code.

- **Session persistence** (sticky sessions) routes requests from the same client to the same backend, necessary for stateful applications. This can be implemented via IP hash, cookie-based routing, or application-generated session tokens. The tradeoff is that sticky sessions reduce the load balancer's ability to distribute traffic evenly and complicate failover.

- **L4 vs. L7 load balancing** trades off between raw TCP performance (L4) and content-aware routing based on HTTP headers, paths, or cookies (L7). L4 load balancing is faster and simpler, passing TCP connections through without inspection. L7 enables sophisticated routing (e.g., sending `/api/v2/*` to a different backend pool) but requires parsing HTTP, which adds latency and CPU overhead.

- **Rate limiting and connection limits** in Nginx prevent individual clients or backends from being overwhelmed. The `limit_req` directive limits requests per second per client (using a leaky bucket algorithm). The `limit_conn` directive limits concurrent connections. These features protect both the load balancer and backend services from traffic spikes and abuse.

## Diagram

Nginx picks a backend per request using the configured algorithm, while passive health checks eject failing servers from the pool.

```mermaid
flowchart TD
    C["Clients"] --> N["Nginx (upstream: app_pool)"]
    N --> A{"Algorithm"}
    A -->|"round-robin"| R["Next server in rotation"]
    A -->|"least_conn"| L["Server with fewest active connections"]
    A -->|"ip_hash"| H["hash of client IP selects server"]
    R --> P["Pick backend"]
    L --> P
    H --> P
    P --> B1["app1:8080 weight=3"]
    P --> B2["app2:8080 weight=1"]
    P --> B3["app3:8080 backup"]
    B2 -.->|"max_fails=3 reached, marked down for fail_timeout"| X["Removed from rotation"]
```

## Sample Code

An Nginx configuration with a least-connections upstream, passive health checks, a backup server, keepalive, and per-client rate limiting.

```nginx
http {
    # Leaky-bucket limit: 10 req/s per client IP, 10 MB of shared state
    limit_req_zone $binary_remote_addr zone=perip:10m rate=10r/s;

    upstream app_pool {
        least_conn;                                   # best for variable request durations
        server app1.internal:8080 weight=3 max_fails=3 fail_timeout=30s;
        server app2.internal:8080 weight=1 max_fails=3 fail_timeout=30s;
        server app3.internal:8080 backup;             # used only if the others are down
        keepalive 32;                                 # reuse upstream connections
    }

    server {
        listen 80;

        location / {
            limit_req zone=perip burst=20 nodelay;    # absorb short bursts
            proxy_pass http://app_pool;
            proxy_http_version 1.1;
            proxy_set_header Connection "";           # required for upstream keepalive
            proxy_set_header Host $host;
            proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            proxy_connect_timeout 2s;
            proxy_read_timeout 10s;
            # Retry the next server only for idempotent-safe failures
            proxy_next_upstream error timeout http_502 http_503;
            proxy_next_upstream_tries 2;
        }
    }
}
```

## Balance work across unequal replicas

A larger replica can absorb more concurrent requests. Normalize outstanding work by measured capacity before choosing a destination. Raw connection counts favor the small replica in this example.

```python
active = {"small": 3, "large": 5}
slots = {"small": 4, "large": 12}
print(min(active, key=active.get))
print(min(active, key=lambda k: active[k] / slots[k]))
```

```text
small
large
```

## Common Interview Questions

- Explain the difference between L4 and L7 load balancing and give a scenario where each is appropriate.
- How do health checks work in a load balancer, and what happens when a backend server fails?
- What load balancing algorithm would you choose for a service with high variability in request processing time?
- How would you implement session persistence in a stateless load balancer?
- Describe how you would configure Nginx to do path-based routing to different backend services.

## Real-World Examples

- **Nginx at scale:** Nginx powers the infrastructure of companies like Netflix, Dropbox, and WordPress.com, handling millions of concurrent connections with minimal resource usage. Its event-driven architecture avoids the memory overhead of thread-per-connection models.
- **AWS Application Load Balancer (ALB):** AWS ALB provides L7 load balancing as a managed service, supporting path-based and host-based routing, WebSocket support, and integration with AWS services. It abstracts away the operational burden of managing Nginx or HAProxy directly.
- **HAProxy at GitHub:** GitHub uses HAProxy as their primary load balancer, chosen for its reliability, detailed statistics, and support for advanced health checking. HAProxy provides real-time metrics on backend health and connection states.

## Review questions

**1. When does normalized count still mislead?**

Long-running exports and tiny reads consume different resources. Separate classes or track outstanding cost.

**2. How does a new server get overloaded?**

Its initial active count is zero. Ramp its weight while dependencies and caches warm.

## Useful Links

- [Nginx Documentation — HTTP Load Balancing](https://docs.nginx.com/nginx/admin-guide/load-balancer/http-load-balancer/)
- [Nginx Documentation — Upstream Module](https://nginx.org/en/docs/http/ngx_http_upstream_module.html)
- [Wikipedia — Load Balancing (Computing)](https://en.wikipedia.org/wiki/Load_balancing_(computing))
- [HAProxy Documentation](https://www.haproxy.org/#docs)
- [The System Design Primer — Load Balancer](https://github.com/donnemartin/system-design-primer#load-balancer)
