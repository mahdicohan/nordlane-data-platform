{#- The calendar date of a UTC timestamp in Stockholm. Delivery days, Black Friday and
    the evening wave are local dates; a parcel delivered at 00:30 local time belongs to
    the new day although it is still the previous day in UTC. -#}
{% macro local_date(timestamp_column) -%}
    {{ return(adapter.dispatch('local_date')(timestamp_column)) }}
{%- endmacro %}

{% macro default__local_date(timestamp_column) -%}
    date({{ timestamp_column }}, 'Europe/Stockholm')
{%- endmacro %}

{% macro duckdb__local_date(timestamp_column) -%}
    cast(timezone('Europe/Stockholm', cast({{ timestamp_column }} as timestamptz)) as date)
{%- endmacro %}
