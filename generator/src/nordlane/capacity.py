"""Capacity plan: how many tours of each vehicle type serve each zone in one wave.

Order of measures when demand exceeds the normal load per tour:
1. own vehicles, limited by vehicles and couriers on duty at the hub;
2. overtime: own tours carry up to max_parcels_per_tour;
3. partner vans, up to the daily limit;
4. what is left stays on the own tours (overloaded routes, late deliveries).
Cargo bikes serve only their zones and are planned first there.
"""

import math
from dataclasses import dataclass

from nordlane.lockers import largest_remainder


@dataclass(frozen=True)
class ZoneTours:
    zone_code: str
    vehicle_type: str
    tours: int
    parcels: int


def _split_tours(parcels: dict[str, int], available: int, target: int) -> dict[str, int]:
    """Tours per zone: what each zone needs at the target load if there are enough,
    otherwise the available tours in proportion to parcels, at least one per zone."""
    need = {z: math.ceil(p / target) for z, p in parcels.items() if p > 0}
    if sum(need.values()) <= available:
        return need
    if available < len(need):
        raise ValueError(f"{available} tours for {len(need)} zones with parcels")
    extra = largest_remainder({z: parcels[z] for z in need}, available - len(need))
    return {z: 1 + extra[z] for z in need}


def plan_wave(
    wave: str,
    parcels: dict[str, int],
    zone_hub: dict[str, str],
    fleet: dict,
    on_duty: dict[tuple[str, str], int],
    partners_left: int,
    own_tour_caps: dict[str, int] | None = None,
    no_partner_zones: set[str] | None = None,
) -> tuple[list[ZoneTours], int]:
    """Tours for one wave. parcels: parcels per zone; zone_hub: home terminal per zone;
    on_duty: couriers per (hub, wave); own_tour_caps and no_partner_zones apply planning
    rules to single zones (the Black Friday story). Returns the tours and partner tours used."""
    own_tour_caps = own_tour_caps or {}
    no_partner_zones = no_partner_zones or set()
    plan: list[ZoneTours] = []
    left = dict(parcels)

    # Cargo bikes first, in their zones.
    bike = fleet["cargo_bike"]
    bike_hub = next(iter(bike["home_hubs"]))
    bike_parcels = {z: left.get(z, 0) for z in bike["zones"]}
    available = min(bike["count"], on_duty.get((bike_hub, wave), 0))
    if available and any(bike_parcels.values()):
        tours = _split_tours(bike_parcels, available, bike["parcels_per_tour"][wave])
        for zone, n in tours.items():
            # Bikes take at most their normal load; the rest goes to vans.
            carried = min(left[zone], n * bike["parcels_per_tour"][wave])
            plan.append(ZoneTours(zone, "cargo_bike", n, carried))
            left[zone] -= carried

    van, partner = fleet["electric_van"], fleet["partner_van"]
    target, max_load = van["parcels_per_tour"][wave], van["max_parcels_per_tour"][wave]
    overflow: dict[str, int] = {}
    for hub, vans in van["home_hubs"].items():
        hub_parcels = {z: p for z, p in left.items() if zone_hub[z] == hub and p > 0}
        if not hub_parcels:
            continue
        tours = _split_tours(hub_parcels, min(vans, on_duty.get((hub, wave), 0)), target)
        for zone, n in tours.items():
            n = min(n, own_tour_caps.get(zone, n))
            carried = min(hub_parcels[zone], n * max_load)
            plan.append(ZoneTours(zone, "electric_van", n, carried))
            if hub_parcels[zone] > carried:
                overflow[zone] = hub_parcels[zone] - carried

    # Partner vans for what own tours cannot carry even with overtime. If there are not
    # enough, they are shared in proportion to each zone's overflow.
    partner_max = partner["max_parcels_per_tour"][wave]
    need = {z: math.ceil(o / partner_max) for z, o in overflow.items() if z not in no_partner_zones}
    if sum(need.values()) > partners_left:
        share = largest_remainder({z: overflow[z] for z in need}, partners_left) if need else {}
        need = {z: min(n, share[z]) for z, n in need.items()}
    used = 0
    for zone in sorted(need):
        if need[zone] <= 0:
            continue
        carried = min(overflow[zone], need[zone] * partner_max)
        plan.append(ZoneTours(zone, "partner_van", need[zone], carried))
        overflow[zone] -= carried
        used += need[zone]

    # Whatever is still left stays on the zone's own van tours: overloaded routes.
    if any(overflow.values()):
        plan = [
            ZoneTours(t.zone_code, t.vehicle_type, t.tours, t.parcels + overflow.get(t.zone_code, 0))
            if t.vehicle_type == "electric_van"
            else t
            for t in plan
        ]
    return plan, used
