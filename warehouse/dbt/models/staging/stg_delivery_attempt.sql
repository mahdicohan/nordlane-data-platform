select
    attempt_id,
    parcel_id,
    stop_id,
    attempt_number,
    {{ utc_timestamp('attempted_at') }} as attempted_at,
    outcome,
    failure_reason,
    {{ utc_timestamp('updated_at') }} as updated_at
from {{ source('raw', 'delivery_attempt') }}
where true
qualify row_number() over (partition by attempt_id order by updated_at desc) = 1
