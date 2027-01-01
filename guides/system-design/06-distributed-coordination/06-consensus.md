# Consensus

> **TLDR:** Consensus algorithms enable a group of distributed nodes to agree on a single value or sequence of values despite node failures and network unreliability, forming the backbone of strongly consistent distributed systems.

## Description

- Consensus is the problem of getting multiple nodes in a distributed system to agree on a common value or decision -- one of the hardest problems in distributed computing due to concurrent execution, unreliable networks, and node failures.
- Despite the difficulty, consensus is essential for many distributed systems tasks: electing a leader, committing a distributed transaction, deciding the order of operations in a replicated state machine, and managing cluster membership.
- The FLP theorem (Fischer, Lynch, and Paterson, 1985) proved that no deterministic algorithm can guarantee consensus in a purely asynchronous system where even one process can crash, meaning practical algorithms must make timing assumptions or use randomization.
- All practical consensus algorithms (Paxos, Raft, Viewstamped Replication, Zab) operate in the partially synchronous model, assuming the system eventually behaves synchronously long enough to make progress.
- Paxos, invented by Leslie Lamport in 1989, was the first widely-known consensus algorithm -- provably correct and efficient but notoriously difficult to understand and implement, with a substantial gap between the paper and a working implementation.
- Raft, published by Ongaro and Ousterhout in 2014, was explicitly designed to be more understandable than Paxos while providing equivalent safety guarantees, decomposing consensus into leader election, log replication, and safety.
- Raft's clarity has made it the consensus algorithm of choice for modern systems including etcd, CockroachDB, TiKV, and Consul.
- State machine replication (SMR) is the primary application of consensus: if multiple nodes apply the same sequence of operations in the same order, they arrive at the same final state, and consensus is used to agree on that order.
- SMR is the foundation of replicated databases, distributed locks, and configuration management systems, with performance depending on the number of message rounds, messages per round, and the leader's role.

## Types / Categories

- **Single-decree consensus**: Agreement on a single value. Basic Paxos solves this problem, and it serves as the theoretical foundation for more practical multi-value protocols. Useful for one-shot decisions like electing a leader or committing/aborting a transaction.
- **Multi-decree (log-based) consensus**: Agreement on a sequence of values, typically implemented as a replicated log. Multi-Paxos, Raft, and Zab all fall into this category. This is the form of consensus used for state machine replication in production systems.
- **Leader-based consensus**: A distinguished leader node coordinates the consensus process, simplifying the algorithm and improving performance in the common case (no leader failure). Raft, Multi-Paxos, and Zab are leader-based. The trade-off is a brief period of unavailability during leader elections.
- **Leaderless consensus**: No single node has a special role. Basic Paxos can operate without a stable leader, allowing any node to propose values. This provides better availability but typically lower throughput due to the overhead of competing proposals and the possibility of live-lock.
- **Byzantine consensus**: Tolerates nodes that behave arbitrarily (including maliciously). Algorithms like PBFT (Practical Byzantine Fault Tolerance) require 3f+1 nodes to tolerate f Byzantine failures, compared to 2f+1 for crash failures. Used in blockchain systems and high-security environments but significantly more expensive than crash-tolerant consensus.

## Key Concepts

- **The consensus problem**: Formally, consensus requires three properties: Agreement (all correct nodes decide the same value), Validity (the decided value was proposed by some node), and Termination (all correct nodes eventually decide). In the presence of crash failures, consensus requires a majority quorum -- at least (N/2)+1 nodes out of N -- to make progress. This means a cluster of 5 nodes can tolerate 2 failures, and a cluster of 3 can tolerate 1. The quorum requirement is fundamental: it ensures that any two quorums overlap in at least one node, preserving consistency.

- **Paxos**: Lamport's Paxos algorithm solves consensus using two phases: the Prepare phase (a proposer chooses a unique proposal number and solicits promises from acceptors) and the Accept phase (the proposer sends a value for acceptors to accept). The key insight is that by using monotonically increasing proposal numbers and having acceptors promise to reject lower-numbered proposals, Paxos ensures that only one value can be chosen, even if multiple proposers compete concurrently. Paxos is provably safe (it never violates agreement) and live under partial synchrony (it eventually makes progress when the network stabilizes), but its multi-round communication and the subtlety of its correctness argument make it challenging to implement correctly.

