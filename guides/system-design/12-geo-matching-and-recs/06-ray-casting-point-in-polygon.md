# Ray Casting Point in Polygon

> **TLDR:** The ray casting algorithm determines whether a point lies inside a polygon by casting a ray from the point to infinity and counting edge crossings -- an odd count means inside, even means outside -- and is the most widely used point-in-polygon method in geofencing, GIS, and game engines.

## Description

- The ray casting algorithm, also known as the even-odd rule or crossing number algorithm, is the most widely used method for solving the point-in-polygon (PIP) problem: given a 2D point and a polygon, determine whether the point lies inside or outside the polygon.
- It is conceptually simple, mathematically elegant, and works correctly for both convex and concave (non-convex) polygons, including polygons with holes when the even-odd fill rule is applied.
- The algorithm works by casting a ray from the test point in any fixed direction (by convention, along the positive x-axis toward infinity) and counting the number of times this ray crosses the edges of the polygon. An odd number of crossings means inside; an even number means outside.
- The intuition is straightforward: starting from outside the polygon (at infinity), each edge crossing toggles between outside and inside.
- The implementation iterates through each edge of the polygon (each pair of consecutive vertices) and tests whether the horizontal ray from the test point crosses that edge.
- The test for a single edge involves two checks: whether the test point's y-coordinate falls between the y-coordinates of the edge's two endpoints, and whether the x-coordinate of the intersection point between the ray and the edge's line is to the right of the test point. If both conditions are met, the crossing count is incremented.
- Edge cases require careful handling. When the ray passes exactly through a vertex of the polygon, it could be counted as crossing two edges or zero edges, depending on the geometry.
- The standard resolution is to treat the lower endpoint of each edge as inclusive and the upper endpoint as exclusive, ensuring that a ray passing through a vertex is counted exactly once. Rays collinear with an edge are handled by the same convention.
- The time complexity of ray casting is O(n) per query, where n is the number of edges in the polygon. For simple geofences with tens of vertices, this is trivially fast.
- For complex polygons with thousands or tens of thousands of vertices (like detailed coastlines or administrative boundaries), the O(n) cost can become significant when evaluating millions of PIP tests per second.
- In such cases, the polygon can be preprocessed: decomposed into a grid of cells, each labeled as fully inside, fully outside, or boundary. Only points falling in boundary cells need the full ray casting test, reducing the amortized cost dramatically.

## When to Use / When to Avoid

- **Use** when you need to test whether a point is inside an arbitrary polygon (convex or concave), and the polygon has a manageable number of vertices (up to a few thousand).
- **Use** when you need a simple, well-understood algorithm that is easy to implement correctly and debug -- ray casting has fewer edge cases than winding number and is simpler than triangulation-based methods.
- **Use** for geofencing, map rendering hit-testing, collision detection in 2D game engines, and GIS containment queries.
- **Avoid** when the polygon is known to be convex -- convex-only methods (cross-product tests) are faster with O(log n) preprocessing.
- **Avoid** when you need to distinguish between different winding orders or fill rules (e.g., self-intersecting polygons with complex fill) -- the winding number algorithm handles these cases more robustly.
- **Avoid** for extremely complex polygons (100K+ vertices) at high query rates without preprocessing -- the O(n) per-query cost becomes a bottleneck, and grid-based or R-tree-assisted approaches should be used instead.

## Key Concepts

