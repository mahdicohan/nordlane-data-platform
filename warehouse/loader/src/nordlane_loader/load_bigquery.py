"""Load the Parquet files of the data lake into BigQuery (dataset nordlane_raw).

Every file becomes one load job with a job ID made from the file name and checksum.
BigQuery keeps job IDs unique, so a file that was loaded before is found and skipped,
and running the loader twice adds no rows. Incremental tables are appended (a changed
row arrives as a new version; staging keeps the latest), reference tables are replaced.
Authentication: Application Default Credentials (gcloud auth application-default login).
"""

import argparse
import hashlib
import io
import os
from collections import Counter
from collections.abc import Callable
from pathlib import Path

from nordlane_loader.lake import Lake, LakeFile, LocalLake, S3Lake

# Columns that queries filter and join on. Clustering sorts the stored data by them, so
# BigQuery reads fewer blocks (and bills fewer bytes) for those filters.
CLUSTERING = {
    "parcel_event": ["tracking_code", "event_time"],
    "parcel": ["parcel_id"],
    "parcel_return": ["parcel_id"],
    "delivery_attempt": ["parcel_id"],
    "stop": ["tour_id"],
    "tour": ["tour_id"],
    "recipient": ["recipient_id"],
}
MAX_ATTEMPTS = 3


def job_id(file: LakeFile, attempt: int = 0) -> str:
    digest = hashlib.sha256(f"{file.key}:{file.checksum}".encode()).hexdigest()[:32]
    return f"nordlane_load_{file.table}_{digest}" + (f"_retry{attempt}" if attempt else "")


def next_action(file: LakeFile, job_state: Callable[[str], str | None]) -> tuple[str, str]:
    """("skip", id) if the file was loaded, ("wait", id) if its job is still running,
    ("load", id) with the ID to use otherwise. job_state returns None (no such job),
    "done", "running" or "failed". A failed job keeps its ID, so a retry gets a new one."""
    for attempt in range(MAX_ATTEMPTS):
        candidate = job_id(file, attempt)
        state = job_state(candidate)
        if state is None:
            return "load", candidate
        if state == "done":
            return "skip", candidate
        if state == "running":
            return "wait", candidate
    raise RuntimeError(f"{file.key}: {MAX_ATTEMPTS} load jobs failed; see the BigQuery job history")


def load_config(file: LakeFile):
    from google.cloud import bigquery

    if file.is_full_copy:
        return bigquery.LoadJobConfig(
            source_format=bigquery.SourceFormat.PARQUET,
            write_disposition=bigquery.WriteDisposition.WRITE_TRUNCATE,
        )
    # Partitioned by load day, not by event time: the sandbox drops partitions older
    # than 60 days, and the data window lies further back than that.
    return bigquery.LoadJobConfig(
        source_format=bigquery.SourceFormat.PARQUET,
        write_disposition=bigquery.WriteDisposition.WRITE_APPEND,
        time_partitioning=bigquery.TimePartitioning(type_=bigquery.TimePartitioningType.DAY),
        clustering_fields=CLUSTERING.get(file.table),
    )


def load(lake: Lake, project: str, location: str, dataset: str) -> Counter:
    from google.api_core.exceptions import NotFound
    from google.cloud import bigquery

    client = bigquery.Client(project=project, location=location)
    target = bigquery.Dataset(f"{project}.{dataset}")
    target.location = location
    client.create_dataset(target, exists_ok=True)

    def job_state(candidate: str) -> str | None:
        try:
            job = client.get_job(candidate, location=location)
        except NotFound:
            return None
        if job.state != "DONE":
            return "running"
        return "failed" if job.error_result else "done"

    counts: Counter = Counter()
    jobs = []
    for file in lake.files():
        action, candidate = next_action(file, job_state)
        if action == "skip":
            counts[(file.table, "skipped")] += 1
            continue
        if action == "wait":
            jobs.append((file, client.get_job(candidate, location=location)))
            continue
        job = client.load_table_from_file(
            io.BytesIO(lake.read(file.key)),
            f"{project}.{dataset}.{file.table}",
            job_id=candidate,
            job_config=load_config(file),
            location=location,
        )
        jobs.append((file, job))
    for file, job in jobs:
        job.result()  # raises if the load failed
        counts[(file.table, "loaded")] += 1
        counts[(file.table, "rows")] += job.output_rows or 0
    return counts


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--backend", choices=["localstack", "local"], required=True)
    parser.add_argument("--bucket", default="nordlane-lake")
    parser.add_argument(
        "--endpoint",
        default=os.environ.get("LAKE_ENDPOINT_URL"),
        help="S3 endpoint, for example http://127.0.0.1:14566 for LocalStack",
    )
    parser.add_argument("--lake-dir", type=Path, default=Path("data/lake"))
    parser.add_argument("--project", default=os.environ.get("GCP_PROJECT_ID"))
    parser.add_argument("--location", default=os.environ.get("BQ_LOCATION", "EU"))
    parser.add_argument("--dataset", default="nordlane_raw")
    args = parser.parse_args()
    if not args.project:
        parser.error("set GCP_PROJECT_ID in .env or pass --project")

    lake = S3Lake(args.bucket, args.endpoint) if args.backend == "localstack" else LocalLake(args.lake_dir)
    counts = load(lake, args.project, args.location, args.dataset)
    for table in sorted({table for table, _ in counts}):
        print(
            f"{table:<18} loaded {counts[(table, 'loaded')]:>3} files, {counts[(table, 'rows')]:>11,} rows"
            f"   skipped {counts[(table, 'skipped')]:>3} files"
        )


if __name__ == "__main__":
    main()
