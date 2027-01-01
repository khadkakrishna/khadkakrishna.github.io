# Nearby Search

> **TLDR:** A nearby search system finds entities (restaurants, drivers, stores) within a geographic radius of a user's location using spatial indexing, real-time location updates, and ranking by distance and relevance.

## Description

- Nearby search is a fundamental feature in location-based applications. When a user opens Yelp to find restaurants, DoorDash to order food, or Uber to request a ride, the system must quickly find relevant entities within a geographic area.
- This requires efficient spatial indexing that supports both static entities (businesses, landmarks) and dynamic entities (drivers, couriers), real-time location updates, and ranking that combines geographic proximity with business signals.
- The core challenge is that traditional database indexes (B-trees) are designed for one-dimensional data, not two-dimensional geographic coordinates.
- A B-tree index on latitude can quickly find all entities at a specific latitude, but cannot efficiently find entities within a radius that constrains both latitude and longitude. Spatial indexing structures solve this by organizing data in ways that respect geographic proximity.
- Geohashing is the most commonly used spatial indexing technique for nearby search. It encodes latitude and longitude into a base-32 string where nearby locations share common prefixes.
- By searching for all entities with geohash prefixes matching the target area and its adjacent cells, a standard B-tree index can serve as a spatial index. The precision of the geohash (string length) determines the cell size -- a 6-character geohash covers roughly a 1.2km x 600m area.
- The main limitation of geohashing is that grid cells have sharp boundaries, so entities near a cell edge may be missed unless adjacent cells are also searched.
- Quadtrees and R-trees are hierarchical spatial data structures that provide more adaptive spatial partitioning. Quadtrees recursively divide space into four quadrants, with leaf nodes storing entities and dense areas getting more subdivisions.
- R-trees use bounding rectangles to group nearby entities, enabling efficient nearest-neighbor queries through branch-and-bound search. PostGIS (the spatial extension for PostgreSQL) uses GiST indexes based on R-trees for its spatial query capabilities.
- For dynamic entities like ride-share drivers or delivery couriers, the spatial index must handle frequent updates. A driver's GPS position updates every few seconds, requiring the index to be updated in real time.
- Redis with its geospatial commands (GEOADD, GEORADIUS) provides an in-memory spatial index suitable for this workload. Stale positions must be expired -- if a driver has not sent a GPS update in 60 seconds, they should be removed from the index to avoid showing phantom results.

**Commonly asked at:** Uber, DoorDash, Yelp

## Types / Categories

- **Static Entity Search**: Finding fixed-location entities (restaurants, stores, gas stations) that change infrequently; can use precomputed indexes and aggressive caching.
- **Dynamic Entity Search**: Finding moving entities (drivers, couriers, delivery robots) with positions that update every few seconds; requires real-time index updates.
- **Radius Search**: Finding all entities within a fixed distance from a point; the most common query type.
- **K-Nearest Neighbor (KNN)**: Finding the k closest entities regardless of distance; useful when ensuring a minimum result count.
- **Bounding Box Search**: Finding entities within a rectangular region; useful for map viewport queries.

## Key Concepts

- **Geohashing**: Encoding latitude/longitude into a string prefix such that nearby locations share common prefixes; enables range queries on a standard B-tree index by scanning adjacent geohash cells. The technique is simple to implement and works with any database that supports string prefix queries. Its grid-based nature means queries must check 9 cells (the target cell plus 8 neighbors) to avoid missing entities near cell boundaries.

- **Quadtrees and R-trees**: Hierarchical spatial data structures that recursively partition space; quadtrees split into four quadrants, R-trees use bounding rectangles -- both enable efficient nearest-neighbor queries. Quadtrees adapt their resolution to data density (more subdivisions in urban areas, fewer in rural areas), making them well-suited for location data that clusters around population centers. R-trees are more general-purpose and handle non-point geometries (polygons, lines).

- **PostGIS and spatial databases**: Using a spatial extension (PostGIS for PostgreSQL, MySQL Spatial) that provides native geometry types, spatial indexes (GiST), and functions like `ST_DWithin` for radius queries. PostGIS provides a complete spatial toolkit -- distance calculations, polygon containment tests, route computation, and geographic transformations -- backed by R-tree indexes for efficient spatial queries. This is the easiest path to production-quality spatial search.

- **Real-time location updates**: For moving entities (drivers, couriers), ingesting frequent GPS updates into a spatial index (often in-memory, like Redis with geospatial commands) and expiring stale positions. The update pipeline must handle millions of GPS events per second. A common architecture uses Kafka to buffer GPS events, which are consumed by workers that update the Redis spatial index. TTLs on Redis entries automatically expire drivers who stop sending updates.

- **Search radius and density adaptation**: Expanding the search radius when few results are found, or contracting it in dense areas, to maintain a useful result count. In Manhattan, a 500m radius might return 200 restaurants. In rural Wyoming, a 50km radius might return 3. Adaptive radius algorithms start with a default radius and expand until a minimum result count is reached, with a maximum radius cap to prevent runaway queries.

