"""Synthetic retailers: tier, segment, invented name and share of parcel volume.

The company profile gives retailer counts and volume shares per tier and per segment,
but not per combination of the two. This module fills that table so that both sets of
totals hold, then spreads the volume of each tier and segment over its retailers.
"""

import math
import random
from datetime import date, timedelta

# Invented names: a stem from two parts plus a word that fits the segment.
# No brands; the stems are ordinary Swedish nature and place words.
STEM_FIRST = [
    "Lingon",
    "Hjortron",
    "Smultron",
    "Ek",
    "Björk",
    "Lind",
    "Gran",
    "Tall",
    "Asp",
    "Rönn",
    "Hassel",
    "Ljung",
    "Sälg",
    "Klöver",
    "Mossa",
    "Ängs",
    "Sjö",
    "Fjäll",
    "Kvarn",
    "Sten",
]
STEM_SECOND = ["kulla", "dal", "vik", "glänta", "lund", "näs", "holm", "strand", "ås", "torp"]
SEGMENT_WORDS = {
    "ecommerce": ["Handel", "Butiken", "Direkt", "Shop"],
    "fashion": ["Mode", "Kläder", "Ateljé", "Design"],
    "pharmacy": ["Apotek", "Hälsa"],
    "groceries": ["Livs", "Skafferi", "Matkasse", "Delikatess"],
}


def compound(first: str, second: str) -> str:
    """Join two name parts as Swedish does: Rönn + näs is Rönnäs, not Rönnnäs."""
    if first.endswith(first[-1] * 2) and second.startswith(first[-1]):
        return first + second[1:]
    return first + second


def allocate_counts(tier_counts: dict[str, int], segment_counts: dict[str, int]) -> dict[tuple, int]:
    """Retailers per tier and segment, close to independence, matching both sets of totals.

    Starts from tier_count x segment_count / total, rounds down and hands out the rest by
    largest remainder, only where both the tier and the segment still need retailers.
    """
    total = sum(tier_counts.values())
    if total != sum(segment_counts.values()):
        raise ValueError(f"tiers have {total} retailers, segments {sum(segment_counts.values())}")
    expected = {(t, s): tc * sc / total for t, tc in tier_counts.items() for s, sc in segment_counts.items()}
    counts = {cell: math.floor(value) for cell, value in expected.items()}
    tier_left = {t: tc - sum(counts[t, s] for s in segment_counts) for t, tc in tier_counts.items()}
    segment_left = {s: sc - sum(counts[t, s] for t in tier_counts) for s, sc in segment_counts.items()}
    for t, s in sorted(expected, key=lambda cell: expected[cell] - counts[cell], reverse=True):
        if tier_left[t] > 0 and segment_left[s] > 0:
            counts[t, s] += 1
            tier_left[t] -= 1
            segment_left[s] -= 1
    if any(tier_left.values()) or any(segment_left.values()):
        raise ValueError("could not split retailer counts over tiers and segments")
    return counts


def rake_volume(
    counts: dict[tuple, int],
    tier_shares: dict[str, float],
    segment_shares: dict[str, float],
    tolerance: float = 1e-12,
    max_iterations: int = 1000,
) -> dict[tuple, float]:
    """Volume share per tier and segment that matches both sets of shares.

    Iterative proportional fitting (raking): start from the tier's average share per
    retailer times the retailers in the cell, then scale rows and columns in turn until
    both totals hold. Cells without retailers stay at zero.
    """
    for name, shares in (("tier", tier_shares), ("segment", segment_shares)):
        if not math.isclose(sum(shares.values()), 1.0, abs_tol=1e-9):
            raise ValueError(f"{name} volume shares add up to {sum(shares.values())}, not 1")
    tier_counts = {t: sum(n for (ct, _), n in counts.items() if ct == t) for t in tier_shares}
    volume = {cell: n * tier_shares[cell[0]] / tier_counts[cell[0]] for cell, n in counts.items()}
    for s in segment_shares:
        if not any(volume[t, s] for t in tier_shares):
            raise ValueError(f"segment {s} has volume but no retailers")
    for _ in range(max_iterations):
        for t, share in tier_shares.items():
            row = sum(volume[t, s] for s in segment_shares)
            for s in segment_shares:
                volume[t, s] *= share / row
        for s, share in segment_shares.items():
            column = sum(volume[t, s] for t in tier_shares)
            for t in tier_shares:
                volume[t, s] *= share / column
        # Columns are exact after the last pass; stop when the rows are too.
        if all(abs(sum(volume[t, s] for s in segment_shares) - share) < tolerance for t, share in tier_shares.items()):
            return volume
    raise ValueError("volume shares did not converge")


def retailer_rows(profile: dict) -> list[dict]:
    """All retailers with code, name, tier, segment, contract start and volume share."""
    config = profile["retailers"]
    tiers, segments = config["tiers"], config["segments"]
    # Own random stream per component: changing another part of the generator does not
    # change the retailers.
    rng = random.Random(f"{profile['generator']['seed']}:retailers")

    counts = allocate_counts({t: v["count"] for t, v in tiers.items()}, {s: v["count"] for s, v in segments.items()})
    volume = rake_volume(
        counts, {t: v["volume_share"] for t, v in tiers.items()}, {s: v["volume_share"] for s, v in segments.items()}
    )

    retailers = []
    for (tier, segment), n in counts.items():
        sizes = [rng.lognormvariate(0, config["size_spread_sigma"]) for _ in range(n)]
        retailers += [
            {"tier": tier, "segment": segment, "volume_share": volume[tier, segment] * size / sum(sizes)}
            for size in sizes
        ]

    stems = [compound(first, second) for first in STEM_FIRST for second in STEM_SECOND]
    if len(stems) < len(retailers):
        raise ValueError(f"{len(stems)} name stems for {len(retailers)} retailers")
    for retailer, stem in zip(retailers, rng.sample(stems, len(retailers)), strict=True):
        retailer["name"] = f"{stem} {rng.choice(SEGMENT_WORDS[retailer['segment']])}"

    # Codes follow the order in which retailers signed their contract.
    first_day = date(profile["company"]["founded"], 3, 1)
    last_day = date.fromisoformat(profile["generator"]["start_date"]) - timedelta(days=30)
    starts = sorted(first_day + timedelta(days=rng.randrange((last_day - first_day).days + 1)) for _ in retailers)
    rng.shuffle(retailers)
    for number, (retailer, start) in enumerate(zip(retailers, starts, strict=True), start=1):
        retailer["code"] = f"RET-{number:04d}"
        retailer["contract_start"] = start
    return retailers
