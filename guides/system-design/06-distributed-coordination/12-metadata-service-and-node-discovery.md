# Metadata Service and Node Discovery

> **TLDR:** Metadata services and node discovery mechanisms enable distributed systems to locate services, manage cluster membership, and maintain configuration state, serving as the foundational infrastructure that allows independently deployed components to find and communicate with each other.

## Description

- In a distributed system with dozens or hundreds of independently deployed services, a fundamental question arises: how does one service find another? Hardcoding IP addresses and ports is fragile because instances are ephemeral -- they scale up and down, restart on different hosts, and migrate between data centers.
- Metadata services and node discovery solve this by providing a dynamic registry where services register their locations and clients look up current addresses of their dependencies. This decouples service consumers from service providers, enabling elastic scaling, rolling deployments, and fault tolerance.

- The core of most metadata and discovery systems is a coordination service backed by a consensus protocol. Apache ZooKeeper (using ZAB), etcd (using Raft), and HashiCorp Consul (using Raft) are the three most widely deployed options.
- These systems provide strongly consistent key-value storage, watches/notifications for changes, distributed locking, and leader election as building blocks. Services register themselves by writing their address to a known path and setting up a health check or ephemeral session; clients discover services by reading from that path and subscribing to changes.

- Service discovery can follow two patterns: client-side discovery and server-side discovery. In client-side discovery, the client queries the registry directly, receives a list of available instances, and applies its own load balancing logic (round-robin, random, weighted). Netflix Eureka follows this model.
- In server-side discovery, the client sends requests to a load balancer or DNS endpoint, and the infrastructure routes the request to an available instance. Kubernetes Services and AWS Elastic Load Balancer follow this model.
- Client-side discovery gives the client more control and avoids an extra hop but requires a discovery-aware client library in every language. Server-side discovery is transparent to clients but adds a routing layer that can become a bottleneck.

- Beyond simple service-to-service discovery, metadata services play a crucial role in data infrastructure by maintaining partition-to-node mappings, schema registries, configuration management (feature flags, connection strings, rate limits), and cluster topology.
- In systems like Apache Kafka, the metadata service (historically ZooKeeper, now KRaft) manages broker registration, partition leadership, consumer group coordination, and topic configuration. The metadata service is often the most critical piece of infrastructure because every other service depends on it to function.

- Health checking is a vital component of service discovery. A service that has registered itself but is no longer healthy should be removed from the registry to prevent clients from routing traffic to it.
- Health checks range from simple TCP port checks to HTTP endpoint checks to application-level checks (database connection pool health, response latency bounds). Most systems support both liveness checks (is the process alive?) and readiness checks (is the process ready to serve traffic?).
- The frequency and sensitivity of health checks must be tuned carefully: too aggressive and you remove instances during brief GC pauses; too lenient and you continue routing to unhealthy instances for too long.

## Types / Categories

- **Coordination services (ZooKeeper, etcd, Consul)**: General-purpose distributed systems that provide strongly consistent key-value storage, watches, locks, leader election, and service registration as primitives. They are backed by consensus protocols and serve as the foundational infrastructure for building higher-level coordination patterns. Typically deployed as a 3- or 5-node cluster for fault tolerance.

- **Client-side service discovery (Eureka, client-side Consul)**: The client application queries the service registry directly and makes its own load balancing decisions from the returned list of instances. This approach gives clients full control over routing logic and avoids an extra network hop, but requires a discovery-aware client library in each programming language used in the system.

- **Server-side service discovery (Kubernetes DNS, load balancers)**: The client sends requests to a well-known endpoint (a DNS name or virtual IP), and the infrastructure transparently routes to a healthy instance. This is simpler for clients (standard HTTP/DNS, no special library needed) but introduces an additional hop and a potential bottleneck at the routing layer.

- **DNS-based discovery**: Uses DNS records (A, SRV, or TXT) to publish service instance addresses. DNS is universally supported and requires no special client library, but DNS caching at multiple layers (OS, resolver, library) means that changes propagate slowly. DNS-based discovery works well for services that change infrequently and where eventual consistency in discovery is acceptable.

- **Service mesh discovery (Istio, Linkerd)**: A sidecar proxy (e.g., Envoy) runs alongside each service instance and handles all service-to-service communication. The service mesh control plane maintains the service registry and pushes configuration to sidecars. This moves discovery completely out of application code and into infrastructure, providing uniform discovery, load balancing, retry, and circuit breaking across all services regardless of language.

## Key Concepts

- **Coordination services**: Apache ZooKeeper, etcd, and Consul are the foundational building blocks for distributed coordination. They provide strongly consistent, replicated key-value storage backed by consensus protocols, along with higher-level primitives like watches (notifications when a key changes), leases (time-bounded key ownership), and transactions (atomic read-modify-write operations). These primitives enable patterns like service registration, leader election, distributed locking, and configuration management, making coordination services the "kernel" of distributed infrastructure.

