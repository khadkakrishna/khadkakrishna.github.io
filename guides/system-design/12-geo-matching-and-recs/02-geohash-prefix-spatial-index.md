# Geohash Prefix Spatial Index

> **TLDR:** Geohash encodes latitude/longitude into a single sortable string where nearby points share a common prefix, enabling proximity queries on any database with a standard B-tree index -- no spatial extensions required.

## Description

- A geohash is a geocoding system that encodes a two-dimensional (latitude, longitude) coordinate into a single alphanumeric string by recursively subdividing the Earth's surface into a grid of rectangular cells.
- The encoding works by interleaving the binary representations of latitude and longitude, then converting the result to a base-32 string.
- The key property that makes geohashes useful for spatial indexing is locality preservation: points that are geographically close tend to share a longer common prefix, so a range scan on geohash strings retrieves spatially proximate entities.
- Because a geohash is just a plain string, it can be indexed with a standard B-tree in MySQL, PostgreSQL, DynamoDB, Cassandra, or any other database -- no specialized spatial extension like PostGIS or a 2dsphere index is required.
- This makes geohashing the go-to approach when you need spatial search on a database or storage engine that lacks native geospatial support.
- To find all entities near a point, you compute the geohash of the query location at the desired precision, then perform a prefix scan (e.g., `WHERE geohash LIKE 'dp3w6%'`) to retrieve all entities in that cell and its neighbors.
- The precision of a geohash is controlled by its length. A 4-character geohash covers roughly 40 km by 20 km, useful for coarse regional queries. A 6-character geohash narrows to about 1.2 km by 0.6 km, suitable for neighborhood-level search. A 7-character geohash covers roughly 150 m by 150 m, appropriate for block-level precision.
- You choose the prefix length to match your search radius: shorter prefixes cast a wider net (more candidates, fewer misses), while longer prefixes are more selective but risk missing entities just across a cell boundary.
- The most important limitation of geohash indexing is the edge-cell problem: two points can be very close to each other geographically but fall into different geohash cells, particularly at cell boundaries.
- The standard mitigation is to query not just the cell containing the query point but also its 8 neighboring cells, ensuring that nearby entities on the other side of a boundary are not missed.
- After retrieving candidates from all 9 cells, you apply an exact distance calculation (Haversine or Vincenty formula) to filter out false positives that fall outside the actual search radius.
- Another limitation is cell shape distortion: geohash cells are rectangular in latitude/longitude space, but degrees of longitude represent different physical distances at different latitudes (shrinking toward the poles).
- This means geohash cells near the equator are roughly square in physical distance, but cells at high latitudes are elongated east-west. For most practical applications this distortion is negligible, but for global-scale systems it can be a concern, which is why alternatives like S2 and H3 exist.

## Types / Categories

- **Standard Geohash (base-32)** -- the classic encoding using characters 0-9 and b-z (excluding a, i, l, o), producing strings like `dp3w6q`. Most widely supported and documented.
- **Binary Geohash** -- the raw interleaved bit string before base-32 encoding; used internally by Redis GEO (52-bit precision) and useful when you need fine-grained control over precision.
- **Geohash Integer** -- the binary geohash interpreted as an unsigned integer; enables numeric range scans instead of string prefix scans, which can be more efficient in some storage engines.
- **Bounded Geohash** -- a geohash with explicit min/max latitude and longitude bounds, used for covering queries where you need to map a geohash back to its bounding box.
- **Hierarchical Geohash** -- exploiting the parent-child relationship where removing the last character gives the parent cell; useful for multi-resolution aggregation and drill-down queries.

## Key Concepts

- **Interleaved bit encoding** -- latitude and longitude bits are interleaved to produce a single binary string, then base-32 encoded; each additional character narrows the cell by roughly half. The interleaving ensures that the resulting one-dimensional ordering preserves two-dimensional locality, though not perfectly -- there are discontinuities at certain cell boundaries due to the Z-order curve nature of the encoding.
- **Prefix = area** -- a 4-character geohash covers roughly 40 km x 20 km; a 6-character geohash covers roughly 1.2 km x 0.6 km; a 7-character geohash covers roughly 150 m x 150 m. This direct mapping between string length and physical area makes it easy to reason about precision and to choose the right level for a given search radius.
- **Range scan for proximity** -- to find entities near a point, compute the geohash at the desired precision and query for all records whose geohash starts with that prefix. On a B-tree index, this translates to a range scan between the prefix and the prefix incremented by one character, which is extremely efficient.
- **Edge-cell problem** -- points near the boundary of a geohash cell may be closer to points in adjacent cells than to points in the same cell; the standard fix is to also query the 8 neighboring cells. Computing the 8 neighbors is straightforward: you increment or decrement the latitude and longitude components of the geohash by one cell width at the given precision.
- **Variable precision** -- adjust the prefix length to match the search radius; shorter prefixes cover more area (coarser search), longer prefixes are more selective. A common pattern is to precompute geohashes at multiple precision levels and store them as separate indexed columns for fast lookup at different radii.
- **Works on any B-tree** -- because the geohash is a plain string, it can be indexed with a standard B-tree in MySQL, PostgreSQL, DynamoDB, or Cassandra -- no specialized spatial extension required. This is the primary advantage of geohash over R-tree or other spatial index types: zero infrastructure overhead.
- **Z-order curve limitations** -- the interleaving of latitude and longitude bits produces a Z-order (Morton) curve, which has discontinuities where spatially adjacent cells are far apart in the linear ordering. This is why the edge-cell problem exists and why querying neighbors is necessary for correct results.

