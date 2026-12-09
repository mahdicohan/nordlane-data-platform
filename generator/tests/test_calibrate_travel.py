import random

import pytest

from nordlane.calibrate_travel import haversine_km, weighted_sample

HUB_S = (18.0050, 59.2930)
HUB_N = (17.9100, 59.4160)


def test_haversine_same_point_is_zero():
    assert haversine_km(*HUB_S, *HUB_S) == 0


def test_haversine_one_degree_of_latitude():
    # Mean earth radius 6371.0088 km: one degree along a meridian is 111.195 km.
    assert haversine_km(18.0, 59.0, 18.0, 60.0) == pytest.approx(111.195, abs=0.001)


def test_haversine_between_hubs_is_symmetric():
    there = haversine_km(*HUB_S, *HUB_N)
    assert there == pytest.approx(haversine_km(*HUB_N, *HUB_S))
    assert there == pytest.approx(14.7, rel=0.01)


def cells(populations: list[float]) -> list[tuple]:
    return [(f"cell{i}", 18.0, 59.3, p) for i, p in enumerate(populations)]


def test_sample_is_reproducible_with_the_same_seed():
    population = cells([float(p) for p in range(1, 51)])
    first = weighted_sample(population, 10, random.Random(42))
    second = weighted_sample(population, 10, random.Random(42))
    assert first == second
    assert len({c[0] for c in first}) == 10


def test_sample_larger_than_population_returns_every_cell_once():
    population = cells([5.0, 1.0, 2.0])
    assert sorted(weighted_sample(population, 20, random.Random(1))) == sorted(population)


def test_single_draw_follows_population_weights():
    # One cell with 1000 residents and 99 with 1: it should be drawn first 1000/1099 of the time.
    population = cells([1000.0] + [1.0] * 99)
    rng = random.Random(7)
    hits = sum(weighted_sample(population, 1, rng)[0][0] == "cell0" for _ in range(2000))
    assert hits / 2000 == pytest.approx(1000 / 1099, abs=0.03)


def test_cell_without_residents_fails():
    with pytest.raises(ValueError, match="positive population"):
        weighted_sample(cells([3.0, 0.0]), 1, random.Random(1))
