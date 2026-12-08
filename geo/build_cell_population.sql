-- Residents per H3 cell, in two steps:
-- 1. The SCB 1 km grid gives the spread: each square's residents are split between
--    the cells it overlaps, by share of area.
-- 2. Official totals give the level: the cells of each member area (city district or
--    municipality) are scaled so that their sum equals the area's official population.
--    Step 1 alone leaks residents across borders (a square on the Stockholm-Solna
--    border is split by area, not by where people live) and loses coastal land that
--    the generalised SCB borders cut off.
-- Runs in one transaction and can be repeated.

\set ON_ERROR_STOP on
BEGIN;

CREATE TEMP TABLE square ON COMMIT DROP AS
SELECT p.population,
       ST_Transform(ST_MakeEnvelope(p.east_m, p.north_m, p.east_m + 1000, p.north_m + 1000, 3035), 4326) AS geom
FROM geo_import.population_grid AS p
WHERE p.population > 0;
CREATE INDEX ON square USING gist (geom);
ANALYZE square;

CREATE TEMP TABLE cell_shape ON COMMIT DROP AS
SELECT h3_cell, h3_cell_to_boundary_geometry(h3_cell) AS geom
FROM ref.zone_h3_cell;
CREATE INDEX ON cell_shape USING gist (geom);
ANALYZE cell_shape;

-- Step 1: spread from the grid.
CREATE TEMP TABLE cell_spread ON COMMIT DROP AS
SELECT c.h3_cell,
       SUM(s.population * ST_Area(ST_Intersection(s.geom, c.geom)::geography)
                        / ST_Area(s.geom::geography)) AS residents
FROM cell_shape AS c
JOIN square AS s ON ST_Intersects(s.geom, c.geom)
GROUP BY c.h3_cell;

-- Step 2: one scale factor per member area.
CREATE TEMP TABLE area_factor ON COMMIT DROP AS
SELECT a.area_type, a.area_key, z.zone_code, z.population AS official,
       COALESCE(SUM(cs.residents), 0)::numeric AS from_grid,
       (z.population / NULLIF(SUM(cs.residents), 0))::numeric AS factor
FROM geo_import.cell_area AS a
JOIN geo_import.zone_area AS z USING (area_type, area_key)
LEFT JOIN cell_spread AS cs USING (h3_cell)
GROUP BY a.area_type, a.area_key, z.zone_code, z.population;

-- A factor far from 1 means broken data (wrong file, wrong area), not border effects.
DO $$
DECLARE
    bad text;
BEGIN
    SELECT string_agg(format('%s %s (factor %s)', area_type, area_key, round(factor, 2)), ', ')
    INTO bad
    FROM area_factor
    WHERE factor IS NULL OR factor NOT BETWEEN 0.5 AND 2.0;
    IF bad IS NOT NULL THEN
        RAISE EXCEPTION 'Population grid and official totals disagree too much: %', bad;
    END IF;
END
$$;

UPDATE ref.zone_h3_cell SET population = 0;
UPDATE ref.zone_h3_cell AS z
SET population = round((cs.residents * f.factor)::numeric, 1)
FROM cell_spread AS cs
JOIN geo_import.cell_area AS a USING (h3_cell)
JOIN area_factor AS f USING (area_type, area_key)
WHERE cs.h3_cell = z.h3_cell;

-- How much each area had to be corrected (before COMMIT, which drops the temp tables).
SELECT zone_code, area_type, area_key, official, round(from_grid) AS from_grid, round(factor, 3) AS factor
FROM area_factor
ORDER BY zone_code, area_key;

COMMIT;

SELECT z.zone_code, z.zone_name,
       round(sum(c.population)) AS residents,
       round(sum(c.population) / (ST_Area(z.boundary::geography) / 1e6)) AS residents_per_km2
FROM ref.zone AS z
JOIN ref.zone_h3_cell AS c USING (zone_id)
GROUP BY z.zone_id
ORDER BY z.zone_id;

SELECT round(sum(population)) AS service_area_residents FROM ref.zone_h3_cell;
