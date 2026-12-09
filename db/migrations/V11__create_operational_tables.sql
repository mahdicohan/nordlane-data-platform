-- Operational tables: couriers, vehicles, recipients, parcels, tours, stops, delivery
-- attempts, returns and the parcel event log. All times are timestamptz.
-- Recipients and couriers are pseudonymised: numeric IDs only, no names, phone numbers
-- or personal ID numbers anywhere in the database.

-- Keeps updated_at current on every change, so exports can read only the rows that
-- changed since their last run (watermark).
CREATE FUNCTION ops.set_updated_at()
    RETURNS trigger
    LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at := now();
    RETURN NEW;
END
$$;

-- Couriers and vehicles are master data; they change rarely and are kept in ref.
CREATE TABLE ref.courier (
    courier_id    smallint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    courier_code  text     NOT NULL UNIQUE CHECK (courier_code ~ '^CR-[0-9]{4}$'),
    home_hub_code text     NOT NULL REFERENCES ref.hub,
    contract_type text     NOT NULL CHECK (contract_type IN ('full_time', 'part_time')),
    hired_on      date     NOT NULL,
    left_on       date,
    CONSTRAINT courier_dates CHECK (left_on IS NULL OR left_on > hired_on)
);
COMMENT ON TABLE ref.courier IS 'Employed couriers, pseudonymised: no names or personal data';

CREATE TABLE ref.vehicle (
    vehicle_code      text     PRIMARY KEY CHECK (vehicle_code ~ '^(EV|CB)-[0-9]{3}$'),
    vehicle_type_code ref.code NOT NULL REFERENCES ref.vehicle_type,
    home_hub_code     text     NOT NULL REFERENCES ref.hub,
    in_service_from   date     NOT NULL
);
COMMENT ON TABLE ref.vehicle IS 'Own electric vans and cargo bikes. Partner vans are booked per tour and have no row here.';

-- A recipient is one delivery address. The location is needed for routing; analytics
-- downstream only receive the H3 cell and postal code.
CREATE TABLE ops.recipient (
    recipient_id  bigint           GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    lat           double precision NOT NULL,
    lon           double precision NOT NULL,
    geom          geometry(Point, 4326)
                  GENERATED ALWAYS AS (ST_SetSRID(ST_MakePoint(lon, lat), 4326)) STORED,
    h3_cell       h3index          GENERATED ALWAYS AS (h3_latlng_to_cell(point(lon, lat), 9)) STORED,
    zone_id       smallint         NOT NULL REFERENCES ref.zone,
    dwelling_type text             NOT NULL CHECK (dwelling_type IN ('house', 'apartment')),
    CONSTRAINT recipient_in_sweden CHECK (lat BETWEEN 55 AND 70 AND lon BETWEEN 10 AND 25)
);
COMMENT ON TABLE ops.recipient IS 'Pseudonymised delivery addresses (synthetic). zone_id is set by a trigger.';

CREATE INDEX recipient_zone_id_idx ON ops.recipient (zone_id);

CREATE TRIGGER recipient_set_zone
    BEFORE INSERT OR UPDATE OF lat, lon, zone_id ON ops.recipient
    FOR EACH ROW
    EXECUTE FUNCTION ref.set_zone_from_location();

-- One row per parcel, updated as it moves (current state). The full history is in
-- ops.parcel_event. Parcels of one retailer order share retailer_order_ref.
CREATE TABLE ops.parcel (
    parcel_id             bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    tracking_code         text        NOT NULL UNIQUE CHECK (tracking_code ~ '^NL[0-9]{10}SE$'),
    retailer_id           integer     NOT NULL REFERENCES ref.retailer,
    retailer_order_ref    text        NOT NULL,
    recipient_id          bigint      NOT NULL REFERENCES ops.recipient,
    service_code          ref.code    NOT NULL REFERENCES ref.service,
    locker_id             integer     REFERENCES ref.locker,
    booked_at             timestamptz NOT NULL,
    planned_delivery_date date        NOT NULL,
    window_start          timestamptz,
    window_end            timestamptz,
    status                text        NOT NULL CHECK (status IN (
                              'booked', 'at_hub', 'out_for_delivery', 'delivered',
                              'in_locker', 'collected', 'returned_to_retailer')),
    delivered_at          timestamptz,
    updated_at            timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT parcel_window CHECK (
        (window_start IS NULL AND window_end IS NULL) OR window_end > window_start),
    CONSTRAINT parcel_delivered_after_booking CHECK (delivered_at IS NULL OR delivered_at > booked_at)
);
COMMENT ON COLUMN ops.parcel.locker_id IS 'Target locker for locker parcels and parcels redirected after failed home attempts';
COMMENT ON COLUMN ops.parcel.window_start IS 'Promised delivery window. NULL for services without a window (lockers).';
COMMENT ON COLUMN ops.parcel.updated_at IS 'Set by trigger on every change; watermark for incremental exports';

