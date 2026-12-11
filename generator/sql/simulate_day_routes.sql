-- Operations simulation, part 2: tours from gen.day_plan, stops in route order, planned
-- and actual times, delivery attempts, and the next state of every parcel that was due.
-- Reads the temp table due (part 1). All random values come from gen.uniform/gen.normal
-- with stable keys, so the same seed gives the same day.

-- Tours. Vehicles and couriers are taken per hub; which couriers work changes every day.
INSERT INTO ops.tour (tour_date, wave, hub_code, zone_id, vehicle_type_code, vehicle_code, courier_id,
                      planned_start, started_at)
WITH plan AS (
    SELECT dp.wave, dp.zone_id, dp.vehicle_type, dp.tours,
           CASE WHEN dp.vehicle_type = 'cargo_bike'
                THEN (SELECT min(home_hub_code) FROM ref.vehicle WHERE vehicle_type_code = 'cargo_bike')
                ELSE z.home_hub_code END AS hub_code
    FROM gen.day_plan AS dp
    JOIN ref.zone AS z USING (zone_id)
),
numbered AS (
    SELECT p.*, row_number() OVER (PARTITION BY p.wave, p.hub_code, p.vehicle_type ORDER BY p.zone_id, n) AS slot
    FROM plan AS p
    CROSS JOIN LATERAL generate_series(1, p.tours) AS n
),
vehicle AS (
    SELECT vehicle_code, vehicle_type_code, home_hub_code,
           row_number() OVER (PARTITION BY home_hub_code, vehicle_type_code ORDER BY vehicle_code) AS slot
    FROM ref.vehicle
),
courier AS (
    SELECT c.courier_id, c.home_hub_code,
           CASE c.contract_type WHEN 'full_time' THEN 'day' ELSE 'evening' END AS wave,
           row_number() OVER (PARTITION BY c.home_hub_code, c.contract_type
                              ORDER BY gen.uniform(r.seed, 'roster', d.day::text || ':' || c.courier_id)) AS slot
    FROM ref.courier AS c
    CROSS JOIN gen.sim_day AS d
    CROSS JOIN gen.run_parameter AS r
    WHERE c.hired_on <= d.day AND (c.left_on IS NULL OR c.left_on > d.day)
)
SELECT d.day, n.wave, n.hub_code, n.zone_id, n.vehicle_type, v.vehicle_code, c.courier_id, start.at, start.at
FROM numbered AS n
CROSS JOIN gen.sim_day AS d
CROSS JOIN gen.delivery_parameter AS dp
CROSS JOIN LATERAL (
    SELECT (d.day + CASE n.wave WHEN 'day' THEN dp.day_wave_start ELSE dp.evening_wave_start END)
           AT TIME ZONE dp.timezone AS at
) AS start
LEFT JOIN vehicle AS v
       ON n.vehicle_type <> 'partner_van' AND v.home_hub_code = n.hub_code
      AND v.vehicle_type_code = n.vehicle_type AND v.slot = n.slot
LEFT JOIN courier AS c
       ON n.vehicle_type <> 'partner_van' AND c.home_hub_code = n.hub_code
      AND c.wave = n.wave AND c.slot = n.slot
ORDER BY n.wave, n.zone_id, n.vehicle_type, n.slot;

-- Tours of the day with their share of the zone's parcels (bikes first, then vans, then
-- partners) and what their legs are computed from.
DROP TABLE IF EXISTS pg_temp.day_tour;
CREATE TEMP TABLE day_tour AS
SELECT t.tour_id, t.wave, t.zone_id, t.planned_start, h.lat AS hub_lat, h.lon AS hub_lon,
       coalesce(sum(dp.parcels::numeric / dp.tours) OVER (
           PARTITION BY t.wave, t.zone_id
           ORDER BY array_position(ARRAY['cargo_bike', 'electric_van', 'partner_van'], t.vehicle_type_code::text), t.tour_id
           ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING), 0) AS parcels_before,
       array_position(ARRAY['cargo_bike', 'electric_van', 'partner_van'], t.vehicle_type_code::text) AS type_order,
       zt.detour_factor,
       CASE WHEN t.vehicle_type_code = 'cargo_bike' THEN dpar.bike_speed_kmh ELSE zt.road_speed_kmh END AS speed_kmh,
       CASE t.wave WHEN 'day' THEN dpar.congestion_day ELSE dpar.congestion_evening END AS congestion,
       exp(dpar.tour_speed_sigma * gen.normal(r.seed, 'tour', t.tour_id::text)) AS tour_factor,
       dc.delay_factor * CASE WHEN t.wave = 'evening' AND dc.dark_evening THEN dpar.darkness_factor ELSE 1 END
           AS condition_factor
