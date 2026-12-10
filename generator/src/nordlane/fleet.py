"""Couriers and vehicles from config/company_profile.yaml.

Couriers are pseudonymised: a code, home hub, contract type and hiring date.
"""

import random
from datetime import date, timedelta

from nordlane.lockers import largest_remainder

CODE_PREFIX = {"electric_van": "EV", "cargo_bike": "CB"}


def vehicle_rows(profile: dict) -> list[tuple[str, str, str, date]]:
    """(vehicle code, vehicle type, home hub, in service from) for the own fleet."""
    rng = random.Random(f"{profile['generator']['seed']}:vehicles")
    first_day = date(profile["company"]["founded"], 6, 1)
    last_day = date.fromisoformat(profile["generator"]["start_date"]) - timedelta(days=1)
    rows = []
    for vehicle_type, v in profile["fleet"].items():
        if not v["own_fleet"]:
            continue
        number = 0
        for hub, count in v["home_hubs"].items():
            for _ in range(count):
                number += 1
                start = first_day + timedelta(days=rng.randrange((last_day - first_day).days + 1))
                rows.append((f"{CODE_PREFIX[vehicle_type]}-{number:03d}", vehicle_type, hub, start))
        if number != v["count"]:
            raise ValueError(f"{vehicle_type}: home_hubs add up to {number}, count is {v['count']}")
    return rows


def courier_rows(profile: dict) -> list[tuple[str, str, str, date]]:
    """(courier code, home hub, contract type, hired on). Couriers belong to a hub in
    proportion to its vehicles; part-time couriers work evenings, full-time days."""
    rng = random.Random(f"{profile['generator']['seed']}:couriers")
    config = profile["couriers"]
    vehicles_per_hub: dict[str, int] = {}
    for v in profile["fleet"].values():
        if v["own_fleet"]:
            for hub, count in v["home_hubs"].items():
                vehicles_per_hub[hub] = vehicles_per_hub.get(hub, 0) + count
    per_hub = largest_remainder(vehicles_per_hub, config["employed_headcount"])
    first_day = date(profile["company"]["founded"], 6, 1)
    last_day = date.fromisoformat(profile["generator"]["start_date"]) - timedelta(days=14)

    rows = []
    for hub in sorted(per_hub):
        part_time = round(per_hub[hub] * config["part_time_share"])
        contracts = ["part_time"] * part_time + ["full_time"] * (per_hub[hub] - part_time)
        for contract in contracts:
            hired = first_day + timedelta(days=rng.randrange((last_day - first_day).days + 1))
            rows.append((hub, contract, hired))
    # Codes follow hiring order, as an HR system would number them.
    rows.sort(key=lambda r: (r[2], r[0], r[1]))
    return [(f"CR-{n:04d}", hub, contract, hired) for n, (hub, contract, hired) in enumerate(rows, start=1)]


def couriers_on_duty(profile: dict) -> dict[tuple[str, str], int]:
    """Expected couriers working per (hub, wave): contracted couriers x availability."""
    wave_of = {"full_time": "day", "part_time": "evening"}
    counts: dict[tuple[str, str], int] = {}
    for _, hub, contract, _ in courier_rows(profile):
        key = (hub, wave_of[contract])
        counts[key] = counts.get(key, 0) + 1
    return {key: round(n * profile["couriers"]["availability"]) for key, n in counts.items()}