CREATE INDEX parcel_retailer_id_idx ON ops.parcel (retailer_id);
CREATE INDEX parcel_recipient_id_idx ON ops.parcel (recipient_id);
CREATE INDEX parcel_planned_delivery_date_idx ON ops.parcel (planned_delivery_date);
CREATE INDEX parcel_updated_at_idx ON ops.parcel (updated_at);
-- Operations mostly look at parcels still on their way, a small share of all rows.
CREATE INDEX parcel_open_idx ON ops.parcel (planned_delivery_date, status)
    WHERE status IN ('booked', 'at_hub', 'out_for_delivery', 'in_locker');

CREATE TRIGGER parcel_set_updated_at
    BEFORE UPDATE ON ops.parcel
    FOR EACH ROW
    EXECUTE FUNCTION ops.set_updated_at();

-- A tour is one vehicle and one courier in one wave. Partner vans have no own vehicle
-- or courier; they are paid per parcel.
CREATE TABLE ops.tour (
    tour_id           bigint       GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    tour_date         date         NOT NULL,
    wave              text         NOT NULL CHECK (wave IN ('day', 'evening')),
    hub_code          text         NOT NULL REFERENCES ref.hub,
    vehicle_type_code ref.code     NOT NULL REFERENCES ref.vehicle_type,
    vehicle_code      text         REFERENCES ref.vehicle,
    courier_id        smallint     REFERENCES ref.courier,
    planned_start     timestamptz  NOT NULL,
    started_at        timestamptz,
    ended_at          timestamptz,
    distance_km       numeric(6,1) CHECK (distance_km >= 0),
    updated_at        timestamptz  NOT NULL DEFAULT now(),
    -- Own tours have both a vehicle and a courier, partner tours neither.
    CONSTRAINT tour_own_or_partner CHECK ((vehicle_code IS NULL) = (courier_id IS NULL)),
    CONSTRAINT tour_times CHECK (ended_at IS NULL OR ended_at > started_at)
);
CREATE INDEX tour_date_hub_idx ON ops.tour (tour_date, hub_code);
CREATE UNIQUE INDEX tour_vehicle_wave_key ON ops.tour (vehicle_code, tour_date, wave) WHERE vehicle_code IS NOT NULL;
CREATE UNIQUE INDEX tour_courier_wave_key ON ops.tour (courier_id, tour_date, wave) WHERE courier_id IS NOT NULL;

CREATE TRIGGER tour_set_updated_at
    BEFORE UPDATE ON ops.tour
    FOR EACH ROW
    EXECUTE FUNCTION ops.set_updated_at();

-- A stop is one address or one locker on a tour; it can serve several parcels.
CREATE TABLE ops.stop (
    stop_id         bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    tour_id         bigint      NOT NULL REFERENCES ops.tour,
    stop_sequence   smallint    NOT NULL CHECK (stop_sequence > 0),
    recipient_id    bigint      REFERENCES ops.recipient,
    locker_id       integer     REFERENCES ref.locker,
    planned_arrival timestamptz NOT NULL,
    arrived_at      timestamptz,
    departed_at     timestamptz,
    CONSTRAINT stop_tour_sequence_key UNIQUE (tour_id, stop_sequence),
    CONSTRAINT stop_address_or_locker CHECK ((recipient_id IS NULL) <> (locker_id IS NULL)),
    CONSTRAINT stop_times CHECK (departed_at IS NULL OR departed_at >= arrived_at)
);

