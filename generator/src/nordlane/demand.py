"""Demand plan: orders per day, service mix per retailer segment and delivery slots.

Everything here is derived from config/company_profile.yaml. The rows themselves
(recipients, parcels) are built in SQL from these numbers (ADR-0007).
"""

from datetime import date, timedelta

WEEKDAYS = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]


def daily_parcels(profile: dict) -> dict[date, int]:
    """Planned parcels per delivery day.

    Normal day: normal weekday volume x weekday factor x season factor. A campaign day
    uses its own factor instead of both. An extra Sunday uses its factor in place of the
    weekday factor (Sundays are otherwise closed). Closed days have no deliveries.
    """
    volume = profile["volume"]
    start = date.fromisoformat(profile["generator"]["start_date"])
    end = date.fromisoformat(profile["generator"]["end_date"])
    campaigns = {date.fromisoformat(c["date"]): c["factor"] for c in volume["campaign_days"]}
    extra_sundays = {date.fromisoformat(d) for d in volume["extra_sundays"]["dates"]}
    closed = {date.fromisoformat(d) for d in volume["closed_days"]}
    seasons = [
        (date.fromisoformat(s["from"]), date.fromisoformat(s["to"]), s["factor"]) for s in volume["season_factor"]
    ]

    plan = {}
    day = start
    while day <= end:
        if day in closed:
            factor = 0.0
        elif day in campaigns:
            factor = campaigns[day]
        else:
            season = [f for first, last, f in seasons if first <= day <= last]
            if len(season) != 1:
                raise ValueError(f"{day} is covered by {len(season)} season factors, expected 1")
            weekday = (
                volume["extra_sundays"]["factor"]
                if day in extra_sundays
                else volume["weekday_factor"][WEEKDAYS[day.weekday()]]
            )
            factor = weekday * season[0]
        plan[day] = round(volume["normal_weekday_parcels"] * factor)
        day += timedelta(days=1)
    return plan


def two_parcel_order_share(parcels_per_stop: float) -> float:
    """Share of orders with two parcels, so that the average order has parcels_per_stop."""
    if not 1 <= parcels_per_stop <= 2:
        raise ValueError(f"parcels_per_home_stop must be between 1 and 2, got {parcels_per_stop}")
    return parcels_per_stop - 1


def service_mix(profile: dict) -> list[tuple[str, str, float]]:
    """(segment, service, share) so that the overall service shares match the profile.

    Cold chain is only for the segments listed on the service. Those segments get the
    cold-chain volume first; the rest of their volume, and all volume of the other
    segments, follows the shares of the remaining services.
    """
    services = profile["services"]["outbound"]
    segments = profile["retailers"]["segments"]
    restricted = {code: s for code, s in services.items() if "segments" in s}
    open_services = {code: s["share"] for code, s in services.items() if "segments" not in s}
    open_total = sum(open_services.values())

    mix = []
    for segment in segments:
        segment_share = {}
        for code, s in restricted.items():
            if segment in s["segments"]:
                eligible = sum(segments[name]["volume_share"] for name in s["segments"])
                segment_share[code] = s["share"] / eligible
        left = 1 - sum(segment_share.values())
        if left < 0:
            raise ValueError(f"restricted services take more than all volume of {segment}")
        segment_share |= {code: left * share / open_total for code, share in open_services.items()}
        mix += [(segment, code, share) for code, share in segment_share.items()]
    return mix


def service_slots(profile: dict) -> list[tuple[str, int, str, str]]:
    """(service, slot number, start, end) for services with fixed delivery slots."""
    rows = []
    for code, s in profile["services"]["outbound"].items():
        for number, slot in enumerate(s.get("slots", []), start=1):
            first, last = slot.split("-")
            rows.append((code, number, f"{int(first):02d}:00", f"{int(last):02d}:00"))
    return rows


def booking_rules(profile: dict) -> list[tuple[str, int, float, str, str]]:
    """(service, lead days, share, earliest, latest) for every outbound service."""
    services = profile["services"]
    hours = services["booking_hours"]
    rules = []
    for code, s in services["outbound"].items():
        if "order_cutoff" in s:
            rules.append((code, 0, 1.0, hours["from"], s["order_cutoff"]))
        else:
            rules += [
                (code, int(days), share, hours["from"], hours["to"])
                for days, share in services["booking_lead_days"].items()
            ]
    return rules
