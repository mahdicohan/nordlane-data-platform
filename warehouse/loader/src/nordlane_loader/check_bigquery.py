"""Exit with status 0 when BigQuery answers for GCP_PROJECT_ID, 1 when it does not
(no project set, no credentials, no access). Airflow uses it to decide whether to load
and build the BigQuery warehouse in a run.
"""

import argparse
import os
import sys


def reachable(project: str | None, location: str) -> tuple[bool, str]:
    if not project:
        return False, "GCP_PROJECT_ID is not set"
    try:
        from google.cloud import bigquery

        client = bigquery.Client(project=project, location=location)
        list(client.list_datasets(max_results=1))
    except Exception as error:  # any failure means: not reachable
        return False, f"{type(error).__name__}: {error}"
    return True, f"project {project} answers"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", default=os.environ.get("GCP_PROJECT_ID"))
    parser.add_argument("--location", default=os.environ.get("BQ_LOCATION", "EU"))
    args = parser.parse_args()
    ok, reason = reachable(args.project, args.location)
    print(f"BigQuery {'reachable' if ok else 'not reachable'}: {reason}")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
