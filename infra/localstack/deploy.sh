#!/bin/sh
# Creates the lake bucket and creates or updates the export Lambda function.
# Runs inside the LocalStack container (task lake:deploy), with the AWS CLI it ships.
# Expects LAKE_BUCKET, LAMBDA_RUNTIME, POSTGRES_DB and EXPORT_DB_PASSWORD.
set -eu

aws="sh /opt/nordlane/scripts/aws.sh"

function_name=nordlane-export

$aws s3api head-bucket --bucket "$LAKE_BUCKET" 2>/dev/null \
    || $aws s3 mb "s3://$LAKE_BUCKET"

python3 -m zipfile -c /tmp/export.zip /opt/nordlane/export/index.mjs

# Built with json.dumps, so a password with commas or quotes cannot break the value.
environment=$(python3 -c '
import json, os
print(json.dumps({"Variables": {
    "LAKE_BUCKET": os.environ["LAKE_BUCKET"],
    "PGHOST": "postgres",
    "PGPORT": "5432",
    "PGDATABASE": os.environ["POSTGRES_DB"],
    "PGUSER": "nordlane_export",
    "PGPASSWORD": os.environ["EXPORT_DB_PASSWORD"],
}}))')

if $aws lambda get-function --function-name "$function_name" >/dev/null 2>&1; then
    $aws lambda update-function-code --function-name "$function_name" \
        --zip-file fileb:///tmp/export.zip >/dev/null
    $aws lambda wait function-updated-v2 --function-name "$function_name"
    $aws lambda update-function-configuration --function-name "$function_name" \
        --runtime "$LAMBDA_RUNTIME" --environment "$environment" >/dev/null
else
    # LocalStack does not check IAM by default; on AWS the role needs s3:GetObject and
    # s3:PutObject on the bucket and network access to the database.
    $aws lambda create-function --function-name "$function_name" \
        --runtime "$LAMBDA_RUNTIME" --handler index.handler \
        --role arn:aws:iam::000000000000:role/nordlane-export \
        --timeout 900 --memory-size 2048 \
        --zip-file fileb:///tmp/export.zip --environment "$environment" >/dev/null
fi
$aws lambda wait function-updated-v2 --function-name "$function_name"
echo "deployed $function_name ($LAMBDA_RUNTIME), bucket s3://$LAKE_BUCKET"
