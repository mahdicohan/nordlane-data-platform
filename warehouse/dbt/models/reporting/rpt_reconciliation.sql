-- Monthly totals that must be equal on every warehouse: the same lake files and the same
-- models give the same numbers on BigQuery and DuckDB. Money is rounded to whole SEK,
-- because BigQuery sums NUMERIC exactly and DuckDB sums doubles.
select
    k.calendar_year * 100 + k.calendar_month as month_key,
    sum(k.parcels_planned) as parcels_planned,
    sum(k.delivered_parcels) as delivered_parcels,
    sum(k.first_attempts) as first_attempts,
    sum(k.windowed_first_attempts) as windowed_first_attempts,
    sum(k.on_time_first_attempts) as on_time_first_attempts,
    sum(k.returned_parcels) as returned_parcels,
    sum(k.tours) as tours,
    sum(k.stops) as stops,
    round(sum(k.realised_revenue_sek), 0) as realised_revenue_sek,
    round(sum(k.total_cost_sek), 0) as total_cost_sek
from {{ ref('rpt_daily_zone_kpi') }} as k
group by k.calendar_year, k.calendar_month
