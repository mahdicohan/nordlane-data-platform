{#- Approximate and exact percentiles, side by side for rpt_approx_vs_exact.

    Approximate, inside a GROUP BY:
      BigQuery approx_quantiles splits the values into 1000 quantiles (within about
      0.1 percentage points of rank); DuckDB approx_quantile uses a T-Digest sketch.
    Exact, as a window function over a partition, because BigQuery has no exact
    percentile aggregate: percentile_cont only exists as an analytic function. DuckDB's
    quantile_cont is an aggregate that also works as a window function, so both engines
    use the same query shape. -#}
{% macro approx_percentile(expression, fraction) -%}
    {{ return(adapter.dispatch('approx_percentile')(expression, fraction)) }}
{%- endmacro %}

{% macro default__approx_percentile(expression, fraction) -%}
    approx_quantiles({{ expression }}, 1000)[offset({{ (fraction * 1000) | int }})]
{%- endmacro %}

{% macro duckdb__approx_percentile(expression, fraction) -%}
    approx_quantile({{ expression }}, {{ fraction }})
{%- endmacro %}

{% macro exact_percentile_over(expression, fraction, partition_by) -%}
    {{ return(adapter.dispatch('exact_percentile_over')(expression, fraction, partition_by)) }}
{%- endmacro %}

{% macro default__exact_percentile_over(expression, fraction, partition_by) -%}
    percentile_cont({{ expression }}, {{ fraction }}) over (partition by {{ partition_by }})
{%- endmacro %}

{% macro duckdb__exact_percentile_over(expression, fraction, partition_by) -%}
    quantile_cont({{ expression }}, {{ fraction }}) over (partition by {{ partition_by }})
{%- endmacro %}
