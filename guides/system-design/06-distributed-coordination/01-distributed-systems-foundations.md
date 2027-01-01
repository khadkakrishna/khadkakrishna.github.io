# Distributed Systems Foundations

> **TLDR:** Distributed systems foundations cover the fundamental challenges, assumptions, and failure modes that arise when multiple networked computers must coordinate to achieve a common goal.

## Description

- A distributed system is a collection of independent computers that appears to its users as a single coherent system, existing because no single machine can handle the scale, availability, and fault-tolerance requirements of modern applications.
- Distributing computation across multiple nodes introduces fundamental challenges that do not exist in single-machine programs: messages can be lost, delayed, or duplicated; nodes can crash at any time; and there is no shared global clock.
- The theoretical underpinnings date back decades, with seminal work by Leslie Lamport, Nancy Lynch, and others establishing what is and is not possible in asynchronous networks.
- The Two Generals' Problem (1975) and the FLP impossibility result (1985) demonstrated fundamental limits on agreement in unreliable networks -- results that directly inform the design trade-offs engineers make every day.
- The Eight Fallacies of Distributed Computing (Peter Deutsch and James Gosling) enumerate the false assumptions programmers commonly make: that the network is reliable, latency is zero, bandwidth is infinite, the network is secure, topology doesn't change, there is one administrator, transport cost is zero, and the network is homogeneous.
- Every production outage in a distributed system can typically be traced back to a violation of one or more of these assumptions.
- Unlike a single machine where components either work or the whole system crashes, distributed systems experience partial failures -- some nodes may be functioning while others are down, and the working nodes may not agree on which nodes have failed.
- This ambiguity leads to complex failure models ranging from simple crash failures to Byzantine failures where a node behaves arbitrarily or maliciously.
- Designing systems that remain correct and available in the face of these failures requires careful application of idempotency, retries with exponential backoff, circuit breakers, and formal reasoning about safety and liveness properties.
- Engineers must design protocols that handle a wide range of network misbehaviors -- packet reordering, half-open connections, TCP retransmission spikes, and network partitions -- using sequence numbers, acknowledgments, timeouts, and heartbeats.

## Types / Categories

- **Crash-stop failures**: A node halts permanently and never recovers. This is the simplest failure model and the easiest to reason about. Many consensus algorithms (like Raft) are designed primarily for this model.
- **Crash-recovery failures**: A node may crash but can later restart with some durable state preserved on disk. This is the most common real-world failure model and requires careful design of write-ahead logs and recovery protocols.
- **Byzantine failures**: A node may behave arbitrarily, including sending incorrect or contradictory messages. This model is relevant for blockchain systems and environments where nodes may be compromised, but is typically too expensive to tolerate in most enterprise systems.
- **Omission failures**: A node fails to send or receive messages, but does not otherwise behave incorrectly. Network partitions are a form of omission failure.
- **Timing failures**: A node responds correctly but outside the expected time bounds. This is particularly relevant in systems that rely on timeouts for failure detection.

## Key Concepts

- **Partial failure**: In a distributed system, some components can fail while others continue operating normally. Unlike a single-machine crash where the entire system halts, partial failures create ambiguity -- a node cannot always distinguish between a failed peer, a slow peer, and a network partition separating them. Designing for partial failure requires assuming that any remote call can fail and building appropriate retry, fallback, and degradation strategies.

- **Network assumptions**: Distributed systems are typically modeled as either synchronous (with known upper bounds on message delivery time and processing speed) or asynchronous (with no timing guarantees whatsoever). Real networks fall somewhere in between, often described as "partially synchronous." The choice of network model has profound implications for what algorithms can achieve -- for example, the FLP impossibility result shows that deterministic consensus is impossible in a purely asynchronous system with even one faulty process.

- **The Eight Fallacies of Distributed Computing**: These are false assumptions that developers frequently make when building distributed systems: the network is reliable, latency is zero, bandwidth is infinite, the network is secure, topology does not change, there is one administrator, transport cost is zero, and the network is homogeneous. Each fallacy, when violated, leads to specific classes of bugs and outages. Internalizing these fallacies early in the design process helps engineers build more resilient systems.

- **Two Generals' Problem**: This thought experiment shows that it is impossible for two parties to reach agreement over an unreliable communication channel with guaranteed certainty. No matter how many acknowledgments are sent, there is always uncertainty about whether the last message was received. This result has direct practical implications for distributed commit protocols and helps explain why techniques like timeouts, retries, and eventual consistency are necessary.

- **Failure models**: A hierarchy of failure types ranging from the benign (crash-stop) to the severe (Byzantine). The choice of failure model determines the complexity and overhead of the protocols needed to maintain correctness. Most practical systems assume crash-recovery failures, where nodes may crash but do not behave maliciously, striking a balance between realistic assumptions and protocol simplicity.

- **Idempotency**: An operation is idempotent if performing it multiple times produces the same result as performing it once. Idempotency is critical in distributed systems because network failures and retries can cause the same request to be delivered multiple times. Designing APIs and operations to be idempotent -- for example, using unique request IDs to deduplicate -- is one of the most important practical techniques for building reliable distributed systems.

