-- Returns are priced services too, but the parcel travels from the recipient back to
-- the retailer. Reports keep outbound and return revenue apart with this flag.
ALTER TABLE ref.service
    ADD COLUMN is_return boolean NOT NULL DEFAULT false;
COMMENT ON COLUMN ref.service.is_return IS 'True for return services (home pickup, locker drop-off)';

-- Parameters the generator derives from config/company_profile.yaml and needs in SQL.
-- No grants: services and exports never read this schema.
CREATE SCHEMA gen;
COMMENT ON SCHEMA gen IS 'Synthetic data generator: plans derived from the company profile';

CREATE TABLE gen.retailer_volume (
    retailer_code text          PRIMARY KEY REFERENCES ref.retailer (retailer_code),
    volume_share  numeric(9,8)  NOT NULL CHECK (volume_share > 0 AND volume_share < 1)
);
COMMENT ON TABLE gen.retailer_volume IS 'Share of all outbound parcels sent by each retailer. Shares add up to 1.';
