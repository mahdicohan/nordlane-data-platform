{#- Models go to nordlane_staging, nordlane_intermediate and nordlane_marts on every
    target (BigQuery datasets, DuckDB schemas), instead of dbt's default
    <target schema>_<custom schema>. -#}
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}
        {{ target.schema }}
    {%- else -%}
        nordlane_{{ custom_schema_name | trim }}
    {%- endif -%}
{%- endmacro %}
