# Incident Response

> **TLDR:** Incident response is the structured process of detecting, triaging, mitigating, and learning from production failures, reducing mean time to recovery through clear roles, communication channels, and blameless postmortems.

## Description

- Incident response is the discipline of handling production outages and degradations in a systematic, practiced way.
- When a critical service goes down at 3 AM, the difference between a 10-minute recovery and a 3-hour recovery often comes down to whether the team has an established process, clear roles, and rehearsed procedures. Ad hoc fire-fighting under pressure leads to miscoordination, duplicated effort, and missed communication with stakeholders.
- A well-designed incident response process has distinct phases: detection (alerts fire or customers report issues), triage (assess severity and impact), mitigation (stop the bleeding, even if the root cause is unknown), resolution (fix the underlying problem), and learning (postmortem to prevent recurrence).
- The most critical insight is that mitigation and resolution are separate steps -- rolling back a bad deploy stops the bleeding immediately, even if understanding why the deploy was bad takes hours.
- The human side of incident response matters as much as the technical side. The incident commander role separates decision-making and coordination from hands-on debugging.
- Communication cadences ensure that stakeholders receive timely updates without interrupting the responders. Severity levels create shared language about urgency and set expectations for response time, escalation, and communication breadth.
- Blameless postmortems are the learning engine of incident response. When people fear punishment for honest reporting, they hide information and the organization loses its ability to learn from failures.
- The best postmortem cultures focus on systemic factors -- what conditions made the failure possible? -- rather than individual blame. Action items from postmortems should be tracked and completed, not filed and forgotten.
- The most effective organizations practice incident response regularly through game days and tabletop exercises, building muscle memory so that when a real incident occurs, the process is automatic rather than improvised.

## Types / Categories

- **SEV1 (Critical)**: Full service outage or data loss affecting all users; all-hands response, executive communication, public status page updates.
- **SEV2 (Major)**: Significant degradation affecting a large subset of users or a critical feature; on-call team plus escalation, frequent stakeholder updates.
- **SEV3 (Minor)**: Partial degradation or non-critical feature outage; on-call team handles within normal response time.
- **SEV4 (Low)**: Cosmetic issues or minor bugs with workarounds; tracked as tickets, resolved during normal business hours.

## Key Concepts

- **Incident commander role**: A single person who coordinates the response, delegates tasks, and communicates status -- separating decision-making from debugging. The IC does not debug; they maintain situational awareness, assign workstreams, and ensure communication flows. This separation prevents the most senior engineer from going heads-down on a fix while the rest of the team sits idle.

- **Severity levels**: A shared taxonomy (e.g., SEV1 through SEV4) that determines who is paged, how quickly, and what communication is expected. Consistent severity definitions prevent both under-reaction (treating a major outage casually) and over-reaction (waking the entire team for a minor glitch), and they set clear expectations for response latency.

- **Blameless postmortems**: After resolution, the team documents the timeline, contributing factors, and action items without assigning personal blame, to encourage honest reporting. The postmortem should answer: what happened, why it happened, how it was detected, what was the impact, and what specific actions will prevent recurrence. Tracking action item completion is essential; unfinished postmortem actions are a sign of organizational dysfunction.

- **Runbooks and playbooks**: Pre-written, step-by-step guides for common failure modes that reduce cognitive load under pressure. A good runbook includes symptoms to look for, diagnostic commands to run, mitigation steps, escalation criteria, and communication templates. They turn expert knowledge into institutional knowledge accessible to any on-call engineer.

- **Communication cadence**: Regular status updates to stakeholders at fixed intervals during an incident, using a war room or dedicated channel. Updates should include current impact, what is being tried, estimated time to resolution (if known), and next update time. Predictable communication reduces inbound questions and lets responders focus on the fix.

- **MTTR vs. MTTD**: Mean time to detect and mean time to recover are the two primary speed metrics; improving detection is often higher leverage than improving recovery. If it takes 30 minutes to detect an issue and 10 minutes to fix it, investing in faster alerting has 3x more impact than optimizing the fix procedure. Teams should measure both and invest accordingly.

## Diagram

An incident moves through detection, triage, mitigation, resolution, and learning, with mitigation (stop the bleeding) kept separate from the root-cause fix.

