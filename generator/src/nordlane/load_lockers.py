"""Place parcel lockers at real sites from OpenStreetMap and load them into ref.locker.

Reads candidate sites from geo/derived/locker_sites.csv. The number of lockers per zone
follows the zone's residents. Within a zone, sites with more residents in their own and
the six neighbouring H3 cells are more likely to be chosen, and lockers keep a minimum
distance that depends on the zone's area weighted by residents. Where a zone's sites do
not fit, its spacing is lowered step by step (printed with a *). If they still do not fit
at the minimum spacing, the zone gets what fits and the rest go to the other zones.
Prints the spacing per zone and the share of residents within 500 m and 1 km of a locker.
Connection settings come from the standard PG* environment variables.
"""

import argparse
import random
from datetime import date, timedelta
from pathlib import Path

import psycopg
import yaml

from nordlane.lockers import (
    compartment_counts,
    effective_area_km2,
    largest_remainder,
    select_sites,
    select_sites_relaxing,
    zone_spacing_m,
)

CANDIDATES = """
    WITH site AS (
        SELECT site_type, lat, lon, h3_latlng_to_cell(point(lon, lat), 9) AS h3_cell
        FROM geo_import.locker_site
    )
    SELECT z.zone_code, s.site_type, s.lat, s.lon,
           (SELECT coalesce(sum(c.population), 0)::float
            FROM ref.zone_h3_cell AS c
            WHERE c.h3_cell IN (SELECT h3_grid_disk(s.h3_cell, 1))) AS catchment
    FROM site AS s
    JOIN ref.zone_h3_cell AS sc USING (h3_cell)
    JOIN ref.zone AS z ON z.zone_id = sc.zone_id
    ORDER BY z.zone_code, s.lat, s.lon, s.site_type
"""

