#!/bin/sh
# Loads OpenStreetMap features with an addr:postcode tag (exported by osmium as
# GeoJSON sequence) into geo_import.osm_postcode.
# Runs inside the GDAL container. Connection settings come from the PG* variables.
set -eu

ogr2ogr -f PostgreSQL "PG:dbname=$PGDATABASE" \
    /geo/raw/stockholm-postcodes.geojsonseq \
    -sql "SELECT \"addr:postcode\" AS postcode FROM \"stockholm-postcodes\"" \
    -nln geo_import.osm_postcode -overwrite \
    -lco GEOMETRY_NAME=geom -lco SPATIAL_INDEX=NONE -nlt GEOMETRY

echo "imported: geo_import.osm_postcode"
