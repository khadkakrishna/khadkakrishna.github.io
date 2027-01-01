# Rule Engine and Trigger Framework

> **TLDR:** A rule engine evaluates business rules against incoming events or data changes and triggers corresponding actions, decoupling business logic from application code so that rules can be modified without code deployments -- enabling rapid iteration by non-engineering teams.

## Description

- A rule engine evaluates business rules against incoming events or data changes and triggers corresponding actions, decoupling business logic from application code.
- This pattern allows non-engineering teams (product managers, operations, compliance officers) to define and modify rules -- such as "if order total exceeds $500, require manual review" -- without code deployments. Trigger frameworks extend this by executing side effects when rules match.
- The fundamental abstraction is the Event-Condition-Action (ECA) model. An event triggers evaluation, the rule engine evaluates conditions against its rule set, and for each matching rule, the engine executes the associated action (send an email, flag for review, call a webhook).
- This model is simple enough to be understood by non-engineers yet powerful enough to express complex business logic when rules can be composed and prioritized.
- Rule definition is a critical design decision. Rules can be expressed as JSON documents, a domain-specific language (DSL), decision tables, or visual flow builders.
- JSON rules are easy to store and version but hard for non-technical users. Decision tables are more accessible. Visual builders provide the best user experience but may limit expressiveness. Whatever the format, rules need version control, validation, testing, and rollback capability.
- The evaluation strategy determines performance characteristics. Forward-chaining (the Rete algorithm) maintains a network of rule conditions and efficiently identifies matching rules when events arrive -- optimal for many rules with frequent events.
- Backward-chaining starts from a desired conclusion and works backward, better for diagnostic scenarios. For simpler systems with fewer rules, straightforward sequential evaluation is often sufficient.
- Hot-reloadable rules are essential because business rules change frequently -- much more frequently than application code. The rule engine must support updating rules without restarting the service.
- This typically involves a rules repository that the engine polls or watches for changes, loading new rule sets atomically. Version control and auditing ensure every rule change is tracked and reversible.

## Types / Categories

- **Production rule systems (Rete-based)**: Sophisticated engines using the Rete algorithm for efficient pattern matching across many rules. Examples: Drools (Java), CLIPS, OPS5. Best for complex rule sets with hundreds or thousands of rules.
- **Event-processing rule engines**: Evaluate rules against real-time event streams. Examples: AWS EventBridge Rules, Esper (complex event processing), Apache Flink CEP. Best for streaming data and time-windowed patterns.
- **Decision table engines**: Rules are expressed as spreadsheet-like tables for easy authoring by business users. Examples: DMN (Decision Model and Notation), custom implementations. Best for structured, tabular business logic.
- **Workflow trigger frameworks**: Rules trigger actions within a workflow context, often with conditional branching. Examples: Zapier, IFTTT, n8n, Azure Logic Apps. Best for integration-centric automation.
- **Embedded rule evaluators**: Lightweight rule evaluation libraries embedded directly in application code. Examples: Easy Rules (Java), json-rules-engine (Node.js), business-rules (Python). Best for simple, code-adjacent rule logic.

## Key Concepts

- **Rule definition**: Rules consist of conditions (predicates on event/data fields) and actions (side effects to execute when conditions match). They can be expressed as JSON, DSL expressions, or decision tables. The choice of representation determines who can author rules and how complex they can be.

- **Evaluation strategy**: Rules can be evaluated on every incoming event (forward-chaining / Rete algorithm) or triggered by queries against the rule set (backward-chaining), depending on the workload pattern. Forward-chaining is efficient when events arrive frequently and rules change infrequently; backward-chaining is better for on-demand evaluation.

- **Rule priority and conflict resolution**: When multiple rules match, the engine needs a strategy for ordering execution: priority-based (highest priority first), specificity-based (most specific rule first), or execute-all with deduplication. Conflict resolution prevents contradictory actions from being executed simultaneously.

- **Hot-reloadable rules**: Business rules change frequently, and the engine should support updating rules without restarting the service. A rules repository with version control, validation, and atomic loading ensures that rule changes are safe and auditable.

- **Event-condition-action (ECA) model**: The standard pattern where an event triggers evaluation, conditions filter matching rules, and actions execute the business response. This three-part model is the foundation of virtually every rule engine design.

- **Audit and explainability**: Every rule evaluation should be logged with the input data, matched rules, and triggered actions for debugging, compliance, and business review. Explainability is critical in regulated industries where decisions must be justified.

## Diagram

In the Event-Condition-Action model, each event is evaluated against the active rule set, matches are ordered by priority, actions execute, and every decision is written to an audit log.