- **Raft**: Raft achieves consensus through a leader-based approach with three phases: leader election (using randomized timeouts to break ties), log replication (the leader appends entries to its log and replicates them to followers), and commitment (an entry is committed when a majority of nodes have replicated it). Raft's key simplification over Paxos is its strong leader model -- the leader has complete authority over the log, and followers simply accept whatever the leader sends. This makes the algorithm easier to understand and implement. Raft also provides a clear specification for cluster membership changes, which was a significant practical gap in the original Paxos literature.

- **FLP impossibility**: The Fischer-Lynch-Paterson impossibility result (1985) proves that no deterministic algorithm can solve consensus in a purely asynchronous system if even one process can crash. The proof works by showing that the system can always be in a "bivalent" state where the outcome has not been determined, and an adversarial scheduler can keep the system in such a state indefinitely. This result does not mean consensus is impossible in practice -- it means that practical algorithms must rely on timing assumptions (partial synchrony), randomization, or human intervention to guarantee progress.

- **State machine replication (SMR)**: SMR is the technique of replicating a deterministic state machine across multiple nodes by ensuring they all execute the same sequence of commands in the same order. Consensus is used to agree on this sequence: clients submit commands to the leader, which proposes them for consensus and replicates the agreed-upon commands to all nodes. Once a command is committed (agreed upon by a majority), it is applied to each node's local state machine. SMR is the foundation of systems like etcd, ZooKeeper, and CockroachDB, where strong consistency is required.

- **Multi-Paxos and leader-based optimization**: While basic Paxos requires two message rounds (Prepare and Accept) for every consensus decision, Multi-Paxos optimizes this by establishing a stable leader that skips the Prepare phase for subsequent decisions. Once a leader is established, each new consensus decision requires only one round of Accept messages, reducing latency from two round trips to one. This optimization is what makes Paxos practical for high-throughput state machine replication. Raft inherits this optimization naturally through its leader-based design, where the leader's authority over the log eliminates the need for the Prepare phase.

- **Quorum intersection**: The correctness of Paxos, Raft, and similar protocols depends on the fact that any two majority quorums overlap in at least one node. This overlapping node carries information about previously committed decisions to future quorums, preventing the system from "forgetting" committed values. In a 5-node cluster, any quorum of 3 shares at least 1 node with any other quorum of 3. This property is what allows consensus to maintain safety even as leaders change -- the new leader's quorum necessarily includes at least one node that participated in every previously committed decision.

## Diagram

In Raft, the leader replicates an entry to followers and commits it once a majority has persisted it.

```mermaid
sequenceDiagram
    participant C as Client
    participant L as Leader (term 3)
    participant F1 as Follower 1
    participant F2 as Follower 2
    C->>L: "SET x=1"
    L->>L: append entry (index 7, term 3)
    par replicate
        L->>F1: AppendEntries(7)
        L->>F2: AppendEntries(7)
    end
    F1-->>L: success
    Note over L: "2 of 3 stored it: majority, commit index = 7"
    L-->>C: OK
    L->>F1: heartbeat with commitIndex=7
    L->>F2: heartbeat with commitIndex=7
    F2-->>L: success (late)
```

## Sample Code

A minimal Raft-style commit rule in Go: the leader advances the commit index to the highest log index stored on a majority and from its own term.

```go
package raft

type Entry struct {
	Term int
	Cmd  string
}

type Leader struct {
	CurrentTerm int
	Log         []Entry // 1-indexed in the paper; index 0 here is a sentinel
	MatchIndex  []int   // highest replicated index per follower
	CommitIndex int
}

// AdvanceCommit moves CommitIndex forward when a majority has the entry.
func (l *Leader) AdvanceCommit() {
	clusterSize := len(l.MatchIndex) + 1 // followers plus the leader itself
	for n := len(l.Log) - 1; n > l.CommitIndex; n-- {
		// Safety rule: only commit entries from the current term by counting
		// replicas; older-term entries become committed indirectly.
		if l.Log[n].Term != l.CurrentTerm {
			continue
		}
		count := 1 // the leader has the entry
		for _, m := range l.MatchIndex {
			if m >= n {
				count++
			}
		}
		if count*2 > clusterSize { // strict majority
			l.CommitIndex = n
			return
		}
	}
}

// GrantVote implements the election restriction: only vote for candidates
// whose log is at least as up to date as ours.
func GrantVote(myLastTerm, myLastIdx, candLastTerm, candLastIdx int) bool {
	if candLastTerm != myLastTerm {
		return candLastTerm > myLastTerm
	}
	return candLastIdx >= myLastIdx
}
```

