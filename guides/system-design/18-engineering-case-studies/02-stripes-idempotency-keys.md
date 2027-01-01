# Stripe's Idempotency Keys (Stripe)

> **TLDR:** Stripe's idempotency key system ensures that API requests can be safely retried without causing duplicate charges, using a database-backed mechanism of atomic phases that provides exactly-once semantics in a distributed payment system.

## Description

- Stripe's idempotency key system is one of the most studied and replicated patterns in API design, solving a universal problem in distributed systems.
- When a client sends a payment request and the connection drops before receiving a response, the client does not know whether the payment was processed. Retrying risks charging the customer twice.
- Stripe's solution ensures that retrying the same request is always safe -- the second attempt returns the same result as the first without re-executing the operation.
- Every API request includes an idempotency key (a unique identifier chosen by the client, typically a UUID). Stripe checks whether a record with that key exists in the database.
- If the key exists, Stripe returns the stored response without doing anything. If it does not, Stripe creates a new record, processes the request, and stores the response alongside the key.
- The deeper engineering insight is Stripe's use of atomic phases. Processing a payment involves multiple steps: validating the request, creating a charge record, calling the external payment processor, recording the result, and sending webhooks.
- Stripe breaks processing into a series of atomic phases, each committed to the database independently. The idempotency key record stores which phase was last completed. If the server crashes mid-request, the next retry resumes from the last completed phase.
- This design relies heavily on PostgreSQL's transactional guarantees. Each phase is committed in a database transaction, and the idempotency key record is updated atomically with the phase result.
- Foreign key constraints and unique indexes provide additional safety nets, using the database as the ultimate arbiter of correctness rather than application logic.
- Stripe retains idempotency keys for a limited period (typically 24 hours), bounding storage costs while covering the practical retry window. The system also distinguishes between retryable and non-retryable errors.

## When to Use / When to Avoid

- **Use** for any API that performs side effects (charging money, sending emails, creating resources) where duplicates would be harmful.
- **Use** when clients may retry requests due to network failures, timeouts, or load balancer retries.
- **Use** when processing involves multiple external calls where a crash between steps could leave the system in an inconsistent state.
- **Avoid** for read-only operations that are naturally idempotent.
- **Avoid** when the operation is already idempotent by nature (e.g., setting a value rather than incrementing it).
- **Avoid** when the overhead of storing and checking idempotency keys exceeds the cost of occasional duplicates.

## Key Concepts

- **Idempotency keys**: Clients include a unique key with each API request; Stripe stores the key and its associated response so that replaying the same key returns the original result without re-executing the operation. The key is client-generated (usually a UUID), which means the client controls deduplication. If the client generates the same key for two different requests, the second will return the first's result -- this is by design, ensuring at-most-once execution.

- **Atomic phases**: Stripe breaks request processing into a series of atomic phases (e.g., validate, create charge, call payment processor, record result), each committed to the database, so that a crash at any point can be recovered by resuming from the last completed phase. This pattern transforms a complex, multi-step operation into a sequence of recoverable checkpoints. Each phase is like a savepoint in a video game -- you never lose progress.

- **Database-backed state machine**: The idempotency key record stores the current processing phase and its result in PostgreSQL, providing durability and transactional guarantees that in-memory caches cannot offer. PostgreSQL's ACID transactions ensure that the phase update and its side effects are committed atomically. If the process crashes after committing a phase, the state machine accurately reflects the last completed step.

- **Foreign key constraints for correctness**: Using database foreign keys and unique constraints to prevent duplicate resource creation, even if application-level checks fail due to race conditions. For example, a unique constraint on (idempotency_key, charge_id) ensures that even if two threads concurrently process the same idempotency key (a race condition that should not happen but could), only one charge record is created.

- **Retry semantics**: Distinguishing between retryable errors (network timeouts, 500s) and non-retryable errors (validation failures), returning the appropriate response for each on replay. When a request returns a 4xx validation error, that error is stored with the idempotency key. Retrying with the same key returns the same 4xx error, not a new attempt. This prevents the dangerous pattern of retrying inherently invalid requests.

- **Key expiration**: Idempotency keys are retained for a limited period (e.g., 24 hours) to bound storage costs while covering the practical retry window. After expiration, a request with the same key is treated as new. The 24-hour window is generous enough to cover manual retries, batch processing retries, and operational recovery scenarios.

## Diagram

An idempotency key record advances through atomic phases, so a retry after a crash either replays the stored response or resumes from the last committed phase.

