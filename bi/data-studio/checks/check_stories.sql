-- The values behind the four story cards of page 1 and two days of its trend chart.
select 'Card 12 Västerort on-time' as check_name, cast(date_day as string) as period,
  round(100 * sum(on_time_first_attempts) / sum(windowed_first_attempts), 2) as value_pct
from nordlane_reporting.rpt_daily_zone_kpi
where zone_code = 'STO-04' and date_day in ('2025-11-21', '2025-11-28')
group by date_day
union all
select 'Card 13 zero-tailpipe by ISO week', format_date('%G-W%V', date_day),
  round(100 * sum(zero_tailpipe_deliveries) / sum(delivered_parcels), 2)
from nordlane_reporting.rpt_daily_zone_kpi
where date_day between '2025-11-03' and '2025-12-21'
group by 2
union all
select 'Card 14 network on-time', cast(date_day as string),
  round(100 * sum(on_time_first_attempts) / sum(windowed_first_attempts), 2)
from nordlane_reporting.rpt_daily_zone_kpi
where date_day in ('2026-01-02', '2026-01-09')
group by date_day
union all
select 'Card 15 return rate by month', format_date('%Y-%m', date_day),
  round(100 * sum(returned_parcels) / sum(parcels_planned), 2)
from nordlane_reporting.rpt_daily_zone_kpi
group by 2
union all
select 'Trend: network on-time (parcels in brackets)', concat(cast(date_day as string), ' (', cast(sum(parcels_planned) as string), ')'),
  round(100 * sum(on_time_first_attempts) / sum(windowed_first_attempts), 2)
from nordlane_reporting.rpt_daily_zone_kpi
where date_day in ('2025-11-21', '2025-11-28')
group by date_day
order by check_name, period
