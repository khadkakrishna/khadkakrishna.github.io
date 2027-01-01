# Geofencing: Point in Polygon

> **TLDR:** Geofencing triggers actions when devices enter or exit defined geographic boundaries, relying on the point-in-polygon test to determine whether a GPS coordinate falls inside a polygon -- a core primitive for delivery zones, surge pricing regions, and restricted areas.

## Description

- Geofencing is the practice of defining virtual geographic boundaries and triggering automated actions when a device or entity crosses those boundaries.
- Examples include notifying the kitchen when a delivery driver enters a restaurant's pickup zone, changing fare calculation when a user enters a surge pricing region, or updating a device's VPN policy when an employee leaves the corporate campus.
- All of these scenarios rely on the point-in-polygon (PIP) test, which determines whether a given GPS coordinate lies inside a defined polygon.
- Real-world systems operate at much greater scale than a single polygon and a single point. A ride-sharing platform may have tens of thousands of active geofences -- airport pickup zones, surge regions, city boundaries, restricted areas, and event-specific zones -- all of which must be checked against millions of device location updates per second.
- To handle this scale, systems use spatial indexing (R-trees, grid-based indexes, or geohash-prefixed lookups) to quickly narrow the candidate geofences before running the expensive PIP test, so only the small handful of polygons whose bounding boxes contain the query point undergo the full computation.
- Enter/exit detection adds a temporal dimension to the PIP test. The system must compare the current PIP result with the previous one for each device-geofence pair: a transition from outside to inside triggers an "enter" event, while inside to outside triggers an "exit" event.
- This requires maintaining state -- either on the server or on the device -- that tracks which geofences each device is currently inside, typically done with a simple key-value store (device ID to set of active geofence IDs).
- GPS noise and signal jitter introduce a practical challenge near polygon boundaries. A device sitting stationary near a geofence edge may oscillate between inside and outside readings due to GPS inaccuracy (typically 3-10 meters in urban environments, worse indoors).
- Without mitigation, this causes rapid false enter/exit events ("flapping"). Standard solutions include dwell time requirements, distance padding (expanding the polygon boundary inward by a buffer distance for exit detection), and hysteresis buffers (using separate enter and exit boundaries with a gap between them).
- Geofencing can be implemented either server-side or client-side. Mobile operating systems provide built-in geofencing APIs (iOS CLRegion and CLCircularRegion, Android GeofencingClient) optimized for power efficiency.
- Client-side solutions are ideal for simple circular geofences with a limited count (iOS allows up to 20 monitored regions). Server-side geofencing is necessary when the geofence set is large, the polygon shapes are complex, the logic requires real-time business data, or the geofences change frequently.

## Types / Categories

- **Circular Geofence** -- defined by a center point and radius; simplest to implement (just a distance check), natively supported by mobile OS APIs, and sufficient for many use cases like store proximity alerts.
- **Polygonal Geofence** -- defined by an ordered set of vertices forming an arbitrary polygon; required for irregular boundaries like delivery zones, city limits, or airport terminal areas.
- **Dynamic / Temporal Geofence** -- boundaries that change over time based on business logic, such as surge pricing regions that expand and contract based on demand, or event geofences that activate only during specific hours.
- **Hierarchical Geofence** -- nested geofences where entering a child zone implies being inside the parent zone; used for campus/building/floor hierarchies or country/state/city administrative boundaries.
- **Corridor Geofence** -- a buffered path along a route, used for fleet monitoring to detect when a vehicle deviates from its planned route.

## Key Concepts

- **Point-in-polygon test** -- the standard algorithm (ray casting) draws a ray from the point to infinity and counts how many times it crosses the polygon's edges; an odd count means inside. The ray casting algorithm is O(n) for an n-vertex polygon and works correctly for concave polygons and polygons with holes.
- **Polygon storage** -- store geofence boundaries as GeoJSON polygons in a spatial database (PostGIS, MongoDB) or in a dedicated geofence service. GeoJSON is the de facto standard for representing geofences, with each polygon defined as an array of coordinate rings (exterior boundary plus optional holes).
- **Spatial indexing for geofences** -- when there are thousands of geofences, use an R-tree or grid index to quickly narrow the candidates before running the PIP test. Without spatial indexing, every location update would require testing against every geofence in the system, which is O(F * V) where F is the number of geofences and V is the average vertex count.
- **Enter/exit detection** -- compare the current PIP result with the previous one; a transition from outside to inside triggers an "enter" event, and vice versa. This requires maintaining per-device state that records which geofences the device is currently inside, typically stored in a fast key-value store like Redis.
- **Server-side vs. client-side** -- mobile OSes (iOS CLRegion, Android GeofencingClient) support on-device geofencing for power efficiency; server-side geofencing is used when the logic is complex or the geofence set changes frequently. Client-side geofencing has limits on the number of monitored regions and typically only supports circular fences.
- **Precision and jitter** -- GPS noise can cause false enter/exit events near the boundary; use a hysteresis buffer (dwell time or distance padding) to suppress flapping. In practice, a 5-15 second dwell time and a 10-20 meter buffer distance are common settings that balance responsiveness with noise rejection.
- **Geofence covering with grid cells** -- for extremely large-scale geofencing (millions of location updates per second against thousands of geofences), precompute which grid cells (H3, S2) are covered by each geofence. At query time, compute the grid cell for the device's location and look up the precomputed geofence associations, avoiding the PIP test entirely for most queries.

