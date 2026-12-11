-- Login users of the services. Passwords come from .env through environment variables
-- (task db:logins), so they are never stored in Git, in the migrations or in a command
-- line. Safe to run again: it only resets passwords.
\set ON_ERROR_STOP on
\getenv export_password EXPORT_DB_PASSWORD

SELECT 'CREATE ROLE nordlane_export LOGIN'
WHERE NOT EXISTS (SELECT FROM pg_catalog.pg_roles WHERE rolname = 'nordlane_export')
\gexec

ALTER ROLE nordlane_export PASSWORD :'export_password';
GRANT nordlane_exporter TO nordlane_export;
-- A runaway export query should not hold the database for hours.
ALTER ROLE nordlane_export SET statement_timeout = '10min';
