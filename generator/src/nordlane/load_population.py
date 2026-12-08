"""Load SCB's 1 km population grid (INSPIRE GML) into geo_import.population_grid.

Every feature in the file carries the same polygon, the bounding box of the whole
county. The real 1 km square is only encoded in the feature id, for example
"...CRS3035RES1000mN4015000E4747000": the lower-left corner in EPSG:3035 metres.
So the squares are rebuilt from the id in SQL, and the polygon is ignored.
Connection settings come from the standard PG* environment variables.
"""

import argparse
import re
import zipfile
from pathlib import Path

import psycopg

FEATURE = re.compile(
    r'gml:id="Totalpopulation_lan\d+_SE_CRS3035RES1000mN(\d+)E(\d+)"'
    r".*?<pd:StatisticalValue>\s*<pd:value>([\d.]+)</pd:value>",
    re.DOTALL,
)


def parse(gml: str) -> list[tuple[int, int, int]]:
    rows = [(int(north), int(east), int(float(value))) for north, east, value in FEATURE.findall(gml)]
    features = gml.count("<pd:StatisticalDistribution ")
    if len(rows) != features:
        raise ValueError(f"parsed {len(rows)} of {features} features; the file format may have changed")
    return rows


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--zip", type=Path, required=True)
    args = parser.parse_args()

    with zipfile.ZipFile(args.zip) as archive:
        (name,) = [n for n in archive.namelist() if n.endswith(".gml")]
        rows = parse(archive.read(name).decode("utf-8"))

    with psycopg.connect() as conn, conn.cursor() as cur:
        cur.execute("DELETE FROM geo_import.population_grid")
        with cur.copy("COPY geo_import.population_grid (north_m, east_m, population) FROM STDIN") as copy:
            for row in rows:
                copy.write_row(row)
    print(f"loaded {len(rows)} grid squares, {sum(r[2] for r in rows):,} residents")


if __name__ == "__main__":
    main()
