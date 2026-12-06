-- Group roles and schemas.
-- Services log in with their own users, created when each service is added and
-- granted one of these groups, so privileges are managed in one place.

-- Roles belong to the whole cluster, not to this database. They can already exist,
-- for example after the database was dropped and created again.
DO $$
BEGIN
    IF NOT EXISTS (SELECT FROM pg_catalog.pg_roles WHERE rolname = 'nordlane_reader') THEN
        CREATE ROLE nordlane_reader NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT FROM pg_catalog.pg_roles WHERE rolname = 'nordlane_writer') THEN
        CREATE ROLE nordlane_writer NOLOGIN;
    END IF;
END
$$;

COMMENT ON ROLE nordlane_reader IS 'Read-only access to ref and ops (exports, BI, analysts)';
COMMENT ON ROLE nordlane_writer IS 'Read and write access to ref and ops (data loader, ingestion API)';

GRANT nordlane_reader TO nordlane_writer;

-- Only granted roles may connect. The database name comes from the environment.
DO $$
BEGIN
    EXECUTE format('REVOKE ALL ON DATABASE %I FROM PUBLIC', current_database());
    EXECUTE format('GRANT CONNECT ON DATABASE %I TO nordlane_reader', current_database());
END
$$;

CREATE SCHEMA ref;
COMMENT ON SCHEMA ref IS 'Reference data: municipalities, zones, hubs, lockers, retailers, services and prices';

CREATE SCHEMA ops;
COMMENT ON SCHEMA ops IS 'Operational data: orders, parcels, tours, stops and events';

GRANT USAGE ON SCHEMA ref, ops TO nordlane_reader;

-- Privileges for tables that later migrations create. Without these, each new
-- table would need its own GRANT statements and one could easily be missed.
ALTER DEFAULT PRIVILEGES IN SCHEMA ref, ops
    GRANT SELECT ON TABLES TO nordlane_reader;
ALTER DEFAULT PRIVILEGES IN SCHEMA ref, ops
    GRANT INSERT, UPDATE, DELETE ON TABLES TO nordlane_writer;
ALTER DEFAULT PRIVILEGES IN SCHEMA ref, ops
    GRANT USAGE, SELECT ON SEQUENCES TO nordlane_writer;
