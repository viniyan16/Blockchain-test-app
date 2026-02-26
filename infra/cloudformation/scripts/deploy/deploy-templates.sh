#!/bin/bash -e

set -x

ROOT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && cd ../.. && pwd )"
BUCKET="test-bucket"
REGION="us-east-2"
LOCAL_RESOURCES_DIR="$ROOT_DIR/resources"

# aws sts get-caller-identity
aws configure list
aws s3 ls "s3://$BUCKET" --region "$REGION" || { echo "Bucket not available"; exit 1; }

echo "📤 Syncing CloudFormation templates to S3..."

aws s3 cp "$LOCAL_RESOURCES_DIR/" "s3://$BUCKET/" \
  --recursive \
  --exclude "*" \
  --include "*.yaml" \
  --cache-control "no-cache" \
  --region "$REGION"


aws s3 sync "$LOCAL_RESOURCES_DIR" "s3://$BUCKET" \
  --delete \
  --exclude "*" \
  --include "*.yaml" \
  --region "$REGION"

# aws s3 sync "$LOCAL_RESOURCES_DIR" "s3://$BUCKET" --exact-timestamps --delete


echo "✅ Templates updated in S3."