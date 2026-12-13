select
    courier_id,
    courier_code,
    home_hub_code,
    contract_type,
    cast(hired_on as date) as hired_on,
    cast(left_on as date) as left_on
from {{ source('raw', 'courier') }}
