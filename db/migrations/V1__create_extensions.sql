-- Extensions used by the operational database.
-- Creating them needs superuser rights, so migrations run as the bootstrap user (see ADR-0004).
-- pgTAP is a test tool and is not part of the schema.

-- Every extension names its schema. Without it, CREATE EXTENSION uses the first
-- schema in search_path, and during a migration Flyway puts its own schema first.
-- PostGIS cannot be moved to another schema after installation.
CREATE EXTENSION postgis SCHEMA public;
CREATE EXTENSION postgis_raster SCHEMA public;  -- required by h3_postgis
CREATE EXTENSION h3 SCHEMA public;
CREATE EXTENSION h3_postgis SCHEMA public;

-- GiST support for plain equality, needed by WITHOUT OVERLAPS constraints on text keys.
CREATE EXTENSION btree_gist SCHEMA public;

-- Query statistics. The library is preloaded in postgresql.conf.
CREATE EXTENSION pg_stat_statements SCHEMA public;

-- pg_partman is installed in its own schema, as its documentation recommends.
CREATE SCHEMA partman;
CREATE EXTENSION pg_partman SCHEMA partman;

-- Fail here if any extension still ended up somewhere else.
DO $$
DECLARE
    misplaced text;
BEGIN
    SELECT string_agg(e.extname || ' in ' || n.nspname, ', ') INTO misplaced
    FROM pg_catalog.pg_extension AS e
    JOIN pg_catalog.pg_namespace AS n ON n.oid = e.extnamespace
    WHERE e.extname <> 'plpgsql'
      AND n.nspname <> CASE e.extname WHEN 'pg_partman' THEN 'partman' ELSE 'public' END;
    IF misplaced IS NOT NULL THEN
        RAISE EXCEPTION 'Extensions in an unexpected schema: %', misplaced;
    END IF;
END
$$;
