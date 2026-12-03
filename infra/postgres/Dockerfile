# PostgreSQL 18 + PostGIS 3.6 base image (ships PostgreSQL 18.6, upgraded to 18.7 below).
# The tag 18-3.6 moves with every patch release, so the image is pinned by digest.
FROM postgis/postgis:18-3.6@sha256:4a43e3c3e5d55b9208240fc71db543b79c638766280c625a425bd0a2390989c4

# Packages from the PGDG apt repository, pinned to exact versions.
# The extension packages pull in a newer PostgreSQL 18 minor release as a dependency,
# so the server, client and libpq packages (and the H3 library) are pinned too. Otherwise apt would
# upgrade them silently.
ARG PG_VERSION=18.7-1.pgdg13+5
ARG H3_VERSION=4.2.3-6.pgdg13+1
ARG LIBH3_VERSION=4.5.0-1.pgdg13+1
ARG PARTMAN_VERSION=5.5.1-1.pgdg13+1
ARG PGTAP_VERSION=1.3.4-2.pgdg13+1

RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      "postgresql-18=${PG_VERSION}" \
      "postgresql-client-18=${PG_VERSION}" \
      "libpq5=${PG_VERSION}" \
      "libh3-1=${LIBH3_VERSION}" \
      "postgresql-18-h3=${H3_VERSION}" \
      "postgresql-18-partman=${PARTMAN_VERSION}" \
      "postgresql-18-pgtap=${PGTAP_VERSION}" \
 && rm -rf /var/lib/apt/lists/*

# The base image creates PostGIS, topology and tiger geocoder extensions on first start.
# Extensions are managed by our migrations instead, so that init script is removed.
RUN rm -f /docker-entrypoint-initdb.d/10_postgis.sh

COPY postgresql.conf /etc/postgresql/postgresql.conf
COPY pg_hba.conf /etc/postgresql/pg_hba.conf
