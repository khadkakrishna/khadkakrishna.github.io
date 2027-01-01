# Nearby Geospatial Search

> **TLDR:** Nearby geospatial search finds entities within a given distance of a query point by using spatial indexes to prune the search space, enabling fast proximity queries for ride-sharing, delivery, and location-based apps.

## Description

- Nearby geospatial search answers the fundamental question "what is close to me?" -- finding all restaurants within 2 km, all available drivers within 5 minutes, or all friends currently in the same neighborhood.
- It is the backbone of virtually every location-aware application, from ride-sharing platforms like Uber and Lyft to food delivery services like DoorDash, dating apps like Tinder, and real estate search on Zillow.
- The naive approach to proximity search is a full table scan: compute the Haversine (or Vincenty) distance from the query point to every entity in the database and return those within the radius. This is O(n) per query and completely impractical at scale.
- The solution is spatial indexing: organizing data in structures that partition geographic space so that a query only examines a small fraction of the total dataset.
- Tree-based indexes like R-trees and k-d trees organize bounding boxes or points hierarchically, enabling logarithmic-time lookups.
- Hash-based approaches like geohash encode coordinates into sortable strings so that standard B-tree indexes can serve proximity queries.
- Grid-based systems like H3 and S2 divide the Earth into uniform cells for aggregation and lookup.
- The choice of index depends on the database engine, whether entities are static or moving, the required latency, and the expected query patterns.
- A common optimization is the bounding-box pre-filter: convert a circular radius query into a rectangular bounding box, retrieve candidate entities with a fast range scan on latitude and longitude (or geohash prefix), and then apply the exact distance formula only to the candidates.
- This two-phase approach dramatically reduces the number of expensive trigonometric distance calculations.
- For moving entities like drivers or couriers, an in-memory spatial index (Redis GEO, an in-process R-tree) is preferred because it can absorb millions of location updates per second while still answering sub-millisecond proximity queries.
- Once candidates are retrieved, the system typically ranks them by a combination of raw distance, relevance, business rules (ratings, availability, estimated arrival time), and personalization signals.
- The search component is just the first stage of a larger retrieval-and-ranking pipeline, but it is the most latency-critical piece because it sits on the hot path of every user interaction.

## Types / Categories

- **R-tree / R*-tree Index** -- a balanced tree of minimum bounding rectangles; excellent for range and nearest-neighbor queries on static datasets, used in PostGIS and SQLite SpatiaLite.
- **k-d Tree** -- a binary space-partitioning tree that alternates splitting on each coordinate axis; best for in-memory nearest-neighbor search with low to moderate dimensions.
- **Geohash Prefix Index** -- encodes coordinates as sortable strings; works on any B-tree index (MySQL, PostgreSQL, DynamoDB, Cassandra) without spatial extensions.
- **Grid-based Index (H3 / S2)** -- partitions the globe into uniform cells at multiple resolutions; ideal for aggregation, spatial joins, and covering queries.
- **Quad-tree** -- recursively subdivides 2D space into four quadrants; used in map tile systems and in-memory spatial indexes for game engines and simulations.
- **Approximate Nearest Neighbor (ANN)** -- embedding-based search using HNSW or IVF indexes in vector databases; used when proximity is defined in a feature space rather than purely geographic distance.

## Key Concepts

- **Spatial indexes** -- data structures like R-trees, k-d trees, geohash prefixes, and grid-based indexes partition space so that a proximity query only examines a small subset of entities. Without spatial indexing, every query would require scanning the entire dataset, which is untenable when millions of entities exist and thousands of queries arrive per second.
- **Bounding-box pre-filter** -- convert a radius query into a bounding rectangle, retrieve candidates with a range scan on lat/lng, then apply the exact Haversine or Vincenty distance formula to filter false positives. The bounding box is cheap to compute (just add/subtract the radius from the query coordinates, adjusting for longitude distortion at the latitude) and eliminates the vast majority of non-matching entities before any expensive trigonometric math.
- **Geohash prefix matching** -- encode each point's coordinates as a geohash string; nearby points share a common prefix, enabling range queries on a standard B-tree index. This is one of the simplest ways to add spatial search to a database that has no native spatial support, since the geohash is just a regular string column.
- **PostGIS and spatial databases** -- PostgreSQL with PostGIS, MongoDB's 2dsphere index, and Elasticsearch's geo_distance query provide built-in spatial query support. These systems handle the complexity of spatial indexing, coordinate reference systems, and distance calculations internally, so developers can write proximity queries in SQL or a query DSL without implementing algorithms from scratch.
- **Dynamic entities** -- for moving objects (drivers, couriers), store current locations in an in-memory spatial index (Redis GEO, in-process R-tree) with frequent updates. The challenge is that the index must handle a high write throughput (location heartbeats every few seconds from millions of entities) while simultaneously serving low-latency read queries.
- **Result ranking** -- once candidates are found, rank by distance, relevance, rating, and estimated arrival time. Raw proximity is usually just one signal among many; a restaurant 500 meters away with a 4.8-star rating may rank above one 200 meters away with 3.2 stars.
- **Precision vs. recall trade-off** -- a tighter bounding box or shorter geohash prefix improves query speed but risks missing nearby entities at the boundary. Systems must balance fast queries against completeness, often by querying neighboring cells or adding a small buffer to the search radius.

