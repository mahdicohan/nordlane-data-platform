# Data Studio report

The online dashboard, on BigQuery: **[Nordlane Parcel Operations](https://datastudio.google.com/reporting/75b4290e-3168-48f9-b067-e68f40d6fecc)**

Data Studio (formerly Looker Studio) is Google's free reporting tool. A report is kept
in a Google account, not in files, so this page records how it is built: the data
sources, the calculated fields and the settings of each page, so the report can be
rebuilt and its numbers checked. All logic lives in the dbt reporting layer
(`nordlane_reporting`); the report only sums and divides.

![Operations overview](../../docs/images/005-data-studio-overview-page-1.png)

| Page | Status |
|---|---|
| Operations overview | Built and checked |
| Zones and capacity | Planned |
| Engine comparison | Planned |
| Definitions | Planned |

## Data source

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
