-- Every first attempt with a time window is on time, early or late, and only one of
-- them. Fails when the split in kpi_daily counts an attempt twice or not at all.
select
    k.date_key,
    k.zone_id,
    k.windowed_first_attempts,
    k.on_time_first_attempts,
    k.early_first_attempts,
    k.late_first_attempts
from {{ ref('kpi_daily') }} as k
where k.windowed_first_attempts <> k.on_time_first_attempts + k.early_first_attempts + k.late_first_attempts