```mermaid
flowchart TD
    EV["Incoming event"] --> ENG["Rule engine"]
    RR[("Rules repository, versioned")] -->|"hot reload, atomic swap"| RS["Active rule set"]
    RS --> ENG
    ENG --> EVAL{"Conditions match?"}
    EVAL -->|"no rules match"| NOOP["No action"]
    EVAL -->|"one or more match"| PRI["Sort by priority and resolve conflicts"]
    PRI --> ACT["Execute actions: email, flag, webhook"]
    ENG --> AUD[("Audit log: input, matched rules, actions")]
    ACT --> AUD
```

## Sample Code

JSON-defined rules evaluated by a tiny Python engine with priority ordering, stop-on-first-match conflict resolution, an atomic rule swap for hot reload, and an audit trail.

```python
import operator, json, threading

OPS = {">": operator.gt, ">=": operator.ge, "<": operator.lt,
       "==": operator.eq, "in": lambda a, b: a in b}

RULES_JSON = """
[
  {"id": "block-high-risk", "priority": 100, "stop": true,
   "when": [["risk_score", ">=", 90]], "then": {"action": "reject"}},
  {"id": "manual-review", "priority": 50, "stop": false,
   "when": [["total", ">", 500], ["country", "in", ["NG", "RU"]]],
   "then": {"action": "flag_for_review"}},
  {"id": "big-order-email", "priority": 10, "stop": false,
   "when": [["total", ">", 500]], "then": {"action": "notify_ops"}}
]
"""

class RuleEngine:
    def __init__(self, rules):
        self._rules = sorted(rules, key=lambda r: -r["priority"])
        self._lock = threading.Lock()
        self.audit = []

    def reload(self, rules):                       # hot reload: build, then swap in one step
        new = sorted(rules, key=lambda r: -r["priority"])
        with self._lock:
            self._rules = new

    def evaluate(self, event: dict) -> list[dict]:
        with self._lock:
            rules = self._rules
        actions, matched = [], []
        for rule in rules:
            if all(OPS[op](event.get(field), val) for field, op, val in rule["when"]):
                matched.append(rule["id"])
                actions.append(rule["then"])
                if rule["stop"]:                   # conflict resolution: highest priority wins
                    break
        self.audit.append({"event": event, "matched": matched, "actions": actions})
        return actions

engine = RuleEngine(json.loads(RULES_JSON))
print(engine.evaluate({"total": 750, "country": "NG", "risk_score": 20}))
```

## Resolve overlapping rules deterministically

A discounted order qualifies for both a regional offer and a loyalty offer. Under a single-winner policy sort by descending priority and a stable ID for ties. Store the policy version for replay.

```python
rules = [(20, "region", True), (20, "loyalty", True), (30, "staff", False)]
matches = [(-p, name) for p, name, ok in rules if ok]
print(min(matches)[1])
```

```text
loyalty
```

## Common Interview Questions

- When should you use a rule engine versus hardcoding business logic in application code?
- Explain the Event-Condition-Action model. How does it work in practice?
- What is the Rete algorithm, and why is it important for rule engines?
- How would you design a system that allows non-engineers to modify business rules without deployments?
- What are the risks of using a rule engine, and how do you mitigate them?

## Real-World Examples

- **AWS EventBridge**: Provides a serverless event bus with rule-based routing. Rules are defined as JSON patterns that match event fields, and matching events are routed to targets (Lambda functions, SQS queues, Step Functions). This is a cloud-native trigger framework used by thousands of AWS customers.
- **Shopify Flow**: A visual rule engine that allows Shopify merchants to create automation workflows without coding. Rules like "when inventory drops below 10 units, send a Slack notification and reorder from supplier" are defined through a drag-and-drop interface.
- **Drools (Red Hat)**: A full-featured business rules management system used in banking, insurance, and healthcare. Banks use Drools to evaluate loan approval rules, fraud detection patterns, and regulatory compliance checks against incoming applications and transactions.

## Review questions

**1. What happens if rule loading order reverses?**

The lexical tie breaker still selects loyalty. Document that choice or reject ambiguous priorities at publication.

**2. What if nothing matches?**

Define an explicit default before taking the minimum of an empty set.

## Useful Links

- [Martin Fowler -- Rules Engine](https://martinfowler.com/bliki/RulesEngine.html)
- [Drools -- Business Rules Management System (Red Hat)](https://www.drools.org/)
- [AWS EventBridge -- Event Rules and Targets](https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-rules.html)
- [Rete Algorithm -- Wikipedia](https://en.wikipedia.org/wiki/Rete_algorithm)
- [Easy Rules -- Lightweight Java Rules Engine](https://github.com/j-easy/easy-rules)
