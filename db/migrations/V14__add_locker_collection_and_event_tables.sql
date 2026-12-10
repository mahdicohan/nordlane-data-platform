-- When the recipient took a parcel out of the locker. Set together with status
-- 'collected', so a collected parcel always has the time and nothing else has it.
ALTER TABLE ops.parcel
    ADD COLUMN collected_at timestamptz,
    ADD CONSTRAINT parcel_collected_after_delivery CHECK (
        collected_at IS NULL OR (delivered_at IS NOT NULL AND collected_at > delivered_at)),
    ADD CONSTRAINT parcel_collected_status CHECK ((status = 'collected') = (collected_at IS NOT NULL));
COMMENT ON COLUMN ops.parcel.collected_at IS 'Locker parcels: when the recipient collected the parcel';

-- Inputs of the event and returns step (generator/sql/events_*.sql), derived from
-- config/company_profile.yaml.
CREATE TABLE gen.event_parameter (
    id                    boolean PRIMARY KEY DEFAULT true CHECK (id),  -- exactly one row
    timezone              text    NOT NULL,
    as_of_date            date    NOT NULL,
    hub_arrival_from      time    NOT NULL,
    hub_arrival_to        time    NOT NULL CHECK (hub_arrival_to > hub_arrival_from),
    booked_to_hub_min     numeric NOT NULL CHECK (booked_to_hub_min > 0),
    booked_to_hub_max     numeric NOT NULL,
    sorting_min           numeric NOT NULL CHECK (sorting_min > 0),
    sorting_max           numeric NOT NULL,
    rush_received_minutes numeric NOT NULL,
    rush_sorted_minutes   numeric NOT NULL,
    rush_out_minutes      numeric NOT NULL,
    ingest_lag_min        numeric NOT NULL CHECK (ingest_lag_min >= 0),
    ingest_lag_max        numeric NOT NULL,
    late_rate             numeric NOT NULL CHECK (late_rate BETWEEN 0 AND 1),
    late_median_hours     numeric NOT NULL CHECK (late_median_hours > 0),
    late_sigma            numeric NOT NULL,
    out_of_order_rate     numeric NOT NULL CHECK (out_of_order_rate BETWEEN 0 AND 1),
    duplicate_rate        numeric NOT NULL CHECK (duplicate_rate BETWEEN 0 AND 1),
    duplicate_delay_min   numeric NOT NULL,
    duplicate_delay_max   numeric NOT NULL,
    gps_jitter_m          numeric NOT NULL,
    locker_hold_days      integer NOT NULL CHECK (locker_hold_days > 0),
    collect_median_hours  numeric NOT NULL CHECK (collect_median_hours > 0),
    collect_sigma         numeric NOT NULL,
    collect_from          time    NOT NULL,
    collect_to            time    NOT NULL CHECK (collect_to > collect_from),
    return_median_days    numeric NOT NULL CHECK (return_median_days > 0),
    return_sigma          numeric NOT NULL,
    request_from          time    NOT NULL,
    request_to            time    NOT NULL CHECK (request_to > request_from),
    home_pickup_share     numeric NOT NULL CHECK (home_pickup_share BETWEEN 0 AND 1),
    pickup_from           time    NOT NULL,
    pickup_to             time    NOT NULL CHECK (pickup_to > pickup_from),
    dropoff_from          time    NOT NULL,
    dropoff_to            time    NOT NULL CHECK (dropoff_to > dropoff_from),
    handover_from         time    NOT NULL,
    handover_to           time    NOT NULL CHECK (handover_to > handover_from),
    gift_segment          ref.code NOT NULL REFERENCES ref.retailer_segment,
    gift_delivered_from   date    NOT NULL,
    gift_delivered_to     date    NOT NULL CHECK (gift_delivered_to >= gift_delivered_from),
    gift_share            numeric NOT NULL CHECK (gift_share BETWEEN 0 AND 1),
    gift_clock_starts     date    NOT NULL CHECK (gift_clock_starts > gift_delivered_to)
);
COMMENT ON COLUMN gen.event_parameter.as_of_date IS 'Data is generated as known at midnight at the start of this day';

CREATE TABLE gen.return_rate (
    segment_code ref.code     PRIMARY KEY REFERENCES ref.retailer_segment,
    return_rate  numeric(4,3) NOT NULL CHECK (return_rate BETWEEN 0 AND 1)
);
COMMENT ON TABLE gen.return_rate IS 'Share of delivered outbound parcels that come back, by retailer segment';

-- Parcels delivered on the first days of the data window were booked up to three days
-- before it, so the event log needs the month before the window too.
SELECT partman.create_partition_time('ops.parcel_event', ARRAY['2025-08-01 00:00+00'::timestamptz]);
