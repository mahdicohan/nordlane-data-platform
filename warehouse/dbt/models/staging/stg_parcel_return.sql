select
    return_id,
    parcel_id,
    service_code,
    {{ utc_timestamp('requested_at') }} as requested_at,
    {{ utc_timestamp('collected_at') }} as collected_at,
    {{ utc_timestamp('returned_to_retailer_at') }} as returned_to_retailer_at,
    {{ utc_timestamp('updated_at') }} as updated_at
from {{ source('raw', 'parcel_return') }}
where true
qualify row_number() over (partition by return_id order by updated_at desc) = 1
