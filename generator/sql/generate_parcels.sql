-- Parcels for every planned delivery day. Each order draws its retailer, recipient,
-- service, delivery window and booking time from gen.uniform() with the order as key;
-- its parcels (one or two) share all of them. Reads the gen plan tables.
-- Local times are Europe/Stockholm; they are stored as timestamptz.
INSERT INTO ops.parcel (tracking_code, retailer_id, retailer_order_ref, recipient_id, service_code,
                        locker_id, booked_at, planned_delivery_date, window_start, window_end, status)
WITH parameter AS (
    SELECT seed, two_parcel_order_share, (SELECT max(recipient_id) FROM ops.recipient) AS recipients
    FROM gen.run_parameter
),
-- Cumulative share boundaries as arrays: width_bucket() finds the bucket of a uniform
-- number by binary search, so no join per parcel is needed.
retailer AS (
    SELECT array_agg(lower_bound ORDER BY retailer_code) AS bounds,
           array_agg(retailer_id ORDER BY retailer_code) AS ids,
           array_agg(retailer_code ORDER BY retailer_code) AS codes,
           array_agg(segment_code::text ORDER BY retailer_code) AS segments
    FROM (
        SELECT r.retailer_id, r.retailer_code, r.segment_code,
               coalesce(sum(v.volume_share) OVER (ORDER BY r.retailer_code
                        ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING), 0)::double precision AS lower_bound
        FROM ref.retailer AS r JOIN gen.retailer_volume AS v USING (retailer_code)
    ) AS cumulative
),
service AS (
    SELECT segment_code::text, array_agg(lower_bound ORDER BY service_code) AS bounds,
           array_agg(service_code::text ORDER BY service_code) AS codes
    FROM (
        SELECT segment_code, service_code,
               coalesce(sum(share) OVER (PARTITION BY segment_code ORDER BY service_code
                        ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING), 0)::double precision AS lower_bound
        FROM gen.service_mix
    ) AS cumulative
    GROUP BY segment_code
),
booking AS (
    SELECT service_code::text, array_agg(lower_bound ORDER BY lead_days) AS bounds,
           array_agg(lead_days ORDER BY lead_days) AS lead_days,
           array_agg(earliest ORDER BY lead_days) AS earliest,
           array_agg(latest ORDER BY lead_days) AS latest
    FROM (
        SELECT service_code, lead_days, earliest, latest,
               coalesce(sum(share) OVER (PARTITION BY service_code ORDER BY lead_days
                        ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING), 0)::double precision AS lower_bound
        FROM gen.booking_rule
    ) AS cumulative
    GROUP BY service_code
),
slot AS (
    SELECT service_code::text, array_agg(slot_start ORDER BY slot_number) AS starts,
           array_agg(slot_end ORDER BY slot_number) AS ends
    FROM gen.service_slot
    GROUP BY service_code
),
customer_order AS (
    SELECT d.delivery_date, o.order_number,
           width_bucket(gen.uniform(p.seed, 'retailer', k.order_key), r.bounds) AS retailer_index,
           1 + floor(gen.uniform(p.seed, 'recipient', k.order_key) * p.recipients)::bigint AS recipient_id,
           gen.uniform(p.seed, 'service', k.order_key) AS u_service,
           gen.uniform(p.seed, 'lead', k.order_key) AS u_lead,
           gen.uniform(p.seed, 'booked', k.order_key) AS u_booked,
           gen.uniform(p.seed, 'slot', k.order_key) AS u_slot,
           CASE WHEN gen.uniform(p.seed, 'size', k.order_key) < p.two_parcel_order_share THEN 2 ELSE 1 END AS parcels
    FROM gen.daily_volume AS d
    CROSS JOIN LATERAL generate_series(1, d.orders) AS o(order_number)
    CROSS JOIN LATERAL (SELECT d.delivery_date::text || ':' || o.order_number AS order_key) AS k
    CROSS JOIN parameter AS p
    CROSS JOIN retailer AS r
),
with_service AS (
    SELECT co.*, r.ids[co.retailer_index] AS retailer_id, r.codes[co.retailer_index] AS retailer_code,
           s.codes[width_bucket(co.u_service, s.bounds)] AS service_code
    FROM customer_order AS co
    CROSS JOIN retailer AS r
    JOIN service AS s ON s.segment_code = r.segments[co.retailer_index]
),
booked AS (
    SELECT ws.*, b.lead_days[i] AS lead_days,
           ((ws.delivery_date - b.lead_days[i]) + b.earliest[i]
               + ws.u_booked * (b.latest[i] - b.earliest[i])) AT TIME ZONE 'Europe/Stockholm' AS booked_at
    FROM with_service AS ws
    JOIN booking AS b USING (service_code)
    CROSS JOIN LATERAL (SELECT width_bucket(ws.u_lead, b.bounds) AS i) AS pick
),
windowed AS (
    SELECT bk.*,
           CASE WHEN sl.starts IS NOT NULL
                THEN (bk.delivery_date + sl.starts[w.i]) AT TIME ZONE 'Europe/Stockholm'
                WHEN sv.window_hours IS NOT NULL THEN bk.booked_at   -- express: from booking
           END AS window_start,
           CASE WHEN sl.starts IS NOT NULL
                THEN (bk.delivery_date + sl.ends[w.i]) AT TIME ZONE 'Europe/Stockholm'
                WHEN sv.window_hours IS NOT NULL THEN bk.booked_at + sv.window_hours * interval '1 hour'
           END AS window_end
    FROM booked AS bk
    JOIN ref.service AS sv ON sv.service_code = bk.service_code
    LEFT JOIN slot AS sl ON sl.service_code = bk.service_code
    CROSS JOIN LATERAL (SELECT 1 + floor(bk.u_slot * coalesce(cardinality(sl.starts), 1))::integer AS i) AS w
)
SELECT 'NL' || lpad((row_number() OVER (ORDER BY wd.delivery_date, wd.order_number, n.parcel_number))::text, 10, '0') || 'SE',
       wd.retailer_id,
       wd.retailer_code || '-' || to_char(wd.delivery_date, 'YYMMDD') || '-' || wd.order_number,
       wd.recipient_id,
       wd.service_code,
       nearest.locker_id,
       wd.booked_at,
       wd.delivery_date,
       wd.window_start,
       wd.window_end,
       'booked'
FROM windowed AS wd
CROSS JOIN LATERAL generate_series(1, wd.parcels) AS n(parcel_number)
JOIN ops.recipient AS rc ON rc.recipient_id = wd.recipient_id
-- Locker parcels go to the locker nearest to the recipient (GiST index on ref.locker).
LEFT JOIN LATERAL (
    SELECT l.locker_id FROM ref.locker AS l
    WHERE wd.service_code = 'locker'
    ORDER BY l.geom <-> rc.geom
    LIMIT 1
) AS nearest ON true
ORDER BY wd.delivery_date, wd.order_number, n.parcel_number;
