"""Download open data files listed in geo/sources.yaml and verify their checksums.

A file that is already present with the expected checksum is not downloaded again.
A checksum mismatch stops the build: the source has changed and must be reviewed.
"""

import argparse
import hashlib
import sys
import urllib.request
from pathlib import Path

import yaml


def sha256_of(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def download(url: str, target: Path) -> None:
    partial = target.with_name(target.name + ".part")
    with urllib.request.urlopen(url, timeout=120) as response, partial.open("wb") as f:
        while chunk := response.read(1 << 20):
            f.write(chunk)
    partial.replace(target)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sources", type=Path, required=True)
    parser.add_argument("--target", type=Path, required=True)
    args = parser.parse_args()

    sources = yaml.safe_load(args.sources.read_text(encoding="utf-8"))["sources"]
    args.target.mkdir(parents=True, exist_ok=True)

    failed = False
    for source in sources:
        path = args.target / source["file"]
        if path.exists() and sha256_of(path) == source["sha256"]:
            print(f"ok        {source['file']}")
            continue
        print(f"download  {source['file']}")
        download(source["url"], path)
        actual = sha256_of(path)
        if actual != source["sha256"]:
            print(f"checksum mismatch for {source['file']}: expected {source['sha256']}, got {actual}")
            failed = True
    if failed:
        sys.exit(1)


if __name__ == "__main__":
    main()
