# ADR-0012: dbt Core 1.12 on DuckDB and BigQuery

- **Status:** Accepted
- **Date:** 2026-12-13

## Context
The same models must run on BigQuery (main warehouse, sandbox without billing) and on DuckDB (local development, CI, offline dashboards). BigQuery reads the raw tables loaded from the lake (ADR-0011); DuckDB reads the same Parquet files directly. The sandbox allows no DML (`INSERT`, `MERGE`), and time-unit partitions older than 60 days expire as soon as they are written.

## Options considered

| Option | Pros | Cons |
|---|---|---|
| dbt Core 1.12 (Python) with dbt-duckdb and dbt-bigquery | Mature adapters; DuckDB extensions (httpfs) for reading S3; Airflow integration through Cosmos | Slower parsing than the new engine |
| dbt v2 (Rust engine) with its built-in DuckDB driver | Fast; DuckDB built in | The built-in DuckDB driver cannot load extensions, so it cannot read the lake over S3; orchestration integrations are still catching up |
| BigQuery only (SQL scripts or Dataform) | One engine, no portability concerns | No free offline path, CI would need Google credentials |

## Decision
dbt Core 1.12 with dbt-duckdb (DuckDB 1.5) and dbt-bigquery in `warehouse/dbt`. Sources point at `nordlane_raw` on BigQuery and at `read_parquet` over the lake on DuckDB, so models are written once. Staging models are views that keep the latest version per key and remove duplicate events; macros cover the few engine differences (local dates, timestamp types). Models land in `nordlane_staging`, `nordlane_intermediate` and `nordlane_marts` on both engines. CI runs `dbt build` on DuckDB against two weeks of generated data.

## Consequences
- DuckDB stays on 1.5: DuckDB 2.0 changed the database file format, and the offline dashboards read the DuckDB file. 1.5 is supported until March 2027.
- BigQuery uses table and view materializations only. Fact tables will be partitioned by an integer `date_key` (integer-range partitions do not expire by age like date partitions do in the sandbox), clustered by `date_key`.
- Incremental models run incrementally on DuckDB (with a lookback window for late events) and as full tables on BigQuery, where the sandbox has no `MERGE`. A test checks that an incremental run and a full rebuild give the same rows.
- Every query on BigQuery has a 20 GB limit (`maximum_bytes_billed`), so a mistake cannot use up the free monthly quota.
- **At 100x volume we would change:** with a billing account, partition facts by event date, run incremental models with `insert_overwrite` on recent partitions in BigQuery too, and materialise staging as tables so deduplication is not repeated on every query.
