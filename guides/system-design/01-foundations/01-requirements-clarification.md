# Requirements Clarification

> **TLDR:** Requirements clarification is the disciplined process of asking the right questions to scope a system design problem, turning vague goals into precise, testable statements before any technical decisions are made.

## Description

- Requirements clarification is the first and most critical step in system design -- before drawing a single box, an engineer must deeply understand what the system needs to do, who will use it, and under what constraints it must operate
- Skipping this step is the most common reason for over-engineering, building the wrong system, or missing critical edge cases that surface only in production
- The process begins by identifying core use cases and user personas, since a social media feed has very different requirements depending on whether the primary user is a casual reader, a content creator, or an advertiser
- Each persona brings different access patterns, latency expectations, and feature needs -- mapping these early helps engineers prioritize what matters and defer what does not
- Scope boundaries are equally important: explicit boundaries distinguish what is in the current design from what is a future consideration, preventing the design from sprawling into areas that dilute focus
- A good practice is to write down the scope as a bulleted list and get explicit agreement before proceeding
- Constraints and assumptions ground the design in reality -- these include expected user counts, traffic volume, budget, team size, regulatory requirements, and existing infrastructure
- An assumption like "we expect 10 million daily active users within two years" fundamentally changes the architecture compared to "we expect 10,000 users"
- Making assumptions explicit allows reviewers to challenge them and ensures the design is built on a shared foundation
- Prioritization ranks requirements so that tradeoffs can be made deliberately rather than accidentally
- When latency and cost conflict, or when consistency and availability are in tension, having a clear priority order gives the engineer a decision framework
- The output of requirements clarification is not a document for its own sake but the foundation that every subsequent design decision rests upon

## Types / Categories

- **Functional requirements** define what the system must do: features, use cases, user stories, and expected behaviors.
- **Non-functional requirements** define how the system should behave: performance targets, availability, security, and maintainability.
- **Constraints** capture hard limitations that cannot be changed: budget, compliance regulations, team expertise, and existing technology commitments.
- **Assumptions** are educated guesses about the operating environment that must be stated explicitly so they can be validated or challenged.
- **Out-of-scope items** are features or capabilities explicitly deferred to prevent scope creep and keep the design focused.

## Key Concepts

- **Functional requirements** define what the system must do, including features, use cases, and user stories. They are the starting point for any design and should be expressed in terms that are testable and unambiguous. For example, "users can upload photos" is clearer than "the system supports media."

- **Scope boundaries** set explicit limits on what is and is not part of the current design. Without them, a system design discussion can expand indefinitely. Stating "push notifications are out of scope for this phase" prevents wasted effort and communicates priorities to stakeholders.

- **User personas and access patterns** describe who will use the system and how they interact with it. A read-heavy consumer and a write-heavy data pipeline operator have fundamentally different needs. Identifying personas early drives decisions about caching, indexing, and API shape.

- **Constraints and assumptions** capture known limitations such as budget, timeline, team size, and existing infrastructure. They also include educated guesses like expected traffic growth. Making these explicit prevents building on unstated foundations that later prove wrong.