## Diagram

A radius query is turned into a cheap bounding-box index lookup, and the exact distance is computed only for the surviving candidates.

```mermaid
flowchart LR
    Q["Query: point + radius"] --> BB["Compute bounding box"]
    BB --> IDX["Spatial index range scan"]
    IDX --> CAND["Candidates (small subset)"]
    CAND --> HAV["Exact Haversine distance"]
    HAV --> FILT{"distance <= radius?"}
    FILT -- yes --> SORT["Sort by distance"]
    FILT -- no --> DROP["Discard corner false hits"]
    SORT --> RES["Top-K results"]
    DB[("Full dataset: n entities")] -.-> IDX
```

## Sample Code

A bounding-box pre-filter followed by an exact Haversine check, which is the standard two-phase proximity query.

```python
import math

EARTH_KM = 6371.0088  # mean Earth radius

def haversine_km(lat1, lon1, lat2, lon2):
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dphi, dlmb = p2 - p1, math.radians(lon2 - lon1)
    a = math.sin(dphi / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dlmb / 2) ** 2
    return 2 * EARTH_KM * math.asin(math.sqrt(a))

def bounding_box(lat, lon, radius_km):
    dlat = math.degrees(radius_km / EARTH_KM)
    # a degree of longitude shrinks with cos(latitude)
    dlon = math.degrees(radius_km / (EARTH_KM * math.cos(math.radians(lat))))
    return lat - dlat, lat + dlat, lon - dlon, lon + dlon

def nearby(points, lat, lon, radius_km, k=10):
    south, north, west, east = bounding_box(lat, lon, radius_km)
    # Phase 1: cheap range filter (in production this is an index scan, not a loop).
    # Note: ignores antimeridian wrap-around and the poles.
    candidates = [p for p in points
                  if south <= p["lat"] <= north and west <= p["lon"] <= east]
    # Phase 2: exact distance removes the box corners that lie outside the circle
    scored = [(haversine_km(lat, lon, p["lat"], p["lon"]), p) for p in candidates]
    within = [(d, p) for d, p in scored if d <= radius_km]
    return sorted(within, key=lambda t: t[0])[:k]

cafes = [{"id": "a", "lat": 40.7484, "lon": -73.9857},
         {"id": "b", "lat": 40.7306, "lon": -73.9352},
         {"id": "c", "lat": 40.6892, "lon": -74.0445}]
for dist, p in nearby(cafes, 40.7580, -73.9855, radius_km=5):
    print(f"{p['id']}: {dist:.2f} km")
```

## Filter the corners of a search box

Use local coordinates in meters. A square around a circle is cheap to query but includes corners beyond the radius. Filter the candidates by squared distance before ranking them.

```python
points = [(3, 4), (4, 4), (-5, 0), (6, 0)]
box = [(x, y) for x, y in points if max(abs(x), abs(y)) <= 5]
print(box)
print([(x, y) for x, y in box if x*x + y*y <= 25])
```

```text
[(3, 4), (4, 4), (-5, 0)]
[(3, 4), (-5, 0)]
```

## Common Interview Questions

- How would you design a "find nearby restaurants" feature that handles millions of restaurants and thousands of queries per second?
- What spatial index would you choose for a ride-sharing app where driver locations update every 5 seconds, and why?
- Explain the bounding-box pre-filter optimization and why it is necessary even when you have a spatial index.
- How do you handle the edge-cell problem when using geohash-based proximity search?
- Compare R-tree vs. geohash indexing for a food delivery app -- what are the trade-offs?

## Real-World Examples

- **Uber** -- uses H3 hexagonal grid indexing combined with Redis GEO for real-time driver matching, processing millions of proximity queries per second across hundreds of cities worldwide.
- **Yelp** -- employs Elasticsearch's geo_distance query to power "restaurants near me" searches, combining spatial proximity with relevance scoring from reviews, categories, and user preferences.
- **DoorDash** -- uses a multi-layer architecture with PostGIS for static merchant data and Redis for real-time Dasher (courier) location tracking, enabling fast assignment of orders to the nearest available courier.

## Review questions

**1. Why keep points exactly five meters away?**

The example specifies an inclusive boundary. A strict comparison would remove two valid points.

**2. Can latitude and longitude use the same formula directly?**

Degrees have different distance scales by latitude. Use a suitable projection or geodesic distance.

## Useful Links

- [PostGIS -- Spatial Queries](https://postgis.net/docs/using_postgis_dbmanagement.html)
- [MongoDB -- Geospatial Queries](https://www.mongodb.com/docs/manual/geospatial-queries/)
- [Elasticsearch -- Geo Distance Query](https://www.elastic.co/guide/en/elasticsearch/reference/current/query-dsl-geo-distance-query.html)
- [Wikipedia -- Spatial Database](https://en.wikipedia.org/wiki/Spatial_database)
- [Uber Engineering -- H3: A Hexagonal Hierarchical Geospatial Indexing System](https://www.uber.com/blog/h3/)
