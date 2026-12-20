-- The six KPI tiles of page 1, computed directly in BigQuery for four report settings.
-- Set the same period and zone in the report and compare.
with periods as (
  select 'A whole period, all zones' as check_name, date '2025-09-01' as from_day, date '2026-01-31' as to_day, cast(null as string) as zone
  union all select 'B Sep-Oct 2025, all zones', date '2025-09-01', date '2025-10-31', null
  union all select 'C January 2026, all zones', date '2026-01-01', date '2026-01-31', null
  union all select 'D whole period, Västerort', date '2025-09-01', date '2026-01-31', 'STO-04'
)
select
  p.check_name,
  round(100 * sum(k.on_time_first_attempts) / sum(k.windowed_first_attempts), 2) as on_time_pct,
  round(100 * sum(k.first_attempt_successes) / sum(k.first_attempts), 2) as first_attempt_pct,
  round(sum(k.total_cost_sek) / sum(k.delivered_parcels), 2) as cost_per_parcel_kr,
  round(sum(k.realised_revenue_sek) / sum(k.parcels_planned), 2) as revenue_per_parcel_kr,
  round(100 * sum(k.zero_tailpipe_deliveries) / sum(k.delivered_parcels), 2) as zero_tailpipe_pct,
  round(sum(k.evening_van_stops) / sum(k.evening_van_route_hours), 2) as van_stops_per_hour
from periods as p
join nordlane_reporting.rpt_daily_zone_kpi as k
  on k.date_day between p.from_day and p.to_day
  and (p.zone is null or k.zone_code = p.zone)
group by p.check_name
order by p.check_name
