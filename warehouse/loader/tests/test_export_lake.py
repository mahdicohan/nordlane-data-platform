import pytest

from nordlane_loader.check_bigquery import reachable
from nordlane_loader.export_lake import export_all, summary


def result(done, *batches):
    return {"done": done, "batches": [{"table": t, "rows": n} for t, n in batches]}


def test_summary_adds_rows_per_table_and_hides_empty_tables():
    assert summary(result(False, ("parcel", 10), ("parcel", 5), ("hub", 0))) == "parcel 15"
    assert summary(result(True, ("hub", 0))) == "no new rows"


def test_export_calls_until_done():
    replies = iter([(result(False, ("parcel_event", 1000)), False), (result(True), False)])
    lines = []
    assert export_all(lambda: next(replies), lines.append) == 2
    assert lines == ["call 1: parcel_event 1,000", "call 2: no new rows"]


def test_a_failed_call_stops_the_export():
    with pytest.raises(RuntimeError, match="call 1: export failed"):
        export_all(lambda: ({"errorMessage": "boom"}, True), lambda line: None)


def test_an_export_that_never_finishes_stops():
    with pytest.raises(RuntimeError, match="not done after 3 calls"):
        export_all(lambda: (result(False), False), lambda line: None, max_calls=3)


def test_bigquery_without_a_project_is_not_reachable():
    assert reachable(None, "EU") == (False, "GCP_PROJECT_ID is not set")
