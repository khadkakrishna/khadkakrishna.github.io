# Grid Systems: H3, S2, Geohash

> **TLDR:** H3, S2, and Geohash are spatial grid systems that partition the Earth's surface into hierarchical cells for efficient indexing, aggregation, and querying -- each with distinct trade-offs in cell uniformity, adjacency properties, and ecosystem support.

## Description

- Spatial grid systems solve a fundamental problem in geospatial computing: how to efficiently index, query, and aggregate data across the curved surface of the Earth.
- They discretize the globe into a hierarchy of cells, each identified by a compact integer or string ID, so that any point on Earth maps to exactly one cell at each resolution level.
- This discretization enables standard database operations -- equality checks, range scans, GROUP BY aggregations -- to serve spatial queries without specialized geospatial extensions.
- The three most widely used grid systems are Geohash, Google S2, and Uber H3.
- Geohash uses a Z-order (Morton) curve to map latitude/longitude into rectangular cells encoded as base-32 strings. It is the simplest to implement and works on any database with a B-tree index, but its rectangular cells suffer from non-uniform area (especially near the poles) and Z-order curve discontinuities that create the well-known edge-cell problem.
- Google S2 projects the sphere onto the six faces of a cube, then maps each face using a Hilbert curve to produce roughly square cells with at most a 2:1 area ratio across the globe. The Hilbert curve has better locality properties than the Z-order curve, reducing discontinuities.
- Uber H3 uses an icosahedral projection to create hexagonal cells with near-uniform area across the globe. Hexagons have the unique property that all neighbors are equidistant (unlike squares, where diagonal neighbors are farther away), making H3 particularly well-suited for spatial analysis, distance calculations, and ride-sharing dispatch.
- All three systems support multi-resolution hierarchies, where a parent cell at resolution N contains multiple child cells at resolution N+1, enabling drill-down analytics (continent to country to city to block).
- The "covering" operation -- computing the minimal set of cells that fully contain an arbitrary polygon -- is a key primitive used for geofencing, region-based queries, and spatial joins. S2 is generally considered the best at producing compact coverings of arbitrary shapes.
- Use Geohash when you need maximum simplicity and broad database compatibility. Use S2 when you need high-precision covering of arbitrary regions, spherical correctness, and good performance at global scale. Use H3 when you need uniform spatial joins, equidistant neighbor traversal, and analytics like hexagonal binning and flow analysis.
- A ride-sharing platform might use H3 to partition cities into uniform hexagonal zones for surge pricing calculation, supply-demand balancing, and dispatch optimization.
- A mapping service might use S2 to efficiently index billions of points of interest and serve region-based queries.
- A startup building its first location feature might use Geohash because it works out of the box with their existing PostgreSQL or DynamoDB setup.

## Types / Categories

- **Geohash** -- rectangular cells encoded as base-32 strings via Z-order curve interleaving of lat/lng bits; simplest to implement, works on any B-tree, but has non-uniform cell area and edge discontinuities.
- **S2 Geometry (Google)** -- projects the sphere onto a cube and maps each face with a Hilbert curve; roughly square cells with at most 2:1 area variation, excellent for covering arbitrary regions, and supports 31 resolution levels.
- **H3 (Uber)** -- icosahedral projection producing hexagonal cells at 16 resolution levels; near-uniform area globally, equidistant neighbors, and ideal for spatial analytics and ride-sharing dispatch.
- **Military Grid Reference System (MGRS)** -- a NATO standard grid based on UTM zones; used primarily in military and emergency response applications rather than general software systems.
- **What3Words / Open Location Code (Plus Codes)** -- human-readable grid encodings designed for addressing rather than computational indexing; less relevant for system design but worth knowing as alternative discretization schemes.

## Key Concepts

- **Geohash** -- rectangular cells with variable precision; easy to implement on any B-tree, but cells distort near the poles and have non-uniform areas. The Z-order curve mapping means that some spatially adjacent cells are far apart in the linear index, creating discontinuities that require querying neighboring cells for correct proximity results.
- **S2 Geometry (Google)** -- projects the sphere onto a cube, then maps each face with a Hilbert curve; cells are roughly square, with at most 2:1 area variation, and support efficient covering of arbitrary regions. The Hilbert curve provides better spatial locality than the Z-order curve, meaning fewer discontinuities and more compact cell coverings.
- **H3 (Uber)** -- a hexagonal hierarchical grid with 16 resolution levels; hexagons have uniform area, equidistant neighbors, and avoid the "edge-neighbor" problem of rectangular grids. The trade-off is that hexagons cannot perfectly tile in a hierarchy (each parent contains a mix of 7 children, not a clean power-of-4 like S2), which introduces 12 pentagonal cells at each resolution.
- **Cell hierarchy** -- all three systems support multi-resolution hierarchies (parent/child cells), enabling drill-down aggregation (country to city to block). This hierarchy is essential for analytics use cases where you need to aggregate data at multiple spatial scales efficiently.
- **Covering a region** -- given an arbitrary polygon, compute the minimal set of cells at a given resolution that fully cover it; used for geofencing and region-based queries. S2 produces the most compact coverings, while H3 coverings are well-suited for uniform spatial analysis.
- **Choosing a grid** -- use geohash for simplicity and broad database support; S2 for high-precision covering and spherical correctness; H3 for uniform spatial joins and aggregation. In practice, many large systems use multiple grid systems for different purposes within the same platform.
- **Neighbor traversal** -- finding adjacent cells is critical for proximity queries. Hexagonal grids (H3) have 6 equidistant neighbors, square grids (S2, geohash) have 8 neighbors at two different distances (4 edge-adjacent, 4 corner-adjacent), which affects distance calculations and spatial algorithms.

