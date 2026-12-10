# ADR-0009: Raw parcel event log, cleaned in the warehouse

- **Status:** Accepted
- **Date:** 2026-12-10

## Context
Retailer systems, hub scanners, courier apps and lockers send status events. Courier phones lose coverage and send events hours later, devices retry when an acknowledgement is lost, and events of one parcel can arrive in a different order than they happened. Tracking pages, SLA reports and ETA analysis all read these events, and a backfill must be able to rebuild them. The generator reproduces these effects (late 1.5%, out of order 0.5%, duplicates 0.3% of events) so the pipelines are tested against them.

## Options considered

| Option | Pros | Cons |
|---|---|---|
| Clean on write: unique `event_id` with `ON CONFLICT DO NOTHING`, partitioned by event time | Consumers see clean data; no dedup logic downstream | The database decides what a duplicate is, and that rule cannot be changed for old data; late events write into old partitions; a unique index on a partitioned table must include the partition key, so it cannot enforce uniqueness of `event_id` alone |
| Append-only log partitioned by ingestion time, cleaned in warehouse staging | Nothing is ever rejected; the log shows what arrived when, so late and duplicate events can be measured; new rows always go to the newest partition; incremental exports read by `ingested_at` | Every consumer must read the cleaned staging model, not the raw table; incremental models need a lookback window for late events |
| Only the current state in `ops.parcel`, no event history | Smallest storage | No history for tracking or ETA analysis; no way to replay or audit |

## Decision
Append-only `ops.parcel_event`, monthly partitions by `ingested_at` (pg_partman), no unique constraint and no foreign key. Deduplication by `event_id` and ordering by `event_time` (then `device_sequence`) happen in the warehouse staging layer.

## Consequences
- Measured on the generated log: 1.53% of events arrive more than one hour late, 0.84% arrive after a later event of the same parcel (late events add to the 0.5% out-of-order rate), and 0.30% are extra copies.
- Event times are trusted for ordering, arrival times only for incremental loading. Courier app events carry `device_sequence`, a counter per tour, for ties in event time.
- Incremental warehouse models must reprocess a window of past event dates, because about 1.5% of events arrive hours late.
- The generated data is cut at the end of the data window (midnight at the start of 1 February 2026): events that would arrive later are not in the log, returns of late-January deliveries are partly missing, and some locker parcels are still in the locker.
- 12,969,462 events for 2.3 million parcels; `task gen:events` takes about 13 minutes on a laptop. Old months can be detached and archived per partition.
- **At 100x volume we would change:** write events to a log broker (Redpanda or Kafka) first and load the database and the lake from there, deduplicate with keyed state in the stream or in the lake, and partition by day instead of month.
