# ADR-0002: PostgreSQL 18 on the PostGIS image as the operational database

- **Status:** Accepted
- **Date:** 2026-12-03

## Context
The operational database needs spatial types (PostGIS), hexagonal zoning (h3-pg), partition management (pg_partman) and in-database tests (pgTAP). PostgreSQL 19 was released on 2026-11-19. The setup must run on a laptop with a 2 GB container limit and be rebuilt identically on a clean machine.

## Options considered

**Major version**

| Option | Pros | Cons |
|---|---|---|
| PostgreSQL 19 | Newest features, longest support window | Two weeks old. Official PostGIS images for 19 exist only as beta. Extension packages lag behind a new major |
| PostgreSQL 18 | Stable extension ecosystem, all packages available from PGDG | Not the newest major; an upgrade to 19 is needed later |

**Image**

| Option | Pros | Cons |
|---|---|---|
| `postgis/postgis` + PGDG packages | Maintained by the PostGIS project, Debian based, extensions install with apt | Patch releases arrive a little later than the plain `postgres` image |
| `postgres` + install PostGIS ourselves | Gets PostgreSQL patch releases first | More build steps, more to maintain |
| Third-party bundled images | One image with everything | Unclear update policy, harder to audit |

## Decision
PostgreSQL 18 (18.7) on `postgis/postgis:18-3.6`, pinned by digest, with h3-pg, pg_partman and pgTAP installed from PGDG at exact package versions. The base image's automatic PostGIS init script is removed, so all extensions are created by migrations.

## Consequences
- The PostGIS base image still ships PostgreSQL 18.6, while 18.7 (released 2026-11-12, with security fixes) is out. The extension packages require the newer minor release, so the image upgrades the server to 18.7 during the build. A minor upgrade only replaces binaries, so this is safe. All PostgreSQL packages (server, client, libpq) are pinned explicitly, because a transitive dependency would otherwise change the server version without any visible change in the Dockerfile.
- The move to PostgreSQL 19 is planned as a separate step with a written upgrade runbook (logical replication; DDL and sequences are not replicated and must be handled separately).
- PGDG can drop old package versions from its repository. A rebuild may then fail and the pins must be bumped. This is intentional: a failed build is better than a silent version change.
- **At 100x volume we would change:** run on a dedicated host or a managed service with memory settings sized for that host, put PgBouncer in front, add a streaming replica and tested PITR backups, and build the image in CI and push it to a registry instead of building locally.
