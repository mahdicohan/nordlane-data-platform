"""Invoke the export Lambda until every table is exported to the lake.

Each call stops before the Lambda time limit and reports whether all tables are done;
the next call continues from the positions the export saved. Used by Airflow; task
lake:export does the same from inside the LocalStack container.
"""

import argparse
import json
import os
import sys
from collections.abc import Callable
from typing import Any


def summary(result: dict[str, Any]) -> str:
    """Rows moved per table in one call, for the log."""
    rows: dict[str, int] = {}
    for batch in result["batches"]:
        rows[batch["table"]] = rows.get(batch["table"], 0) + batch["rows"]
    return ", ".join(f"{table} {count:,}" for table, count in rows.items() if count) or "no new rows"


def export_all(
    invoke: Callable[[], tuple[dict[str, Any], bool]], log: Callable[[str], None] = print, max_calls: int = 100
) -> int:
    """Call invoke() until the export reports done; returns the number of calls.
    invoke returns (result, failed)."""
    for call in range(1, max_calls + 1):
        result, failed = invoke()
        if failed:
            raise RuntimeError(f"call {call}: export failed: {json.dumps(result)}")
        log(f"call {call}: {summary(result)}")
        if result["done"]:
            return call
    raise RuntimeError(f"export not done after {max_calls} calls")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--endpoint",
        default=os.environ.get("AWS_ENDPOINT_URL"),
        help="Lambda endpoint, for example http://localstack:4566",
    )
    parser.add_argument("--function", default="nordlane-export")
    args = parser.parse_args()

    import boto3
    from botocore.config import Config

    # LocalStack accepts any credentials; on AWS they would come from the environment.
    credentials = {"aws_access_key_id": "test", "aws_secret_access_key": "test"} if args.endpoint else {}
    client = boto3.client(
        "lambda",
        endpoint_url=args.endpoint,
        region_name="us-east-1",
        config=Config(read_timeout=900, retries={"max_attempts": 0}),
        **credentials,
    )

    def invoke() -> tuple[dict[str, Any], bool]:
        response = client.invoke(FunctionName=args.function, Payload=b"{}")
        return json.loads(response["Payload"].read()), "FunctionError" in response

    try:
        export_all(invoke)
    except RuntimeError as error:
        sys.exit(str(error))


if __name__ == "__main__":
    main()
