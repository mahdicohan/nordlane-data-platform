# ADR-0007: Generator plans in Python, rows built in SQL

- **Status:** Accepted
- **Date:** 2026-12-09

## Context
The generator must create five months of operations for 1.6 million residents: about 2.9 million parcels, their tours and stops, and 15 to 20 million status events. Every number has to come from `config/company_profile.yaml`, the same seed must give the same data on every machine, and the logic that decides volumes and shares must be testable. It runs on a laptop with 8 GB for Docker, and CI should generate a short window in a few minutes.

## Options considered

| Option | Pros | Cons |
|---|---|---|
| Python plans, PostgreSQL builds the rows set-based | Python holds the business arithmetic (daily volume, retailer and service shares) and is unit tested; SQL creates millions of rows with `generate_series` and `ST_GeneratePoints` without moving them through Python; zones and population are already in PostgreSQL | Logic in two languages; SQL parts are tested with pgTAP and data checks instead of pytest |
| Pure Python (numpy), loaded with `COPY` | One language, everything testable with pytest | Every row passes through Python memory; needs numpy and daily chunking for 20 million events; geometry work (points inside cells) would be repeated outside PostGIS |
| Synthetic data library (Faker, SDV) | Ready-made names and distributions | Faker has no business logic; SDV learns from real data, which we do not have. Neither knows tours, time windows or capacity |

## Decision
Python computes the plan: how many parcels per day, zone, service and retailer, and the parameters derived from the profile (for example retailer volume shares in `gen.retailer_volume`). PostgreSQL turns the plan into rows with set-based SQL. Each component has its own random stream derived from the seed (for example `42:retailers`), so a change in one part does not shift the random numbers of another.

## Consequences
- Randomness in SQL will come from hashing the row key with the seed, not from `random()`, so a row's values do not depend on row order or parallel workers. `ST_GeneratePoints` takes the seed as its third argument for the same reason.
- The plan is small and testable: retailer counts and volume shares per tier and segment are checked against the profile in pytest.
- Two kinds of tests are needed: pytest for the plan, pgTAP and KPI range checks for the generated rows.
- The `gen` schema holds generator inputs only. Services and exports do not get access to it.
- **At 100x volume we would change:** generate each day independently in parallel workers and write Parquet straight to object storage, loading PostgreSQL only with the recent operational window.
