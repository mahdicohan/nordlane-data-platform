"""Seeds for the dbt project, written from the company profile and the weather file.

The warehouse computes costs, checks KPIs and classifies the weather with the same
numbers and rules as the generator. The seeds are written to warehouse/dbt/seeds as CSV
and committed; a test fails when the committed files no longer match their sources, so
the profile and geo/derived/weather_daily.csv stay the single sources.
"""

import argparse
import csv
import io
from datetime import date
from pathlib import Path

from nordlane.checks import normal_days
from nordlane.operations import day_conditions
from nordlane.profile import add_profile_arguments, load_profile


def weather_rows(weather_csv: Path, profile: dict) -> list[dict]:
    """One row per day of the weather file. The class and the dark-evening flag come from
    day_conditions, the function the operations simulation uses, so the warehouse groups
    days exactly as the simulation treated them. Measured values are copied as written."""
    conditions = {day: (weather, dark) for day, weather, _, _, dark in day_conditions(weather_csv, profile)}
    rows = []
    with weather_csv.open(encoding="utf-8", newline="") as f:
        for row in csv.DictReader(f):
            weather, dark = conditions[date.fromisoformat(row["date"])]
            rows.append(
                {
                    "weather_date": row["date"],
                    "weather_class": weather,
                    "temperature_mean_c": row["temperature_mean_c"],
                    "precipitation_mm": row["precipitation_mm"],
                    "rain_mm": row["rain_mm"],
                    "snowfall_cm": row["snowfall_cm"],
                    "wind_speed_max_kmh": row["wind_speed_max_kmh"],
                    "sunset_local": row["sunset"][11:16],
                    "is_dark_evening": str(dark).lower(),
                }
            )
    return rows


# Short names of the stories that happen on one day, for dashboard labels.
STORY_DAY_LABELS = {"black_friday_zone_overload": "Black Friday", "heavy_snow": "Heavy snow"}


def story_days(profile: dict) -> list[dict]:
    """The one-day stories of the profile with their dates, so dashboards can offer
    them as periods without repeating the dates."""
    return [
        {"story_code": code, "story_label": label, "story_date": profile["stories"][code]["date"]}
        for code, label in STORY_DAY_LABELS.items()
    ]


def seed_tables(profile: dict, weather_csv: Path) -> dict[str, list[dict]]:
    fleet, couriers, costs = profile["fleet"], profile["couriers"], profile["costs"]
    period = normal_days(profile)
    return {
        "cost_parameter": [
            {"parameter": "courier_cost_per_paid_hour_sek", "value": couriers["cost_per_paid_hour"]},
            {"parameter": "day_shift_paid_hours", "value": couriers["shifts"]["day"]["paid_hours"]},
            {"parameter": "evening_shift_paid_hours", "value": couriers["shifts"]["evening"]["paid_hours"]},
            {
                "parameter": "handling_cost_per_parcel_sek",
                "value": costs["hub_cost_per_parcel"] + costs["overhead_per_parcel"],
            },
            {"parameter": "partner_price_per_parcel_sek", "value": fleet["partner_van"]["price_per_parcel"]},
        ],
        "vehicle_cost": [
            {
                "vehicle_type_code": code,
                "fixed_cost_per_day_sek": spec["fixed_cost_per_day"],
                "cost_per_km_sek": spec["cost_per_km"],
            }
            for code, spec in fleet.items()
            if spec["own_fleet"]
        ],
        "kpi_sanity_range": [
            {"kpi": name, "min_value": limits["min"], "max_value": limits["max"]}
            for name, limits in profile["kpi_sanity_ranges"].items()
        ],
        "kpi_normal_period": [
            {"from_date": period[0].isoformat(), "to_date": period[1].isoformat()},
        ]
        if period
        else [],
        "weather_day": weather_rows(weather_csv, profile),
        "story_day": story_days(profile),
    }


def to_csv(rows: list[dict]) -> str:
    out = io.StringIO()
    writer = csv.DictWriter(out, fieldnames=list(rows[0]), lineterminator="\n")
    writer.writeheader()
    writer.writerows(rows)
    return out.getvalue()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    add_profile_arguments(parser)
    parser.add_argument("--weather", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    for name, rows in seed_tables(load_profile(args.config, args.end_date), args.weather).items():
        (args.out / f"{name}.csv").write_text(to_csv(rows), encoding="utf-8", newline="\n")
        print(f"{name}: {len(rows)} rows")


if __name__ == "__main__":
    main()