FROM ops.tour AS t
CROSS JOIN gen.sim_day AS d
CROSS JOIN gen.delivery_parameter AS dpar
CROSS JOIN gen.run_parameter AS r
JOIN gen.day_plan AS dp ON dp.wave = t.wave AND dp.zone_id = t.zone_id AND dp.vehicle_type = t.vehicle_type_code
JOIN ref.hub AS h ON h.hub_code = t.hub_code
JOIN gen.zone_travel AS zt ON zt.zone_id = t.zone_id
JOIN gen.day_condition AS dc ON dc.day = d.day
WHERE t.tour_date = d.day;

-- Stops: one per address and window, or per locker. Routes follow the strip method:
-- the area is cut into east-west strips and served strip by strip, alternating
-- direction. Each zone's stops are cut into tours along such a snake, so a tour covers
-- a compact block. Within a tour, stops are grouped by the hour their window ends
-- (lockers, which have no window, first) and each group is served as its own snake.
DROP TABLE IF EXISTS pg_temp.routed;
CREATE TEMP TABLE routed AS
WITH stop_unit AS (
    SELECT wave, zone_id, stop_key,
           min(recipient_id) FILTER (WHERE target = 'home') AS recipient_id,
           min(locker_id) AS locker_id,
           min(lat) AS lat, min(lon) AS lon,
           min(window_start) AS window_start, min(window_end) AS window_end,
           count(*) AS parcels, bool_or(cold_chain) AS cold_chain, max(booked_at) AS latest_booking,
           min(dwelling_type) FILTER (WHERE target = 'home') AS dwelling_type
    FROM due
    GROUP BY wave, zone_id, stop_key
),
zone_box AS (
    SELECT u.wave, u.zone_id, min(u.lat) AS lat_min, max(u.lat) AS lat_max,
           greatest(1, round(sqrt((SELECT count(*) FROM day_tour AS t
                                   WHERE t.wave = u.wave AND t.zone_id = u.zone_id)))) AS strips
    FROM stop_unit AS u
    GROUP BY u.wave, u.zone_id
),
zone_strip AS (
    SELECT u.*, least(b.strips - 1, floor((u.lat - b.lat_min) / greatest(b.lat_max - b.lat_min, 1e-9) * b.strips))
               AS strip
    FROM stop_unit AS u
    JOIN zone_box AS b USING (wave, zone_id)
),
ordered AS (
    SELECT z.*,
           sum(z.parcels) OVER (PARTITION BY z.wave, z.zone_id
                                ORDER BY z.strip, CASE WHEN mod(z.strip::integer, 2) = 0 THEN z.lon ELSE -z.lon END,
                                         z.stop_key) - z.parcels / 2.0 AS parcel_mid
    FROM zone_strip AS z
),
bounds AS (
    SELECT wave, zone_id,
           array_agg(parcels_before ORDER BY type_order, tour_id) AS lower,
           array_agg(tour_id ORDER BY type_order, tour_id) AS ids
    FROM day_tour
    GROUP BY wave, zone_id
),
assigned AS (
    SELECT o.wave, o.zone_id, o.stop_key, o.recipient_id, o.locker_id, o.lat, o.lon, o.window_start, o.window_end,
           o.parcels, o.cold_chain, o.latest_booking, o.dwelling_type,
           b.ids[width_bucket(o.parcel_mid, b.lower)] AS tour_id,
           -- Hour in which the window ends: 20 for 17-20, 22 for 19-22 and same day.
           coalesce(ceil(extract(epoch FROM (o.window_end AT TIME ZONE p.timezone)::time) / 3600), 0) AS window_group
    FROM ordered AS o
    JOIN bounds AS b USING (wave, zone_id)
    CROSS JOIN gen.delivery_parameter AS p
),
tour_box AS (
    SELECT tour_id, window_group, min(lat) AS lat_min, max(lat) AS lat_max,
           greatest(1, round(sqrt(count(*) / 2.0))) AS strips
    FROM assigned
    GROUP BY tour_id, window_group
),
tour_strip AS (
    SELECT a.*, least(b.strips - 1, floor((a.lat - b.lat_min) / greatest(b.lat_max - b.lat_min, 1e-9) * b.strips))
               AS strip
    FROM assigned AS a
    JOIN tour_box AS b USING (tour_id, window_group)
)
SELECT t.*,
       row_number() OVER (PARTITION BY t.tour_id
                          ORDER BY t.window_group, t.strip,
                                   CASE WHEN mod(t.strip::integer, 2) = 0 THEN t.lon ELSE -t.lon END, t.stop_key)
           AS stop_sequence
