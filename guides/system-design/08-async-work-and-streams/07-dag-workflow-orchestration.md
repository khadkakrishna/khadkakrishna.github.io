# DAG Workflow Orchestration

> **TLDR:** DAG workflow orchestration manages complex multi-step processes where tasks have dependencies forming a directed acyclic graph, executing them in topological order with parallel execution, retries, and full visibility -- essential for data pipelines, ETL jobs, and business processes.

## Description

- DAG (Directed Acyclic Graph) workflow orchestration manages complex multi-step processes where tasks have dependencies on each other, forming a graph that must be executed in topological order.
- An orchestrator like Apache Airflow, Temporal, Prefect, or AWS Step Functions schedules tasks, manages inter-task data flow, handles retries, and provides visibility into pipeline execution. This pattern is essential for data pipelines, ETL jobs, ML training workflows, and business processes with conditional branching.
- The core abstraction is the DAG itself -- a graph where each node represents a task and each directed edge represents a dependency. The "acyclic" constraint means there are no circular dependencies, guaranteeing a valid topological ordering.
- The orchestrator computes this ordering and uses it to determine which tasks are ready to run at any given time.
- Topological execution starts by identifying all tasks with no upstream dependencies (the "roots") and scheduling them. As each task completes, the orchestrator checks whether any downstream tasks now have all dependencies satisfied.
- Independent tasks can run in parallel, maximizing throughput. This execution model naturally handles fan-out, fan-in, and conditional branching patterns.
- Failure handling is critical. When a task fails, the orchestrator can retry with configurable backoff and max attempts, mark it as failed and skip downstream tasks, or trigger an alternative branch.
- The ability to retry individual tasks without re-running the entire DAG is a key advantage -- if step 7 of a 10-step pipeline fails, you fix the issue and re-run from step 7.
- Backfill distinguishes workflow orchestrators from simple job schedulers. Data pipelines often need to be run retroactively for historical time periods.
- Orchestrators like Airflow support this natively: you specify a date range, and the orchestrator generates DAG runs for each historical interval, respecting dependencies and concurrency limits.

## Types / Categories

- **Declarative DAG definition (Airflow, Dagster)**: Workflows are defined as Python code that constructs a DAG object with explicit task dependencies. The code is parsed to extract the graph structure, which the scheduler then executes.
- **Imperative workflow-as-code (Temporal, Cadence)**: Workflows are defined as regular code functions with blocking calls to activities. The runtime captures and replays the execution history, providing durable execution without explicit DAG construction.
- **State machine orchestration (Step Functions, Argo)**: Workflows are defined as state machines in JSON/YAML with explicit states and transitions. Visual tools and declarative configuration make them accessible to non-programmers.
- **Reactive pipelines (Prefect, Flyte)**: Workflows are defined using decorators and function composition, with the framework inferring dependencies from data flow. More Pythonic and less boilerplate than explicit DAG construction.

## Key Concepts

- **Task dependency graph**: Each workflow is defined as a DAG where nodes are tasks and edges represent dependencies. The orchestrator ensures a task runs only after all its upstream dependencies have completed successfully. The graph structure makes complex workflows explicit and inspectable.

- **Topological execution**: The scheduler traverses the DAG in topological order, launching independent tasks in parallel and serializing dependent ones, maximizing throughput. This is more efficient than sequential execution and safer than ad-hoc parallelism.

- **Idempotent tasks**: Tasks should be designed to be safely re-executed (idempotent), since the orchestrator may retry failed tasks or re-run entire DAG segments during recovery. Idempotency is achieved through techniques like writing to timestamped partitions, using REPLACE/UPSERT operations, or checking for existing output.

- **Task state machine**: Each task transitions through states (pending, queued, running, success, failed, skipped, upstream_failed), with the orchestrator managing transitions and triggering retries. The state machine provides a complete audit trail of every task execution.

- **Backfill and catchup**: Orchestrators support running workflows retroactively for historical time periods (backfill), which is critical for data pipelines that need to reprocess past data. Catchup mode automatically generates runs for any intervals that were missed while the DAG was paused or the scheduler was down.

- **Dynamic DAGs**: Advanced orchestrators support DAGs that are generated at runtime based on configuration, database queries, or upstream task outputs. This enables data-driven workflows where the structure of the pipeline depends on the data being processed.

## Diagram

An ETL DAG fans out into parallel extract tasks, fans in at the transform, and a task failure marks its downstream tasks as upstream_failed.

