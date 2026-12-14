select
    date_key,
    zone_id
from {{ ref('kpi_daily') }}
group by date_key, zone_id
having count(*) > 1
