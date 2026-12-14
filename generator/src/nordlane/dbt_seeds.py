"""Seeds for the dbt project, written from the company profile.

The warehouse computes costs and checks KPIs with the same numbers as the generator.
They are written to warehouse/dbt/seeds as CSV and committed; a test fails when the
committed files no longer match the profile, so the profile stays the single source.
"""

import argparse
import csv
import io
from pathlib import Path

from nordlane.checks import normal_days
from nordlane.profile import add_profile_arguments, load_profile


def seed_tables(profile: dict) -> dict[str, list[dict]]:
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
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    for name, rows in seed_tables(load_profile(args.config, args.end_date)).items():
        (args.out / f"{name}.csv").write_text(to_csv(rows), encoding="utf-8", newline="\n")
        print(f"{name}: {len(rows)} rows")


if __name__ == "__main__":
    main()
