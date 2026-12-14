"""Load reference data from config/company_profile.yaml into PostgreSQL.

Loads hubs, municipalities (code and name) and the zone definitions with the official
population of each member area. Zone boundaries, H3 cells and cell populations are built
afterwards in SQL (geo/build_zones.sql, geo/build_cell_population.sql).
Connection settings come from the standard PG* environment variables.
"""

import argparse
from pathlib import Path

import psycopg
import yaml


def zone_area_rows(service_area: dict) -> list[tuple]:
    """One row per member area of each zone, with checks that the config is complete."""
    source_names = {d["name"]: d["source_name"] for d in service_area["districts"]}
    municipality_codes = {m["code"] for m in service_area["municipalities"]}
    population = {("district", d["source_name"]): d["population"] for d in service_area["districts"]}
    population |= {("municipality", m["code"]): m["population"] for m in service_area["municipalities"]}
    rows = []
    assigned: set[tuple[str, str]] = set()
    for order, zone in enumerate(service_area["zones"]["definitions"], start=1):
        unknown = set(zone.get("districts", [])) - set(source_names)
        if unknown:
            raise ValueError(f"zone {zone['code']} uses unknown districts: {sorted(unknown)}")
        unknown = set(zone.get("municipalities", [])) - municipality_codes
        if unknown:
            raise ValueError(f"zone {zone['code']} uses municipalities outside the service area: {sorted(unknown)}")
        members = [("district", source_names[name]) for name in zone.get("districts", [])]
        members += [("municipality", code) for code in zone.get("municipalities", [])]
        if not members:
            raise ValueError(f"zone {zone['code']} has no districts or municipalities")
        for area_type, area_key in members:
            # The database rejects this too, but only after the delete, with a key error.
            if (area_type, area_key) in assigned:
                raise ValueError(f"{area_type} {area_key} is assigned to more than one zone")
            assigned.add((area_type, area_key))
            rows.append(
                (
                    area_type,
                    area_key,
                    zone["code"],
                    zone["name"],
                    order,
                    zone["home_hub"],
                    population[(area_type, area_key)],
                )
            )

    used_districts = {key for kind, key, *_ in rows if kind == "district"}
    missing = set(source_names.values()) - used_districts
    if missing:
        raise ValueError(f"districts not assigned to any zone: {sorted(missing)}")
    used_municipalities = {key for kind, key, *_ in rows if kind == "municipality"}
    # Stockholm (0180) is covered through its districts, every other municipality directly.
    missing = municipality_codes - used_municipalities - {"0180"}
    if missing:
        raise ValueError(f"municipalities not assigned to any zone: {sorted(missing)}")
    return rows


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config", type=Path, required=True)
    args = parser.parse_args()

    profile = yaml.safe_load(args.config.read_text(encoding="utf-8"))
    service_area = profile["service_area"]
    zone_rows = zone_area_rows(service_area)

    with psycopg.connect() as conn, conn.cursor() as cur:
        cur.executemany(
            """
            INSERT INTO ref.hub (hub_code, hub_name, hub_type, lat, lon, sort_capacity_per_hour)
            VALUES (%s, %s, %s, %s, %s, %s)
            ON CONFLICT (hub_code) DO UPDATE SET
                hub_name = EXCLUDED.hub_name,
                hub_type = EXCLUDED.hub_type,
                lat = EXCLUDED.lat,
                lon = EXCLUDED.lon,
                sort_capacity_per_hour = EXCLUDED.sort_capacity_per_hour
            """,
            [
                (h["code"], h["name"], h["type"], h["lat"], h["lon"], h["sort_capacity_per_hour"])
                for h in profile["hubs"]
            ],
        )
        cur.executemany(
            """
            INSERT INTO ref.municipality (municipality_code, municipality_name)
            VALUES (%s, %s)
            ON CONFLICT (municipality_code) DO UPDATE SET
                municipality_name = EXCLUDED.municipality_name
            """,
            [(m["code"], m["name"]) for m in service_area["municipalities"]],
        )
        # Replaced as a whole, so a zone removed from the config disappears here too.
        # The cell assignment depends on it and is rebuilt by geo/build_zones.sql.
        cur.execute("DELETE FROM geo_import.cell_area")
        cur.execute("DELETE FROM geo_import.zone_area")
        cur.executemany(
            """
            INSERT INTO geo_import.zone_area
                (area_type, area_key, zone_code, zone_name, zone_order, home_hub_code, population)
            VALUES (%s, %s, %s, %s, %s, %s, %s)
            """,
            zone_rows,
        )
    print(
        f"loaded {len(profile['hubs'])} hubs, {len(service_area['municipalities'])} municipalities, "
        f"{len(service_area['zones']['definitions'])} zones ({len(zone_rows)} member areas)"
    )


if __name__ == "__main__":
    main()
