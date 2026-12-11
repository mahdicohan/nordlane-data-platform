import copy
from datetime import date
from pathlib import Path

import pytest
import yaml

from nordlane.checks import evaluate, kpi_parameters, normal_days, story_parameters
from nordlane.profile import load_profile

ROOT = Path(__file__).resolve().parents[2]
CONFIG = ROOT / "config" / "company_profile.yaml"


@pytest.fixture(scope="module")
def profile() -> dict:
    return yaml.safe_load(CONFIG.read_text(encoding="utf-8"))


def test_end_date_shortens_the_window():
    profile = load_profile(CONFIG, date(2025, 9, 14))
    assert profile["generator"]["end_date"] == "2025-09-14"


@pytest.mark.parametrize("end_date", [date(2025, 8, 31), date(2026, 2, 1)])
def test_end_date_cannot_leave_the_profile_window(end_date):
    with pytest.raises(ValueError, match="outside the profile window"):
        load_profile(CONFIG, end_date)


def test_normal_days_are_clipped_to_the_window(profile):
    assert normal_days(profile) == (date(2025, 9, 1), date(2025, 10, 31))
    short = copy.deepcopy(profile)
    short["generator"]["end_date"] = "2025-09-14"
    assert normal_days(short) == (date(2025, 9, 1), date(2025, 9, 14))


def test_no_normal_days_when_the_window_starts_later(profile):
    late = copy.deepcopy(profile)
    late["generator"]["start_date"] = "2025-11-01"
    assert normal_days(late) is None


def test_kpi_costs_come_from_the_profile(profile):
    params = kpi_parameters(profile, (date(2025, 9, 1), date(2025, 10, 31)))
    assert params["vehicle_types"] == ["electric_van", "cargo_bike"]
    assert params["vehicle_fixed"] == [450, 150]
    assert params["handling_cost_per_parcel"] == 15
    assert (params["day_paid_hours"], params["evening_paid_hours"]) == (8, 6)


def test_stories_outside_a_short_window_are_skipped(profile):
    _, skipped = story_parameters(profile)
    assert skipped == set()
    short = copy.deepcopy(profile)
    short["generator"]["end_date"] = "2025-11-29"   # Black Friday week runs to 30 November
    _, skipped = story_parameters(short)
    assert skipped == {"peak_week_zero_tailpipe", "heavy_snow_on_time", "january_returns_peak_ratio"}


def test_evaluate_flags_values_outside_the_limits():
    limits = {"a": {"min": 0.88, "max": 0.95}, "b": {"max": 0.6}, "c": {"min": 1.3}}
    results = evaluate({"a": 0.90, "b": 0.43, "c": 1.1}, limits)
    assert [(name, passed) for name, _, _, passed in results] == [("a", True), ("b", True), ("c", False)]


def test_evaluate_fails_a_missing_value_unless_skipped():
    limits = {"a": {"min": 0.88, "max": 0.95}}
    assert evaluate({}, limits)[0][3] is False
    assert evaluate({}, limits, skipped={"a"})[0][3] is True