## Check quorum intersection

Enumerate every majority of a fixed five-member cluster. Even the least overlapping pair shares a voter. A protocol must also preserve what that voter has accepted across restarts and election rounds.

```python
from itertools import combinations
groups = [set(g) for g in combinations(range(5), 3)]
print(len(groups), min(len(a & b) for a in groups for b in groups))
```

```text
10 1
```

## Common Interview Questions

- **What is the consensus problem and why is it hard?** Explain the formal requirements (agreement, validity, termination), the challenges (asynchronous network, node failures, no global clock), and the FLP impossibility result that shows deterministic consensus is impossible in purely asynchronous systems.

- **Explain how Raft works at a high level. What happens when the leader fails?** Walk through leader election (randomized timeouts, term numbers, majority vote), log replication (append entries, commit on majority acknowledgment), and leader failure (followers detect timeout, start new election, new leader ensures log consistency).

- **What is the difference between Paxos and Raft? Why was Raft created?** Raft was designed for understandability -- it decomposes the problem into leader election, log replication, and safety. Paxos solves the same problem but is harder to understand and implement. Both provide the same safety guarantees and require a majority quorum. In practice, Raft is more commonly implemented in modern systems.

- **How many node failures can a consensus cluster tolerate?** A cluster of N nodes can tolerate (N-1)/2 crash failures (rounded down). So 3 nodes tolerate 1 failure, 5 nodes tolerate 2, and 7 nodes tolerate 3. Explain why: a majority (quorum) must be available to make progress, and two quorums must overlap.

- **What is the FLP impossibility result and what are its practical implications?** Explain the result (no deterministic async consensus with even one crash failure), then discuss why consensus works in practice: partial synchrony assumptions, randomized timeouts for leader election, and the distinction between safety (never violated) and liveness (may be temporarily delayed).

## Real-World Examples

- **etcd (Raft)**: etcd is a distributed key-value store that uses the Raft consensus algorithm to replicate data across a cluster of nodes. It is the backbone of Kubernetes, storing all cluster state including pod configurations, service definitions, and secrets. etcd's use of Raft ensures that the cluster state is strongly consistent -- any read from the leader reflects all previously committed writes. etcd clusters typically run 3 or 5 nodes, tolerating 1 or 2 failures respectively.

- **Apache ZooKeeper (Zab)**: ZooKeeper uses the Zab (ZooKeeper Atomic Broadcast) protocol, which is similar to Raft in that it uses a leader-based approach with log replication. ZooKeeper provides primitives (znodes, watches, ephemeral nodes) that enable higher-level coordination recipes like distributed locks, leader election, and configuration management. It has been a foundational infrastructure component for systems like Kafka, HBase, and Hadoop.

- **Google Spanner (Paxos)**: Spanner uses Paxos groups to replicate data across data centers, with each Paxos group responsible for a subset of the data (a "split"). Each group runs an independent Paxos instance to agree on the order of writes within its split. Combined with TrueTime for cross-group transaction ordering and two-phase commit for cross-group transactions, Spanner achieves externally consistent (linearizable) transactions across a globally distributed database. This demonstrates how consensus can be used as a building block for higher-level distributed protocols.

## Review questions

**1. Why is overlap alone insufficient?**

A shared voter that forgets its state or accepts incompatible proposals cannot carry earlier decisions forward.

**2. Can the smaller side of a three-two split commit?**

It lacks three votes. It must wait under this fixed majority rule.

## Useful Links

- [Raft Consensus Algorithm (raft.github.io)](https://raft.github.io/)
- [Ongaro & Ousterhout: In Search of an Understandable Consensus Algorithm (Raft Paper)](https://raft.github.io/raft.pdf)
- [Lamport: Paxos Made Simple](https://lamport.azurewebsites.net/pubs/paxos-simple.pdf)
- [Wikipedia: Consensus (computer science)](https://en.wikipedia.org/wiki/Consensus_(computer_science))
- [Martin Kleppmann -- Designing Data-Intensive Applications (Chapter 9)](https://dataintensive.net/)
