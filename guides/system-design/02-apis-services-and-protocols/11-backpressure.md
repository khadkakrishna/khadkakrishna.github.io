# Backpressure

> **TLDR:** Backpressure is the mechanism by which an overwhelmed system signals upstream to slow down, preventing unbounded queue growth, memory exhaustion, and cascading failures in data pipelines and services.

## Description

- Backpressure is one of the most important concepts in building stable, resilient distributed systems, addressing the fundamental problem of a producer generating data faster than a consumer can process it.
- Without backpressure, the gap between production and consumption rates fills an ever-growing buffer, eventually leading to memory exhaustion, crashes, or cascading failures.
- The concept originates from fluid dynamics (resistance to flow in a pipe) and translates to a mechanism that propagates load information backward through a pipeline, from overloaded consumers to their producers.
- When the consumer is overwhelmed, the producer is signaled to slow down, pause, or drop data, keeping the system stable under heavy load.
- In push-based systems, the producer sends data as fast as it can, so backpressure must be explicitly implemented through TCP flow control, acknowledgment-based protocols, or bounded queues that block when full.
- In pull-based systems, the consumer requests data when ready, so backpressure is inherent because the producer cannot outpace the consumer's pull rate.
- Bounded queues are the simplest and most common backpressure mechanism -- when a queue reaches capacity, the response depends on the buffering strategy: block (producer waits), drop-oldest, drop-newest, or reject (producer receives an error).
- Each strategy suits different use cases: a real-time metrics pipeline might drop-oldest, while a payment processing queue should block.
- Backpressure is distinct from but complementary to load shedding -- backpressure is a flow-control mechanism that prevents overload, while load shedding is a deliberate policy-driven decision to drop requests under overload.
- In a well-designed system, backpressure handles normal load fluctuations, and load shedding kicks in when backpressure alone is not sufficient.

## Types / Categories

- **TCP flow control** uses the receiver's advertised window to limit how much data the sender can have in flight; the most fundamental backpressure mechanism in networking.
- **Bounded queue blocking** makes producers wait when the queue is full; simple and effective for synchronous pipelines.
- **Reactive Streams demand signaling** uses subscription-based protocols where consumers explicitly request N items from producers; formalized in the Reactive Streams specification.
- **Rate-based backpressure** limits the producer's output rate based on the consumer's processing capacity, often using feedback loops with adaptive rate limiters.
- **Credit-based flow control** gives consumers a "credit" of items they can receive; producers send only when they have credits, which consumers replenish as they process items.
- **Drop-based strategies** (drop-oldest, drop-newest) discard items when buffers are full; appropriate when data staleness is a concern and loss is tolerable.

## Key Concepts

- **Push-based vs. pull-based** models determine where backpressure is applied: push systems need explicit signals to slow down; pull systems naturally apply backpressure by consuming at their own rate. Kafka's consumer model is pull-based: consumers poll for new messages when ready. In contrast, a webhook system is push-based: the producer pushes events to the consumer, requiring explicit rate limiting or retry backoff for backpressure.

- **Bounded queues** enforce backpressure by rejecting or blocking new items when the queue reaches capacity, forcing producers to wait. An unbounded queue is a liability: it allows memory to grow without limit until the process crashes. Setting a queue capacity limit converts a silent resource leak into an explicit backpressure signal that can be monitored, alerted on, and handled.

- **TCP flow control** is a built-in backpressure mechanism: the receiver advertises a window size, and the sender cannot exceed it. When the receiver's application layer is slow to read data, the receive buffer fills, the advertised window shrinks to zero, and the sender stops transmitting. This mechanism propagates backpressure transparently through any TCP-based protocol.

- **Reactive Streams** specification (Java, .NET) formalizes backpressure through subscription-based demand signaling between publishers and subscribers. A subscriber calls `request(N)` to indicate it can handle N items. The publisher sends no more than N items until the subscriber requests more. This model prevents buffer overflow by making demand explicit.

- **Load shedding** is a complementary strategy where the system intentionally drops low-priority work when backpressure indicates overload. When backpressure alone cannot keep the system stable (e.g., an unbounded number of producers), load shedding becomes necessary. The combination of backpressure (flow control) and load shedding (admission control) provides defense in depth.

