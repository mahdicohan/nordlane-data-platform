{{ config(partition_by=date_key_partitioning(), cluster_by=bigquery_cluster_by(['date_key', 'zone_id'])) }}

-- One row per day and zone with the counts and sums behind the KPIs (see
-- docs/metric-catalogue.md). Only additive numbers are stored, so any period, zone or
-- network total is the sum of the rows, and a rate is computed after summing: sum of
-- numerators / sum of denominators, never an average of daily rates.
-- Parcels count on their planned delivery day; tours, stops and deliveries on the
-- tour day. Percentiles (ETA error) are not additive and come from fct_stop.
with handling as (
    select value as cost_per_parcel
    from {{ ref('cost_parameter') }}
    where parameter = 'handling_cost_per_parcel_sek'
),

parcels as (
    select
        date_key,
        zone_id,
        count(*) as parcels_planned,
        count(first_attempt_at) as first_attempts,
        sum(case when is_first_attempt_success then 1 else 0 end) as first_attempt_successes,
        sum(case when is_first_attempt_on_time is not null then 1 else 0 end) as windowed_first_attempts,
        sum(case when is_first_attempt_on_time then 1 else 0 end) as on_time_first_attempts,
        -- A missed window is either too early or too late; the two have different causes
        -- (short drives in the city, long drives in the suburbs) and different fixes.
        sum(case when is_first_attempt_on_time is not null and first_attempt_at < window_start then 1 else 0 end)
            as early_first_attempts,
        sum(case when is_first_attempt_on_time is not null and first_attempt_at > window_end then 1 else 0 end)
            as late_first_attempts,
        sum(case when is_returned then 1 else 0 end) as returned_parcels,
        sum(realised_revenue_sek) as realised_revenue_sek
    from {{ ref('fct_parcel') }}
    group by date_key, zone_id
),

tours as (
    select
        t.date_key,
        t.zone_id,
        count(*) as tours,
        sum(t.stops) as stops,
        sum(t.attempts) as attempts,
        sum(t.delivered_parcels) as delivered_parcels,
        sum(case when v.zero_tailpipe then t.delivered_parcels else 0 end) as zero_tailpipe_deliveries,
        sum(t.courier_cost_sek) as courier_cost_sek,
        sum(t.vehicle_day_cost_sek) as vehicle_day_cost_sek,
        sum(t.vehicle_km_cost_sek) as vehicle_km_cost_sek,
        sum(t.partner_cost_sek) as partner_cost_sek,
        sum(t.tour_cost_sek) as tour_cost_sek,
        -- Courier productivity is measured on evening home routes; day tours mostly fill
        -- lockers, with few stops and long drives.
        sum(case when t.wave = 'evening' and t.vehicle_type_code = 'electric_van' then 1 else 0 end)
            as evening_van_tours,
        sum(case when t.wave = 'evening' and t.vehicle_type_code = 'electric_van' then t.stops else 0 end)
            as evening_van_stops,
        sum(case when t.wave = 'evening' and t.vehicle_type_code = 'electric_van' then t.route_hours else 0 end)
            as evening_van_route_hours,
        sum(case when t.wave = 'evening' and t.vehicle_type_code = 'cargo_bike' then t.stops else 0 end)
            as evening_bike_stops,
        sum(case when t.wave = 'evening' and t.vehicle_type_code = 'cargo_bike' then t.route_hours else 0 end)
            as evening_bike_route_hours
    from {{ ref('fct_tour') }} as t
    inner join {{ ref('dim_vehicle_type') }} as v on t.vehicle_type_code = v.vehicle_type_code
    group by t.date_key, t.zone_id
)

select
    coalesce(p.date_key, t.date_key) as date_key,
    coalesce(p.zone_id, t.zone_id) as zone_id,
    coalesce(p.parcels_planned, 0) as parcels_planned,
    coalesce(p.first_attempts, 0) as first_attempts,
    coalesce(p.first_attempt_successes, 0) as first_attempt_successes,
    coalesce(p.windowed_first_attempts, 0) as windowed_first_attempts,
    coalesce(p.on_time_first_attempts, 0) as on_time_first_attempts,
    coalesce(p.early_first_attempts, 0) as early_first_attempts,
    coalesce(p.late_first_attempts, 0) as late_first_attempts,
    coalesce(p.returned_parcels, 0) as returned_parcels,
    coalesce(p.realised_revenue_sek, 0) as realised_revenue_sek,
    coalesce(t.tours, 0) as tours,
    coalesce(t.stops, 0) as stops,
    coalesce(t.attempts, 0) as attempts,
    coalesce(t.delivered_parcels, 0) as delivered_parcels,
    coalesce(t.zero_tailpipe_deliveries, 0) as zero_tailpipe_deliveries,
    coalesce(t.courier_cost_sek, 0) as courier_cost_sek,
    coalesce(t.vehicle_day_cost_sek, 0) as vehicle_day_cost_sek,
    coalesce(t.vehicle_km_cost_sek, 0) as vehicle_km_cost_sek,
    coalesce(t.partner_cost_sek, 0) as partner_cost_sek,
    coalesce(t.delivered_parcels, 0) * h.cost_per_parcel as handling_cost_sek,
    coalesce(t.tour_cost_sek, 0) + coalesce(t.delivered_parcels, 0) * h.cost_per_parcel as total_cost_sek,
    coalesce(t.evening_van_tours, 0) as evening_van_tours,
    coalesce(t.evening_van_stops, 0) as evening_van_stops,
    coalesce(t.evening_van_route_hours, 0) as evening_van_route_hours,
    coalesce(t.evening_bike_stops, 0) as evening_bike_stops,
    coalesce(t.evening_bike_route_hours, 0) as evening_bike_route_hours
from parcels as p
full outer join tours as t on p.date_key = t.date_key and p.zone_id = t.zone_id
cross join handling as h