CREATE TABLE ops.delivery_attempt (
    attempt_id     bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    parcel_id      bigint      NOT NULL REFERENCES ops.parcel,
    stop_id        bigint      NOT NULL REFERENCES ops.stop,
    attempt_number smallint    NOT NULL CHECK (attempt_number BETWEEN 1 AND 3),
    attempted_at   timestamptz NOT NULL,
    outcome        text        NOT NULL CHECK (outcome IN ('delivered', 'failed')),
    failure_reason text        CHECK (failure_reason IN (
                       'recipient_not_home', 'access_problem', 'route_delay', 'wrong_address',
                       'refused_by_recipient', 'damaged_parcel', 'locker_full')),
    CONSTRAINT delivery_attempt_parcel_number_key UNIQUE (parcel_id, attempt_number),
    CONSTRAINT delivery_attempt_reason CHECK ((outcome = 'failed') = (failure_reason IS NOT NULL))
);
CREATE INDEX delivery_attempt_stop_id_idx ON ops.delivery_attempt (stop_id);

-- Reverse logistics: at most one return per parcel, with its own dates.
CREATE TABLE ops.parcel_return (
    return_id               bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    parcel_id               bigint      NOT NULL UNIQUE REFERENCES ops.parcel,
    service_code            ref.code    NOT NULL REFERENCES ref.service,
    requested_at            timestamptz NOT NULL,
    collected_at            timestamptz,
    returned_to_retailer_at timestamptz,
    updated_at              timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT parcel_return_times CHECK (
        (collected_at IS NULL OR collected_at > requested_at)
        AND (returned_to_retailer_at IS NULL OR returned_to_retailer_at > collected_at))
);
CREATE INDEX parcel_return_updated_at_idx ON ops.parcel_return (updated_at);

CREATE TRIGGER parcel_return_set_updated_at
    BEFORE UPDATE ON ops.parcel_return
    FOR EACH ROW
    EXECUTE FUNCTION ops.set_updated_at();

-- Status events as received from retailer systems, hub scanners, courier apps and lockers.
-- Stored as they arrive: duplicates (the same event_id sent twice), late and out-of-order
-- events stay in the log and are cleaned in the warehouse staging layer. There is no
-- foreign key to ops.parcel: an event can arrive before the parcel row, and the log
-- must never reject data.
-- Partitioned by ingestion time, not event time: new rows always go to the newest
-- partition, even when they describe something that happened days ago, and exports
-- and retention work on whole months.
CREATE TABLE ops.parcel_event (
    ingest_id       bigint           GENERATED ALWAYS AS IDENTITY,
    event_id        uuid             NOT NULL,
    tracking_code   text             NOT NULL,
    event_type      text             NOT NULL CHECK (event_type IN (
                        'booked', 'received_at_hub', 'sorted', 'out_for_delivery',
                        'delivery_failed', 'delivered', 'placed_in_locker', 'collected_from_locker',
                        'return_requested', 'return_collected', 'returned_to_retailer')),
    event_time      timestamptz      NOT NULL,
    ingested_at     timestamptz      NOT NULL DEFAULT now(),
    source          text             NOT NULL CHECK (source IN ('retailer_api', 'hub_scanner', 'courier_app', 'locker')),
    device_sequence integer,
    lat             double precision,
    lon             double precision,
    PRIMARY KEY (ingest_id, ingested_at)
) PARTITION BY RANGE (ingested_at);
COMMENT ON TABLE ops.parcel_event IS 'Immutable event log, monthly partitions by ingestion time (pg_partman)';
COMMENT ON COLUMN ops.parcel_event.event_id IS 'Set by the sending device; not unique, because devices retry';
COMMENT ON COLUMN ops.parcel_event.device_sequence IS 'Counter of the sending device; shows the order in which events happened';

CREATE INDEX parcel_event_tracking_code_idx ON ops.parcel_event (tracking_code);
-- Rows arrive roughly in event-time order, so a BRIN index stays tiny and still lets
-- queries skip most blocks for a date range.
CREATE INDEX parcel_event_event_time_brin ON ops.parcel_event USING brin (event_time);

-- Monthly partitions from the start of the data window. pg_partman also creates
-- partitions ahead of the current month and a default partition for anything outside.
-- New months are added by partman.run_maintenance(), scheduled with the orchestrator.
SELECT partman.create_parent(
    p_parent_table := 'ops.parcel_event',
    p_control := 'ingested_at',
    p_interval := '1 month',
    p_start_partition := '2025-09-01',
    p_jobmon := false
);
