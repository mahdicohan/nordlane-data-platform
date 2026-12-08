-- Builds municipality boundaries, delivery zones and their H3 cells from the
-- imported open data (geo_import) and the zone definitions (geo_import.zone_area).
-- Runs in one transaction and can be repeated: zones are updated by zone_code,
-- cells are replaced.

\set ON_ERROR_STOP on
BEGIN;

-- 1. Municipality boundaries. SCB boundaries are generalised for maps. Inside
--    Stockholm the city's own district borders are used instead (step 4).
UPDATE ref.municipality AS m
SET boundary = ST_Multi(ST_CollectionExtract(ST_MakeValid(ST_Transform(s.geom, 4326)), 3))
FROM geo_import.scb_municipality AS s
WHERE s.municipality_code = m.municipality_code;

DO $$
DECLARE
    missing text;
BEGIN
    SELECT string_agg(municipality_code, ', ') INTO missing
    FROM ref.municipality WHERE boundary IS NULL;
    IF missing IS NOT NULL THEN
        RAISE EXCEPTION 'No SCB boundary for municipalities: %', missing;
    END IF;
END
$$;

-- 2. Member areas of each zone, in WGS 84.
--    Districts come from the city's own map; other municipalities from SCB.
CREATE TEMP TABLE area ON COMMIT DROP AS
SELECT z.area_type, z.area_key, z.zone_code,
       ST_Multi(ST_CollectionExtract(ST_MakeValid(ST_Transform(d.geom, 4326)), 3)) AS geom
FROM geo_import.zone_area AS z
JOIN geo_import.stockholm_district AS d ON d.namn = z.area_key
WHERE z.area_type = 'district'
UNION ALL
SELECT z.area_type, z.area_key, z.zone_code, m.boundary
FROM geo_import.zone_area AS z
JOIN ref.municipality AS m ON m.municipality_code = z.area_key
WHERE z.area_type = 'municipality';

DO $$
DECLARE
    missing text;
BEGIN
    SELECT string_agg(z.area_type || ' ' || z.area_key, ', ') INTO missing
    FROM geo_import.zone_area AS z
    WHERE z.area_type = 'district'
      AND NOT EXISTS (SELECT FROM geo_import.stockholm_district AS d WHERE d.namn = z.area_key);
    IF missing IS NOT NULL THEN
        RAISE EXCEPTION 'Zone definitions reference areas not found in the source data: %', missing;
    END IF;
END
$$;

-- 3. The service area is the union of the SCB municipalities and the city districts,
--    so district land outside the generalised SCB border is not lost.
--    Cells at resolution 9 (must match the constraint on ref.zone_h3_cell).
CREATE TEMP TABLE service_area ON COMMIT DROP AS
SELECT ST_Union(geom) AS geom
FROM (
    SELECT boundary AS geom FROM ref.municipality
    UNION ALL
    SELECT geom FROM area WHERE area_type = 'district'
) AS parts;

CREATE TEMP TABLE cell ON COMMIT DROP AS
SELECT h3_polygon_to_cells(geom, 9) AS h3_cell
FROM service_area;

-- 4. Each cell goes to the member area (and so the zone) that contains its centre.
--    Precedence: a district that contains the centre, then a municipality that
--    contains it, then the nearest district. Districts win because the city's
--    borders are more precise than the generalised SCB borders; the nearest-district
--    rule covers cells inside Stockholm that fall between the two, so there are no holes.
CREATE TEMP TABLE cell_zone ON COMMIT DROP AS
SELECT c.h3_cell, a.area_type, a.area_key, a.zone_code
FROM cell AS c
CROSS JOIN LATERAL (SELECT h3_cell_to_geometry(c.h3_cell) AS centre) AS p
CROSS JOIN LATERAL (
    SELECT area.area_type, area.area_key, area.zone_code
    FROM area
    ORDER BY CASE
                 WHEN area.area_type = 'district' AND ST_Covers(area.geom, p.centre) THEN 1
                 WHEN area.area_type = 'municipality' AND ST_Covers(area.geom, p.centre) THEN 2
                 WHEN area.area_type = 'district' THEN 3
                 ELSE 4
             END,
             area.geom <-> p.centre
    LIMIT 1
) AS a;

-- 5. Zone polygons: the union of their cells, clipped to the service area.
CREATE TEMP TABLE zone_shape ON COMMIT DROP AS
SELECT cz.zone_code,
       ST_Multi(ST_CollectionExtract(ST_MakeValid(
           ST_Intersection(ST_Union(h3_cell_to_boundary_geometry(cz.h3_cell)), sa.geom)), 3)) AS boundary
FROM cell_zone AS cz
CROSS JOIN service_area AS sa
GROUP BY cz.zone_code, sa.geom;

-- 6. Write the reference tables. Zone ids follow the order in the config on the first build.
INSERT INTO ref.zone (zone_code, zone_name, home_hub_code, boundary)
SELECT DISTINCT ON (z.zone_order) z.zone_code, z.zone_name, z.home_hub_code, s.boundary
FROM geo_import.zone_area AS z
JOIN zone_shape AS s USING (zone_code)
ORDER BY z.zone_order
ON CONFLICT (zone_code) DO UPDATE SET
    zone_name = EXCLUDED.zone_name,
    home_hub_code = EXCLUDED.home_hub_code,
    boundary = EXCLUDED.boundary;

DELETE FROM ref.zone_h3_cell;
INSERT INTO ref.zone_h3_cell (h3_cell, zone_id)
SELECT cz.h3_cell, z.zone_id
FROM cell_zone AS cz
JOIN ref.zone AS z USING (zone_code);

-- The member area of each cell, used to scale the population to official totals.
DELETE FROM geo_import.cell_area;
INSERT INTO geo_import.cell_area (h3_cell, area_type, area_key)
SELECT h3_cell, area_type, area_key FROM cell_zone;

-- A zone removed from the config is deleted. This fails if lockers still use it.
DELETE FROM ref.zone AS z
WHERE NOT EXISTS (SELECT FROM geo_import.zone_area AS a WHERE a.zone_code = z.zone_code);

-- 7. Every configured zone must exist and own cells.
DO $$
DECLARE
    expected int := (SELECT count(DISTINCT zone_code) FROM geo_import.zone_area);
    built    int := (SELECT count(DISTINCT zone_id) FROM ref.zone_h3_cell);
BEGIN
    IF built <> expected THEN
        RAISE EXCEPTION 'Expected % zones with cells, built %', expected, built;
    END IF;
END
$$;

COMMIT;

SELECT z.zone_code, z.zone_name, z.home_hub_code,
       count(*) AS h3_cells,
       round((ST_Area(z.boundary::geography) / 1e6)::numeric, 1) AS area_km2
FROM ref.zone AS z
JOIN ref.zone_h3_cell AS c USING (zone_id)
GROUP BY z.zone_id
ORDER BY z.zone_id;
