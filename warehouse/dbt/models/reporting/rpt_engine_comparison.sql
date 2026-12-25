-- The same measures on two engines, side by side: the values of the engine this model is
-- built on (live) against the DuckDB values in the seed engine_snapshot (written by
-- task bi:engine-snapshot from a full local build). The report runs on BigQuery, which
-- cannot read the local DuckDB file, so DuckDB arrives as a dated snapshot.
-- Totals and exact values must be equal on both engines (tested on BigQuery);
-- approximate values may differ, because each engine uses its own sketch.
with approximations as (
    select
        'approx_vs_exact' as check_group,
        a.month_key,
        a.measure,
        'approximate' as value_kind,
        cast(a.approximate_value as {{ float64() }}) as live_value
    from {{ ref('rpt_approx_vs_exact') }} as a
    union all
    select
        'approx_vs_exact' as check_group,
        a.month_key,
        a.measure,
        'exact' as value_kind,
        cast(a.exact_value as {{ float64() }}) as live_value
    from {{ ref('rpt_approx_vs_exact') }} as a
),

-- UNPIVOT needs one type for all columns; money is NUMERIC on BigQuery.
totals_wide as (
    select
        r.month_key,
        cast(r.parcels_planned as {{ float64() }}) as parcels_planned,
        cast(r.delivered_parcels as {{ float64() }}) as delivered_parcels,
        cast(r.first_attempts as {{ float64() }}) as first_attempts,
        cast(r.windowed_first_attempts as {{ float64() }}) as windowed_first_attempts,
        cast(r.on_time_first_attempts as {{ float64() }}) as on_time_first_attempts,
        cast(r.returned_parcels as {{ float64() }}) as returned_parcels,
        cast(r.tours as {{ float64() }}) as tours,
        cast(r.stops as {{ float64() }}) as stops,
        cast(r.realised_revenue_sek as {{ float64() }}) as realised_revenue_sek,
        cast(r.total_cost_sek as {{ float64() }}) as total_cost_sek
    from {{ ref('rpt_reconciliation') }} as r
),

totals as (
    select
        month_key,
        measure,
        live_value
    from totals_wide
    unpivot (
        live_value for measure in (
            parcels_planned,
            delivered_parcels,
            first_attempts,
            windowed_first_attempts,
            on_time_first_attempts,
            returned_parcels,
            tours,
            stops,
            realised_revenue_sek,
            total_cost_sek
        )
    )
),

live as (
    select
        a.check_group,
        a.month_key,
        a.measure,
        a.value_kind,
        a.live_value
    from approximations as a
    union all
    select
        'reconciliation' as check_group,
        t.month_key,
        t.measure,
        'total' as value_kind,
        t.live_value
    from totals as t
)

select
    l.check_group,
    l.month_key,
    l.measure,
    l.value_kind,
    '{{ target.type }}' as live_engine,
    l.live_value,
    s.value as duckdb_snapshot_value,
    s.exported_on as snapshot_exported_on,
    l.live_value - s.value as difference,
    (l.live_value - s.value) / nullif(s.value, 0) as relative_difference
from live as l
left join {{ ref('engine_snapshot') }} as s
    on
        l.check_group = s.check_group
        and l.month_key = s.month_key
        and l.measure = s.measure
        and l.value_kind = s.value_kind
