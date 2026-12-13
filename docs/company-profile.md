# Nordlane Parcel: company profile

Nordlane Parcel is a fictional last-mile carrier. This page describes the business that the synthetic data simulates. The machine-readable version is [`config/company_profile.yaml`](../config/company_profile.yaml); the generator reads every parameter from there.

## Company

- Founded 2019 in Stockholm. Delivers parcels for online retailers to homes and parcel lockers, and picks up returns.
- Phase 1 service area: Stockholm and eight neighbouring municipalities (Solna, Sundbyberg, Nacka, Lidingö, Danderyd, Sollentuna, Huddinge, Järfälla), 1.61 million residents on 31 Dec 2024. Göteborg is planned next.
- About 650,000 unique recipients over the simulated period (Sep 2025 to Jan 2026), stored only as pseudonymised IDs.

## Delivery zones

Thirteen zones, built from Stockholm's city districts (stadsdelsnämndsområden) and the neighbouring municipalities. Each zone is a set of H3 cells (resolution 9, about 0.1 km2), so zones never overlap. Why this design: [ADR-0005](adr/0005-delivery-zones-from-districts-on-h3.md). Lidingö is a zone of its own because it is an island reached by road only through Stockholm; grouped with Nacka, the typical road distance between two addresses in the zone was 2.3 times the straight line. Each zone's home hub is the terminal with the shortest measured drive time; where both are within 20%, as for Lidingö, the split follows the terminals' sorting capacity (zones of Hub South hold about 60% of residents, its share of sorting capacity is 57%).

| Code | Zone | Built from | Home hub | Residents (2024-12-31) |
|---|---|---|---|---:|
| STO-01 | Norra innerstaden | Norra innerstaden | Hub South | 155,286 |
| STO-02 | Kungsholmen | Kungsholmen | Hub South | 70,932 |
| STO-03 | Södermalm | Södermalm | Hub South | 130,402 |
| STO-04 | Västerort | Bromma, Hässelby-Vällingby, Järva | Hub North | 254,678 |
| STO-05 | Söderort väst | Hägersten-Älvsjö, Skärholmen | Hub South | 166,906 |
| STO-06 | Enskede-Årsta-Vantör | Enskede-Årsta-Vantör | Hub South | 105,241 |
| STO-07 | Söderort öst | Farsta, Skarpnäck | Hub South | 108,492 |
| STO-08 | Solna-Sundbyberg | Solna, Sundbyberg | Hub North | 142,226 |
| STO-09 | Sollentuna-Danderyd | Sollentuna, Danderyd | Hub North | 110,055 |
| STO-10 | Järfälla | Järfälla | Hub North | 88,526 |
| STO-11 | Huddinge | Huddinge | Hub South | 114,173 |
| STO-12 | Nacka | Nacka | Hub South | 111,893 |
| STO-13 | Lidingö | Lidingö | Hub North | 48,336 |

## Network and fleet

| Site | Type | Role |
|---|---|---|
| Hub South | Terminal | Inner city, southern and eastern zones, 6,000 parcels/hour sorting |
| Hub North | Terminal | Northern and western zones and Lidingö, 4,500 parcels/hour |
| City Micro-hub | Micro-hub | Inner-city cargo bike routes |

450 parcel lockers (about 60 compartments each) stand at real supermarkets, convenience stores, fuel stations and rail or metro stations taken from OpenStreetMap. The number per zone follows its residents. Lockers keep a minimum distance that depends on how dense the zone is: closer together in the inner city, further apart in the suburbs.

Each vehicle can run a day tour (09 to 16) and an evening tour (17 to 22). Tour size is limited by courier time, not only by the load space.

| Vehicle | Count | Parcels per tour, normal (day / evening) | Peak maximum | Notes |
|---|---|---|---|---|
| Electric van | 160 (96 Hub South, 64 Hub North) | 120 / 80 | 140 / 100 | Own fleet, zero tailpipe emissions |
| Cargo bike | 45 | 45 / 35 | 45 / 40 | Inner city only (Norra innerstaden, Kungsholmen, Södermalm) |
| Partner van (diesel/HVO) | up to 80 per day | 120 / 80 | 140 / 100 | Booked when own capacity is not enough, 42 SEK per parcel |

