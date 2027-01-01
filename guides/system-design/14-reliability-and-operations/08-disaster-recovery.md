# Disaster Recovery

> **TLDR:** Disaster recovery is the set of policies, tools, and procedures that enable the restoration of critical systems after catastrophic events, defining acceptable RPO and RTO for each service tier and establishing failover mechanisms to meet those targets.

## Description

- Disaster recovery (DR) planning addresses what happens when an entire data center, region, or cloud provider becomes unavailable.
- While individual server failures are handled by redundancy and auto-scaling, disasters -- data center fires, regional power outages, submarine cable cuts, ransomware attacks -- require a fundamentally different level of preparation.
- DR planning ensures that critical services can be restored in a different location within an acceptable time frame.
- The foundation of DR planning is tiering: not every service needs the same level of protection.
- A payment processing service might require sub-minute failover (active-active across regions), while an internal reporting tool might tolerate hours of downtime.
- Classifying services into tiers (e.g., Tier 1 through Tier 4) and defining RPO/RTO targets for each tier focuses investment where it matters most and avoids the prohibitive cost of providing the highest level of protection to everything.
- Active-passive and active-active are the two fundamental DR architectures.
- In active-passive, a standby environment sits idle until failover is triggered, at which point it takes over. This is simpler and cheaper but means the standby may have stale data and untested readiness.
- Active-active serves traffic from multiple regions simultaneously, so "failover" is simply removing one region from the load balancer. It is more expensive and operationally complex but provides faster recovery and higher confidence because the standby is always warm.
- DR drills (also called game days) are where theory meets reality.
- Organizations that plan DR but never test it often discover during a real disaster that runbooks are outdated, DNS TTLs are too long, credentials have rotated, or the standby environment has drifted from production.
- Regular drills -- ideally conducted in production -- validate that failover procedures work, that staff know their roles, and that recovery targets are actually achievable.
- Chaos engineering extends DR testing from planned drills to continuous validation.
- By intentionally injecting failures (killing processes, dropping network packets, simulating cloud region outages) during normal operations, teams discover weaknesses proactively rather than reactively during real disasters.

## Types / Categories

- **Active-Passive (Warm Standby)**: A standby environment receives replicated data but does not serve traffic until failover; recovery time depends on promotion and traffic switching.
- **Active-Active (Multi-Region)**: Multiple regions serve traffic simultaneously; failure of one region is handled by routing traffic to the remaining regions with minimal interruption.
- **Pilot Light**: A minimal version of the environment runs in the DR region (just databases and core services), with the full environment provisioned on demand during failover.
- **Backup and Restore**: The simplest DR strategy -- backups are stored offsite and restored to new infrastructure during a disaster; highest RPO/RTO but lowest cost.
- **Multi-Cloud**: Critical services are deployed across multiple cloud providers to protect against a single provider-level outage.

## Key Concepts

- **Active-passive vs. active-active**: Active-passive keeps a standby replica that is promoted during failover; active-active serves traffic from multiple regions simultaneously, reducing failover time but increasing complexity. Active-active also provides better performance (users hit the nearest region) and higher confidence (the standby is constantly validated by real traffic), but requires solving data consistency across regions.

- **RPO / RTO tiering**: Not every service needs zero-downtime failover. Classifying services into tiers (e.g., Tier 1 = minutes, Tier 3 = hours) focuses investment where it matters most. Tier classification should be a business decision informed by engineering input -- the cost of downtime for each service, the cost of the DR architecture to support it, and the regulatory requirements that apply.

- **Failover automation**: Automated health checks and DNS or load-balancer switchover reduce human reaction time; manual failover is a backup when automation misbehaves. Automated failover must be carefully designed to avoid false positives (triggering failover due to a transient monitoring issue) and split-brain scenarios (both regions believing they are primary).

- **DR drills (game days)**: Regularly simulating failures in production or staging to validate that runbooks work, that staff know their roles, and that recovery targets are met. Drills should be conducted at least quarterly for Tier 1 services. The results should be documented with the same rigor as a postmortem, including any discovered gaps and action items.

- **Data replication strategies**: Synchronous replication minimizes data loss but adds latency; asynchronous replication is faster but may lose recent writes during failover. The choice depends on the service's RPO requirement and tolerance for write latency. Some systems use semi-synchronous replication as a compromise -- synchronous to at least one replica, asynchronous to others.

- **Chaos engineering**: Intentionally injecting failures (network partitions, node kills, clock skew) to discover weaknesses before real disasters expose them. Chaos engineering makes DR testing continuous rather than periodic, building confidence that the system handles failures gracefully under real-world conditions.

## Diagram

