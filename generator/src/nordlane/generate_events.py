"""Generate locker collections, returns and the parcel event log.

Runs after the operations simulation. Recipients collect locker parcels, some delivered
parcels are returned, and every step of every parcel becomes a status event with an
ingestion time; some events arrive late, out of order or twice (generator/sql/events_*.sql).
Replaces all returns and events. Connection settings come from the standard PG*
environment variables.
"""

import argparse
import time
from datetime import UTC, date, datetime
from pathlib import Path

import psycopg

from nordlane.events import event_parameters, month_ranges, return_rates
from nordlane.profile import add_profile_arguments, load_profile

SQL_DIR = Path(__file__).resolve().parents[2] / "sql"

PREPARE_LOAD = """
    CREATE INDEX ON event_stage (ingested_at);
    -- Counter of the courier app on each tour, in the order the events happened.
    DROP TABLE IF EXISTS pg_temp.device_sequence;
    CREATE TEMP TABLE device_sequence AS
    SELECT stage_id,
           row_number() OVER (PARTITION BY tour_id ORDER BY event_time, tracking_code, event_type)::integer AS seq
    FROM event_stage
    WHERE tour_id IS NOT NULL;
    ALTER TABLE device_sequence ADD PRIMARY KEY (stage_id);
    ANALYZE event_stage;
    ANALYZE device_sequence;
"""

