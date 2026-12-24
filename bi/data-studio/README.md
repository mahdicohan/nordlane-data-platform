# Data Studio report

The online dashboard, on BigQuery: **[Nordlane Parcel Operations](https://datastudio.google.com/reporting/75b4290e-3168-48f9-b067-e68f40d6fecc)**

Data Studio (formerly Looker Studio) is Google's free reporting tool. A report is kept
in a Google account, not in files, so this page records how it is built: the data
sources, the calculated fields and the settings of each page, so the report can be
rebuilt and its numbers checked. All logic lives in the dbt reporting layer
(`nordlane_reporting`); the report only sums and divides.

![Operations overview](../../docs/images/005-data-studio-overview-page-1.png)

![Zones and capacity](../../docs/images/006-data-studio-zones-page-2.png)

| Page | Status |
|---|---|
| Operations overview | Built and checked |
| Zones and capacity | Built and checked |
| Engine comparison | Planned |
| Definitions | Planned |

## Data sources

`nordlane rpt_daily_zone_kpi`: BigQuery, project `nordlane-data`, dataset
`nordlane_reporting`, table `rpt_daily_zone_kpi` (one row per operating day and zone).

- **Owner's credentials.** Viewers of the shared report need no Google Cloud access;
  the queries run under the report owner's account.
- `date_key` is a Number with aggregation None, so `date_day` is the date dimension of
  every chart. Keys and labels (`zone_id`, `calendar_year`, `calendar_month`,
  `iso_weekday`, `weather_severity`) have aggregation None.
- `zone_name` is shown as **Zone**, `parcels_planned` as **Parcels planned**.

Calculated fields. Every rate divides a sum by a sum, so it is correct for any period,
zone or filter (see `docs/metric-catalogue.md`):

| Field | Formula |
|---|---|
| On-time rate | `SUM(on_time_first_attempts) / SUM(windowed_first_attempts)` |
| First-attempt success | `SUM(first_attempt_successes) / SUM(first_attempts)` |
| Cost per delivered parcel | `SUM(total_cost_sek) / SUM(delivered_parcels)` |
| Revenue per parcel | `SUM(realised_revenue_sek) / SUM(parcels_planned)` |
| Zero-tailpipe share | `SUM(zero_tailpipe_deliveries) / SUM(delivered_parcels)` |
| Van stops per route-hour | `SUM(evening_van_stops) / SUM(evening_van_route_hours)` |
| Return rate | `SUM(returned_parcels) / SUM(parcels_planned)` |
| ISO week | `CONCAT("W", CAST(WEEK(date_day) AS TEXT))` |

## Page 1: Operations overview

Canvas 1440 x 1130, dark theme (background `#0B1220`, cards `#131C2E`, text
`#E6ECF5`, muted text `#9AA8BF`, values `#6EA4F2`, warnings `#F29350`).

**Controls.** Period (default 1 Sep 2025 to 31 Jan 2026) and Zone. Both are grouped
with the KPI tiles and the trend chart, so they filter only those; the story cards
keep their own dates.

**KPI tiles.** Each tile is a scorecard (the value) over a bullet chart (the value
against its normal range) and a line of text with the range. Rates show two decimals:
the normal ranges start at round numbers, and a value such as 87.97% must show that it
is below 88%. Out of range, the value and the bar turn orange.

| Tile | Bullet target | Ranges | Orange when |
|---|---|---|---|
| On-time rate | 0.88 | 0.88 / 0.95 / 1 | below 0.88 |
| First-attempt success | 0.92 | 0.92 / 0.97 / 1 | below 0.92 |
| Cost per delivered parcel | 52 | 42 / 52 / 60 | above 52 |
| Revenue per parcel | 48 | 48 / 58 / 65 | below 48 |
| Zero-tailpipe share | 0.97 | 0.97 / 1 | no rule (see known issues) |
| Van stops per route-hour | 10 | 10 / 18 / 20 | below 10 |

**Trend.** Time series of on-time rate (line, left axis) and parcels planned (bars,
right axis) per day.

**Story cards.** Fixed periods, independent of the controls. Cards 1 and 3 compare two
Fridays with the filter `iso_weekday = 5`.

| Card | Chart | Period and filter |
|---|---|---|
| Black Friday overloaded Västerort | On-time rate by day | 21 to 28 Nov 2025, `zone_code` = STO-04, Fridays |
| Partner vans in peak week | Zero-tailpipe share by ISO week | 3 Nov to 21 Dec 2025 |
| Heavy snow on 2 January | On-time rate by day | 2 to 9 Jan 2026, Fridays |
| Returns follow deliveries | Return rate by month | All |

## Page 2: Zones and capacity

Canvas 1440 x 1520 (taller than page 1, so the zone table shows all 13 zones and the
weather table all 6 rows without paging). Same theme as page 1.

**Data sources.** All three use owner's credentials; the rate fields are the same sum
divided by sum formulas as on page 1.

| Source | Table | Grain | Extra settings |
|---|---|---|---|
| `nordlane rpt_zone_map` | `rpt_zone_map` | period and zone | `zone_boundary` type Geospatial; `period_name` shown as **Period**, `period_sort` aggregation None; Early share and Late share divide `early_first_attempts` and `late_first_attempts` by `windowed_first_attempts`; Stops per evening van tour = `SUM(evening_van_stops) / SUM(evening_van_tours)` |
| `nordlane rpt_overload_curve` | `rpt_overload_curve` | 5-stop bucket | `stops_per_tour_from` aggregation None; `zone_days` shown as **Zone-days** |
| `nordlane rpt_weather_effect` | `rpt_weather_effect` | darkness and weather class | `weather_severity` aggregation None; **Evening** = `CASE WHEN is_dark_evening THEN "Dark" ELSE "Light" END`; `on_time_rate_vs_dry` shown as **vs dry days** with aggregation Average (one row per group, so the average is the value) |

**Period control.** Drop-down on `period_name`, single select, default **Whole
period**, sorted by `period_sort`. It filters the maps and the zone table only. With no
selection Data Studio would add up all periods (whole period, months, normal weekdays,
story days); the Operating days column shows this at once, because it must read 131 for
the whole period and 1 for a story day.

**Maps.** Three filled maps, one per measure, side by side (small multiples): Location
`zone_code`, Geospatial field `zone_boundary`, tooltip Zone, border `#9AA8BF`, opacity
70%, default viewport set to the 13 zones.

| Map | Colour scale |
|---|---|
| On-time rate | min `#F29350`, max `#6EA4F2` |
| Early share | min `#2A4470`, max `#F29350` |
| Late share | min `#2A4470`, max `#F29350` |

Each map scales its colours to the period shown (the legend gives the range), so orange
means "worst zone in this period", not a fixed limit. The same colour can mean 77% on
one period and 30% on another.

**Zone table.** Zone, operating days, parcels planned (bar), on-time rate (2 decimals,
orange text below 0.88), early and late share (1 decimal, heatmap), cost per delivered
parcel, zero-tailpipe share, stops per evening van tour. Sorted by on-time rate,
weakest zone first. Early and late have no normal range in the metric catalogue, so
they get a heatmap (more or less) and no limit colour.

**Overload curve.** Combo chart: on-time rate per bucket of stops per evening van tour
(line, left axis 0.4 to 1, reference line 0.88) and the zone-days in each bucket (bars,
right axis). It always shows the whole data window. The axis is categorical: buckets
without zone-days (105 to 140) are left out.

**Weather effect.** Table by evening (dark or light) and weather, sorted by darkness
and severity; on-time rate orange below 0.88. Days are split by darkness first, because
snow only falls in the dark season (see `rpt_weather_effect`). No heatmap: heavy snow
rests on 2 days and snow on 5, and a strong colour would make these small samples look
more certain than they are.

### Why the maps read a period table

A filled map draws one polygon per row, and Data Studio limits the vertices it draws
(100,000 or 1,000,000, a setting on the chart). Reading the daily table would repeat
every zone boundary once per day: about 440,000 vertices for the whole period, so with
the lower limit only 5 zones appeared, and with the higher limit the map was slow and
would break as the data grows. A blend of the daily KPIs with the zone shapes was not
possible, because a blend cannot carry a geospatial field.

`rpt_zone_map` therefore sums the daily KPIs per zone for a fixed list of named
periods (whole period, normal weekdays, each month, the story days) and joins the
simplified boundaries once per row: 13 rows per period, whatever the length of the
data. The price is that the maps offer named periods, not free date ranges.

## Checking the numbers

`checks/check_tiles.sql` and `checks/check_stories.sql` compute the same values
directly in BigQuery. Run them in the BigQuery console of the project, or:

```powershell
Get-Content -Raw bi/data-studio/checks/check_tiles.sql | bq query --project_id=nordlane-data --location=EU --nouse_legacy_sql
```

Results when the page was built (tiles in percent, kr or stops per hour):

| Setting | On-time | First attempt | Cost | Revenue | Zero-tailpipe | Van stops/h |
|---|---|---|---|---|---|---|
| Whole period, all zones | 87.97 | 95.93 | 48.61 | 52.48 | 97.22 | 13.44 |
| Sep to Oct 2025 | 90.40 | 95.98 | 50.01 | 52.50 | 100.00 | 13.50 |
| January 2026 | 86.55 | 95.61 | 51.41 | 52.44 | 100.00 | 12.07 |
| Whole period, Västerort | 91.02 | 95.92 | 42.49 | 52.44 | 94.86 | 14.71 |

Story cards: Västerort on-time 96.56% (21 Nov) and 43.00% (28 Nov); zero-tailpipe 86.86%
in W48 after 99.8% in W45 to W47; network on-time 60.21% (2 Jan) and 91.24% (9 Jan);
return rate 11.0 to 11.1% per month from September to December. The report showed the
same values in every setting, apart from rounding.

The September to October on-time rate (90.40%) is lower than the KPI gate's 90.6%
because the gate counts weekdays only and the report all operating days.

### Page 2

`checks/check_zones.sql` (zone table for the whole period, Black Friday and heavy snow)
and `checks/check_capacity.sql` (weather table and overload curve) compute the values
from the daily rows of `rpt_daily_zone_kpi`, not from the page 2 tables, so they also
check that those tables sum correctly. Results when the page was built:

| Check | Result |
|---|---|
| Whole period | 13 zones, 131 operating days each; on-time from 77.52% (Huddinge) to 94.08% (Enskede-Årsta-Vantör) |
| Early and late | inner city early (Norra innerstaden 13.6% early, 3.5% late), far suburbs late (Huddinge 22.3%, Nacka 18.1%, Lidingö 17.6% late) |
| Black Friday | Västerort 43.00% on-time, 57.0% late, 149.4 stops per evening van tour |
| Heavy snow | Nacka 29.25%, Huddinge 30.81%, Lidingö 39.27% on-time; Norra innerstaden 92.27%, Kungsholmen 89.69% |
| Weather, dark evenings vs dry | rain -3.5, snow -12.2, heavy snow -26.4 points |
| Overload curve | 87% to 90% from 55 to 80 stops per tour (most zone-days), 83% to 86% from 85 to 95, 43.00% at 145 (one zone-day) |

The report showed the same values, apart from rounding.

## Known issues

- January's return rate (7.1%) is incomplete, not low: returns of parcels delivered
  late in January fall after the end of the data (31 January). The card says so.
- A conditional format on the zero-tailpipe bullet chart made the tile fail for
  viewers of the shared link ("trouble fetching your data", error ID 6c83016d), while
  the same rule worked in the editor and on the other tiles. The rule is removed; the
  tile shows no warning colour.
- Bullet charts draw from zero, so their axis cannot start at the low end of the range;
  the normal band is a narrow strip at the right.
- Data Studio has no fields for exact position or size; the layout follows the grid
  and the align and distribute commands.
- A filled map cannot read a blended data source with a geospatial field, and its
  vertex limit rules out daily rows; see "Why the maps read a period table".
