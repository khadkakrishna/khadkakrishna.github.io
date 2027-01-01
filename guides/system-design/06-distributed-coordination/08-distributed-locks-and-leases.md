# Distributed Locks and Leases

> **TLDR:** Distributed locks coordinate mutually exclusive access to shared resources across multiple nodes, while leases add automatic expiration to prevent indefinite blocking when lock holders fail.

## Description

- In a single-process application, synchronizing access to a shared resource is straightforward using a mutex, semaphore, or similar OS/runtime primitive. In a distributed system, no single OS or runtime spans all nodes, so coordinating exclusive access requires a fundamentally different approach.
- Distributed locks introduce an external coordination service that all participants agree to consult before accessing a protected resource. The lock service acts as a single source of truth for who currently holds the lock, enabling safe mutual exclusion across process and machine boundaries.

- A lease is a time-bounded variant of a distributed lock that automatically expires after a configured duration. This is critically important because the lock holder might crash, lose network connectivity, or experience a long garbage collection pause, leaving a traditional lock permanently held.
- With a lease, the system self-heals: after the timeout elapses, other nodes can acquire the resource. The lease holder must periodically renew the lease if it still needs access, creating a heartbeat-like mechanism that doubles as failure detection.

- The correctness of distributed locking is far more nuanced than it first appears. An efficiency lock (preventing duplicate work) can tolerate occasional failures where two clients believe they hold the lock simultaneously, but a correctness lock (protecting data integrity) must provide much stronger guarantees.
- Martin Kleppmann's analysis distinguishes these two use cases and demonstrates that even well-known algorithms can fail to provide correctness guarantees under realistic failure conditions such as process pauses, clock skew, and network partitions.

- One of the most subtle problems is the GC pause scenario: a client acquires a lock, then experiences a long stop-the-world garbage collection pause during which the lease expires and another client acquires the lock.
- When the first client resumes, it still believes it holds the lock and proceeds to make conflicting modifications. Fencing tokens address this by assigning a monotonically increasing token to each lock acquisition.
- The protected resource rejects any request bearing a token older than the most recent one it has seen, ensuring that stale lock holders cannot corrupt data even if they believe they still hold the lock.

- Practical implementations of distributed locks include Apache ZooKeeper (using ephemeral sequential znodes), etcd (using its lease and transaction APIs), Google's Chubby lock service, and Redis-based approaches like Redlock.
- Each makes different trade-offs between availability, consistency, and operational complexity. Choosing the right one depends on whether you need efficiency locking or correctness locking, how tolerant your system is of split-brain scenarios, and what infrastructure you already operate.

## Types / Categories

- **Advisory locks**: Participants voluntarily check the lock before accessing the resource. No enforcement mechanism prevents a rogue or misconfigured client from bypassing the lock entirely. These work well when all clients are trusted and follow the protocol, but provide no hard guarantees otherwise.

- **Fenced locks (mandatory locks)**: The protected resource itself enforces the lock by validating a fencing token with every request. Even if a client mistakenly believes it holds the lock, the resource rejects stale tokens, providing end-to-end safety regardless of client behavior.

- **Efficiency locks**: Used to avoid duplicate or wasted work (e.g., preventing two workers from processing the same job). Occasional violations where two clients hold the lock simultaneously are tolerable; the consequence is redundant work rather than data corruption.

- **Correctness locks**: Used to protect data integrity (e.g., ensuring exactly-one-writer semantics for a file or database row). Violations can cause data corruption, lost updates, or inconsistent state, so these locks require strong guarantees and typically need fencing tokens.

- **Reentrant locks**: Allow the same client or thread to acquire the lock multiple times without deadlocking. The lock tracks an acquisition count and is only truly released when the count drops to zero. Useful in recursive algorithms but adds complexity to the lock service.

- **Read-write locks**: Distinguish between shared (read) and exclusive (write) access. Multiple readers can hold the lock simultaneously, but a writer requires exclusive access. This improves concurrency for read-heavy workloads but increases protocol complexity.

## Key Concepts

