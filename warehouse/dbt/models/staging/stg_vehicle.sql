select
    vehicle_code,
    vehicle_type_code,
    home_hub_code,
    cast(in_service_from as date) as in_service_from
from {{ source('raw', 'vehicle') }}
