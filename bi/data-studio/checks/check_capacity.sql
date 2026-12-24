-- The overload curve and the weather table of page 2, computed directly from the daily
-- rows in rpt_daily_zone_kpi, not from rpt_overload_curve and rpt_weather_effect.
-- Neither chart follows the Period control: both always show the whole data window.
with weather as (
  select
    if(is_dark_evening, 'Dark', 'Light') as evening,
    weather_class,
    count(distinct date_day) as operating_days,
    sum(on_time_first_attempts) / sum(windowed_first_attempts) as on_time_rate,
    sum(first_attempt_successes) / sum(first_attempts) as first_attempt_rate,
    sum(evening_van_stops) / sum(evening_van_route_hours) as stops_per_route_hour
  from nordlane_reporting.rpt_daily_zone_kpi
  group by evening, weather_class
),

curve as (
  select
    cast(floor(evening_van_stops / evening_van_tours / 5) * 5 as int64) as stops_from,
    count(*) as zone_days,
    sum(on_time_first_attempts) / sum(windowed_first_attempts) as on_time_rate
  from nordlane_reporting.rpt_daily_zone_kpi
  where evening_van_tours > 0 and windowed_first_attempts > 0
  group by stops_from
)

select
  'Weather' as check_name,
  concat(w.evening, ' ', w.weather_class) as item,
  w.operating_days as days,
  round(100 * w.on_time_rate, 2) as on_time_pct,
  round(100 * (w.on_time_rate - max(if(w.weather_class = 'dry', w.on_time_rate, null))
    over (partition by w.evening)), 1) as vs_dry_pp,
  round(100 * w.first_attempt_rate, 2) as first_attempt_pct,
  round(w.stops_per_route_hour, 2) as stops_per_route_hour
from weather as w
union all
select
  'Overload curve',
  concat(format('%03d', c.stops_from), ' stops'),
  c.zone_days,
  round(100 * c.on_time_rate, 2),
  null, null, null
from curve as c
order by check_name desc, item
