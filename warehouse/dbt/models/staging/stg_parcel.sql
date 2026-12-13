-- One row per parcel: the latest exported version.
select
    parcel_id,
    tracking_code,
    retailer_id,
    retailer_order_ref,
    recipient_id,
    service_code,
    locker_id,
    {{ utc_timestamp('booked_at') }} as booked_at,
    cast(planned_delivery_date as date) as planned_delivery_date,
    {{ utc_timestamp('window_start') }} as window_start,
    {{ utc_timestamp('window_end') }} as window_end,
    status,
    {{ utc_timestamp('delivered_at') }} as delivered_at,
    {{ utc_timestamp('collected_at') }} as collected_at,
    {{ utc_timestamp('updated_at') }} as updated_at
from {{ source('raw', 'parcel') }}
where true
qualify row_number() over (partition by parcel_id order by updated_at desc) = 1
