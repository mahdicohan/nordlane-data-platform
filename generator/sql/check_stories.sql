-- The stories of the company profile, measured on the generated data and compared with
-- story_checks by nordlane-check-data.
WITH first_home AS (
    SELECT p.planned_delivery_date AS day, z.zone_code,
           (a.attempted_at BETWEEN p.window_start AND p.window_end) AS on_time
    FROM ops.delivery_attempt AS a
    JOIN ops.parcel AS p USING (parcel_id)
    JOIN ops.recipient AS r USING (recipient_id)
    JOIN ref.zone AS z USING (zone_id)
    WHERE a.attempt_number = 1 AND p.window_start IS NOT NULL
      AND p.planned_delivery_date IN (%(black_friday)s::date, %(heavy_snow)s::date)
),
gift_returns AS (
    SELECT (pr.requested_at AT TIME ZONE %(timezone)s)::date AS day
    FROM ops.parcel_return AS pr
    JOIN ops.parcel AS p USING (parcel_id)
    JOIN ref.retailer AS r USING (retailer_id)
    WHERE r.segment_code = %(gift_segment)s
)
SELECT 'black_friday_zone_on_time', avg(on_time::int)::float
FROM first_home WHERE day = %(black_friday)s::date AND zone_code = %(story_zone)s
UNION ALL
SELECT 'black_friday_network_on_time', avg(on_time::int)::float
FROM first_home WHERE day = %(black_friday)s::date
UNION ALL
SELECT 'peak_week_zero_tailpipe', avg(vt.zero_tailpipe::int)::float
FROM ops.delivery_attempt AS a
JOIN ops.stop AS s USING (stop_id)
JOIN ops.tour AS t USING (tour_id)
JOIN ref.vehicle_type AS vt ON vt.vehicle_type_code = t.vehicle_type_code
WHERE a.outcome = 'delivered' AND t.tour_date BETWEEN %(peak_week_start)s::date AND %(peak_week_start)s::date + 6
UNION ALL
SELECT 'heavy_snow_on_time', avg(on_time::int)::float
FROM first_home WHERE day = %(heavy_snow)s::date
UNION ALL
SELECT 'january_returns_peak_ratio',
       count(*) FILTER (WHERE day BETWEEN %(gift_clock_starts)s::date + 1 AND %(gift_clock_starts)s::date + 7)::float
       / nullif(count(*) FILTER (WHERE day BETWEEN %(gift_delivered_to)s::date - 6 AND %(gift_delivered_to)s::date), 0)
FROM gift_returns;