FROM tour_strip AS t;

-- Times. Planned times (the ETA given to the recipient) use expected values; actual times
-- add the tour's speed of the day, the variation of each leg and service, weather and darkness.
DROP TABLE IF EXISTS pg_temp.timed;
CREATE TEMP TABLE timed AS
WITH leg AS (
    SELECT r.*, t.planned_start, t.tour_factor, t.condition_factor, t.hub_lat, t.hub_lon,
           ST_DistanceSphere(
               ST_MakePoint(coalesce(lag(r.lon) OVER w, t.hub_lon), coalesce(lag(r.lat) OVER w, t.hub_lat)),
               ST_MakePoint(r.lon, r.lat)) / 1000 * t.detour_factor AS road_km,
           t.speed_kmh, t.congestion
    FROM routed AS r
    JOIN day_tour AS t USING (tour_id)
    WINDOW w AS (PARTITION BY r.tour_id ORDER BY r.stop_sequence)
),
minutes AS (
    SELECT l.*,
           l.road_km / l.speed_kmh * 60 * l.congestion AS leg_plan,
           CASE WHEN l.locker_id IS NOT NULL AND l.recipient_id IS NULL
                THEN p.locker_fixed_minutes + p.locker_parcel_minutes * l.parcels
                ELSE CASE l.dwelling_type WHEN 'apartment' THEN p.apartment_median * exp(p.apartment_sigma ^ 2 / 2)
                                          ELSE p.house_median * exp(p.house_sigma ^ 2 / 2) END
                     + p.extra_parcel_minutes * (l.parcels - 1)
                     + CASE WHEN l.cold_chain THEN p.cold_chain_extra ELSE 0 END
           END AS service_plan,
           exp(p.leg_speed_sigma * gen.normal(r.seed, 'leg', l.tour_id || ':' || l.stop_sequence)) AS leg_noise,
           CASE WHEN l.locker_id IS NOT NULL AND l.recipient_id IS NULL
                THEN p.locker_fixed_minutes + p.locker_parcel_minutes * l.parcels
                ELSE exp(ln(CASE l.dwelling_type WHEN 'apartment' THEN p.apartment_median ELSE p.house_median END)
                         + CASE l.dwelling_type WHEN 'apartment' THEN p.apartment_sigma ELSE p.house_sigma END
                           * gen.normal(r.seed, 'service', l.tour_id || ':' || l.stop_sequence))
                     + p.extra_parcel_minutes * (l.parcels - 1)
                     + CASE WHEN l.cold_chain THEN p.cold_chain_extra ELSE 0 END
           END AS service_draw
    FROM leg AS l
    CROSS JOIN gen.delivery_parameter AS p
    CROSS JOIN gen.run_parameter AS r
),
actual AS (
    SELECT m.*,
           m.leg_plan * m.leg_noise * m.tour_factor * m.condition_factor AS leg_actual,
           m.service_draw * m.tour_factor * m.condition_factor AS service_actual
    FROM minutes AS m
)
-- A stop cannot be served before its parcels were booked: an express parcel booked
-- during the wave is brought out 20 minutes after booking at the earliest, and the
-- courier waits for it. The wait delays every later stop too. Without waits, a stop is
-- reached at start + c (c = driving and service minutes before it); with waits it is
-- start + c + the largest wait any stop so far needed, (release - start - c), or 0.
SELECT waited.*, waited.arrived_at + waited.service_actual * interval '1 minute' AS departed_at
FROM (
    SELECT c.tour_id, c.stop_sequence, c.wave, c.zone_id, c.stop_key, c.recipient_id, c.locker_id,
           c.lat, c.lon, c.road_km, c.speed_kmh, c.congestion, c.tour_factor, c.condition_factor,
           c.hub_lat, c.hub_lon, c.service_actual,
           c.planned_start + (c.c_plan + greatest(0, max(c.release_minutes - c.c_plan) OVER w))
                             * interval '1 minute' AS planned_arrival,
           c.planned_start + (c.c_actual + greatest(0, max(c.release_minutes - c.c_actual) OVER w))
                             * interval '1 minute' AS arrived_at
    FROM (
        SELECT a.*,
               sum(a.leg_plan) OVER w + sum(a.service_plan) OVER w - a.service_plan AS c_plan,
               sum(a.leg_actual) OVER w + sum(a.service_actual) OVER w - a.service_actual AS c_actual,
               extract(epoch FROM a.latest_booking + interval '20 minutes' - a.planned_start) / 60
                   AS release_minutes
        FROM actual AS a
        WINDOW w AS (PARTITION BY a.tour_id ORDER BY a.stop_sequence ROWS UNBOUNDED PRECEDING)
    ) AS c
    WINDOW w AS (PARTITION BY c.tour_id ORDER BY c.stop_sequence ROWS UNBOUNDED PRECEDING)
) AS waited;

