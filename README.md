# Nordlane Parcel Data Platform

A reproducible data platform for Nordlane Parcel, a fictional last-mile parcel carrier operating in Stockholm, Sweden.

**Status:** Phase 1 in progress.

## Dashboards

**[Open the live report](https://datastudio.google.com/reporting/75b4290e-3168-48f9-b067-e68f40d6fecc)**
(Data Studio on BigQuery, no login needed). Build notes and check queries:
[bi/data-studio](bi/data-studio/README.md).

![Operations overview](docs/images/005-data-studio-overview-page-1.png)

![Zones and capacity](docs/images/006-data-studio-zones-page-2.png)

What the data shows (September 2025 to January 2026, all synthetic):

- **Black Friday overloaded one zone.** Västerort fell from 96.6% on-time a week
  earlier to 43.0%, with about 149 stops per evening van tour; on-time holds near 89%
  up to about 80 stops per tour.
- **Distance, not the city centre, makes parcels late.** The far suburbs miss their
  time windows by arriving late (Huddinge 22.3% late), while the inner city misses
  them by arriving early (Norra innerstaden 13.6% early).
- **Snow hits the far suburbs hardest.** On the heavy snow day (2 January 2026)
  Nacka and Huddinge fell to about 30% on-time, while the inner city stayed at 83 to
  92%. On dark evenings, rain costs 3.5, snow 12.2 and heavy snow 26.4 points of
  on-time against dry days.

## Scope

- **PostgreSQL 18 + PostGIS + H3** as the operational database (migrations, partitioning, pgTAP tests)
- **AWS serverless, emulated with LocalStack:** a TypeScript Lambda exports data to an S3 data lake as Parquet
- **BigQuery** as the main warehouse (dbt, partitioning, clustering, cost control), with **DuckDB** as the local and CI copy
- **Apache Airflow** runs extract, load, dbt and quality checks, with idempotent backfills
- **Data Studio** (formerly Looker Studio; online, on BigQuery) and **Metabase** (offline, on DuckDB) dashboards
- Synthetic operational data built on real open data (OpenStreetMap, SCB, GeoNames, Open-Meteo), with no personal data

Architecture diagram and quick start follow as the build progresses.

## Note

Nordlane Parcel is a fictional company. All customers, orders and parcels are synthetic.
