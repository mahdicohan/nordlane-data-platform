# Data sources and licences

All personal data in this project is synthetic. The sources below are real open data used to make places, borders, demand and weather realistic. Fixed files are downloaded by `task geo:download` into `geo/raw` and are not committed. Sources that change over time are read by `task geo:refresh-derived`, which writes small files to `geo/derived` that are committed. `geo/sources.yaml` lists all URLs and checksums.

| Data | Source | Licence | Used for |
|---|---|---|---|
| Stockholm city districts (stadsdelsnämndsområden), 2023, 11 areas | Stockholms stad, Dataportalen: [SBK Stadskarta - Stadsdelsnämndsområden](https://dataportalen.stockholm.se/dataportalen/srv/swe/catalog.search#/metadata/719b8823-a3f2-41a1-9b32-0259e60afda7) | CC BY (see note) | Delivery zones inside Stockholm |
| Municipality boundaries (kommuner), file of 2026-02-25 | SCB, [Digitala gränser](https://www.scb.se/hitta-statistik/regional-statistik-och-kartor/regionala-indelningar/digitala-granser/) | CC0 | Service area and zones in neighbouring municipalities |
| Population per 1 km square, Stockholm county, 2024-12-31 | SCB, [Statistik på rutor](https://www.scb.se/vara-tjanster/oppna-data/oppna-geodata/statistik-pa-rutor/) (INSPIRE download) | CC0 | Where residents live inside each zone |
| Residents per municipality and city district, 2024-12-31 | SCB (municipalities), Stockholms stad, Befolkningsöversikt 2024 (districts) | Published official statistics | Control totals for the population per zone (values in `config/company_profile.yaml`) |
| OpenStreetMap, extract for Sweden of 2026-01-01 | [Geofabrik](https://download.geofabrik.de/europe/sweden.html) | ODbL 1.0 | Road network for travel times (`geo/derived/travel_calibration.csv`), addresses with postal codes (`geo/derived/postal_codes.csv`), candidate locker sites (`geo/derived/locker_sites.csv`) |
| Daily weather, Stockholm, 2025-09-01 to 2026-01-31 | [Open-Meteo](https://open-meteo.com/) historical weather API | CC BY 4.0 | Delays, failed deliveries, darkness (`geo/derived/weather_daily.csv`); the same file is the warehouse's weather dimension (dbt seed `weather_day`) |

## Notes

**Stockholm districts.** The dataset page does not state a licence of its own. It is part of the City Map product (Stadskartan), and the [product specification](https://dataportalen.stockholm.se/dataportalen/Data/Stadsbyggnadskontoret/Allm%C3%A4n_produktspecifikation_Stadskarta.pdf) publishes Stadskartan as open data under Creative Commons Attribution (CC BY). Attribution: "Källa: Stockholms stad". The file uses SWEREF 99 18 00 (EPSG:3011) and is converted to WGS 84 on load.

**SCB municipality boundaries.** Generalised borders for maps. SCB advises Lantmäteriet data for exact borders; at the zone resolution used here (H3 cells of about 0.1 km2) the difference does not change the result. SCB data needs no attribution; "Källa: SCB" is added anyway. SWEREF 99 TM (EPSG:3006).

**Population grid.** Every feature in the INSPIRE file carries the same polygon (the county's bounding box); the 1 km square is only encoded in the feature id, for example `CRS3035RES1000mN4015000E4747000` (lower-left corner in EPSG:3035). The loader rebuilds the squares from the id. The file sums to 2,465,356 residents, the population of Stockholm county.

**Population per zone.** Each square's residents are split between the H3 cells it overlaps, by share of area, and then the cells of each district or municipality are scaled to its official population. Without the scaling, residents leak across borders (a square on the Stockholm-Solna border is split by area, not by where people live) and coastal squares lose the part that lies in water: Lidingö kept only 27,381 of 48,336 residents. Known limitation: within an area all cells get the same factor, so coastal cells stay slightly under-weighted.

**OpenStreetMap.** © OpenStreetMap contributors, available under the Open Database License (ODbL). The two files in `geo/derived` that are built from it are derived databases and are published under the ODbL as well. The extract is a dated snapshot, so the result does not change when OpenStreetMap is edited; `task routing:build` recreates both files (not in CI, the extract is 752 MB).

**Postal codes.** Each populated H3 cell gets the most common `addr:postcode` of the OpenStreetMap addresses inside it, or the code of the nearest address if it has none. 44 to 83% of residents per zone live in cells with their own addresses. Codes 100 00 to 109 99 are P.O. box and large-customer codes in Stockholm; they appear on company buildings and are skipped, because home deliveries never use them.

**Locker sites.** Candidate sites are OpenStreetMap supermarkets, convenience stores, fuel stations and railway or metro stations inside the delivery zones, the kinds of places where parcel lockers usually stand. Only the type and coordinates are kept, no names or brands. A place mapped twice (a node and a building outline) is kept once.

**Weather.** One point (Stockholm city centre) represents the whole service area. Open-Meteo requires attribution: "Weather data by Open-Meteo.com".

**Updates.** The publishers replace files from time to time. A new file fails the checksum in `geo/sources.yaml`; check the change, then update the URL and checksum in the same pull request.

## Considered and not used

| Data | Reason |
|---|---|
| Parcel lockers already mapped in OpenStreetMap (`amenity=parcel_locker`) | They belong to real carriers and carry their brands. Lockers are placed at shops and stations instead. |
| GeoNames postal codes for Sweden | Coordinates are town centroids: the 3,453 codes in the service area sit on 74 points, so they cannot place a postal code. Postal codes come from OpenStreetMap addresses instead. |
