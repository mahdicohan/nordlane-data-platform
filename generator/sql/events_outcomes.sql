-- Event step, part 1: what happens after the last delivery attempt. Recipients collect
-- locker parcels (or not, then they go back to the retailer), and some delivered
-- parcels are returned. Everything is cut at the as-of time: what happens later is not
-- in the data yet. Runs after the operations simulation and can run again on its own.

-- Undo a previous run of this step.
UPDATE ops.parcel
SET status = 'in_locker', collected_at = NULL
WHERE status IN ('collected', 'returned_to_retailer') AND delivered_at IS NOT NULL;
TRUNCATE ops.parcel_return RESTART IDENTITY;
TRUNCATE ops.parcel_event RESTART IDENTITY;

DROP TABLE IF EXISTS pg_temp.run;
CREATE TEMP TABLE run AS
SELECT e.*, r.seed, (e.as_of_date::timestamp AT TIME ZONE e.timezone) AS as_of
FROM gen.event_parameter AS e
CROSS JOIN gen.run_parameter AS r;

DROP TABLE IF EXISTS pg_temp.op_day;
CREATE TEMP TABLE op_day (day date PRIMARY KEY);
INSERT INTO op_day SELECT delivery_date FROM gen.daily_volume WHERE parcels > 0;

-- Locker collection. A lognormal dwell time from the moment the parcel was placed;
-- a collection that would fall at night moves to the next day's collection hours.
DROP TABLE IF EXISTS pg_temp.locker_outcome;
CREATE TEMP TABLE locker_outcome AS
WITH dwell AS (
    SELECT p.parcel_id, p.delivered_at,
           ((p.delivered_at
             + exp(ln(e.collect_median_hours) + e.collect_sigma * gen.normal(e.seed, 'collect', p.parcel_id::text))
               * interval '1 hour') AT TIME ZONE e.timezone) AS local_candidate
    FROM ops.parcel AS p
    CROSS JOIN run AS e
    WHERE p.status = 'in_locker'
),
collected AS (
    SELECT d.parcel_id, d.delivered_at,
           CASE WHEN d.local_candidate::time >= e.collect_from AND d.local_candidate::time < e.collect_to
                THEN d.local_candidate AT TIME ZONE e.timezone
                ELSE ((d.local_candidate::date
                       + CASE WHEN d.local_candidate::time >= e.collect_to THEN 1 ELSE 0 END
                       + e.collect_from
                       + gen.uniform(e.seed, 'collect_time', d.parcel_id::text) * (e.collect_to - e.collect_from))
                      AT TIME ZONE e.timezone)
           END AS collect_at,
           (d.delivered_at AT TIME ZONE e.timezone)::date + e.locker_hold_days AS hold_until
    FROM dwell AS d
    CROSS JOIN run AS e
)
SELECT c.parcel_id,
       CASE WHEN (c.collect_at AT TIME ZONE e.timezone)::date <= c.hold_until AND c.collect_at <= e.as_of
            THEN c.collect_at END AS collected_at,
       CASE WHEN (c.collect_at AT TIME ZONE e.timezone)::date > c.hold_until THEN c.hold_until END AS expired_on
FROM collected AS c
CROSS JOIN run AS e;

UPDATE ops.parcel AS p
SET status = 'collected', collected_at = lo.collected_at
FROM locker_outcome AS lo
WHERE p.parcel_id = lo.parcel_id AND lo.collected_at IS NOT NULL;

-- Handover back to the retailer on the next operating day: parcels whose delivery ended
-- (refused, damaged, third failure) and locker parcels not collected in time.
DROP TABLE IF EXISTS pg_temp.handover;
CREATE TEMP TABLE handover AS
WITH ended AS (
    SELECT a.parcel_id, (max(a.attempted_at) AT TIME ZONE e.timezone)::date AS from_day
    FROM ops.delivery_attempt AS a
    JOIN ops.parcel AS p USING (parcel_id)
    CROSS JOIN run AS e
    WHERE p.status = 'returned_to_retailer' AND p.delivered_at IS NULL
    GROUP BY a.parcel_id, e.timezone
    UNION ALL
    SELECT parcel_id, expired_on FROM locker_outcome WHERE expired_on IS NOT NULL
),
timed AS (
    SELECT en.parcel_id,
           ((nd.day + e.handover_from
             + gen.uniform(e.seed, 'handover', en.parcel_id::text) * (e.handover_to - e.handover_from))
            AT TIME ZONE e.timezone) AS returned_at
    FROM ended AS en
    CROSS JOIN run AS e
    CROSS JOIN LATERAL (SELECT min(day) AS day FROM op_day WHERE day > en.from_day) AS nd
)
SELECT t.parcel_id, t.returned_at
FROM timed AS t
CROSS JOIN run AS e
WHERE t.returned_at <= e.as_of;

