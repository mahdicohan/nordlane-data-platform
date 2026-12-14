"""Refresh the small derived data files in geo/derived from sources that change over time.

- Daily weather: Open-Meteo historical archive for the generator's date range.

The output is sorted and formatted the same way on every run, so a pull request
shows only real changes in the source data.
"""

import argparse
import csv
import json
import urllib.parse
from pathlib import Path

import yaml

from nordlane.http import open_url

WEATHER_FIELDS = {
    # Open-Meteo daily variable -> CSV column
    "temperature_2m_mean": "temperature_mean_c",
    "precipitation_sum": "precipitation_mm",
    "rain_sum": "rain_mm",
    "snowfall_sum": "snowfall_cm",
    "wind_speed_10m_max": "wind_speed_max_kmh",
    "sunrise": "sunrise",
    "sunset": "sunset",
}


def fetch(url: str) -> bytes:
    with open_url(url) as response:
        return response.read()


def write_csv(path: Path, header: list[str], rows: list[list]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8", newline="") as f:
        writer = csv.writer(f, lineterminator="\n")
        writer.writerow(header)
        writer.writerows(rows)


def refresh_weather(spec: dict, start_date: str, end_date: str, timezone: str) -> int:
    location = spec["location"]
    query = urllib.parse.urlencode(
        {
            "latitude": location["lat"],
            "longitude": location["lon"],
            "start_date": start_date,
            "end_date": end_date,
            "daily": ",".join(WEATHER_FIELDS),
            "timezone": timezone,
        }
    )
    data = json.loads(fetch(f"{spec['url']}?{query}"))["daily"]
    rows = []
    for i, day in enumerate(data["time"]):
        rows.append([day] + [data[field][i] for field in WEATHER_FIELDS])
    missing = [row[0] for row in rows if any(value is None for value in row)]
    if missing:
        raise ValueError(f"weather values missing for {len(missing)} days, first: {missing[0]}")
    write_csv(Path(spec["output"]), ["date", *WEATHER_FIELDS.values()], rows)
    return len(rows)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sources", type=Path, required=True)
    parser.add_argument("--config", type=Path, required=True)
    args = parser.parse_args()

    derived = yaml.safe_load(args.sources.read_text(encoding="utf-8"))["derived"]
    profile = yaml.safe_load(args.config.read_text(encoding="utf-8"))
    generator = profile["generator"]

    weather = refresh_weather(
        derived["weather_daily"],
        generator["start_date"],
        generator["end_date"],
        profile["company"]["timezone"],
    )
    print(f"weather: {weather} days -> {derived['weather_daily']['output']}")


if __name__ == "__main__":
    main()
