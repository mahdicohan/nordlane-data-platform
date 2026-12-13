# Privacy and access

All data in this platform is synthetic, but it is handled as if recipients and couriers were real people. This page lists what is stored, what may leave the operational database, who can read what, and how long data is kept.

## Personal data in the operational database

| Data | Stored as | Notes |
|---|---|---|
| Recipient | `recipient_id`, exact location, H3 cell, zone, dwelling type | No name, phone number, email or personal ID number (personnummer) anywhere. The exact location is needed for routing only. |
| Courier | `courier_id`, code `CR-0001`, home hub, contract type, dates | No names or personal data. |
| Courier device events | Event type and time, GPS position near the stop | A delivery event is recorded at the recipient's door, so its position counts as recipient location. |
| Retailers | Synthetic company names | Companies, not people. |

Hubs and lockers have exact coordinates. They are business sites (lockers stand at real supermarkets, fuel stations and stations from OpenStreetMap), not personal data.

## What leaves the database

Exports read only the views in the `export` schema ([ADR-0010](adr/0010-lake-export-with-lambda-and-parquet.md)). The views decide which columns leave:

- Recipients leave with their H3 cell (resolution 9, about 0.1 km2) and postal code, never with coordinates.
- Event positions leave as an H3 cell.
- Everything downstream (lake, BigQuery, DuckDB, dashboards) therefore holds no exact recipient location.

pgTAP tests fail the build if a coordinate column appears in an export view other than hubs and lockers, if the recipient view gets another column, or if the exporter role can read `ops.recipient`.

## Who can read what

| Role or login | Type | Access | Used by |
|---|---|---|---|
| `nordlane_admin` | Login, superuser | Everything | Database setup, migrations (Flyway), geo import, the generator |
| `nordlane_reader` | Group | `SELECT` on `ref` and `ops` | Reserved for analysts and BI on the operational database |
| `nordlane_writer` | Group | Reader plus `INSERT`, `UPDATE`, `DELETE` on `ref` and `ops` | Reserved for ingestion services (Phase 2) |
| `nordlane_exporter` | Group | `SELECT` on the `export` views only | Lake export |
| `nordlane_export` | Login, member of `nordlane_exporter` | As its group; queries stop after 10 minutes | The export Lambda function |
| Google account (Application Default Credentials) | User credentials, no key file | BigQuery in project `nordlane-data` | `task bq:load` on a developer machine |

Each service gets its own login with its group's rights when the service is added. Passwords live in `.env` (never in Git or migrations) and reach commands as environment variables. `.env` and key files are listed in `.gitignore`, and the pre-commit hooks scan for secrets. PostgreSQL listens on localhost only and requires SCRAM passwords for network connections.

## Retention

| Where | Kept | How |
|---|---|---|
| `ops.parcel_event` | Monthly partitions by ingestion time | Old months can be detached and archived per partition; automatic retention is not configured yet. |
| Data lake (S3 or `data/lake`) | Until reset | Rebuilt from the database with `task lake:reset` and `task lake:export`. LocalStack keeps nothing after a restart. |
| BigQuery `nordlane_raw` | 60 days after loading | Sandbox default; `task bq:load` rebuilds it from the lake. Dataset location `EU`. |

## Known gaps and how production would differ

- **The generator and migrations run as the superuser.** The generator truncates tables with `RESTART IDENTITY` and runs `ANALYZE`, which need table and sequence ownership. The fix is an owner role without login that owns all objects, used by Flyway and the generator through `SET ROLE`, with the superuser kept for creating the database. Planned for Phase 2.
- **Export credentials are Lambda environment variables.** On AWS they would come from Secrets Manager, rotated, with the function in the same network as the database.
- **BigQuery is loaded with a developer's Google account.** In production a service account would load, with BigQuery Job User on the project and BigQuery Data Editor on `nordlane_raw` only, using workload identity instead of key files.
- **No automatic retention.** Production would set pg_partman retention for the event log and expiry on raw BigQuery tables to match the agreed retention periods.
