select
    stop_id,
    tour_id,
    stop_sequence,
    recipient_id,
    locker_id,
    {{ utc_timestamp('planned_arrival') }} as planned_arrival,
    {{ utc_timestamp('arrived_at') }} as arrived_at,
    {{ utc_timestamp('departed_at') }} as departed_at,
    {{ utc_timestamp('updated_at') }} as updated_at
from {{ source('raw', 'stop') }}
where true
qualify row_number() over (partition by stop_id order by updated_at desc) = 1
