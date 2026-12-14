{{ config(
    materialized='incremental' if target.type == 'duckdb' else 'table',
    unique_key='event_id',
    incremental_strategy='delete+insert',
    partition_by=date_key_partitioning(),
    cluster_by=bigquery_cluster_by(['date_key', 'event_type'])
) }}

-- One row per parcel event (duplicates removed in staging). On DuckDB the model is
-- incremental: a run reads only events ingested since the last run, plus lookback_days
-- before that, because some events arrive late and must be picked up again. The BigQuery
-- sandbox has no MERGE, so there the model is rebuilt in full (ADR-0012).
-- ingested_before limits the data, so CI can build in two steps and compare (see
-- tests/assert_parcel_event_incremental_matches_full.sql).
select
    e.event_id,
    {{ date_key('e.event_date') }} as date_key,
    e.tracking_code,
    p.parcel_id,
    e.event_type,
    e.source,
    e.event_time,
    e.ingested_at,
    e.is_late,
    e.device_sequence,
    e.h3_cell
from {{ ref('stg_parcel_event') }} as e
left join {{ ref('stg_parcel') }} as p on e.tracking_code = p.tracking_code
where
    true
    {% if var('ingested_before', none) %}
        and e.ingested_at < cast('{{ var("ingested_before") }}' as timestamp)
    {% endif %}
    {% if is_incremental() %}
        and e.ingested_at > (
            select {{ dbt.dateadd('day', -var('lookback_days'), 'max(ingested_at)') }} from {{ this }}
        )
    {% endif %}
