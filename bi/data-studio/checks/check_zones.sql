-- The zone table of page 2 (and the colours of its three maps), computed directly from
-- the daily rows in rpt_daily_zone_kpi, not from rpt_zone_map. So this also checks that
-- rpt_zone_map sums its periods correctly.
-- Set the same period in the report and compare. Operating days must be 131 for the
-- whole period and 1 for a story day; any other value means periods are mixed.
with periods as (
  select 'Whole period' as period, date '2025-09-01' as from_day, date '2026-01-31' as to_day
  union all select 'Black Friday 2025-11-28', date '2025-11-28', date '2025-11-28'
  union all select 'Heavy snow 2026-01-02', date '2026-01-02', date '2026-01-02'
)
select
  p.period,
  k.zone_name,
  count(distinct k.date_day) as operating_days,
  sum(k.parcels_planned) as parcels_planned,
  round(100 * sum(k.on_time_first_attempts) / sum(k.windowed_first_attempts), 2) as on_time_pct,
  round(100 * sum(k.early_first_attempts) / sum(k.windowed_first_attempts), 1) as early_pct,
  round(100 * sum(k.late_first_attempts) / sum(k.windowed_first_attempts), 1) as late_pct,
  round(sum(k.total_cost_sek) / sum(k.delivered_parcels), 2) as cost_per_parcel_kr,
  round(100 * sum(k.zero_tailpipe_deliveries) / sum(k.delivered_parcels), 1) as zero_tailpipe_pct,
  round(sum(k.evening_van_stops) / sum(k.evening_van_tours), 1) as stops_per_tour
from periods as p
join nordlane_reporting.rpt_daily_zone_kpi as k
  on k.date_day between p.from_day and p.to_day
group by p.period, k.zone_name
order by p.period desc, on_time_pct
