{#- Percentile of a column inside a GROUP BY, as a fraction (0.9 for P90). DuckDB gives
    the exact value; BigQuery has no exact percentile aggregate (only a window
    function), so it uses 1000 approximate quantiles, close to 0.1 percentage points. -#}
{% macro percentile(expression, fraction) -%}
    {{ return(adapter.dispatch('percentile')(expression, fraction)) }}
{%- endmacro %}

{% macro default__percentile(expression, fraction) -%}
    approx_quantiles({{ expression }}, 1000)[offset({{ (fraction * 1000) | int }})]
{%- endmacro %}

{% macro duckdb__percentile(expression, fraction) -%}
    quantile_cont({{ expression }}, {{ fraction }})
{%- endmacro %}
