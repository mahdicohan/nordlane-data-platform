-- Plan tables the generator fills from config/company_profile.yaml before it builds
-- recipients and parcels in SQL (ADR-0007).

CREATE TABLE gen.run_parameter (
    id                     boolean      PRIMARY KEY DEFAULT true CHECK (id),  -- exactly one row
    seed                   bigint       NOT NULL,
    recipients             integer      NOT NULL CHECK (recipients > 0),
    two_parcel_order_share numeric(4,3) NOT NULL CHECK (two_parcel_order_share BETWEEN 0 AND 1),
    apartment_low_density  numeric      NOT NULL,
    apartment_at_low       numeric(3,2) NOT NULL CHECK (apartment_at_low BETWEEN 0 AND 1),
    apartment_high_density numeric      NOT NULL,
    apartment_at_high      numeric(3,2) NOT NULL CHECK (apartment_at_high BETWEEN 0 AND 1),
    CONSTRAINT run_parameter_density_order CHECK (apartment_high_density > apartment_low_density)
);

CREATE TABLE gen.daily_volume (
    delivery_date date    PRIMARY KEY,
    parcels       integer NOT NULL CHECK (parcels >= 0),
    orders        integer NOT NULL CHECK (orders >= 0)
);
COMMENT ON TABLE gen.daily_volume IS 'Planned parcels and orders per delivery day';

CREATE TABLE gen.service_mix (
    segment_code ref.code      NOT NULL REFERENCES ref.retailer_segment,
    service_code ref.code      NOT NULL REFERENCES ref.service,
    share        numeric(9,8)  NOT NULL CHECK (share > 0 AND share <= 1),
    PRIMARY KEY (segment_code, service_code)
);
COMMENT ON TABLE gen.service_mix IS 'Share of each service in a segment''s parcels; cold chain only where allowed';

CREATE TABLE gen.service_slot (
    service_code ref.code NOT NULL REFERENCES ref.service,
    slot_number  smallint NOT NULL CHECK (slot_number > 0),
    slot_start   time     NOT NULL,
    slot_end     time     NOT NULL CHECK (slot_end > slot_start),
    PRIMARY KEY (service_code, slot_number)
);

-- When each service is booked: how many days before delivery (with shares) and in
-- which hours of that day.
CREATE TABLE gen.booking_rule (
    service_code ref.code     NOT NULL REFERENCES ref.service,
    lead_days    smallint     NOT NULL CHECK (lead_days >= 0),
    share        numeric(4,3) NOT NULL CHECK (share > 0 AND share <= 1),
    earliest     time         NOT NULL,
    latest       time         NOT NULL CHECK (latest > earliest),
    PRIMARY KEY (service_code, lead_days)
);

-- A number in [0, 1) that depends only on the seed, a stream name and a row key.
-- Unlike random(), the value does not depend on row order, parallel workers or how
-- many random numbers were drawn before, so the same seed always gives the same rows.
CREATE FUNCTION gen.uniform(seed bigint, stream text, row_key text)
    RETURNS double precision
    LANGUAGE sql
    IMMUTABLE
    PARALLEL SAFE
    RETURN (hashtextextended(stream || ':' || row_key, seed) & 9007199254740991)::double precision
           / 9007199254740992;
