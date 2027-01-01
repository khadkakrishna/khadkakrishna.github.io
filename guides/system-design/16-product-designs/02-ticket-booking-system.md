# A Ticket Booking System

> **TLDR:** A ticket booking system handles reservation of limited inventory under high concurrency, ensuring no seat is double-booked and the user experience remains responsive even during flash sales, with distributed locking and optimistic concurrency at its core.

## Description

- Ticket booking systems combine the technical challenge of high-concurrency inventory management with the business constraint of fairness and user experience.
- Whether it is concert tickets, movie seats, flight reservations, or restaurant tables, the fundamental problem is the same: many users compete for a limited, specific resource, and the system must ensure that exactly one user gets each unit of inventory.
- The core technical challenge is preventing double-booking -- when 10,000 users click "Book" on the last available seat within the same second, exactly one must succeed and the rest must be told the seat is no longer available.
- This requires either pessimistic concurrency (lock the seat row before checking availability) or optimistic concurrency (check availability and commit, retrying if another transaction modified the row first). High-contention scenarios typically favor pessimistic locks because optimistic retries waste work when collisions are frequent.
- The booking flow typically involves a two-phase process: temporary hold and confirmation. When a user selects a seat, the system places a temporary hold (e.g., 10-minute TTL) that reserves the seat while the user completes payment.
- If payment succeeds, the hold is converted to a confirmed booking. If payment fails or the hold expires, the seat is released back to available inventory.
- This pattern prevents the frustrating experience of completing a long checkout only to discover the seat was taken, while also preventing indefinite hoarding of inventory by users who never complete payment.
- Flash sales (e.g., a popular concert going on sale at noon) create extreme concurrency spikes where the entire available inventory may sell out in seconds.
- Queue-based systems address this by placing users in a virtual queue and processing reservations sequentially, converting an unmanageable concurrent problem into a manageable serial one. The queue also provides a fairer user experience than a free-for-all where the fastest browser or script wins.
- Payment integration adds transactional complexity -- the booking system must coordinate with the payment processor, ensuring that a seat is not released while payment is being processed and that a failed payment correctly releases the seat.
- The saga pattern with compensating transactions handles this: if the payment step fails, a compensating transaction releases the seat hold.

**Commonly asked at:** Amazon, BookMyShow, Uber

## Key Concepts

- **Seat locking and reservation**: Temporarily holding a seat for a user during the checkout flow (e.g., 10-minute TTL), then either confirming or releasing it -- preventing double-booking while allowing abandoned carts to free inventory. The hold must be enforced at the database level (not just the application level) to prevent race conditions. A background job sweeps for expired holds and releases them back to available inventory.

- **Optimistic vs. pessimistic concurrency**: Optimistic concurrency uses version numbers and retries on conflict; pessimistic concurrency locks the row upfront. High-contention scenarios often favor pessimistic locks or distributed locks (Redis, database row locks). Optimistic concurrency wastes resources when conflicts are frequent (many retries), but pessimistic locks can cause deadlocks if not carefully ordered.

- **Inventory consistency**: Using database transactions with serializable or row-level locks to ensure that decrementing available count and creating a reservation are atomic. The operation `UPDATE seats SET status = 'held', held_by = $user, held_until = now() + interval '10 minutes' WHERE id = $seat_id AND status = 'available'` is atomic in PostgreSQL and returns the number of affected rows -- zero means another user got the seat first.

- **Queue-based fairness**: During flash sales, placing users in a virtual queue and processing reservations sequentially to prevent thundering herd problems and ensure fair access. The queue can be implemented as a FIFO queue (SQS, Redis) that admits users at a controlled rate. A waiting room page shows the user their position while protecting the booking backend from being overwhelmed.

- **Payment integration**: Coordinating the reservation hold with the payment flow -- confirming the booking only after payment succeeds, and releasing the seat on payment failure or timeout. The saga pattern orchestrates this: step 1 (hold seat) -> step 2 (process payment) -> step 3 (confirm booking). If step 2 fails, a compensating transaction releases the hold from step 1.

- **Idempotent booking**: Using idempotency keys to ensure that network retries during checkout do not create duplicate reservations. The client generates a unique booking ID before the first request; all retries use the same ID. The server checks whether a booking with that ID already exists before creating a new one, returning the existing booking on retry.

## Diagram

