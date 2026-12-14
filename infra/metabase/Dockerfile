# syntax=docker/dockerfile:1
# Metabase with the DuckDB driver, for the dashboards on the DuckDB warehouse.
# The official Metabase image is based on Alpine Linux (musl libc), and the native
# library inside DuckDB's JDBC driver needs glibc, so this image starts from an
# Ubuntu-based Java 21 runtime instead. Both jars are pinned by version and checksum.
# The driver's DuckDB (1.5.6) must not be older than the DuckDB that dbt writes the
# file with (warehouse/dbt/uv.lock): an older DuckDB cannot read a newer file format.
FROM eclipse-temurin:21.0.13.1_2-jre-noble@sha256:d8c4be3c3bfbb003cf84ce7ad32dd73533cee8f21bd8a0a1f9a38eaddcdfd443

ARG METABASE_VERSION=0.64.6.1
ARG METABASE_SHA256=114172d6c910216dae50614b03c559e311209a0837e0ce4a012aa6c2c96a27e8
ARG DUCKDB_DRIVER_VERSION=1.5.6.0
ARG DUCKDB_DRIVER_SHA256=e95f49d5668a0e57c83d05533efa76fd8f37dde26db82dd07bb33cbfbe50a69b

RUN groupadd --system --gid 2000 metabase \
 && useradd --system --uid 2000 --gid metabase --home-dir /app --no-create-home metabase \
 && mkdir -p /app/plugins \
 && chown -R metabase:metabase /app

ADD --checksum=sha256:${METABASE_SHA256} --chown=2000:2000 \
    https://downloads.metabase.com/v${METABASE_VERSION}/metabase.jar /app/metabase.jar
# Metabase unpacks its plugins into this folder at startup, so it must be writable.
ADD --checksum=sha256:${DUCKDB_DRIVER_SHA256} --chown=2000:2000 \
    https://github.com/motherduckdb/metabase_duckdb_driver/releases/download/${DUCKDB_DRIVER_VERSION}/duckdb.metabase-driver.jar \
    /app/plugins/duckdb.metabase-driver.jar

USER 2000
WORKDIR /app
ENV MB_PLUGINS_DIR=/app/plugins
EXPOSE 3000
ENTRYPOINT ["java", "-jar", "/app/metabase.jar"]
