# Leader Election (with Code)

> **TLDR:** Leader election is the process of designating a single node in a distributed system as the coordinator or decision-maker, preventing conflicts from concurrent operations while maintaining system availability through automatic failover when the leader fails.

## Description

- Leader election is a fundamental coordination primitive in distributed systems where one node is chosen to act as the single authority for a particular task or resource.
- The elected leader takes on a special role -- coordinating writes, assigning work, managing partition ownership, or holding a distributed lock -- simplifying system design by centralizing decision-making and eliminating the need for complex conflict resolution.
- Nearly every production distributed system, from databases to message queues to container orchestrators, relies on some form of leader election.
- The most robust approach builds on a consensus algorithm like Raft or Paxos, where leader election is integral to the protocol: when the current leader fails to send heartbeats, followers start an election by incrementing the term number and requesting votes from a majority.
- In practice, many systems use external coordination services like ZooKeeper, etcd, or Consul, which provide primitives (ephemeral nodes, lease-based keys, session-based locks) that make leader election straightforward without implementing consensus directly.
- Lease-based election is a common pattern where the leader holds a time-limited lease that must be periodically renewed; if renewal fails due to a crash, network partition, or GC pause, the lease expires and other nodes can acquire it.
- Leases introduce a subtlety: when a leader's lease expires, it may not immediately know it has been deposed, creating a "split-brain" risk where two nodes both believe they are the leader.
- Fencing tokens solve the split-brain problem by issuing a monotonically increasing number with each new election -- all resources the leader accesses must validate the token and reject requests from leaders with outdated tokens.
- Martin Kleppmann's analysis of the Redlock algorithm highlighted that without fencing tokens, no lease-based leader election scheme can prevent split-brain, regardless of how carefully timeouts and locks are implemented.

## When to Use / When to Avoid

- **Use leader election when**: You need a single coordinator to avoid conflicting decisions, such as assigning partitions to consumers, coordinating writes to a shared resource, or scheduling tasks. Leader election simplifies the design by centralizing decision-making.
- **Use leader election when**: You need exactly-once processing semantics -- a single leader processing a stream of events is easier to reason about than multiple concurrent processors, which must deal with deduplication and ordering.
- **Avoid leader election when**: The leader would become a bottleneck for throughput. If the workload can be partitioned and each partition can operate independently, partitioned parallelism is often better than a single-leader design.
- **Avoid leader election when**: The system must remain fully available during leader transitions. There is always a brief period of unavailability during an election, and if even seconds of downtime are unacceptable, consider leaderless designs with quorum-based operations.
- **Avoid leader election when**: You are reinventing it from scratch instead of using a battle-tested coordination service. Implementing leader election correctly is extremely difficult, and subtle bugs can lead to split-brain scenarios or deadlocks.

## Key Concepts

- **Why a single leader?**: Having a single leader dramatically simplifies distributed coordination by converting a concurrent, multi-writer problem into a sequential, single-writer one. Without a leader, multiple nodes might simultaneously try to perform the same operation (e.g., assign the same partition, process the same task), leading to conflicts that require complex resolution logic. A leader serializes decisions, ensuring a clear and consistent order of operations. The trade-off is that the leader is a single point of failure -- but this is mitigated by automatic leader election on failure, making the leader a "soft" single point of failure with brief, bounded downtime during transitions.

- **Election via consensus**: The most theoretically sound approach to leader election is using a consensus algorithm. In Raft, the election process is built into the protocol: followers that do not receive heartbeats from the leader within a randomized timeout period transition to the candidate state and request votes. A candidate that receives votes from a majority of nodes becomes the leader for that term. The randomized timeout is critical for avoiding split votes (where multiple candidates split the majority and no one wins). Consensus-based election guarantees that at most one leader is elected per term and that the new leader has the most up-to-date log.

- **Lease-based election**: A lease is a time-bounded claim on the leader role. The leader must periodically renew its lease; if it fails to do so, the lease expires and other nodes can claim it. Leases are widely used in practice (etcd, Consul, DynamoDB) because they provide automatic leader demotion without requiring an explicit "step down" protocol -- the leader simply stops being recognized when its lease expires. The critical parameter is the lease duration: too short and the leader wastes time renewing; too long and the system is unavailable for an extended period after the leader crashes. Typical lease durations are 10-30 seconds with renewal at half the lease interval.

