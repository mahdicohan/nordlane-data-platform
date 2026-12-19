{#- A 64-bit floating-point type on every engine. dbt.type_float() gives FLOAT64 on
    BigQuery but FLOAT on DuckDB, and DuckDB reads FLOAT as 32-bit single precision
    (about 7 significant digits). -#}
{% macro float64() -%}
    {{ return(adapter.dispatch('float64')()) }}
{%- endmacro %}

{% macro default__float64() -%}
    float64
{%- endmacro %}

{% macro duckdb__float64() -%}
    double
{%- endmacro %}
