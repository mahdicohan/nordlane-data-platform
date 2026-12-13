# ADR-0010: Lake export with a Lambda function writing Parquet

- **Status:** Accepted
- **Date:** 2026-12-11

## Context
The warehouse (BigQuery, DuckDB) must not query the operational database directly: analytical scans would compete with operations, and the warehouse needs files it can load and reload. The export must move only what changed since the last run, survive being stopped halfway, and never let personal data leave (exact recipient locations). It runs on a laptop without an AWS account; LocalStack emulates S3 and Lambda.

## Options considered

| Option | Pros | Cons |
|---|---|---|
| Lambda function (TypeScript) reads export views by watermark, writes Parquet to S3 | Serverless pattern used in production; same code runs locally without AWS; one Parquet file per batch, idempotent by file name | A Lambda call is limited to 15 minutes, so large first exports take many calls; batch only sees the latest state of a row |
| DuckDB reads PostgreSQL with its postgres extension and writes Parquet | Very little code, fast | Reads base tables, so column filtering and privileges move into the script; no serverless layer; incremental logic still to write |
| Change data capture (Debezium to Redpanda) | Every change and delete, seconds of delay | A broker, connectors and schema handling to run; planned for Phase 2 |

## Decision
A Lambda function, `nordlane-export`, reads the views of the `export` schema with its own login (`nordlane_export`, member of `nordlane_exporter`, which can read nothing else). Incremental tables are read in (watermark, key) order from the last saved position, in batches of 250,000 rows; reference tables are copied in full. Each batch becomes one Parquet file in `s3://nordlane-lake/raw/<table>/`, named after the last row's position, and the position is saved in `_state/<table>.json` after the file. `LAKE_BACKEND=local` runs the same code with Node and writes to `data/lake`, which CI uses.

## Consequences
- Exporting the same rows again overwrites the same file, so a run that stopped between file and state does not create duplicates.
- Rows changed in the last minute wait for the next run: a transaction that started before a newer one but commits after it would otherwise be skipped. `EXPORT_SETTLE_SECONDS` changes the wait; CI sets 0 because it exports right after generating, with no other writers.
- A table without rows gets one empty Parquet file with its columns, so readers of the lake see an empty table instead of a missing one.
- Recipients leave without coordinates (H3 cell, postal code); event positions leave as an H3 cell.
- Timestamps are read as text, so the saved position keeps microseconds; Parquet stores milliseconds. Dates stay strings and are cast in warehouse staging.
- The generator rewrites history (new runs reuse old event times), so after `task gen:build` the lake is cleared with `task lake:reset` and exported again.
- Credentials are Lambda environment variables. On AWS they would come from Secrets Manager.
- **At 100x volume we would change:** export partitions in parallel (one call per month of the event log), put PgBouncer between the functions and PostgreSQL, and move the high-volume tables to change data capture.