- **Ranking by distance and relevance**: Combining geographic proximity with business signals (ratings, popularity, sponsored placement) to produce a ranked result list. Pure distance-based ranking often produces poor results (the nearest restaurant might be terrible). A weighted scoring function combines distance, rating, review count, relevance to the query, and business-specific boosts (promoted listings) to produce a useful ranking.

## Diagram

A nearby query converts the user's location to a geohash cell, fetches that cell and its neighbors from the spatial index, then filters by exact distance and ranks.

```mermaid
flowchart LR
    U["User location (lat, lng)"] --> GH["Encode geohash at precision for radius"]
    GH --> NB["Cell plus 8 neighbors"]
    NB --> IDX[("Spatial index: geohash to place IDs")]
    IDX --> CAND["Candidate places"]
    CAND --> DIST["Exact distance filter (haversine)"]
    DIST --> RANK["Rank by distance, rating, relevance"]
    RANK --> RES["Nearby results"]
    LOC["Location updates (drivers, stores)"] --> UPD["Update service"]
    UPD --> IDX
```

## Sample Code

A geohash-based spatial index with neighbor-cell lookup and haversine filtering, runnable with only the standard library.

```python
import math
from collections import defaultdict

BASE32 = "0123456789bcdefghjkmnpqrstuvwxyz"

def geohash(lat: float, lng: float, precision: int = 6) -> str:
    lat_r, lng_r = [-90.0, 90.0], [-180.0, 180.0]
    bits, bit, ch, even, out = [16, 8, 4, 2, 1], 0, 0, True, ""
    while len(out) < precision:
        rng, val = (lng_r, lng) if even else (lat_r, lat)
        mid = (rng[0] + rng[1]) / 2
        if val >= mid:
            ch |= bits[bit]; rng[0] = mid
        else:
            rng[1] = mid
        even, bit = not even, bit + 1
        if bit == 5:                       # every 5 bits become one base32 char
            out += BASE32[ch]; bit = ch = 0
    return out

def haversine_km(a, b) -> float:
    la1, lo1, la2, lo2 = map(math.radians, (*a, *b))
    h = math.sin((la2 - la1) / 2) ** 2 + \
        math.cos(la1) * math.cos(la2) * math.sin((lo2 - lo1) / 2) ** 2
    return 6371 * 2 * math.asin(math.sqrt(h))

index = defaultdict(list)                  # geohash cell -> [(id, lat, lng)]
def add(pid, lat, lng):
    index[geohash(lat, lng)].append((pid, lat, lng))

def nearby(lat, lng, radius_km=1.0, precision=6):
    # Probe the cell and 8 neighbors by offsetting by ~one cell (~1.2 km x 0.6 km at p=6)
    d_lat, d_lng = 0.0055, 0.011
    cells = {geohash(lat + i * d_lat, lng + j * d_lng, precision)
             for i in (-1, 0, 1) for j in (-1, 0, 1)}
    hits = [(haversine_km((lat, lng), (p[1], p[2])), p[0])
            for c in cells for p in index[c]]
    return sorted(h for h in hits if h[0] <= radius_km)

add("cafe-a", 37.7749, -122.4194)
add("cafe-b", 37.7790, -122.4140)
print(nearby(37.7750, -122.4190))
```

## Rank reachable destinations

A nearby search returns three shops by straight-line distance. A river crossing makes the closest shop slow to reach. Use a cheap spatial shortlist followed by route-time ranking. Inputs are meters and minutes.

```python
shops = [("A", 300, 15), ("B", 650, 7), ("C", 820, 5)]
for k in (2, 3):
    print(min(shops[:k], key=lambda s: s[2])[0])
```

```text
B
C
```

## Common Interview Questions

- Design a nearby search system for a food delivery app. How would you handle both restaurant search and real-time driver location?
- Compare geohashing, quadtrees, and R-trees for spatial indexing. When would you choose each?
- How would you handle the case where a user is at the boundary between two geohash cells?
- Design a system that tracks and queries the real-time positions of 1 million delivery drivers.
- How do you rank nearby search results when distance is not the only relevant factor?

## Real-World Examples

- **Uber**: Developed H3, a hexagonal hierarchical spatial index, to solve the geohash cell-boundary problem for their ride matching and surge pricing systems, handling millions of driver location updates per second.
- **Google Maps**: Uses a combination of spatial indexes and machine learning to power nearby search across billions of places worldwide, incorporating hundreds of signals for relevance ranking.
- **DoorDash**: Uses geospatial indexing to match customers with nearby restaurants and available dashers, optimizing for delivery time by considering both restaurant proximity and dasher location.

## Review questions

**1. What does the smaller shortlist miss?**

Shop C is fastest despite being farthest away. Reranking cannot recover omitted candidates.

**2. How do you choose shortlist depth?**

Compare sampled results to a broader routing baseline and track route computation cost and latency.

## Useful Links

- [Uber Engineering -- H3: Uber's Hexagonal Hierarchical Spatial Index](https://www.uber.com/blog/h3/)
- [Redis Documentation -- Geospatial Commands](https://redis.io/docs/data-types/geospatial/)
- [PostGIS Documentation](https://postgis.net/documentation/)
- [Wikipedia -- Geohash](https://en.wikipedia.org/wiki/Geohash)
- [Google S2 Geometry Library](https://s2geometry.io/)
