"""Simulate delivery operations day by day for the generated parcels.

For each operating day: collect the parcels due (first attempts and re-deliveries), plan
tours per zone and wave with the capacity planner, then build tours, stops, times and
delivery attempts in SQL (generator/sql/simulate_day_*.sql). Days run in order because a
failed attempt becomes the next day's work. Replaces all tours, stops and attempts, and
clears returns and events, which are built from them (task gen:events).
Connection settings come from the standard PG* environment variables.
"""

import argparse
import csv
import time
from datetime import date, timedelta
from pathlib import Path

import psycopg
import yaml

from nordlane.capacity import plan_wave
from nordlane.demand import daily_parcels
from nordlane.fleet import couriers_on_duty
from nordlane.operations import day_conditions, delivery_parameters, failure_reasons, operating_days, story_rules

SQL_DIR = Path(__file__).resolve().parents[2] / "sql"

KPI = """
    WITH normal_day AS (
        -- September and October weekdays: no campaigns, season factor at most 1.00.
        SELECT d FROM generate_series(%(start)s::date, '2025-10-31'::date, interval '1 day') AS g(d)
        WHERE extract(isodow FROM d) <= 5
    ),
    first_home AS (
        SELECT (a.attempted_at BETWEEN p.window_start AND p.window_end) AS on_time
        FROM ops.delivery_attempt AS a
        JOIN ops.parcel AS p USING (parcel_id)
        JOIN ops.stop AS s USING (stop_id)
        WHERE a.attempt_number = 1 AND s.recipient_id IS NOT NULL AND p.window_start IS NOT NULL
          AND p.planned_delivery_date IN (SELECT d FROM normal_day)
    ),
    first_attempt AS (
        SELECT (a.outcome = 'delivered') AS ok
        FROM ops.delivery_attempt AS a
        JOIN ops.parcel AS p USING (parcel_id)
        WHERE a.attempt_number = 1 AND p.planned_delivery_date IN (SELECT d FROM normal_day)
    ),
    tour_hours AS (
        -- Courier productivity on home routes: evening tours. Day tours fill lockers,
        -- with few stops and long drives, and are measured by parcels instead.
        SELECT t.vehicle_type_code, count(s.stop_id) AS stops,
               extract(epoch FROM t.ended_at - t.started_at) / 3600 AS hours
        FROM ops.tour AS t JOIN ops.stop AS s USING (tour_id)
        WHERE t.tour_date IN (SELECT d FROM normal_day) AND t.wave = 'evening'
        GROUP BY t.tour_id
    ),
    eta AS (
        SELECT abs(extract(epoch FROM s.arrived_at - s.planned_arrival)) / 60 AS minutes
        FROM ops.stop AS s JOIN ops.tour AS t USING (tour_id)
        WHERE t.tour_date IN (SELECT d FROM normal_day)
    ),
    delivered AS (
        SELECT vt.zero_tailpipe
        FROM ops.delivery_attempt AS a
        JOIN ops.stop AS s USING (stop_id) JOIN ops.tour AS t USING (tour_id)
        JOIN ref.vehicle_type AS vt ON vt.vehicle_type_code = t.vehicle_type_code
        WHERE a.outcome = 'delivered' AND t.tour_date IN (SELECT d FROM normal_day)
    )
    SELECT 'on_time_rate', avg(on_time::int)::float FROM first_home
    UNION ALL SELECT 'first_attempt_success_rate', avg(ok::int)::float FROM first_attempt
    UNION ALL SELECT 'stops_per_route_hour_van', sum(stops) / sum(hours) FROM tour_hours WHERE vehicle_type_code = 'electric_van'
    UNION ALL SELECT 'stops_per_route_hour_bike', sum(stops) / sum(hours) FROM tour_hours WHERE vehicle_type_code = 'cargo_bike'
    UNION ALL SELECT 'eta_error_p50_minutes', percentile_cont(0.5) WITHIN GROUP (ORDER BY minutes) FROM eta
    UNION ALL SELECT 'eta_error_p90_minutes', percentile_cont(0.9) WITHIN GROUP (ORDER BY minutes) FROM eta
    UNION ALL SELECT 'zero_tailpipe_share', avg(zero_tailpipe::int)::float FROM delivered
"""

