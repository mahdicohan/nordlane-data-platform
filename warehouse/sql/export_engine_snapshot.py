"""Write the DuckDB results that the BigQuery report compares against.

Data Studio reads BigQuery only, so the engine comparison page cannot query the local
DuckDB file. This script reads two reporting tables from that file (read-only) and
writes them to the dbt seed engine_snapshot.csv: approximate and exact values from
rpt_approx_vs_exact, and the monthly totals from rpt_reconciliation. dbt loads the seed
to BigQuery, where rpt_engine_comparison puts both engines side by side.

The seed is a snapshot: it holds DuckDB's values on the export date. Run it after a
full local build (task dbt:build), then build the seed and the model on BigQuery.

Run from warehouse/dbt (task bi:engine-snapshot).
"""

import argparse
import csv
import os
import sys
from datetime import date
from pathlib import Path

import duckdb

RECONCILIATION_MEASURES = [
    "parcels_planned",
    "delivered_parcels",
    "first_attempts",
    "windowed_first_attempts",
    "on_time_first_attempts",
    "returned_parcels",
    "tours",
    "stops",
    "realised_revenue_sek",
    "total_cost_sek",
]

QUERY = f"""
    select 'approx_vs_exact' as check_group, month_key, measure, 'approximate' as value_kind,
           cast(approximate_value as double) as value
    from nordlane_reporting.rpt_approx_vs_exact
    union all
    select 'approx_vs_exact', month_key, measure, 'exact', cast(exact_value as double)
    from nordlane_reporting.rpt_approx_vs_exact
    union all
    select 'reconciliation', month_key, measure, 'total', value
    from (
        select month_key, {", ".join(f"cast({m} as double) as {m}" for m in RECONCILIATION_MEASURES)}
        from nordlane_reporting.rpt_reconciliation
    )
    unpivot (value for measure in ({", ".join(RECONCILIATION_MEASURES)}))
    order by check_group, measure, value_kind, month_key
"""


def number(value: float) -> str:
    """Whole numbers without a decimal point, other values to 6 decimals."""
    if value == int(value):
        return str(int(value))
    return f"{value:.6f}".rstrip("0")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--database", default=os.environ.get("DUCKDB_PATH", "nordlane.duckdb"))
    parser.add_argument("--out", default="seeds/engine_snapshot.csv")
    args = parser.parse_args()

    if not Path(args.database).exists():
        sys.exit(f"{args.database} not found; run task dbt:build first")
    with duckdb.connect(args.database, read_only=True) as con:
        rows = con.sql(QUERY).fetchall()
    if not rows:
        sys.exit("no rows: build rpt_approx_vs_exact and rpt_reconciliation first")

    exported_on = date.today().isoformat()
    with open(args.out, "w", newline="", encoding="utf-8") as f:
        writer = csv.writer(f, lineterminator="\n")
        writer.writerow(["check_group", "month_key", "measure", "value_kind", "value", "exported_on"])
        for check_group, month_key, measure, value_kind, value in rows:
            writer.writerow([check_group, month_key, measure, value_kind, number(value), exported_on])
    months = sorted({r[1] for r in rows})
    print(f"wrote {len(rows)} rows ({months[0]} to {months[-1]}) to {args.out}")


if __name__ == "__main__":
    main()