About 70% of parcels must be delivered in the evening (evening home, same day, cold chain), so the evening wave sets the capacity. Normal evening capacity is 160 × 80 + 45 × 35 = 14,375 parcels, enough for a normal Monday (about 14,500 evening parcels, with a little overtime). When demand is higher, the order of measures is: overtime on own tours (up to the peak maximum), then partner vans, then overloaded routes, which deliver late. With overtime and all partner vans the evening capacity is about 25,800 parcels, enough for Black Friday (about 25,100).

**Couriers:** 320 employed, 75% part-time (evening wave) and 25% full-time (day wave), about 85% of contracted shifts worked. Couriers belong to a hub in proportion to its vehicles. One courier shift per tour: day shifts are paid 8 hours (7 on the route), evening shifts 6 hours (5 on the route), at a fully loaded 300 SEK per paid hour. About 159 van drivers and 44 bike couriers work a normal evening.

## Retailers

| Tier | Retailers | Share of parcels | Contract discount |
|---|---|---|---|
| Large | 10 | 50% | 15% |
| Medium | 40 | 35% | 7% |
| Small | 90 | 15% | 0% |

| Segment | Retailers | Share of parcels | Return rate |
|---|---|---|---|
| E-commerce | 70 | 45% | 8% |
| Fashion | 45 | 30% | 25% |
| Pharmacy | 10 | 10% | 1% |
| Groceries | 15 | 15% | 0% |

The profile gives counts and parcel shares per tier and per segment, not per combination. The generator splits the retailers so both tables hold (for example one large pharmacy chain and one large grocery chain) and fits the volume to both sets of shares with iterative proportional fitting. Within a tier and segment, retailer sizes vary (lognormal spread), so no two retailers are exactly the same size. Retailer names are invented from ordinary Swedish words (for example "Lingonvik Kläder"); they are fictional and do not refer to real companies.

Groceries have no return shipments. A refused grocery delivery is recorded as a failed delivery with a reason, not as a return. SLA target for all retailers: 95% on time.

## Volume

- **18,000 parcels** on an average weekday (Monday to Friday). Mondays are higher (weekend orders), Fridays lower, Saturdays reduced, Sundays closed except four Sundays around Black Friday and Christmas.
- Daily demand is normal volume × weekday factor × season factor. On campaign days a single campaign factor replaces both, so weekend backlog and campaign demand are not counted twice. On the three extra Sundays in December, the Sunday factor (0.40) replaces the weekday factor and the season factor still applies.
- About 11% of orders contain two parcels, so a home stop serves 1.12 parcels on average.
- Black Friday (28 Nov 2025): about 36,000 parcels. Cyber Monday (1 Dec): about 37,800. Christmas peak until 19 Dec. Closed 24 to 26 Dec, 1 Jan and 6 Jan.

## Services and revenue

Prices are **contract list rates paid by the retailer**, not the shipping fee the consumer sees. Realised revenue is the list rate minus the retailer's tier discount, excluding VAT.

| Service | Share | List rate (SEK) | Promise |
|---|---|---|---|
| Evening home delivery | 45% | 55 | 3-hour window, 17 to 20 or 19 to 22 |
| Same-day delivery | 12% | 75 | Order by 12:00, delivered 18 to 22 |
| Parcel locker | 28% | 32 | In the locker by 12:00 next day |
| Express | 3% | 139 | Within 2 hours |
| Cold chain (groceries, pharmacy) | 12% | 95 | 3-hour window, 17 to 20 or 19 to 22 |

Same-day orders are booked on the delivery day until 12:00, express orders until 19:00. All other parcels are booked one to three days before delivery.

Average list rate is about 58 SEK. After discounts, realised **outbound revenue is about 52 SEK per parcel**.

**Returns are reported separately** (reverse logistics): home pickup 45 SEK (40% of returns), locker drop-off 25 SEK (60%). A return is counted against the month of the original delivery and keeps its own dates: return requested, picked up or dropped off, and handed back to the retailer. Fashion returns peak in early January.

A return is requested a median of 8 days after the recipient received the parcel (lognormal). Home pickups happen on the evening tour of the next operating day, locker drop-offs are collected by the day tour, and the parcel is handed back to the retailer the operating day after that. 40% of fashion parcels delivered 1 to 23 December are Christmas gifts: their return delay counts from 26 December, so they come back after the holidays. The return rate does not change, only the timing.

## Costs

