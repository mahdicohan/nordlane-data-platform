select
    hub_code,
    hub_name,
    hub_type,
    lat,
    lon,
    sort_capacity_per_hour
from {{ source('raw', 'hub') }}
