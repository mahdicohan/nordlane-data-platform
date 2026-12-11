#!/bin/sh
# The AWS CLI pointed at LocalStack, inside the LocalStack container. LocalStack
# accepts any credentials; these only satisfy the CLI.
export AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test AWS_DEFAULT_REGION=us-east-1
exec aws --endpoint-url=http://localhost:4566 "$@"
