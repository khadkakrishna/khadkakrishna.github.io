# Ride Matching

> **TLDR:** A ride matching system pairs riders with nearby available drivers in real time, optimizing for low wait times and short pickup distances by combining spatial indexing, ETA estimation, and dispatch algorithms under tight latency constraints.

## Description

- Ride matching is the algorithmic heart of ride-sharing platforms like Uber and Lyft, requiring the system to find the best available driver within seconds of a rider's request.
- "Best" is a multi-dimensional optimization: the driver should be nearby, heading in a compatible direction, have a good rating, and be qualified for the requested ride type.
- The system must process thousands of concurrent ride requests, track millions of driver location updates, and adapt to rapidly changing supply-demand dynamics.
- The spatial indexing layer tracks every active driver's location in a geospatial data structure that supports fast nearest-neighbor queries.
- Drivers send GPS updates every 4-6 seconds, and the index must absorb these high-frequency updates while serving concurrent query requests.
- Common indexing approaches include geohash grids, S2 cells (Google's approach), and H3 hexagons (Uber's approach, where hexagonal cells avoid the neighbor-distance distortion of rectangular grids). The index must be in-memory for sub-10ms query latency.
- The simplest dispatch approach -- assign the nearest available driver -- is suboptimal because it ignores the global picture.
- A batch dispatch algorithm collects ride requests over a short window (1-3 seconds) and solves an assignment problem, finding the matching that minimizes total pickup distance or time. This can reduce average wait times by 10-20% compared to greedy one-by-one dispatch.
- ETA estimation is critical for both the user experience (showing accurate pickup times) and the dispatch algorithm (choosing the driver who will arrive fastest).
- ETAs are predicted using road network routing, real-time traffic conditions, historical travel time patterns, and machine learning models. An inaccurate ETA destroys user trust.
- Supply-demand balancing through surge pricing is the economic layer of ride matching. When demand exceeds supply, prices increase to incentivize more drivers and moderate demand.
- The pricing algorithm must be responsive (reacting within minutes) but stable (avoiding wild price oscillations that confuse users).

**Commonly asked at:** Uber, Lyft, DoorDash

## Key Concepts

- **Spatial indexing for supply**: Tracking driver locations in a geospatial index (geohash grid, S2 cells, H3 hexagons) that supports fast nearest-neighbor queries; the index must handle high-frequency location updates (every few seconds per driver). H3 hexagons provide more uniform distance properties than rectangular grids -- every cell has 6 equidistant neighbors, simplifying nearest-neighbor calculations and surge pricing zone definitions.

- **Dispatch algorithm**: Matching riders to drivers using a scoring function that considers distance, ETA, driver rating, and ride type; can range from simple greedy nearest-driver assignment to batch-optimal matching (Hungarian algorithm, auction-based). The scoring function can be a weighted combination of features, or a machine-learned model trained on historical match outcomes. Batch matching over a 2-second window significantly improves global match quality.

- **ETA estimation**: Predicting the time a driver will take to reach the pickup point, accounting for road network routing, traffic conditions, and historical travel times. ETA accuracy is measured by the median absolute percentage error between predicted and actual pickup times. Machine learning models that incorporate real-time GPS trajectories, time of day, day of week, and weather can achieve single-digit percentage errors.

- **Supply-demand balancing (surge)**: Dynamically adjusting pricing or incentives when demand exceeds supply in an area, signaling drivers to reposition and riders to wait or choose alternatives. Surge pricing is computed per geographic zone (often hexagonal cells) at intervals of a few minutes. The multiplier is based on the ratio of ride requests to available drivers in each zone, smoothed to prevent oscillation.

- **Batching and reassignment**: Collecting ride requests over a short window (e.g., 2 seconds) and solving a batch assignment problem yields globally better matches than greedy one-by-one dispatch. Reassignment also applies when a previously matched driver becomes unavailable (cancellation, accident) -- the system must quickly find an alternative without the rider re-requesting.

- **Driver state machine**: Modeling each driver as a state machine (offline, available, en-route-to-pickup, on-trip) to ensure correct matching and prevent double-dispatch. The state machine enforces invariants -- a driver on a trip cannot be dispatched to another rider, a driver en-route to a pickup can only be reassigned under specific conditions. State transitions must be atomic to prevent race conditions between concurrent dispatch decisions.

## Diagram

The dispatch loop batches ride requests, pulls candidate drivers from the spatial index, scores them with ETAs, and atomically claims the assigned drivers through the driver state machine.

