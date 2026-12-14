-- The incremental events fact must hold exactly the rows a full rebuild would produce:
-- every deduplicated event once, with the same times. CI first builds with
-- ingested_before set, then runs again incrementally, so this test fails if the
-- incremental filter or the lookback loses or duplicates events.
with expected as (
    select
        event_id,
        event_time,
        ingested_at
    from {{ ref('stg_parcel_event') }}
    {% if var('ingested_before', none) %}
    where ingested_at < cast('{{ var("ingested_before") }}' as timestamp)
    {% endif %}
),

actual as (
    select
        event_id,
        event_time,
        ingested_at
    from {{ ref('fct_parcel_event') }}
)

select coalesce(e.event_id, a.event_id) as event_id
from expected as e
full outer join actual as a on e.event_id = a.event_id
where
    e.event_id is null
    or a.event_id is null
    or e.event_time <> a.event_time
    or e.ingested_at <> a.ingested_at
