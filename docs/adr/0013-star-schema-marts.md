# ADR-0013: Star schema marts with one fact per business process

- **Status:** Accepted
- **Date:** 2026-12-13

## Context
Dashboards and KPIs (on-time rate, first-attempt success, ETA error, cost per parcel, returns) need one shared model on BigQuery and DuckDB. The processes happen at different grains: a parcel is booked once, attempted one or more times, visited as a stop on a tour, and may be returned. Cost belongs to tours, revenue to parcels.

## Options considered

| Option | Pros | Cons |
|---|---|---|
| Star schema: one fact per process (parcel, attempt, stop, tour, return, event) and shared dimensions | Each fact has one clear grain, so sums are correct; dimensions are reused; familiar to BI tools and analysts | More tables; some metrics need two facts (cost per delivered parcel) |
| One wide table per parcel (one big table) | Simple for a single dashboard; no joins | Tour cost and stop ETA do not fit the parcel grain: either repeated (double counting) or squeezed into arrays |
| Report queries straight on staging | No extra models | Every dashboard repeats the business rules; numbers drift apart |

## Decision
Star schema in `nordlane_marts`: dimensions `dim_date`, `dim_zone`, `dim_retailer`, `dim_service`, `dim_vehicle_type`, `dim_courier`; facts `fct_parcel` (accumulating snapshot: booking, first attempt, final state, return, revenue), `fct_delivery_attempt`, `fct_stop` (ETA error), `fct_tour` (route hours and cost), `fct_parcel_return` and `fct_parcel_event`. Facts carry an integer `date_key` (YYYYMMDD), used for joins and, on BigQuery, for monthly integer-range partitions (ADR-0012).

Cost assumptions (courier hourly cost, shift hours, vehicle day rates and cost per km, partner price, handling cost) and KPI ranges come from the company profile through dbt seeds, written by `task dbt:seeds`. A test fails when the committed seeds and the profile differ. A vehicle's day rate is shared by its tours of that day, so the total equals one day rate per vehicle and day, as in the generator checks.

## Consequences
- KPIs are computed from `kpi_daily`, which stores additive numerators and denominators per day and zone; definitions are in the [metric catalogue](../metric-catalogue.md).
- `fct_parcel` changes as parcels move on (no history inside the row). History of slowly changing attributes (retailer tier, courier hub) is a Phase 2 topic (SCD2 snapshots).
- The courier dimension holds codes and contract facts only, no personal data (see privacy-and-access.md).
- **At 100x volume we would change:** build `fct_parcel` incrementally from recent attempts and events instead of in full, and pre-aggregate daily KPI tables for dashboards instead of scanning the facts.
