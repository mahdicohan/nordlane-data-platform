"""Load geo/derived/postal_codes.csv and set the postal code of each H3 cell.

Every populated cell must get a code; a missing one means the file is older than the
current zones and must be rebuilt with `task routing:postal-codes`.
Connection settings come from the standard PG* environment variables.
"""

import argparse
from pathlib import Path

import psycopg


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--csv", type=Path, required=True)
    args = parser.parse_args()

    with psycopg.connect() as conn, conn.cursor() as cur:
        cur.execute("DELETE FROM geo_import.cell_postal_code")
        with (
            args.csv.open("rb") as f,
            cur.copy(
                "COPY geo_import.cell_postal_code (h3_cell, postal_code, address_count) "
                "FROM STDIN WITH (FORMAT csv, HEADER true)"
            ) as copy,
        ):
            while chunk := f.read(1 << 16):
                copy.write(chunk)
        cur.execute("UPDATE ref.zone_h3_cell SET postal_code = NULL")
        cur.execute("""
            UPDATE ref.zone_h3_cell AS z
            SET postal_code = p.postal_code
            FROM geo_import.cell_postal_code AS p
            WHERE p.h3_cell = z.h3_cell
        """)
        cur.execute("SELECT count(*) FROM ref.zone_h3_cell WHERE population > 0 AND postal_code IS NULL")
        (missing,) = cur.fetchone()
        if missing:
            raise SystemExit(f"{missing} populated cells have no postal code; rebuild geo/derived/postal_codes.csv")
        cur.execute("""
            SELECT count(*), count(DISTINCT postal_code),
                   round(100.0 * count(*) FILTER (WHERE address_count > 0) / count(*), 1)
            FROM geo_import.cell_postal_code
        """)
        cells, codes, with_addresses = cur.fetchone()
    print(f"postal codes: {cells} cells, {codes} distinct codes, {with_addresses}% of cells with own addresses")


if __name__ == "__main__":
    main()
