select
    vehicle_type_code,
    capacity_parcels,
    is_own_fleet,
    zero_tailpipe
from {{ source('raw', 'vehicle_type') }}
