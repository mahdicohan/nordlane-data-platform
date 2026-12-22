-- Every period of the zone map must cover every zone: a zone missing from a period
-- would leave a hole in the map without any error.
with zones as (
    select count(*) as zone_count
    from {{ ref('dim_zone') }}
)

select
    m.period_name,
    count(*) as zones_in_period,
    max(z.zone_count) as zone_count
from {{ ref('rpt_zone_map') }} as m
cross join zones as z
group by m.period_name
having count(*) <> max(z.zone_count)