```mermaid
flowchart LR
    A["extract_orders"] --> D["transform_join"]
    B["extract_customers"] --> D
    C["extract_payments"] --> D
    D --> E["validate_quality"]
    E --> F["load_warehouse"]
    E --> G["refresh_dashboards"]
    F --> H["notify_done"]
    G --> H
    classDef root fill:#e8f1ff,stroke:#2b6cb0
    class A,B,C root
```

## Sample Code

A small topological-order executor that runs ready tasks in parallel, tracks per-task state, and skips downstream tasks when an upstream one fails.

```python
from concurrent.futures import ThreadPoolExecutor, wait, FIRST_COMPLETED

# task -> set of upstream dependencies
DAG = {
    "extract_orders": set(), "extract_customers": set(), "extract_payments": set(),
    "transform": {"extract_orders", "extract_customers", "extract_payments"},
    "validate": {"transform"},
    "load": {"validate"}, "refresh_dashboards": {"validate"},
    "notify": {"load", "refresh_dashboards"},
}

def run_task(name: str) -> None:
    print(f"running {name}")           # replace with real work; must be idempotent

def run_dag(dag, max_workers=4, retries=2):
    state = {t: "pending" for t in dag}
    running = {}                       # future -> task name
    with ThreadPoolExecutor(max_workers) as pool:
        while any(s in ("pending", "running") for s in state.values()):
            for t, deps in dag.items():
                if state[t] != "pending":
                    continue
                if any(state[d] in ("failed", "upstream_failed") for d in deps):
                    state[t] = "upstream_failed"          # skip the whole subtree
                elif all(state[d] == "success" for d in deps):
                    state[t] = "running"                  # all deps done: ready
                    running[pool.submit(_with_retry, t, retries)] = t
            if running:
                done, _ = wait(running, return_when=FIRST_COMPLETED)
                for f in done:
                    state[running.pop(f)] = "failed" if f.exception() else "success"
    return state

def _with_retry(name, retries):
    for attempt in range(retries + 1):
        try:
            return run_task(name)
        except Exception:
            if attempt == retries:
                raise

print(run_dag(DAG))
```

## Compute the earliest publication time

Two transforms depend on ingestion and can run together. Publication waits for both. Traverse tasks in topological order and add each duration to the latest prerequisite finish.

```python
end = {}
tasks = [("read", 2, []), ("a", 8, ["read"]), ("b", 3, ["read"]), ("write", 1, ["a", "b"])]
for name, duration, deps in tasks:
    end[name] = duration + max((end[d] for d in deps), default=0)
print(end)
```

```text
{'read': 2, 'a': 10, 'b': 5, 'write': 11}
```

## Common Interview Questions

- What is a DAG, and why is it the right abstraction for workflow orchestration?
- How does topological execution maximize parallelism in a DAG?
- Compare Airflow and Temporal. What are their strengths and weaknesses?
- How do you handle failures in the middle of a multi-step DAG workflow?
- What is backfill, and why is it important for data pipelines?

## Real-World Examples

- **Airbnb (Apache Airflow)**: Airbnb created Airflow to orchestrate their data pipelines. They run thousands of DAGs daily for ETL, data quality checks, ML model training, and business reporting. Airflow's scheduler manages dependencies, retries, and backfills across hundreds of data sources.
- **Spotify (Luigi + Flyte)**: Spotify initially used Luigi and later adopted Flyte for workflow orchestration, managing pipelines that process billions of music streaming events daily for recommendations, personalization, and royalty calculations.
- **Uber (Cadence/Temporal)**: Uber uses Temporal (evolved from their internal Cadence project) for business-critical workflows including trip management, driver payments, marketing campaigns, and customer support ticket routing. Temporal's durable execution guarantees ensure workflows complete even through infrastructure failures.

## Review questions

**1. Does halving B help this run?**

No. A still finishes last. Optimize the critical path first.

**2. What assumption can invalidate the result?**

A single worker may serialize A and B. Include resource constraints when forecasting wall time.

## Useful Links

- [Apache Airflow Documentation -- Core Concepts (DAGs, Tasks, Operators)](https://airflow.apache.org/docs/apache-airflow/stable/core-concepts/index.html)
- [Temporal -- Workflow as Code](https://docs.temporal.io/workflows)
- [AWS Step Functions -- Developer Guide](https://docs.aws.amazon.com/step-functions/latest/dg/welcome.html)
- [Prefect -- Modern Workflow Orchestration](https://docs.prefect.io/)
- [Designing Data-Intensive Applications -- Batch Processing Workflows (Martin Kleppmann)](https://dataintensive.net/)
