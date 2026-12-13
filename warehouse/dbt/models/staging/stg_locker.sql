select
    locker_id,
    locker_code,
    site_type,
    lat,
    lon,
    zone_id,
    compartments,
    cast(opened_on as date) as opened_on,
    cast(closed_on as date) as closed_on
from {{ source('raw', 'locker') }}
