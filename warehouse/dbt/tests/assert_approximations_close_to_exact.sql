-- Approximate aggregates must stay close to the exact ones (rpt_approx_vs_exact).
-- ETA percentiles: within 1 minute on both engines (measured on DuckDB: under 0.05).
-- Distinct counts: within 1% on BigQuery (HyperLogLog++). DuckDB's approx_count_distinct
-- is not gated: measured errors were 4 to 14% on plain integer ranges and up to 31% on
-- the BIGINT parcel ids, so on DuckDB it is reported for comparison, never used for a KPI.
{% set gate_distinct_count = target.type == 'bigquery' %}

select
    a.month_key,
    a.measure,
    a.approximate_value,
    a.exact_value
from {{ ref('rpt_approx_vs_exact') }} as a
where
    (a.measure like 'eta_error_%' and abs(a.difference) > 1)
    or (
        {{ gate_distinct_count }}
        and a.measure = 'distinct_parcels_with_events'
        and abs(a.relative_difference) > 0.01
    )
