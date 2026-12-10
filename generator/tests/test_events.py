import copy
from datetime import date
from pathlib import Path

import pytest
import yaml

from nordlane.events import event_parameters, month_ranges, return_rates

ROOT = Path(__file__).resolve().parents[2]
CONFIG = ROOT / "config" / "company_profile.yaml"


@pytest.fixture(scope="module")
def profile() -> dict:
    return yaml.safe_load(CONFIG.read_text(encoding="utf-8"))


def test_event_parameters_come_from_the_profile(profile):
    params = event_parameters(profile)
    assert params["as_of_date"] == date(2026, 2, 1)
    assert params["gift_segment"] == "fashion"
    assert params["gift_clock_starts"] == date(2025, 12, 26)
    assert (params["pickup_from"], params["pickup_to"]) == ("17:00", "22:00")
    assert (params["dropoff_from"], params["dropoff_to"]) == ("09:00", "16:00")
    assert params["home_pickup_share"] == 0.40
    assert params["locker_hold_days"] == 7


def test_rush_parcels_are_out_after_they_are_sorted(profile):
    broken = copy.deepcopy(profile)
    broken["events"]["rush_minutes_after_booking"]["out_for_delivery"] = 8
    with pytest.raises(ValueError, match="rush minutes"):
        event_parameters(broken)


def test_duplicates_must_arrive_within_an_hour(profile):
    broken = copy.deepcopy(profile)
    broken["events"]["noise"]["duplicate_delay_seconds"]["max"] = 7200
    with pytest.raises(ValueError, match="within an hour"):
        event_parameters(broken)


def test_gift_return_clock_starts_after_the_gift_deliveries(profile):
    broken = copy.deepcopy(profile)
    broken["returns"]["christmas_gifts"]["return_clock_starts"] = "2025-12-20"
    with pytest.raises(ValueError, match="gift return clock"):
        event_parameters(broken)


def test_return_rates_cover_every_segment(profile):
    rates = dict(return_rates(profile))
    assert rates == {"ecommerce": 0.08, "fashion": 0.25, "pharmacy": 0.01, "groceries": 0.00}


def test_january_story_segment_must_exist(profile):
    broken = copy.deepcopy(profile)
    broken["stories"]["january_returns"]["segment"] = "furniture"
    with pytest.raises(ValueError, match="not a retailer segment"):
        return_rates(broken)


def test_month_ranges_cover_whole_months_across_the_year_end():
    assert month_ranges(date(2025, 11, 15), date(2026, 1, 31)) == [
        (date(2025, 11, 1), date(2025, 12, 1)),
        (date(2025, 12, 1), date(2026, 1, 1)),
        (date(2026, 1, 1), date(2026, 2, 1)),
    ]


def test_month_ranges_of_one_day():
    assert month_ranges(date(2025, 9, 1), date(2025, 9, 1)) == [(date(2025, 9, 1), date(2025, 10, 1))]
