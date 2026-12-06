-- Business reference data: vehicle types, services, prices and retailers.
-- Rows are loaded from config/company_profile.yaml, so this file holds structure
-- and rules only, no values.

-- Codes such as 'evening_home' or 'electric_van' use lower snake case in the
-- config, in SQL and in dbt, so joins never fail on case or spelling.
CREATE DOMAIN ref.code AS text
    CHECK (VALUE ~ '^[a-z][a-z0-9_]{1,39}$');

CREATE TABLE ref.vehicle_type (
    vehicle_type_code ref.code PRIMARY KEY,
    capacity_parcels  smallint NOT NULL CHECK (capacity_parcels > 0),
    is_own_fleet      boolean  NOT NULL,
    zero_tailpipe     boolean  NOT NULL
);
COMMENT ON TABLE ref.vehicle_type IS 'Own electric vans and cargo bikes, and booked partner vans';

CREATE TABLE ref.service (
    service_code        ref.code PRIMARY KEY,
    service_name        text     NOT NULL,
    window_hours        smallint CHECK (window_hours BETWEEN 1 AND 12),
    requires_cold_chain boolean  NOT NULL DEFAULT false
);
COMMENT ON COLUMN ref.service.window_hours IS 'Length of the promised delivery window. NULL for services without a window, such as lockers.';

-- List rates change over time. WITHOUT OVERLAPS (PostgreSQL 18) guarantees one
-- price per service on any day, so a parcel always joins to exactly one price.
CREATE TABLE ref.service_price (
    service_code   ref.code      NOT NULL REFERENCES ref.service,
    valid_during   daterange     NOT NULL,
    list_price_sek numeric(10,2) NOT NULL CHECK (list_price_sek > 0),
    CONSTRAINT service_price_pkey PRIMARY KEY (service_code, valid_during WITHOUT OVERLAPS),
    CONSTRAINT service_price_has_start CHECK (lower(valid_during) IS NOT NULL)
);
COMMENT ON TABLE ref.service_price IS 'Contract list rate per service, excluding VAT, before the retailer tier discount';
COMMENT ON COLUMN ref.service_price.valid_during IS 'Half-open range [from, to). No upper bound means the price is still valid.';

CREATE TABLE ref.retailer_segment (
    segment_code ref.code PRIMARY KEY,
    segment_name text     NOT NULL
);

CREATE TABLE ref.retailer_tier (
    tier_code     ref.code     PRIMARY KEY,
    discount_rate numeric(4,3) NOT NULL CHECK (discount_rate >= 0 AND discount_rate < 1)
);
COMMENT ON COLUMN ref.retailer_tier.discount_rate IS 'Share taken off the list rate, for example 0.150 for 15 percent';

CREATE TABLE ref.retailer (
    retailer_id    integer  GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    retailer_code  text     NOT NULL UNIQUE CHECK (retailer_code ~ '^RET-[0-9]{4}$'),
    retailer_name  text     NOT NULL,
    segment_code   ref.code NOT NULL REFERENCES ref.retailer_segment,
    tier_code      ref.code NOT NULL REFERENCES ref.retailer_tier,
    contract_start date     NOT NULL,
    contract_end   date,
    CONSTRAINT retailer_contract_dates CHECK (contract_end IS NULL OR contract_end > contract_start)
);
COMMENT ON TABLE ref.retailer IS 'Retailers that send parcels. Names are synthetic.';
