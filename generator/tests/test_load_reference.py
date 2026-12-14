from pathlib import Path

import pytest
import yaml

from nordlane.load_reference import zone_area_rows

CONFIG = Path(__file__).resolve().parents[2] / "config" / "company_profile.yaml"


@pytest.fixture
def service_area() -> dict:
    """Two districts of Stockholm and one other municipality, in two zones."""
    return {
        "districts": [
            {"name": "Norr", "source_name": "Norra", "population": 1000},
            {"name": "Söder", "source_name": "Södra", "population": 2000},
        ],
        "municipalities": [
            {"code": "0180", "name": "Stockholm", "population": 3000},
            {"code": "0184", "name": "Solna", "population": 500},
        ],
        "zones": {
            "definitions": [
                {"code": "STO-01", "name": "Norr", "home_hub": "HUB-N", "districts": ["Norr"]},
                {
                    "code": "STO-02",
                    "name": "Söder",
                    "home_hub": "HUB-S",
                    "districts": ["Söder"],
                    "municipalities": ["0184"],
                },
            ]
        },
    }


def test_one_row_per_member_area(service_area):
    assert zone_area_rows(service_area) == [
        ("district", "Norra", "STO-01", "Norr", 1, "HUB-N", 1000),
        ("district", "Södra", "STO-02", "Söder", 2, "HUB-S", 2000),
        ("municipality", "0184", "STO-02", "Söder", 2, "HUB-S", 500),
    ]


def test_district_without_zone_fails(service_area):
    service_area["zones"]["definitions"][1]["districts"] = []
    with pytest.raises(ValueError, match="districts not assigned"):
        zone_area_rows(service_area)


def test_municipality_without_zone_fails(service_area):
    service_area["municipalities"].append({"code": "0186", "name": "Lidingö", "population": 48336})
    with pytest.raises(ValueError, match="municipalities not assigned"):
        zone_area_rows(service_area)


def test_municipality_outside_service_area_fails(service_area):
    service_area["zones"]["definitions"][1]["municipalities"].append("0999")
    with pytest.raises(ValueError, match=r"STO-02 uses municipalities outside the service area: \['0999'\]"):
        zone_area_rows(service_area)


def test_unknown_district_fails(service_area):
    service_area["zones"]["definitions"][0]["districts"].append("Västerort")
    with pytest.raises(ValueError, match=r"STO-01 uses unknown districts: \['Västerort'\]"):
        zone_area_rows(service_area)


def test_zone_without_members_fails(service_area):
    service_area["zones"]["definitions"].append({"code": "STO-03", "name": "Tom", "home_hub": "HUB-S"})
    with pytest.raises(ValueError, match="STO-03 has no districts"):
        zone_area_rows(service_area)


def test_area_in_two_zones_fails(service_area):
    service_area["zones"]["definitions"][1]["districts"].append("Norr")
    with pytest.raises(ValueError, match="district Norra is assigned to more than one zone"):
        zone_area_rows(service_area)


def test_company_profile_zones_are_consistent():
    profile = yaml.safe_load(CONFIG.read_text(encoding="utf-8"))
    service_area = profile["service_area"]
    rows = zone_area_rows(service_area)

    zone_codes = [z["code"] for z in service_area["zones"]["definitions"]]
    assert sorted({row[2] for row in rows}) == sorted(zone_codes)
    assert {row[5] for row in rows} <= {h["code"] for h in profile["hubs"] if h["type"] == "terminal"}
    # Stockholm is counted through its districts, so its own total must not be added again.
    expected = sum(d["population"] for d in service_area["districts"])
    expected += sum(m["population"] for m in service_area["municipalities"] if m["code"] != "0180")
    assert sum(row[6] for row in rows) == expected
