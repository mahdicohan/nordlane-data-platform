select
    segment_code,
    segment_name
from {{ source('raw', 'retailer_segment') }}
