-- Postal code per H3 cell: the most common addr:postcode among OpenStreetMap
-- addresses in the cell. Populated cells without addresses take the code of the
-- nearest address. Cells without residents have no postal code.
ALTER TABLE ref.zone_h3_cell
    ADD COLUMN postal_code text CHECK (postal_code ~ '^[0-9]{3} [0-9]{2}$');

CREATE TABLE geo_import.cell_postal_code (
    h3_cell       h3index PRIMARY KEY,
    postal_code   text    NOT NULL CHECK (postal_code ~ '^[0-9]{3} [0-9]{2}$'),
    address_count integer NOT NULL CHECK (address_count >= 0)
);
COMMENT ON TABLE geo_import.cell_postal_code IS 'Postal code per cell from geo/derived/postal_codes.csv (derived from OpenStreetMap, ODbL)';
COMMENT ON COLUMN geo_import.cell_postal_code.address_count IS 'OSM addresses in the cell; 0 means the code was taken from the nearest address';