INSERT INTO ops.stop (tour_id, stop_sequence, recipient_id, locker_id, planned_arrival, arrived_at, departed_at)
SELECT tour_id, stop_sequence,
       CASE WHEN locker_id IS NULL THEN recipient_id END, locker_id,
       planned_arrival, arrived_at, departed_at
FROM timed
ORDER BY tour_id, stop_sequence;

-- The tour ends back at its hub.
UPDATE ops.tour AS t
SET ended_at = last.departed_at + last.back_km / last.speed_kmh * 60 * last.congestion
                                  * last.tour_factor * last.condition_factor * interval '1 minute',
    distance_km = round((last.km + last.back_km)::numeric, 1)
FROM (
    SELECT DISTINCT ON (tm.tour_id) tm.tour_id, tm.departed_at, tm.speed_kmh, tm.congestion,
           tm.tour_factor, tm.condition_factor,
           sum(tm.road_km) OVER (PARTITION BY tm.tour_id) AS km,
           ST_DistanceSphere(ST_MakePoint(tm.lon, tm.lat), ST_MakePoint(tm.hub_lon, tm.hub_lat)) / 1000
               * dt.detour_factor AS back_km
    FROM timed AS tm
    JOIN day_tour AS dt USING (tour_id)
    ORDER BY tm.tour_id, tm.stop_sequence DESC
) AS last
WHERE t.tour_id = last.tour_id;

