-- Checks on the loaded reference data (task geo:build, ref:business, ref:lockers).
\set ON_ERROR_STOP on
\set QUIET on
BEGIN;
CREATE SCHEMA tap;
CREATE EXTENSION pgtap SCHEMA tap;
SET search_path = tap, public;

SELECT plan(8);

SELECT is_empty(
    $$SELECT a.zone_code, b.zone_code
      FROM ref.zone AS a JOIN ref.zone AS b ON a.zone_id < b.zone_id
      WHERE ST_Intersects(a.boundary, b.boundary)
        AND ST_Area(ST_Intersection(a.boundary, b.boundary)::geography) > 1$$,
    'zones do not overlap (shared borders only)');

SELECT is_empty(
    $$SELECT zone_code FROM ref.zone AS z
      WHERE NOT EXISTS (SELECT FROM ref.zone_h3_cell AS c WHERE c.zone_id = z.zone_id)$$,
    'every zone has H3 cells');

SELECT is_empty(
    $$SELECT h3_cell FROM ref.zone_h3_cell WHERE population > 0 AND postal_code IS NULL$$,
    'every populated cell has a postal code');

SELECT cmp_ok(
    (SELECT abs(sum(c.population) - (SELECT sum(population) FROM geo_import.zone_area))
     FROM ref.zone_h3_cell AS c),
    '<', 5::numeric, 'cell residents add up to the official population (rounding only)');

SELECT cmp_ok(
    (SELECT abs(sum(volume_share) - 1) FROM gen.retailer_volume),
    '<', 0.000001::numeric, 'retailer volume shares add up to 1');

SELECT is_empty(
    $$SELECT r.retailer_code FROM ref.retailer AS r
      LEFT JOIN gen.retailer_volume AS v USING (retailer_code) WHERE v.retailer_code IS NULL$$,
    'every retailer has a volume share');

SELECT is_empty(
    $$SELECT s.service_code FROM ref.service AS s
      WHERE NOT EXISTS (SELECT FROM ref.service_price AS p
                        WHERE p.service_code = s.service_code AND p.valid_during @> current_date)$$,
    'every service has a price valid today');

SELECT is_empty(
    $$SELECT zone_code FROM ref.zone AS z
      WHERE NOT EXISTS (SELECT FROM ref.locker AS l WHERE l.zone_id = z.zone_id)$$,
    'every zone has at least one locker');

SELECT * FROM finish(true);
ROLLBACK;
