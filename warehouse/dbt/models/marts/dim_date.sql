with day as (
    {{ date_series(var('calendar_start'), var('calendar_end')) }}
)

select
    {{ date_key('date_day') }} as date_key,
    date_day,
    extract(year from date_day) as calendar_year,
    extract(month from date_day) as calendar_month,
    extract(day from date_day) as day_of_month,
    {{ iso_weekday('date_day') }} as iso_weekday,
    {{ iso_weekday('date_day') }} >= 6 as is_weekend
from day
