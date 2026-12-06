# ADR-0004: Flyway for database migrations

- **Status:** Accepted
- **Date:** 2026-12-05

## Context
The operational schema (extensions, roles, schemas, tables, constraints, triggers) must be created the same way on every laptop and in CI, and every change after that must be versioned and reviewed in a pull request. The schema uses PostgreSQL-specific features (PostGIS, H3, WITHOUT OVERLAPS, triggers), so migrations should be plain SQL. The tool must be free and run in Docker.

## Options considered

| Option | Pros | Cons |
|---|---|---|
| Flyway Community | Plain SQL files with a version in the name, checksums detect edited migrations, history table in the database, one Docker image, widely known | Forward-only in the free edition (undo scripts are a paid feature). JVM image is larger than the alternatives |
| Sqitch | Changes form a dependency graph instead of a numbered list, deploy, revert and verify script per change, uses psql directly | Three files per change, smaller user base, more ceremony for a small team |
| Atlas | Declarative: the desired schema is written down and Atlas plans the SQL, built-in lint for destructive changes | Several features need a paid plan or a login, generated SQL must still be reviewed, support for extension-heavy schemas (PostGIS, H3, triggers) needs more manual work |

## Decision
Flyway Community 13.13.0 (image `flyway/flyway:13.13.0-alpine`, pinned by digest) with versioned SQL migrations in `db/migrations`, run as a one-off container through `task db:migrate`. Plain SQL keeps every PostgreSQL feature available, and the history table with checksums is enough control for one repository.

## Consequences
- Migrations are forward-only. A mistake in an applied migration is fixed with a new migration, never by editing the old file; Flyway refuses to run when a checksum changes. Run `task db:validate` to check this.
- `flyway clean` is disabled, so the tool cannot drop the schema. A full reset uses `task reset`, which deletes the volume.
- The history table lives in its own `flyway` schema, so readers and exports never see it.
- Creating PostGIS and the other extensions needs superuser rights, so locally the migrations run as the bootstrap superuser. Tables are owned by that user, and the group roles `nordlane_reader` and `nordlane_writer` get access through default privileges. In production a platform admin would create the extensions once, and migrations would run as a dedicated owner role without superuser rights.
- During a migration Flyway puts its own schema first in `search_path`. Objects created without a schema name land there, so every statement names its schema, including `CREATE EXTENSION ... SCHEMA public`. V1 checks where the extensions ended up.
- Roles belong to the cluster, not to the database, so the role migration only creates them if they are missing.
- The `afterConnect` callback in `db/migrations` sets `lock_timeout = '10s'` on every Flyway connection, so a migration that waits for a lock fails instead of blocking the queries queued behind it.
- Versions are plain integers (`V1`, `V2`, ...). With several people working in parallel, two branches can pick the same number; a team would then switch to timestamp versions.
- **At 100x volume we would change:** run migrations as their own pipeline job before each deployment, and use expand and contract changes on large tables: `CREATE INDEX CONCURRENTLY` in a migration that runs outside a transaction, constraints added as `NOT VALID` and validated in a later migration, and backfills in batches instead of one large `UPDATE`.