- **Fencing tokens**: A fencing token is a monotonically increasing number issued with each new leader election. Every request the leader makes to external resources must include the fencing token, and the resource must reject requests with a token lower than the highest token it has already seen. This mechanism prevents split-brain: even if an old leader continues sending requests after losing its lease (due to a clock skew or GC pause), those requests will carry a stale fencing token and be rejected. Fencing tokens are essential for correctness in any lease-based leader election system and must be enforced by every resource the leader accesses.

- **Split-brain prevention**: Split-brain occurs when two or more nodes simultaneously believe they are the leader and make conflicting decisions. This is one of the most dangerous failure modes in distributed systems, as it can lead to data corruption, duplicate processing, and inconsistent state. Prevention requires a combination of techniques: majority-based election (preventing two leaders from being elected simultaneously), lease expiration (automatically demoting unresponsive leaders), fencing tokens (preventing stale leaders from affecting external resources), and careful handling of clock skew and process pauses. No single technique is sufficient on its own -- robust split-brain prevention requires defense in depth.

- **Failure detection via heartbeats**: Leaders periodically send heartbeat messages to followers or the coordination service to indicate they are alive and functioning. If followers do not receive a heartbeat within a configured timeout period, they conclude that the leader has failed and initiate a new election. The timeout value is a trade-off: too short and transient network delays will cause unnecessary elections (thrashing); too long and the system remains without a leader for an extended period after a real failure. Adaptive timeout mechanisms that adjust based on observed network conditions can help balance these concerns.

- **Graceful leadership transfer**: In some situations, the current leader needs to transfer its role intentionally -- for example, during a planned maintenance window or a rolling upgrade. Graceful transfer involves the leader stopping its acceptance of new operations, ensuring all pending operations are committed and replicated, and then explicitly notifying a designated successor to take over. This avoids the brief unavailability of an unplanned election and ensures a smooth transition. Raft provides an explicit "leadership transfer" extension for this purpose.

## Diagram

A node moves between follower, candidate, and leader states driven by election timeouts, votes, and heartbeats.

```mermaid
stateDiagram-v2
    [*] --> Follower
    Follower --> Candidate: election timeout, no heartbeat
    Candidate --> Candidate: split vote, timeout, new term
    Candidate --> Leader: majority votes received
    Candidate --> Follower: sees leader or higher term
    Leader --> Follower: sees higher term
    Leader --> Leader: send heartbeats
    Follower --> Follower: heartbeat resets timer
```

## Sample Code

Lease-based leader election on top of a compare-and-set store, where the leader must keep renewing before the TTL expires.

```python
import threading
import time

class KVStore:
    """Stand-in for etcd/ZooKeeper: atomic compare-and-set with TTL."""
    def __init__(self):
        self._lock = threading.Lock()
        self._key = None            # (owner, expires_at, epoch)
        self._epoch = 0

    def acquire_or_renew(self, owner, ttl):
        with self._lock:
            now = time.monotonic()
            if self._key is None or self._key[1] < now:       # expired: take over
                self._epoch += 1                              # new epoch fences old leader
                self._key = (owner, now + ttl, self._epoch)
                return self._epoch
            if self._key[0] == owner:                         # we hold it: extend
                self._key = (owner, now + ttl, self._key[2])
                return self._key[2]
            return None                                       # someone else leads

def run_candidate(name, store, ttl=1.0, rounds=6):
    for _ in range(rounds):
        epoch = store.acquire_or_renew(name, ttl)
        if epoch:
            print(f"{name} is leader (epoch {epoch})")
        time.sleep(ttl / 3)         # renew well before the TTL elapses

store = KVStore()
threads = [threading.Thread(target=run_candidate, args=(n, store)) for n in ("n1", "n2", "n3")]
for t in threads: t.start()
for t in threads: t.join()
```

## Ignore delayed election replies

