-- Approximate against exact aggregates, per month, on the same rows: ETA error
-- percentiles over all stops, and distinct parcels over all parcel events. The SQL that
-- differs by engine is in macros/approximate.sql; distinct counts need no macro,
-- because both engines call their HyperLogLog sketch approx_count_distinct. The two
-- sketches are not equally precise: see tests/assert_approximations_close_to_exact.sql.
-- A test (assert_approximations_close_to_exact) fails the build when an approximation
-- drifts beyond its tolerance, so "approximate is good enough" is checked, not assumed.
with stops as (
    select
        d.calendar_year * 100 + d.calendar_month as month_key,
        s.eta_error_minutes
    from {{ ref('fct_stop') }} as s
    inner join {{ ref('dim_date') }} as d on s.date_key = d.date_key
),

stops_with_exact as (
    select
        s.month_key,
        s.eta_error_minutes,
        {{ exact_percentile_over('s.eta_error_minutes', 0.5, 's.month_key') }} as exact_p50,
        {{ exact_percentile_over('s.eta_error_minutes', 0.9, 's.month_key') }} as exact_p90
    from stops as s
),

eta as (
    select
        s.month_key,
        count(*) as sample_rows,
        {{ approx_percentile('s.eta_error_minutes', 0.5) }} as approx_p50,
        {{ approx_percentile('s.eta_error_minutes', 0.9) }} as approx_p90,
        any_value(s.exact_p50) as exact_p50,
        any_value(s.exact_p90) as exact_p90
    from stops_with_exact as s
    group by s.month_key
),

parcels as (
    select
        d.calendar_year * 100 + d.calendar_month as month_key,
        count(*) as sample_rows,
        approx_count_distinct(e.parcel_id) as approx_distinct,
        count(distinct e.parcel_id) as exact_distinct
    from {{ ref('fct_parcel_event') }} as e
    inner join {{ ref('dim_date') }} as d on e.date_key = d.date_key
    group by d.calendar_year, d.calendar_month
),

measures as (
    select
        e.month_key,
        'eta_error_p50_minutes' as measure,
        e.sample_rows,
        e.approx_p50 as approximate_value,
        e.exact_p50 as exact_value
    from eta as e
    union all
    select
        e.month_key,
        'eta_error_p90_minutes' as measure,
        e.sample_rows,
        e.approx_p90 as approximate_value,
        e.exact_p90 as exact_value
    from eta as e
    union all
    select
        p.month_key,
        'distinct_parcels_with_events' as measure,
        p.sample_rows,
        cast(p.approx_distinct as {{ dbt.type_float() }}) as approximate_value,
        cast(p.exact_distinct as {{ dbt.type_float() }}) as exact_value
    from parcels as p
)

select
    m.month_key,
    m.measure,
    m.sample_rows,
    m.approximate_value,
    m.exact_value,
    m.approximate_value - m.exact_value as difference,
    (m.approximate_value - m.exact_value) / nullif(m.exact_value, 0) as relative_difference
from measures as m
