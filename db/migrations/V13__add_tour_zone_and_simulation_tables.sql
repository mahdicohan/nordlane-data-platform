-- A tour serves one delivery zone. ops.tour is still empty in every environment,
-- so the column can be added as NOT NULL.
ALTER TABLE ops.tour
    ADD COLUMN zone_id smallint NOT NULL REFERENCES ref.zone;
CREATE INDEX tour_zone_id_idx ON ops.tour (zone_id);

-- Inputs and working state of the operations simulation (generator/sql/simulate_*.sql).
-- The working tables are UNLOGGED: they are rebuilt on every run, so they do not need
-- crash safety, and writes skip the write-ahead log.

CREATE TABLE gen.delivery_parameter (
    id                    boolean PRIMARY KEY DEFAULT true CHECK (id),  -- exactly one row
    timezone              text    NOT NULL,
    day_wave_start        time    NOT NULL,
    day_wave_end          time    NOT NULL,
    evening_wave_start    time    NOT NULL,
    apartment_median      numeric NOT NULL,
    apartment_sigma       numeric NOT NULL,
    house_median          numeric NOT NULL,
    house_sigma           numeric NOT NULL,
    cold_chain_extra      numeric NOT NULL,
    extra_parcel_minutes  numeric NOT NULL,
    locker_fixed_minutes  numeric NOT NULL,
    locker_parcel_minutes numeric NOT NULL,
    congestion_day        numeric NOT NULL,
    congestion_evening    numeric NOT NULL,
    tour_speed_sigma      numeric NOT NULL,
    leg_speed_sigma       numeric NOT NULL,
    darkness_factor       numeric NOT NULL,
    bike_speed_kmh        numeric NOT NULL,
    home_failure_rate     numeric NOT NULL,
    locker_full_rate      numeric NOT NULL
);

CREATE TABLE gen.zone_travel (
    zone_id        smallint     PRIMARY KEY REFERENCES ref.zone,
    detour_factor  numeric(4,2) NOT NULL CHECK (detour_factor >= 1),
    road_speed_kmh numeric(4,1) NOT NULL CHECK (road_speed_kmh > 0)
);
COMMENT ON TABLE gen.zone_travel IS 'From geo/derived/travel_calibration.csv (OSRM, ADR-0006)';

CREATE TABLE gen.day_condition (
    day                date    PRIMARY KEY,
    weather            text    NOT NULL CHECK (weather IN ('dry', 'rain', 'snow', 'heavy_snow')),
    delay_factor       numeric NOT NULL CHECK (delay_factor >= 1),
    failure_multiplier numeric NOT NULL CHECK (failure_multiplier >= 1),
    dark_evening       boolean NOT NULL
);
COMMENT ON TABLE gen.day_condition IS 'Weather class and darkness per day, from geo/derived/weather_daily.csv';

CREATE TABLE gen.failure_reason (
    failure_reason text         PRIMARY KEY,
    share          numeric(4,3) NOT NULL CHECK (share > 0 AND share <= 1),
    ends_delivery  boolean      NOT NULL
);
COMMENT ON COLUMN gen.failure_reason.ends_delivery IS 'The parcel goes back to the retailer instead of a new attempt';

-- The day being simulated and the next operating day.
CREATE TABLE gen.sim_day (
    id       boolean PRIMARY KEY DEFAULT true CHECK (id),
    day      date    NOT NULL,
    next_day date    NOT NULL CHECK (next_day > day)
);

CREATE UNLOGGED TABLE gen.attempt_queue (
    parcel_id      bigint   PRIMARY KEY REFERENCES ops.parcel,
    due_date       date     NOT NULL,
    attempt_number smallint NOT NULL CHECK (attempt_number BETWEEN 1 AND 3),
    target         text     NOT NULL CHECK (target IN ('home', 'locker')),
    locker_id      integer  REFERENCES ref.locker,
    CONSTRAINT attempt_queue_locker CHECK ((target = 'locker') = (locker_id IS NOT NULL))
);
CREATE INDEX attempt_queue_due_date_idx ON gen.attempt_queue (due_date);
COMMENT ON TABLE gen.attempt_queue IS 'Next delivery attempt of every parcel still on its way';

CREATE UNLOGGED TABLE gen.day_plan (
    wave         text     NOT NULL,
    zone_id      smallint NOT NULL REFERENCES ref.zone,
    vehicle_type ref.code NOT NULL REFERENCES ref.vehicle_type,
    tours        integer  NOT NULL CHECK (tours > 0),
    parcels      integer  NOT NULL CHECK (parcels >= 0),
    PRIMARY KEY (wave, zone_id, vehicle_type)
);
COMMENT ON TABLE gen.day_plan IS 'Capacity plan of the simulated day (generator/src/nordlane/capacity.py)';

-- A standard normal number for a seed, stream and row key (Box-Muller from two
-- gen.uniform values). Used for lognormal service times and speed factors.
CREATE FUNCTION gen.normal(seed bigint, stream text, row_key text)
    RETURNS double precision
    LANGUAGE sql
    IMMUTABLE
    PARALLEL SAFE
    RETURN sqrt(-2 * ln(greatest(gen.uniform(seed, stream || ':a', row_key), 1e-12)))
           * cos(2 * pi() * gen.uniform(seed, stream || ':b', row_key));
