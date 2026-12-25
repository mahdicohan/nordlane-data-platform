-- BigQuery and DuckDB run the same models on the same lake files, so totals and exact
-- values must be equal (rpt_engine_comparison against the DuckDB snapshot); only the
-- approximate values may differ. Checked on BigQuery only: CI builds DuckDB on two
-- weeks of data, while the snapshot holds the full period. A failure here means either
-- a real engine difference or a stale snapshot (run task bi:engine-snapshot again).
-- Exact percentiles are floating point: a difference below 0.000001 counts as equal.
{% set compare_engines = target.type == 'bigquery' %}

select
    c.check_group,
    c.month_key,
    c.measure,
    c.value_kind,
    c.live_value,
    c.duckdb_snapshot_value
from {{ ref('rpt_engine_comparison') }} as c
where
    {{ compare_engines }}
    and c.value_kind in ('exact', 'total')
    and (
        c.duckdb_snapshot_value is null
        or abs(c.difference) > 0.000001
    )