A seat moves from available to held with a TTL, then to booked on successful payment, or back to available if the hold expires or payment fails.

```mermaid
stateDiagram-v2
    [*] --> Available
    Available --> Held: "reserve (atomic, sets TTL)"
    Held --> Booked: "payment succeeded"
    Held --> Available: "hold TTL expired"
    Held --> Available: "payment failed or user cancelled"
    Booked --> Available: "refund and cancellation"
    Booked --> [*]
    note right of Held
        Hold is a row update with a
        version check, or a Redis lock
        with an expiry
    end note
```

## Sample Code

Seat reservation and confirmation using a conditional UPDATE (optimistic concurrency) so only one concurrent buyer wins.

```sql
CREATE TABLE seats (
    event_id    BIGINT      NOT NULL,
    seat_id     TEXT        NOT NULL,
    status      TEXT        NOT NULL DEFAULT 'AVAILABLE'
                CHECK (status IN ('AVAILABLE', 'HELD', 'BOOKED')),
    held_by     BIGINT,
    hold_expiry TIMESTAMPTZ,
    version     INT         NOT NULL DEFAULT 0,
    PRIMARY KEY (event_id, seat_id)
);

-- Reserve: succeeds only if the seat is free or its previous hold expired.
-- If two users race, one UPDATE affects 1 row and the other affects 0.
UPDATE seats
SET status = 'HELD', held_by = 42,
    hold_expiry = now() + interval '10 minutes',
    version = version + 1
WHERE event_id = 1001 AND seat_id = 'A12'
  AND (status = 'AVAILABLE' OR (status = 'HELD' AND hold_expiry < now()));

-- Confirm after payment: the hold must still belong to this user and be unexpired.
UPDATE seats
SET status = 'BOOKED', hold_expiry = NULL, version = version + 1
WHERE event_id = 1001 AND seat_id = 'A12'
  AND status = 'HELD' AND held_by = 42 AND hold_expiry > now();

-- Background sweeper releases abandoned holds in bulk.
UPDATE seats
SET status = 'AVAILABLE', held_by = NULL, hold_expiry = NULL
WHERE status = 'HELD' AND hold_expiry < now();
```

## Resolve a hold at its deadline

A hold expires at second 30. Define the validity interval explicitly. A payment confirmation at the exact boundary cannot silently displace a later buyer. Use a single authoritative clock and a conditional state transition.

```python
def confirm(owner, request, now, expires):
    return owner == request and now < expires
for who, now in [("A", 29), ("A", 30), ("B", 29)]:
    print(confirm("A", who, now, 30))
```

```text
True
False
False
```

## Common Interview Questions

- Design a ticket booking system that can handle 100,000 concurrent users trying to book seats for a popular concert.
- How would you implement a seat hold mechanism that prevents double-booking while allowing abandoned holds to expire?
- Explain the tradeoffs between optimistic and pessimistic concurrency for a booking system. Which would you choose and why?
- How do you coordinate the booking and payment steps? What happens if payment fails after a seat is held?
- Design a virtual queue system for flash sales that ensures fairness and protects the backend from thundering herd.

## Real-World Examples

- **Ticketmaster**: Operates one of the world's largest ticket booking platforms, using virtual queue technology for high-demand events to manage millions of concurrent users during on-sales.
- **BookMyShow**: India's largest ticket booking platform, handling extreme concurrency during Bollywood movie releases and cricket matches, using distributed locking and queue-based reservation processing.
- **Uber**: Uses real-time inventory management for ride availability, solving similar concurrency challenges where multiple riders may request the same driver simultaneously.

## Review questions

**1. What if funds were already captured for an expired hold?**

Reconcile the payment with the booking and initiate the defined compensation process without allocating a second seat.

**2. How can an old expiry task harm a new hold?**

It may release a reassigned seat. Guard the task with the original hold ID and version.

## Useful Links

- [Designing Data-Intensive Applications -- Chapter 7: Transactions (Martin Kleppmann)](https://dataintensive.net/)
- [Stripe Documentation -- Idempotent Requests](https://stripe.com/docs/api/idempotent_requests)
- [Redis Documentation -- Distributed Locks (Redlock)](https://redis.io/docs/manual/patterns/distributed-locks/)
- [Wikipedia -- Double booking](https://en.wikipedia.org/wiki/Double-booking)
- [AWS -- Building Scalable Booking Systems](https://aws.amazon.com/architecture/)
