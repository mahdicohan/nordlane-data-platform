-- Rules the generated data must follow (task gen:test, after task gen:build). These are
-- consistency rules between tables that constraints cannot express.
-- Runs in one transaction that is rolled back; pgTAP is installed only for the test.
\set ON_ERROR_STOP on
\set QUIET on
BEGIN;
CREATE SCHEMA tap;
CREATE EXTENSION pgtap SCHEMA tap;
SET search_path = tap, public;

SELECT plan(15);

SELECT isnt_empty('SELECT 1 FROM ops.parcel', 'parcels were generated');

-- Parcels and attempts
SELECT is_empty(
    $$SELECT p.parcel_id FROM ops.parcel AS p
      WHERE p.status IN ('delivered', 'in_locker', 'collected')
        AND NOT EXISTS (SELECT 1 FROM ops.delivery_attempt AS a
                        WHERE a.parcel_id = p.parcel_id AND a.outcome = 'delivered'
                          AND a.attempted_at = p.delivered_at)$$,
    'every delivered parcel has a successful attempt at its delivery time');

SELECT is_empty(
    $$SELECT parcel_id FROM ops.delivery_attempt WHERE outcome = 'delivered'
      GROUP BY parcel_id HAVING count(*) > 1$$,
    'no parcel is delivered twice');

SELECT is_empty(
    $$SELECT a.attempt_id FROM ops.delivery_attempt AS a
      WHERE a.attempt_number > 1
        AND NOT EXISTS (SELECT 1 FROM ops.delivery_attempt AS prev
                        WHERE prev.parcel_id = a.parcel_id AND prev.attempt_number = a.attempt_number - 1
                          AND prev.outcome = 'failed' AND prev.attempted_at < a.attempted_at)$$,
    'a further attempt follows an earlier failed attempt');

-- Tours and stops
SELECT is_empty(
    $$SELECT s.stop_id FROM ops.stop AS s
      JOIN ops.tour AS t USING (tour_id)
      LEFT JOIN ops.recipient AS r ON r.recipient_id = s.recipient_id
      LEFT JOIN ref.locker AS l ON l.locker_id = s.locker_id
      WHERE coalesce(r.zone_id, l.zone_id) <> t.zone_id$$,
    'every stop lies in the zone of its tour');

SELECT is_empty(
    $$SELECT s.stop_id FROM ops.stop AS s
      JOIN ops.tour AS t USING (tour_id)
      WHERE s.arrived_at < t.started_at OR s.departed_at > t.ended_at$$,
    'stops are served between the start and the end of their tour');

SELECT is_empty(
    $$SELECT stop_id FROM (
          SELECT stop_id, arrived_at,
                 lag(departed_at) OVER (PARTITION BY tour_id ORDER BY stop_sequence) AS previous_departure
          FROM ops.stop) AS s
      -- Times are stored to the microsecond; a stop at the same place as the previous one
      -- can round to 1 microsecond before it.
      WHERE arrived_at < previous_departure - interval '1 millisecond'$$,
    'stops are served in their sequence: each after the previous one is finished');

SELECT is_empty(
    $$SELECT t.tour_id FROM ops.tour AS t
      JOIN ref.courier AS c USING (courier_id)
      WHERE c.hired_on > t.tour_date OR c.left_on <= t.tour_date$$,
    'couriers only drive tours while they are employed');

-- Returns
SELECT is_empty(
    $$SELECT pr.return_id FROM ops.parcel_return AS pr
      JOIN ops.parcel AS p USING (parcel_id)
      WHERE p.status NOT IN ('delivered', 'collected')
         OR pr.requested_at <= coalesce(p.collected_at, p.delivered_at)$$,
    'returns are requested only after the recipient received the parcel');

-- Event log
SELECT is_empty(
    $$SELECT 1 FROM ops.parcel_event_default LIMIT 1$$,
    'no event falls outside the monthly partitions');

SELECT is_empty(
    $$SELECT 1 FROM ops.parcel_event AS e
      WHERE NOT EXISTS (SELECT 1 FROM ops.parcel AS p WHERE p.tracking_code = e.tracking_code)
      LIMIT 1$$,
    'every event belongs to a parcel');

SELECT is_empty(
    $$SELECT 1 FROM ops.parcel_event WHERE ingested_at < event_time LIMIT 1$$,
    'no event is ingested before it happened');

SELECT is_empty(
    $$SELECT event_id FROM ops.parcel_event
      GROUP BY event_id HAVING count(DISTINCT (tracking_code, event_type, event_time)) > 1$$,
    'copies of an event_id describe the same event');

SELECT is_empty(
    $$SELECT tracking_code FROM (
          SELECT tracking_code,
                 min(event_time) FILTER (WHERE event_type = 'booked') AS booked,
                 min(event_time) FILTER (WHERE event_type = 'received_at_hub') AS received,
                 min(event_time) FILTER (WHERE event_type = 'sorted') AS sorted,
                 min(event_time) FILTER (WHERE event_type = 'out_for_delivery') AS out_for_delivery,
                 min(event_time) FILTER (WHERE event_type IN ('delivered', 'placed_in_locker', 'delivery_failed'))
                     AS first_outcome
          FROM ops.parcel_event
          GROUP BY tracking_code) AS f
      WHERE booked >= received OR received >= sorted OR sorted >= out_for_delivery
         OR out_for_delivery > first_outcome$$,
    'events of a parcel happen in process order: booked, received, sorted, out for delivery, outcome');

SELECT is_empty(
    $$SELECT 1 FROM ops.parcel_event AS e
      WHERE e.event_type IN ('delivered', 'placed_in_locker')
        AND NOT EXISTS (SELECT 1 FROM ops.delivery_attempt AS a
                        JOIN ops.parcel AS p USING (parcel_id)
                        WHERE p.tracking_code = e.tracking_code AND a.outcome = 'delivered'
                          AND a.attempted_at = e.event_time)
      LIMIT 1$$,
    'every delivery event matches a successful attempt');

SELECT * FROM finish(true);
ROLLBACK;
