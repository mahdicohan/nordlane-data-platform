-- Login users of the services. Passwords come from .env through environment variables
-- (task db:logins), so they are never stored in Git, in the migrations or in a command
-- line. Safe to run again: it only resets passwords.
\set ON_ERROR_STOP on
\getenv export_password EXPORT_DB_PASSWORD
\getenv airflow_password AIRFLOW_DB_PASSWORD
\getenv metabase_password METABASE_DB_PASSWORD

SELECT 'CREATE ROLE nordlane_export LOGIN'
WHERE NOT EXISTS (SELECT FROM pg_catalog.pg_roles WHERE rolname = 'nordlane_export')
\gexec

ALTER ROLE nordlane_export PASSWORD :'export_password';
GRANT nordlane_exporter TO nordlane_export;
-- A runaway export query should not hold the database for hours.
ALTER ROLE nordlane_export SET statement_timeout = '10min';

-- Airflow keeps its metadata (DAG runs, task states) in its own database on the same
-- server. Its login owns only that database and has no grants on the nordlane schemas.
SELECT 'CREATE ROLE nordlane_airflow LOGIN'
WHERE NOT EXISTS (SELECT FROM pg_catalog.pg_roles WHERE rolname = 'nordlane_airflow')
\gexec

ALTER ROLE nordlane_airflow PASSWORD :'airflow_password';

SELECT 'CREATE DATABASE airflow OWNER nordlane_airflow'
WHERE NOT EXISTS (SELECT FROM pg_catalog.pg_database WHERE datname = 'airflow')
\gexec

REVOKE CONNECT ON DATABASE airflow FROM PUBLIC;

-- Metabase keeps its questions, dashboards and users in its own database, like Airflow.
SELECT 'CREATE ROLE nordlane_metabase LOGIN'
WHERE NOT EXISTS (SELECT FROM pg_catalog.pg_roles WHERE rolname = 'nordlane_metabase')
\gexec

ALTER ROLE nordlane_metabase PASSWORD :'metabase_password';

SELECT 'CREATE DATABASE metabase OWNER nordlane_metabase'
WHERE NOT EXISTS (SELECT FROM pg_catalog.pg_database WHERE datname = 'metabase')
\gexec

REVOKE CONNECT ON DATABASE metabase FROM PUBLIC;
