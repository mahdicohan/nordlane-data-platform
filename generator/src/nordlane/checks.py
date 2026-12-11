"""KPI and story checks of the generated data: inputs and evaluation."""

from datetime import date, timedelta


def normal_days(profile: dict) -> tuple[date, date] | None:
    """The part of kpi_normal_days inside the generated window, or None."""
    period, window = profile["kpi_normal_days"], profile["generator"]
    first = max(date.fromisoformat(period["from"]), date.fromisoformat(window["start_date"]))
    last = min(date.fromisoformat(period["to"]), date.fromisoformat(window["end_date"]))
    return (first, last) if first <= last else None


def kpi_parameters(profile: dict, period: tuple[date, date]) -> dict:
    fleet = profile["fleet"]
    own = [code for code, v in fleet.items() if v["own_fleet"]]
    couriers = profile["couriers"]
    return {
        "from_date": period[0],
        "to_date": period[1],
        "timezone": profile["company"]["timezone"],
        "vehicle_types": own,
        "vehicle_fixed": [fleet[code]["fixed_cost_per_day"] for code in own],
        "vehicle_km": [fleet[code]["cost_per_km"] for code in own],
        "courier_cost_per_hour": couriers["cost_per_paid_hour"],
        "day_paid_hours": couriers["shifts"]["day"]["paid_hours"],
        "evening_paid_hours": couriers["shifts"]["evening"]["paid_hours"],
        "partner_price_per_parcel": fleet["partner_van"]["price_per_parcel"],
        "handling_cost_per_parcel": profile["costs"]["hub_cost_per_parcel"] + profile["costs"]["overhead_per_parcel"],
    }


def story_parameters(profile: dict) -> tuple[dict, set[str]]:
    """Query parameters of check_stories.sql, and the checks whose dates are not all
    inside the generated window."""
    stories = profile["stories"]
    gifts = profile["returns"]["christmas_gifts"]
    black_friday = date.fromisoformat(stories["black_friday_zone_overload"]["date"])
    peak_week_start = date.fromisoformat(stories["peak_partner_carriers"]["week_start"])
    heavy_snow = date.fromisoformat(stories["heavy_snow"]["date"])
    clock = date.fromisoformat(gifts["return_clock_starts"])
    params = {
        "timezone": profile["company"]["timezone"],
        "black_friday": black_friday,
        "story_zone": stories["black_friday_zone_overload"]["zone_code"],
        "peak_week_start": peak_week_start,
        "heavy_snow": heavy_snow,
        "gift_segment": stories["january_returns"]["segment"],
        "gift_delivered_to": date.fromisoformat(gifts["delivered_to"]),
        "gift_clock_starts": clock,
    }
    last_day_needed = {
        "black_friday_zone_on_time": black_friday,
        "black_friday_network_on_time": black_friday,
        "peak_week_zero_tailpipe": peak_week_start + timedelta(days=6),
        "heavy_snow_on_time": heavy_snow,
        "january_returns_peak_ratio": clock + timedelta(days=7),
    }
    end = date.fromisoformat(profile["generator"]["end_date"])
    skipped = {name for name, day in last_day_needed.items() if day > end}
    return params, skipped


def evaluate(values: dict[str, float | None], limits: dict[str, dict], skipped: set[str] = frozenset()
             ) -> list[tuple[str, float | None, str, bool]]:
    """(name, value, limits as text, passed) for every limit. A check without a value
    fails, unless it is skipped."""
    results = []
    for name, limit in limits.items():
        low, high = limit.get("min"), limit.get("max")
        text = f"{low if low is not None else ''} to {high if high is not None else ''}".strip()
        if name in skipped:
            results.append((name, None, text, True))
            continue
        value = values.get(name)
        passed = value is not None and (low is None or value >= low) and (high is None or value <= high)
        results.append((name, value, text, passed))
    return results
