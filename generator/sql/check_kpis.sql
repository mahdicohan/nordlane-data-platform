-- Normal-day KPIs of the generated data, compared with kpi_sanity_ranges by
-- nordlane-check-data. The warehouse defines the reported metrics; these queries only
-- check that the generator produces a realistic business.
WITH normal_day AS (
    SELECT d::date AS day
    FROM generate_series(%(from_date)s::date, %(to_date)s::date, interval '1 day') AS g(d)
    WHERE extract(isodow FROM d) <= 5
),
tour AS (
    SELECT t.* FROM ops.tour AS t WHERE t.tour_date IN (SELECT day FROM normal_day)
),
first_home AS (
    -- First attempt of parcels with a promised window; early or late is not on time.
    SELECT (a.attempted_at BETWEEN p.window_start AND p.window_end) AS on_time
    FROM ops.delivery_attempt AS a
    JOIN ops.parcel AS p USING (parcel_id)
    JOIN ops.stop AS s USING (stop_id)
    WHERE a.attempt_number = 1 AND s.recipient_id IS NOT NULL AND p.window_start IS NOT NULL
      AND p.planned_delivery_date IN (SELECT day FROM normal_day)
),
first_attempt AS (
    SELECT (a.outcome = 'delivered') AS ok
    FROM ops.delivery_attempt AS a
    JOIN ops.parcel AS p USING (parcel_id)
    WHERE a.attempt_number = 1 AND p.planned_delivery_date IN (SELECT day FROM normal_day)
),
tour_hours AS (
    -- Courier productivity on home routes: evening tours. Day tours fill lockers, with
    -- few stops and long drives.
    SELECT t.vehicle_type_code, count(s.stop_id) AS stops,
           extract(epoch FROM t.ended_at - t.started_at) / 3600 AS hours
    FROM tour AS t
    JOIN ops.stop AS s USING (tour_id)
    WHERE t.wave = 'evening'
    GROUP BY t.tour_id, t.vehicle_type_code, t.ended_at, t.started_at
),
eta AS (
    SELECT abs(extract(epoch FROM s.arrived_at - s.planned_arrival)) / 60 AS minutes
    FROM ops.stop AS s
    JOIN tour AS t USING (tour_id)
),
attempt AS (
    SELECT a.outcome, t.vehicle_code, vt.zero_tailpipe
    FROM ops.delivery_attempt AS a
    JOIN ops.stop AS s USING (stop_id)
    JOIN tour AS t USING (tour_id)
    JOIN ref.vehicle_type AS vt ON vt.vehicle_type_code = t.vehicle_type_code
),
vehicle_cost AS (
    SELECT *
    FROM unnest(%(vehicle_types)s::text[], %(vehicle_fixed)s::numeric[], %(vehicle_km)s::numeric[])
        AS v(vehicle_type_code, fixed_per_day, per_km)
),
cost AS (
    -- One courier shift per own tour; a vehicle costs its day rate once per day, even
    -- when it runs a day and an evening tour; partners are paid per parcel carried.
    SELECT
        (SELECT sum(CASE t.wave WHEN 'day' THEN %(day_paid_hours)s::numeric ELSE %(evening_paid_hours)s::numeric END)
                * %(courier_cost_per_hour)s::numeric
         FROM tour AS t WHERE t.vehicle_code IS NOT NULL) AS courier,
        (SELECT sum(vc.fixed_per_day)
         FROM (SELECT DISTINCT tour_date, vehicle_code, vehicle_type_code::text FROM tour WHERE vehicle_code IS NOT NULL) AS v
         JOIN vehicle_cost AS vc USING (vehicle_type_code)) AS vehicle_days,
        (SELECT sum(t.distance_km * vc.per_km)
         FROM tour AS t JOIN vehicle_cost AS vc ON vc.vehicle_type_code = t.vehicle_type_code::text
         WHERE t.vehicle_code IS NOT NULL) AS vehicle_km,
        (SELECT count(*) FROM attempt WHERE vehicle_code IS NULL) * %(partner_price_per_parcel)s::numeric AS partner,
        (SELECT count(*) FROM attempt WHERE outcome = 'delivered') AS delivered
),
revenue AS (
    -- List price valid on the booking day, less the retailer's tier discount.
    SELECT avg(sp.list_price_sek * (1 - rt.discount_rate)) AS per_parcel
    FROM ops.parcel AS p
    JOIN ref.retailer AS r USING (retailer_id)
    JOIN ref.retailer_tier AS rt USING (tier_code)
    JOIN ref.service_price AS sp
      ON sp.service_code = p.service_code
     AND sp.valid_during @> (p.booked_at AT TIME ZONE %(timezone)s)::date
    WHERE p.planned_delivery_date IN (SELECT day FROM normal_day)
)
SELECT 'on_time_rate', avg(on_time::int)::float FROM first_home
UNION ALL SELECT 'first_attempt_success_rate', avg(ok::int)::float FROM first_attempt
UNION ALL SELECT 'cost_per_delivered_parcel_sek',
                 ((courier + vehicle_days + vehicle_km + partner) / nullif(delivered, 0)
                  + %(handling_cost_per_parcel)s::numeric)::float
          FROM cost
UNION ALL SELECT 'realised_revenue_per_parcel_sek', per_parcel::float FROM revenue
UNION ALL SELECT 'stops_per_route_hour_van', (sum(stops) / sum(hours))::float
          FROM tour_hours WHERE vehicle_type_code = 'electric_van'
UNION ALL SELECT 'stops_per_route_hour_bike', (sum(stops) / sum(hours))::float
          FROM tour_hours WHERE vehicle_type_code = 'cargo_bike'
UNION ALL SELECT 'eta_error_p50_minutes', percentile_cont(0.5) WITHIN GROUP (ORDER BY minutes) FROM eta
UNION ALL SELECT 'eta_error_p90_minutes', percentile_cont(0.9) WITHIN GROUP (ORDER BY minutes) FROM eta
UNION ALL SELECT 'zero_tailpipe_share', avg(zero_tailpipe::int)::float FROM attempt WHERE outcome = 'delivered';
