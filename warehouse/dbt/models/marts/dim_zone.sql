select
    z.zone_id,
    z.zone_code,
    z.zone_name,
    z.home_hub_code,
    h.hub_name as home_hub_name,
    z.boundary_wkt
from {{ ref('stg_zone') }} as z
left join {{ ref('stg_hub') }} as h on h.hub_code = z.home_hub_code
