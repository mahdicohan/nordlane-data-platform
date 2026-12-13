-- valid_to is exclusive; null means the price is still valid.
select
    service_code,
    cast(valid_from as date) as valid_from,
    cast(valid_to as date) as valid_to,
    list_price_sek
from {{ source('raw', 'service_price') }}
