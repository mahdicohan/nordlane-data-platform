-- Writes the postal code per populated H3 cell as CSV to standard output.
-- Input: geo_import.osm_postcode (OpenStreetMap features with addr:postcode).
-- Run with psql -q, so that only the CSV reaches standard output.

\set ON_ERROR_STOP on

-- One point per address: the node itself, or a point inside a building outline.
-- Codes are normalised to the Swedish format "114 55"; other values are dropped.
-- Codes 100 00 to 109 99 are P.O. box and large-customer codes in Stockholm. They appear
-- on company buildings in OSM but are never used for home deliveries, so they are skipped.
CREATE TEMP TABLE address AS
SELECT substr(code, 1, 3) || ' ' || substr(code, 4, 2) AS postal_code, pt
FROM (
    SELECT regexp_replace(postcode, '\s', '', 'g') AS code,
           ST_PointOnSurface(geom) AS pt
    FROM geo_import.osm_postcode
    WHERE geom IS NOT NULL
) AS a
WHERE code ~ '^[0-9]{5}$'
  AND left(code, 2) <> '10';
CREATE INDEX ON address USING gist (pt);
ANALYZE address;

-- Most common code per cell; ties go to the lower code, so the result is stable.
CREATE TEMP TABLE cell_mode AS
SELECT DISTINCT ON (h3_cell)
       h3_cell, postal_code, (sum(n) OVER (PARTITION BY h3_cell))::integer AS address_count
FROM (
    SELECT h3_cell, postal_code, count(*) AS n
    FROM (
        SELECT h3_latlng_to_cell(point(ST_X(pt), ST_Y(pt)), 9) AS h3_cell, postal_code
        FROM address
    ) AS located
    GROUP BY h3_cell, postal_code
) AS counted
ORDER BY h3_cell, n DESC, postal_code;

-- Every populated cell gets a code: its own most common one, or the nearest address's.
\copy (SELECT c.h3_cell, COALESCE(m.postal_code, n.postal_code) AS postal_code, COALESCE(m.address_count, 0) AS address_count FROM ref.zone_h3_cell AS c LEFT JOIN cell_mode AS m USING (h3_cell) LEFT JOIN LATERAL (SELECT a.postal_code FROM address AS a WHERE m.h3_cell IS NULL ORDER BY a.pt <-> h3_cell_to_geometry(c.h3_cell) LIMIT 1) AS n ON true WHERE c.population > 0 ORDER BY c.h3_cell) TO STDOUT WITH (FORMAT csv, HEADER true)
