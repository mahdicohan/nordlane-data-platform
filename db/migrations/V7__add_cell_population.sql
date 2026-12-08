-- Residents per H3 cell, from SCB's 1 km population grid. The generator places
-- deliveries in proportion to it, so demand follows where people actually live.
ALTER TABLE ref.zone_h3_cell
    ADD COLUMN population numeric(9,1) NOT NULL DEFAULT 0 CHECK (population >= 0);
COMMENT ON COLUMN ref.zone_h3_cell.population IS 'Residents, spread from 1 km grid squares by share of area';

-- One row per 1 km square, identified by its lower-left corner in EPSG:3035 (ETRS89-LAEA).
CREATE TABLE geo_import.population_grid (
    north_m    integer NOT NULL CHECK (north_m % 1000 = 0),
    east_m     integer NOT NULL CHECK (east_m % 1000 = 0),
    population integer NOT NULL CHECK (population >= 0),
    PRIMARY KEY (north_m, east_m)
);
COMMENT ON TABLE geo_import.population_grid IS 'SCB total population per 1 km square (INSPIRE), loaded by nordlane-load-population';

-- Official residents per member area (district or municipality), from the config.
-- Used as control totals: the grid gives the spread inside an area, this the level.
ALTER TABLE geo_import.zone_area
    ADD COLUMN population integer CHECK (population > 0);

-- The member area each H3 cell was assigned to, written by geo/build_zones.sql.
CREATE TABLE geo_import.cell_area (
    h3_cell   h3index PRIMARY KEY,
    area_type text    NOT NULL,
    area_key  text    NOT NULL,
    FOREIGN KEY (area_type, area_key) REFERENCES geo_import.zone_area
);
