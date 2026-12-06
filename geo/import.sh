#!/bin/sh
# Loads the downloaded boundary files into the geo_import schema.
# Runs inside the GDAL container. Connection settings come from the PG* variables.
set -eu

raw=/geo/raw
common="-overwrite -lco GEOMETRY_NAME=geom -lco SPATIAL_INDEX=NONE -nlt PROMOTE_TO_MULTI -dim XY"

# Stockholm city districts. SWEREF 99 18 00 (EPSG:3011). The file stores
# polygons with a Z value, which -dim XY drops.
# shellcheck disable=SC2086
ogr2ogr -f PostgreSQL "PG:dbname=$PGDATABASE" \
    "/vsizip/$raw/Stadskartans_Stadsdelsnamnder_2023.zip/Stadsdelsnämnder.shp" \
    -nln geo_import.stockholm_district -a_srs EPSG:3011 $common

# SCB municipality boundaries, a zip inside the downloaded zip. SWEREF 99 TM
# (EPSG:3006); the .prj file does not name the system, so it is set here.
# The .dbf has no code page file and uses Windows-1252.
# shellcheck disable=SC2086
ogr2ogr -f PostgreSQL "PG:dbname=$PGDATABASE" \
    "/vsizip/{/vsizip/$raw/shape_svenska_260225.zip/Kommun_Sweref99TM.zip}/Kommun_Sweref99TM.shp" \
    -oo ENCODING=CP1252 \
    -sql "SELECT KnKod AS municipality_code, KnNamn AS municipality_name FROM Kommun_Sweref99TM" \
    -nln geo_import.scb_municipality -a_srs EPSG:3006 $common

echo "imported: geo_import.stockholm_district, geo_import.scb_municipality"