- **Lock vs. lease**: A lock is held until explicitly released, while a lease is held until it either expires or is explicitly released. Leases are essential in distributed systems because they provide a built-in recovery mechanism when lock holders fail. Without leases, a crashed lock holder can block all other participants indefinitely, requiring manual intervention or a separate deadlock detection mechanism to resolve.

- **Lock services (ZooKeeper, etcd, Chubby)**: Dedicated coordination services that provide distributed locking as a primitive built on top of consensus algorithms like ZAB or Raft. These services replicate lock state across multiple nodes, ensuring that lock information survives individual node failures. They typically also provide additional primitives such as leader election, configuration storage, and group membership, making them general-purpose coordination infrastructure.

- **Correctness requirements (safety and liveness)**: Safety means the lock provides mutual exclusion -- at most one client holds the lock at any time. Liveness means the system does not deadlock and every lock request is eventually granted or denied. In an asynchronous distributed system, achieving both perfectly is constrained by impossibility results (FLP), so practical systems make trade-offs, often favoring safety over liveness.

- **GC pause problem**: A client that holds a lock can be paused by garbage collection, operating system scheduling, or VM migration for an unpredictable duration. During this pause the lease expires, but the paused client has no way to know this until it resumes. When it does resume, it may proceed under the false assumption that it still holds the lock, potentially corrupting shared state. This problem is fundamental to any lease-based system and cannot be solved by the lock service alone.

- **Fencing tokens**: A monotonically increasing integer assigned to each successful lock acquisition. The client includes this token with every operation on the protected resource, and the resource rejects any operation with a token lower than the highest it has previously accepted. This provides end-to-end safety even when leases expire unexpectedly, because a stale client's token will always be lower than the current lock holder's token.

- **Efficiency vs. correctness**: This distinction, articulated by Kleppmann, determines how much complexity your locking solution needs. If you only need to avoid duplicate work (efficiency), a simple Redis-based lock with TTL is often sufficient. If you need to prevent data corruption (correctness), you need stronger guarantees: a consensus-based lock service, fencing tokens validated by the resource, and careful handling of clock skew and network partitions.

- **Split-brain and network partitions**: When a network partition divides the system, clients on different sides of the partition might both believe they hold the lock if the lock service is not based on a majority quorum. Consensus-based systems like ZooKeeper and etcd avoid this by requiring a quorum for lock operations, ensuring that at most one side of a partition can grant locks.

## Diagram

A lease expires while its holder is paused, so a second client acquires the lock and both believe they own the resource.

```mermaid
sequenceDiagram
    participant A as Client A
    participant L as Lock service
    participant R as Resource
    participant B as Client B
    A->>L: acquire (lease 10s)
    L-->>A: granted
    Note over A: long GC pause, 12s
    Note over L: lease expires at 10s
    B->>L: acquire
    L-->>B: granted
    B->>R: write
    Note over A: wakes up, still thinks it holds the lock
    A->>R: write (stale holder, conflict)
```

## Sample Code

A lease-based lock implemented with a single PostgreSQL row and an atomic upsert, with TTL expiry handled in the same statement.

```sql
CREATE TABLE locks (
    name        text PRIMARY KEY,
    owner       text        NOT NULL,
    expires_at  timestamptz NOT NULL,
    token       bigint      NOT NULL DEFAULT 1   -- increments on each new owner
);

-- Acquire: succeeds if the lock is free or the previous lease has expired.
-- Returns a row only when we won; zero rows means someone else holds it.
INSERT INTO locks (name, owner, expires_at)
VALUES ('nightly-report', 'worker-7', now() + interval '30 seconds')
ON CONFLICT (name) DO UPDATE
   SET owner      = EXCLUDED.owner,
       expires_at = EXCLUDED.expires_at,
       token      = locks.token + 1
 WHERE locks.expires_at < now()
RETURNING token;

-- Renew: only the current owner may extend, and only before expiry.
UPDATE locks
   SET expires_at = now() + interval '30 seconds'
 WHERE name = 'nightly-report'
   AND owner = 'worker-7'
   AND expires_at > now()
RETURNING expires_at;

-- Release: guarded by owner so we never delete someone else's lease.
DELETE FROM locks WHERE name = 'nightly-report' AND owner = 'worker-7';
```

## Trace a paused lease holder

