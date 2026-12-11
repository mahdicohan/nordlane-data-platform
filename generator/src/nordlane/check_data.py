"""Check the generated data against the company profile.

Normal-day KPIs must lie inside kpi_sanity_ranges, and every story in story_checks must
show in the data (generator/sql/check_*.sql). Exits with status 1 if a check fails, so
the build stops. Connection settings come from the standard PG* environment variables.
"""

import argparse
import sys
from pathlib import Path

import psycopg

from nordlane.checks import evaluate, kpi_parameters, normal_days, story_parameters
from nordlane.profile import add_profile_arguments, load_profile

SQL_DIR = Path(__file__).resolve().parents[2] / "sql"


def report(title: str, results: list[tuple[str, float | None, str, bool]], skipped: set[str]) -> bool:
    print(title)
    for name, value, limits, passed in results:
        shown = f"{value:10.3f}" if value is not None else f"{'-':>10}"
        status = "skipped" if name in skipped else "ok" if passed else "FAILED"
        print(f"  {name:<34}{shown}   {limits:<14}{status}")
    return all(passed for *_, passed in results)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    add_profile_arguments(parser)
    args = parser.parse_args()
    profile = load_profile(args.config, args.end_date)

    period = normal_days(profile)
    if period is None:
        sys.exit("no normal days in the generated window, nothing to check")
    story_params, skipped = story_parameters(profile)
    with psycopg.connect() as conn, conn.cursor() as cur:
        cur.execute((SQL_DIR / "check_kpis.sql").read_text(encoding="utf-8"), kpi_parameters(profile, period))
        kpis = dict(cur.fetchall())
        cur.execute((SQL_DIR / "check_stories.sql").read_text(encoding="utf-8"), story_params)
        stories = dict(cur.fetchall())

    kpis_ok = report(f"normal-day KPIs, weekdays {period[0]} to {period[1]}:",
                     evaluate(kpis, profile["kpi_sanity_ranges"]), set())
    stories_ok = report("stories:", evaluate(stories, profile["story_checks"], skipped), skipped)
    if not (kpis_ok and stories_ok):
        sys.exit("data checks failed")


if __name__ == "__main__":
    main()
