-- KPI gate: on normal weekdays (kpi_normal_period, from the company profile), every
-- KPI must lie inside its realistic range (kpi_sanity_range). The build fails when the
-- data or a model change pushes a KPI out of range, or when a KPI cannot be computed.
-- Definitions: docs/metric-catalogue.md.
with period as (
    select d.date_key
    from {{ ref('dim_date') }} as d
    cross join {{ ref('kpi_normal_period') }} as p
    where
        d.date_day between p.from_date and p.to_date
        and not d.is_weekend
),

daily as (
    select k.*
    from {{ ref('kpi_daily') }} as k
    where k.date_key in (select pd.date_key from period as pd)
),

eta as (
    select
        {{ percentile('s.eta_error_minutes', 0.5) }} as p50,
        {{ percentile('s.eta_error_minutes', 0.9) }} as p90
    from {{ ref('fct_stop') }} as s
    where s.date_key in (select pd.date_key from period as pd)
),

kpi as (
    select
        'on_time_rate' as kpi,
        sum(on_time_first_attempts) / nullif(sum(windowed_first_attempts), 0) as kpi_value
    from daily
    union all
    select
        'first_attempt_success_rate' as kpi,
        sum(first_attempt_successes) / nullif(sum(first_attempts), 0) as kpi_value
    from daily
    union all
    select
        'cost_per_delivered_parcel_sek' as kpi,
        sum(total_cost_sek) / nullif(sum(delivered_parcels), 0) as kpi_value
    from daily
    union all
    select
        'realised_revenue_per_parcel_sek' as kpi,
        sum(realised_revenue_sek) / nullif(sum(parcels_planned), 0) as kpi_value
    from daily
    union all
    select
        'stops_per_route_hour_van' as kpi,
        sum(evening_van_stops) / nullif(sum(evening_van_route_hours), 0) as kpi_value
    from daily
    union all
    select
        'stops_per_route_hour_bike' as kpi,
        sum(evening_bike_stops) / nullif(sum(evening_bike_route_hours), 0) as kpi_value
    from daily
    union all
    select
        'eta_error_p50_minutes' as kpi,
        p50 as kpi_value
    from eta
    union all
    select
        'eta_error_p90_minutes' as kpi,
        p90 as kpi_value
    from eta
    union all
    select
        'zero_tailpipe_share' as kpi,
        sum(zero_tailpipe_deliveries) / nullif(sum(delivered_parcels), 0) as kpi_value
    from daily
)

select
    r.kpi,
    k.kpi_value,
    r.min_value,
    r.max_value
from {{ ref('kpi_sanity_range') }} as r
left join kpi as k on r.kpi = k.kpi
where
    k.kpi_value is null
    or k.kpi_value < r.min_value
    or k.kpi_value > r.max_value
