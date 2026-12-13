select
    zone_id,
    zone_code,
    zone_name,
    home_hub_code,
    boundary_wkt
from {{ source('raw', 'zone') }}
