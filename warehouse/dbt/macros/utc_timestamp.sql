{#- Timestamps arrive in Parquet as UTC milliseconds. BigQuery reads them as TIMESTAMP;
    DuckDB may read them with or without a time zone depending on the file metadata.
    Staging casts them to one type per engine, so later models compare like with like. -#}
{% macro utc_timestamp(column) -%}
    {{ return(adapter.dispatch('utc_timestamp')(column)) }}
{%- endmacro %}

{% macro default__utc_timestamp(column) -%}
    cast({{ column }} as timestamp)
{%- endmacro %}

{% macro duckdb__utc_timestamp(column) -%}
    cast({{ column }} as timestamptz)
{%- endmacro %}
