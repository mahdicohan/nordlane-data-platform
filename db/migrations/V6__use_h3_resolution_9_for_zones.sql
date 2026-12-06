-- Zones move from H3 resolution 8 (about 0.7 km2 per cell, edge about 460 m) to
-- resolution 9 (about 0.1 km2, edge about 175 m). At resolution 8 the smallest zone,
-- Kungsholmen, got 5 cells covering 2.4 km2 of its 7.0 km2, so many addresses near
-- its borders would have been assigned to a neighbouring zone.

-- The cells are derived data. They are removed here, because they no longer pass the
-- new constraint, and `task geo:zones` builds them again at the new resolution.
DELETE FROM ref.zone_h3_cell;

ALTER TABLE ref.zone_h3_cell DROP CONSTRAINT zone_h3_cell_resolution;
-- Must match zones.h3_resolution in config/company_profile.yaml.
ALTER TABLE ref.zone_h3_cell
    ADD CONSTRAINT zone_h3_cell_resolution CHECK (h3_get_resolution(h3_cell) = 9);
COMMENT ON TABLE ref.zone_h3_cell IS 'H3 cells (resolution 9) that make up each zone';

CREATE OR REPLACE FUNCTION ref.zone_for_point(lon double precision, lat double precision)
    RETURNS smallint
    LANGUAGE sql
    STABLE
    PARALLEL SAFE
    RETURN (
        SELECT c.zone_id
        FROM ref.zone_h3_cell AS c
        WHERE c.h3_cell = h3_latlng_to_cell(point(lon, lat), 9)
    );