COVERAGE = """
    WITH cell AS (
        SELECT z.zone_code, c.population::numeric AS population,
               (SELECT min(ST_Distance(l.geom::geography, h3_cell_to_geometry(c.h3_cell)::geography))
                FROM ref.locker AS l) AS metres
        FROM ref.zone_h3_cell AS c JOIN ref.zone AS z USING (zone_id)
        WHERE c.population > 0
    ),
    per_zone AS (
        SELECT zone_code, sum(population) AS residents,
               coalesce(sum(population) FILTER (WHERE metres <= 500), 0) AS within_500,
               coalesce(sum(population) FILTER (WHERE metres <= 1000), 0) AS within_1000
        FROM cell GROUP BY zone_code
    ),
    lockers AS (
        SELECT z.zone_code, count(*) AS n
        FROM ref.locker AS l JOIN ref.zone AS z USING (zone_id)
        GROUP BY z.zone_code
    )
    SELECT p.zone_code, coalesce(l.n, 0),
           round(100 * p.within_500 / p.residents, 1), round(100 * p.within_1000 / p.residents, 1)
    FROM per_zone AS p LEFT JOIN lockers AS l USING (zone_code)
    UNION ALL
    SELECT 'all', (SELECT count(*) FROM ref.locker),
           round(100 * sum(within_500) / sum(residents), 1), round(100 * sum(within_1000) / sum(residents), 1)
    FROM per_zone
    ORDER BY 1
"""


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config", type=Path, required=True)
    parser.add_argument("--csv", type=Path, required=True)
    args = parser.parse_args()

    profile = yaml.safe_load(args.config.read_text(encoding="utf-8"))
    config = profile["lockers"]
    rng = random.Random(f"{profile['generator']['seed']}:lockers")

    with psycopg.connect() as conn, conn.cursor() as cur:
        cur.execute("DELETE FROM geo_import.locker_site")
        with (
            args.csv.open("rb") as f,
            cur.copy(
                "COPY geo_import.locker_site (site_type, lat, lon) FROM STDIN WITH (FORMAT csv, HEADER true)"
            ) as copy,
        ):
            while chunk := f.read(1 << 16):
                copy.write(chunk)

        cur.execute("""
            SELECT z.zone_code, c.population::float, h3_cell_area(c.h3_cell, 'km^2')
            FROM ref.zone_h3_cell AS c JOIN ref.zone AS z USING (zone_id)
            WHERE c.population > 0
            ORDER BY z.zone_code, c.h3_cell
        """)
        cells: dict[str, list[tuple[float, float]]] = {}
        for zone_code, people, area in cur.fetchall():
            cells.setdefault(zone_code, []).append((people, area))
        residents = {zone_code: sum(p for p, _ in zone_cells) for zone_code, zone_cells in cells.items()}
        area_km2 = {zone_code: effective_area_km2(zone_cells) for zone_code, zone_cells in cells.items()}
        cur.execute(CANDIDATES)
        candidates: dict[str, list[dict]] = {}
        for zone_code, site_type, lat, lon, catchment in cur.fetchall():
            # +1 so a site without residents nearby can still be chosen, just rarely.
            candidates.setdefault(zone_code, []).append(
                {"site_type": site_type, "lat": lat, "lon": lon, "weight": catchment + 1}
            )

        per_zone = largest_remainder(residents, config["count"])
        target = {
            zone_code: zone_spacing_m(area_km2[zone_code], k, config["spacing_factor"], config["min_spacing_m"])
            for zone_code, k in per_zone.items()
        }
        spacing: dict[str, float] = {}
        chosen: list[dict] = []
        short: dict[str, int] = {}
        for zone_code in sorted(per_zone):
            try:
                sites, spacing[zone_code] = select_sites_relaxing(
                    candidates.get(zone_code, []),
                    per_zone[zone_code],
                    target[zone_code],
                    config["min_spacing_m"],
                    rng,
                    taken=chosen,
                )
            except ValueError:
                # Not enough well-spread host sites (Lidingö): place what fits.
                spacing[zone_code] = config["min_spacing_m"]
                sites = select_sites(
                    candidates.get(zone_code, []),
                    per_zone[zone_code],
                    spacing[zone_code],
                    rng,
                    taken=chosen,
                    allow_fewer=True,
                )
                short[zone_code] = per_zone[zone_code] - len(sites)
            chosen += sites

        # Lockers that did not fit go to the other zones, again in proportion to residents.
        if short:
            extra = largest_remainder({z: r for z, r in residents.items() if z not in short}, sum(short.values()))
            for zone_code in sorted(extra):
                if extra[zone_code]:
                    sites, spacing[zone_code] = select_sites_relaxing(
                        candidates[zone_code],
                        extra[zone_code],
                        spacing[zone_code],
                        config["min_spacing_m"],
                        rng,
                        taken=chosen,
                    )
                    chosen += sites

        # Codes follow the order in which lockers opened.
        first_day = date.fromisoformat(config["network_start"])
        last_day = date.fromisoformat(profile["generator"]["start_date"]) - timedelta(days=1)
        opened = sorted(first_day + timedelta(days=rng.randrange((last_day - first_day).days + 1)) for _ in chosen)
        sizes = compartment_counts(len(chosen), config["avg_compartments"], config["compartments_sigma"], rng)
        rng.shuffle(chosen)

        # Nothing references lockers yet, so they are replaced as a whole.
        # zone_id is set by the trigger from the coordinates.
        cur.execute("DELETE FROM ref.locker")
        cur.executemany(
            """
            INSERT INTO ref.locker (locker_code, lat, lon, site_type, compartments, opened_on)
            VALUES (%s, %s, %s, %s, %s, %s)
            """,
            [
                (f"LCK-{n:04d}", s["lat"], s["lon"], s["site_type"], size, day)
                for n, (s, size, day) in enumerate(zip(chosen, sizes, opened, strict=True), start=1)
            ],
        )

        cur.execute("SELECT site_type, count(*) FROM ref.locker GROUP BY site_type ORDER BY 2 DESC")
        by_type = cur.fetchall()
        cur.execute("SELECT round(avg(compartments), 1), min(compartments), max(compartments) FROM ref.locker")
        avg_size, min_size, max_size = cur.fetchone()
        cur.execute(COVERAGE)
        coverage = cur.fetchall()

    total_candidates = sum(len(c) for c in candidates.values())
    print(
        f"placed {len(chosen)} lockers at {total_candidates} candidate sites; "
        f"compartments avg {avg_size}, min {min_size}, max {max_size}"
    )
    print("by site type: " + ", ".join(f"{t} {n}" for t, n in by_type))
    for zone_code, missing in short.items():
        print(
            f"{zone_code}: {missing} lockers did not fit at {config['min_spacing_m']} m spacing "
            "and were placed in other zones"
        )
    print(
        f"{'zone':<8}{'lockers':>8}{'area':>10}{'spacing':>9}{'<=500 m':>9}{'<=1 km':>8}"
        "   (area weighted by residents; * spacing lowered from the formula's value)"
    )
    for zone_code, lockers, within_500, within_1000 in coverage:
        area = f"{area_km2[zone_code]:.1f} km2" if zone_code in area_km2 else ""
        metres = ""
        if zone_code in spacing:
            relaxed = spacing[zone_code] < target[zone_code]
            metres = f"{spacing[zone_code]:.0f} m" + (f" * (was {target[zone_code]:.0f})" if relaxed else "")
        print(f"{zone_code:<8}{lockers:>8}{area:>10}{metres:>9}{within_500:>8}%{within_1000:>7}%")


if __name__ == "__main__":
    main()
