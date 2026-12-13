{#- Integer key of a date, YYYYMMDD (20251128). Facts carry it to join dim_date and,
    on BigQuery, as their partitioning column. -#}
{% macro date_key(date_expression) -%}
    (extract(year from {{ date_expression }}) * 10000
     + extract(month from {{ date_expression }}) * 100
     + extract(day from {{ date_expression }}))
{%- endmacro %}

{#- BigQuery partitioning of fact tables: integer ranges of date_key, one partition per
    month (20251100 to 20251199). The sandbox expires date partitions 60 days after
    their date, so the data window (2025 to 2026) would be deleted on load; integer
    ranges have no age-based expiry. Only BigQuery gets the setting: dbt-duckdb reads
    partition_by as a list of columns for files it writes, which we do not use. -#}
{% macro date_key_partitioning() -%}
    {% if target.type == 'bigquery' %}
        {{ return({"field": "date_key", "data_type": "int64",
                    "range": {"start": 20250000, "end": 20280000, "interval": 100}}) }}
    {% endif %}
    {{ return(none) }}
{%- endmacro %}

{#- Clustering columns on BigQuery; none on DuckDB. -#}
{% macro bigquery_cluster_by(columns) -%}
    {{ return(columns if target.type == 'bigquery' else none) }}
{%- endmacro %}
