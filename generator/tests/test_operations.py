from datetime import date
from pathlib import Path

import pytest
import yaml

from nordlane.operations import (
    day_conditions,
    delivery_parameters,
    failure_reasons,
    operating_days,
    story_rules,
    weather_class,
)

ROOT = Path(__file__).resolve().parents[2]
CONFIG = ROOT / "config" / "company_profile.yaml"
WEATHER = ROOT / "geo" / "derived" / "weather_daily.csv"


@pytest.fixture(scope="module")
def profile() -> dict:
    return yaml.safe_load(CONFIG.read_text(encoding="utf-8"))


THRESHOLDS = {"rain_mm": 2.0, "snow_cm": 0.5, "heavy_snow_cm": 5.0}


@pytest.mark.parametrize(
    ("rain", "snow", "expected"),
    [
        (0.0, 0.0, "dry"),
        (1.9, 0.0, "dry"),
        (2.0, 0.0, "rain"),
        (0.3, 0.5, "snow"),
        (0.3, 6.2, "heavy_snow"),
    ],
)
def test_weather_class(rain, snow, expected):
    assert weather_class(rain, snow, THRESHOLDS) == expected


def test_real_weather_has_the_january_heavy_snow_day(profile):
    conditions = {row[0]: row for row in day_conditions(WEATHER, profile)}
    assert conditions[date(2026, 1, 2)][1] == "heavy_snow"
    assert conditions[date(2026, 1, 2)][2] == profile["delivery_model"]["weather_delay_factor"]["heavy_snow"]


def test_evenings_turn_dark_after_the_clocks_change(profile):
    conditions = {row[0]: row for row in day_conditions(WEATHER, profile)}
    assert conditions[date(2025, 9, 15)][4] is False  # sunset about 18:08
    assert conditions[date(2025, 11, 28)][4] is True  # sunset about 14:59


def test_every_window_day_has_a_condition(profile):
    days = {row[0] for row in day_conditions(WEATHER, profile)}
    first, last = (date.fromisoformat(profile["generator"][k]) for k in ("start_date", "end_date"))
    assert all(date.fromordinal(n) in days for n in range(first.toordinal(), last.toordinal() + 1))


def test_parameters_cover_every_column(profile):
    params = delivery_parameters(profile)
    assert params["apartment_median"] > params["house_median"]
    assert all(value is not None for value in params.values())


def test_failure_reasons_add_up_and_mark_returns(profile):
    reasons = {r: (share, ends) for r, share, ends in failure_reasons(profile)}
    assert sum(share for share, _ in reasons.values()) == pytest.approx(1.0)
    assert reasons["refused_by_recipient"][1] is True
    assert reasons["recipient_not_home"][1] is False


def test_operating_days_skip_closed_days():
    plan = {date(2025, 12, 23): 10, date(2025, 12, 24): 0, date(2025, 12, 25): 0, date(2025, 12, 27): 5}
    assert operating_days(plan) == [(date(2025, 12, 23), date(2025, 12, 27)), (date(2025, 12, 27), date(2025, 12, 28))]


def test_story_caps_the_zone_only_on_its_date(profile):
    story = profile["stories"]["black_friday_zone_overload"]
    caps, no_partners = story_rules(profile, date.fromisoformat(story["date"]), {"evening": 25, "day": 8})
    assert caps == {"evening": 30, "day": 10}  # +20%, rounded up
    assert no_partners == ({story["zone_code"]} if not story["partner_vans"] else set())
    assert story_rules(profile, date(2025, 11, 21), {"evening": 25}) == ({}, set())
