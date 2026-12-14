"""Daily pipeline: export the operational data to the lake, then build the warehouse.

The same dbt project is built on two warehouses from the same lake files: BigQuery (the
main warehouse) and DuckDB (local, no account needed). DuckDB is built on every run;
BigQuery only when it can be reached (project configured, credentials valid), so the
pipeline also runs on a machine without a Google account (ADR-0014). After a DuckDB
build, a copy of the file is published for the dashboards.

Every step can run again safely: the export continues from its saved positions, the
loader skips files it has already loaded, and dbt rebuilds or merges by key.
"""

import subprocess
from datetime import datetime, timedelta

from airflow.sdk import dag, task
from cosmos import DbtTaskGroup, ExecutionConfig, ProfileConfig, ProjectConfig, RenderConfig
from cosmos.constants import LoadMode, TestBehavior

# The dbt project and its manifest are part of the image (infra/airflow/Dockerfile).
DBT_PROJECT_DIR = "/opt/nordlane/dbt"
DBT_MANIFEST = f"{DBT_PROJECT_DIR}/target/manifest.json"
DBT_EXECUTABLE = "/opt/venvs/dbt/bin/dbt"
# The lake and BigQuery tools (warehouse/loader) live in their own environment (see the
# Dockerfile); the tasks run their commands, so Airflow and the tools share no packages.
TOOLS_BIN = "/opt/venvs/loader/bin"


def dbt_profile(target: str) -> ProfileConfig:
    return ProfileConfig(
        profile_name="nordlane",
        target_name=target,
        profiles_yml_filepath=f"{DBT_PROJECT_DIR}/profiles.yml",
    )


PROJECT = ProjectConfig(dbt_project_path=DBT_PROJECT_DIR, manifest_path=DBT_MANIFEST)
EXECUTION = ExecutionConfig(dbt_executable_path=DBT_EXECUTABLE)
# One task per model and seed, its tests right after it. Tests that read several models
# (the KPI gate, the incremental check) become their own tasks after those models.
# The graph comes from the manifest, so parsing the DAG does not run dbt.
RENDER = RenderConfig(
    load_method=LoadMode.DBT_MANIFEST,
    test_behavior=TestBehavior.AFTER_EACH,
    should_detach_multiple_parents_tests=True,
)


@dag(
    schedule="0 6 * * *",
    start_date=datetime(2026, 12, 1),
    catchup=False,
    max_active_runs=1,
    default_args={"retries": 1, "retry_delay": timedelta(minutes=2)},
    tags=["nordlane"],
)
def nordlane_daily():
    @task.bash
    def export_to_lake() -> str:
        """Invoke the export Lambda until every table is exported; each call continues
        from the positions the previous one saved."""
        return f"{TOOLS_BIN}/nordlane-export-lake"

    @task.branch
    def choose_warehouse() -> list[str]:
        """DuckDB always; BigQuery as well when it answers."""
        check = subprocess.run([f"{TOOLS_BIN}/nordlane-check-bigquery"], capture_output=True, text=True)
        print(check.stdout.strip() or check.stderr.strip())
        return ["load_to_bigquery", "dbt_duckdb"] if check.returncode == 0 else ["dbt_duckdb"]

    @task.bash
    def load_to_bigquery() -> str:
        """Load new lake files into nordlane_raw; files loaded before are skipped."""
        return (
            f"{TOOLS_BIN}/nordlane-load-bigquery --backend localstack"
            ' --bucket "$LAKE_BUCKET" --endpoint "$AWS_ENDPOINT_URL"'
        )

    dbt_bigquery = DbtTaskGroup(
        group_id="dbt_bigquery",
        project_config=PROJECT,
        profile_config=dbt_profile("bigquery"),
        execution_config=EXECUTION,
        render_config=RENDER,
    )
    # A DuckDB file has one writer at a time, so its tasks share a pool with one slot.
    dbt_duckdb = DbtTaskGroup(
        group_id="dbt_duckdb",
        project_config=PROJECT,
        profile_config=dbt_profile("duckdb_localstack"),
        execution_config=EXECUTION,
        render_config=RENDER,
        operator_args={"pool": "duckdb"},
    )

    @task.bash(pool="duckdb")
    def publish_duckdb() -> str:
        """Copy the DuckDB file for the dashboards. A DuckDB file has one writer or many
        readers, so Metabase reads this copy and never blocks the next dbt run. The copy
        is written under a temporary name and renamed, so a reader never sees half a file.
        The pool keeps dbt from writing while the file is copied."""
        return (
            "set -euo pipefail; "
            'published="$(dirname "$DUCKDB_PATH")/nordlane_bi.duckdb"; '
            # A WAL file means the last writer did not close the database cleanly, and
            # the copy would miss its changes.
            'if [ -e "$DUCKDB_PATH.wal" ]; then echo "WAL file found, not publishing" >&2; exit 1; fi; '
            'cp "$DUCKDB_PATH" "$published.tmp"; '
            'mv -f "$published.tmp" "$published"; '
            'ls -l "$published"'
        )

    load = load_to_bigquery()
    export_to_lake() >> choose_warehouse() >> [load, dbt_duckdb]
    dbt_duckdb >> publish_duckdb()
    load >> dbt_bigquery


nordlane_daily()
