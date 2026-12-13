-- Recipients arrive without coordinates: H3 cell and postal code only.
select
    recipient_id,
    h3_cell,
    postal_code,
    zone_id,
    dwelling_type
from {{ source('raw', 'recipient') }}
where true
qualify row_number() over (partition by recipient_id order by recipient_id) = 1