A candidate receives votes from two terms, including a duplicate. Counting messages would create a false majority. Count distinct eligible voters in the active term within the current configuration.

```python
term = 8
votes = [(8, "A"), (7, "B"), (8, "A"), (8, "C")]
current = {node for t, node in votes if t == term}
print(sorted(current), len(current) >= 3)
```

```text
['A', 'C'] False
```

## Common Interview Questions

- **How would you implement leader election in a distributed system?** Discuss using a coordination service (etcd, ZooKeeper) with leases or ephemeral nodes. Explain the watch-and-race pattern, lease renewal, and the importance of fencing tokens for preventing split-brain.

- **What is split-brain and how do you prevent it?** Explain the scenario (two nodes both acting as leader), the causes (network partition, GC pauses, clock skew), and prevention mechanisms (majority quorums, lease expiration, fencing tokens). Emphasize that fencing tokens are essential because lease expiration alone is not sufficient.

- **What happens during the period between a leader failing and a new leader being elected?** Discuss the availability gap: no new writes can be committed, clients may receive errors or timeouts, and the system is temporarily read-only (if reads from followers are supported). Explain how the election timeout and lease duration determine the length of this gap.

- **Why are fencing tokens necessary? What can go wrong without them?** Describe the scenario: leader A acquires a lease, gets paused by GC, the lease expires, leader B acquires the lease and starts writing, leader A resumes and also starts writing (not knowing it lost the lease). Without fencing tokens, both leaders write concurrently, corrupting the data.

- **How does Raft handle leader election? What prevents two leaders from being elected simultaneously?** Explain term numbers, randomized election timeouts, and the requirement that a candidate must receive votes from a majority. Since a majority of a set can vote for at most one candidate per term, two leaders cannot be elected in the same term.

## Real-World Examples

- **Kubernetes and etcd**: Kubernetes stores all cluster state in etcd, which uses Raft for consensus and leader election. Additionally, Kubernetes itself uses leader election for its control plane components (scheduler, controller manager) -- multiple replicas run for high availability, but only one is the active leader at a time. These components use the Kubernetes "leader election" library, which acquires a lease object in etcd. If the leader fails to renew its lease, another replica acquires it and takes over.

- **Apache Kafka**: Kafka uses ZooKeeper (or in newer versions, its own Raft-based KRaft protocol) for leader election of partition leaders. Each Kafka partition has one leader broker that handles all reads and writes for that partition, with follower brokers replicating the data. When a partition leader fails, ZooKeeper (or the KRaft controller) detects the failure and elects a new leader from the in-sync replicas. This design allows Kafka to scale writes by partitioning data while maintaining strong ordering within each partition through single-leader coordination.

- **Redis Sentinel / Redlock**: Redis Sentinel provides automatic failover for Redis by monitoring the primary instance and promoting a replica when the primary fails. However, as Martin Kleppmann famously analyzed, the Redlock distributed lock algorithm (which attempts to implement leader election across multiple independent Redis instances) is fundamentally flawed without fencing tokens -- a leader that experiences a GC pause or clock skew can continue operating after another leader has been elected, causing split-brain. This case study is frequently cited as an example of why fencing tokens are essential and why implementing distributed coordination correctly is extremely difficult.

## Review questions

**1. What is missing in a five-node cluster?**

A third distinct current-term voter, assuming the list already includes the candidate’s vote.

**2. Why randomize election timeouts?**

Simultaneous candidates can repeatedly split votes. Jitter makes one candidate more likely to start first.

## Useful Links

- [Raft Consensus Algorithm (Leader Election)](https://raft.github.io/)
- [Apache ZooKeeper: Recipes -- Leader Election](https://zookeeper.apache.org/doc/current/recipes.html#sc_leaderElection)
- [Martin Kleppmann: How to Do Distributed Locking](https://martin.kleppmann.com/2016/02/08/how-to-do-distributed-locking.html)
- [etcd: Leader Election](https://etcd.io/docs/v3.5/dev-guide/api_concurrency_reference_v3/)
- [Wikipedia: Leader election](https://en.wikipedia.org/wiki/Leader_election)
