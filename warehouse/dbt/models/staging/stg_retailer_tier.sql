select
    tier_code,
    discount_rate
from {{ source('raw', 'retailer_tier') }}
