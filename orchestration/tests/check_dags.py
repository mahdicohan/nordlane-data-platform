"""Fails when a DAG cannot be imported. Runs inside the Airflow image (task airflow:check,
CI) without a metadata database or any external service."""

import sys

try:
    from airflow.dag_processing.dagbag import DagBag
except ImportError:  # older location of the class
    from airflow.models.dagbag import DagBag

# Example DAGs are switched off by AIRFLOW__CORE__LOAD_EXAMPLES in compose.yaml.
bag = DagBag("/opt/airflow/dags")
if bag.import_errors:
    for path, error in bag.import_errors.items():
        print(f"{path}:\n{error}", file=sys.stderr)
    sys.exit("DAG import errors")
if "nordlane_daily" not in bag.dags:
    sys.exit("DAG nordlane_daily not found")
for dag_id, dag in sorted(bag.dags.items()):
    groups = sorted({task.task_id.split(".")[0] for task in dag.tasks})
    print(f"{dag_id}: {len(dag.tasks)} tasks in {', '.join(groups)}")
