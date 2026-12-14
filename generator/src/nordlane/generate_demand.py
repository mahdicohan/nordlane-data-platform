"""Generate recipients and parcels for the data window.

Writes the demand plan from config/company_profile.yaml into the gen tables, then builds
recipients and parcels in SQL (generator/sql). Replaces all recipients and parcels and
everything that depends on them, so a run always starts from an empty state and the same
seed gives the same rows. Connection settings come from the standard PG* environment variables.
"""

import argparse
import time
from pathlib import Path

import psycopg

from nordlane.demand import booking_rules, daily_parcels, service_mix, service_slots, two_parcel_order_share
from nordlane.profile import add_profile_arguments, load_profile

SQL_DIR = Path(__file__).resolve().parents[2] / "sql"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    add_profile_arguments(parser)
    args = parser.parse_args()

    profile = load_profile(args.config, args.end_date)
    area = profile["service_area"]
    apartments = area["apartment_share"]
    two_parcels = two_parcel_order_share(profile["volume"]["parcels_per_home_stop"])
    plan = daily_parcels(profile)

    with psycopg.connect() as conn, conn.cursor() as cur:
        for table in ("run_parameter", "daily_volume", "service_mix", "service_slot", "booking_rule"):
            cur.execute(f"DELETE FROM gen.{table}")
        cur.execute(
            """
            INSERT INTO gen.run_parameter (seed, recipients, two_parcel_order_share, apartment_low_density,
                                           apartment_at_low, apartment_high_density, apartment_at_high)
            VALUES (%s, %s, %s, %s, %s, %s, %s)
            """,
            (
                profile["generator"]["seed"],
                area["unique_recipients"],
                two_parcels,
                apartments["low_density"],
                apartments["at_low_density"],
                apartments["high_density"],
                apartments["at_high_density"],
            ),
        )
        cur.executemany(
            "INSERT INTO gen.daily_volume (delivery_date, parcels, orders) VALUES (%s, %s, %s)",
            [(day, parcels, round(parcels / (1 + two_parcels))) for day, parcels in plan.items()],
        )
        cur.executemany(
            "INSERT INTO gen.service_mix VALUES (%s, %s, %s)",
            [(seg, svc, round(share, 8)) for seg, svc, share in service_mix(profile)],
        )
        cur.executemany("INSERT INTO gen.service_slot VALUES (%s, %s, %s, %s)", service_slots(profile))
        cur.executemany("INSERT INTO gen.booking_rule VALUES (%s, %s, %s, %s, %s)", booking_rules(profile))

        # Recipients are referenced by parcels, stops and attempts; all of them start again.
        # The event log has no foreign key to parcels, so CASCADE does not reach it.
        cur.execute("TRUNCATE ops.recipient, ops.parcel, ops.parcel_event RESTART IDENTITY CASCADE")
        for name in ("generate_recipients.sql", "generate_parcels.sql"):
            started = time.monotonic()
            cur.execute((SQL_DIR / name).read_text(encoding="utf-8"))
            print(f"{name}: {cur.rowcount:,} rows in {time.monotonic() - started:.0f} s")
        conn.commit()
        cur.execute("ANALYZE ops.recipient")
        cur.execute("ANALYZE ops.parcel")

        cur.execute("""
            SELECT count(*), count(DISTINCT recipient_id), round(avg(n), 2)
            FROM (SELECT recipient_id, count(*) AS n FROM ops.parcel GROUP BY recipient_id) AS per_recipient
        """)
        _, recipients_with_parcels, per_recipient = cur.fetchone()
        cur.execute("SELECT round(100.0 * avg((dwelling_type = 'apartment')::int), 1) FROM ops.recipient")
        (apartment_pct,) = cur.fetchone()
        cur.execute("""
            SELECT service_code, round(100.0 * count(*) / sum(count(*)) OVER (), 1)
            FROM ops.parcel GROUP BY service_code ORDER BY 2 DESC
        """)
        mix = cur.fetchall()
        cur.execute("""
            SELECT z.zone_code,
                   round(100.0 * count(*) / sum(count(*)) OVER (), 1) AS parcel_pct,
                   round(100.0 * min(zp.residents) / (SELECT sum(population) FROM ref.zone_h3_cell), 1)
            FROM ops.parcel AS p
            JOIN ops.recipient AS r USING (recipient_id)
            JOIN ref.zone AS z USING (zone_id)
            JOIN (SELECT zone_id, sum(population) AS residents FROM ref.zone_h3_cell GROUP BY zone_id) AS zp
              USING (zone_id)
            GROUP BY z.zone_code ORDER BY z.zone_code
        """)
        zones = cur.fetchall()
        cur.execute("""
            SELECT planned_delivery_date, count(*) FROM ops.parcel
            WHERE planned_delivery_date IN ('2025-10-06', '2025-11-28', '2025-12-01', '2025-12-07')
            GROUP BY 1 ORDER BY 1
        """)
        days = cur.fetchall()

    print(
        f"recipients with parcels: {recipients_with_parcels:,}, {per_recipient} parcels each; "
        f"{apartment_pct}% in apartments"
    )
    print(f"planned parcels: {sum(plan.values()):,}")
    print("service mix %: " + ", ".join(f"{s} {p}" for s, p in mix))
    print("sample days: " + ", ".join(f"{d} {n:,}" for d, n in days))
    print(f"{'zone':<8}{'parcels %':>10}{'residents %':>13}")
    for zone_code, parcel_pct, resident_pct in zones:
        print(f"{zone_code:<8}{parcel_pct:>10}{resident_pct:>13}")


if __name__ == "__main__":
    main()
