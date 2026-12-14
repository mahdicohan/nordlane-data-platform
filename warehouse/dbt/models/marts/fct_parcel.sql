{{ config(partition_by=date_key_partitioning(), cluster_by=bigquery_cluster_by(['date_key', 'retailer_id'])) }}

-- One row per parcel (accumulating snapshot): booking, first attempt, final state,
-- return and revenue. date_key is the planned delivery day.
with price as (
    select
        p.parcel_id,
        sp.list_price_sek
    from {{ ref('stg_parcel') }} as p
    inner join {{ ref('stg_service_price') }} as sp
        on
            p.service_code = sp.service_code
            and {{ local_date('p.booked_at') }} >= sp.valid_from
            and (sp.valid_to is null or {{ local_date('p.booked_at') }} < sp.valid_to)
)

select
    p.parcel_id,
    p.tracking_code,
    {{ date_key('p.planned_delivery_date') }} as date_key,
    p.planned_delivery_date,
    p.retailer_id,
    p.service_code,
    rc.zone_id,
    p.booked_at,
    p.window_start,
    p.window_end,
    p.status,
    a.attempts,
    a.first_attempt_at,
    a.first_attempt_outcome,
    a.first_attempt_outcome = 'delivered' as is_first_attempt_success,
    -- On time: the first attempt is at home, inside the promised window. Early counts
    -- as not on time. Null for parcels without a window or not yet attempted.
    case
        when p.window_start is null or a.first_attempt_at is null or not a.first_attempt_at_home then null
        else a.first_attempt_at between p.window_start and p.window_end
    end as is_first_attempt_on_time,
    p.delivered_at,
    p.collected_at,
    r.return_id is not null as is_returned,
    pr.list_price_sek,
    t.discount_rate,
    pr.list_price_sek * (1 - t.discount_rate) as realised_revenue_sek
from {{ ref('stg_parcel') }} as p
left join {{ ref('int_parcel_attempts') }} as a on p.parcel_id = a.parcel_id
left join {{ ref('stg_recipient') }} as rc on p.recipient_id = rc.recipient_id
left join {{ ref('stg_parcel_return') }} as r on p.parcel_id = r.parcel_id
left join price as pr on p.parcel_id = pr.parcel_id
left join {{ ref('stg_retailer') }} as re on p.retailer_id = re.retailer_id
left join {{ ref('stg_retailer_tier') }} as t on re.tier_code = t.tier_code
