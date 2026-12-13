-- KPI gate: on normal weekdays (kpi_normal_period, from the company profile), every
-- KPI must lie inside its realistic range (kpi_sanity_range). The build fails when the
-- data or a model change pushes a KPI out of range, or when a KPI cannot be computed.
-- Definitions: docs/metric-catalogue.md.
with period as (
    select d.date_key
    from {{ ref('dim_date') }} as d
    cross join {{ ref('kpi_normal_period') }} as p
    where d.date_day between p.from_date and p.to_date
      and not d.is_weekend
),

daily as (
    select *
    from {{ ref('kpi_daily') }}
    where date_key in (select date_key from period)
),

eta as (
    select
        {{ percentile('eta_error_minutes', 0.5) }} as p50,
        {{ percentile('eta_error_minutes', 0.9) }} as p90
    from {{ ref('fct_stop') }}
    where date_key in (select date_key from period)
),

kpi as (
    select 'on_time_rate' as kpi, sum(on_time_first_attempts) / nullif(sum(windowed_first_attempts), 0) as kpi_value from daily
    union all
    select 'first_attempt_success_rate', sum(first_attempt_successes) / nullif(sum(first_attempts), 0) from daily
    union all
    select 'cost_per_delivered_parcel_sek', sum(total_cost_sek) / nullif(sum(delivered_parcels), 0) from daily
    union all
    select 'realised_revenue_per_parcel_sek', sum(realised_revenue_sek) / nullif(sum(parcels_planned), 0) from daily
    union all
    select 'stops_per_route_hour_van', sum(evening_van_stops) / nullif(sum(evening_van_route_hours), 0) from daily
    union all
    select 'stops_per_route_hour_bike', sum(evening_bike_stops) / nullif(sum(evening_bike_route_hours), 0) from daily
    union all
    select 'eta_error_p50_minutes', p50 from eta
    union all
    select 'eta_error_p90_minutes', p90 from eta
    union all
    select 'zero_tailpipe_share', sum(zero_tailpipe_deliveries) / nullif(sum(delivered_parcels), 0) from daily
)

select r.kpi, k.kpi_value, r.min_value, r.max_value
from {{ ref('kpi_sanity_range') }} as r
left join kpi as k on k.kpi = r.kpi
where k.kpi_value is null
   or k.kpi_value < r.min_value
   or k.kpi_value > r.max_value