```mermaid
flowchart LR
    R["Rider requests"] --> B["Batch window (2 s)"]
    D["Driver GPS updates (every 4-6 s)"] --> I["In-memory H3 index"]
    B --> C["Candidate lookup (k-ring)"]
    I --> C
    C --> E["ETA service (routing + traffic)"]
    E --> M["Assignment solver (Hungarian)"]
    M --> L{"Claim driver atomically?"}
    L -->|"yes: available to en-route"| N["Notify driver and rider"]
    L -->|"no: already taken"| B
    N --> S["Driver state: on-trip"]
```

## Sample Code

This sketch compares greedy dispatch with batch-optimal assignment of pickup ETAs using the Hungarian algorithm.

```python
import numpy as np
from scipy.optimize import linear_sum_assignment

# eta[i][j] = seconds for driver j to reach rider i (from the ETA service)
eta = np.array([
    [60, 240, 300],   # rider 0
    [90, 100, 400],   # rider 1
    [200, 210, 120],  # rider 2
])

def greedy(eta):
    """One-by-one dispatch: each rider takes the nearest free driver."""
    free = set(range(eta.shape[1]))
    total, pairs = 0, []
    for rider in range(eta.shape[0]):
        driver = min(free, key=lambda d: eta[rider][d])
        free.remove(driver)
        total += eta[rider][driver]
        pairs.append((rider, driver))
    return total, pairs

def batch_optimal(eta):
    """Solve the assignment problem for the whole 2-second batch."""
    rows, cols = linear_sum_assignment(eta)  # minimises total pickup time
    return int(eta[rows, cols].sum()), list(zip(rows.tolist(), cols.tolist()))

g_total, g_pairs = greedy(eta)
b_total, b_pairs = batch_optimal(eta)
print(f"greedy : {g_total}s {g_pairs}")   # rider 0 grabs driver 0 and strands rider 1
print(f"batch  : {b_total}s {b_pairs}")   # globally better total wait
```

## Prevent double assignment in a matching round

Two riders rank the same driver first. Atomically claim both rider and driver before emitting a match. This sequential simulation shows the decision rule and how a fallback offer fills the remaining request.

```python
offers = [("r1", "d1"), ("r2", "d1"), ("r2", "d2")]
assigned = {}
for rider, driver in offers:
    if rider not in assigned and driver not in assigned.values():
        assigned[rider] = driver
print(assigned)
```

```text
{'r1': 'd1', 'r2': 'd2'}
```

## Common Interview Questions

- Design a ride matching system that handles 10,000 concurrent ride requests per second across a city.
- Compare greedy nearest-driver dispatch with batch optimal matching. What are the tradeoffs?
- How would you design the ETA estimation system? What data sources and models would you use?
- How do you prevent double-dispatch when multiple ride requests target the same driver simultaneously?
- Design the surge pricing algorithm. How do you balance responsiveness with stability?

## Real-World Examples

- **Uber**: Developed DISCO (Dispatch Optimization), a globally optimized dispatch system that uses batch matching, dynamic pricing, and H3 spatial indexing to serve millions of rides per day across 70+ countries.
- **Lyft**: Built a matchmaking system that considers not just proximity but also driver heading, predicted demand, and pool ride compatibility (matching multiple riders going in the same direction).
- **DoorDash**: Applies similar dispatch optimization for food delivery, matching customers with restaurants and available dashers while optimizing for total delivery time rather than just pickup distance.

## Review questions

**1. What changes with concurrent matchers?**

Both can see an available driver. Enforce uniqueness for active assignments in a shared transaction.

**2. Why include the offer version in acceptance?**

An expired response must not claim a driver who has since moved to another offer.

## Useful Links

- [Uber Engineering -- DISCO: Dispatching at Scale](https://www.uber.com/blog/engineering-an-efficient-and-reliable-uber-trip/)
- [Uber Engineering -- H3: Hexagonal Hierarchical Spatial Index](https://www.uber.com/blog/h3/)
- [Lyft Engineering -- Matchmaking in Lyft Line](https://eng.lyft.com/matchmaking-in-lyft-line-9c2635fe62c4)
- [DoorDash Engineering -- Optimizing DoorDash's Delivery Dispatch](https://doordash.engineering/)
- [Wikipedia -- Assignment problem](https://en.wikipedia.org/wiki/Assignment_problem)
