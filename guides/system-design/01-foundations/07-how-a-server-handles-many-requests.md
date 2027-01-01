# How a Server Handles Many Requests

> **TLDR:** Modern servers use techniques like event loops, thread pools, and non-blocking I/O to handle thousands of concurrent connections efficiently, and understanding these mechanisms informs decisions about concurrency models and scaling.

## Description

- Understanding how a single server handles concurrent requests is foundational knowledge for system design
- When thousands of users send requests simultaneously, the server must manage all connections, process the requests, and return responses without running out of memory or CPU
- The approach a server takes to this problem directly determines its throughput, latency characteristics, and resource efficiency
- The simplest model is thread-per-request: each incoming connection gets a dedicated OS thread that blocks while waiting for I/O, and the OS scheduler switches between threads
- This model is easy to reason about but scales poorly -- each thread consumes 1-8MB of stack space, and context-switching between thousands of threads adds significant overhead
- Event-driven, non-blocking I/O fundamentally changed server architecture -- a single thread (the event loop) monitors thousands of connections using OS-level facilities like epoll or kqueue
- When data is available on a connection, the event loop dispatches a callback; since the thread never blocks on I/O, it can multiplex thousands of connections with minimal memory overhead
- Node.js and Nginx popularized this approach
- Most production servers use a hybrid model: an event loop accepts connections and handles I/O multiplexing, while a pool of worker threads handles CPU-intensive work
- Languages like Go take this further with goroutines -- lightweight, user-space threads scheduled by the Go runtime, combining the simplicity of thread-per-request with event-driven efficiency
- Connection keep-alive is another critical technique -- HTTP keep-alive reuses established connections for multiple requests, amortizing the TCP handshake cost
- HTTP/2 goes further by multiplexing multiple streams over a single connection, eliminating head-of-line blocking at the HTTP layer

## Types / Categories

- **Thread-per-request** assigns a dedicated OS thread to each connection; simple to program but memory-intensive and does not scale past a few thousand concurrent connections.
- **Event-driven (reactor pattern)** uses a single thread with non-blocking I/O to multiplex thousands of connections; powers Nginx, Node.js, and Redis.
- **Thread pool with event loop** combines event-driven I/O for connection management with a pool of worker threads for CPU-bound tasks; used by Netty and Tomcat NIO.
- **Coroutine/green thread model** uses lightweight, user-space threads (goroutines, Kotlin coroutines, Java virtual threads) that provide sequential programming semantics with event-driven efficiency.
- **Process-per-request** forks a new process for each connection; provides strong isolation but high overhead; used historically by CGI and early Apache prefork.

## Key Concepts

- **Thread-per-request model** assigns a dedicated OS thread to each connection, which is simple but memory-intensive at scale. Each thread consumes 1-8MB of stack space, so 10,000 concurrent connections require 10-80GB of RAM just for thread stacks. Context switching overhead between thousands of threads further degrades performance.

- **Event-driven / non-blocking I/O** (e.g., epoll, kqueue) lets a single thread multiplex thousands of connections by reacting to I/O readiness events. The key insight is that most server time is spent waiting for I/O, not computing. By never blocking, a single thread can manage tens of thousands of connections with minimal memory overhead.

- **Thread pools** combine the event-driven approach with a fixed number of worker threads that handle CPU-bound work. The event loop handles connection management and I/O multiplexing, while worker threads are dispatched for tasks like JSON parsing, compression, or business logic computation. This hybrid model prevents CPU-heavy tasks from blocking I/O handling.

- **The C10K problem** described the challenge of handling 10,000 concurrent connections on a single server and drove the adoption of event-driven architectures. First articulated by Dan Kegel in 1999, it pushed the industry from thread-per-connection models toward the event-driven designs that power modern web infrastructure.

- **Connection keep-alive** reuses TCP connections across multiple requests to reduce handshake overhead. Without keep-alive, every HTTP request requires a new TCP connection (three round-trips for TLS). With keep-alive, the cost is amortized across many requests, significantly reducing latency for chatty protocols.

- **Backpressure and queue management** prevent a server from accepting more work than it can process, avoiding cascading failures. When a server's request queue grows beyond a threshold, it should signal upstream (via TCP flow control, HTTP 429, or load balancer health checks) that it is overloaded rather than accepting requests it will eventually time out.

## Diagram

An event-driven server multiplexes many sockets on one loop and hands CPU-heavy work to a worker pool so the loop never blocks.

