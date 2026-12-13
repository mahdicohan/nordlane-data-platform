-- Pseudonymised: a code and contract facts, no personal data.
select
    courier_id,
    courier_code,
    home_hub_code,
    contract_type,
    hired_on,
    left_on
from {{ ref('stg_courier') }}
