-- One row per event. Devices retry, so the log holds some events twice (same
-- event_id); the copy that arrived first is kept. Order within a parcel comes from
-- event_time, then device_sequence, never from the arrival order.
with deduplicated as (
    select *
    from {{ source('raw', 'parcel_event') }}
    where true
    qualify row_number() over (partition by event_id order by ingested_at, ingest_id) = 1
)

select
    event_id,
    ingest_id,
    tracking_code,
    event_type,
    {{ utc_timestamp('event_time') }} as event_time,
    {{ utc_timestamp('ingested_at') }} as ingested_at,
    {{ local_date(utc_timestamp('event_time')) }} as event_date,
    source,
    device_sequence,
    h3_cell,
    -- Arrived more than an hour after it happened (device offline).
    {{ dbt.datediff(utc_timestamp('event_time'), utc_timestamp('ingested_at'), 'second') }} > 3600 as is_late
from deduplicated
