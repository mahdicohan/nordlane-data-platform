select
    r.retailer_id,
    r.retailer_code,
    r.retailer_name,
    r.segment_code,
    s.segment_name,
    r.tier_code,
    t.discount_rate,
    r.contract_start,
    r.contract_end
from {{ ref('stg_retailer') }} as r
left join {{ ref('stg_retailer_segment') }} as s on r.segment_code = s.segment_code
left join {{ ref('stg_retailer_tier') }} as t on r.tier_code = t.tier_code
