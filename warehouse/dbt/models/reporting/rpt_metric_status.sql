-- The metric catalogue as data: every KPI with its definition and owner
-- (metric_definition), its normal range (kpi_sanity_range) and its value in two
-- windows: the normal weekdays the KPI gate checks, and the last 28 days with data.
-- Values are computed like the gate does (sum first, divide last); UNPIVOT turns the
-- one-row-per-window result into one row per window and metric.
with last_day as (
    select max(d.date_day) as last_data_day
    from {{ ref('kpi_daily') }} as k
    inner join {{ ref('dim_date') }} as d on k.date_key = d.date_key
    where k.parcels_planned > 0
),

report_windows as (
    select
        'normal_days' as window_name,
        d.date_key
    from {{ ref('dim_date') }} as d
    cross join {{ ref('kpi_normal_period') }} as p
    where
        d.date_day between p.from_date and p.to_date
        and not d.is_weekend
    union all
    select
        'last_28_days' as window_name,
        d.date_key
    from {{ ref('dim_date') }} as d
    cross join last_day as l
    where
        d.date_day > {{ dbt.dateadd('day', -28, 'l.last_data_day') }}
        and d.date_day <= l.last_data_day
),

daily as (
    select
        w.window_name,
        sum(k.on_time_first_attempts) / nullif(sum(k.windowed_first_attempts), 0) as on_time_rate,
        sum(k.first_attempt_successes) / nullif(sum(k.first_attempts), 0) as first_attempt_success_rate,
        sum(k.total_cost_sek) / nullif(sum(k.delivered_parcels), 0) as cost_per_delivered_parcel_sek,
        sum(k.realised_revenue_sek) / nullif(sum(k.parcels_planned), 0) as realised_revenue_per_parcel_sek,
        sum(k.evening_van_stops) / nullif(sum(k.evening_van_route_hours), 0) as stops_per_route_hour_van,
        sum(k.evening_bike_stops) / nullif(sum(k.evening_bike_route_hours), 0) as stops_per_route_hour_bike,
        sum(k.zero_tailpipe_deliveries) / nullif(sum(k.delivered_parcels), 0) as zero_tailpipe_share
    from {{ ref('kpi_daily') }} as k
    inner join report_windows as w on k.date_key = w.date_key
    group by w.window_name
),

eta as (
    select
        w.window_name,
        {{ percentile('s.eta_error_minutes', 0.5) }} as eta_error_p50_minutes,
        {{ percentile('s.eta_error_minutes', 0.9) }} as eta_error_p90_minutes
    from {{ ref('fct_stop') }} as s
    inner join report_windows as w on s.date_key = w.date_key
    group by w.window_name
),

-- UNPIVOT needs one type for all metric columns; cost and revenue are NUMERIC on
-- BigQuery, the rates FLOAT64.
wide as (
    select
        d.window_name,
        cast(d.on_time_rate as {{ dbt.type_float() }}) as on_time_rate,
        cast(d.first_attempt_success_rate as {{ dbt.type_float() }}) as first_attempt_success_rate,
        cast(d.cost_per_delivered_parcel_sek as {{ dbt.type_float() }}) as cost_per_delivered_parcel_sek,
        cast(d.realised_revenue_per_parcel_sek as {{ dbt.type_float() }}) as realised_revenue_per_parcel_sek,
        cast(d.stops_per_route_hour_van as {{ dbt.type_float() }}) as stops_per_route_hour_van,
        cast(d.stops_per_route_hour_bike as {{ dbt.type_float() }}) as stops_per_route_hour_bike,
        cast(e.eta_error_p50_minutes as {{ dbt.type_float() }}) as eta_error_p50_minutes,
        cast(e.eta_error_p90_minutes as {{ dbt.type_float() }}) as eta_error_p90_minutes,
        cast(d.zero_tailpipe_share as {{ dbt.type_float() }}) as zero_tailpipe_share
    from daily as d
    inner join eta as e on d.window_name = e.window_name
),

long_format as (
    select
        window_name,
        metric,
        metric_value
    from wide
    unpivot (
        metric_value for metric in (
            on_time_rate,
            first_attempt_success_rate,
            cost_per_delivered_parcel_sek,
            realised_revenue_per_parcel_sek,
            stops_per_route_hour_van,
            stops_per_route_hour_bike,
            eta_error_p50_minutes,
            eta_error_p90_minutes,
            zero_tailpipe_share
        )
    )
)

select
    m.metric,
    m.display_name,
    m.unit,
    m.higher_is_better,
    m.owner,
    m.definition,
    m.formula,
    m.source_model,
    l.window_name,
    l.metric_value,
    r.min_value,
    r.max_value,
    case
        when l.metric_value between r.min_value and r.max_value then 'in_range'
        else 'out_of_range'
    end as range_status,
    ld.last_data_day
from {{ ref('metric_definition') }} as m
inner join long_format as l on m.metric = l.metric
left join {{ ref('kpi_sanity_range') }} as r on m.metric = r.kpi
cross join last_day as ld
