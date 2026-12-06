# Data sources and licences

All personal data in this project is synthetic. The sources below are real open data used to make places, borders and distances realistic. Files are downloaded by `task geo:download` into `geo/raw` and are not committed; `geo/sources.yaml` lists the URLs and checksums.

| Data | Source | Licence | Used for |
|---|---|---|---|
| Stockholm city districts (stadsdelsnämndsområden), 2023, 11 areas | Stockholms stad, Dataportalen: [SBK Stadskarta - Stadsdelsnämndsområden](https://dataportalen.stockholm.se/dataportalen/srv/swe/catalog.search#/metadata/719b8823-a3f2-41a1-9b32-0259e60afda7) | CC BY (see note) | Delivery zones inside Stockholm |
| Municipality boundaries (kommuner), file of 2026-02-25 | SCB, [Digitala gränser](https://www.scb.se/hitta-statistik/regional-statistik-och-kartor/regionala-indelningar/digitala-granser/) | CC0 | Service area and zones in neighbouring municipalities |

## Notes

**Stockholm districts.** The dataset page does not state a licence of its own. It is part of the City Map product (Stadskartan), and the [product specification](https://dataportalen.stockholm.se/dataportalen/Data/Stadsbyggnadskontoret/Allm%C3%A4n_produktspecifikation_Stadskarta.pdf) publishes Stadskartan as open data under Creative Commons Attribution (CC BY). Attribution: "Källa: Stockholms stad". The file uses SWEREF 99 18 00 (EPSG:3011) and is converted to WGS 84 on load.

**SCB municipality boundaries.** Generalised borders for maps. SCB advises Lantmäteriet data for exact borders; at the zone resolution used here (H3 cells of about 0.1 km2) the difference does not change the result. SCB data needs no attribution; "Källa: SCB" is added anyway. SWEREF 99 TM (EPSG:3006).

**Updates.** Both publishers replace files from time to time. A new file fails the checksum in `geo/sources.yaml`; check the change, then update the URL and checksum in the same pull request.
