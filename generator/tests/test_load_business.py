from pathlib import Path

import pytest
import yaml

from nordlane.load_business import service_rows, vehicle_type_rows

CONFIG = Path(__file__).resolve().parents[2] / "config" / "company_profile.yaml"


@pytest.fixture(scope="module")
def profile() -> dict:
    return yaml.safe_load(CONFIG.read_text(encoding="utf-8"))


def test_services_include_returns_with_their_own_flag(profile):
    rows = {row[0]: row for row in service_rows(profile)}
    assert set(rows) == set(profile["services"]["outbound"]) | {"return_home_pickup", "return_locker_dropoff"}
    assert rows["return_home_pickup"][4] is True
    assert rows["evening_home"][4] is False


def test_only_cold_chain_requires_cold_chain(profile):
    assert [row[0] for row in service_rows(profile) if row[3]] == ["cold_chain"]


def test_services_without_window_have_null_window(profile):
    rows = {row[0]: row for row in service_rows(profile)}
    assert rows["locker"][2] is None
    assert rows["evening_home"][2] == 3


def test_outbound_shares_add_up_to_one(profile):
    assert sum(s["share"] for s in profile["services"]["outbound"].values()) == pytest.approx(1.0)
    assert sum(s["share"] for s in profile["returns"]["services"].values()) == pytest.approx(1.0)


def test_partner_vans_are_not_own_fleet(profile):
    rows = {row[0]: row for row in vehicle_type_rows(profile)}
    assert rows["partner_van"][2] is False
    assert rows["electric_van"][2] is True
