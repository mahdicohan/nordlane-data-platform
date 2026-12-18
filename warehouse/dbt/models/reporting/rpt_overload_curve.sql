-- On-time rate by courier workload: zone-days grouped by the average stops per evening
-- electric van tour, in buckets of 5 stops. The question behind it: how many stops can a
-- tour take before the promised time windows stop holding? Black Friday in Västerort is
-- the extreme case (too many stops per tour, too few couriers).
-- Workload is stops per tour, not stops per route-hour: a slow hour (snow, traffic)
-- lowers stops per hour and on-time together, so that ratio measures conditions, not load.
-- on_time_rate is per bucket; a dashboard that combines buckets divides the summed counts.
with zone_days as (
    select
        k.windowed_first_attempts,
        k.on_time_first_attempts,
        k.evening_van_stops / k.evening_van_tours as stops_per_tour
    from {{ ref('rpt_daily_zone_kpi') }} as k
    where
        k.evening_van_tours > 0
        and k.windowed_first_attempts > 0
)

select
    cast(floor(z.stops_per_tour / 5) * 5 as {{ dbt.type_int() }}) as stops_per_tour_from,
    count(*) as zone_days,
    sum(z.windowed_first_attempts) as windowed_first_attempts,
    sum(z.on_time_first_attempts) as on_time_first_attempts,
    sum(z.on_time_first_attempts) / sum(z.windowed_first_attempts) as on_time_rate
from zone_days as z
group by stops_per_tour_from
