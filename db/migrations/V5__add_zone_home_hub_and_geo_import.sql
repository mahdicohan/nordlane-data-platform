-- Each zone is served by one home hub. ref.zone is still empty in every environment
-- at this point, so the column can be added as NOT NULL without a default.
ALTER TABLE ref.zone
    ADD COLUMN home_hub_code text NOT NULL REFERENCES ref.hub;

-- Raw open data and zone definitions used to build the geographic reference data.
-- No grants: only the build tasks read this schema, services never do.
CREATE SCHEMA geo_import;
COMMENT ON SCHEMA geo_import IS 'Raw boundary files and zone definitions, input for building ref.zone';

-- Zone definitions from config/company_profile.yaml, one row per member area.
-- The primary key means a district or municipality can belong to only one zone.
CREATE TABLE geo_import.zone_area (
    area_type     text     NOT NULL CHECK (area_type IN ('district', 'municipality')),
    area_key      text     NOT NULL,
    zone_code     text     NOT NULL,
    zone_name     text     NOT NULL,
    zone_order    smallint NOT NULL,
    home_hub_code text     NOT NULL,
    PRIMARY KEY (area_type, area_key)
);
COMMENT ON COLUMN geo_import.zone_area.area_key IS 'District name as in the source file, or SCB municipality code';
