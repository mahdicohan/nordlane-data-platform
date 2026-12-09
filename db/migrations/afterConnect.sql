-- Flyway runs this callback on each new connection, before any migration.
-- A migration that waits for a lock fails after 10 seconds instead of blocking
-- every query that queues up behind it.
SET lock_timeout = '10s';

-- Migrations always run in UTC, whatever the client's time zone. Time-based objects
-- created here, such as the monthly partitions of ops.parcel_event, then start at
-- midnight UTC in every environment.
SET timezone = 'UTC';
