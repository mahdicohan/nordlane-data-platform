-- Every metric with a normal range must have a definition and a value in both windows
-- of rpt_metric_status. Fails when a KPI is added to the profile without a definition
-- (seeds/metric_definition.csv), or a definition names a metric that is not computed.
with report_windows as (
    select 'normal_days' as window_name
    union all
    select 'last_28_days' as window_name
),

expected as (
    select
        r.kpi as metric,
        w.window_name
    from {{ ref('kpi_sanity_range') }} as r
    cross join report_windows as w
)

select
    e.metric,
    e.window_name
from expected as e
left join {{ ref('rpt_metric_status') }} as s
    on e.metric = s.metric and e.window_name = s.window_name
where s.metric_value is null
