# Durability and Replication

> **TLDR:** Durability guarantees that acknowledged data survives hardware failures and outages, and replication is the primary mechanism for achieving it at scale -- the choice between synchronous replication, quorums, and erasure coding directly impacts consistency, availability, latency, and storage cost.

## Description

- Durability is the guarantee that once data has been acknowledged as written, it will not be lost due to hardware failures, software crashes, or even entire data center outages.
- In a distributed system, durability is primarily achieved through replication -- storing multiple copies of data across independent failure domains. The replication strategy directly impacts consistency, availability, latency, and cost.
- The simplest form of replication is synchronous multi-replica writes. When a client writes data, the system stores it on multiple nodes (typically three) before acknowledging success.
- The replicas are placed across independent failure domains -- different disks, racks, availability zones, or regions -- so that correlated failures do not destroy all copies simultaneously. Amazon S3 replicates objects across at least three AZs, which is how it achieves 11 nines of durability.
- The tradeoff between synchronous and asynchronous replication is fundamental. Synchronous replication waits for all (or a quorum of) replicas to confirm before acknowledging, providing the strongest durability but adding latency.
- Asynchronous replication acknowledges after only the primary replica confirms, providing lower latency but risking data loss if the primary fails before replicas catch up. Most production systems use some form of quorum -- write to W of N replicas.
- Erasure coding is an alternative to full replication that provides comparable durability at lower storage overhead. Instead of storing three complete copies (3x overhead), erasure coding splits data into k data fragments and generates m parity fragments using algorithms like Reed-Solomon.
- Any k of the (k+m) fragments can reconstruct the original data. For example, a (10, 4) scheme stores 14 fragments with only 1.4x storage overhead compared to 3x for triple replication. The tradeoff is higher CPU cost and slower reconstruction after failures.
- Durability quantification helps reason about these tradeoffs concretely. S3's 11 nines of durability means an expected loss of one object per 10 million objects stored for 10,000 years.
- With three replicas across independent failure domains and an annual failure rate of 2%, the probability of losing all three copies simultaneously drops to roughly 8 * 10^-6 per year. Add background scrubbing, automatic re-replication, and erasure coding for cold data, and you approach S3's 11 nines.

## Types / Categories

- **Synchronous replication**: All replicas must confirm before the write is acknowledged. Provides the strongest durability guarantee but adds latency. Used by S3 for object storage, Raft/Paxos for consensus.
- **Asynchronous replication**: The write is acknowledged after the primary confirms; replicas are updated in the background. Lower latency but risks data loss during primary failure. Used by MySQL async replication, Redis replication.
- **Quorum-based replication**: Write to W of N replicas; read from R replicas; W + R > N ensures overlap. Tunable tradeoff between latency and consistency. Used by DynamoDB, Cassandra, Riak.
- **Erasure coding**: Data is split into fragments with parity for reconstruction. Lower storage overhead (1.3-1.5x vs 3x) but higher CPU cost and slower recovery. Used for cold/warm data in S3, Azure, HDFS erasure coding.
- **Multi-region replication**: Data is replicated across geographic regions for disaster recovery. Adds significant latency due to inter-region network distance. Used by CockroachDB multi-region, S3 Cross-Region Replication, Spanner.

## Key Concepts

- **Replication factor**: The number of copies of each data unit (typically 3 in production systems). Higher replication factors increase durability and read availability but multiply storage costs. A replication factor of 3 across independent failure domains is the industry standard for most production workloads.

- **Synchronous vs. asynchronous replication**: Synchronous replication waits for all replicas before acknowledging a write (strong durability, higher latency). Asynchronous replication acknowledges after the primary write (lower latency, risk of data loss if the primary fails before replicas catch up). The choice depends on the durability requirements and latency SLOs of the workload.

- **Failure domains**: Replicas are placed across independent failure domains (different disks, racks, availability zones, or regions) to ensure that correlated failures do not destroy all copies simultaneously. The failure domain strategy determines the scope of outage the system can survive without data loss.

- **Erasure coding**: An alternative to full replication that splits data into fragments with parity blocks (e.g., Reed-Solomon coding), providing comparable durability at lower storage overhead (typically 1.3-1.5x vs 3x). The tradeoff is higher CPU cost for encoding/decoding and slower reconstruction after node failures.

- **Quorum writes and reads**: Write to W of N replicas and read from R replicas where W + R > N, ensuring at least one read replica has the latest write. This provides tunable consistency: W=1 is fast but risky, W=N is slow but safest, W=majority balances both.

- **Durability quantification**: S3's 11 nines of durability (99.999999999%) means an expected loss of one object per 10 million objects stored for 10,000 years. This level of durability is achieved through multi-AZ replication, continuous integrity checking (scrubbing), automatic re-replication on failure detection, and erasure coding for cold data.

