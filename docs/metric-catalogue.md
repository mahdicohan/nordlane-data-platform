# Metric catalogue

One definition per KPI, used by every dashboard and report. The numbers come from the
dbt marts in `nordlane_marts` (BigQuery) or `nordlane.duckdb`; the definitions here and
the SQL in `warehouse/dbt` must stay the same.

The catalogue is also available as data: `nordlane_reporting.rpt_metric_status` joins
each KPI's definition and owner (seed `metric_definition`) with its normal range and
its value on normal days and in the last 28 days with data. Dashboards read the
definitions from there. A test fails when a KPI with a range has no definition.

## Rules for all metrics

- **Rates are summed first, divided last.** `kpi_daily` stores numerators and
  denominators per day and zone. A rate for a week, a zone group or the network is
  `sum(numerator) / sum(denominator)`, never the average of daily rates (a quiet day
  would weigh as much as Black Friday).
- **Days are local days** (Europe/Stockholm). Parcels count on their planned delivery
  day, tours and deliveries on the tour day, returns on the request day.
- **Percentiles are not additive.** ETA error percentiles are computed from `fct_stop`
  for the chosen period; they cannot be added up from daily values. BigQuery uses
  approximate quantiles (within about 0.1 percentage points), DuckDB exact ones.
- **Normal days** are the weekdays of `kpi_normal_days` in the company profile
  (September and October 2025): no campaigns, no peak season. The KPI gate
  (`tests/assert_kpis_within_sanity_ranges.sql`) fails the build when a KPI on normal
  days leaves its realistic range.

## Service quality

| Metric | Definition | Numerator / denominator (`kpi_daily`) | Range on normal days | Owner |
|---|---|---|---|---|
| On-time rate | Share of home deliveries with a time window whose first attempt happened inside the window. Early counts as not on time. Locker parcels and parcels without a window are excluded. | `on_time_first_attempts` / `windowed_first_attempts` | 88% to 95% | Head of Operations |
| Early and late share | Share of home deliveries with a time window whose first attempt came before the window opened, or after it closed. Together with the on-time rate they add up to 100%. Not gated: they explain a low on-time rate. | `early_first_attempts` / `windowed_first_attempts`, `late_first_attempts` / `windowed_first_attempts` | Not gated | Routing and Planning lead |
| First-attempt success rate | Share of attempted parcels delivered at the first attempt (home or locker). | `first_attempt_successes` / `first_attempts` | 92% to 97% | Head of Operations |
| ETA error P50 / P90 | Absolute difference in minutes between the arrival time promised to the recipient (`planned_arrival`) and the real arrival, per stop; median and 90th percentile. | From `fct_stop.eta_error_minutes` | 5 to 12 min / 20 to 40 min | Routing and Planning lead |
| Return rate | Share of parcels with a return request. Reported by delivery month, because returns arrive weeks later. | `returned_parcels` / `parcels_planned` | Not gated (seasonal) | Customer Success |

## Unit economics

| Metric | Definition | Numerator / denominator (`kpi_daily`) | Range on normal days | Owner |
|---|---|---|---|---|
| Cost per delivered parcel (SEK) | All delivery cost of the tours of the period, divided by parcels delivered on those tours. Cost = courier shifts (paid hours x hourly cost) + vehicle day rates (once per vehicle and day) + vehicle cost per km + partner price per parcel carried + handling cost per delivered parcel. | `total_cost_sek` / `delivered_parcels` | 42 to 52 SEK | Finance controller |
| Realised revenue per parcel (SEK) | List price of the service valid on the booking day, less the retailer's tier discount, averaged over parcels planned in the period. | `realised_revenue_sek` / `parcels_planned` | 48 to 58 SEK | Finance controller |
| Stops per route-hour (van, bike) | Stops served per hour between tour start and tour end, on evening tours (home routes). Day tours mostly fill lockers and are not comparable. | `evening_van_stops` / `evening_van_route_hours`, same for bike | 10 to 18 / 8 to 14 | Head of Operations |

Cost assumptions (hourly cost, shift hours, vehicle rates, partner price, handling) come
from the company profile through the dbt seeds; `task dbt:seeds` writes them, and a test
fails when the seeds and the profile differ.

## Sustainability

| Metric | Definition | Numerator / denominator (`kpi_daily`) | Range on normal days | Owner |
|---|---|---|---|---|
| Zero-tailpipe share | Share of delivered parcels carried by vehicles without tailpipe emissions (electric vans, cargo bikes). Partner vans count as fossil. | `zero_tailpipe_deliveries` / `delivered_parcels` | 97% to 100% | Sustainability lead |

## Reading a KPI fairly

- Compare like with like: a cargo bike serves fewer stops per hour than a van in dense
  zones by design; compare bikes with bikes.
- Look at volume next to every rate. An on-time rate of 50% on 4 parcels says little.
- Courier-level numbers depend on zone, wave and weather; they are for coaching, not for
  ranking people on one number.

## Known issues

- The definition texts exist twice: in this file and in
  `warehouse/dbt/seeds/metric_definition.csv`. A change must be made in both.

## Planned

CO2 per parcel by vehicle type, re-delivery cost, retailer SLA reports (Phase 2), and
capacity metrics by zone and hour.