- **Safety and liveness properties**: Safety properties state that "nothing bad happens" (e.g., two nodes never both believe they are the leader), while liveness properties state that "something good eventually happens" (e.g., a request eventually gets a response). The tension between safety and liveness is central to distributed systems design, as the FLP impossibility result shows that both cannot always be guaranteed simultaneously in asynchronous systems.

## Diagram

A lost reply is indistinguishable from a crashed server, so the client retries and the server must deduplicate with an idempotency key.

```mermaid
sequenceDiagram
    participant C as Client
    participant N as Network
    participant S as Server
    C->>N: "charge(key=abc, $10)"
    N->>S: deliver request
    S->>S: apply charge, store key=abc
    S-->>N: "OK (reply)"
    N--xC: reply lost
    Note over C: timeout, cannot tell crash from lost reply
    C->>N: "retry charge(key=abc, $10)"
    N->>S: deliver request
    S->>S: key=abc seen, skip side effect
    S-->>C: "OK (cached result)"
```

## Sample Code

A retry wrapper with exponential backoff and jitter, paired with a server-side idempotency-key store, makes at-least-once delivery behave like exactly-once effects.

```python
import random
import time
import uuid

class FlakyNetworkError(Exception):
    pass

class PaymentServer:
    def __init__(self):
        self.processed = {}   # idempotency_key -> result
        self.balance = 100

    def charge(self, key: str, amount: int) -> str:
        if key in self.processed:          # duplicate delivery: return cached result
            return self.processed[key]
        self.balance -= amount             # side effect happens once per key
        self.processed[key] = f"ok balance={self.balance}"
        return self.processed[key]

def unreliable_call(server, key, amount, drop_reply_prob=0.5):
    result = server.charge(key, amount)    # the request always arrives...
    if random.random() < drop_reply_prob:  # ...but the reply may be lost
        raise FlakyNetworkError("reply lost")
    return result

def call_with_retries(server, amount, attempts=6, base=0.05):
    key = str(uuid.uuid4())                # same key across every retry
    for attempt in range(attempts):
        try:
            return unreliable_call(server, key, amount)
        except FlakyNetworkError:
            # full jitter avoids synchronized retry storms
            time.sleep(random.uniform(0, base * 2 ** attempt))
    raise TimeoutError("gave up; outcome unknown")

server = PaymentServer()
print(call_with_retries(server, 10))
print("final balance:", server.balance)    # always 90, never 80 or 70
```

## Reason about an ambiguous timeout

A client observes no reply. The server may have missed the request or committed and lost the acknowledgment. Retrying a bare increment produces two possible balances from the same observation.

```python
for committed in (False, True):
    value = 10 + int(committed)
    print(value + 1)
```

```text
11
12
```

## Common Interview Questions

- **What are the main challenges of building a distributed system compared to a single-machine system?** Expect discussion of partial failures, network unreliability, lack of shared memory and global clock, and the difficulty of maintaining consistency across nodes.

- **Explain the Two Generals' Problem and its implications for distributed systems.** The interviewer wants to see that you understand the fundamental impossibility of guaranteed agreement over unreliable channels and how this shapes real protocol design.

- **What are the Eight Fallacies of Distributed Computing? Give an example of a real bug caused by one.** Demonstrate you can connect the theoretical fallacies to practical engineering, such as assuming zero latency leading to chatty microservice APIs that perform poorly under load.

- **How would you design an API to be idempotent? Why does this matter?** Discuss idempotency keys, deduplication strategies, and the relationship to at-least-once delivery semantics in distributed messaging systems.

- **What is the difference between safety and liveness in distributed systems?** Explain the definitions and give examples, then connect to the FLP impossibility result and practical trade-offs.

## Real-World Examples

- **Amazon DynamoDB**: Amazon's DynamoDB was designed from the ground up with the fallacies of distributed computing in mind. Its design paper describes how the system handles partial failures through techniques like consistent hashing, sloppy quorums, and anti-entropy protocols, all rooted in foundational distributed systems principles.

- **Google Spanner**: Google's globally distributed database explicitly addresses the challenges of distributed clocks and partial failures. Spanner uses GPS and atomic clocks (TrueTime) to bound clock uncertainty, demonstrating how understanding foundational issues like clock synchronization and network assumptions directly influences system architecture.

- **Netflix Chaos Engineering**: Netflix's Chaos Monkey and related tools (the "Simian Army") were created specifically to test how their distributed systems respond to partial failures. By randomly killing instances, introducing network latency, and simulating region outages, Netflix validates that their systems embody the foundational principle that failures are inevitable and must be handled gracefully.

## Review questions

**1. Can a longer timeout eliminate ambiguity?**

It can reduce how often timeouts occur. A lost acknowledgment still leaves the outcome unknown.

**2. How can the client recover?**

Reuse a stable operation identity and query or retry against a durable result record.

## Useful Links

- [Martin Kleppmann -- Designing Data-Intensive Applications (Chapters 5, 8, 9)](https://dataintensive.net/)
- [L. Lamport -- Distribution (personal page with papers)](https://lamport.azurewebsites.net/pubs/pubs.html)
- [Fallacies of Distributed Computing (Wikipedia)](https://en.wikipedia.org/wiki/Fallacies_of_distributed_computing)
- [MIT 6.824: Distributed Systems (Lecture Notes)](https://pdos.csail.mit.edu/6.824/)
- [Aphyr: Jepsen -- Distributed Systems Safety Research](https://jepsen.io/)
