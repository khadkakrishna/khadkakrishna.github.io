# API Gateway vs Load Balancer

> **TLDR:** Load balancers distribute traffic across instances of the same service for availability and performance, while API gateways provide a unified entry point with cross-cutting concerns like authentication, rate limiting, and request routing -- most production architectures use both.

## Description

- API gateways and load balancers are both network intermediaries between clients and backend services, but they serve fundamentally different purposes.
- Understanding their distinct roles, where they overlap, and how they complement each other is essential for designing robust service architectures.
- A load balancer's primary job is traffic distribution -- it receives incoming requests and distributes them across multiple healthy instances using algorithms like round-robin, least connections, or weighted routing.
- Load balancers operate at Layer 4 (TCP/UDP, routing by IP and port) or Layer 7 (HTTP, routing by URL, headers, and cookies), with a focus on horizontal scalability and fault tolerance.
- An API gateway serves as the single entry point for all client requests and handles cross-cutting concerns that apply across multiple services.
- These concerns include authentication and authorization, rate limiting, request transformation, response aggregation, caching, logging, and analytics.
- API gateways often implement the Backend-for-Frontend (BFF) pattern, providing tailored API surfaces for different client types (web, mobile, third-party).
- The overlap between API gateways and load balancers can cause confusion -- both act as reverse proxies, both can terminate TLS, and both can perform health checks.
- Modern API gateways like Kong include built-in load balancing, and advanced load balancers like Envoy can handle some API gateway functions.
- The distinction is about primary purpose: load balancers optimize traffic distribution, while API gateways manage API lifecycle and cross-cutting concerns.
- In a typical production architecture, both are used together -- external traffic hits the API gateway first for authentication, rate limiting, and routing, then each backend service has its own load balancer distributing traffic across instances.
- This layered approach separates concerns: the API gateway handles API-level logic, while load balancers handle infrastructure-level traffic distribution.

## Types / Categories

- **Layer 4 (L4) load balancer** routes traffic based on TCP/UDP connection information (IP address, port); faster but less intelligent routing.
- **Layer 7 (L7) load balancer** routes traffic based on HTTP content (URL path, headers, cookies); enables content-aware routing and SSL termination.
- **API gateway** provides a unified entry point with authentication, rate limiting, request transformation, and service aggregation.
- **Ingress controller** (Kubernetes) combines L7 load balancing with basic API gateway features like path-based routing and TLS termination.
- **Service mesh gateway** (Istio Gateway) provides API gateway functionality within a service mesh, integrating with mesh-level mTLS and observability.

## Key Concepts

- **Load balancers** operate at L4 (TCP/UDP) or L7 (HTTP) and distribute requests across healthy backend instances using algorithms like round-robin, least connections, or weighted routing. L4 load balancers are faster because they make routing decisions based on connection metadata alone. L7 load balancers inspect HTTP content, enabling sophisticated routing like URL-path-based routing and cookie-based session affinity.

- **API gateways** handle cross-cutting concerns including authentication, authorization, rate limiting, request transformation, and API versioning. By centralizing these concerns, the API gateway prevents each backend service from reimplementing the same logic. This also provides a single point for security policy enforcement and API analytics.

- **Reverse proxy** functionality is shared by both: they accept client requests and forward them to backend servers, hiding internal topology. From the client's perspective, there is a single endpoint. The reverse proxy handles service discovery, connection management, and protocol translation internally. This abstraction is essential for decoupling clients from backend architecture changes.

- **SSL/TLS termination** can occur at either layer, offloading encryption overhead from backend services. Terminating TLS at the load balancer or API gateway means backend services receive plain HTTP, simplifying their configuration. Internal traffic between the gateway and backends can then use mTLS for security without the performance overhead of client-facing TLS.

- **Service aggregation** in API gateways combines responses from multiple backend services into a single response for the client (Backend-for-Frontend pattern). A mobile client requesting a user's dashboard might need data from the user service, the order service, and the notification service. The API gateway fetches from all three in parallel and returns a single aggregated response, reducing the number of client round-trips.

- **Health checks** allow both load balancers and gateways to detect and route around unhealthy instances automatically. Active health checks send periodic probe requests (e.g., GET /health) to each backend. Passive health checks monitor real traffic for errors. Both mechanisms ensure that traffic is only routed to instances that can handle it successfully.

