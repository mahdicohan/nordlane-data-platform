select
    service_code,
    service_name,
    window_hours,
    requires_cold_chain,
    is_return
from {{ source('raw', 'service') }}
