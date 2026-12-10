-- Operations simulation, part 1: the parcels due on the simulated day (gen.sim_day).
-- A home attempt keeps the time of day of the original delivery window; lockers are
-- filled in the day wave, home deliveries go to the wave their window falls in.
DROP TABLE IF EXISTS pg_temp.due;
CREATE TEMP TABLE due AS
WITH local AS (
    SELECT q.parcel_id, q.attempt_number, q.target, q.locker_id, p.recipient_id, p.service_code, p.booked_at,
           s.requires_cold_chain AS cold_chain, r.dwelling_type,
           CASE WHEN q.target = 'locker' THEN l.zone_id ELSE r.zone_id END AS zone_id,
           CASE WHEN q.target = 'locker' THEN l.lat ELSE r.lat END AS lat,
           CASE WHEN q.target = 'locker' THEN l.lon ELSE r.lon END AS lon,
           (p.window_start AT TIME ZONE dp.timezone)::time AS window_from,
           (p.window_end AT TIME ZONE dp.timezone)::time AS window_to,
           d.day, dp.timezone, dp.day_wave_end
    FROM gen.attempt_queue AS q
    CROSS JOIN gen.sim_day AS d
    CROSS JOIN gen.delivery_parameter AS dp
    JOIN ops.parcel AS p USING (parcel_id)
    JOIN ops.recipient AS r USING (recipient_id)
    JOIN ref.service AS s ON s.service_code = p.service_code
    LEFT JOIN ref.locker AS l ON l.locker_id = q.locker_id
    WHERE q.due_date = d.day
)
SELECT parcel_id, attempt_number, target, locker_id, recipient_id, service_code, booked_at, cold_chain,
       dwelling_type, zone_id, lat, lon,
       CASE WHEN target = 'home' AND window_from IS NOT NULL
            THEN (day + window_from) AT TIME ZONE timezone END AS window_start,
       CASE WHEN target = 'home' AND window_from IS NOT NULL
            THEN (day + window_to) AT TIME ZONE timezone END AS window_end,
       CASE WHEN target = 'locker' OR window_from < day_wave_end THEN 'day' ELSE 'evening' END AS wave,
       -- Parcels for the same address and window, or the same locker, make one stop.
       CASE WHEN target = 'locker' THEN 'L' || locker_id
            ELSE 'R' || recipient_id || ':' || coalesce(window_from::text, '') END AS stop_key
FROM local;
ANALYZE pg_temp.due;
