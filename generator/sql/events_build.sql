-- Event step, part 2: the status events of the parcels planned in parcel_chunk, with
-- ingestion times. Parcels are processed in chunks of delivery dates; all events of a
-- parcel are in the same chunk, so out-of-order events can look at the parcel's next event.
INSERT INTO event_stage (event_id, tracking_code, event_type, event_time, ingested_at, source, tour_id, lat, lon)
WITH parcel AS (
    SELECT p.parcel_id, p.tracking_code, p.booked_at, p.collected_at, p.locker_id
    FROM ops.parcel AS p
    CROSS JOIN parcel_chunk AS c
    WHERE p.planned_delivery_date >= c.from_date AND p.planned_delivery_date < c.to_date
),
attempt AS (
    SELECT a.parcel_id, a.attempt_number, a.attempted_at, a.outcome, s.locker_id AS stop_locker_id,
           t.tour_id, t.tour_date, t.started_at, h.lat AS hub_lat, h.lon AS hub_lon,
           coalesce(l.lat, r.lat) AS stop_lat, coalesce(l.lon, r.lon) AS stop_lon
    FROM ops.delivery_attempt AS a
    JOIN parcel AS pc USING (parcel_id)
    JOIN ops.stop AS s USING (stop_id)
    JOIN ops.tour AS t USING (tour_id)
    JOIN ref.hub AS h ON h.hub_code = t.hub_code
    LEFT JOIN ref.locker AS l ON l.locker_id = s.locker_id
    LEFT JOIN ops.recipient AS r ON r.recipient_id = s.recipient_id
),
-- Arrival at the hub and sorting, before the first tour. A rush parcel is booked too
-- close to its tour for the normal handling times and follows fixed minutes after booking.
hub AS (
    SELECT pc.tracking_code, pc.booked_at, x.rush, x.received_at,
           CASE WHEN x.rush THEN pc.booked_at + e.rush_sorted_minutes * interval '1 minute'
                ELSE x.received_at + (e.sorting_min + gen.uniform(e.seed, 'sorting', pc.parcel_id::text)
                                      * (e.sorting_max - e.sorting_min)) * interval '1 minute'
           END AS sorted_at
    FROM parcel AS pc
    JOIN attempt AS f ON f.parcel_id = pc.parcel_id AND f.attempt_number = 1
    CROSS JOIN run AS e
    CROSS JOIN LATERAL (
        SELECT pc.booked_at + (e.booked_to_hub_max + e.sorting_max) * interval '1 minute' > f.started_at AS rush
    ) AS r
    CROSS JOIN LATERAL (
        SELECT r.rush,
               CASE WHEN r.rush THEN pc.booked_at + e.rush_received_minutes * interval '1 minute'
                    ELSE greatest(
                        (f.tour_date + e.hub_arrival_from
                         + gen.uniform(e.seed, 'hub_arrival', pc.parcel_id::text) * (e.hub_arrival_to - e.hub_arrival_from))
                            AT TIME ZONE e.timezone,
                        pc.booked_at + (e.booked_to_hub_min + gen.uniform(e.seed, 'booked_to_hub', pc.parcel_id::text)
                                        * (e.booked_to_hub_max - e.booked_to_hub_min)) * interval '1 minute')
               END AS received_at
    ) AS x
),
event AS (
    -- ord breaks ties in event time within a parcel; occurrence makes the event key unique.
    SELECT tracking_code, 'booked' AS event_type, booked_at AS event_time, 'retailer_api' AS source,
           NULL::bigint AS tour_id, NULL::double precision AS lat, NULL::double precision AS lon, 1 AS ord, 0 AS occurrence
    FROM parcel
    UNION ALL
    SELECT tracking_code, 'received_at_hub', received_at, 'hub_scanner', NULL, NULL, NULL, 2, 0 FROM hub
    UNION ALL
    SELECT tracking_code, 'sorted', sorted_at, 'hub_scanner', NULL, NULL, NULL, 3, 0 FROM hub
    UNION ALL
    SELECT pc.tracking_code, 'out_for_delivery',
           greatest(a.started_at, pc.booked_at + e.rush_out_minutes * interval '1 minute'),
           'courier_app', a.tour_id, a.hub_lat, a.hub_lon, 4, a.attempt_number
    FROM attempt AS a JOIN parcel AS pc USING (parcel_id) CROSS JOIN run AS e
    UNION ALL
    SELECT pc.tracking_code,
           CASE WHEN a.outcome = 'failed' THEN 'delivery_failed'
                WHEN a.stop_locker_id IS NOT NULL THEN 'placed_in_locker'
                ELSE 'delivered' END,
           a.attempted_at, 'courier_app', a.tour_id, a.stop_lat, a.stop_lon, 5, a.attempt_number
    FROM attempt AS a JOIN parcel AS pc USING (parcel_id)
    UNION ALL
    SELECT pc.tracking_code, 'collected_from_locker', pc.collected_at, 'locker', NULL, l.lat, l.lon, 6, 0
    FROM parcel AS pc JOIN ref.locker AS l USING (locker_id)
    WHERE pc.collected_at IS NOT NULL
    UNION ALL
    SELECT pc.tracking_code, 'returned_to_retailer', h.returned_at, 'hub_scanner', NULL, NULL, NULL, 9, 0
    FROM handover AS h JOIN parcel AS pc USING (parcel_id)
    UNION ALL
    SELECT pc.tracking_code, 'return_requested', pr.requested_at, 'retailer_api', NULL, NULL, NULL, 7, 0
    FROM ops.parcel_return AS pr JOIN parcel AS pc USING (parcel_id)
    UNION ALL
    SELECT pc.tracking_code, 'return_collected', pr.collected_at,
           CASE pr.service_code WHEN 'return_home_pickup' THEN 'courier_app' ELSE 'locker' END,
           NULL, NULL, NULL, 8, 0
    FROM ops.parcel_return AS pr JOIN parcel AS pc USING (parcel_id)
    WHERE pr.collected_at IS NOT NULL
    UNION ALL
    SELECT pc.tracking_code, 'returned_to_retailer', pr.returned_to_retailer_at, 'hub_scanner', NULL, NULL, NULL, 9, 0
    FROM ops.parcel_return AS pr JOIN parcel AS pc USING (parcel_id)
    WHERE pr.returned_to_retailer_at IS NOT NULL
),
keyed AS (
    SELECT ev.*, ev.tracking_code || ':' || ev.event_type || ':' || ev.occurrence AS event_key
    FROM event AS ev
    CROSS JOIN run AS e
    WHERE ev.event_time <= e.as_of
),
lagged AS (
    -- Normal ingestion: a few seconds to a minute after the event.
    SELECT k.*,
           k.event_time + (e.ingest_lag_min + gen.uniform(e.seed, 'ingest_lag', k.event_key)
                           * (e.ingest_lag_max - e.ingest_lag_min)) * interval '1 second' AS normal_ingest
    FROM keyed AS k
    CROSS JOIN run AS e
),
noisy AS (
    SELECT l.*,
           lead(l.normal_ingest) OVER (PARTITION BY l.tracking_code ORDER BY l.event_time, l.ord, l.occurrence)
               AS next_ingest
    FROM lagged AS l
)
SELECT md5(e.seed || ':' || n.event_key)::uuid,
       n.tracking_code, n.event_type, n.event_time,
       CASE WHEN gen.uniform(e.seed, 'late', n.event_key) < e.late_rate
            THEN n.normal_ingest + exp(ln(e.late_median_hours) + e.late_sigma * gen.normal(e.seed, 'late_delay', n.event_key))
                                   * interval '1 hour'
            WHEN n.next_ingest IS NOT NULL AND gen.uniform(e.seed, 'out_of_order', n.event_key) < e.out_of_order_rate
            THEN greatest(n.normal_ingest, n.next_ingest)
                 + (1 + 119 * gen.uniform(e.seed, 'out_of_order_delay', n.event_key)) * interval '1 second'
            ELSE n.normal_ingest
       END,
       n.source, n.tour_id,
       -- GPS positions vary by a few metres around the stop.
       n.lat + e.gps_jitter_m / 111320 * gen.normal(e.seed, 'gps_lat', n.event_key),
       n.lon + e.gps_jitter_m / (111320 * cos(radians(n.lat))) * gen.normal(e.seed, 'gps_lon', n.event_key)
FROM noisy AS n
CROSS JOIN run AS e;
