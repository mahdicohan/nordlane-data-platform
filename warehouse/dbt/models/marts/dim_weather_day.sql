-- One row per day of Stockholm weather (Open-Meteo, CC BY 4.0). The class and the
-- dark-evening flag were computed by the same function as the operations simulation
-- (task dbt:seeds), so dashboards group days the way the simulation treated them.
select
    {{ date_key('w.weather_date') }} as date_key,
    w.weather_date,
    w.weather_class,
    case w.weather_class
        when 'dry' then 1
        when 'rain' then 2
        when 'snow' then 3
        when 'heavy_snow' then 4
    end as weather_severity,
    w.temperature_mean_c,
    w.precipitation_mm,
    w.rain_mm,
    w.snowfall_cm,
    w.wind_speed_max_kmh,
    w.sunset_local,
    w.is_dark_evening
from {{ ref('weather_day') }} as w
