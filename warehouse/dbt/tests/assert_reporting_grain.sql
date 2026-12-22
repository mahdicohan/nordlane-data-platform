-- Reporting tables with a two-column grain hold each combination once.
select
    'rpt_daily_zone_kpi' as model_name,
    cast(date_key as {{ dbt.type_string() }}) as first_key,
    cast(zone_id as {{ dbt.type_string() }}) as second_key
from {{ ref('rpt_daily_zone_kpi') }}
group by date_key, zone_id
having count(*) > 1
union all
select
    'rpt_approx_vs_exact' as model_name,
    cast(month_key as {{ dbt.type_string() }}) as first_key,
    measure as second_key
from {{ ref('rpt_approx_vs_exact') }}
group by month_key, measure
having count(*) > 1
union all
select
    'rpt_metric_status' as model_name,
    metric as first_key,
    window_name as second_key
from {{ ref('rpt_metric_status') }}
group by metric, window_name
having count(*) > 1
union all
select
    'rpt_weather_effect' as model_name,
    cast(is_dark_evening as {{ dbt.type_string() }}) as first_key,
    weather_class as second_key
from {{ ref('rpt_weather_effect') }}
group by is_dark_evening, weather_class
having count(*) > 1
union all
select
    'rpt_zone_map' as model_name,
    period_name as first_key,
    zone_code as second_key
from {{ ref('rpt_zone_map') }}
group by period_name, zone_code
having count(*) > 1
