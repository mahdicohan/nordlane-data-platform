-- Cost of each tour, with the cost assumptions of the company profile (seeds).
-- Own tours pay one courier shift and the vehicle; a vehicle's day rate is shared by
-- its tours of that day (a van often runs a day and an evening tour). Partner vans are
-- paid per parcel they carry, delivered or not.
with cost as (
    select
        max(case when parameter = 'courier_cost_per_paid_hour_sek' then value end) as courier_per_hour,
        max(case when parameter = 'day_shift_paid_hours' then value end) as day_paid_hours,
        max(case when parameter = 'evening_shift_paid_hours' then value end) as evening_paid_hours,
        max(case when parameter = 'partner_price_per_parcel_sek' then value end) as partner_per_parcel
    from {{ ref('cost_parameter') }}
),

attempts as (
    select
        s.tour_id,
        count(*) as attempts,
        sum(case when a.outcome = 'delivered' then 1 else 0 end) as delivered_parcels
    from {{ ref('stg_delivery_attempt') }} as a
    inner join {{ ref('stg_stop') }} as s on a.stop_id = s.stop_id
    group by s.tour_id
),

tour as (
    select
        t.*,
        count(*) over (partition by t.vehicle_code, t.tour_date) as vehicle_tours_that_day
    from {{ ref('stg_tour') }} as t
)

select
    t.tour_id,
    coalesce(a.attempts, 0) as attempts,
    coalesce(a.delivered_parcels, 0) as delivered_parcels,
    case
        when t.vehicle_code is null then 0
        else (case t.wave when 'day' then c.day_paid_hours else c.evening_paid_hours end) * c.courier_per_hour
    end as courier_cost_sek,
    case
        when t.vehicle_code is null then 0
        else v.fixed_cost_per_day_sek / t.vehicle_tours_that_day
    end as vehicle_day_cost_sek,
    case when t.vehicle_code is null then 0 else t.distance_km * v.cost_per_km_sek end as vehicle_km_cost_sek,
    case when t.vehicle_code is null then coalesce(a.attempts, 0) * c.partner_per_parcel else 0 end as partner_cost_sek
from tour as t
cross join cost as c
left join {{ ref('vehicle_cost') }} as v on t.vehicle_type_code = v.vehicle_type_code
left join attempts as a on t.tour_id = a.tour_id
