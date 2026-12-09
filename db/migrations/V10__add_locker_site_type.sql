-- Lockers stand at real host sites from OpenStreetMap. The kind of site matters for
-- analysis: a locker at a metro station sees other traffic than one at a fuel station.
-- ref.locker is still empty in every environment, so the column can be NOT NULL.
ALTER TABLE ref.locker
    ADD COLUMN site_type text NOT NULL
        CHECK (site_type IN ('supermarket', 'convenience_store', 'fuel_station', 'station'));

CREATE TABLE geo_import.locker_site (
    site_type text             NOT NULL,
    lat       double precision NOT NULL,
    lon       double precision NOT NULL
);
COMMENT ON TABLE geo_import.locker_site IS 'Candidate locker sites from geo/derived/locker_sites.csv (derived from OpenStreetMap, ODbL)';
