-- What leaves the operational database for the data lake. Exports read only these
-- views, never the tables: the views decide which columns may leave (no exact
-- recipient locations) and give each table a watermark for incremental export.

-- Stops and attempts change during the day (arrival times, outcomes), so they get
-- updated_at like parcels and tours. now() is evaluated once for existing rows, so
-- the table is not rewritten.
ALTER TABLE ops.stop ADD COLUMN updated_at timestamptz NOT NULL DEFAULT now();
ALTER TABLE ops.delivery_attempt ADD COLUMN updated_at timestamptz NOT NULL DEFAULT now();

CREATE TRIGGER stop_set_updated_at
    BEFORE UPDATE ON ops.stop
    FOR EACH ROW
    EXECUTE FUNCTION ops.set_updated_at();
CREATE TRIGGER delivery_attempt_set_updated_at
    BEFORE UPDATE ON ops.delivery_attempt
    FOR EACH ROW
    EXECUTE FUNCTION ops.set_updated_at();

-- Incremental exports read in (watermark, key) order from the last position.
CREATE INDEX tour_updated_at_key_idx ON ops.tour (updated_at, tour_id);
CREATE INDEX stop_updated_at_key_idx ON ops.stop (updated_at, stop_id);
CREATE INDEX delivery_attempt_updated_at_key_idx ON ops.delivery_attempt (updated_at, attempt_id);
CREATE INDEX parcel_event_ingested_at_key_idx ON ops.parcel_event (ingested_at, ingest_id);
DROP INDEX ops.parcel_updated_at_idx;
CREATE INDEX parcel_updated_at_key_idx ON ops.parcel (updated_at, parcel_id);

CREATE SCHEMA export;
COMMENT ON SCHEMA export IS 'Views read by the lake export. Only these leave the database.';

-- Operational tables

CREATE VIEW export.parcel AS
SELECT parcel_id, tracking_code, retailer_id, retailer_order_ref, recipient_id, service_code::text AS service_code,
       locker_id, booked_at, planned_delivery_date, window_start, window_end, status,
       delivered_at, collected_at, updated_at
FROM ops.parcel;

-- Recipients leave the database without their exact location: the H3 cell (about
-- 0.1 km2) and the postal code are enough for analytics.
CREATE VIEW export.recipient AS
SELECT r.recipient_id, r.h3_cell::text AS h3_cell, c.postal_code, r.zone_id, r.dwelling_type
FROM ops.recipient AS r
LEFT JOIN ref.zone_h3_cell AS c ON c.h3_cell = r.h3_cell;

CREATE VIEW export.tour AS
SELECT tour_id, tour_date, wave, hub_code, zone_id, vehicle_type_code::text AS vehicle_type_code, vehicle_code,
       courier_id, planned_start, started_at, ended_at, distance_km::double precision AS distance_km, updated_at
FROM ops.tour;

CREATE VIEW export.stop AS
SELECT stop_id, tour_id, stop_sequence, recipient_id, locker_id, planned_arrival, arrived_at, departed_at, updated_at
FROM ops.stop;

CREATE VIEW export.delivery_attempt AS
SELECT attempt_id, parcel_id, stop_id, attempt_number, attempted_at, outcome, failure_reason, updated_at
FROM ops.delivery_attempt;

CREATE VIEW export.parcel_return AS
SELECT return_id, parcel_id, service_code::text AS service_code, requested_at, collected_at,
       returned_to_retailer_at, updated_at
FROM ops.parcel_return;

-- A delivery event is recorded at the recipient's door, so the position leaves as an
-- H3 cell only.
CREATE VIEW export.parcel_event AS
SELECT ingest_id, event_id::text AS event_id, tracking_code, event_type, event_time, ingested_at, source,
       device_sequence,
       CASE WHEN lat IS NOT NULL THEN h3_latlng_to_cell(point(lon, lat), 9)::text END AS h3_cell
FROM ops.parcel_event;

-- Reference tables, exported in full

CREATE VIEW export.zone AS
SELECT zone_id, zone_code, zone_name, home_hub_code, ST_AsText(boundary) AS boundary_wkt
FROM ref.zone;

CREATE VIEW export.zone_h3_cell AS
SELECT h3_cell::text AS h3_cell, zone_id, postal_code, population::double precision AS population
FROM ref.zone_h3_cell;

CREATE VIEW export.hub AS
SELECT hub_code, hub_name, hub_type, lat, lon, sort_capacity_per_hour
FROM ref.hub;

CREATE VIEW export.locker AS
SELECT locker_id, locker_code, site_type, lat, lon, zone_id, compartments, opened_on, closed_on
FROM ref.locker;

CREATE VIEW export.service AS
SELECT service_code::text AS service_code, service_name, window_hours, requires_cold_chain, is_return
FROM ref.service;

-- valid_to is exclusive, like the range it comes from; NULL means still valid.
CREATE VIEW export.service_price AS
SELECT service_code::text AS service_code, lower(valid_during) AS valid_from, upper(valid_during) AS valid_to,
       list_price_sek::double precision AS list_price_sek
FROM ref.service_price;

CREATE VIEW export.retailer AS
SELECT retailer_id, retailer_code, retailer_name, segment_code::text AS segment_code,
       tier_code::text AS tier_code, contract_start, contract_end
FROM ref.retailer;

CREATE VIEW export.retailer_segment AS
SELECT segment_code::text AS segment_code, segment_name
FROM ref.retailer_segment;

CREATE VIEW export.retailer_tier AS
SELECT tier_code::text AS tier_code, discount_rate::double precision AS discount_rate
FROM ref.retailer_tier;

CREATE VIEW export.vehicle_type AS
SELECT vehicle_type_code::text AS vehicle_type_code, capacity_parcels, is_own_fleet, zero_tailpipe
FROM ref.vehicle_type;

CREATE VIEW export.vehicle AS
SELECT vehicle_code, vehicle_type_code::text AS vehicle_type_code, home_hub_code, in_service_from
FROM ref.vehicle;

CREATE VIEW export.courier AS
SELECT courier_id, courier_code, home_hub_code, contract_type, hired_on, left_on
FROM ref.courier;

-- The export login is a member of this group. It can read the views, and nothing
-- else: views run with the privileges of their owner, so no grant on ref or ops is
-- needed.
DO $$
BEGIN
    IF NOT EXISTS (SELECT FROM pg_catalog.pg_roles WHERE rolname = 'nordlane_exporter') THEN
        CREATE ROLE nordlane_exporter NOLOGIN;
    END IF;
END
$$;
COMMENT ON ROLE nordlane_exporter IS 'Reads the export views only (lake export)';

DO $$
BEGIN
    EXECUTE format('GRANT CONNECT ON DATABASE %I TO nordlane_exporter', current_database());
END
$$;
GRANT USAGE ON SCHEMA export TO nordlane_exporter;
GRANT SELECT ON ALL TABLES IN SCHEMA export TO nordlane_exporter;
ALTER DEFAULT PRIVILEGES IN SCHEMA export GRANT SELECT ON TABLES TO nordlane_exporter;
