-- One row per operating day and zone: the additive counts of kpi_daily with the names,
-- calendar flags and weather that dashboards filter and group by. Rates are computed in
-- the dashboard after summing (sum of numerators / sum of denominators), so every
-- filter on period, zone or weather gives a correct rate.
-- Days without deliveries (Sundays outside the peak, holidays) have no rows.
select
    k.date_key,
    k.zone_id,
    k.parcels_planned,
    k.first_attempts,
    k.first_attempt_successes,
    k.windowed_first_attempts,
    k.on_time_first_attempts,
    k.early_first_attempts,
    k.late_first_attempts,
    k.returned_parcels,
    k.realised_revenue_sek,
    k.tours,
    k.stops,
    k.attempts,
    k.delivered_parcels,
    k.zero_tailpipe_deliveries,
    k.courier_cost_sek,
    k.vehicle_day_cost_sek,
    k.vehicle_km_cost_sek,
    k.partner_cost_sek,
    k.handling_cost_sek,
    k.total_cost_sek,
    k.evening_van_tours,
    k.evening_van_stops,
    k.evening_van_route_hours,
    k.evening_bike_stops,
    k.evening_bike_route_hours,
    d.date_day,
    d.calendar_year,
    d.calendar_month,
    d.iso_weekday,
    d.is_weekend,
    d.date_day between p.from_date and p.to_date and not d.is_weekend as is_normal_day,
    z.zone_code,
    z.zone_name,
    z.home_hub_name,
    w.weather_class,
    w.weather_severity,
    w.temperature_mean_c,
    w.rain_mm,
    w.snowfall_cm,
    w.is_dark_evening
from {{ ref('kpi_daily') }} as k
inner join {{ ref('dim_date') }} as d on k.date_key = d.date_key
inner join {{ ref('dim_zone') }} as z on k.zone_id = z.zone_id
left join {{ ref('dim_weather_day') }} as w on k.date_key = w.date_key
cross join {{ ref('kpi_normal_period') }} as p