| Cost | Assumption |
|---|---|
| Courier time | 300 SEK per paid hour |
| Electric van | 450 SEK per day + 4.50 SEK per km |
| Cargo bike | 150 SEK per day + 0.50 SEK per km |
| Partner van | 42 SEK per parcel |
| Hub handling | 9 SEK per parcel |
| Overhead | 6 SEK per parcel |

Rough normal-day check: about 50 day and 200 evening courier shifts cost about 27 SEK per parcel, vehicles about 6 SEK, hub and overhead 15 SEK, so about **48 SEK per delivered parcel** against about 52 SEK revenue. Lockers and dense routes carry the margin; failed attempts and partner vans eat it.

## Deliveries and failures

- About 5% of first home attempts fail. Reasons: recipient not home, access problem, route delay, wrong address, refused, damaged. Snow increases failures.
- One free re-delivery, then the parcel goes to the nearest locker. About 1.5% of locker deliveries find the locker full and go to the next locker.
- Recipients collect locker parcels between 07:00 and 22:00, a median of about 26 hours after the day tour placed them. A parcel not collected within 7 days goes back to the retailer. Refused and damaged parcels, and parcels that failed three times, are handed back to the retailer on the next operating day.
- Drive times come from OpenStreetMap routing. Real Stockholm weather adds delay (rain +8%, snow +30%, heavy snow +55%), and evening tours on days when the sun sets before 17:00 (from late October, from the real sunset times) are about 5% slower. A courier spends about 1.9 minutes at an apartment door and 1.3 minutes at a house (most evening parcels are left at the door). Routes follow the strip method: the area is served in east-west strips, alternating direction, first the stops whose window ends at 20:00, then those ending at 22:00. Evening windows are three hours long: with two-hour windows, a normal evening tour of about 73 stops could not be on time.
- Every step of a parcel is a status event: booked (retailer system), received at hub and sorted (hub scanner), out for delivery, delivered, placed in locker or delivery failed (courier app), collected from locker (locker), and the return steps. Parcels booked before the delivery day arrive at the hub with the night trucks (03:00 to 06:00). Events are stored as an immutable log with event time and ingestion time ([ADR-0009](adr/0009-raw-event-log-deduplicated-downstream.md)): 1.5% arrive hours late, 0.5% arrive after the parcel's next event, and 0.3% are sent twice.
- The data is as known at midnight at the start of 1 February 2026. Events, collections and returns after that are not in the data yet.

## Sustainability

**Zero-tailpipe share** = parcels delivered by electric vans or cargo bikes divided by all delivered parcels. HVO is a renewable fuel but not zero-tailpipe, so partner vans do not count. CO2 per parcel uses well-to-wheel factors (Swedish grid electricity for the own fleet, a diesel/HVO mix for partners).

## Stories in the data

1. **Black Friday overload in Västerort.** Demand doubles, but the zone gets only 20% more courier shifts than the Friday before, and the partner van booking misses it. First-attempt on-time in Västerort falls from 96% (21 November) to 43% (28 November); the whole network falls from 90% to 77%.
2. **Lockers vs home delivery.** Locker parcels cost about 40% less to deliver and almost never fail.
3. **Partner vans in peak week.** The zero-tailpipe share drops from 100% on normal days to 87% in Black Friday week.
4. **January returns.** Fashion return requests jump to 13,400 in the week after Christmas (29 December to 4 January), against 8,900 in the week of 8 December and 6,900 in the week before Christmas. The return rate does not change (25% of December deliveries, as in October): Christmas gifts are returned after the holidays.
5. **Heavy snow on 2 January.** 6.2 cm of snow (real weather data) slows every tour and raises failed attempts: on-time is 60%, against 91% one week later.

`task gen:check` measures each story and fails the build if it no longer shows (limits in `story_checks` of the profile).

## Normal-day KPI ranges (build fails outside these)

Normal days are weekdays in September and October 2025: no campaigns, no peak season. `task gen:check` computes the KPIs on them and fails outside these ranges.

| KPI | Range |
|---|---|
| On-time rate | 88% to 95% |
| First-attempt success | 92% to 97% |
| Cost per delivered parcel | 42 to 52 SEK |
| Realised revenue per parcel | 48 to 58 SEK |
| Stops per route-hour (van / bike) | 10 to 18 / 8 to 14 |
| ETA error P50 / P90 | 5 to 12 min / 20 to 40 min |
| Zero-tailpipe share | 97% to 100% |

Exact KPI definitions (numerators, denominators, owners) are in the [metric catalogue](metric-catalogue.md).
