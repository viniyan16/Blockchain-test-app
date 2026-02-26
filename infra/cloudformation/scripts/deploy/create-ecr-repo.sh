#!/bin/bash
set -euo pipefail

# Usage:
#   ./create-ecr-repo.sh <repository-name> [region] [apply-lifecycle=true|false]
# Example:
#   ./create-ecr-repo.sh my-service us-east-2 true
#
# Requirements:
# - AWS CLI v2 authenticated (aws configure or env credentials)
# - Docker login is separate (see tips at the end)

REPO_NAME="${1:-}"
REGION="${2:-${AWS_REGION:-${AWS_DEFAULT_REGION:-}}}"
APPLY_LIFECYCLE="${3:-false}"

# Validate required args
if [[ -z "$REPO_NAME" ]]; then
  echo "ERROR: inform <repository-name>."
  echo "Use: $0 <repository-name> [region] [apply-lifecycle=true|false]"
  exit 1
fi

if [[ -z "$REGION" ]]; then
  echo "ERROR: region not set."
  exit 1
fi

# Check if repository already exists (idempotent behavior)
echo "-> Verifying if '$REPO_NAME' exists in $REGION ..."
if aws ecr describe-repositories \
      --repository-names "$REPO_NAME" \
      --region "$REGION" >/dev/null 2>&1; then
  echo "✅ Repo already exists."
else
  # Create repository with secure defaults
  # - scanOnPush enabled for vulnerability scanning
  # - tag immutability to prevent overwriting existing tags
  CREATE_ARGS=(
    --repository-name "$REPO_NAME"
    --region "$REGION"
    --image-scanning-configuration scanOnPush=true
    --image-tag-mutability IMMUTABLE
  )

  # Optional: enable KMS encryption if KMS_KEY_ID is provided (otherwise AES256)
  if [[ -n "${KMS_KEY_ID:-}" ]]; then
    CREATE_ARGS+=( --encryption-configuration "encryptionType=KMS,kmsKey=$KMS_KEY_ID" )
  fi

  echo "-> Creating repo '$REPO_NAME' ..."
  aws ecr create-repository "${CREATE_ARGS[@]}" >/dev/null
  echo "✅ Repo created."
fi

# Get and print repository URI (useful for docker tag/push)
REPO_URI="$(aws ecr describe-repositories \
  --repository-names "$REPO_NAME" \
  --region "$REGION" \
  --query 'repositories[0].repositoryUri' \
  --output text)"

echo "Repository URI: $REPO_URI"

# Optionally apply a lifecycle policy:
# - Remove untagged images older than 14 days
# - Keep only the last 10 tagged images
if [[ "$APPLY_LIFECYCLE" == "true" ]]; then
  echo "-> Applying lifecycle policy (keep the 10 most recent tags and remove images without tags after 14 days) ..."
  read -r -d '' LIFECYCLE_JSON <<'JSON'
{
  "rules": [
    {
      "rulePriority": 1,
      "description": "Remove untagged images after 14 days",
      "selection": {
        "tagStatus": "untagged",
        "countType": "sinceImagePushed",
        "countUnit": "days",
        "countNumber": 14
      },
      "action": { "type": "expire" }
    },
    {
      "rulePriority": 2,
      "description": "Keep last 10 tagged images",
      "selection": {
        "tagStatus": "tagged",
        "tagPrefixList": [""],
        "countType": "imageCountMoreThan",
        "countNumber": 10
      },
      "action": { "type": "expire" }
    }
  ]
}
JSON

  aws ecr put-lifecycle-policy \
    --repository-name "$REPO_NAME" \
    --lifecycle-policy-text "$LIFECYCLE_JSON" \
    --region "$REGION" >/dev/null
  echo "✅ Lifecycle policy applied."
fi

echo "Done."

# ----- Tips -----
# To push images:
#   aws ecr get-login-password --region "$REGION" | \
#     docker login --username AWS --password-stdin "$(cut -d/ -f1 <<<"$REPO_URI")"
#
#   docker build -t "$REPO_NAME:tag" .
#   docker tag "$REPO_NAME:tag" "$REPO_URI:tag"
#   docker push "$REPO_URI:tag"
