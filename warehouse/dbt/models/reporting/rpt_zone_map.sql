-- One row per named period and zone, with the zone's shape and the summed counts: the
-- source of the zone map. A filled map in Data Studio draws one polygon per data row
-- and stops at a vertex limit (100,000 or 1,000,000). With one row per day, the five
-- months were about 440,000 vertices: at the lower limit only some zones appeared, at
-- the higher one the map was slow, and it would hit the limit again within a year as
-- days are added. Named periods keep one polygon per zone, whatever the history.
-- (A blend of rpt_zone_shape with rpt_daily_zone_kpi is not possible: blends do not
-- carry geospatial fields.)
-- Periods: the whole data window, the normal weekdays of the KPI gate, each month, and
-- the one-day stories of the company profile (seed story_day).
with period_days as (
    select distinct
        'Whole period' as period_name,
        1 as period_sort,
        k.date_key
    from {{ ref('rpt_daily_zone_kpi') }} as k
    union all
    select distinct
        'Normal weekdays' as period_name,
        2 as period_sort,
        k.date_key
    from {{ ref('rpt_daily_zone_kpi') }} as k
    where k.is_normal_day
    union all
    select distinct
        concat(
            'Month ',
            cast(k.calendar_year as {{ dbt.type_string() }}),
            '-',
            lpad(cast(k.calendar_month as {{ dbt.type_string() }}), 2, '0')
        ) as period_name,
        k.calendar_year * 100 + k.calendar_month as period_sort,
        k.date_key
    from {{ ref('rpt_daily_zone_kpi') }} as k
    union all
    select
        concat(s.story_label, ' ', cast(s.story_date as {{ dbt.type_string() }})) as period_name,
        100000000 + {{ date_key('s.story_date') }} as period_sort,
        {{ date_key('s.story_date') }} as date_key
    from {{ ref('story_day') }} as s
),

-- Summed before the shapes are joined: BigQuery cannot group by a GEOGRAPHY column.
zone_periods as (
    select
        p.period_name,
        p.period_sort,
        k.zone_code,
        count(distinct k.date_key) as operating_days,
        sum(k.parcels_planned) as parcels_planned,
        sum(k.windowed_first_attempts) as windowed_first_attempts,
        sum(k.on_time_first_attempts) as on_time_first_attempts,
        sum(k.early_first_attempts) as early_first_attempts,
        sum(k.late_first_attempts) as late_first_attempts,
        sum(k.first_attempts) as first_attempts,
        sum(k.first_attempt_successes) as first_attempt_successes,
        sum(k.delivered_parcels) as delivered_parcels,
        sum(k.zero_tailpipe_deliveries) as zero_tailpipe_deliveries,
        sum(k.total_cost_sek) as total_cost_sek,
        sum(k.evening_van_tours) as evening_van_tours,
        sum(k.evening_van_stops) as evening_van_stops
    from period_days as p
    inner join {{ ref('rpt_daily_zone_kpi') }} as k on p.date_key = k.date_key
    group by p.period_name, p.period_sort, k.zone_code
)

select
    z.period_name,
    z.period_sort,
    z.zone_code,
    s.zone_name,
    s.zone_boundary,
    s.area_km2,
    z.operating_days,
    z.parcels_planned,
    z.windowed_first_attempts,
    z.on_time_first_attempts,
    z.early_first_attempts,
    z.late_first_attempts,
    z.first_attempts,
    z.first_attempt_successes,
    z.delivered_parcels,
    z.zero_tailpipe_deliveries,
    z.total_cost_sek,
    z.evening_van_tours,
    z.evening_van_stops
from zone_periods as z
inner join {{ ref('rpt_zone_shape') }} as s on z.zone_code = s.zone_code
