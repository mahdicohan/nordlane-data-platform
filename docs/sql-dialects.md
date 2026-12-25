# SQL on BigQuery and DuckDB

The same dbt models build on BigQuery (the main warehouse) and DuckDB (local runs and
CI), see ADR-0012. Where the SQL must differ, a macro in `warehouse/dbt/macros`
dispatches by engine. `task sql:render` writes the compiled SQL of the marts and the
reporting models to `warehouse/sql/bigquery` and `warehouse/sql/duckdb`, so the plain
SQL each engine runs can be read and compared without dbt; CI fails when the DuckDB
files are out of date (`task sql:check`).

## Where the SQL differs

| Task | BigQuery | DuckDB | Where |
|---|---|---|---|
| Local date of a UTC timestamp | `date(ts, 'Europe/Stockholm')` | `cast(timezone('Europe/Stockholm', cast(ts as timestamptz)) as date)` | `macros/local_date.sql`, `fct_parcel` |
| One row per day | `unnest(generate_date_array(d1, d2))` | `generate_series(d1, d2, interval 1 day)` | `macros/calendar.sql`, `dim_date` |
| ISO weekday (Monday 1) | `mod(extract(dayofweek from d) + 5, 7) + 1` (`dayofweek` starts on Sunday) | `isodow(d)` | `macros/calendar.sql`, `dim_date` |
| Seconds between timestamps (`dbt.datediff`) | `datetime_diff(cast(b as datetime), cast(a as datetime), second)` | `date_diff('second', a::timestamp, b::timestamp)` | `fct_stop`, `fct_tour` |
| A date minus 28 days (`dbt.dateadd`) | `datetime_add(cast(d as datetime), interval -28 day)` | `d + cast(-28 as bigint) * interval 1 day` | `rpt_metric_status` |
| Approximate percentile | `approx_quantiles(x, 1000)[offset(900)]` | `approx_quantile(x, 0.9)` (T-Digest) | `macros/approximate.sql` |
| Exact percentile | `percentile_cont(x, 0.9) over (...)`: an analytic function only | `quantile_cont(x, 0.9)`: an aggregate that also works as a window function | `macros/approximate.sql`, `macros/percentile.sql` |
| Approximate distinct count | `approx_count_distinct(x)` (HyperLogLog++) | `approx_count_distinct(x)` (HyperLogLog) | `rpt_approx_vs_exact` |
| Geography | `st_geogfromtext(wkt, make_valid => true)`, `st_simplify`, `st_area`, `st_centroid` | Not used: the WKT text is kept (the spatial extension is not loaded) | `rpt_zone_shape` |
| Rows to columns and back | `unpivot (value for name in (...))` | The same standard syntax | `rpt_metric_status` |
| 64-bit float | `float64` | `double` (`float` is 32-bit) | `macros/float64.sql` |
| Table storage | Integer-range partitions on `date_key` (one per month) and clustering | None | `macros/date_key.sql` |
| Parcel events fact | Rebuilt in full (the sandbox allows no DML) | Incremental, delete and insert with a 3-day lookback | `fct_parcel_event` |
| Table names | `` `project`.`dataset`.`table` `` | `"database"."schema"."table"` | every model |

The DuckDB profile sets `TimeZone: UTC`, so casting a `timestamptz` to `timestamp`
gives UTC on both engines and the second counts agree.

## Traps found while building

- **`FLOAT` is 32-bit in DuckDB.** `dbt.type_float()` compiles to `FLOAT64` on BigQuery
  and to `float` on DuckDB, which DuckDB stores as single precision (about 7
  significant digits). It showed up in the rendered SQL, not in a test: the values were
  short enough to look right. `macros/float64.sql` gives `double` on DuckDB.
- **`ST_GEOGFROMTEXT` is stricter than PostGIS.** PostGIS keeps the zone boundaries as
  planar geometry, where a thin sliver left by clipping H3 cells to a shoreline is
  valid (`ST_IsValid` is true for all 13 zones). BigQuery works on the sphere and merges
  vertices that lie very close together, so the boundaries of Södermalm, Västerort and
  Nacka failed the strict parse. `make_valid => true` repairs them; the areas are the
  same as without the repair to 0.01 km2.