- **Prioritization** ranks requirements by importance so tradeoffs can be made deliberately. MoSCoW (Must have, Should have, Could have, Won't have) is one common framework. Without prioritization, every feature feels equally important and the design tries to optimize for everything at once.

- **Ambiguity resolution** turns vague stakeholder language into precise, testable statements. When a product manager says "the system should be fast," clarification converts that into "p99 latency under 200ms for the feed endpoint." This precision prevents misalignment between expectations and delivery.

## Diagram

Requirements clarification moves from a vague prompt through scoping and prioritization to a signed-off, testable requirement set.

```mermaid
flowchart TD
    A["Vague prompt: 'Design a feed'"] --> B["Identify personas and use cases"]
    B --> C["Draw scope boundaries"]
    C --> D["State constraints and assumptions"]
    D --> E["Convert vague words to numbers"]
    E --> F["Prioritize with MoSCoW"]
    F --> G{"Stakeholders agree?"}
    G -- "No" --> B
    G -- "Yes" --> H["Signed-off requirements"]
    H --> I["Functional requirements"]
    H --> J["Non-functional targets"]
    H --> K["Out-of-scope list"]
```

## Sample Code

A small linter that flags vague non-functional wording and checks that every requirement has a priority and a measurable target.

```python
import re
from dataclasses import dataclass

VAGUE = re.compile(r"\b(fast|scalable|reliable|secure|real[- ]?time|low latency)\b", re.I)
MEASURABLE = re.compile(r"\d")  # crude check: a number must appear in the statement

@dataclass
class Requirement:
    id: str
    text: str
    kind: str       # "functional" | "non-functional" | "constraint"
    priority: str   # MoSCoW: "must" | "should" | "could" | "wont"

def lint(reqs: list[Requirement]) -> list[str]:
    problems = []
    for r in reqs:
        if r.priority not in {"must", "should", "could", "wont"}:
            problems.append(f"{r.id}: unknown priority '{r.priority}'")
        # Non-functional requirements must be quantified to be testable
        if r.kind == "non-functional" and not MEASURABLE.search(r.text):
            problems.append(f"{r.id}: not measurable -> '{r.text}'")
        elif VAGUE.search(r.text) and not MEASURABLE.search(r.text):
            problems.append(f"{r.id}: vague wording -> '{r.text}'")
    return problems

reqs = [
    Requirement("F1", "Users can shorten a URL", "functional", "must"),
    Requirement("N1", "The redirect should be fast", "non-functional", "must"),
    Requirement("N2", "p99 redirect latency under 100 ms at 5,000 RPS", "non-functional", "must"),
    Requirement("O1", "Link analytics dashboard", "functional", "wont"),
]

for p in lint(reqs):
    print(p)   # -> N1: not measurable -> 'The redirect should be fast'
```

## Turn “fast” into a test

A feed must render within 200 ms on at least 95% of attempts. Counting only successes rewards dropping slow requests. Include timeouts in the denominator unless the contract explicitly excludes them.

```python
times = [150] * 94 + [300] + [None] * 5
good = sum(t is not None and t <= 200 for t in times)
print(good / len(times) >= 0.95)
```

```text
False
```

## Common Interview Questions

- How would you approach a system design problem where the requirements are intentionally vague?
- What questions would you ask before designing a URL shortener, and why does each question matter?
- How do you decide what is in scope versus out of scope for a system design interview?
- How do functional and non-functional requirements influence your choice of architecture?
- Describe a time when unclear requirements led to a design or implementation mistake, and what you learned from it.

## Real-World Examples

- **Twitter/X redesigning their timeline:** When Twitter moved from a purely chronological feed to an algorithmic one, the requirements clarification phase had to reconcile the needs of casual readers (who wanted relevance) with power users (who wanted recency), leading to a toggle feature.
- **Stripe's API design:** Stripe is famous for its developer-friendly APIs. This quality stems directly from rigorous requirements clarification that centered developer experience as a first-class requirement alongside correctness and security.
- **Amazon's two-pizza team principle:** Amazon's organizational structure forces requirements clarification at the team level, where each small team must clearly define what their service does, what it does not do, and what contracts it exposes to other teams.

## Review questions

**1. Would excluding timeouts change the decision?**

Yes. 94 of 95 completed attempts pass, but only 94 of 100 users got timely results.

**2. What remains ambiguous?**

Specify device class, load, measurement window and whether timing ends at server response or visible render.

## Useful Links

- [IEEE 830 — Recommended Practice for Software Requirements Specifications](https://en.wikipedia.org/wiki/Software_requirements_specification)
- [Martin Fowler — Requirements Engineering](https://martinfowler.com/articles/requirements-engineering.html)
- [Google SRE Book — Embracing Risk (Chapter 3)](https://sre.google/sre-book/embracing-risk/)
- [The System Design Primer — System Design Interview](https://github.com/donnemartin/system-design-primer#system-design-interview-questions-with-solutions)
