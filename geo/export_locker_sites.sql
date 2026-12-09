-- Writes candidate locker sites inside the delivery zones as CSV to standard output.
-- Input: geo_import.osm_locker_site (OpenStreetMap shops, fuel stations and stations).
-- Run with psql -q, so that only the CSV reaches standard output.

\set ON_ERROR_STOP on

-- One point per site: the node itself, or a point inside a building or area outline.
CREATE TEMP TABLE site AS
SELECT CASE
           WHEN railway = 'station' THEN 'station'
           WHEN amenity = 'fuel' THEN 'fuel_station'
           WHEN shop = 'supermarket' THEN 'supermarket'
           ELSE 'convenience_store'
       END AS site_type,
       ST_PointOnSurface(geom) AS pt
FROM geo_import.osm_locker_site
WHERE geom IS NOT NULL
  AND (railway = 'station' OR amenity = 'fuel' OR shop IN ('supermarket', 'convenience'));

-- The same place is often mapped twice (a node and a building outline). Keep one site
-- per H3 cell at resolution 11 (about 25 m across), preferring stations, then supermarkets.
\copy (SELECT site_type, lat, lon FROM (SELECT DISTINCT ON (h3_latlng_to_cell(point(ST_X(s.pt), ST_Y(s.pt)), 11)) s.site_type, round(ST_Y(s.pt)::numeric, 6) AS lat, round(ST_X(s.pt)::numeric, 6) AS lon FROM site AS s JOIN ref.zone_h3_cell AS c ON c.h3_cell = h3_latlng_to_cell(point(ST_X(s.pt), ST_Y(s.pt)), 9) ORDER BY h3_latlng_to_cell(point(ST_X(s.pt), ST_Y(s.pt)), 11), array_position(ARRAY['station', 'supermarket', 'fuel_station', 'convenience_store'], s.site_type)) AS deduplicated ORDER BY lat, lon, site_type) TO STDOUT WITH (FORMAT csv, HEADER true)
