# ADR-0005: Delivery zones from city districts and municipalities on an H3 grid

- **Status:** Accepted
- **Date:** 2026-12-06

## Context
Every parcel, stop and locker belongs to one delivery zone. Zones drive capacity planning, hub assignment and most reports, so they must never overlap, must cover the whole service area, and should carry names that people in Stockholm recognise. The service area is Stockholm (11 city districts) and eight neighbouring municipalities.

## Options considered

| Option | Pros | Cons |
|---|---|---|
| Real areas (districts and municipalities), mapped onto H3 cells | Recognisable names (Västerort, Södermalm), follows real borders, no overlaps because each cell belongs to one zone, point lookup is a primary key search | Zone borders are stepped along cell edges, zone sizes differ a lot |
| H3 cells clustered by population into equal-demand zones | Balanced workload per zone, easy to rebalance | Invented zone names and borders that match nothing on the ground, needs a population model first |
| Real area polygons used directly as zones | Exact borders | Overlaps and gaps between sources with different precision (city map vs SCB), point-in-polygon lookups for every stop, no shared grid with demand and travel-time data |

## Decision
Zones are groups of real areas: the city's districts from Stockholms stad open data, and whole neighbouring municipalities from SCB. Each H3 cell at resolution 9 (about 0.1 km2) is assigned to the zone that contains its centre, and `ref.zone_h3_cell` has the cell as its primary key. The zone list lives in `config/company_profile.yaml`; `task geo:build` builds the zones from the downloaded data.

## Consequences
- Cells are generated from the SCB municipalities and the city districts together, so district land outside the generalised SCB border is kept.
- Overlaps are impossible by construction, and a point is assigned to its zone with one H3 calculation and a primary key lookup.
- Where the precise city borders and the generalised SCB borders disagree, a district wins. A cell inside Stockholm that falls between the two goes to the nearest district, so the service area has no holes.
- Borders are accurate to about one cell (edge length roughly 175 m). Resolution 8 (edge about 460 m) was tried first and rejected: Kungsholmen, the smallest zone, kept only 2.4 km2 of its 7.0 km2 district, so many inner-city addresses would have landed in a neighbouring zone. Resolution 9 gives about 7 times more cells, which PostgreSQL handles easily. It is still not precise enough for questions like "which side of this street".
- Zones must also follow the road network, not only the map. The first zone list grouped Nacka and Lidingö as two small eastern municipalities. The travel-time calibration (ADR-0006) showed a median road distance of 2.3 times the straight line inside that zone, because Lidingö is an island reached by road only through Stockholm. Lidingö became its own zone, served from Hub North.
- Zones differ in size and demand (Västerort is the largest). Reports compare zones with rates (on-time rate, stops per route-hour), not totals.
- A change to the zone list rebuilds the zones. Historical reporting on changed zones needs SCD2 zone history in the warehouse.
- **At 100x volume we would change:** with many cities, zone definitions would move from the YAML file into a table owned by the operations team, with validity dates. Street-level questions would use the real polygons, with the cells kept for fast lookup.
