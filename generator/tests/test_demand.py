from datetime import date
from pathlib import Path

import pytest
import yaml

from nordlane.demand import booking_rules, daily_parcels, service_mix, service_slots, two_parcel_order_share

CONFIG = Path(__file__).resolve().parents[2] / "config" / "company_profile.yaml"


@pytest.fixture(scope="module")
def profile() -> dict:
    return yaml.safe_load(CONFIG.read_text(encoding="utf-8"))


@pytest.fixture(scope="module")
def plan(profile) -> dict:
    return daily_parcels(profile)


def test_plan_covers_every_day_of_the_window(profile, plan):
    start = date.fromisoformat(profile["generator"]["start_date"])
    end = date.fromisoformat(profile["generator"]["end_date"])
    assert min(plan) == start and max(plan) == end
    assert len(plan) == (end - start).days + 1


def test_average_october_weekday_is_the_normal_volume(profile, plan):
    # Season factor 1.00 in October and weekday factors averaging 1.0 from Monday to Friday.
    weekdays = [n for d, n in plan.items() if d.month == 10 and d.weekday() < 5]
    assert sum(weekdays) / len(weekdays) == pytest.approx(profile["volume"]["normal_weekday_parcels"], rel=0.01)


def test_campaign_days_use_their_own_factor(plan):
    assert plan[date(2025, 11, 28)] == 36_000  # Black Friday: 18,000 x 2.0
    assert plan[date(2025, 12, 1)] == 37_800   # Cyber Monday: 18,000 x 2.1


def test_closed_days_and_ordinary_sundays_have_no_deliveries(plan):
    assert plan[date(2025, 12, 24)] == 0
    assert plan[date(2025, 10, 5)] == 0  # a Sunday


def test_extra_sunday_replaces_only_the_weekday_factor(plan):
    assert plan[date(2025, 12, 7)] == round(18_000 * 0.40 * 1.45)


def test_peak_stays_below_the_design_peak(profile, plan):
    assert max(plan.values()) < profile["volume"]["design_peak_parcels"]


def test_day_without_season_factor_fails(profile):
    broken = profile | {"volume": profile["volume"] | {"season_factor": profile["volume"]["season_factor"][1:]}}
    with pytest.raises(ValueError, match="2025-09-01 is covered by 0 season factors"):
        daily_parcels(broken)


def test_service_mix_adds_up_to_the_profile_shares(profile):
    segments = profile["retailers"]["segments"]
    overall: dict[str, float] = {}
    for segment, service, share in service_mix(profile):
        overall[service] = overall.get(service, 0) + share * segments[segment]["volume_share"]
    for service, s in profile["services"]["outbound"].items():
        assert overall[service] == pytest.approx(s["share"], abs=1e-9)


def test_cold_chain_only_for_allowed_segments(profile):
    allowed = set(profile["services"]["outbound"]["cold_chain"]["segments"])
    assert {seg for seg, svc, _ in service_mix(profile) if svc == "cold_chain"} == allowed


def test_each_segment_mix_adds_up_to_one(profile):
    totals: dict[str, float] = {}
    for segment, _, share in service_mix(profile):
        totals[segment] = totals.get(segment, 0) + share
    assert all(total == pytest.approx(1.0) for total in totals.values())


def test_two_parcel_share_gives_the_average_order_size():
    assert two_parcel_order_share(1.12) == pytest.approx(0.12)
    with pytest.raises(ValueError):
        two_parcel_order_share(2.5)


def test_slots_and_booking_rules(profile):
    assert ("evening_home", 2, "19:00", "22:00") in service_slots(profile)
    rules = booking_rules(profile)
    assert ("same_day", 0, 1.0, "07:00", "12:00") in rules
    lead_shares = [share for svc, days, share, *_ in rules if svc == "evening_home"]
    assert sum(lead_shares) == pytest.approx(1.0)
