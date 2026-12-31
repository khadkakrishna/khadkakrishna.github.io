# A Collaborative Editor

> **TLDR:** A collaborative editor allows multiple users to simultaneously edit the same document in real time, with the core technical challenge being conflict resolution -- ensuring that concurrent edits converge to the same final document state without data loss.

## Description

- Real-time collaborative editing is one of the most technically demanding features in software. When two users type in the same paragraph at the same moment, the system must ensure that both edits are preserved, that both users see the same final result, and that the experience feels instantaneous.
- This requires solving distributed consensus at the character level, maintaining persistent connections for low-latency updates, and handling the full spectrum of concurrency scenarios.
- Two major algorithm families dominate this space: Operational Transformation (OT) and Conflict-free Replicated Data Types (CRDTs).
- OT, used by Google Docs, transforms each operation against concurrent operations to preserve the author's intent. When user A inserts "hello" at position 5 and user B deletes the character at position 3, OT adjusts A's insert position to account for B's deletion, ensuring the insert lands in the right place. OT requires a central server to establish a canonical operation order, which simplifies reasoning but creates a single point of failure.
- CRDTs take a fundamentally different approach: they define data structures where any two replicas can be merged without coordination and are guaranteed to converge to the same state. This enables peer-to-peer and offline editing -- each user can make changes independently, and the results merge automatically when they reconnect.
- Figma uses CRDTs for their design tool, and the Automerge library provides a general-purpose CRDT implementation. The tradeoff is higher memory usage and more complex data structures compared to OT.
- WebSocket connections provide the real-time transport layer. Each client maintains a persistent connection to the server, sending operations as they type and receiving operations from other collaborators.
- Cursor positions and selection state are also broadcast, creating the familiar experience of seeing other users' cursors moving through the document. The server (or a dedicated collaboration service) sequences operations, resolves conflicts, and broadcasts the results.
- Persistence and scalability round out the design. The full operation history can grow enormous for long-lived documents, so periodic snapshotting captures the document state and truncates the operation log.
- Loading a document reads the latest snapshot plus any subsequent operations. For multi-server deployments, a message bus (like Redis Pub/Sub or Kafka) distributes operations to all servers handling connections for a given document.

**Commonly asked at:** Google, Figma, Notion

## Types / Categories

- **Operational Transformation (OT)**: Server-mediated conflict resolution where each operation is transformed against concurrent operations; used by Google Docs and Microsoft Office Online.
- **Conflict-free Replicated Data Types (CRDTs)**: Self-merging data structures that guarantee convergence without central coordination; used by Figma, Automerge, and Yjs.
- **Event Sourcing / Last-Writer-Wins**: Simplest approach where conflicting edits are resolved by timestamp; loses data but is trivial to implement.
- **Diff-Patch-Merge**: Periodically computes diffs between versions and merges them; works for slower collaboration (version control) but not real-time editing.

## Key Concepts

- **Operational Transformation (OT)**: The algorithm family used by Google Docs, where each operation is transformed against concurrent operations to preserve intent; requires a central server to establish a canonical operation order. OT is proven at scale (Google Docs serves hundreds of millions of users) but is notoriously difficult to implement correctly -- the transformation functions must handle every combination of operation types, and bugs lead to divergent document states.

- **Conflict-free Replicated Data Types (CRDTs)**: Data structures that can be merged without coordination, enabling peer-to-peer and offline editing; used by Figma and Automerge. CRDTs guarantee that any two replicas that have seen the same set of operations will converge to the same state, regardless of the order operations were received. This property makes them ideal for offline-first applications and eliminates the need for a central sequencing server.

- **WebSocket-based real-time sync**: Maintaining persistent connections between clients and the server for low-latency operation broadcasting and cursor position sharing. WebSockets provide full-duplex communication, allowing the server to push updates to clients the instant they occur. Connection management (handling disconnects, reconnects, and buffering missed operations) is a significant engineering challenge.

- **Version vectors and causality tracking**: Tracking which operations each client has seen to determine which edits are concurrent and need merging. Version vectors assign a logical clock to each participant; comparing vectors reveals whether one operation causally precedes another or whether they are concurrent. Concurrent operations require conflict resolution; causally ordered operations can be applied directly.

- **Undo/redo in collaborative context**: Implementing per-user undo that reverses only that user's operations without affecting others, which is non-trivial with OT or CRDTs. A naive undo that reverses the last global operation would undo another user's edit. Per-user undo requires tracking each user's operation history and computing inverse operations that account for transformations applied by other users' concurrent edits.

- **Persistence and snapshotting**: Periodically saving the full document state to avoid replaying the entire operation history on load; compacting the operation log. Without snapshots, opening a heavily edited document would require replaying thousands or millions of operations. Snapshots create a checkpoint -- only operations after the snapshot need to be replayed, keeping document open times bounded.

## Diagram

Two users edit concurrently, and the server sequences their operations and transforms each against the other so both replicas converge.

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

## Sample Code

A small runnable Operational Transformation simulation showing two concurrent edits converging to the same text.

```python
from dataclasses import dataclass

@dataclass
class Op:
    kind: str        # "ins" or "del"
    pos: int
    ch: str = ""
    site: int = 0    # tie-breaker for concurrent inserts at the same position

def apply(doc: str, op: Op) -> str:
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
op_a = Op("ins", 5, "X", site=1)           # user A types X
op_b = Op("del", 3, site=2)                # user B deletes "d"

# Replica A applied its own op first, then receives B transformed against A.
replica_a = apply(apply(doc, op_a), transform(op_b, op_a))
# The server applied B first, then A transformed against B.
replica_b = apply(apply(doc, op_b), transform(op_a, op_b))
assert replica_a == replica_b == "abceXf"
print(replica_a)
```

## Common Interview Questions

- Explain the difference between OT and CRDTs. When would you choose one over the other?
- How would you handle the scenario where two users simultaneously delete and edit the same paragraph?
- Design the real-time sync protocol for a collaborative editor. How do you handle client disconnections and reconnections?
- How would you implement undo/redo in a collaborative editor where multiple users are editing simultaneously?
- How do you scale a collaborative editing service to handle millions of concurrent documents?

## Real-World Examples

- **Google Docs**: Uses Operational Transformation (Jupiter protocol) with a centralized server that sequences operations, serving hundreds of millions of collaborative editing sessions per day.
- **Figma**: Uses CRDTs for their multiplayer design tool, enabling real-time collaboration on complex visual documents with thousands of objects across multiple canvas pages.
- **Notion**: Implements a hybrid approach with their own conflict resolution algorithm, supporting real-time collaboration on rich documents with blocks, databases, and embedded content.

## Useful Links

- [Google Research -- Jupiter Collaboration System (OT)](https://research.google/pubs/pub36963/)
- [Figma Engineering -- How Figma's Multiplayer Technology Works](https://www.figma.com/blog/how-figmas-multiplayer-technology-works/)
- [Martin Kleppmann -- CRDTs: The Hard Parts (Talk)](https://martin.kleppmann.com/2020/07/06/crdt-hard-parts-hydra.html)
- [Automerge -- A CRDT Library](https://automerge.org/)
- [Wikipedia -- Operational transformation](https://en.wikipedia.org/wiki/Operational_transformation)
