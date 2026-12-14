"""Load business reference data from config/company_profile.yaml into PostgreSQL.

Vehicle types, services and their list prices, retailer segments and tiers, and the
synthetic retailers with their share of parcel volume (gen.retailer_volume).
Connection settings come from the standard PG* environment variables.
"""

import argparse
from collections import defaultdict
from pathlib import Path

import psycopg
import yaml

from nordlane.retailers import retailer_rows


def vehicle_type_rows(profile: dict) -> list[tuple]:
    return [(code, v["capacity_parcels"], v["own_fleet"], v["zero_tailpipe"]) for code, v in profile["fleet"].items()]


def service_rows(profile: dict) -> list[tuple]:
    """(service_code, service_name, window_hours, requires_cold_chain, is_return, list_price)"""
    rows = [
        (code, s["name"], s.get("window_hours"), s.get("cold_chain", False), False, s["list_price"])
        for code, s in profile["services"]["outbound"].items()
    ]
    rows += [
        (f"return_{code}", s["name"], None, False, True, s["list_price"])
        for code, s in profile["returns"]["services"].items()
    ]
    return rows


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config", type=Path, required=True)
    args = parser.parse_args()

    profile = yaml.safe_load(args.config.read_text(encoding="utf-8"))
    retailers = retailer_rows(profile)
    services = service_rows(profile)
    price_valid_from = profile["services"]["price_list_valid_from"]

    with psycopg.connect() as conn, conn.cursor() as cur:
        cur.executemany(
            """
            INSERT INTO ref.vehicle_type (vehicle_type_code, capacity_parcels, is_own_fleet, zero_tailpipe)
            VALUES (%s, %s, %s, %s)
            ON CONFLICT (vehicle_type_code) DO UPDATE SET
                capacity_parcels = EXCLUDED.capacity_parcels,
                is_own_fleet = EXCLUDED.is_own_fleet,
                zero_tailpipe = EXCLUDED.zero_tailpipe
            """,
            vehicle_type_rows(profile),
        )
        cur.executemany(
            """
            INSERT INTO ref.service (service_code, service_name, window_hours, requires_cold_chain, is_return)
            VALUES (%s, %s, %s, %s, %s)
            ON CONFLICT (service_code) DO UPDATE SET
                service_name = EXCLUDED.service_name,
                window_hours = EXCLUDED.window_hours,
                requires_cold_chain = EXCLUDED.requires_cold_chain,
                is_return = EXCLUDED.is_return
            """,
            [row[:5] for row in services],
        )
        # Nothing references a price row, so the price list is replaced as a whole.
        cur.execute("DELETE FROM ref.service_price")
        cur.executemany(
            """
            INSERT INTO ref.service_price (service_code, valid_during, list_price_sek)
            VALUES (%s, daterange(%s::date, NULL, '[)'), %s)
            """,
            [(row[0], price_valid_from, row[5]) for row in services],
        )
        cur.executemany(
            """
            INSERT INTO ref.retailer_segment (segment_code, segment_name) VALUES (%s, %s)
            ON CONFLICT (segment_code) DO UPDATE SET segment_name = EXCLUDED.segment_name
            """,
            [(code, s["name"]) for code, s in profile["retailers"]["segments"].items()],
        )
        cur.executemany(
            """
            INSERT INTO ref.retailer_tier (tier_code, discount_rate) VALUES (%s, %s)
            ON CONFLICT (tier_code) DO UPDATE SET discount_rate = EXCLUDED.discount_rate
            """,
            [(code, t["discount"]) for code, t in profile["retailers"]["tiers"].items()],
        )
        cur.executemany(
            """
            INSERT INTO ref.retailer (retailer_code, retailer_name, segment_code, tier_code, contract_start)
            VALUES (%s, %s, %s, %s, %s)
            ON CONFLICT (retailer_code) DO UPDATE SET
                retailer_name = EXCLUDED.retailer_name,
                segment_code = EXCLUDED.segment_code,
                tier_code = EXCLUDED.tier_code,
                contract_start = EXCLUDED.contract_start
            """,
            [(r["code"], r["name"], r["segment"], r["tier"], r["contract_start"]) for r in retailers],
        )
        cur.execute("DELETE FROM gen.retailer_volume")
        cur.executemany(
            "INSERT INTO gen.retailer_volume (retailer_code, volume_share) VALUES (%s, %s)",
            [(r["code"], round(r["volume_share"], 8)) for r in retailers],
        )

    by_tier: dict[str, float] = defaultdict(float)
    by_segment: dict[str, float] = defaultdict(float)
    for r in retailers:
        by_tier[r["tier"]] += r["volume_share"]
        by_segment[r["segment"]] += r["volume_share"]
    print(f"loaded {len(profile['fleet'])} vehicle types, {len(services)} services, {len(retailers)} retailers")
    print("volume share by tier:    " + ", ".join(f"{k} {v:.3f}" for k, v in by_tier.items()))
    print("volume share by segment: " + ", ".join(f"{k} {v:.3f}" for k, v in by_segment.items()))


if __name__ == "__main__":
    main()
