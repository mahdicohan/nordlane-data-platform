# ADR-0014: Airflow 3 with Cosmos for orchestration

- **Status:** Accepted
- **Date:** 2026-12-14

## Context
The pipeline has three steps that must run in order and be safe to repeat: export the operational data to the lake (Lambda), load new files into BigQuery, and build and test the dbt project. BigQuery is the main warehouse; DuckDB is the local warehouse that needs no account, and both get dashboards. The pipeline must also run on a machine without a Google account. Everything runs on a laptop with 8 GB for Docker.

## Options considered

| Option | Pros | Cons |
|---|---|---|
| Airflow 3 with Cosmos | Most common orchestrator in job postings; Cosmos turns each dbt model into a task with its tests, so one failed model can be retried; branching, pools and retries built in | Several components to run; DAG code is task-centred, data assets are an add-on |
| Dagster with dagster-dbt | Asset-centred: dbt models, lake files and tables are one graph; strong local development experience | Less common in the job market we target; a second way of thinking for the team |
| Task (Taskfile) plus cron | Already used for builds; nothing new to run | No UI, no retries per step, no run history, no alerting |

## Decision
Airflow 3.4.1 with Cosmos 1.16.0 in one image (`infra/airflow`), run as separate api-server, scheduler and dag-processor containers with the LocalExecutor, metadata in its own `airflow` database on the existing PostgreSQL server. dbt and the lake/BigQuery tools are installed in their own virtual environments from the repository's `uv.lock` files, so their versions match local runs and CI and do not conflict with Airflow's dependencies.

The DAG `nordlane_daily` exports through the Lambda on LocalStack, then builds the same dbt project on DuckDB on every run, and on BigQuery as well when BigQuery answers (new files are loaded first). BigQuery models run in parallel; a pool with one slot runs the DuckDB tasks one after another, because a DuckDB file has one writer at a time. Without Google credentials the BigQuery branch is skipped and the run is still green. Tests run after each model; tests that read several models (KPI gate, incremental check) run after all of them.

## Consequences
- About 3 GB of memory for Airflow; OSRM is not needed for the pipeline and stays stopped.
- The UI has no login (port bound to localhost). A shared setup would use an identity provider through an auth manager and secrets from a secrets backend.
- The dbt project and its manifest (`dbt parse`) are built into the image. Cosmos reads the task graph from the manifest, so parsing the DAG never runs dbt (a first version with `dbt ls` at parse time hit the 30-second import timeout). A change to the dbt project needs an image rebuild (`task airflow:up` does it).
- **At 100x volume we would change:** a managed Airflow (or the Helm chart on Kubernetes) with the Celery or Kubernetes executor, dbt tasks in their own containers instead of the scheduler, and asset-triggered runs from new lake files instead of a fixed daily schedule.
