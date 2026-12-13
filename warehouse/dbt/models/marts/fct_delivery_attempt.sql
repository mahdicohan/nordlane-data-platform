{{ config(partition_by=date_key_partitioning(), cluster_by=bigquery_cluster_by(['date_key', 'zone_id'])) }}

-- One row per delivery attempt. date_key is the local day of the attempt.
select
    a.attempt_id,
    {{ date_key(local_date('a.attempted_at')) }} as date_key,
    a.parcel_id,
    a.stop_id,
    s.tour_id,
    t.zone_id,
    t.wave,
    t.vehicle_type_code,
    t.vehicle_code is null as is_partner_tour,
    a.attempt_number,
    a.attempted_at,
    a.outcome,
    a.failure_reason,
    s.recipient_id is not null as is_home_attempt
from {{ ref('stg_delivery_attempt') }} as a
inner join {{ ref('stg_stop') }} as s on s.stop_id = a.stop_id
inner join {{ ref('stg_tour') }} as t on t.tour_id = s.tour_id