UPDATE ops.parcel AS p
SET status = 'returned_to_retailer'
FROM handover AS h
WHERE p.parcel_id = h.parcel_id AND p.status = 'in_locker';

-- Returns. Each delivered parcel is returned with its segment's rate. The request comes
-- lognormal days after the recipient received it; for Christmas gifts the days count
-- from the day after Christmas.
INSERT INTO ops.parcel_return (parcel_id, service_code, requested_at, collected_at, returned_to_retailer_at)
WITH delivered AS (
    SELECT p.parcel_id, rt.segment_code, rr.return_rate,
           (coalesce(p.collected_at, p.delivered_at) AT TIME ZONE e.timezone)::date AS received_day
    FROM ops.parcel AS p
    JOIN ref.retailer AS rt USING (retailer_id)
    JOIN gen.return_rate AS rr ON rr.segment_code = rt.segment_code
    CROSS JOIN run AS e
    WHERE p.status IN ('delivered', 'collected') AND rr.return_rate > 0
),
received AS (
    SELECT d.parcel_id, d.return_rate,
           CASE WHEN d.segment_code = e.gift_segment
                     AND d.received_day BETWEEN e.gift_delivered_from AND e.gift_delivered_to
                     AND gen.uniform(e.seed, 'gift', d.parcel_id::text) < e.gift_share
                THEN e.gift_clock_starts ELSE d.received_day END
           + greatest(1, round(exp(ln(e.return_median_days)
                                   + e.return_sigma * gen.normal(e.seed, 'return_delay', d.parcel_id::text))))::integer
               AS request_day
    FROM delivered AS d
    CROSS JOIN run AS e
),
requested AS (
    SELECT r.parcel_id, r.request_day,
           ((r.request_day + e.request_from
             + gen.uniform(e.seed, 'return_time', r.parcel_id::text) * (e.request_to - e.request_from))
            AT TIME ZONE e.timezone) AS requested_at,
           gen.uniform(e.seed, 'return_service', r.parcel_id::text) < e.home_pickup_share AS home_pickup
    FROM received AS r
    CROSS JOIN run AS e
    WHERE gen.uniform(e.seed, 'return', r.parcel_id::text) < r.return_rate
),
collected AS (
    SELECT q.*,
           ((cd.day + CASE WHEN q.home_pickup THEN e.pickup_from ELSE e.dropoff_from END
             + gen.uniform(e.seed, 'return_collect', q.parcel_id::text)
               * CASE WHEN q.home_pickup THEN e.pickup_to - e.pickup_from ELSE e.dropoff_to - e.dropoff_from END)
            AT TIME ZONE e.timezone) AS collected_at,
           ((hd.day + e.handover_from
             + gen.uniform(e.seed, 'return_handover', q.parcel_id::text) * (e.handover_to - e.handover_from))
            AT TIME ZONE e.timezone) AS returned_at
    FROM requested AS q
    CROSS JOIN run AS e
    CROSS JOIN LATERAL (SELECT min(day) AS day FROM op_day WHERE day > q.request_day) AS cd
    CROSS JOIN LATERAL (SELECT min(day) AS day FROM op_day WHERE day > cd.day) AS hd
    WHERE q.requested_at <= e.as_of
)
SELECT c.parcel_id,
       CASE WHEN c.home_pickup THEN 'return_home_pickup' ELSE 'return_locker_dropoff' END,
       c.requested_at,
       CASE WHEN c.collected_at <= e.as_of THEN c.collected_at END,
       CASE WHEN c.returned_at <= e.as_of THEN c.returned_at END
FROM collected AS c
CROSS JOIN run AS e
ORDER BY c.requested_at;

-- Work tables for parts 2 and 3. Events are collected here first, so they can be
-- written to the log in the order they arrived.
DROP TABLE IF EXISTS pg_temp.parcel_chunk;
CREATE TEMP TABLE parcel_chunk (from_date date NOT NULL, to_date date NOT NULL);
DROP TABLE IF EXISTS pg_temp.ingest_month;
CREATE TEMP TABLE ingest_month (from_ts timestamptz NOT NULL, to_ts timestamptz NOT NULL);
DROP TABLE IF EXISTS pg_temp.event_stage;
CREATE TEMP TABLE event_stage (
    stage_id      bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    event_id      uuid             NOT NULL,
    tracking_code text             NOT NULL,
    event_type    text             NOT NULL,
    event_time    timestamptz      NOT NULL,
    ingested_at   timestamptz      NOT NULL,
    source        text             NOT NULL,
    tour_id       bigint,
    lat           double precision,
    lon           double precision
);
