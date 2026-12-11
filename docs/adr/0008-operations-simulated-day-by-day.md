# ADR-0008: Operations simulated day by day with strip routing

- **Status:** Accepted
- **Date:** 2026-12-10

## Context
Every parcel needs tours, stops, planned and actual arrival times and one or more delivery attempts. KPIs such as on-time rate, ETA error and stops per route-hour come from these times, so they must follow from how routes are built, not be drawn at random. A failed attempt becomes work for the next operating day, and capacity is limited per hub and wave. The simulation runs on a laptop for 2.3 million parcels.

## Options considered

| Option | Pros | Cons |
|---|---|---|
| Draw outcomes per parcel (on time or not) from target rates | Fast, KPIs hit their targets exactly | Times and KPIs are not connected; no story can come out of the data, it can only be put in |
| Day-by-day loop: Python plans capacity, SQL builds the day set-based, routes by the strip method | Times follow from stops, distances, door times, weather and load; re-deliveries and capacity carry over between days; each day is a handful of set-based statements | 131 sequential days take about 15 minutes; routes are a heuristic, not optimised |
| Route every tour with a solver (VROOM on OSRM) | Most realistic routes and times | Routing server in every run and in CI, about 31,000 tours to solve, far slower |

## Decision
A day-by-day loop. For each operating day the capacity planner (`capacity.py`) decides tours per zone, wave and vehicle type; SQL (`generator/sql/simulate_day_*.sql`) cuts each zone's stops into tours along east-west strips, orders each tour by window and strip (alternating direction), and computes times as running sums: driving from OSRM-calibrated detour factors and speeds (ADR-0006) with congestion, door times from lognormal distributions, a tour speed factor of the day, weather and darkness. Planned times (the ETA) use expected values, actual times the random draws.

## Consequences
- The first version ordered stops by window and geohash. Tours swept their area once per window (six windows) and drove 2.4 minutes per stop; on-time was 48%. Strip routing and fewer window groups brought driving to 1.6 minutes per stop.
- The simulation exposed that 2-hour evening windows cannot be met with about 73 stops per tour: the company profile moved to 3-hour windows. Normal-day results: on-time 91%, 13.6 stops per route-hour (vans), ETA error P50 10.5 and P90 37.7 minutes.
- Express parcels booked during a wave are served 20 minutes after booking at the earliest. The courier waits, and the wait delays all later stops of the tour (a running maximum over the stops). The first version did not carry the wait forward; a consistency test on the generated data found 1,275 stops that ended after their tour.
- Early deliveries count as not on time.
- **At 100x volume we would change:** solve routes with a vehicle routing solver per zone and wave in parallel workers, and run days of different regions in parallel; the day order only matters within one network.