STORY = """
    SELECT p.planned_delivery_date, coalesce(z.zone_code, 'all') AS zone,
           round(100 * avg((a.attempted_at BETWEEN p.window_start AND p.window_end)::int), 1) AS on_time_pct,
           count(*) AS parcels
    FROM ops.delivery_attempt AS a
    JOIN ops.parcel AS p USING (parcel_id)
    JOIN ops.recipient AS r USING (recipient_id)
    JOIN ref.zone AS z USING (zone_id)
    WHERE a.attempt_number = 1 AND p.window_start IS NOT NULL
      AND p.planned_delivery_date IN ('2025-11-21', '2025-11-28', '2026-01-02', '2026-01-09')
    GROUP BY GROUPING SETS ((p.planned_delivery_date), (p.planned_delivery_date, z.zone_code))
    HAVING z.zone_code IS NULL OR z.zone_code = %(zone)s
    ORDER BY 1, 2
"""


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config", type=Path, required=True)
    parser.add_argument("--travel", type=Path, required=True)
    parser.add_argument("--weather", type=Path, required=True)
    args = parser.parse_args()

    profile = yaml.safe_load(args.config.read_text(encoding="utf-8"))
    fleet = profile["fleet"]
    on_duty = couriers_on_duty(profile)
    story = profile["stories"]["black_friday_zone_overload"]
    days = operating_days(daily_parcels(profile))
    due_sql = (SQL_DIR / "simulate_day_due.sql").read_text(encoding="utf-8")
    routes_sql = (SQL_DIR / "simulate_day_routes.sql").read_text(encoding="utf-8")
    params = delivery_parameters(profile)
    with args.travel.open(encoding="utf-8", newline="") as f:
        travel = [(r["zone_code"], r["detour_factor"], r["road_speed_kmh"]) for r in csv.DictReader(f)]

    with psycopg.connect() as conn, conn.cursor() as cur:
        cur.execute("SELECT zone_code, zone_id, home_hub_code FROM ref.zone")
        zone_rows = cur.fetchall()
        zone_id = {code: zid for code, zid, _ in zone_rows}
        zone_code = {zid: code for code, zid, _ in zone_rows}
        zone_hub = {code: hub for code, _, hub in zone_rows}

        # Start from the generated parcels: no tours, no attempts, original lockers. Returns
        # and events describe the old simulation, so they go too.
        cur.execute("TRUNCATE ops.tour, ops.stop, ops.delivery_attempt, ops.parcel_return, ops.parcel_event "
                    "RESTART IDENTITY CASCADE")
        cur.execute("""
            UPDATE ops.parcel AS p
            SET status = 'booked', delivered_at = NULL, collected_at = NULL,
                locker_id = CASE WHEN p.service_code = 'locker' THEN (
                    SELECT l.locker_id FROM ref.locker AS l JOIN ops.recipient AS r ON r.recipient_id = p.recipient_id
                    ORDER BY l.geom <-> r.geom LIMIT 1) END
        """)
        for table in ("delivery_parameter", "zone_travel", "day_condition", "failure_reason",
                      "sim_day", "attempt_queue", "day_plan"):
            cur.execute(f"DELETE FROM gen.{table}")
        cur.execute(f"INSERT INTO gen.delivery_parameter ({', '.join(params)}) "
                    f"VALUES ({', '.join(['%s'] * len(params))})", list(params.values()))
        cur.executemany("INSERT INTO gen.zone_travel VALUES (%s, %s, %s)",
                        [(zone_id[z], d, s) for z, d, s in travel])
        cur.executemany("INSERT INTO gen.day_condition VALUES (%s, %s, %s, %s, %s)",
                        day_conditions(args.weather, profile))
        cur.executemany("INSERT INTO gen.failure_reason VALUES (%s, %s, %s)", failure_reasons(profile))
        cur.execute("""
            INSERT INTO gen.attempt_queue (parcel_id, due_date, attempt_number, target, locker_id)
            SELECT parcel_id, planned_delivery_date, 1,
                   CASE WHEN service_code = 'locker' THEN 'locker' ELSE 'home' END,
                   CASE WHEN service_code = 'locker' THEN locker_id END
            FROM ops.parcel
        """)
        cur.execute("INSERT INTO gen.sim_day (day, next_day) VALUES (%s, %s)", days[0])
        conn.commit()
        cur.execute("ANALYZE gen.attempt_queue; ANALYZE ops.parcel")

        started = time.monotonic()
        partners_by_day: dict[date, int] = {}
        for number, (day, next_day) in enumerate(days, start=1):
            cur.execute("UPDATE gen.sim_day SET day = %s, next_day = %s", (day, next_day))
            cur.execute(due_sql)
            cur.execute("SELECT wave, zone_id, count(*) FROM due GROUP BY wave, zone_id")
            due = {}
            for wave, zid, n in cur.fetchall():
                due.setdefault(wave, {})[zone_code[zid]] = n

            caps_by_wave, no_partners = {}, set()
            if day == date.fromisoformat(story["date"]):
                cur.execute("""
                    SELECT wave, count(*) FROM ops.tour
                    WHERE tour_date = %s AND zone_id = %s AND vehicle_code IS NOT NULL GROUP BY wave
                """, (day - timedelta(days=7), zone_id[story["zone_code"]]))
                caps_by_wave, no_partners = story_rules(profile, day, dict(cur.fetchall()))

            partners_left = fleet["partner_van"]["max_per_day"]
            plan_rows = []
            # Evening first: its windows are time-critical, so it gets partner vans first.
            for wave in ("evening", "day"):
                if wave not in due:
                    continue
                caps = {story["zone_code"]: caps_by_wave[wave]} if wave in caps_by_wave else {}
                plan, used = plan_wave(wave, due[wave], zone_hub, fleet, on_duty, partners_left,
                                       own_tour_caps=caps, no_partner_zones=no_partners)
                partners_left -= used
                plan_rows += [(wave, zone_id[t.zone_code], t.vehicle_type, t.tours, t.parcels) for t in plan]
            partners_by_day[day] = fleet["partner_van"]["max_per_day"] - partners_left

            cur.execute("DELETE FROM gen.day_plan")
            cur.executemany("INSERT INTO gen.day_plan VALUES (%s, %s, %s, %s, %s)", plan_rows)
            cur.execute(routes_sql)
            conn.commit()
            if number % 10 == 0 or number == len(days):
                # The tables grow from empty; fresh statistics keep the query plans good.
                cur.execute("ANALYZE ops.tour; ANALYZE ops.stop; ANALYZE ops.delivery_attempt; "
                            "ANALYZE gen.attempt_queue")
                conn.commit()
                print(f"{number}/{len(days)} days, {day}, {time.monotonic() - started:.0f} s")

        cur.execute("ANALYZE ops.tour; ANALYZE ops.stop; ANALYZE ops.delivery_attempt")
        cur.execute("SELECT status, count(*) FROM ops.parcel GROUP BY status ORDER BY 2 DESC")
        statuses = cur.fetchall()
        cur.execute("SELECT count(*) FROM ops.tour")
        (tours,) = cur.fetchone()
        cur.execute(KPI, {"start": profile["generator"]["start_date"]})
        kpis = cur.fetchall()
        cur.execute(STORY, {"zone": story["zone_code"]})
        stories = cur.fetchall()

    ranges = profile["kpi_sanity_ranges"]
    print(f"tours: {tours:,}; parcel status: " + ", ".join(f"{s} {n:,}" for s, n in statuses))
    print("normal-day KPIs (Sep-Oct weekdays):")
    for name, value in kpis:
        r = ranges[name]
        flag = "ok" if value is not None and r["min"] <= value <= r["max"] else "OUT OF RANGE"
        print(f"  {name:<30}{value:>8.3f}   range {r['min']} to {r['max']}   {flag}")
    print("partner tours, Black Friday week: "
          + ", ".join(f"{d:%a %d} {partners_by_day.get(d, 0)}" for d in
                      (date(2025, 11, 24) + timedelta(days=i) for i in range(8))))
    print("first-attempt on-time %, home deliveries with a window:")
    for day, zone, pct, n in stories:
        print(f"  {day}  {zone:<4}  {pct:>5}%  ({n:,} parcels)")


if __name__ == "__main__":
    main()