-- Delivery attempts. Home attempts fail more often in snow; locker deliveries fail when
-- the locker is full.
DROP TABLE IF EXISTS pg_temp.outcome;
CREATE TEMP TABLE outcome AS
WITH reason AS (
    SELECT array_agg(lower_bound ORDER BY failure_reason) AS bounds,
           array_agg(failure_reason ORDER BY failure_reason) AS reasons
    FROM (
        SELECT failure_reason,
               coalesce(sum(share) OVER (ORDER BY failure_reason ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING),
                        0)::double precision AS lower_bound
        FROM gen.failure_reason
    ) AS cumulative
)
SELECT d.parcel_id, d.attempt_number, d.target, d.recipient_id, d.locker_id, s.stop_id, tm.arrived_at,
       CASE WHEN gen.uniform(r.seed, 'attempt', d.parcel_id || ':' || d.attempt_number)
                 < CASE d.target WHEN 'locker' THEN p.locker_full_rate
                                 ELSE p.home_failure_rate * dc.failure_multiplier END
            THEN CASE d.target WHEN 'locker' THEN 'locker_full'
                      ELSE rs.reasons[width_bucket(gen.uniform(r.seed, 'reason', d.parcel_id || ':' || d.attempt_number),
                                                   rs.bounds)] END
       END AS failure_reason
FROM due AS d
JOIN timed AS tm ON tm.wave = d.wave AND tm.zone_id = d.zone_id AND tm.stop_key = d.stop_key
JOIN ops.stop AS s ON s.tour_id = tm.tour_id AND s.stop_sequence = tm.stop_sequence
CROSS JOIN gen.sim_day AS sd
CROSS JOIN gen.delivery_parameter AS p
CROSS JOIN gen.run_parameter AS r
CROSS JOIN reason AS rs
JOIN gen.day_condition AS dc ON dc.day = sd.day;

INSERT INTO ops.delivery_attempt (parcel_id, stop_id, attempt_number, attempted_at, outcome, failure_reason)
SELECT parcel_id, stop_id, attempt_number, arrived_at,
       CASE WHEN failure_reason IS NULL THEN 'delivered' ELSE 'failed' END, failure_reason
FROM outcome
ORDER BY parcel_id;

-- Next state. Delivered: done. Refused or damaged, or a third failure: back to the retailer.
-- A failed home attempt is tried again at home the next operating day, the second time
-- it goes to the nearest locker. A full locker sends the parcel to the next nearest one.
UPDATE ops.parcel AS p
SET status = CASE WHEN o.failure_reason IS NULL AND o.target = 'locker' THEN 'in_locker'
                  WHEN o.failure_reason IS NULL THEN 'delivered'
                  WHEN fr.ends_delivery OR o.attempt_number = 3 THEN 'returned_to_retailer'
                  ELSE 'at_hub' END,
    delivered_at = CASE WHEN o.failure_reason IS NULL THEN o.arrived_at END,
    locker_id = CASE WHEN o.target = 'locker' THEN o.locker_id ELSE p.locker_id END
FROM outcome AS o
LEFT JOIN gen.failure_reason AS fr USING (failure_reason)
WHERE p.parcel_id = o.parcel_id;

DELETE FROM gen.attempt_queue AS q
USING outcome AS o
LEFT JOIN gen.failure_reason AS fr USING (failure_reason)
WHERE q.parcel_id = o.parcel_id
  AND (o.failure_reason IS NULL OR fr.ends_delivery OR o.attempt_number = 3);

UPDATE gen.attempt_queue AS q
SET due_date = sd.day_next,
    attempt_number = q.attempt_number + 1,
    target = nxt.target,
    locker_id = nxt.locker_id
FROM outcome AS o
CROSS JOIN (SELECT next_day AS day_next FROM gen.sim_day) AS sd
JOIN ops.recipient AS rc ON rc.recipient_id = o.recipient_id
CROSS JOIN LATERAL (
    SELECT CASE WHEN o.target = 'home' AND o.attempt_number = 1 THEN 'home' ELSE 'locker' END AS target,
           CASE WHEN o.target = 'home' AND o.attempt_number = 1 THEN NULL
                ELSE (SELECT l.locker_id FROM ref.locker AS l
                      WHERE l.locker_id IS DISTINCT FROM o.locker_id
                      ORDER BY l.geom <-> rc.geom
                      LIMIT 1) END AS locker_id
) AS nxt
WHERE q.parcel_id = o.parcel_id;
