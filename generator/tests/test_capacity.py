from pathlib import Path

import pytest
import yaml

from nordlane.capacity import plan_wave
from nordlane.fleet import couriers_on_duty, courier_rows, vehicle_rows
from nordlane.load_reference import zone_area_rows
from nordlane.lockers import largest_remainder

CONFIG = Path(__file__).resolve().parents[2] / "config" / "company_profile.yaml"


@pytest.fixture(scope="module")
def profile() -> dict:
    return yaml.safe_load(CONFIG.read_text(encoding="utf-8"))


@pytest.fixture(scope="module")
def zones(profile) -> tuple[dict[str, int], dict[str, str]]:
    """Official residents and home hub per zone."""
    residents: dict[str, int] = {}
    hubs: dict[str, str] = {}
    for _, _, zone, _, _, hub, population in zone_area_rows(profile["service_area"]):
        residents[zone] = residents.get(zone, 0) + population
        hubs[zone] = hub
    return residents, hubs


def evening(profile, zones, total: int, **rules):
    residents, hubs = zones
    parcels = largest_remainder(residents, total)
    plan, partners = plan_wave("evening", parcels, hubs, profile["fleet"], couriers_on_duty(profile),
                               profile["fleet"]["partner_van"]["max_per_day"], **rules)
    return parcels, plan, partners


def test_parcels_are_never_lost(profile, zones):
    for total in (9_000, 14_500, 25_100, 40_000):
        parcels, plan, _ = evening(profile, zones, total)
        assert sum(t.parcels for t in plan) == total
        for zone, n in parcels.items():
            assert sum(t.parcels for t in plan if t.zone_code == zone) == n


def test_a_normal_monday_needs_no_partner_vans(profile, zones):
    # About 70% of a normal October Monday (20,700 parcels) is delivered in the evening.
    _, plan, partners = evening(profile, zones, 14_500)
    assert partners == 0
    assert all(t.parcels <= t.tours * profile["fleet"][t.vehicle_type]["max_parcels_per_tour"]["evening"]
               for t in plan)


def test_black_friday_uses_overtime_and_partner_vans(profile, zones):
    _, plan, partners = evening(profile, zones, 25_100)
    assert 0 < partners <= profile["fleet"]["partner_van"]["max_per_day"]
    assert sum(t.tours for t in plan if t.vehicle_type == "partner_van") == partners


def test_cargo_bikes_only_in_the_inner_city(profile, zones):
    _, plan, _ = evening(profile, zones, 14_500)
    assert {t.zone_code for t in plan if t.vehicle_type == "cargo_bike"} <= set(profile["fleet"]["cargo_bike"]["zones"])


def test_capped_zone_without_partners_gets_overloaded_routes(profile, zones):
    _, plan, _ = evening(profile, zones, 25_100, own_tour_caps={"STO-04": 20}, no_partner_zones={"STO-04"})
    sto04 = [t for t in plan if t.zone_code == "STO-04"]
    assert {t.vehicle_type for t in sto04} == {"electric_van"}
    van = sto04[0]
    assert van.tours == 20
    assert van.parcels / van.tours > profile["fleet"]["electric_van"]["max_parcels_per_tour"]["evening"]


def test_partner_limit_is_respected(profile, zones):
    residents, hubs = zones
    plan, partners = plan_wave("evening", largest_remainder(residents, 30_000), hubs, profile["fleet"],
                               couriers_on_duty(profile), 5)
    assert partners == 5


def test_fleet_matches_the_profile(profile):
    vehicles = vehicle_rows(profile)
    assert len(vehicles) == sum(v["count"] for v in profile["fleet"].values() if v["own_fleet"])
    assert len({v[0] for v in vehicles}) == len(vehicles)


def test_couriers_match_the_profile(profile):
    couriers = courier_rows(profile)
    config = profile["couriers"]
    assert len(couriers) == config["employed_headcount"]
    assert [c[0] for c in couriers] == [f"CR-{n:04d}" for n in range(1, len(couriers) + 1)]
    part_time = sum(c[2] == "part_time" for c in couriers) / len(couriers)
    assert part_time == pytest.approx(config["part_time_share"], abs=0.01)
