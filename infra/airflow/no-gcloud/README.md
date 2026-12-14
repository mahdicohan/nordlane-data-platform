Empty stand-in for the gcloud configuration folder. Airflow mounts it when
GCLOUD_CONFIG_DIR is not set in .env: there are no Google credentials, so the
pipeline builds the warehouse on DuckDB instead of BigQuery.