```mermaid
stateDiagram-v2
    [*] --> Started: first request with new key
    Started --> ChargeCreated: phase 1 commit - insert charge row
    ChargeCreated --> ProcessorCalled: phase 2 commit - call payment processor
    ProcessorCalled --> Finished: phase 3 commit - store response and enqueue webhook
    Finished --> Finished: retry returns stored response
    Started --> Started: crash then retry resumes here
    ChargeCreated --> ChargeCreated: crash then retry resumes here
    ProcessorCalled --> ProcessorCalled: crash then retry resumes here
    Finished --> [*]: key expires after 24 hours
```

## Sample Code

This schema and handler show an idempotency key table with a recovery point, where each phase commits in its own transaction and a retry resumes from the stored phase.

```python
import psycopg2

DDL = """
CREATE TABLE idempotency_keys (
    key            TEXT PRIMARY KEY,                 -- unique index arbitrates concurrent retries
    request_hash   TEXT NOT NULL,                    -- detect key reuse with different params
    recovery_point TEXT NOT NULL DEFAULT 'started',
    response_code  INT,
    response_body  JSONB,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TABLE charges (
    id BIGSERIAL PRIMARY KEY,
    idempotency_key TEXT NOT NULL UNIQUE REFERENCES idempotency_keys(key),
    amount_cents INT NOT NULL
);
"""

def handle_charge(conn, key, req_hash, amount, processor):
    with conn, conn.cursor() as cur:  # phase 0: claim the key atomically
        cur.execute("INSERT INTO idempotency_keys (key, request_hash) VALUES (%s, %s) "
                    "ON CONFLICT DO NOTHING", (key, req_hash))
        cur.execute("SELECT recovery_point, response_code, response_body FROM idempotency_keys "
                    "WHERE key = %s FOR UPDATE", (key,))  # serialize concurrent retries
        point, code, body = cur.fetchone()
    if point == "finished":
        return code, body                      # replay the stored response, no side effects

    if point == "started":
        with conn, conn.cursor() as cur:       # phase 1: local state only, one transaction
            cur.execute("INSERT INTO charges (idempotency_key, amount_cents) VALUES (%s, %s) "
                        "ON CONFLICT DO NOTHING", (key, amount))
            cur.execute("UPDATE idempotency_keys SET recovery_point='charge_created' WHERE key=%s", (key,))

    result = processor.charge(amount, idempotency_key=key)  # phase 2: external call, itself idempotent
    with conn, conn.cursor() as cur:           # phase 3: persist the response with the final state
        cur.execute("UPDATE idempotency_keys SET recovery_point='finished', response_code=200, "
                    "response_body=%s WHERE key=%s", (psycopg2.extras.Json(result), key))
    return 200, result
```

## Separate an attempt from a purchase

A checkout form submits the same purchase twice after a timeout. A second purchase for the same amount must remain independent. Model a stored response keyed by logical operation, then compare with [Stripe’s idempotency documentation](https://docs.stripe.com/api/idempotent_requests).

```python
receipts = {}
for key, cents in [("A", 500), ("A", 500), ("B", 500), ("A", 600)]:
    args, result = receipts.setdefault(key, (cents, len(receipts) + 1))
    print(result if args == cents else "conflicting request")
```

```text
1
1
2
conflicting request
```

## Common Interview Questions

- Explain how Stripe's idempotency key system works. Walk through what happens on the first request and on a retry.
- What is the atomic phases pattern? How does it enable crash recovery mid-request?
- Why does Stripe use PostgreSQL (not Redis) for idempotency key storage? What guarantees does this provide?
- How would you implement idempotency keys in your own API? What are the key design decisions?
- What happens when a client accidentally reuses an idempotency key for a different request? How should the system handle this?

## Real-World Examples

- **Stripe**: The originator of this pattern, using idempotency keys across their entire payment API to guarantee safe retries for the millions of businesses that process payments through their platform.
- **PayPal**: Implements a similar idempotency mechanism for their payment APIs, using request IDs to prevent duplicate transactions across retries.
- **AWS**: Uses request tokens (a form of idempotency key) in services like EC2 and CloudFormation to ensure that retried API calls do not create duplicate resources.

## Review questions

**1. Why avoid deriving the key from amount alone?**

Two unrelated purchases can have identical amounts. The ID belongs to the user’s intended operation.

**2. What does this dictionary leave out?**

A real implementation needs durable storage, concurrent claim handling, an expiry policy and reconciliation with downstream effects.

## Useful Links

- [Stripe Engineering -- Designing Robust and Predictable APIs with Idempotency](https://stripe.com/blog/idempotency)
- [Stripe Documentation -- Idempotent Requests](https://stripe.com/docs/api/idempotent_requests)
- [Brandur Leach -- Implementing Stripe-like Idempotency Keys in Postgres](https://brandur.org/idempotency-keys)
- [Wikipedia -- Idempotence](https://en.wikipedia.org/wiki/Idempotence)
