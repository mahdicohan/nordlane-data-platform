-- How much each kind of weather costs in service quality, network-wide. Days are split
-- by darkness first: snow only falls in the dark season, so comparing snow days with
-- all dry days would blame the snow for the darkness too. Each weather class is
-- compared with dry days of the same darkness group (percentage points).
-- Not adjusted for peak season: dry dark days include Black Friday, which lowers the
-- dry baseline and makes the snow effect look smaller, not larger.
with by_weather as (
    select
        k.is_dark_evening,
        k.weather_class,
        k.weather_severity,
        count(distinct k.date_key) as operating_days,
        sum(k.parcels_planned) as parcels_planned,
        sum(k.windowed_first_attempts) as windowed_first_attempts,
        sum(k.on_time_first_attempts) as on_time_first_attempts,
        sum(k.first_attempts) as first_attempts,
        sum(k.first_attempt_successes) as first_attempt_successes,
        sum(k.evening_van_stops) as evening_van_stops,
        sum(k.evening_van_route_hours) as evening_van_route_hours
    from {{ ref('rpt_daily_zone_kpi') }} as k
    group by k.is_dark_evening, k.weather_class, k.weather_severity
),

rates as (
    select
        b.*,
        b.on_time_first_attempts / nullif(b.windowed_first_attempts, 0) as on_time_rate,
        b.first_attempt_successes / nullif(b.first_attempts, 0) as first_attempt_success_rate,
        b.evening_van_stops / nullif(b.evening_van_route_hours, 0) as stops_per_route_hour_van
    from by_weather as b
)

select
    r.*,
    r.on_time_rate - max(case when r.weather_class = 'dry' then r.on_time_rate end)
        over (partition by r.is_dark_evening) as on_time_rate_vs_dry,
    r.first_attempt_success_rate - max(case when r.weather_class = 'dry' then r.first_attempt_success_rate end)
        over (partition by r.is_dark_evening) as first_attempt_success_rate_vs_dry
from rates as r
