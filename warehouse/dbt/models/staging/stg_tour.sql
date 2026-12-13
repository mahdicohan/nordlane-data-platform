select
    tour_id,
    cast(tour_date as date) as tour_date,
    wave,
    hub_code,
    zone_id,
    vehicle_type_code,
    vehicle_code,
    courier_id,
    {{ utc_timestamp('planned_start') }} as planned_start,
    {{ utc_timestamp('started_at') }} as started_at,
    {{ utc_timestamp('ended_at') }} as ended_at,
    distance_km,
    {{ utc_timestamp('updated_at') }} as updated_at
from {{ source('raw', 'tour') }}
where true
qualify row_number() over (partition by tour_id order by updated_at desc) = 1
