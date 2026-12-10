"""Inputs of the event and returns step, derived from the company profile."""

from datetime import date, timedelta


def event_parameters(profile: dict) -> dict:
    events = profile["events"]
    noise = events["noise"]
    lockers = profile["lockers"]
    returns = profile["returns"]
    waves = profile["delivery_model"]["waves"]
    booking = profile["services"]["booking_hours"]
    gifts = returns["christmas_gifts"]
    rush = events["rush_minutes_after_booking"]
    if not rush["received_at_hub"] < rush["sorted"] < rush["out_for_delivery"]:
        raise ValueError("rush minutes must increase: received_at_hub < sorted < out_for_delivery")
    if noise["late_arriving_rate"] + noise["out_of_order_rate"] > 1:
        raise ValueError("late and out-of-order rates add up to more than 1")
    if noise["duplicate_delay_seconds"]["max"] > 3600:
        raise ValueError("duplicates must arrive within an hour (events_load.sql reads one hour back)")
    if gifts["return_clock_starts"] <= gifts["delivered_to"]:
        raise ValueError("the gift return clock must start after the last gift delivery day")
    pickup_wave = waves[returns["collection_wave"]["home_pickup"]]
    dropoff_wave = waves[returns["collection_wave"]["locker_dropoff"]]
    return {
        "timezone": profile["company"]["timezone"],
        "as_of_date": date.fromisoformat(profile["generator"]["end_date"]) + timedelta(days=1),
        "hub_arrival_from": events["hub_arrival"]["from"],
        "hub_arrival_to": events["hub_arrival"]["to"],
        "booked_to_hub_min": events["booked_to_hub_minutes"]["min"],
        "booked_to_hub_max": events["booked_to_hub_minutes"]["max"],
        "sorting_min": events["sorting_minutes"]["min"],
        "sorting_max": events["sorting_minutes"]["max"],
        "rush_received_minutes": rush["received_at_hub"],
        "rush_sorted_minutes": rush["sorted"],
        "rush_out_minutes": rush["out_for_delivery"],
        "ingest_lag_min": events["ingest_lag_seconds"]["min"],
        "ingest_lag_max": events["ingest_lag_seconds"]["max"],
        "late_rate": noise["late_arriving_rate"],
        "late_median_hours": noise["late_delay_hours_lognormal"]["median"],
        "late_sigma": noise["late_delay_hours_lognormal"]["sigma"],
        "out_of_order_rate": noise["out_of_order_rate"],
        "duplicate_rate": noise["duplicate_rate"],
        "duplicate_delay_min": noise["duplicate_delay_seconds"]["min"],
        "duplicate_delay_max": noise["duplicate_delay_seconds"]["max"],
        "gps_jitter_m": events["gps_jitter_m"],
        "locker_hold_days": lockers["hold_days"],
        "collect_median_hours": lockers["collection_hours_lognormal"]["median"],
        "collect_sigma": lockers["collection_hours_lognormal"]["sigma"],
        "collect_from": lockers["collection_hours"]["from"],
        "collect_to": lockers["collection_hours"]["to"],
        "return_median_days": returns["days_to_return_lognormal"]["median"],
        "return_sigma": returns["days_to_return_lognormal"]["sigma"],
        "request_from": booking["from"],
        "request_to": booking["to"],
        "home_pickup_share": returns["services"]["home_pickup"]["share"],
        "pickup_from": pickup_wave["start"],
        "pickup_to": pickup_wave["end"],
        "dropoff_from": dropoff_wave["start"],
        "dropoff_to": dropoff_wave["end"],
        "handover_from": returns["handover_hours"]["from"],
        "handover_to": returns["handover_hours"]["to"],
        "gift_segment": profile["stories"]["january_returns"]["segment"],
        "gift_delivered_from": date.fromisoformat(gifts["delivered_from"]),
        "gift_delivered_to": date.fromisoformat(gifts["delivered_to"]),
        "gift_share": gifts["share"],
        "gift_clock_starts": date.fromisoformat(gifts["return_clock_starts"]),
    }


def return_rates(profile: dict) -> list[tuple[str, float]]:
    """(segment, return rate) per retailer segment."""
    segments = profile["retailers"]["segments"]
    gift_segment = profile["stories"]["january_returns"]["segment"]
    if gift_segment not in segments:
        raise ValueError(f"january_returns segment {gift_segment} is not a retailer segment")
    return [(code, s["return_rate"]) for code, s in segments.items()]


def month_ranges(first: date, last: date) -> list[tuple[date, date]]:
    """[start, end) of every calendar month from the month of first to the month of last."""
    ranges = []
    start = first.replace(day=1)
    while start <= last:
        end = (start + timedelta(days=32)).replace(day=1)
        ranges.append((start, end))
        start = end
    return ranges
