"""Load the own vehicles and the pseudonymised couriers into ref.vehicle and ref.courier.

Connection settings come from the standard PG* environment variables.
"""

import argparse
from collections import Counter
from pathlib import Path

import psycopg
import yaml

from nordlane.fleet import courier_rows, couriers_on_duty, vehicle_rows


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config", type=Path, required=True)
    args = parser.parse_args()

    profile = yaml.safe_load(args.config.read_text(encoding="utf-8"))
    vehicles = vehicle_rows(profile)
    couriers = courier_rows(profile)

    with psycopg.connect() as conn, conn.cursor() as cur:
        cur.executemany(
            """
            INSERT INTO ref.vehicle (vehicle_code, vehicle_type_code, home_hub_code, in_service_from)
            VALUES (%s, %s, %s, %s)
            ON CONFLICT (vehicle_code) DO UPDATE SET
                vehicle_type_code = EXCLUDED.vehicle_type_code,
                home_hub_code = EXCLUDED.home_hub_code,
                in_service_from = EXCLUDED.in_service_from
            """,
            vehicles,
        )
        cur.executemany(
            """
            INSERT INTO ref.courier (courier_code, home_hub_code, contract_type, hired_on)
            VALUES (%s, %s, %s, %s)
            ON CONFLICT (courier_code) DO UPDATE SET
                home_hub_code = EXCLUDED.home_hub_code,
                contract_type = EXCLUDED.contract_type,
                hired_on = EXCLUDED.hired_on
            """,
            couriers,
        )

    print(
        f"loaded {len(vehicles)} vehicles: "
        + ", ".join(f"{t} {n}" for t, n in Counter((v[1], v[2]) for v in vehicles).items())
    )
    print(
        f"loaded {len(couriers)} couriers: "
        + ", ".join(f"{hub} {c} {n}" for (hub, c), n in sorted(Counter((c[1], c[2]) for c in couriers).items()))
    )
    print(
        "couriers on duty per hub and wave: "
        + ", ".join(f"{hub} {wave} {n}" for (hub, wave), n in sorted(couriers_on_duty(profile).items()))
    )


if __name__ == "__main__":
    main()