```mermaid
stateDiagram-v2
    [*] --> Detected: alert fires or customer reports
    Detected --> Triaged: on-call acknowledges, sets severity
    Triaged --> Mitigating: IC assigned, war room opened
    Mitigating --> Mitigating: try rollback, failover, flag off
    Mitigating --> Stable: impact stopped
    Stable --> Resolved: root cause fixed
    Resolved --> Postmortem: blameless review
    Postmortem --> [*]: action items tracked
    Triaged --> Escalated: severity raised
    Escalated --> Mitigating
```

## Sample Code

This Python sketch encodes severity policy (who is paged, update cadence) and computes MTTD and MTTR from an incident timeline.

```python
from dataclasses import dataclass
from datetime import datetime, timedelta

@dataclass(frozen=True)
class SevPolicy:
    page: list[str]            # who gets paged
    ack_within: timedelta      # on-call must acknowledge by then
    update_every: timedelta    # stakeholder communication cadence

POLICIES = {
    "SEV1": SevPolicy(["oncall", "incident-commander", "exec"], timedelta(minutes=5), timedelta(minutes=15)),
    "SEV2": SevPolicy(["oncall", "incident-commander"], timedelta(minutes=15), timedelta(minutes=30)),
    "SEV3": SevPolicy(["oncall"], timedelta(hours=1), timedelta(hours=4)),
    "SEV4": SevPolicy([], timedelta(days=1), timedelta(days=1)),
}

def classify(pct_users_affected: float, data_loss: bool) -> str:
    if data_loss or pct_users_affected >= 50:
        return "SEV1"
    if pct_users_affected >= 10:
        return "SEV2"
    return "SEV3" if pct_users_affected > 0 else "SEV4"

@dataclass
class Timeline:
    started: datetime
    detected: datetime
    mitigated: datetime

    def mttd(self) -> timedelta:   # time to detect
        return self.detected - self.started
    def mttr(self) -> timedelta:   # time to recover, measured from detection
        return self.mitigated - self.detected

t = Timeline(datetime(2026, 3, 1, 3, 0), datetime(2026, 3, 1, 3, 30), datetime(2026, 3, 1, 3, 40))
sev = classify(pct_users_affected=60, data_loss=False)
print(sev, POLICIES[sev].page, "MTTD", t.mttd(), "MTTR", t.mttr())
# MTTD (30m) dominates MTTR (10m): faster alerting is the higher-leverage fix
```

## Separate mitigation from recovery

Errors begin at minute zero. An alert fires at seven and traffic shifts at twelve, but delayed orders finish at minute 37. Track user restoration separately from the initial mitigation so the backlog stays visible.

```python
start, detect, mitigate, clear = 0, 7, 12, 37
print(detect - start, mitigate - detect, clear - mitigate)
```

```text
7 5 25
```

## Common Interview Questions

- Walk through how you would handle a SEV1 incident where your primary database goes down during peak traffic.
- How do you balance thoroughness in postmortems with the time cost of conducting them for every incident?
- What is the difference between a runbook and a playbook, and when would you use each?
- How would you design an on-call rotation that avoids burnout while maintaining fast response times?
- Describe how you would measure and improve MTTD across a microservices architecture.

## Real-World Examples

- **Google**: Formalized the incident commander model and blameless postmortem culture through their SRE practice, documented in the SRE Book. Their incident management process is the template that most tech companies now follow.
- **PagerDuty**: Built an entire product around incident response automation and published their comprehensive incident response guide as open documentation, which many organizations adopt directly.
- **Etsy**: Pioneered the "blameless postmortem" approach in the broader industry, emphasizing learning from incidents and sharing postmortems publicly to build a culture of transparency and continuous improvement.

## Review questions

**1. Which interval dominates this incident?**

Clearing the backlog takes 25 minutes, longer than detection and mitigation together.

**2. When should the incident close?**

Verify the user-facing objective, reconcile pending work and assign owners for remaining follow-up actions.

## Useful Links

- [Google SRE Book -- Chapter 14: Managing Incidents](https://sre.google/sre-book/managing-incidents/)
- [Google SRE Book -- Chapter 15: Postmortem Culture](https://sre.google/sre-book/postmortem-culture/)
- [PagerDuty Incident Response Guide](https://response.pagerduty.com/)
- [Atlassian Incident Management Handbook](https://www.atlassian.com/incident-management/handbook)
- [Wikipedia -- Incident management](https://en.wikipedia.org/wiki/Incident_management)