- **Buffering strategies** (drop-oldest, drop-newest, block) define what happens when a bounded buffer is full and new data arrives. Block-on-full is safest for correctness but can cause cascading stalls. Drop-oldest is appropriate for monitoring and metrics (newer data is more valuable). Drop-newest is appropriate when the existing buffer contents represent committed work that should be completed.

## Diagram

A slow consumer fills the bounded queue, which blocks the producer and propagates the slowdown upstream instead of growing memory.

```mermaid
flowchart LR
    S["Source (upstream)"] -->|"push"| P["Producer"]
    P -->|"put(): blocks when full"| Q["Bounded queue (capacity 100)"]
    Q -->|"get()"| C["Slow consumer"]
    C -->|"credits: request(N)"| P
    Q -.->|"queue full"| W["Producer waits"]
    W -.->|"slows reads from"| S
    Q -.->|"alternative: reject with 429 or drop-oldest"| D["Shed work"]
```

## Sample Code

A producer and slow consumer sharing a bounded asyncio queue, where the producer is automatically throttled to the consumer's pace.

```python
import asyncio
import time

async def producer(q: asyncio.Queue, n: int):
    start = time.monotonic()
    for i in range(n):
        await q.put(i)                  # suspends when the queue is full: backpressure
        print(f"{time.monotonic() - start:5.2f}s produced {i} (qsize={q.qsize()})")
    await q.put(None)                   # sentinel to stop the consumer

async def consumer(q: asyncio.Queue):
    while (item := await q.get()) is not None:
        await asyncio.sleep(0.1)        # slow processing: 10 items/second
        q.task_done()

async def producer_with_rejection(q: asyncio.Queue, n: int):
    # Alternative policy: fail fast instead of waiting
    dropped = 0
    for i in range(n):
        try:
            q.put_nowait(i)
        except asyncio.QueueFull:       # caller would return HTTP 429 here
            dropped += 1
    print(f"rejected {dropped} of {n}")

async def main():
    q = asyncio.Queue(maxsize=5)        # bound memory: never maxsize=0 (unbounded)
    await asyncio.gather(producer(q, 15), consumer(q))
    await producer_with_rejection(asyncio.Queue(maxsize=5), 15)

asyncio.run(main())
```

## Observe a bounded buffer

A source offers eight records per tick while a sink drains five. Bound the waiting queue at six after service and report deferred work upstream. Without a response from the source the backlog simply moves.

```python
waiting = 0
for offered in [8, 8, 8, 2]:
    remaining = max(0, waiting + offered - 5)
    waiting = min(6, remaining)
    print(waiting, remaining - waiting)
```

```text
3 0
6 0
6 3
3 0
```

## Common Interview Questions

- What is backpressure, and why is it important in distributed systems?
- Compare push-based and pull-based models for handling backpressure. Give an example of each.
- How does TCP flow control implement backpressure, and how does it propagate through application layers?
- What happens when a system has unbounded queues and no backpressure mechanism?
- How would you implement backpressure in a system that ingests data from thousands of IoT sensors?

## Real-World Examples

- **Apache Kafka's consumer model:** Kafka consumers use a pull-based model where they poll for messages at their own pace. If a consumer is slow, unconsumed messages accumulate in the topic (bounded by retention policy), but the producer is never blocked. This design provides natural backpressure.
- **Apache Flink's backpressure:** Flink's stream processing engine monitors buffer utilization at each operator. When a downstream operator is slow, its input buffers fill up, which causes upstream operators' output buffers to fill, naturally propagating backpressure through the entire pipeline.
- **Node.js streams:** Node.js readable and writable streams implement backpressure through the `highWaterMark` setting and the `pause()`/`resume()` API. When a writable stream's buffer exceeds the high-water mark, the readable stream is paused until the buffer drains.

## Review questions

**1. Where do the three excess records go?**

The producer must retain or retry them under an explicit policy.

**2. Why measure oldest age too?**

A bounded queue can stay the same size while work waits beyond its deadline.

## Useful Links

- [Reactive Streams Specification](https://www.reactive-streams.org/)
- [Mechanical Sympathy — Applying Back Pressure When Overloaded](https://mechanical-sympathy.blogspot.com/2012/05/apply-back-pressure-when-overloaded.html)
- [Flink Documentation — Backpressure](https://nightlies.apache.org/flink/flink-docs-stable/docs/ops/monitoring/back_pressure/)
- [Wikipedia — Back Pressure (Networking)](https://en.wikipedia.org/wiki/Back_pressure)
