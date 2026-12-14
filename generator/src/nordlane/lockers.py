"""Place parcel lockers at candidate sites: how many per zone, which sites, how large."""

import math
import random

from nordlane.calibrate_travel import haversine_km


def largest_remainder(weights: dict[str, float], total: int) -> dict[str, int]:
    """Split a whole number in proportion to weights; leftovers go to the largest remainders."""
    weight_sum = sum(weights.values())
    exact = {key: total * w / weight_sum for key, w in weights.items()}
    counts = {key: math.floor(value) for key, value in exact.items()}
    leftover = total - sum(counts.values())
    for key in sorted(exact, key=lambda k: exact[k] - counts[k], reverse=True)[:leftover]:
        counts[key] += 1
    return counts


def effective_area_km2(cells: list[tuple[float, float]]) -> float:
    """Area weighted by where people live, from (residents, km2) per cell.

    (sum of residents)^2 / sum(residents^2 / area): the area the zone would have if all
    residents lived at the density the average resident experiences. A park cell with a
    few residents adds almost nothing; for cells of equal density it is the plain area.
    """
    residents = sum(people for people, _ in cells)
    return residents**2 / sum(people**2 / area for people, area in cells if people > 0)


def zone_spacing_m(area_km2: float, lockers: int, factor: float, minimum_m: float) -> float:
    """Minimum distance between lockers in a zone.

    sqrt(area / lockers) is the side of the square each locker would serve if they were
    spread evenly. A fraction of it lets lockers cluster where people live without two
    standing at the same corner; the minimum keeps dense zones from going below a block.
    """
    return max(minimum_m, factor * 1000 * math.sqrt(area_km2 / lockers))


def select_sites(
    candidates: list[dict],
    k: int,
    min_spacing_m: float,
    rng: random.Random,
    taken: list[dict] | None = None,
    allow_fewer: bool = False,
) -> list[dict]:
    """Pick k sites, preferring those with more residents around them, at least
    min_spacing_m from each other and from the sites already taken.

    Candidates are ordered by a weighted random key (Efraimidis-Spirakis) and accepted
    in that order when they keep the spacing. With allow_fewer, returns the sites that
    fit instead of failing.
    """
    taken = taken or []
    keyed = sorted(candidates, key=lambda c: rng.random() ** (1.0 / c["weight"]), reverse=True)
    chosen: list[dict] = []
    for site in keyed:
        if len(chosen) == k:
            break
        if all(
            haversine_km(site["lon"], site["lat"], other["lon"], other["lat"]) * 1000 >= min_spacing_m
            for other in taken + chosen
        ):
            chosen.append(site)
    if len(chosen) < k and not allow_fewer:
        raise ValueError(f"only {len(chosen)} of {k} sites fit with {min_spacing_m:.0f} m spacing")
    return chosen


def select_sites_relaxing(
    candidates: list[dict],
    k: int,
    spacing_m: float,
    minimum_m: float,
    rng: random.Random,
    taken: list[dict] | None = None,
) -> tuple[list[dict], float]:
    """Like select_sites, but lowers the spacing by 10% at a time when the zone's sites
    do not fit, down to minimum_m. Returns the sites and the spacing that was used."""
    while True:
        try:
            return select_sites(candidates, k, spacing_m, rng, taken), spacing_m
        except ValueError:
            if spacing_m <= minimum_m:
                raise
            spacing_m = max(minimum_m, spacing_m * 0.9)


def compartment_counts(n: int, average: float, sigma: float, rng: random.Random) -> list[int]:
    """Locker sizes from a lognormal distribution with the given average, in steps of 5."""
    mu = math.log(average) - sigma**2 / 2  # so that the mean, not the median, is the average
    return [min(500, max(10, 5 * round(rng.lognormvariate(mu, sigma) / 5))) for _ in range(n)]