- **Service discovery patterns**: Client-side discovery has the client query a registry and choose an instance, giving full control over load balancing and failover logic. Server-side discovery has the infrastructure route requests transparently, simplifying client code but adding a routing layer. The choice between them depends on the degree of control clients need, the language diversity of the system (client-side requires a library per language), and whether the team prefers application-level or infrastructure-level routing. Many production systems use a hybrid: client-side for intra-service communication and server-side (via Kubernetes Services or load balancers) for external-facing traffic.

- **Partition/shard mapping**: In distributed databases and message brokers, the metadata service maintains the mapping from partitions (or shards) to the nodes that host them. When a node fails or partitions are rebalanced, the metadata service is updated and all clients are notified of the new mapping. This is critical for routing reads and writes to the correct node. Kafka's metadata service maps partitions to broker leaders; Cassandra's gossip propagates token-to-node mappings; DynamoDB's metadata tracks shard ownership.

- **Health checking**: Services are only useful in the registry if they are healthy enough to handle requests. Health checks verify this by periodically probing registered instances. Liveness checks determine if the process is alive (and restart it if not); readiness checks determine if the process can serve traffic (and remove it from the load balancer if not). The distinction prevents traffic from being routed to an instance that is alive but still initializing, performing a long GC pause, or waiting for a database connection. Kubernetes, Consul, and Eureka all support configurable health check types, intervals, and failure thresholds.

- **Consistency requirements**: Service discovery data must be consistent enough that clients do not route to nonexistent instances, but does not need to be linearizable in most cases. Stale reads (seeing a recently-deregistered instance) are usually tolerable because the client can retry on a different instance. However, partition metadata in a distributed database requires stronger consistency to prevent split-brain writes. The consistency model of the metadata service should match the consistency requirements of the data it stores.

- **Bootstrapping**: Every distributed system faces a chicken-and-egg problem: how do new nodes find the coordination service before they have been discovered themselves? Common solutions include DNS-based bootstrapping (the coordination service has a well-known DNS name), static seed lists (a configuration file lists initial nodes to contact), cloud provider APIs (querying AWS EC2 tags or Kubernetes labels for coordination service instances), and multicast/broadcast (discovering peers on the local network). The bootstrapping mechanism must be highly available because it is the first thing every new node needs.

- **Configuration management**: Beyond service addresses, metadata services often store dynamic configuration: feature flags, rate limits, connection strings, and operational parameters. Changes to configuration are automatically propagated to all watching services through the watch/notification mechanism. This enables operators to change system behavior without redeploying services, supporting use cases like gradual rollouts, A/B testing, and emergency circuit-breaking.

## Diagram

Service instances register and heartbeat to a metadata store, and clients resolve and watch it to find healthy instances.

```mermaid
sequenceDiagram
    participant S as Service instance
    participant M as Metadata store (etcd or Consul)
    participant C as Client
    S->>M: "register payments at 10.0.1.5:8080, TTL 10s"
    loop every 3s
        S->>M: heartbeat, renew TTL
    end
    C->>M: "lookup payments"
    M-->>C: "[10.0.1.5:8080]"
    C->>M: "watch payments"
    Note over S: instance crashes
    Note over M: TTL expires, entry removed
    M-->>C: "event: 10.0.1.5 deleted"
    C->>C: refresh local endpoint cache
```

## Sample Code

A service registry using etcd leases: register with a TTL, keep it alive, and watch the prefix to track membership changes.

```python
import json
import threading
import etcd3

client = etcd3.client(host="localhost", port=2379)

def register(service: str, instance_id: str, addr: str, ttl: int = 10):
    lease = client.lease(ttl)                       # key disappears if we stop renewing
    key = f"/services/{service}/{instance_id}"
    client.put(key, json.dumps({"addr": addr}), lease=lease)

    def keepalive():
        while True:
            lease.refresh()                         # heartbeat
            threading.Event().wait(ttl / 3)
    threading.Thread(target=keepalive, daemon=True).start()
    return lease

def discover(service: str) -> dict:
    prefix = f"/services/{service}/"
    return {meta.key.decode().removeprefix(prefix): json.loads(value)["addr"]
            for value, meta in client.get_prefix(prefix)}

def watch(service: str, on_change):
    events, cancel = client.watch_prefix(f"/services/{service}/")
    for event in events:                            # PutEvent or DeleteEvent
        on_change(type(event).__name__, event.key.decode())
    return cancel

register("payments", "pay-1", "10.0.1.5:8080")
print(discover("payments"))
threading.Thread(target=watch, args=("payments", print), daemon=True).start()
```

## Discard stale discovery updates

