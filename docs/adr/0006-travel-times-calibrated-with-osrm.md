# ADR-0006: Travel times calibrated once with OSRM

- **Status:** Accepted
- **Date:** 2026-12-09

## Context
The generator needs realistic driving times between stops and from a hub to its zones, for months of tours. Real road networks make trips longer than the straight line, and how much longer depends on the area: water, one-way streets and bridges matter. The setup must run on a laptop with 8 GB for Docker, and CI must not depend on a 752 MB map download.

## Options considered

| Option | Pros | Cons |
|---|---|---|
| Straight line with one fixed speed | Trivial, no extra tools | Ignores water and street layout; the same speed for Södermalm and Huddinge |
| Calibrate once with OSRM: detour factor, speed and hub drive times per zone | Road-based numbers per zone, generator stays fast and needs no routing server, small output that can be reviewed in a pull request | Times between two specific addresses are estimates, not routes |
| Full routing during generation (OSRM table per tour) | Most realistic times per stop | Routing server needed on every generation and in CI, about 60,000 requests, more memory |
| Valhalla instead of OSRM | Time-dependent and multimodal routing | Heavier to build and run; time-dependent costing needs traffic data we do not have |

## Decision
OSRM 26.11.0 (MLD, car profile) on the OpenStreetMap extract for Sweden of 2026-01-01, clipped to the service area with osmium. For each zone, 20 cells are sampled with probability proportional to residents (fixed seed), and one OSRM table request returns road distance and time between all pairs and from every hub. The medians per zone are written to `geo/derived/travel_calibration.csv`: detour factor, road speed and drive time from the home hub. `task routing:build` recreates the file locally; CI uses the committed file.

## Consequences
- Measured: detour factors 1.40 to 1.89, highest on Södermalm (an island with one-way streets) and in Nacka (1.83, bays and lakes); free-flow speeds about 25 km/h in the inner city and 31 to 42 km/h in the suburbs.
- The measurement also corrected the zone design: Nacka and Lidingö in one zone gave a detour factor of 2.26, so Lidingö became its own zone (ADR-0005).
- Home hubs are checked against the measured drive times. Norra innerstaden and Kungsholmen moved from Hub North to Hub South (14 and 10 minutes instead of 18 and 19). When both terminals are within 20%, as for Lidingö (24 and 22 minutes), sorting capacity decides.
- OSRM times are free-flow. Rush-hour and weather slowdowns come from the company profile and the weather data, not from OSRM.
- Only the car profile is calibrated. Cargo bike speeds come from the company profile.
- The calibration file is derived from OpenStreetMap and is published under ODbL (see `docs/data-sources.md`).
- **At 100x volume we would change:** plan real tours with a route optimiser on top of OSRM (for example VROOM), and learn travel times by hour and road type from the couriers' GPS data instead of using free-flow times.