## Diagram

A decision flow for choosing between geohash, S2, and H3 based on what the workload needs from the grid.

```mermaid
flowchart TD
    START["Need a spatial grid"] --> Q1{"Only a plain B-tree or key-value store?"}
    Q1 -- yes --> GH["Geohash: rectangular, Z-order, prefix = area"]
    Q1 -- no --> Q2{"Need uniform neighbors for aggregation or smoothing?"}
    Q2 -- yes --> H3["H3: hexagons, 6 equidistant neighbors"]
    Q2 -- no --> Q3{"Need compact region coverings on a sphere?"}
    Q3 -- yes --> S2["S2: cube faces + Hilbert curve"]
    Q3 -- no --> GH
    GH --> HIER["Parent/child hierarchy"]
    H3 --> HIER
    S2 --> HIER
    HIER --> USE["Cell ID as join key, shard key, or index key"]
```

## Sample Code

Using the H3 Python library (v4 API) for point-to-cell lookup, neighbor search, hierarchy roll-up, and polygon covering.

```python
import h3  # pip install h3  (v4 API)
from collections import Counter

RES = 8  # ~0.7 km^2 hexagons, a common city-scale resolution

# 1. Index a point: one 64-bit cell ID per (lat, lng, resolution)
pickup = h3.latlng_to_cell(37.7749, -122.4194, RES)

# 2. Neighbor search: k=1 ring = the cell plus its 6 equidistant neighbors
search_cells = h3.grid_disk(pickup, 1)
print(len(search_cells), "cells to query")  # 7 (6 for hexagons, fewer at pentagons)

# 3. Hierarchy: aggregate demand at a coarser resolution without re-indexing raw points
events = [(37.7749, -122.4194), (37.7751, -122.4180), (37.8044, -122.2712)]
demand = Counter(h3.cell_to_parent(h3.latlng_to_cell(la, lo, RES), 6)
                 for la, lo in events)
print(demand.most_common(1))

# 4. Cover an arbitrary polygon with cells (geofence precomputation); coords are (lat, lng)
zone = h3.LatLngPoly([(37.77, -122.43), (37.77, -122.40),
                      (37.79, -122.40), (37.79, -122.43)])
covering = h3.polygon_to_cells(zone, RES)
print(pickup in covering, "-> candidate for point-in-polygon check")

# Cell area is near-uniform, unlike geohash cells which distort with latitude
print(round(h3.cell_area(pickup, unit="km^2"), 3), "km^2")
```

## Compare resolution using measured candidates

Two grid resolutions cover the same search area. The finer cover touches more cells but returns fewer candidates. Benchmark both index lookup and final distance computation. The inputs are illustrative measurements for a local dataset.

```python
for cells, candidates in [(7, 800), (37, 120)]:
    print(cells * 0.2 + candidates * 0.02, "ms")
```

```text
17.4 ms
9.8 ms
```

## Common Interview Questions

- Compare H3, S2, and Geohash -- when would you choose each one for a system design?
- How would you use a grid system to implement surge pricing for a ride-sharing app?
- Explain the "covering" operation and how it is used for geofencing at scale.
- Why do hexagonal cells have advantages over rectangular cells for spatial analysis?
- How would you handle the edge-cell problem when using Geohash for proximity search?

## Real-World Examples

- **Uber** -- developed H3 and uses it extensively for surge pricing calculation, supply-demand matching, ETA estimation, and market segmentation. Each city is partitioned into H3 hexagons at multiple resolutions for real-time operational analytics.
- **Google Maps** -- uses S2 internally for indexing billions of geographic entities, computing region coverings for search queries, and performing spatial joins across its mapping datasets.
- **Foursquare (now merged with Swarm)** -- uses geohash-based indexing for venue search and check-in features, taking advantage of its simplicity and compatibility with their distributed database infrastructure.

## Review questions

**1. Why does the finer resolution win here?**

It adds six milliseconds of lookup work while saving 13.6 milliseconds of filtering.

**2. Will it win in a sparse area?**

Possibly not. Low candidate density reduces the filtering savings. Test multiple locations and radii.

## Useful Links

- [Uber Engineering -- H3: Hexagonal Hierarchical Spatial Index](https://www.uber.com/blog/h3/)
- [H3 Documentation](https://h3geo.org/)
- [Google S2 Geometry Library](https://s2geometry.io/)
- [Wikipedia -- Geohash](https://en.wikipedia.org/wiki/Geohash)
- [Wikipedia -- Discrete Global Grid](https://en.wikipedia.org/wiki/Discrete_global_grid)
