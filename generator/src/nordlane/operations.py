"""Inputs of the operations simulation, derived from the company profile and geo/derived."""

import csv
import math
from datetime import date, datetime, time, timedelta
from pathlib import Path


def weather_class(rain_mm: float, snowfall_cm: float, thresholds: dict) -> str:
    if snowfall_cm >= thresholds["heavy_snow_cm"]:
        return "heavy_snow"
    if snowfall_cm >= thresholds["snow_cm"]:
        return "snow"
    if rain_mm >= thresholds["rain_mm"]:
        return "rain"
    return "dry"


def day_conditions(weather_csv: Path, profile: dict) -> list[tuple[date, str, float, float, bool]]:
    """(day, weather, delay factor, failure multiplier, dark evening) per day of the weather file.
    An evening is dark when the sun sets before the evening wave starts."""
    model = profile["delivery_model"]
    evening_start = time.fromisoformat(model["waves"]["evening"]["start"])
    rows = []
    with weather_csv.open(encoding="utf-8", newline="") as f:
        for row in csv.DictReader(f):
            weather = weather_class(float(row["rain_mm"]), float(row["snowfall_cm"]), model["weather_thresholds"])
            sunset = datetime.fromisoformat(row["sunset"]).time()
            rows.append(
                (
                    date.fromisoformat(row["date"]),
                    weather,
                    model["weather_delay_factor"].get(weather, 1.0),
                    model["weather_failure_multiplier"].get(weather, 1.0),
                    sunset < evening_start,
                )
            )
    return rows


def delivery_parameters(profile: dict) -> dict:
    model = profile["delivery_model"]
    service = model["service_minutes_lognormal"]
    attempts = profile["delivery_attempts"]
    return {
        "timezone": profile["company"]["timezone"],
        "day_wave_start": model["waves"]["day"]["start"],
        "day_wave_end": model["waves"]["day"]["end"],
        "evening_wave_start": model["waves"]["evening"]["start"],
        "apartment_median": service["apartment"]["median"],
        "apartment_sigma": service["apartment"]["sigma"],
        "house_median": service["house"]["median"],
        "house_sigma": service["house"]["sigma"],
        "cold_chain_extra": service["cold_chain_extra"],
        "extra_parcel_minutes": model["extra_parcel_minutes"],
        "locker_fixed_minutes": model["locker_stop_minutes"]["fixed"],
        "locker_parcel_minutes": model["locker_stop_minutes"]["per_parcel"],
        "congestion_day": model["congestion_factor"]["day"],
        "congestion_evening": model["congestion_factor"]["evening"],
        "tour_speed_sigma": model["tour_speed_sigma"],
        "leg_speed_sigma": model["leg_speed_sigma"],
        "darkness_factor": model["darkness_delay_factor"],
        "bike_speed_kmh": profile["fleet"]["cargo_bike"]["speed_kmh"],
        "home_failure_rate": attempts["home_first_attempt_failure_rate"],
        "locker_full_rate": attempts["locker_full_rate"],
    }


def failure_reasons(profile: dict) -> list[tuple[str, float, bool]]:
    attempts = profile["delivery_attempts"]
    reasons = attempts["failure_reasons"]
    if not math.isclose(sum(reasons.values()), 1.0, abs_tol=1e-9):
        raise ValueError(f"failure reason shares add up to {sum(reasons.values())}, not 1")
    return [(reason, share, reason in attempts["ends_delivery"]) for reason, share in reasons.items()]


def operating_days(parcels_per_day: dict[date, int]) -> list[tuple[date, date]]:
    """(day, next operating day) for every day with deliveries. After the last day, the
    next operating day is the following calendar day (outside the data window)."""
    days = sorted(d for d, n in parcels_per_day.items() if n > 0)
    return list(zip(days, days[1:] + [days[-1] + timedelta(days=1)], strict=True))


def story_rules(profile: dict, day: date, previous_week_tours: dict[str, int]) -> tuple[dict[str, int], set[str]]:
    """Planning rules for the Black Friday story on its date: the zone gets only
    courier_increase more own tours than on the same weekday one week before, and,
    if configured, no partner vans. previous_week_tours: own tours of the zone per wave."""
    story = profile["stories"]["black_friday_zone_overload"]
    if day != date.fromisoformat(story["date"]):
        return {}, set()
    caps = {wave: math.ceil(n * (1 + story["courier_increase"])) for wave, n in previous_week_tours.items()}
    no_partners = set() if story["partner_vans"] else {story["zone_code"]}
    return caps, no_partners
