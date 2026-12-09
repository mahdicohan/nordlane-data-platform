#!/bin/sh
# Loads OpenStreetMap supermarkets, convenience stores, fuel stations and railway
# stations (exported by osmium as GeoJSON sequence) into geo_import.osm_locker_site.
# Names and brands are not imported.
# Runs inside the GDAL container. Connection settings come from the PG* variables.
set -eu

ogr2ogr -f PostgreSQL "PG:dbname=$PGDATABASE" \
    /geo/raw/stockholm-locker-sites.geojsonseq \
    -sql "SELECT shop, amenity, railway FROM \"stockholm-locker-sites\"" \
    -nln geo_import.osm_locker_site -overwrite \
    -lco GEOMETRY_NAME=geom -lco SPATIAL_INDEX=NONE -nlt GEOMETRY

echo "imported: geo_import.osm_locker_site"
