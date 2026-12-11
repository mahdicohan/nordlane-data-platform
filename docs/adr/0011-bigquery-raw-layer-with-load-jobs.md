# ADR-0011: BigQuery raw layer loaded with load jobs

- **Status:** Accepted
- **Date:** 2026-12-11

## Context
The lake holds Parquet files per table (ADR-0010). BigQuery is the main warehouse and runs in the sandbox: no billing account, so no Cloud Storage, no DML (`INSERT`, `MERGE`), and tables and partitions expire after 60 days. Loading must be safe to repeat and must not need a bookkeeping table, which the sandbox could not update.

## Options considered

| Option | Pros | Cons |
|---|---|---|
| Load jobs from the lake files, one job per file with a deterministic job ID | Free; no DML; job IDs are unique per project, so a file loaded before is recognised and skipped | Raw tables keep every exported version of a row; the latest is chosen in staging |
| External tables over the files | No copy in BigQuery | Needs Cloud Storage, which needs billing; slower queries |
| DuckDB or a script inserting rows | One tool for both warehouses | `INSERT` is DML, not allowed in the sandbox; streaming inserts are not free |

## Decision
`nordlane-load-bigquery` (warehouse/loader) lists the lake files and starts one load job per new file into dataset `nordlane_raw` (location `EU`). The job ID is a hash of the file name and its checksum. Before loading, the loader looks the ID up: a finished job means the file is already loaded, a running job is awaited, a failed job is retried under a new ID. Incremental tables are appended; reference tables (one file each) are replaced with `WRITE_TRUNCATE`. Appended tables are partitioned by load day and clustered by their join and filter columns (`parcel_event` by `tracking_code`, `event_time`).

## Consequences
- Partitioning is by load day, not by event time: with event-time partitions the whole data window (September 2025 to January 2026) would be older than 60 days and expire at once.
- Tables still expire 60 days after loading. `task bq:load` rebuilds `nordlane_raw` from the lake at any time.
- BigQuery keeps job history for about six months, so the skip check covers repeated runs within that time; a reload after that would append duplicates, which staging removes like any other repeated version.
- Authentication uses Application Default Credentials from `gcloud auth application-default login`. No key files exist, and CI does not load into BigQuery; it tests the loader logic only.
- **At 100x volume we would change:** write the lake to Cloud Storage and load with one job per table and wildcard URI (or use external tables), partition by event date with a billing account, and let the orchestrator track loaded files.