## Diagram

A quorum write succeeds once W of N replicas in separate failure domains acknowledge, so reads of R replicas with R plus W greater than N always see the latest value.

```mermaid
sequenceDiagram
    participant C as Client
    participant Co as Coordinator
    participant A as Replica A in zone 1
    participant B as Replica B in zone 2
    participant D as Replica D in zone 3
    C->>Co: PUT key=v2
    par replicate to all N=3
        Co->>A: write v2
        Co->>B: write v2
        Co->>D: write v2
    end
    A-->>Co: ack
    B-->>Co: ack
    Co-->>C: success (W=2 reached)
    D--xCo: timeout (zone outage)
    Note over Co,D: Hinted handoff or repair brings D up to date later
```

## Sample Code

This script compares the storage overhead and availability of 3x replication, quorum settings, and Reed-Solomon erasure coding.

```python
from math import comb

def replication_overhead(copies): return float(copies)
def erasure_overhead(k, m): return (k + m) / k   # k data + m parity shards

def survives(n, tolerated_failures): return f"survives {tolerated_failures} of {n} lost"

def quorum_ok(n, w, r):
    # Strong consistency requires read and write quorums to overlap
    return r + w > n

def availability(n, needed, p_up):
    """Probability that at least `needed` of n independent nodes are up."""
    return sum(comb(n, i) * p_up**i * (1 - p_up)**(n - i) for i in range(needed, n + 1))

print("3x replication  overhead:", replication_overhead(3), survives(3, 2))
print("RS(10,4)        overhead:", erasure_overhead(10, 4), survives(14, 4))

for n, w, r in [(3, 2, 2), (3, 1, 1), (5, 3, 3)]:
    print(f"N={n} W={w} R={r} strongly consistent: {quorum_ok(n, w, r)}  "
          f"write availability @99% nodes: {availability(n, w, 0.99):.6f}")

# Durability of an erasure-coded object: it is lost only if more than m shards fail
# before repair. With 1% annual shard loss and no repair, this is a pessimistic bound.
k, m, p = 10, 4, 0.01
loss = sum(comb(k + m, i) * p**i * (1 - p)**(k + m - i) for i in range(m + 1, k + m + 1))
print(f"RS(10,4) annual loss probability (no repair): {loss:.2e}")
```

## Count independent failure domains

Three replicas on three machines may share a single power domain. Remove one zone at a time and measure the worst number of survivors. This tests placement against one modeled failure only.

```python
for zones in ["AAA", "AAB", "ABC"]:
    print(zones, min(sum(z != lost for z in zones) for lost in set(zones)))
```

```text
AAA 0
AAB 1
ABC 2
```

## Common Interview Questions

- How does replication provide durability, and what is the role of failure domains?
- Compare synchronous and asynchronous replication. When would you choose each?
- What is erasure coding, and when would you use it instead of full replication?
- Explain quorum-based replication and how W, R, and N relate to consistency and availability.
- How does S3 achieve 11 nines of durability?

## Real-World Examples

- **Amazon S3**: Achieves 11 nines of durability through synchronous replication across at least three Availability Zones, continuous background scrubbing, automatic re-replication when disk or node failures are detected, and erasure coding for Glacier/cold storage to reduce costs.
- **Google Spanner**: Uses synchronous Paxos replication across data centers (typically 5 replicas) for both durability and linearizable consistency. Spanner's TrueTime API enables it to provide global consistency with multi-region replication, at the cost of higher write latency.
- **Apache Kafka**: Uses in-sync replica (ISR) based replication. Producers can choose acknowledgment levels: acks=0 (no durability), acks=1 (leader only), acks=all (all ISR members). The ISR mechanism provides strong durability when acks=all while automatically handling slow or failed replicas.

## Review questions

**1. Which placement retains a majority after any one zone loss?**

Only ABC always keeps two of three replicas.

**2. Why still maintain backups?**

A mistaken deletion can propagate to every healthy copy. Recovery requires an independent historical version.

## Useful Links

- [Designing Data-Intensive Applications -- Replication (Martin Kleppmann)](https://dataintensive.net/)
- [Amazon S3 -- Data Durability and Infrastructure](https://docs.aws.amazon.com/AmazonS3/latest/userguide/DataDurability.html)
- [Erasure Coding -- Wikipedia](https://en.wikipedia.org/wiki/Erasure_code)
- [Windows Azure Storage -- Intra-stamp and Inter-stamp Replication (SOSP 2011)](https://sigops.org/s/conferences/sosp/2011/current/2011-Cascais/printable/11-calder.pdf)
- [Google Colossus -- Successor to GFS (various talks)](https://cloud.google.com/blog/products/storage-data-transfer/a-peek-behind-colossus-googles-file-system)
