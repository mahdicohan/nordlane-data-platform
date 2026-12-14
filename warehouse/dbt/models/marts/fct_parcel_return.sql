{{ config(partition_by=date_key_partitioning(), cluster_by=bigquery_cluster_by(['date_key', 'retailer_id'])) }}

-- One row per return. date_key is the local day of the request; the outbound delivery
-- day is kept too, because return rates are reported per delivery month.
select
    r.return_id,
    {{ date_key(local_date('r.requested_at')) }} as date_key,
    r.parcel_id,
    p.retailer_id,
    r.service_code,
    {{ date_key(local_date('coalesce(p.collected_at, p.delivered_at)')) }} as delivered_date_key,
    r.requested_at,
    r.collected_at,
    r.returned_to_retailer_at
from {{ ref('stg_parcel_return') }} as r
inner join {{ ref('stg_parcel') }} as p on r.parcel_id = p.parcel_id