A worker obtains a five-second lease and pauses for seven seconds. Its local computation survives even though another worker can acquire the lease. The timeline shows which operations might overlap.

```python
old_start, ttl = 0, 5
new_start, old_resume = 6, 7
print(old_start + ttl <= new_start < old_resume)
```

```text
True
```

## Common Interview Questions

- **What is the difference between a lock and a lease in a distributed system, and why are leases preferred?** A lease adds an expiration time to a lock, ensuring that if the lock holder crashes or becomes unreachable, the lock is automatically released after the timeout. This prevents indefinite blocking and enables the system to self-heal without manual intervention.

- **Explain the GC pause problem with distributed locks. How do fencing tokens solve it?** A client holding a lease can be paused by garbage collection long enough for the lease to expire. Another client acquires the lease and begins operating on the resource. When the first client resumes, it incorrectly believes it still holds the lock. Fencing tokens solve this by giving each lock acquisition a unique, monotonically increasing number that the resource validates before accepting any operation.

- **When would you use an efficiency lock vs. a correctness lock? Give examples of each.** An efficiency lock prevents duplicate work, such as ensuring only one cron job instance processes a batch at a time; occasional double-processing is wasteful but not harmful. A correctness lock protects data integrity, such as ensuring only one writer updates a bank account balance; double-writes could corrupt the balance. Correctness locks require fencing tokens and consensus-based coordination.

- **How does ZooKeeper implement distributed locks, and what guarantees does it provide?** ZooKeeper uses ephemeral sequential znodes. Each client creates an ephemeral sequential znode under a lock path and watches the znode with the next-lower sequence number. If a client's znode has the lowest sequence number, it holds the lock. Because znodes are ephemeral, they are automatically deleted if the client's session expires, releasing the lock.

- **What are the trade-offs between using ZooKeeper/etcd vs. Redis for distributed locking?** ZooKeeper and etcd use consensus protocols (ZAB, Raft) to replicate lock state, providing strong consistency guarantees even during failures. Redis is faster and simpler but relies on asynchronous replication, meaning a lock can be lost if the master fails before replicating the lock to a replica. Redis is suitable for efficiency locks; ZooKeeper/etcd is better for correctness locks.

## Real-World Examples

- **Google Chubby**: Google's Chubby lock service provides coarse-grained distributed locking for internal systems such as GFS master election and Bigtable tablet server assignment. Chubby is built on Paxos and stores lock state in a small, replicated file system. It was designed for locks held for hours or days (coarse-grained), not milliseconds, and includes sequencer tokens (their version of fencing tokens) for correctness guarantees.

- **Apache Kafka partition leader election**: Kafka historically used ZooKeeper to elect a single controller broker that manages partition leadership across the cluster. The controller acquires a ZooKeeper ephemeral node; if the controller crashes, ZooKeeper's session timeout causes the ephemeral node to be deleted, triggering a new election. More recent Kafka versions (KRaft) have replaced ZooKeeper with an internal Raft-based consensus mechanism.

- **Kubernetes leader election**: Kubernetes components like the scheduler and controller manager use lease-based leader election via the Kubernetes API (backed by etcd). Only one instance of each component is active at a time; the others run as hot standbys. The active leader continuously renews its lease, and if it fails to renew within the timeout, a standby takes over.

## Review questions

**1. Why can a local expiry check still race?**

The worker can pause after checking and before the destination accepts the write.

**2. Where should stale work be rejected?**

At the resource that applies the effect, using an atomic ownership or version condition.

## Useful Links

- [Martin Kleppmann: How to Do Distributed Locking](https://martin.kleppmann.com/2016/02/08/how-to-do-distributed-locking.html)
- [Apache ZooKeeper: Recipes -- Locks](https://zookeeper.apache.org/doc/current/recipes.html#sc_recipes_Locks)
- [etcd: Distributed Locks](https://etcd.io/docs/v3.5/dev-guide/api_concurrency_reference_v3/)
- [Google: Chubby Lock Service (Paper)](https://research.google/pubs/pub27897/)
- [Wikipedia: Distributed lock manager](https://en.wikipedia.org/wiki/Distributed_lock_manager)
