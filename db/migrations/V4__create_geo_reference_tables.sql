-- Geographic reference data: municipalities, zones, hubs and lockers.
-- All geometries use WGS 84 (SRID 4326), the same system as H3, GPS coordinates
-- and BigQuery GEOGRAPHY. Distances and areas are computed with the geography type.

CREATE TABLE ref.municipality (
    municipality_code text PRIMARY KEY CHECK (municipality_code ~ '^[0-9]{4}$'),
    municipality_name text NOT NULL,
    boundary          geometry(MultiPolygon, 4326) CHECK (ST_IsValid(boundary))
);
COMMENT ON TABLE ref.municipality IS 'Kommuner in the service area, identified by their SCB code';
COMMENT ON COLUMN ref.municipality.boundary IS 'Loaded from SCB open data. NULL until the geo data is loaded.';

CREATE TABLE ref.zone (
    zone_id   smallint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    zone_code text     NOT NULL UNIQUE CHECK (zone_code ~ '^[A-Z]{3}-[0-9]{2}$'),
    zone_name text     NOT NULL,
    boundary  geometry(MultiPolygon, 4326) NOT NULL CHECK (ST_IsValid(boundary))
);
COMMENT ON TABLE ref.zone IS 'Delivery zones built from H3 cells and clipped to the service area';
COMMENT ON COLUMN ref.zone.zone_code IS 'City prefix and number, for example STO-01';

-- The primary key on h3_cell means a cell can belong to only one zone,
-- so zones cannot overlap by construction.
CREATE TABLE ref.zone_h3_cell (
    h3_cell h3index  PRIMARY KEY,
    zone_id smallint NOT NULL REFERENCES ref.zone,
    -- Must match zones.h3_resolution in config/company_profile.yaml.
    CONSTRAINT zone_h3_cell_resolution CHECK (h3_get_resolution(h3_cell) = 8)
);
CREATE INDEX zone_h3_cell_zone_id_idx ON ref.zone_h3_cell (zone_id);
COMMENT ON TABLE ref.zone_h3_cell IS 'H3 cells (resolution 8) that make up each zone';

CREATE TABLE ref.hub (
    hub_code               text             PRIMARY KEY CHECK (hub_code ~ '^[A-Z]+(-[A-Z]+)+$'),
    hub_name               text             NOT NULL,
    hub_type               text             NOT NULL CHECK (hub_type IN ('terminal', 'micro_hub')),
    lat                    double precision NOT NULL,
    lon                    double precision NOT NULL,
    geom                   geometry(Point, 4326)
                           GENERATED ALWAYS AS (ST_SetSRID(ST_MakePoint(lon, lat), 4326)) STORED,
    sort_capacity_per_hour integer          NOT NULL CHECK (sort_capacity_per_hour > 0),
    -- Bounding box of Sweden. Also catches swapped latitude and longitude.
    CONSTRAINT hub_in_sweden CHECK (lat BETWEEN 55 AND 70 AND lon BETWEEN 10 AND 25)
);
COMMENT ON TABLE ref.hub IS 'Sorting terminals and micro-hubs where tours start and end';

-- Returns the zone that contains a location, or NULL outside the service area.
-- The location is mapped to its H3 cell and looked up by primary key, so the
-- result always agrees with the cell-to-zone assignment.
-- h3_latlng_to_cell takes a point as (longitude, latitude).
CREATE FUNCTION ref.zone_for_point(lon double precision, lat double precision)
    RETURNS smallint
    LANGUAGE sql
    STABLE
    PARALLEL SAFE
    RETURN (
        SELECT c.zone_id
        FROM ref.zone_h3_cell AS c
        WHERE c.h3_cell = h3_latlng_to_cell(point(lon, lat), 8)
    );

-- Trigger function for tables with lat, lon and zone_id columns.
-- The zone always follows the coordinates, so a loader cannot store a wrong zone.
CREATE FUNCTION ref.set_zone_from_location()
    RETURNS trigger
    LANGUAGE plpgsql
AS $$
BEGIN
    NEW.zone_id := ref.zone_for_point(NEW.lon, NEW.lat);
    IF NEW.zone_id IS NULL THEN
        RAISE EXCEPTION 'No delivery zone covers location (lat %, lon %) in %',
            NEW.lat, NEW.lon, TG_TABLE_NAME
            USING ERRCODE = 'check_violation';
    END IF;
    RETURN NEW;
END
$$;

CREATE TABLE ref.locker (
    locker_id    integer          GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    locker_code  text             NOT NULL UNIQUE CHECK (locker_code ~ '^LCK-[0-9]{4}$'),
    lat          double precision NOT NULL,
    lon          double precision NOT NULL,
    geom         geometry(Point, 4326)
                 GENERATED ALWAYS AS (ST_SetSRID(ST_MakePoint(lon, lat), 4326)) STORED,
    zone_id      smallint         NOT NULL REFERENCES ref.zone,
    compartments smallint         NOT NULL CHECK (compartments BETWEEN 1 AND 500),
    opened_on    date             NOT NULL,
    closed_on    date,
    CONSTRAINT locker_in_sweden CHECK (lat BETWEEN 55 AND 70 AND lon BETWEEN 10 AND 25),
    CONSTRAINT locker_dates CHECK (closed_on IS NULL OR closed_on > opened_on)
);
COMMENT ON TABLE ref.locker IS 'Parcel lockers. zone_id is set by a trigger from the coordinates.';

CREATE INDEX locker_zone_id_idx ON ref.locker (zone_id);
-- Nearest-locker search when a locker is full (ORDER BY geom <-> point uses this index).
CREATE INDEX locker_geom_gist ON ref.locker USING gist (geom);

CREATE TRIGGER locker_set_zone
    BEFORE INSERT OR UPDATE OF lat, lon, zone_id ON ref.locker
    FOR EACH ROW
    EXECUTE FUNCTION ref.set_zone_from_location();
