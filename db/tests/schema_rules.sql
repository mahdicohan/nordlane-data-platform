-- Rules the schema itself must enforce. Needs reference data (task geo:build, ref:business).
-- Runs in one transaction that is rolled back; pgTAP is installed only for the test.
\set ON_ERROR_STOP on
\set QUIET on
BEGIN;
CREATE SCHEMA tap;
CREATE EXTENSION pgtap SCHEMA tap;
SET search_path = tap, public;

SELECT plan(20);

-- Extensions stay in the schemas V1 put them in.
SELECT has_extension('public', 'postgis', 'postgis is in public');
SELECT has_extension('public', 'h3', 'h3 is in public');
SELECT has_extension('partman', 'pg_partman', 'pg_partman is in partman');

-- Locations outside every zone are rejected by the zone trigger.
SELECT throws_ok(
    $$INSERT INTO ops.recipient (lat, lon, dwelling_type) VALUES (59.8586, 17.6389, 'house')$$,
    '23514', NULL, 'a recipient outside the service area (Uppsala) is rejected');

-- Test rows, also used below. The tracking code is far beyond what the generator creates,
-- so the tests also run on a database with generated data.
INSERT INTO ops.recipient (lat, lon, dwelling_type) VALUES (59.3146, 18.0735, 'apartment');
SELECT is(
    (SELECT z.zone_code FROM ops.recipient AS r JOIN ref.zone AS z USING (zone_id)
     ORDER BY r.recipient_id DESC LIMIT 1),
    'STO-03', 'a recipient at Medborgarplatsen gets the zone Södermalm from its coordinates');
INSERT INTO ops.parcel (tracking_code, retailer_id, retailer_order_ref, recipient_id, service_code,
                        booked_at, planned_delivery_date, window_start, window_end, status)
SELECT 'NL9999999901SE', min(retailer_id), 'T-1', max(recipient_id), 'evening_home',
       '2025-11-27 10:00+01', '2025-11-28', '2025-11-28 17:00+01', '2025-11-28 19:00+01', 'booked'
FROM ref.retailer, ops.recipient;

SELECT throws_ok(
    $$UPDATE ops.parcel SET window_end = window_start - interval '1 hour' WHERE tracking_code = 'NL9999999901SE'$$,
    '23514', NULL, 'a delivery window that ends before it starts is rejected');

SELECT throws_ok(
    $$UPDATE ops.parcel SET tracking_code = 'XX123' WHERE tracking_code = 'NL9999999901SE'$$,
    '23514', NULL, 'a tracking code in the wrong format is rejected');

UPDATE ops.parcel SET updated_at = '2000-01-01', status = 'at_hub' WHERE tracking_code = 'NL9999999901SE';
SELECT is((SELECT updated_at FROM ops.parcel WHERE tracking_code = 'NL9999999901SE'), now(),
          'updating a parcel sets updated_at, even if the update tries to set an old value');

SELECT throws_ok(
    $$INSERT INTO ops.tour (tour_date, wave, hub_code, zone_id, vehicle_type_code, vehicle_code, courier_id, planned_start)
      SELECT '2025-11-28', 'day', 'HUB-S', zone_id, 'partner_van', NULL, 1, '2025-11-28 09:00+01'
      FROM ref.zone WHERE zone_code = 'STO-03'$$,
    '23514', NULL, 'a tour with a courier but no vehicle is rejected');

INSERT INTO ops.tour (tour_date, wave, hub_code, zone_id, vehicle_type_code, planned_start)
SELECT '2025-11-28', 'evening', 'HUB-S', zone_id, 'partner_van', '2025-11-28 17:00+01'
FROM ref.zone WHERE zone_code = 'STO-03';
INSERT INTO ops.stop (tour_id, stop_sequence, recipient_id, planned_arrival)
SELECT max(tour_id), 1, (SELECT max(recipient_id) FROM ops.recipient), '2025-11-28 17:30+01' FROM ops.tour;

SELECT throws_ok(
    $$INSERT INTO ops.delivery_attempt (parcel_id, stop_id, attempt_number, attempted_at, outcome)
      SELECT (SELECT parcel_id FROM ops.parcel WHERE tracking_code = 'NL9999999901SE'), max(stop_id), 1,
             '2025-11-28 17:31+01', 'failed'
      FROM ops.stop$$,
    '23514', NULL, 'a failed attempt without a failure reason is rejected');

SELECT throws_ok(
    $$UPDATE ops.parcel SET status = 'collected' WHERE tracking_code = 'NL9999999901SE'$$,
    '23514', NULL, 'a collected parcel without a collection time is rejected');

SELECT throws_ok(
    $$UPDATE ops.parcel
      SET status = 'collected', delivered_at = '2025-11-28 12:00+01', collected_at = '2025-11-28 11:00+01'
      WHERE tracking_code = 'NL9999999901SE'$$,
    '23514', NULL, 'a parcel collected before it was placed in the locker is rejected');

-- The event log is partitioned by ingestion time, in months that start at midnight UTC.
-- 02:00 Stockholm time on 1 December is 01:00 UTC, so it belongs to December.
INSERT INTO ops.parcel_event (event_id, tracking_code, event_type, event_time, ingested_at, source)
VALUES ('00000000-0000-0000-0000-000000000001', 'NL9999999901SE', 'delivered',
        '2025-11-30 22:50+01', '2025-12-01 02:00+01', 'courier_app');
SELECT is(
    (SELECT tableoid::regclass::text FROM ops.parcel_event
     WHERE event_id = '00000000-0000-0000-0000-000000000001'),
    'ops.parcel_event_p20251201',
    'a late event goes to the partition of the month it arrived, not the month it happened');

SELECT lives_ok(
    $$INSERT INTO ops.parcel_event (event_id, tracking_code, event_type, event_time, ingested_at, source)
      VALUES ('00000000-0000-0000-0000-000000000001', 'NL9999999901SE', 'delivered',
              '2025-11-30 22:50+01', '2025-12-01 02:05+01', 'courier_app')$$,
    'the same event sent twice is stored; duplicates are removed downstream');

SELECT is(
    (SELECT count(*) FROM ops.parcel_event_p20251201
     WHERE event_id = '00000000-0000-0000-0000-000000000001'),
    2::bigint, 'both copies are kept in the log');

-- Parcels delivered on the first days of the window were booked in August.
SELECT has_table('ops', 'parcel_event_p20250801', 'the event log has a partition for the month before the window');

-- The lake export reads the export views and nothing else.
SELECT ok(has_table_privilege('nordlane_exporter', 'export.parcel', 'SELECT'),
          'the exporter group can read the export views');
SELECT ok(NOT has_table_privilege('nordlane_exporter', 'ops.recipient', 'SELECT'),
          'the exporter group cannot read the operational tables');
SELECT is_empty(
    $$SELECT table_name || '.' || column_name FROM information_schema.columns
      WHERE table_schema = 'export' AND column_name IN ('lat', 'lon', 'geom')
        AND table_name NOT IN ('hub', 'locker')$$,
    'no export view except hubs and lockers has coordinates');
SELECT columns_are('export', 'recipient',
                   ARRAY['recipient_id', 'h3_cell', 'postal_code', 'zone_id', 'dwelling_type'],
                   'recipients leave the database without coordinates');

SELECT * FROM finish(true);
ROLLBACK;
