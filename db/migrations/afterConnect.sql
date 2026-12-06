-- Flyway runs this callback on each new connection, before any migration.
-- A migration that waits for a lock fails after 10 seconds instead of blocking
-- every query that queues up behind it.
SET lock_timeout = '10s';
