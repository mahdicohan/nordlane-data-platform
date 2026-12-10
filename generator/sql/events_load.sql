-- Event step, part 3: write the staged events that arrived in ingest_month to the event
-- log in arrival order, so ingest_id follows ingested_at. Some events are sent twice:
-- a device that got no acknowledgement sends the same event again a little later.
INSERT INTO ops.parcel_event (event_id, tracking_code, event_type, event_time, ingested_at, source,
                              device_sequence, lat, lon)
WITH arrived AS (
    -- Includes the last hour of the month before: its duplicates can arrive in this month.
    SELECT s.event_id, s.tracking_code, s.event_type, s.event_time, s.ingested_at, s.source, d.seq, s.lat, s.lon
    FROM event_stage AS s
    LEFT JOIN device_sequence AS d USING (stage_id)
    CROSS JOIN ingest_month AS m
    WHERE s.ingested_at >= m.from_ts - interval '1 hour' AND s.ingested_at < m.to_ts
),
sent AS (
    SELECT * FROM arrived
    UNION ALL
    SELECT a.event_id, a.tracking_code, a.event_type, a.event_time,
           a.ingested_at + (e.duplicate_delay_min + gen.uniform(e.seed, 'duplicate_delay', a.event_id::text)
                            * (e.duplicate_delay_max - e.duplicate_delay_min)) * interval '1 second',
           a.source, a.seq, a.lat, a.lon
    FROM arrived AS a
    CROSS JOIN run AS e
    WHERE gen.uniform(e.seed, 'duplicate', a.event_id::text) < e.duplicate_rate
)
SELECT s.event_id, s.tracking_code, s.event_type, s.event_time, s.ingested_at, s.source, s.seq, s.lat, s.lon
FROM sent AS s
CROSS JOIN ingest_month AS m
CROSS JOIN run AS e
WHERE s.ingested_at >= m.from_ts AND s.ingested_at < m.to_ts AND s.ingested_at <= e.as_of
ORDER BY s.ingested_at, s.event_id;
