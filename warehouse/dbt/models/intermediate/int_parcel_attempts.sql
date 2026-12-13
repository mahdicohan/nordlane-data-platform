-- Per parcel: number of attempts and how the first one went. The first attempt decides
-- first-attempt success and, for home deliveries with a window, on-time delivery.
select
    a.parcel_id,
    count(*) as attempts,
    max(case when a.attempt_number = 1 then a.attempted_at end) as first_attempt_at,
    max(case when a.attempt_number = 1 then a.outcome end) as first_attempt_outcome,
    max(case when a.attempt_number = 1 and s.recipient_id is not null then 1 else 0 end) = 1 as first_attempt_at_home
from {{ ref('stg_delivery_attempt') }} as a
inner join {{ ref('stg_stop') }} as s on s.stop_id = a.stop_id
group by a.parcel_id
