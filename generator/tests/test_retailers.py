from collections import Counter, defaultdict
from datetime import date
from pathlib import Path

import pytest
import yaml

from nordlane.retailers import SEGMENT_WORDS, allocate_counts, compound, rake_volume, retailer_rows

CONFIG = Path(__file__).resolve().parents[2] / "config" / "company_profile.yaml"
TIER_COUNTS = {"large": 10, "medium": 40, "small": 90}
SEGMENT_COUNTS = {"ecommerce": 70, "fashion": 45, "pharmacy": 10, "groceries": 15}


@pytest.fixture(scope="module")
def profile() -> dict:
    return yaml.safe_load(CONFIG.read_text(encoding="utf-8"))


def test_counts_match_both_totals():
    counts = allocate_counts(TIER_COUNTS, SEGMENT_COUNTS)
    for tier, total in TIER_COUNTS.items():
        assert sum(n for (t, _), n in counts.items() if t == tier) == total
    for segment, total in SEGMENT_COUNTS.items():
        assert sum(n for (_, s), n in counts.items() if s == segment) == total
    # Every segment gets at least one large retailer, as pharmacy and grocery chains are.
    assert all(counts["large", s] >= 1 for s in SEGMENT_COUNTS)


def test_counts_with_different_totals_fail():
    with pytest.raises(ValueError, match="tiers have 140 retailers, segments 139"):
        allocate_counts(TIER_COUNTS, SEGMENT_COUNTS | {"groceries": 14})


def test_raked_volume_matches_tier_and_segment_shares():
    tier_shares = {"large": 0.50, "medium": 0.35, "small": 0.15}
    segment_shares = {"ecommerce": 0.45, "fashion": 0.30, "pharmacy": 0.10, "groceries": 0.15}
    volume = rake_volume(allocate_counts(TIER_COUNTS, SEGMENT_COUNTS), tier_shares, segment_shares)
    for tier, share in tier_shares.items():
        assert sum(v for (t, _), v in volume.items() if t == tier) == pytest.approx(share, abs=1e-9)
    for segment, share in segment_shares.items():
        assert sum(v for (_, s), v in volume.items() if s == segment) == pytest.approx(share, abs=1e-9)


def test_shares_not_adding_up_to_one_fail():
    with pytest.raises(ValueError, match="tier volume shares add up to"):
        rake_volume({("a", "x"): 1}, {"a": 0.9}, {"x": 1.0})


def test_retailers_match_the_company_profile(profile):
    retailers = retailer_rows(profile)
    config = profile["retailers"]
    assert len(retailers) == sum(t["count"] for t in config["tiers"].values())
    assert [r["code"] for r in retailers] == [f"RET-{n:04d}" for n in range(1, len(retailers) + 1)]
    assert len({r["name"] for r in retailers}) == len(retailers)
    assert Counter(r["tier"] for r in retailers) == {t: v["count"] for t, v in config["tiers"].items()}
    assert Counter(r["segment"] for r in retailers) == {s: v["count"] for s, v in config["segments"].items()}

    by_tier, by_segment = defaultdict(float), defaultdict(float)
    for r in retailers:
        by_tier[r["tier"]] += r["volume_share"]
        by_segment[r["segment"]] += r["volume_share"]
    for tier, t in config["tiers"].items():
        assert by_tier[tier] == pytest.approx(t["volume_share"], abs=1e-9)
    for segment, s in config["segments"].items():
        assert by_segment[segment] == pytest.approx(s["volume_share"], abs=1e-9)


@pytest.mark.parametrize(
    ("first", "second", "expected"),
    [
        ("Rönn", "näs", "Rönnäs"),
        ("Tall", "lund", "Tallund"),
        ("Ek", "kulla", "Ekkulla"),
        ("Lingon", "vik", "Lingonvik"),
    ],
)
def test_compound_drops_a_third_repeated_letter(first, second, expected):
    assert compound(first, second) == expected


def test_retailer_names_fit_their_segment(profile):
    for r in retailer_rows(profile):
        assert r["name"].rsplit(" ", 1)[1] in SEGMENT_WORDS[r["segment"]]


def test_contracts_start_before_the_data_window_in_code_order(profile):
    retailers = retailer_rows(profile)
    starts = [r["contract_start"] for r in retailers]
    assert starts == sorted(starts)
    assert starts[0] >= date(profile["company"]["founded"], 1, 1)
    assert starts[-1] < date.fromisoformat(profile["generator"]["start_date"])


def test_retailers_are_reproducible_and_follow_the_seed(profile):
    assert retailer_rows(profile) == retailer_rows(profile)
    other = profile | {"generator": profile["generator"] | {"seed": profile["generator"]["seed"] + 1}}
    assert retailer_rows(other) != retailer_rows(profile)
