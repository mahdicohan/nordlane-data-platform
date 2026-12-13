select
    vehicle_type_code,
    capacity_parcels,
    is_own_fleet,
    zero_tailpipe
from {{ ref('stg_vehicle_type') }}
