# Nordlane Parcel Data Platform

A reproducible data platform for Nordlane Parcel, a fictional last-mile parcel carrier operating in Stockholm, Sweden.

**Status:** Phase 1 in progress.

## Scope

- **PostgreSQL 18 + PostGIS + H3** as the operational database (migrations, partitioning, pgTAP tests)
- **AWS serverless, emulated with LocalStack:** a TypeScript Lambda exports data to an S3 data lake as Parquet
- **BigQuery** as the main warehouse (dbt, partitioning, clustering, cost control), with **DuckDB** as the local and CI copy
- **Apache Airflow** runs extract, load, dbt and quality checks, with idempotent backfills
- **Looker Studio** (online, on BigQuery) and **Metabase** (offline, on DuckDB) dashboards
- Synthetic operational data built on real open data (OpenStreetMap, SCB, GeoNames, Open-Meteo), with no personal data

Architecture diagram, quick start and dashboards follow as the build progresses.

## Note

Nordlane Parcel is a fictional company. All customers, orders and parcels are synthetic.