## Diagram

Requests pass through an API gateway for cross-cutting concerns, then per-service load balancers spread traffic across healthy instances.

```mermaid
flowchart LR
    C["Client"] --> L4["Edge load balancer (L4)"]
    L4 --> GW1["API gateway A"]
    L4 --> GW2["API gateway B"]
    GW1 --> X["Auth, rate limit, TLS, routing"]
    GW2 --> X
    X -->|"/users/*"| LBU["Load balancer: users"]
    X -->|"/orders/*"| LBO["Load balancer: orders"]
    LBU --> U1["users-1"]
    LBU --> U2["users-2"]
    LBO --> O1["orders-1"]
    LBO --> O2["orders-2"]
    LBO -.->|"health check: GET /health"| O2
```

## Sample Code

A Kubernetes Ingress that acts as an L7 gateway: TLS termination, path-based routing, and rate limiting, in front of Services that load balance across pods.

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: public-api
  annotations:
    nginx.ingress.kubernetes.io/limit-rps: "20"            # per-client rate limit
    nginx.ingress.kubernetes.io/auth-url: "http://auth.default.svc.cluster.local/verify"
    nginx.ingress.kubernetes.io/proxy-read-timeout: "10"
spec:
  ingressClassName: nginx
  tls:
    - hosts: ["api.example.com"]
      secretName: api-example-tls                          # TLS terminates here
  rules:
    - host: api.example.com
      http:
        paths:
          - path: /users
            pathType: Prefix
            backend:
              service:
                name: users                                # Service load balances over pods
                port: { number: 8080 }
          - path: /orders
            pathType: Prefix
            backend:
              service:
                name: orders
                port: { number: 8080 }
---
apiVersion: v1
kind: Service
metadata:
  name: users
spec:
  selector: { app: users }                                 # only Ready pods receive traffic
  ports:
    - port: 8080
      targetPort: 8080
```

## Separate routing policy from replica choice

Resolve an API path to a service, then select a healthy instance within that service. A healthy catalog replica cannot satisfy a billing request simply because both share a frontend.

```python
routes = {"/items": "catalog", "/bill": "billing"}
ready = {"catalog": ["c1"], "billing": []}
for path, service in routes.items():
    print(path, next(iter(ready[service]), "unavailable"))
```

```text
/items c1
/bill unavailable
```

## Common Interview Questions

- What is the difference between an API gateway and a load balancer, and when would you use each?
- How does an L4 load balancer differ from an L7 load balancer in terms of routing capabilities?
- Describe the Backend-for-Frontend pattern and how an API gateway enables it.
- How would you handle authentication in a microservices architecture using an API gateway?
- What are the risks of making the API gateway a single point of failure, and how would you mitigate them?

## Real-World Examples

- **AWS architecture:** AWS offers distinct services for each role: Application Load Balancer (ALB) for L7 load balancing, Network Load Balancer (NLB) for L4, and API Gateway for API management. A typical architecture uses API Gateway for external traffic and ALB for internal service-to-service load balancing.
- **Kong API Gateway:** Kong is one of the most popular open-source API gateways, built on Nginx. It provides plugin-based authentication, rate limiting, logging, and transformation, with built-in load balancing for backend routing.
- **Netflix Zuul:** Netflix developed Zuul as their API gateway to handle edge routing, authentication, and dynamic routing for hundreds of microservices. Zuul works alongside Ribbon (client-side load balancer) and Eureka (service discovery) in the Netflix OSS stack.

## Review questions

**1. What if the path is unknown?**

Handle it as a missing route. A known service with no healthy instances is an availability problem.

**2. Can one proxy perform both steps?**

Yes. Policy selection and instance distribution are separate responsibilities even when deployed together.

## Useful Links

- [Nginx — What Is an API Gateway?](https://www.nginx.com/learn/api-gateway/)
- [AWS — Elastic Load Balancing Documentation](https://docs.aws.amazon.com/elasticloadbalancing/)
- [Kong — API Gateway Overview](https://konghq.com/learning-center/api-gateway/what-is-an-api-gateway)
- [Martin Fowler — Backends For Frontends](https://samnewman.io/patterns/architectural/bff/)
- [The System Design Primer — Load Balancer](https://github.com/donnemartin/system-design-primer#load-balancer)
