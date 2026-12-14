{{ config(partition_by=date_key_partitioning(), cluster_by=bigquery_cluster_by(['date_key', 'zone_id'])) }}

-- One row per stop. ETA error: minutes between the arrival time given to the recipient
-- (planned) and the real arrival, in either direction.
select
    s.stop_id,
    {{ date_key('t.tour_date') }} as date_key,
    s.tour_id,
    t.zone_id,
    t.wave,
    t.vehicle_type_code,
    s.stop_sequence,
    s.locker_id is not null as is_locker_stop,
    s.planned_arrival,
    s.arrived_at,
    s.departed_at,
    abs({{ dbt.datediff('s.planned_arrival', 's.arrived_at', 'second') }}) / 60.0 as eta_error_minutes
from {{ ref('stg_stop') }} as s
inner join {{ ref('stg_tour') }} as t on s.tour_id = t.tour_id