```mermaid
flowchart LR
    C1["Client 1"] --> L["Listening socket"]
    C2["Client 2"] --> L
    C3["Client N"] --> L
    L --> EP["epoll / kqueue readiness events"]
    EP --> LOOP["Event loop (single thread)"]
    LOOP -- "I/O ready: read, write" --> LOOP
    LOOP -- "CPU-bound task" --> POOL["Worker thread pool"]
    POOL -- "result callback" --> LOOP
    LOOP --> BP{"Queue over limit?"}
    BP -- "Yes" --> R429["Reject with 503 / 429"]
    BP -- "No" --> OK["Write response, keep-alive"]
```

## Sample Code

An asyncio server that multiplexes connections on one event loop, offloads CPU work to a thread pool, and applies backpressure with a semaphore.

```python
import asyncio
import hashlib
from concurrent.futures import ThreadPoolExecutor

pool = ThreadPoolExecutor(max_workers=4)   # CPU-bound work stays off the event loop
inflight = asyncio.Semaphore(1000)         # backpressure: cap concurrent requests

def cpu_heavy(data: bytes) -> str:
    for _ in range(50_000):                # stand-in for compression or JSON parsing
        data = hashlib.sha256(data).digest()
    return data.hex()[:16]

async def handle(reader: asyncio.StreamReader, writer: asyncio.StreamWriter):
    loop = asyncio.get_running_loop()
    try:
        # Keep-alive: serve many requests per connection until the client closes
        while line := await reader.readline():
            if inflight.locked():          # at capacity -> shed load instead of queueing forever
                writer.write(b"503 overloaded\n")
                await writer.drain()
                continue
            async with inflight:
                digest = await loop.run_in_executor(pool, cpu_heavy, line)
            writer.write(digest.encode() + b"\n")
            await writer.drain()           # respects TCP flow control
    finally:
        writer.close()

async def main():
    server = await asyncio.start_server(handle, "0.0.0.0", 8080, backlog=1024)
    async with server:                     # one thread, thousands of sockets (epoll/kqueue)
        await server.serve_forever()

asyncio.run(main())
```

## Count waiting requests

At steady throughput each additional second spent waiting holds more requests open. Async I/O can release a thread during waits while request state and downstream capacity remain occupied.

```python
rate = 400
for seconds in (0.05, 0.5):
    print(rate * seconds)
```

```text
20.0
200.0
```

## Common Interview Questions

- Explain how Nginx handles 10,000 concurrent connections with a small number of worker processes.
- What are the tradeoffs between the thread-per-request model and the event-driven model?
- How does the operating system's epoll mechanism work, and why is it more efficient than select/poll?
- Why did the C10K problem drive architectural changes in web servers, and what is the C10M challenge?
- How do Go's goroutines achieve the simplicity of threads with the efficiency of event-driven I/O?

## Real-World Examples

- **Nginx:** Uses an event-driven architecture with a small number of worker processes (typically one per CPU core), each handling thousands of connections via epoll. This design makes Nginx capable of handling millions of concurrent connections with minimal memory usage.
- **Node.js:** Built entirely around a single-threaded event loop using libuv. It excels at I/O-heavy workloads (API servers, real-time applications) but requires the worker_threads module or child processes for CPU-intensive tasks.
- **Go's net/http server:** Uses goroutines (lightweight user-space threads) to handle each connection. The Go runtime scheduler multiplexes millions of goroutines onto a small number of OS threads, providing the programming simplicity of thread-per-request with the efficiency of event-driven I/O.

## Review questions

**1. What do 20 and 200 measure?**

Average in-flight requests at a sustained 400 completions per second under each mean latency.

**2. What happens with only 100 slots?**

At half a second per request those slots sustain about 200 per second. Excess arrivals queue or fail.

## Useful Links

- [Dan Kegel — The C10K Problem](http://www.kegel.com/c10k.html)
- [Wikipedia — Asynchronous I/O](https://en.wikipedia.org/wiki/Asynchronous_I/O)
- [Node.js — Event Loop Documentation](https://nodejs.org/en/docs/guides/event-loop-timers-and-nexttick)
- [Nginx — Inside the NGINX Architecture](https://www.nginx.com/blog/inside-nginx-how-we-designed-for-performance-scale/)
- [Linux man page — epoll(7)](https://man7.org/linux/man-pages/man7/epoll.7.html)
