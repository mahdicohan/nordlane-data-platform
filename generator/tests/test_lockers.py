import itertools
import random
import statistics

import pytest

from nordlane.calibrate_travel import haversine_km
from nordlane.lockers import (
    compartment_counts,
    effective_area_km2,
    largest_remainder,
    select_sites,
    select_sites_relaxing,
    zone_spacing_m,
)

METRES_PER_DEGREE_LAT = 111_195


def column_of_sites(n: int, step_m: float, weight: float = 1.0, lon: float = 18.0) -> list[dict]:
    """Sites on a north-south line, step_m apart."""
    return [{"lat": 59.3 + i * step_m / METRES_PER_DEGREE_LAT, "lon": lon, "weight": weight, "id": i}
            for i in range(n)]


def distance_m(a: dict, b: dict) -> float:
    return haversine_km(a["lon"], a["lat"], b["lon"], b["lat"]) * 1000


def test_largest_remainder_keeps_the_total_and_the_proportions():
    counts = largest_remainder({"STO-01": 155_286, "STO-13": 48_336, "STO-04": 254_678}, 100)
    assert sum(counts.values()) == 100
    assert counts == {"STO-01": 34, "STO-13": 10, "STO-04": 56}


def test_largest_remainder_gives_leftovers_in_a_stable_order():
    assert largest_remainder({"a": 1, "b": 1, "c": 1}, 10) == {"a": 4, "b": 3, "c": 3}


def test_effective_area_equals_plain_area_at_equal_density():
    assert effective_area_km2([(100.0, 0.1)] * 50) == pytest.approx(5.0)


def test_sparsely_populated_cells_barely_add_area():
    # 50 dense cells plus 200 park cells with 2 residents each: 25 km2 of cells, but
    # 15,400^2 / (50 x 300^2 / 0.1 + 200 x 2^2 / 0.1) = 5.27 km2 where people live.
    dense, park = [(300.0, 0.1)] * 50, [(2.0, 0.1)] * 200
    assert effective_area_km2(dense + park) == pytest.approx(5.27, abs=0.01)


def test_spacing_grows_with_area_per_locker():
    # 36 km2 for 36 lockers: 1 km2 each, a square of 1,000 m; 0.45 of it is 450 m.
    assert zone_spacing_m(36.0, 36, 0.45, 150) == pytest.approx(450)
    assert zone_spacing_m(4.0, 36, 0.45, 150) == 150  # dense zone stops at the minimum


def test_selected_sites_keep_the_minimum_spacing():
    # 60 sites 100 m apart: even the worst greedy order leaves room for 12 lockers.
    chosen = select_sites(column_of_sites(60, 100), 10, 250, random.Random(3))
    assert len(chosen) == 10
    assert min(distance_m(a, b) for a, b in itertools.combinations(chosen, 2)) >= 250


def test_spacing_also_applies_to_sites_already_taken():
    taken = column_of_sites(1, 0)
    near_and_far = column_of_sites(1, 0, lon=18.001) + column_of_sites(1, 0, lon=18.02)
    chosen = select_sites(near_and_far, 1, 250, random.Random(1), taken=taken)
    assert chosen[0]["lon"] == 18.02  # 18.001 is only about 57 m from the taken site


def test_too_few_sites_for_the_spacing_fails():
    with pytest.raises(ValueError, match="of 5 sites fit with 250 m spacing"):
        select_sites(column_of_sites(5, 200), 5, 250, random.Random(1))


def test_allow_fewer_returns_the_sites_that_fit():
    chosen = select_sites(column_of_sites(5, 200), 5, 250, random.Random(1), allow_fewer=True)
    assert 2 <= len(chosen) <= 3


def test_spacing_is_lowered_until_the_sites_fit():
    # 20 sites 200 m apart: 10 never fit at 400 m, but do at 200 m.
    chosen, used = select_sites_relaxing(column_of_sites(20, 200), 10, 400, 150, random.Random(2))
    assert len(chosen) == 10
    assert 150 <= used < 400
    assert min(distance_m(a, b) for a, b in itertools.combinations(chosen, 2)) >= used


def test_spacing_is_not_lowered_below_the_minimum():
    with pytest.raises(ValueError, match="with 150 m spacing"):
        select_sites_relaxing(column_of_sites(5, 100), 5, 400, 150, random.Random(2))


def test_sites_with_more_residents_are_preferred():
    heavy = column_of_sites(1, 0, weight=1000.0)
    light = column_of_sites(1, 0, weight=1.0, lon=18.05)
    rng = random.Random(11)
    hits = sum(select_sites(heavy + light, 1, 250, rng)[0]["weight"] == 1000.0 for _ in range(2000))
    assert hits / 2000 == pytest.approx(1000 / 1001, abs=0.01)


def test_compartments_average_and_steps():
    sizes = compartment_counts(5000, 60, 0.3, random.Random(5))
    assert statistics.mean(sizes) == pytest.approx(60, abs=1.5)
    assert all(size % 5 == 0 and 10 <= size <= 500 for size in sizes)