A subscriber receives registry snapshots out of order. Applying a late snapshot would resurrect a drained endpoint. Accept only newer complete snapshots from the same revision history.

```python
revision = 0
for rev, nodes in [(4, ["a", "b"]), (6, ["a"]), (5, ["b"])]:
    if rev > revision:
        revision, active = rev, nodes
print(revision, active)
```

```text
6 ['a']
```

## Common Interview Questions

- **What is service discovery and why is it needed in a microservices architecture?** In a microservices architecture, services are deployed across many hosts with dynamically assigned addresses. Service discovery provides a mechanism for services to register their locations and for clients to find them. Without it, you would need to hardcode or manually configure addresses, making the system fragile and unable to handle scaling, deployments, or failures gracefully. Service discovery enables elastic scaling, rolling deployments, and automatic failover.

- **Compare client-side vs. server-side service discovery. When would you choose each?** Client-side discovery gives the client direct access to the list of instances and full control over load balancing, but requires a discovery-aware library in every language. Server-side discovery is transparent to clients (just a DNS name or load balancer) but adds an extra hop and a potential bottleneck. Choose client-side when you need fine-grained control or when latency from an extra hop matters. Choose server-side when simplicity and language independence are priorities, or when using infrastructure like Kubernetes that provides it natively.

- **How does ZooKeeper provide service discovery? What happens when a registered service crashes?** Services register by creating ephemeral znodes under a service-specific path. Clients list the children of that path and watch for changes. Because the znodes are ephemeral, they are automatically deleted when the service's ZooKeeper session expires (which happens when ZooKeeper detects that the session's heartbeats have stopped). This triggers a watch notification to all clients, which update their local view of available instances.

- **What is the bootstrapping problem in service discovery, and how is it solved?** New nodes need to find the coordination service before they can register or discover anything, but the coordination service is itself a distributed system that must be found. This is solved through out-of-band mechanisms: a well-known DNS name for the coordination service, a static list of seed addresses in a configuration file, cloud provider metadata APIs, or multicast discovery on the local network. The bootstrapping mechanism must be simpler and more reliable than the discovery system it initializes.

- **How do health checks work in service discovery, and what is the difference between liveness and readiness?** Health checks periodically verify that registered instances can serve traffic. A liveness check determines if the process is alive (e.g., responds to a TCP connection or a /healthz endpoint); failure triggers a restart. A readiness check determines if the process is ready to serve traffic (e.g., has loaded its cache, established database connections); failure removes it from the load balancer without restarting. This distinction prevents traffic from reaching an instance that is alive but not yet ready, such as during startup or a dependency outage.

## Real-World Examples

- **Kubernetes Service discovery**: Kubernetes provides server-side service discovery through Service objects. Each Service gets a stable virtual IP (ClusterIP) and DNS name (e.g., my-service.my-namespace.svc.cluster.local). Kube-proxy on each node maintains iptables or IPVS rules to route traffic to healthy Pod endpoints. Readiness probes ensure that only healthy Pods receive traffic. This architecture makes service discovery transparent to application code and works with any language or framework, which is a major reason for Kubernetes' adoption.

- **Netflix Eureka**: Netflix's Eureka is a client-side service discovery system designed for AWS. Service instances register with Eureka servers and send periodic heartbeats. Eureka clients cache the registry locally and perform client-side load balancing using Ribbon. Eureka is designed for availability over consistency (AP in CAP terms): during a network partition, Eureka servers continue to serve stale data rather than becoming unavailable. This design choice reflects Netflix's philosophy that serving slightly stale discovery data is better than having no discovery at all.

- **Apache Kafka metadata management**: Kafka relies on its metadata subsystem to manage broker registration, topic/partition configuration, partition-to-broker assignments, and consumer group coordination. Historically this was handled by ZooKeeper; since Kafka 3.x, the KRaft mode replaces ZooKeeper with an internal Raft-based metadata quorum. Every Kafka client must fetch metadata to know which broker hosts the leader for each partition. The metadata cache on each client is refreshed periodically and on errors, ensuring clients route produce and fetch requests to the correct brokers.

## Review questions

**1. Why can a snapshot skip revision five?**

It describes the full current membership. Incremental deltas would need replay or a fresh snapshot.

**2. What if the registry resets its counter?**

Use a generation identifier and explicitly resynchronize across generations.

## Useful Links

- [Apache ZooKeeper Documentation](https://zookeeper.apache.org/doc/current/)
- [etcd Documentation](https://etcd.io/docs/)
- [HashiCorp Consul: Service Discovery](https://developer.hashicorp.com/consul/docs/concepts/service-discovery)
- [Netflix Eureka (GitHub)](https://github.com/Netflix/eureka)
- [Wikipedia: Service discovery](https://en.wikipedia.org/wiki/Service_discovery)
