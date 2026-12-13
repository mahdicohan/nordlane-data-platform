from pathlib import Path

import yaml

from nordlane.dbt_seeds import seed_tables, to_csv

ROOT = Path(__file__).resolve().parents[2]
SEEDS = ROOT / "warehouse" / "dbt" / "seeds"
PROFILE = yaml.safe_load((ROOT / "config" / "company_profile.yaml").read_text(encoding="utf-8"))


def test_committed_seeds_match_the_company_profile():
    # If this fails, run: task dbt:seeds
    for name, rows in seed_tables(PROFILE).items():
        assert (SEEDS / f"{name}.csv").read_text(encoding="utf-8") == to_csv(rows), name


def test_costs_cover_the_own_fleet_only():
    tables = seed_tables(PROFILE)
    assert [r["vehicle_type_code"] for r in tables["vehicle_cost"]] == ["electric_van", "cargo_bike"]
    costs = {r["parameter"]: r["value"] for r in tables["cost_parameter"]}
    assert costs["handling_cost_per_parcel_sek"] == 15
