-- Extensions used by the operational database.
-- Creating them needs superuser rights, so migrations run as the bootstrap user (see ADR-0004).
-- pgTAP is a test tool and is not part of the schema.

-- PostGIS stays in the public schema: it cannot be moved to another schema after
-- installation, and its types and functions are then found without a schema prefix.
CREATE EXTENSION postgis;
CREATE EXTENSION postgis_raster;  -- required by h3_postgis
CREATE EXTENSION h3;
CREATE EXTENSION h3_postgis;

-- GiST support for plain equality, needed by WITHOUT OVERLAPS constraints on text keys.
CREATE EXTENSION btree_gist;

-- Query statistics. The library is preloaded in postgresql.conf.
CREATE EXTENSION pg_stat_statements;

-- pg_partman is installed in its own schema, as its documentation recommends.
CREATE SCHEMA partman;
CREATE EXTENSION pg_partman SCHEMA partman;
