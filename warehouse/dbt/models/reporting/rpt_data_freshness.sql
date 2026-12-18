-- One row: how current the warehouse is. last_data_day is the last delivery day in the
-- marts, last_ingested_at the newest event the lake delivered, built_at when this run
-- built the reporting layer. Dashboards compare built_at with the freshness target.
select
    max(d.date_day) as last_data_day,
    (select max(e.ingested_at) from {{ ref('fct_parcel_event') }} as e) as last_ingested_at,
    {{ dbt.current_timestamp() }} as built_at
from {{ ref('kpi_daily') }} as k
inner join {{ ref('dim_date') }} as d on k.date_key = d.date_key
where k.parcels_planned > 0
