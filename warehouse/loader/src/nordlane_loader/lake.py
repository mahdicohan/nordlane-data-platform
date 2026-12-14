"""Reading the Parquet files of the data lake: an S3 bucket (LocalStack) or a local folder."""

import hashlib
from dataclasses import dataclass
from pathlib import Path
from typing import Protocol

RAW_PREFIX = "raw/"


@dataclass(frozen=True)
class LakeFile:
    key: str  # for example raw/parcel_event/parcel_event-2025...-1234.parquet
    checksum: str  # changes when the content changes

    @property
    def table(self) -> str:
        return self.key.split("/")[1]

    @property
    def is_full_copy(self) -> bool:
        """Reference tables are exported as one file named after the table, replaced on every run."""
        return self.key == f"{RAW_PREFIX}{self.table}/{self.table}.parquet"


class Lake(Protocol):
    def files(self) -> list[LakeFile]: ...
    def read(self, key: str) -> bytes: ...


class LocalLake:
    def __init__(self, root: Path) -> None:
        self.root = root

    def files(self) -> list[LakeFile]:
        return sorted(
            (
                LakeFile(path.relative_to(self.root).as_posix(), hashlib.md5(path.read_bytes()).hexdigest())
                for path in (self.root / RAW_PREFIX).rglob("*.parquet")
            ),
            key=lambda f: f.key,
        )

    def read(self, key: str) -> bytes:
        return (self.root / key).read_bytes()


class S3Lake:
    def __init__(self, bucket: str, endpoint_url: str | None) -> None:
        import boto3

        # LocalStack accepts any credentials; on AWS they come from the usual AWS chain.
        credentials = {"aws_access_key_id": "test", "aws_secret_access_key": "test"} if endpoint_url else {}
        self.client = boto3.client("s3", endpoint_url=endpoint_url, region_name="us-east-1", **credentials)
        self.bucket = bucket

    def files(self) -> list[LakeFile]:
        found = []
        for page in self.client.get_paginator("list_objects_v2").paginate(Bucket=self.bucket, Prefix=RAW_PREFIX):
            for item in page.get("Contents", []):
                if item["Key"].endswith(".parquet"):
                    found.append(LakeFile(item["Key"], item["ETag"].strip('"')))
        return sorted(found, key=lambda f: f.key)

    def read(self, key: str) -> bytes:
        return self.client.get_object(Bucket=self.bucket, Key=key)["Body"].read()
