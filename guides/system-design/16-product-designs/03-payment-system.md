# A Payment System (Stripe)

> **TLDR:** A payment system orchestrates the flow of money between buyers, merchants, and financial networks while maintaining strict correctness guarantees -- because bugs in a payment system mean real money is lost or duplicated.

## Description

- Payment systems are among the most demanding software systems to design and operate. Unlike most software where a bug causes inconvenience, a bug in a payment system causes financial loss, regulatory violations, and erosion of user trust.
- Every design decision must prioritize correctness, auditability, and resilience over performance and feature velocity.
- The fundamental architecture revolves around a state machine and a double-entry ledger. Every payment goes through a well-defined sequence of states: created, authorized, captured, settled, and potentially refunded or disputed.
- The state machine enforces valid transitions (you cannot refund a payment that was never captured) and provides a clear audit trail. The double-entry ledger records every money movement as a debit in one account and a credit in another, ensuring that money is never created or destroyed.
- Idempotency is the most critical API property in a payment system. Network failures, timeouts, and client retries are inevitable.
- If a customer's browser times out after submitting a payment, the client will retry. Without idempotency, the retry could create a duplicate charge.
- Stripe's approach is elegant: every API call carries a unique idempotency key, and the server stores the key with its response in the database. On retry, the server returns the stored response without re-executing the operation.
- Distributed transactions across multiple services (authorization, capture, settlement, notifications) are managed using the saga pattern. Each step in the payment flow is an independent transaction with a corresponding compensating transaction for rollback.
- If the capture step fails after authorization succeeded, the compensating transaction reverses the authorization. This approach avoids distributed locks while maintaining eventual consistency.
- Reconciliation is the ongoing process of comparing internal ledger records with external bank and processor statements. In a perfect system, they match exactly.
- In reality, network issues, timezone differences, and processing delays cause discrepancies that must be detected and resolved. Automated reconciliation runs daily (or more frequently), flagging mismatches for human investigation.

**Commonly asked at:** Stripe, PayPal, Amazon

## Key Concepts

- **Idempotency keys**: Every payment API call carries a unique idempotency key so that retries never result in duplicate charges. Stripe stores the key alongside the request result in PostgreSQL, using the key as a unique constraint. On replay, the system returns the stored result without re-executing the operation. Keys typically expire after 24 hours, balancing storage cost against the practical retry window.

- **Double-entry ledger**: Recording every money movement as a debit and a credit across two accounts ensures the books always balance and provides a complete audit trail. For example, when a customer pays a merchant, the system debits the customer's account and credits the merchant's account. The sum of all debits always equals the sum of all credits, making discrepancies immediately detectable.

- **Payment state machine**: Modeling payment lifecycle as explicit states (created, authorized, captured, settled, refunded, failed) with well-defined transitions prevents invalid operations. The state machine is persisted in the database, and every state transition is logged. Invalid transitions (e.g., attempting to capture an already-refunded payment) are rejected at the model layer, preventing data corruption regardless of application logic bugs.

- **Distributed transactions and sagas**: Coordinating multi-step payment flows (authorize, capture, settle) across services using the saga pattern with compensating transactions for rollback. Each step is an independent, atomic operation. If any step fails, previously completed steps are reversed by their compensating transactions. The saga orchestrator tracks the overall payment state and drives retries and compensations.

- **Reconciliation**: Regularly comparing internal ledger records with external bank and processor statements to detect and resolve discrepancies. Reconciliation catches bugs (a payment was processed but not recorded), integration issues (a processor settled a different amount than authorized), and fraud. It is the last line of defense for financial integrity.

- **PCI compliance**: Tokenizing card data, limiting cardholder data exposure, and using certified payment processors to meet PCI-DSS requirements. Card numbers never touch application servers -- they are collected by a PCI-compliant vault or processor that returns a token. The token represents the card for future transactions without the security risk of storing raw card data.

## Diagram

A payment request is made idempotent with a client key, recorded in the ledger, sent to the processor, and reconciled via an asynchronous webhook.

```mermaid
sequenceDiagram
    participant C as Client
    participant API as Payment API
    participant DB as Payments DB and ledger
    participant PSP as Card network or PSP
    participant WH as Webhook handler
    C->>API: "POST /payments (Idempotency-Key: k1)"
    API->>DB: "Insert payment k1, status=PENDING"
    alt "key k1 already exists"
        DB-->>API: "Conflict, return stored result"
        API-->>C: "Original response (no double charge)"
    else "first time"
        API->>PSP: "Authorize and capture (same key)"
        PSP-->>API: "Accepted"
        API-->>C: "202 PENDING"
    end
    PSP->>WH: "Webhook: payment.succeeded"
    WH->>DB: "Update status=SUCCEEDED, write double-entry rows"
    WH-->>C: "Notify merchant"
```