In an active-passive setup the standby region receives replicated data, and a failover controller promotes it and shifts DNS only after repeated failed health checks.

```mermaid
flowchart TD
    U["Users"] --> DNS["DNS / global load balancer"]
    DNS -->|"primary (health-checked)"| A["Region A: active"]
    DNS -.->|"on failover"| B["Region B: standby"]
    A --> DBA[("Primary DB")]
    DBA ==>|"async replication (RPO = lag)"| DBB[("Replica DB")]
    B --> DBB
    HC["Failover controller"] -->|"probe every 10s"| A
    HC -->|"3 consecutive failures"| DEC{"Fence old primary, then promote?"}
    DEC -->|"yes"| PR["Promote replica, bump epoch"]
    PR --> DNS
    DEC -->|"no (quorum disagrees)"| WAIT["Keep watching, alert human"]
```

## Sample Code

This Python failover controller requires consecutive probe failures, fences the old primary, and uses an epoch to prevent split-brain.

```python
import time
from dataclasses import dataclass

@dataclass
class Region:
    name: str
    healthy: callable   # returns bool

class FailoverController:
    FAILS_TO_TRIGGER = 3          # avoid failing over on one blip
    PROBE_INTERVAL = 10           # seconds

    def __init__(self, primary: Region, standby: Region, dns, db, lock):
        self.primary, self.standby = primary, standby
        self.dns, self.db, self.lock = dns, db, lock
        self.fails = 0

    def run_once(self):
        if self.primary.healthy():
            self.fails = 0
            return
        self.fails += 1
        if self.fails >= self.FAILS_TO_TRIGGER:
            self.failover()

    def failover(self):
        # Consensus lock (etcd/Consul) ensures only one controller acts; epoch is a fencing token
        epoch = self.lock.acquire_next_epoch()
        self.db.fence(self.primary.name, epoch)          # old primary rejects writes at lower epochs
        lag = self.db.replication_lag_seconds(self.standby.name)
        print(f"promoting {self.standby.name}; expected data loss up to {lag}s (RPO)")
        self.db.promote(self.standby.name, epoch)
        self.dns.point_to(self.standby.name, ttl=30)     # short TTL, or failover is slow
        self.primary, self.standby = self.standby, self.primary
        self.fails = 0

    def loop(self):
        while True:
            self.run_once()
            time.sleep(self.PROBE_INTERVAL)
```

## Compose a recovery timeline

Detection takes four minutes. Compute startup and data restoration can then run in parallel. Verification and traffic switching follow both branches. Compare the critical path with a 30-minute recovery objective.

```python
detect, boot, restore, verify, switch = 4, 8, 17, 6, 5
elapsed = detect + max(boot, restore) + verify + switch
print(elapsed, 30 - elapsed)
```

```text
32 -2
```

## Common Interview Questions

- How would you design a disaster recovery strategy for a payment processing system that cannot lose any transactions?
- What is the difference between active-passive and active-active DR? What are the cost and complexity tradeoffs?
- How do you test disaster recovery procedures without impacting production users?
- Describe the split-brain problem in DR failover. How do you prevent it?
- How would you handle a disaster recovery scenario where the primary region's data is corrupted (e.g., by ransomware) rather than simply unavailable?

## Real-World Examples

- **Netflix**: Pioneered chaos engineering with the Simian Army (Chaos Monkey, Chaos Kong), regularly simulating region-level failures in production to validate their active-active multi-region architecture.
- **AWS**: Provides detailed DR architecture patterns (backup-restore, pilot light, warm standby, multi-site active-active) in their Well-Architected Framework, with reference implementations for each tier.
- **Cloudflare**: Operates an active-active architecture across hundreds of data centers globally, using Anycast routing so that the failure of any data center is automatically handled by traffic shifting to the nearest healthy one.

## Review questions

**1. How far does the plan miss?**

It takes 32 minutes. Shortening the eight-minute boot alone cannot close the gap.

**2. Does meeting this objective bound data loss?**

No. Verify the latest recoverable write separately against the recovery point objective.

## Useful Links

- [Google SRE Book -- Chapter 26: Data Integrity](https://sre.google/sre-book/data-integrity/)
- [AWS Disaster Recovery Whitepaper](https://docs.aws.amazon.com/whitepapers/latest/disaster-recovery-workloads-on-aws/disaster-recovery-workloads-on-aws.html)
- [Netflix -- Chaos Engineering and the Simian Army](https://netflixtechblog.com/the-netflix-simian-army-16e57fbab116)
- [Wikipedia -- Disaster recovery](https://en.wikipedia.org/wiki/Disaster_recovery)
- [Principles of Chaos Engineering](https://principlesofchaos.org/)
