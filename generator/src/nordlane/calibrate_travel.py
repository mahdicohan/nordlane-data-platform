"""Calibrate travel times per zone against a local OSRM server.

For each zone, a sample of H3 cells is drawn (weighted by residents, so the sample
follows where deliveries happen) and OSRM's table service returns road distance and
free-flow driving time between all pairs, and from every hub to each cell.
The result per zone is a detour factor (road km / straight-line km), a typical road
speed and the typical drive time from its home hub. The home hub comes from the
company profile; the script warns when another terminal is clearly closer. The generator then turns straight-line
distances into realistic times without calling OSRM. Time-of-day congestion is not
part of OSRM's free-flow times; it comes from the company profile.
Connection settings come from the standard PG* environment variables.
"""

import argparse
import csv
import json
import math
import random
import statistics
import time
import urllib.error
import urllib.request
from pathlib import Path

import psycopg
import yaml

SAMPLE_CELLS = 20
MIN_STRAIGHT_KM = 0.3  # shorter pairs give unstable detour factors


def haversine_km(lon1: float, lat1: float, lon2: float, lat2: float) -> float:
    r = 6371.0088
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp, dl = p2 - p1, math.radians(lon2 - lon1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * r * math.asin(math.sqrt(a))


def weighted_sample(cells: list[tuple], k: int, rng: random.Random) -> list[tuple]:
    """Sample without replacement, probability proportional to residents (Efraimidis-Spirakis)."""
    if any(c[3] <= 0 for c in cells):
        raise ValueError("every cell needs a positive population to be sampled")
    keyed = sorted(cells, key=lambda c: rng.random() ** (1.0 / c[3]), reverse=True)
    return keyed[:k]


def wait_for_osrm(base_url: str, timeout_s: int = 90) -> None:
    """Wait until OSRM answers. The container starts before the routing graph is loaded."""
    probe = f"{base_url}/nearest/v1/driving/18.0686,59.3293"
    deadline = time.monotonic() + timeout_s
    while True:
        try:
            with urllib.request.urlopen(probe, timeout=5) as response:
                if json.loads(response.read()).get("code") == "Ok":
                    return
        except urllib.error.URLError, ConnectionError, TimeoutError:
            pass
        if time.monotonic() > deadline:
            raise RuntimeError(f"OSRM did not answer at {base_url} within {timeout_s} s")
        time.sleep(1)


def osrm_table(base_url: str, points: list[tuple[float, float]], n_hubs: int) -> dict:
    """Durations and distances from every point to every cell. The first n_hubs points
    are hubs: they are origins only, the cells are both origins and destinations."""
    coords = ";".join(f"{lon:.6f},{lat:.6f}" for lon, lat in points)
    sources = ";".join(str(i) for i in range(len(points)))
    destinations = ";".join(str(i) for i in range(n_hubs, len(points)))
    url = (
        f"{base_url}/table/v1/driving/{coords}"
        f"?sources={sources}&destinations={destinations}&annotations=duration,distance"
    )
    with urllib.request.urlopen(url, timeout=120) as response:
        data = json.loads(response.read())
    if data.get("code") != "Ok":
        raise RuntimeError(f"OSRM error: {data.get('code')} {data.get('message')}")
    return data


def calibrate_zone(base_url: str, hubs: dict[str, tuple[float, float]], cells: list[tuple]) -> dict:
    hub_codes = list(hubs)
    n = len(hub_codes)
    points = [hubs[code] for code in hub_codes] + [(c[1], c[2]) for c in cells]
    table = osrm_table(base_url, points, n)
    durations, distances = table["durations"], table["distances"]
    detours, speeds = [], []
    for i in range(n, len(points)):
        for j in range(n, len(points)):
            col = j - n
            if i == j or durations[i][col] in (None, 0):
                continue
            straight = haversine_km(*points[i], *points[j])
            if straight < MIN_STRAIGHT_KM:
                continue
            road = distances[i][col] / 1000
            detours.append(road / straight)
            speeds.append(road / (durations[i][col] / 3600))
    hub_minutes = {
        code: round(statistics.median(d / 60 for d in durations[k] if d is not None), 1)
        for k, code in enumerate(hub_codes)
    }
    return {
        "pairs": len(detours),
        "detour_factor": round(statistics.median(detours), 2),
        "road_speed_kmh": round(statistics.median(speeds), 1),
        "hub_minutes": hub_minutes,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config", type=Path, required=True)
    parser.add_argument("--osrm", default="http://127.0.0.1:15000")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()

    seed = yaml.safe_load(args.config.read_text(encoding="utf-8"))["generator"]["seed"]
    wait_for_osrm(args.osrm)
    rng = random.Random(seed)

    with psycopg.connect() as conn, conn.cursor() as cur:
        cur.execute("SELECT zone_code, home_hub_code FROM ref.zone ORDER BY zone_code")
        zones = cur.fetchall()
        cur.execute("SELECT hub_code, hub_type, lon, lat FROM ref.hub ORDER BY hub_code")
        hub_rows = cur.fetchall()
        cur.execute("""
            SELECT z.zone_code, c.h3_cell::text,
                   ST_X(h3_cell_to_geometry(c.h3_cell)), ST_Y(h3_cell_to_geometry(c.h3_cell)),
                   c.population::float
            FROM ref.zone_h3_cell AS c JOIN ref.zone AS z USING (zone_id)
            WHERE c.population > 0
            ORDER BY z.zone_code, c.h3_cell
        """)
        cells_by_zone: dict[str, list[tuple]] = {}
        for zone_code, *cell in cur.fetchall():
            cells_by_zone.setdefault(zone_code, []).append(tuple(cell))

    hubs = {code: (lon, lat) for code, _, lon, lat in hub_rows}
    terminals = {code for code, hub_type, _, _ in hub_rows if hub_type == "terminal"}
    rows = []
    for zone_code, home_hub in zones:
        sample = weighted_sample(cells_by_zone[zone_code], SAMPLE_CELLS, rng)
        result = calibrate_zone(args.osrm, hubs, sample)
        minutes = result["hub_minutes"]
        rows.append(
            [
                zone_code,
                home_hub,
                len(sample),
                result["pairs"],
                result["detour_factor"],
                result["road_speed_kmh"],
                minutes[home_hub],
            ]
        )
        print(
            f"{zone_code}: detour {result['detour_factor']}, {result['road_speed_kmh']} km/h, "
            f"minutes from hubs {minutes}"
        )
        # The home hub comes from the config; flag it if another terminal is clearly closer.
        nearest = min(terminals, key=minutes.get)
        if nearest != home_hub and minutes[nearest] < 0.8 * minutes[home_hub]:
            print(
                f"  check home hub: {nearest} ({minutes[nearest]} min) is closer than "
                f"{home_hub} ({minutes[home_hub]} min)"
            )

    args.output.parent.mkdir(parents=True, exist_ok=True)
    with args.output.open("w", encoding="utf-8", newline="") as f:
        writer = csv.writer(f, lineterminator="\n")
        writer.writerow(
            [
                "zone_code",
                "home_hub_code",
                "sample_cells",
                "pairs",
                "detour_factor",
                "road_speed_kmh",
                "hub_to_zone_minutes",
            ]
        )
        writer.writerows(rows)


if __name__ == "__main__":
    main()
