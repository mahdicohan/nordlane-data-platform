# osmium-tool for clipping and filtering OpenStreetMap extracts.
# Debian trixie (stable) ships osmium-tool 1.18.0; the version is pinned so that
# a rebuild cannot change it silently. The base image is pinned by digest.
FROM debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0

ARG OSMIUM_VERSION=1.18.0-1

RUN apt-get update \
 && apt-get install -y --no-install-recommends "osmium-tool=${OSMIUM_VERSION}" \
 && rm -rf /var/lib/apt/lists/*

ENTRYPOINT ["osmium"]
