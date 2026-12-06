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
CREATE EXTENSION btree_gist;

\echo '== Extensions available to the migrations'
SELECT extname, extversion FROM pg_extension ORDER BY extname;

\echo '== H3 cell (resolution 8) for Stockholm city centre'
-- The migrations use h3_latlng_to_cell(point, int), where the point is (longitude, latitude).
-- The PostGIS variant h3_lat_lng_to_cell(geometry, int) is deprecated since h3-pg 4.2.3
-- and prints a notice, so it is only used here to cross-check the point order.
SELECT h3_latlng_to_cell(point(18.0686, 59.3293), 8) AS h3_cell;

-- Fail the check if H3 does not return the expected cell, or if both functions disagree.
DO $$
DECLARE
    from_point    text := h3_latlng_to_cell(point(18.0686, 59.3293), 8)::text;
    from_geometry text := h3_lat_lng_to_cell(ST_SetSRID(ST_MakePoint(18.0686, 59.3293), 4326), 8)::text;
BEGIN
    IF from_point IS DISTINCT FROM '8808866189fffff' OR from_geometry IS DISTINCT FROM from_point THEN
        RAISE EXCEPTION 'Unexpected H3 cell for Stockholm centre: point %, geometry %',
            from_point, from_geometry;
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
