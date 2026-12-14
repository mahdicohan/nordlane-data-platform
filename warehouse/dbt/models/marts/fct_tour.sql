{{ config(partition_by=date_key_partitioning(), cluster_by=bigquery_cluster_by(['date_key', 'zone_id'])) }}

-- One row per tour, with route time, stops and cost.
with stops as (
    select
        tour_id,
        count(*) as stops
    from {{ ref('stg_stop') }}
    group by tour_id
)

select
    t.tour_id,
    {{ date_key('t.tour_date') }} as date_key,
    t.tour_date,
    t.wave,
    t.hub_code,
    t.zone_id,
    t.vehicle_type_code,
    t.vehicle_code,
    t.courier_id,
    t.vehicle_code is null as is_partner_tour,
    t.started_at,
    t.ended_at,
    -- The macro renders one long expression; the line check looks at the rendered SQL.
    {{ dbt.datediff('t.started_at', 't.ended_at', 'second') }} / 3600.0 as route_hours, -- noqa: LT05
    t.distance_km,
    coalesce(s.stops, 0) as stops,
    c.attempts,
    c.delivered_parcels,
    c.courier_cost_sek,
    c.vehicle_day_cost_sek,
    c.vehicle_km_cost_sek,
    c.partner_cost_sek,
    c.courier_cost_sek + c.vehicle_day_cost_sek + c.vehicle_km_cost_sek + c.partner_cost_sek as tour_cost_sek
from {{ ref('stg_tour') }} as t
left join stops as s on t.tour_id = s.tour_id
left join {{ ref('int_tour_cost') }} as c on t.tour_id = c.tour_id