- **No exact percentile aggregate on BigQuery.** `percentile_cont` exists only as an
  analytic function, so exact percentiles per group are computed over a window and
  picked with `any_value`. The same query shape runs on DuckDB.
- **Integer sums widen on DuckDB.** `sum()` of a `BIGINT` column returns `HUGEINT`
  (128-bit) on DuckDB and `INT64` on BigQuery.

## Measured differences

### Approximate against exact

`rpt_approx_vs_exact` computes both on the same rows per month (September 2025 to
January 2026; distinct counts also for the August booking events). Largest error over
the months:

| Measure | BigQuery | DuckDB |
|---|---|---|
| ETA error P50 (minutes) | 0.000 | 0.040 |
| ETA error P90 (minutes) | 0.017 | 0.042 |
| Distinct parcels with events | 0.76% | 30.9% |

- Approximate percentiles are close to exact on both engines. DuckDB's T-Digest result
  changes slightly between runs on the same data (largest P50 error 0.022 minutes in
  one build, 0.040 in the next); the test tolerance is 1 minute.
- DuckDB's `approx_count_distinct` is much less precise. On plain integer ranges it was
  off by 14.3% (10,000 values), 3.6% (100,000), 5.6% (500,000) and 3.7% (1,000,000). On
  the `BIGINT` parcel ids of November it was off by 21.6%, and by 4.2% when the ids were
  hashed with `md5` first. The distinct-count tolerance (1%) is therefore tested on
  BigQuery only, and no KPI uses an approximate distinct count.

### Areas: sphere against ellipsoid

The zone areas from BigQuery are about 0.5% smaller than the PostGIS areas of the same
boundaries. A test square of 0.1 by 0.1 degrees at 59 degrees north shows that the
difference comes from the engines, not from the data:

| Engine | Area (km2) |
|---|---|
| BigQuery `st_area` | 63.5886 |
| PostGIS `st_area(geography, false)` (sphere) | 63.7895 |
| PostGIS `st_area(geography)` (WGS84 ellipsoid, the default) | 63.9323 |

BigQuery's value matches the area of the square on a sphere with the mean Earth radius
(6,371,008.8 m). PostGIS's default uses the ellipsoid, which at Stockholm's latitude
gives about 0.5% more. The difference does not matter for the dashboards; area-based
pricing or reporting would have to pick one model and state it.

### Both engines in one report

The online report runs on BigQuery and cannot read the local DuckDB file. `task
bi:engine-snapshot` therefore writes DuckDB's values from `rpt_approx_vs_exact` and
`rpt_reconciliation` to the seed `engine_snapshot.csv` (with the export date), and
`rpt_engine_comparison` puts them next to BigQuery's values. A Cloud Storage external
table would be live, but needs billing; the seed is free and keeps DuckDB's numbers in
Git. The test `assert_engines_agree` fails the BigQuery build when a total or an exact
value differs from DuckDB's, or when a measure has no DuckDB value: a real engine
difference, or a snapshot that is out of date.

Result on 25 December 2026 (snapshot of the full local build):

| Values | Measures | Largest difference, BigQuery against DuckDB |
|---|---|---|
| Monthly totals (`rpt_reconciliation`) | 50 | 0 |
| Exact ETA percentiles and distinct counts | 16 | 0.0000003 minutes (floating point) |
| Approximate ETA percentiles and distinct counts | 16 | 122,887 parcels (23.6%) |

Totals and exact values agree; only the approximate values differ, and the gap comes
from DuckDB's distinct-count sketch (8.4% below to 30.9% above the exact count, by
month), not from the data.

### Totals

`rpt_reconciliation` holds monthly totals (parcels, deliveries, first attempts, on-time
attempts, returns, tours, stops, revenue and cost to the whole krona). They are
identical on BigQuery and DuckDB for all five months.
