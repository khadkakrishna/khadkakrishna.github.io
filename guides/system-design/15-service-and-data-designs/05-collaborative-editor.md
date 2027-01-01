# A Collaborative Editor

> **TLDR:** A collaborative editor lets many users edit one document at once, and the core problem is making concurrent edits converge to the same document without losing anyone's intent, solved either by Operational Transformation with a central sequencer or by CRDTs that merge without coordination, on top of WebSocket sync, an operation log and snapshots.

## The problem

When two users type into the same paragraph at the same moment, each sees their own keystroke immediately (local echo is non-negotiable for a good typing experience), so for a short time the replicas disagree. The system must then guarantee three things:

- **Convergence**: once all operations are delivered, every replica shows the same document.
- **Intention preservation**: an insert lands where its author meant, even though concurrent edits shifted the positions.
- **Causality**: an operation is never applied before the operations it depended on (you cannot delete a character that has not arrived yet).

Naive approaches fail quickly. Sending raw positions ("insert X at 5") breaks as soon as another user inserts or deletes before position 5. Last-writer-wins on the whole document silently throws away one user's work. Locking paragraphs feels terrible in practice.

**Commonly asked at:** Google, Figma, Notion

## Approaches at a glance

| Approach | How conflicts are resolved | Typical use |
| --- | --- | --- |
| Operational Transformation (OT) | A server orders operations; each op is transformed against concurrent ones | Google Docs and many server-centric editors |
| CRDTs | Data structure designed so replicas merge in any order and converge | Yjs, Automerge, local-first and offline-heavy apps |
| Server-authoritative rebase | Central authority accepts steps in order; clients rebase pending steps | ProseMirror's collab module and similar |
| Last-writer-wins per field | Highest timestamp wins | Fine for independent fields (a title, a shape's color), not for text |
| Diff-patch-merge | Periodically diff versions and three-way merge | Version control and slow collaboration, not live typing |

## Operational Transformation

### The transform function

OT keeps operations position-based but rewrites them. `transform(a, b)` returns a version of `a` that has the same intent but can be applied after `b`. If B deleted a character before A's insert position, A's insert shifts left by one; if B inserted before it, it shifts right. Ties need a deterministic rule (for example, by site id) so both sides agree.

Correctness rests on a convergence property usually called TP1: applying `a` then `transform(b, a)` must give the same document as `b` then `transform(a, b)`. With a central server that imposes one total order, TP1 is sufficient. Fully peer-to-peer OT needs a much harder property (TP2), and many published algorithms got it wrong. That is the practical reason production OT systems route everything through a server.

### The client-server protocol

The Jupiter-style protocol used by server-centric editors works like this:

1. The document has a revision number on the server.
2. A client applies its edit locally and sends `(op, base_revision)`. It keeps at most one op in flight and buffers further local edits until the in-flight op is acknowledged.
3. The server transforms the incoming op against every op committed since `base_revision`, applies it, increments the revision, acknowledges the sender and broadcasts the transformed op to others.
4. When a client receives a remote op, it transforms that op against its in-flight and buffered ops (and vice versa) before applying it, so its local view stays consistent.

The server is a sequencer, not a lock: nobody waits for anyone else to type.

### Worked example: two concurrent edits

A small runnable simulation showing two concurrent edits converging to the same text.

```python
from dataclasses import dataclass

@dataclass
class Op:
    kind: str        # "ins" or "del"
    pos: int
    ch: str = ""
    site: int = 0    # tie-breaker for concurrent inserts at the same position

def apply(doc: str, op: Op | None) -> str:
    if op is None:                         # op was cancelled by the transform
        return doc
    if op.kind == "ins":
        return doc[:op.pos] + op.ch + doc[op.pos:]
    return doc[:op.pos] + doc[op.pos + 1:]

def transform(a: Op, b: Op) -> Op | None:
    """Rewrite a so it can be applied after concurrent op b has been applied."""
    pos = a.pos
    if b.kind == "ins":
        if b.pos < a.pos or (b.pos == a.pos and (a.kind == "del" or b.site < a.site)):
            pos += 1                       # b pushed the text a targets to the right
    else:                                  # b deleted a character
        if b.pos < a.pos:
            pos -= 1
        elif b.pos == a.pos and a.kind == "del":
            return None                    # both deleted the same char: nothing left to do
    return Op(a.kind, pos, a.ch, a.site)

doc = "abcdef"
op_a = Op("ins", 5, "X", site=1)           # user A types X before "f"
op_b = Op("del", 3, site=2)                # user B deletes "d"

# Replica A applied its own op first, then receives B transformed against A.
replica_a = apply(apply(doc, op_a), transform(op_b, op_a))
# Replica B applied its own op first, then receives A transformed against B.
replica_b = apply(apply(doc, op_b), transform(op_a, op_b))
assert replica_a == replica_b == "abceXf"
print(replica_a)
```

```text
abceXf
```

A's insert moved from position 5 to 4 on B's side because B's deletion removed a character before it; B's delete stayed at 3 on A's side because A's insert happened after it.

### Diagram: server-sequenced OT

The server sequences the two operations and transforms each against the other so both replicas converge.

```mermaid
sequenceDiagram
    participant A as "Client A"
    participant S as "Server (sequencer)"
    participant B as "Client B"
    Note over A,B: Document is abcdef at revision 0
    A->>A: apply ins(5, X) locally
    B->>B: apply del(3) locally
    A->>S: ins(5, X) at rev 0
    B->>S: del(3) at rev 0
    S->>S: order: A first then B
    S->>S: transform del(3) against ins(5, X)
    S-->>A: ack and del(3)
    S-->>B: ack and ins(4, X)
    Note over A,B: Both replicas now show abceXf
```

## CRDTs

### How sequence CRDTs avoid positions

A sequence CRDT gives every character a globally unique, immutable id, typically `(Lamport counter, site id)`. An insert says "put X after the character with id P", not "at position 5", so concurrent edits elsewhere cannot invalidate it. When two users insert after the same character concurrently, a deterministic order on ids decides which comes first. Deletes mark a character as a tombstone instead of removing it, because later operations may still reference its id.

Because the merge is commutative, associative and idempotent, replicas can receive operations in any causal order, with duplicates, and still converge. That is what enables offline editing and peer-to-peer sync without a sequencer.

### Worked example: a tiny RGA-style CRDT

```python
from dataclasses import dataclass, field

Id = tuple[int, int]            # (Lamport counter, site id): globally unique, totally ordered
ROOT: Id = (0, 0)

@dataclass
class Node:
    ch: str
    deleted: bool = False                       # tombstone: ids must stay addressable
    children: list[Id] = field(default_factory=list)

class Replica:
    """Simplified RGA-style sequence CRDT: each char is inserted after a parent char."""
    def __init__(self, site: int) -> None:
        self.site, self.clock = site, 0
        self.nodes: dict[Id, Node] = {ROOT: Node("")}

    def apply(self, op: tuple) -> None:
        if op[0] == "ins":
            _, new_id, parent, ch = op
            if new_id in self.nodes:            # duplicate delivery is harmless
                return
            self.nodes[new_id] = Node(ch)
            siblings = self.nodes[parent].children
            siblings.append(new_id)
            siblings.sort(reverse=True)         # newer inserts sit closer to the parent
            self.clock = max(self.clock, new_id[0])
        else:                                   # ("del", id)
            self.nodes[op[1]].deleted = True

    def insert_after(self, parent: Id, ch: str) -> tuple:
        self.clock += 1
        op = ("ins", (self.clock, self.site), parent, ch)
        self.apply(op)
        return op

    def delete(self, target: Id) -> tuple:
        op = ("del", target)
        self.apply(op)
        return op

    def text(self) -> str:
        out, stack = [], [ROOT]
        while stack:                            # iterative pre-order walk
            node_id = stack.pop()
            node = self.nodes[node_id]
            if node_id != ROOT and not node.deleted:
                out.append(node.ch)
            stack.extend(reversed(node.children))
        return "".join(out)

# Both replicas start from the same "ab".
a, b = Replica(site=1), Replica(site=2)
op1 = a.insert_after(ROOT, "a")
op2 = a.insert_after(op1[1], "b")
for op in (op1, op2):
    b.apply(op)

# Concurrent edits, no coordination:
x = a.insert_after(op1[1], "X")                # A types X after "a"
y = b.insert_after(op1[1], "Y")                # B types Y after "a"
d = b.delete(op2[1])                           # B deletes "b"

# Deliver in different orders (with a duplicate) and compare.
for op in (y, d, y):
    a.apply(op)
b.apply(x)
print(a.text(), b.text(), a.text() == b.text())
```

```text
aYX aYX True
```

X and Y both got counter 3, so the site id breaks the tie identically on both replicas. This sketch assumes causal delivery (a parent arrives before its children); real libraries buffer out-of-order operations and use far more compact encodings.

### Costs of CRDTs

- **Metadata overhead**: every character carries an id, and tombstones accumulate. Production libraries such as Yjs and Automerge compress runs of consecutive characters heavily, which is what made CRDTs practical for large documents.
- **Garbage collection**: tombstones can only be dropped once every replica has seen the delete, which is hard to know in an open, offline-capable system.
- **Intent at a higher level**: CRDTs guarantee convergence, not that the merged result makes sense (two people renaming the same heading concurrently produce some deterministic merge, not necessarily the one either wanted). Rich text formatting spans need dedicated designs (for example the Peritext work).

## OT vs CRDT: choosing

| Concern | OT (server-sequenced) | CRDT |
| --- | --- | --- |
| Needs a central server | Yes, for ordering | No, any topology works |
| Offline editing | Limited: long offline sessions mean large transforms | Natural |
| Memory per document | Close to the plain text | Ids and tombstones, mitigated by compression |
| Implementation risk | Transform functions for every op pair are subtle | Library-provided; data model must fit the CRDT types |
| Server role | Authority and sequencer | Relay, persistence and access control |
| Proven at | Large server-centric editors | Local-first apps, design tools, many open-source editors |

A pragmatic summary: if you already require a server and users are mostly online, OT or server-authoritative rebasing is simpler to reason about and cheap in memory. If offline or peer-to-peer editing is a requirement, use a mature CRDT library rather than writing one. Many CRDT deployments still run a central server for persistence and permissions; the CRDT just removes the need for that server to sequence edits.

## System architecture

### Components

- **WebSocket gateway**: holds persistent connections, authenticates, and routes messages by document id. See [Realtime Database and WebSocket Scaling](../11-realtime-social-and-feeds/01-realtime-database-and-websocket-scaling.md) and [WebSockets vs SSE vs Long Polling](../11-realtime-social-and-feeds/02-websockets-vs-sse-vs-long-polling.md).
- **Collaboration service**: one process owns each active document (route by consistent hashing on the document id). Keeping all of a document's ops on one owner makes sequencing a local, in-memory operation instead of a distributed one. If clients for one document land on different gateways, a pub/sub channel per document fans out the ops.
- **Operation log**: durable append-only log of committed ops keyed by `(doc_id, revision)`.
- **Snapshot store**: periodic full document state, so loading does not replay the whole history.
- **Presence**: cursors and selections are ephemeral. Broadcast them throttled (for example a few times per second), never persist them, and drop them on disconnect.

### Op log schema

```sql
CREATE TABLE doc_ops (
    doc_id     UUID        NOT NULL,
    revision   BIGINT      NOT NULL,
    author_id  BIGINT      NOT NULL,
    op         JSONB       NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (doc_id, revision)          -- two writers can never commit the same revision
);

CREATE TABLE doc_snapshots (
    doc_id   UUID   NOT NULL,
    revision BIGINT NOT NULL,
    content  BYTEA  NOT NULL,
    PRIMARY KEY (doc_id, revision)
);

-- Load: latest snapshot, then the ops after it.
SELECT revision, content FROM doc_snapshots
WHERE doc_id = $1 ORDER BY revision DESC LIMIT 1;

SELECT revision, op FROM doc_ops
WHERE doc_id = $1 AND revision > $2
ORDER BY revision;
```

The primary key doubles as a safety net: if ownership of a document briefly splits between two servers during a failover, the second insert of the same revision fails instead of forking history.

### Diagram: deployment

```mermaid
flowchart LR
    C1["Client A"] <-->|"WebSocket"| G1["Gateway 1"]
    C2["Client B"] <-->|"WebSocket"| G2["Gateway 2"]
    G1 --> CS["Collab owner for doc 42"]
    G2 --> CS
    CS --> PS["Pub/sub channel doc 42"]
    PS --> G1
    PS --> G2
    CS --> LOG[("doc_ops log")]
    CS --> SNAP[("Snapshots")]
```

### Reconnects and offline

A reconnecting client sends the last revision it saw plus its unacknowledged ops. The server replays committed ops after that revision (transforming the client's pending ops against them in OT, or simply exchanging missing ops in a CRDT). If the client is too far behind, for example because the log was compacted past its revision, send a fresh snapshot and re-apply its pending ops on top. Give every client op a unique id so retries after a dropped connection are de-duplicated rather than applied twice.

### Undo in a shared document

Global undo ("revert the last op in the document") would undo someone else's typing. Collaborative editors implement **selective, per-user undo**: each client keeps a stack of its own ops; undo generates the inverse of the user's last op, transformed against everything that happened since (OT), or applied as a new op that deletes or restores the specific ids (CRDT). The inverse is itself a normal op that flows through the system, so other users see it like any other edit.

## Common pitfalls

- Sending absolute positions without transformation or ids; edits land in the wrong place under concurrency.
- Persisting every cursor movement; presence is high-volume and worthless after a few seconds.
- No idempotency on op submission, so a reconnect retry duplicates text.
- Never snapshotting, so opening an old, busy document replays a huge history.
- Writing a custom CRDT or OT transform suite for rich text without a large randomized convergence test (fuzzing many replicas with random op orders is the standard way to find bugs).

## Real-World Examples

- **Google Docs**: Uses operational transformation with a central server derived from the Jupiter approach.
- **Figma**: Its engineering blog explains that its multiplayer system is inspired by CRDTs but relies on a central server as the authority, using last-writer-wins on individual object properties rather than character-level text merging.
- **Yjs and Automerge**: Widely used open-source CRDT libraries that power many collaborative and local-first applications.

## Review questions

**1. Why can't you just send "insert X at position 5" to other clients?**
Positions are relative to the sender's document state. If another user concurrently inserted or deleted text before position 5, applying the op unchanged puts X in the wrong place and the replicas diverge. OT fixes this by transforming positions against concurrent ops; CRDTs avoid positions entirely by referencing unique character ids.

**2. Why do production OT systems use a central server?**
With a central server imposing a single order, the transform functions only need to satisfy the simpler convergence property (TP1). Peer-to-peer OT requires an additional property (TP2) that is very hard to get right; many published algorithms failed it. The server also gives a natural place for persistence and access control.

**3. What properties make a CRDT merge safe in any order?**
The merge is commutative (order does not matter), associative (grouping does not matter) and idempotent (duplicates do nothing). Combined with unique ids and a deterministic tie-break, any two replicas that have seen the same set of operations reach the same state.

**4. Why do sequence CRDTs keep tombstones, and what does it cost?**
Later or concurrent operations may reference a deleted character's id as their insertion point, so the id must remain resolvable. Tombstones grow memory and storage over time, and safely removing them requires knowing every replica has seen the delete, which is hard in offline-capable systems.

**5. How would you scale to millions of concurrently open documents?**
Partition by document: route all connections for one document to a single owner process via consistent hashing on the document id, so sequencing is local. Gateways hold connections and use per-document pub/sub when clients are spread across gateways. Persist ops in an append-only log keyed by `(doc_id, revision)` and snapshot periodically. Most documents are idle, so evict their in-memory state.

**6. How does a client resynchronize after a dropped connection?**
It reconnects with its last acknowledged revision and its pending ops (each with a unique id). The server sends the ops committed since that revision and processes the pending ops, de-duplicating any already applied. If the log has been compacted past that revision, the server sends a snapshot instead.

**7. How does undo work when several people edit at once?**
Each user undoes only their own operations. The client computes the inverse of the user's last op and transforms it against all later ops (OT), or emits a new op that removes or restores specific character ids (CRDT). The inverse travels through the normal pipeline, so all replicas apply it consistently.

**8. When would you choose a CRDT over OT?**
When offline editing, peer-to-peer sync or multi-region writes without a single sequencer are requirements, and you can use a mature library. OT (or server-authoritative rebasing) is simpler and leaner when a server is always in the loop and users are mostly online.

**9. Why should cursor and selection updates be handled differently from document ops?**
They are high-frequency, ephemeral and only the latest value matters. Throttle them, broadcast them best-effort, never write them to the op log, and drop them on disconnect. Mixing them into the durable op stream wastes storage and slows document loading.

## Useful Links

- [Google Research -- Jupiter Collaboration System (OT)](https://research.google/pubs/pub36963/)
- [Figma Engineering -- How Figma's Multiplayer Technology Works](https://www.figma.com/blog/how-figmas-multiplayer-technology-works/)
- [Martin Kleppmann -- CRDTs: The Hard Parts (Talk)](https://martin.kleppmann.com/2020/07/06/crdt-hard-parts-hydra.html)
- [Automerge -- A CRDT Library](https://automerge.org/)
- [Yjs Documentation](https://docs.yjs.dev/)
- [Wikipedia -- Operational transformation](https://en.wikipedia.org/wiki/Operational_transformation)
