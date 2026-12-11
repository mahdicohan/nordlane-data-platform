import pytest

from nordlane_loader.lake import LakeFile, LocalLake
from nordlane_loader.load_bigquery import job_id, next_action

EVENTS = LakeFile("raw/parcel_event/parcel_event-2025112817420512345600-77.parquet", "abc")
HUB = LakeFile("raw/hub/hub.parquet", "def")


def test_table_and_full_copy_come_from_the_file_name():
    assert (EVENTS.table, EVENTS.is_full_copy) == ("parcel_event", False)
    assert (HUB.table, HUB.is_full_copy) == ("hub", True)


def test_job_id_is_stable_and_changes_with_the_content():
    assert job_id(EVENTS) == job_id(LakeFile(EVENTS.key, "abc"))
    assert job_id(EVENTS) != job_id(LakeFile(EVENTS.key, "changed"))
    assert job_id(EVENTS).startswith("nordlane_load_parcel_event_")
    assert job_id(EVENTS, 1).endswith("_retry1")


def states(**by_attempt):
    """job_state for next_action: attempt number -> state."""
    ids = {job_id(EVENTS, int(n[1:])): state for n, state in by_attempt.items()}
    return lambda candidate: ids.get(candidate)


def test_a_new_file_is_loaded():
    assert next_action(EVENTS, states()) == ("load", job_id(EVENTS))


def test_a_loaded_file_is_skipped():
    assert next_action(EVENTS, states(a0="done")) == ("skip", job_id(EVENTS))


def test_a_running_job_is_awaited_not_started_again():
    assert next_action(EVENTS, states(a0="running")) == ("wait", job_id(EVENTS))


def test_a_failed_load_is_retried_with_a_new_id():
    assert next_action(EVENTS, states(a0="failed")) == ("load", job_id(EVENTS, 1))


def test_repeated_failures_stop_the_loader():
    with pytest.raises(RuntimeError, match="3 load jobs failed"):
        next_action(EVENTS, states(a0="failed", a1="failed", a2="failed"))


def test_local_lake_lists_parquet_files_in_order(tmp_path):
    for name in ("raw/parcel/parcel-2.parquet", "raw/parcel/parcel-1.parquet", "_state/parcel.json"):
        path = tmp_path / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(name.encode())
    files = LocalLake(tmp_path).files()
    assert [f.key for f in files] == ["raw/parcel/parcel-1.parquet", "raw/parcel/parcel-2.parquet"]
    assert files[0].checksum != files[1].checksum