- **Algorithm** -- for each edge of the polygon, check whether a horizontal ray from the point to +infinity crosses that edge; count the crossings; odd = inside, even = outside. The implementation typically involves 5-10 lines of code, making it one of the most concise geometric algorithms in practical use.
- **Edge case handling** -- rays that pass exactly through a vertex, or are collinear with an edge, require careful tie-breaking (typically handled by treating the lower endpoint as exclusive). The standard approach of making one endpoint inclusive and the other exclusive guarantees that every vertex is counted exactly the right number of times, regardless of the ray direction.
- **Time complexity** -- O(n) per query for an n-vertex polygon; for complex polygons with thousands of vertices, preprocess with a spatial index or decompose into simpler shapes. Grid-based preprocessing can reduce the amortized cost to O(1) for most queries, with the full O(n) test only needed for points near polygon edges.
- **Works for non-convex polygons** -- unlike some convex-only methods, ray casting correctly handles concave polygons, polygons with holes (when using the even-odd fill rule), and self-intersecting boundaries. This generality is why it is the default PIP algorithm in most geospatial libraries.
- **Winding number alternative** -- the winding number algorithm is more robust for edge cases and can distinguish between different fill rules, but is slightly more complex to implement. The winding number counts how many times the polygon winds around the point; a nonzero winding number means inside. It handles self-intersecting polygons differently from ray casting (nonzero fill rule vs. even-odd fill rule).
- **Practical use** -- ray casting is used in geofencing, map rendering, GIS tools (Shapely, Turf.js, PostGIS's ST_Contains), and game engines for collision detection. Most developers never implement it directly -- they use a library function -- but understanding the algorithm is essential for debugging edge cases and for system design interviews.
- **Preprocessing for performance** -- for high-throughput PIP testing against complex polygons, the polygon can be rasterized onto a grid where each cell is classified as inside, outside, or boundary. Points in inside/outside cells get an O(1) answer; only boundary cells require the full ray casting pass, dramatically reducing average query time.

## Diagram

For each polygon edge the algorithm checks whether it straddles the ray's height and lies to the right of the point, toggling an inside flag on every crossing.

```mermaid
flowchart TD
    S["Start: inside = false"] --> NEXT{"More edges?"}
    NEXT -- no --> RES["Return inside (odd crossings = inside)"]
    NEXT -- yes --> E["Take edge (xi, yi) to (xj, yj)"]
    E --> C1{"Edge straddles y? (yi > y) != (yj > y)"}
    C1 -- no --> NEXT
    C1 -- yes --> X["Compute x where edge meets the ray's y"]
    X --> C2{"Point x < crossing x?"}
    C2 -- no --> NEXT
    C2 -- yes --> T["Toggle inside"]
    T --> NEXT
```

## Sample Code

A self-contained even-odd ray casting implementation, tested against a concave polygon where convex-only methods fail.

```python
def point_in_polygon(x, y, polygon):
    """polygon: list of (x, y) vertices; edges wrap from the last vertex to the first."""
    inside = False
    j = len(polygon) - 1
    for i in range(len(polygon)):
        xi, yi = polygon[i]
        xj, yj = polygon[j]
        # Half-open test: one endpoint strictly above y, the other not.
        # This tie-break counts a ray through a vertex exactly once and
        # skips horizontal edges (they never satisfy the inequality).
        if (yi > y) != (yj > y):
            x_cross = xi + (y - yi) * (xj - xi) / (yj - yi)
            if x < x_cross:      # crossing lies on the +x ray from the point
                inside = not inside
        j = i
    return inside

# Concave "L" shape
L = [(0, 0), (4, 0), (4, 2), (2, 2), (2, 4), (0, 4)]

assert point_in_polygon(1, 1, L)          # inside the base
assert point_in_polygon(1, 3, L)          # inside the vertical arm
assert not point_in_polygon(3, 3, L)      # in the notch: inside the bounding box only
assert not point_in_polygon(5, 1, L)      # outside entirely
assert point_in_polygon(1, 2, L)          # ray at y=2 passes through vertices; tie-break stays correct
print("all ray casting checks passed")
```

## Count a shared vertex once

A horizontal ray can hit a vertex belonging to two adjacent edges. A half-open test includes the lower endpoint and excludes the upper. For this diamond the ray points right from the center and crosses exactly one edge.

```python
poly = [(0, 2), (2, 0), (4, 2), (2, 4)]
x, y = 2, 2
hits = 0
for (a, b), (c, d) in zip(poly, poly[1:] + poly[:1]):
    if (b > y) != (d > y):
        hits += a + (y - b) * (c - a) / (d - b) > x
print(hits, hits % 2 == 1)
```

```text
1 True
```

## Common Interview Questions

- Explain how the ray casting algorithm works and why an odd number of edge crossings means the point is inside the polygon.
- How does ray casting handle concave polygons and polygons with holes?
- What edge cases can cause incorrect results in a naive ray casting implementation, and how do you fix them?
- Compare ray casting with the winding number algorithm -- when would you choose one over the other?
- How would you optimize point-in-polygon testing for a geofencing system that must evaluate millions of GPS points per second against complex polygon boundaries?

## Real-World Examples

- **PostGIS (ST_Contains, ST_Within)** -- uses a combination of bounding box pre-filtering and ray casting (via the GEOS library) to evaluate containment queries for arbitrary polygons, powering geofencing in thousands of production systems worldwide.
- **Turf.js (booleanPointInPolygon)** -- implements ray casting in JavaScript for browser-based and Node.js geospatial applications, used by Mapbox and other mapping platforms for client-side containment checks.
- **Unity and Unreal Engine** -- use ray casting-based PIP tests for 2D collision detection, trigger zones, and navigation mesh containment checks in game development.

## Review questions

**1. Why is division by zero avoided?**

Horizontal edges never satisfy the straddle condition.

**2. What about a point on an edge?**

Test boundary membership first with an appropriate precision policy and decide whether the boundary belongs inside.

## Useful Links

- [Wikipedia -- Point in Polygon (Ray Casting)](https://en.wikipedia.org/wiki/Point_in_polygon#Ray_casting_algorithm)
- [W. Randolph Franklin -- PNPOLY (classic C implementation)](https://wrfranklin.org/Research/Short_Notes/pnpoly.html)
- [Turf.js -- booleanPointInPolygon](https://turfjs.org/docs/#booleanPointInPolygon)
- [Shapely -- Point.within(Polygon)](https://shapely.readthedocs.io/en/stable/manual.html)
