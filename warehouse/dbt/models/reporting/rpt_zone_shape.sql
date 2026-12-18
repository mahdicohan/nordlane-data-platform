-- Zone boundaries for filled maps. On BigQuery they become GEOGRAPHY (Looker Studio
-- blends this with rpt_daily_zone_kpi on zone_code), simplified to 25 m, which keeps the
-- map light without visible change at city scale.
-- make_valid: PostGIS keeps the boundaries as planar geometry, where a thin sliver left
-- by clipping H3 cells to a shoreline is valid. BigQuery works on the sphere and merges
-- vertices that lie very close together, so such a sliver can collapse to two points and
-- fail the strict parse (Södermalm, Västerort and Nacka did). make_valid repairs it;
-- the zone areas were the same with and without planar edges (to 0.01 km2).
-- DuckDB keeps the WKT text: geography there needs the spatial extension, and Metabase
-- draws its maps from GeoJSON files. The model exists on both targets because Airflow
-- builds its task graph from one manifest, parsed with the DuckDB target.
{% if target.type == 'bigquery' %}
    with shapes as (
        select
            z.zone_code,
            z.zone_name,
            st_geogfromtext(z.boundary_wkt, make_valid => true) as boundary
        from {{ ref('dim_zone') }} as z
    )

    select
        s.zone_code,
        s.zone_name,
        st_simplify(s.boundary, 25) as zone_boundary,
        round(st_area(s.boundary) / 1e6, 1) as area_km2,
        st_centroid(s.boundary) as zone_centroid
    from shapes as s
{% else %}
    select
        z.zone_code,
        z.zone_name,
        z.boundary_wkt as zone_boundary,
        cast(null as double) as area_km2,
        cast(null as varchar) as zone_centroid
    from {{ ref('dim_zone') }} as z
{% endif %}