SUMMARY = {
    "parcel status": """
        SELECT status, count(*) FROM ops.parcel GROUP BY status ORDER BY 2 DESC
    """,
    "locker parcels": """
        SELECT 'collected, median hours in locker',
               round(percentile_cont(0.5) WITHIN GROUP (
                   ORDER BY extract(epoch FROM collected_at - delivered_at) / 3600)::numeric, 1)
        FROM ops.parcel WHERE status = 'collected'
        UNION ALL
        SELECT 'not collected within hold days, % of locker deliveries',
               round(100.0 * count(*) FILTER (WHERE status = 'returned_to_retailer')
                     / nullif(count(*), 0), 2)
        FROM ops.parcel WHERE delivered_at IS NOT NULL AND (status <> 'delivered')
    """,
    "return rate % by segment, outbound delivered Oct / Dec": """
        SELECT rt.segment_code,
               round(100.0 * count(pr.return_id) FILTER (WHERE p.delivered_at < '2025-11-01')
                     / nullif(count(*) FILTER (WHERE p.delivered_at < '2025-11-01'), 0), 1) AS oct,
               round(100.0 * count(pr.return_id) FILTER (WHERE p.delivered_at >= '2025-12-01')
                     / nullif(count(*) FILTER (WHERE p.delivered_at >= '2025-12-01'), 0), 1) AS dec
        FROM ops.parcel AS p
        JOIN ref.retailer AS rt USING (retailer_id)
        LEFT JOIN ops.parcel_return AS pr USING (parcel_id)
        WHERE p.status IN ('delivered', 'collected')
          AND p.delivered_at >= '2025-10-01' AND p.delivered_at < '2026-01-01'
          AND NOT (p.delivered_at >= '2025-11-01' AND p.delivered_at < '2025-12-01')
        GROUP BY rt.segment_code ORDER BY 1
    """,
    "fashion return requests per week": """
        SELECT to_char(date_trunc('week', pr.requested_at AT TIME ZONE 'Europe/Stockholm'), 'YYYY-MM-DD'),
               count(*)
        FROM ops.parcel_return AS pr
        JOIN ops.parcel AS p USING (parcel_id)
        JOIN ref.retailer AS rt USING (retailer_id)
        WHERE rt.segment_code = 'fashion' AND pr.requested_at >= '2025-12-08' AND pr.requested_at < '2026-01-26'
        GROUP BY 1 ORDER BY 1
    """,
    "events by type": """
        SELECT event_type, count(*) FROM ops.parcel_event GROUP BY event_type ORDER BY 2 DESC
    """,
    "event log noise": """
        WITH ordered AS (
            SELECT tracking_code, event_time, ingested_at,
                   max(event_time) OVER (PARTITION BY tracking_code ORDER BY ingest_id
                                         ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING) AS latest_before
            FROM ops.parcel_event
        )
        SELECT 'events', count(*)::numeric FROM ops.parcel_event
        UNION ALL
        SELECT 'arrived more than 1 hour late, %',
               round(100.0 * count(*) FILTER (WHERE ingested_at - event_time > interval '1 hour') / count(*), 2)
        FROM ops.parcel_event
        UNION ALL
        SELECT 'arrived after a later event of the parcel, %',
               round(100.0 * count(*) FILTER (WHERE event_time < latest_before) / count(*), 2)
        FROM ordered
        UNION ALL
        SELECT 'extra copies of an event_id, %',
               round(100.0 * (count(*) - count(DISTINCT event_id)) / count(*), 2)
        FROM ops.parcel_event
    """,
}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    add_profile_arguments(parser)
    args = parser.parse_args()

    profile = load_profile(args.config, args.end_date)
    params = event_parameters(profile)
    rates = return_rates(profile)
    started = time.monotonic()

    with psycopg.connect() as conn, conn.cursor() as cur:
        cur.execute("DELETE FROM gen.event_parameter")
        cur.execute("DELETE FROM gen.return_rate")
        cur.execute(
            f"INSERT INTO gen.event_parameter ({', '.join(params)}) VALUES ({', '.join(['%s'] * len(params))})",
            list(params.values()),
        )
        cur.executemany("INSERT INTO gen.return_rate VALUES (%s, %s)", rates)
        cur.execute((SQL_DIR / "events_outcomes.sql").read_text(encoding="utf-8"))
        conn.commit()
        print(f"locker collections and returns, {time.monotonic() - started:.0f} s")

        build_sql = (SQL_DIR / "events_build.sql").read_text(encoding="utf-8")
        cur.execute("SELECT min(planned_delivery_date), max(planned_delivery_date) FROM ops.parcel")
        first, last = cur.fetchone()
        for from_date, to_date in month_ranges(first, last):
            cur.execute("TRUNCATE parcel_chunk")
            cur.execute("INSERT INTO parcel_chunk VALUES (%s, %s)", (from_date, to_date))
            cur.execute(build_sql)
            print(f"events of parcels planned {from_date:%Y-%m}: {cur.rowcount:,}, {time.monotonic() - started:.0f} s")
        conn.commit()

        cur.execute(PREPARE_LOAD)
        load_sql = (SQL_DIR / "events_load.sql").read_text(encoding="utf-8")
        # Partitions are months in UTC, so the load goes month by month in UTC too.
        cur.execute("SELECT (min(ingested_at) AT TIME ZONE 'UTC')::date FROM event_stage")
        (first_ingest,) = cur.fetchone()
        last_day = date.fromisoformat(profile["generator"]["end_date"])
        for from_date, to_date in month_ranges(first_ingest, last_day):
            cur.execute("TRUNCATE ingest_month")
            cur.execute(
                "INSERT INTO ingest_month VALUES (%s, %s)",
                (
                    datetime(from_date.year, from_date.month, 1, tzinfo=UTC),
                    datetime(to_date.year, to_date.month, 1, tzinfo=UTC),
                ),
            )
            cur.execute(load_sql)
            conn.commit()
            print(f"events ingested {from_date:%Y-%m}: {cur.rowcount:,}, {time.monotonic() - started:.0f} s")

        cur.execute("ANALYZE ops.parcel; ANALYZE ops.parcel_return; ANALYZE ops.parcel_event")
        conn.commit()
        for title, sql in SUMMARY.items():
            cur.execute(sql)
            print(f"{title}:")
            for row in cur.fetchall():
                print("  " + "  ".join(f"{v:,}" if isinstance(v, int) else str(v) for v in row))


if __name__ == "__main__":
    main()
