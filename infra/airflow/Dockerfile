# syntax=docker/dockerfile:1
# Airflow 3.4 with Cosmos, plus two separate virtual environments: one for dbt and one
# for the lake and BigQuery tools. Separate environments keep dbt's and Airflow's
# dependencies from conflicting; both are installed from the uv.lock files in the repo,
# so they have the same versions as local runs and CI.
# Build context: the repository root (see Dockerfile.dockerignore for what is sent).

FROM astral/uv:0.13.10@sha256:a3ea1357342c1a4bf9a0c53a3deb1b55379aefa037338d8113d5771efa01774f AS uv

FROM apache/airflow:slim-3.4.1-python3.14@sha256:bdc8874486b6ebae6c94880511050f095101c0bc9d726796d2b1bd43666b48a0

ARG AIRFLOW_VERSION=3.4.1
ARG PYTHON_VERSION=3.14

# Numeric user IDs: root (0) for setup, then the image's airflow user (50000).
USER 0
# The Airflow image ships its own (newer) uv earlier on the PATH; the repo pins 0.13.10
# (required-version in pyproject.toml), so ours gets its own folder and is called by path.
COPY --from=uv /uv /opt/uv/uv
RUN mkdir -p /opt/venvs /opt/nordlane/duckdb \
 && chown -R airflow:0 /opt/venvs /opt/nordlane
USER 50000

# Providers and Cosmos go into Airflow's own environment, checked against the
# constraints file of this Airflow release (it pins every dependency).
RUN pip install --no-cache-dir \
      "apache-airflow==${AIRFLOW_VERSION}" \
      "apache-airflow-providers-standard==1.22.1" \
      "apache-airflow-providers-postgres==7.1.2" \
      "astronomer-cosmos==1.16.0" \
      --constraint "https://raw.githubusercontent.com/apache/airflow/constraints-${AIRFLOW_VERSION}/constraints-${PYTHON_VERSION}.txt"

ENV UV_LINK_MODE=copy \
    UV_PYTHON_DOWNLOADS=never \
    UV_PYTHON=/usr/local/bin/python \
    UV_COMPILE_BYTECODE=1 \
    UV_NO_CACHE=1

# dbt (dbt-core, dbt-duckdb, dbt-bigquery) from warehouse/dbt/uv.lock.
WORKDIR /opt/venvs/dbt-project
COPY --chown=airflow:0 warehouse/dbt/pyproject.toml warehouse/dbt/uv.lock ./
RUN UV_PROJECT_ENVIRONMENT=/opt/venvs/dbt /opt/uv/uv sync --frozen --no-dev

# Lake and BigQuery tools (boto3, google-cloud-bigquery, the loader) from warehouse/loader/uv.lock.
WORKDIR /opt/venvs/loader-project
COPY --chown=airflow:0 warehouse/loader/pyproject.toml warehouse/loader/uv.lock ./
COPY --chown=airflow:0 warehouse/loader/src ./src
RUN UV_PROJECT_ENVIRONMENT=/opt/venvs/loader /opt/uv/uv sync --frozen --no-dev --no-editable

# The dbt project is part of the image, like the code of any service: Airflow reads it
# from the container's own disk instead of a slow Windows folder, and a run always uses
# the version the image was built from (task airflow:up rebuilds after changes).
# The manifest written by dbt parse lets Cosmos build the task graph without running
# dbt when the DAG is parsed.
WORKDIR /opt/nordlane/dbt
COPY --chown=airflow:0 warehouse/dbt/dbt_project.yml warehouse/dbt/profiles.yml ./
COPY --chown=airflow:0 warehouse/dbt/macros ./macros
COPY --chown=airflow:0 warehouse/dbt/models ./models
COPY --chown=airflow:0 warehouse/dbt/seeds ./seeds
COPY --chown=airflow:0 warehouse/dbt/tests ./tests
RUN DBT_SEND_ANONYMOUS_USAGE_STATS=false /opt/venvs/dbt/bin/dbt parse \
      --profiles-dir . --target duckdb --log-path /tmp/dbt-logs

WORKDIR /opt/airflow
