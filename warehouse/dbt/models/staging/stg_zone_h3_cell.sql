select
    h3_cell,
    zone_id,
    postal_code,
    population
from {{ source('raw', 'zone_h3_cell') }}