## Sample Code

An idempotent charge handler plus double-entry ledger writes in one transaction, so a retried request never charges twice.

```python
import psycopg2
from psycopg2 import errors

def charge(conn, idem_key: str, merchant_id: int, buyer_id: int,
           amount_cents: int, psp) -> dict:
    with conn:  # one transaction: commit on success, rollback on error
        cur = conn.cursor()
        try:
            # UNIQUE(idempotency_key) makes the retry detectable atomically
            cur.execute(
                """INSERT INTO payments (idempotency_key, merchant_id, buyer_id,
                                         amount_cents, status)
                   VALUES (%s, %s, %s, %s, 'PENDING') RETURNING id""",
                (idem_key, merchant_id, buyer_id, amount_cents),
            )
            payment_id = cur.fetchone()[0]
        except errors.UniqueViolation:
            conn.rollback()
            cur = conn.cursor()
            cur.execute("SELECT id, status FROM payments WHERE idempotency_key=%s",
                        (idem_key,))
            pid, status = cur.fetchone()
            return {"id": pid, "status": status, "replayed": True}

    # Call the processor outside the DB transaction, forwarding the same key
    result = psp.charge(amount_cents, idempotency_key=idem_key)

    with conn:
        cur = conn.cursor()
        status = "SUCCEEDED" if result.ok else "FAILED"
        cur.execute("UPDATE payments SET status=%s WHERE id=%s", (status, payment_id))
        if result.ok:
            # Double-entry: every debit has an equal credit, so the ledger sums to zero
            cur.execute(
                """INSERT INTO ledger (payment_id, account, delta_cents) VALUES
                   (%s, %s, %s), (%s, %s, %s)""",
                (payment_id, f"buyer:{buyer_id}", -amount_cents,
                 payment_id, f"merchant:{merchant_id}", amount_cents),
            )
    return {"id": payment_id, "status": status, "replayed": False}
```

## Reconcile a ledger by transaction

A balanced daily total can hide two broken entries with opposite errors. Sum signed integer minor units per transaction and currency before aggregating. This fixture uses a single currency.

```python
from collections import Counter
net = Counter()
for tx, delta in [("A", -100), ("A", 90), ("B", -50), ("B", 60)]:
    net[tx] += delta
print(sum(net.values()), sorted(net.items()))
```

```text
0 [('A', -10), ('B', 10)]
```

## Common Interview Questions

- Design a payment system that guarantees exactly-once processing even in the presence of network failures and retries.
- Explain the double-entry ledger pattern. How does it help detect financial discrepancies?
- Walk through the full lifecycle of a payment from creation to settlement, including the state machine transitions.
- How do you handle the case where a payment processor times out -- you do not know if the charge succeeded or failed?
- Describe the reconciliation process. What kinds of discrepancies does it catch, and how are they resolved?

## Real-World Examples

- **Stripe**: Pioneered the idempotency key pattern for payment APIs, processing hundreds of billions of dollars per year with a system designed around atomic phases, database-backed state machines, and comprehensive reconciliation.
- **PayPal**: Built one of the first internet-scale payment systems, processing billions of transactions with a double-entry ledger system and multi-currency support across 200+ countries.
- **Square**: Designed a payment processing system that handles both online and in-person transactions, using event-driven architecture and sagas for coordinating payment flows across their hardware and software stack.

## Review questions

**1. Why does a total of zero fail this audit?**

Transaction A is short ten and B is over ten. Their errors happen to cancel.

**2. Does balance prove exactly one charge?**

A duplicated balanced payment still balances. Also check unique operation IDs and reconcile with external receipts.

## Useful Links

- [Stripe Engineering -- Designing Robust and Predictable APIs with Idempotency](https://stripe.com/blog/idempotency)
- [Stripe Documentation -- Payment Intents API](https://stripe.com/docs/payments/payment-intents)
- [Martin Fowler -- Patterns of Enterprise Application Architecture (Accounting Patterns)](https://martinfowler.com/eaaCatalog/)
- [PCI Security Standards Council](https://www.pcisecuritystandards.org/)
- [Wikipedia -- Double-entry bookkeeping](https://en.wikipedia.org/wiki/Double-entry_bookkeeping)