## Diagram

A device's membership in a geofence flips between outside and inside, and enter or exit events fire only after the point-in-polygon result is stable.

```mermaid
stateDiagram-v2
    [*] --> Outside
    Outside --> Pending_Enter: PIP true
    Pending_Enter --> Outside: PIP false before dwell time
    Pending_Enter --> Inside: PIP true for dwell time, emit ENTER
    Inside --> Pending_Exit: PIP false
    Pending_Exit --> Inside: PIP true before dwell time
    Pending_Exit --> Outside: PIP false for dwell time, emit EXIT
```

## Sample Code

A geofence service core that uses an R-tree to find candidate fences, then tracks per-device state to emit enter and exit events.

```python
from shapely.geometry import Point, Polygon
from shapely.strtree import STRtree  # R-tree style index over fence bounding boxes

# Fence polygons use (lon, lat) order, matching GeoJSON
fences = {
    "downtown": Polygon([(-122.42, 37.77), (-122.40, 37.77),
                         (-122.40, 37.79), (-122.42, 37.79)]),
    "airport":  Polygon([(-122.40, 37.60), (-122.36, 37.60),
                         (-122.36, 37.63), (-122.40, 37.63)]),
}
names = list(fences)
tree = STRtree([fences[n] for n in names])

inside_by_device: dict[str, set[str]] = {}  # per-device state (use Redis in production)

def on_location(device_id: str, lon: float, lat: float):
    pt = Point(lon, lat)
    # The tree prunes by bounding box; the predicate runs the exact point-in-polygon test
    now = {names[i] for i in tree.query(pt, predicate="intersects")}
    prev = inside_by_device.get(device_id, set())
    inside_by_device[device_id] = now
    # Events come from the transition between previous and current membership
    return ([("enter", f) for f in sorted(now - prev)] +
            [("exit", f) for f in sorted(prev - now)])

print(on_location("car-1", -122.41, 37.78))  # [('enter', 'downtown')]
print(on_location("car-1", -122.41, 37.785)) # []  (still inside, no event)
print(on_location("car-1", -122.50, 37.78))  # [('exit', 'downtown')]
```

## Suppress boundary chatter

A noisy location can alternate across a fence every few seconds. Use a signed distance in meters, positive inside, and require three meters of separation before changing state. This intentionally delays transitions near the boundary.

```python
inside = False
for d in [-5, 1, -1, 4, -2, 2, -4]:
    if (not inside and d >= 3) or (inside and d <= -3):
        inside = not inside
        print(d, inside)
```

```text
4 True
-4 False
```

## Common Interview Questions

- How would you design a geofencing system that can evaluate millions of location updates per second against tens of thousands of geofences?
- Explain how you would handle GPS jitter near a geofence boundary to prevent false enter/exit events.
- When would you choose client-side geofencing (mobile OS APIs) vs. server-side geofencing?
- How would you implement dynamic geofences that change shape in real time, like surge pricing regions?
- Describe the data flow from a driver's GPS update to an "entered airport zone" notification in a ride-sharing app.

## Real-World Examples

- **Uber** -- operates tens of thousands of geofences globally for airport pickup/dropoff zones, surge pricing regions, city boundaries, and regulatory compliance areas. Their system uses a spatial index to evaluate millions of driver location updates per second against the active geofence set.
- **Life360** -- uses geofencing to notify family members when someone arrives at or leaves designated places (home, school, work), implementing dwell time and hysteresis to suppress GPS noise near boundaries.
- **Shopify / Retail Apps** -- use geofencing to trigger "welcome" push notifications and personalized offers when customers enter the vicinity of a physical store, typically using circular geofences with the mobile OS's built-in APIs.

## Review questions

**1. Why ignore the negative two reading?**

It remains within the hysteresis band after entry. A single uncertain sample should not trigger exit.

**2. What can this policy miss?**

A genuine shallow visit or rapid crossing may never pass the threshold. Tune it against location error and product needs.

## Useful Links

- [Wikipedia -- Point in Polygon](https://en.wikipedia.org/wiki/Point_in_polygon)
- [PostGIS -- ST_Contains (point-in-polygon)](https://postgis.net/docs/ST_Contains.html)
- [Apple Developer -- Monitoring Geofence Regions](https://developer.apple.com/documentation/corelocation/monitoring_the_user_s_proximity_to_geographic_regions)
- [Android -- Geofencing API](https://developer.android.com/develop/sensors-and-location/location/geofencing)
- [Uber Engineering -- Geofencing at Scale](https://www.uber.com/blog/engineering/)
