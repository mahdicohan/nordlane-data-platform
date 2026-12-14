"""Loading the company profile for the generator commands."""

import argparse
from datetime import date
from pathlib import Path

import yaml


def add_profile_arguments(parser: argparse.ArgumentParser) -> None:
    parser.add_argument("--config", type=Path, required=True)
    parser.add_argument(
        "--end-date", type=date.fromisoformat, help="generate a shorter window than the profile (used in CI)"
    )


def load_profile(config: Path, end_date: date | None = None) -> dict:
    """The company profile; end_date, if given, replaces generator.end_date. It may only
    shorten the window: the weather and derived data cover the profile's window."""
    profile = yaml.safe_load(config.read_text(encoding="utf-8"))
    if end_date is not None:
        generator = profile["generator"]
        if not date.fromisoformat(generator["start_date"]) <= end_date <= date.fromisoformat(generator["end_date"]):
            raise ValueError(
                f"end date {end_date} is outside the profile window "
                f"{generator['start_date']} to {generator['end_date']}"
            )
        generator["end_date"] = end_date.isoformat()
    return profile
