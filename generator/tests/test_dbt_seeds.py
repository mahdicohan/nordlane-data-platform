from pathlib import Path

import yaml

from nordlane.dbt_seeds import seed_tables, to_csv

ROOT = Path(__file__).resolve().parents[2]
SEEDS = ROOT / "warehouse" / "dbt" / "seeds"
PROFILE = yaml.safe_load((ROOT / "config" / "company_profile.yaml").read_text(encoding="utf-8"))
WEATHER = ROOT / "geo" / "derived" / "weather_daily.csv"


def test_committed_seeds_match_the_company_profile():
    # If this fails, run: task dbt:seeds
    for name, rows in seed_tables(PROFILE, WEATHER).items():
        assert (SEEDS / f"{name}.csv").read_text(encoding="utf-8") == to_csv(rows), name


def test_costs_cover_the_own_fleet_only():
    tables = seed_tables(PROFILE, WEATHER)
    assert [r["vehicle_type_code"] for r in tables["vehicle_cost"]] == ["electric_van", "cargo_bike"]
    costs = {r["parameter"]: r["value"] for r in tables["cost_parameter"]}
    assert costs["handling_cost_per_parcel_sek"] == 15


def test_weather_classes_match_the_simulation():
    rows = {r["weather_date"]: r for r in seed_tables(PROFILE, WEATHER)["weather_day"]}
    assert len(rows) == 153
    # The snow story day: 6.2 cm of snow, above the heavy-snow threshold of 5 cm.
    assert rows["2026-01-02"]["weather_class"] == "heavy_snow"
    # Sunset before the evening wave from late October, so mid-December evenings are dark.
    assert rows["2025-12-15"]["is_dark_evening"] == "true"
    assert rows["2025-09-01"]["is_dark_evening"] == "false"


def test_story_days_come_from_the_profile():
    rows = {r["story_code"]: r for r in seed_tables(PROFILE, WEATHER)["story_day"]}
    assert rows["black_friday_zone_overload"]["story_date"] == "2025-11-28"
    assert rows["heavy_snow"]["story_date"] == "2026-01-02"