## Diagram

A coordinate is bit-interleaved into a base-32 string, and a proximity query becomes prefix range scans over the cell and its neighbors.

```mermaid
flowchart TD
    P["lat, lon"] --> BITS["Interleave lon/lat bits (Z-order)"]
    BITS --> B32["Base-32 encode"]
    B32 --> GH["Geohash, e.g. 9q8yyk8"]
    GH --> PRE["Truncate to precision, e.g. 9q8yy"]
    PRE --> NB["Add 8 neighbor cells"]
    NB --> SCAN["B-tree range scans: geohash >= prefix AND < prefix + ~"]
    SCAN --> CAND["Candidate rows"]
    CAND --> EXACT["Exact distance filter"]
    EXACT --> OUT["Nearby results"]
```

## Sample Code

A from-scratch geohash encoder plus the prefix range predicate that lets a plain B-tree serve proximity queries.

```python
BASE32 = "0123456789bcdefghjkmnpqrstuvwxyz"  # geohash alphabet (no a, i, l, o)

def encode(lat, lon, precision=7):
    lat_rng, lon_rng = [-90.0, 90.0], [-180.0, 180.0]
    code, ch, nbits, use_lon = [], 0, 0, True  # bit order starts with longitude
    while len(code) < precision:
        rng, val = (lon_rng, lon) if use_lon else (lat_rng, lat)
        mid = (rng[0] + rng[1]) / 2
        if val >= mid:          # upper half -> bit 1, shrink the range from below
            ch = (ch << 1) | 1
            rng[0] = mid
        else:                   # lower half -> bit 0
            ch <<= 1
            rng[1] = mid
        use_lon = not use_lon
        nbits += 1
        if nbits == 5:          # 5 bits per base-32 character
            code.append(BASE32[ch])
            ch, nbits = 0, 0
    return "".join(code)

def prefix_range(prefix):
    # '~' sorts after 'z', so [prefix, prefix + '~') matches every string with this prefix
    return prefix, prefix + "~"

gh = encode(37.7749, -122.4194, precision=7)
lo, hi = prefix_range(gh[:5])  # ~5 km x 5 km cell
print(gh, lo, hi)

# Equivalent SQL on any B-tree index (neighbors must be queried too, via OR / UNION):
sql = "SELECT id FROM places WHERE geohash >= %s AND geohash < %s"
```

## Test the two sides of a cell boundary

Model a geohash boundary as a line at ten meters on a local axis. Points just centimeters apart can occupy separate cells. Matching only the query cell loses valid neighbors before distance filtering.

```python
points = [9.98, 10.02, 18.0]
center = 9.99
for x in points:
    print(x, int(x // 10), abs(x - center) <= 0.05)
```

```text
9.98 0 True
10.02 1 True
18.0 1 False
```

## Common Interview Questions

- How does a geohash encode a latitude/longitude pair into a string, and why does prefix sharing imply spatial proximity?
- You need to find all drivers within 2 km of a rider using DynamoDB, which only supports B-tree indexes. How would you design the schema using geohashes?
- Explain the edge-cell problem in geohash-based search and how you would solve it.
- How do you choose the right geohash precision for a given search radius?
- Compare geohash indexing with an R-tree spatial index -- when would you prefer one over the other?

## Real-World Examples

- **Amazon DynamoDB** -- since DynamoDB only supports hash and range key indexes, geohash-based indexing is the standard approach for adding geospatial search capability, with libraries like `dynamodb-geo` encoding locations as geohash strings in the sort key.
- **Redis GEO** -- internally stores geospatial data as 52-bit geohash integers in sorted sets, using the geohash as the score for efficient range scans via GEOSEARCH and GEORADIUS commands.
- **Elasticsearch** -- uses geohash grid aggregations to bucket geo-points into cells at configurable precision levels, enabling spatial analytics like heatmaps and density visualizations.

## Review questions

**1. Which nearby point does a single-cell lookup miss?**

The point at 10.02 lies in the next cell despite being only three centimeters away.

**2. How many neighbors should you inspect?**

Cover every cell intersecting the requested radius. A fixed neighbor count fails for radii larger than a cell.

## Useful Links

- [Wikipedia -- Geohash](https://en.wikipedia.org/wiki/Geohash)
- [Elasticsearch -- Geohash Grid Aggregation](https://www.elastic.co/guide/en/elasticsearch/reference/current/search-aggregations-bucket-geohashgrid-aggregation.html)
- [Redis GEOADD and GEOSEARCH Commands](https://redis.io/commands/geosearch/)
- [AWS DynamoDB -- Geospatial Indexing with Geohashes](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/bp-gsi-overloading.html)
