-- Smoke test for the database image.
-- Installs every required extension inside a transaction, prints versions,
-- then rolls back. The real installation happens in the migrations.

\echo '== Server version'
SELECT version();

\echo '== Extensions already installed (expected: plpgsql only)'
SELECT extname, extversion FROM pg_extension ORDER BY extname;

BEGIN;
CREATE EXTENSION postgis;
CREATE EXTENSION postgis_raster;  -- required by h3_postgis
CREATE EXTENSION h3;
CREATE EXTENSION h3_postgis;
CREATE SCHEMA partman;
CREATE EXTENSION pg_partman SCHEMA partman;
CREATE EXTENSION pgtap;
CREATE EXTENSION pg_stat_statements;

\echo '== Extensions available to the migrations'
SELECT extname, extversion FROM pg_extension ORDER BY extname;

\echo '== H3 cell (resolution 8) for Stockholm city centre'
-- h3_lat_lng_to_cell(geometry, int) comes from h3_postgis and prints a deprecation
-- notice in h3-pg 4.x. The new name h3_latlng_to_cell does not accept a geometry
-- here (it returned no value), so the old name stays until h3-pg 5.
SELECT h3_lat_lng_to_cell(ST_SetSRID(ST_MakePoint(18.0686, 59.3293), 4326), 8) AS h3_cell;

-- Fail the check if H3 does not return the expected cell.
DO $$
DECLARE
    cell text := h3_lat_lng_to_cell(ST_SetSRID(ST_MakePoint(18.0686, 59.3293), 4326), 8)::text;
BEGIN
    IF cell IS DISTINCT FROM '8808866189fffff' THEN
        RAISE EXCEPTION 'Unexpected H3 cell for Stockholm centre: %', cell;
    END IF;
END
$$;
ROLLBACK;

\echo '== Key settings'
SELECT name, setting, unit
FROM pg_settings
WHERE name IN ('shared_buffers', 'work_mem', 'shared_preload_libraries',
               'TimeZone', 'jit', 'data_checksums', 'wal_level')
ORDER BY name;
