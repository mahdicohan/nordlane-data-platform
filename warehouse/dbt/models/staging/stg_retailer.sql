select
    retailer_id,
    retailer_code,
    retailer_name,
    segment_code,
    tier_code,
    cast(contract_start as date) as contract_start,
    cast(contract_end as date) as contract_end
from {{ source('raw', 'retailer') }}
