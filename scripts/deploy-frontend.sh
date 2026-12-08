#!/usr/bin/env bash
# Builds the React app and uploads it to Amplify Hosting (manual deployment).
# Run from anywhere after `terraform apply`. Needs the AWS CLI, Node, npm, zip, curl.
set -euo pipefail
cd "$(dirname "$0")/.."

TF="terraform -chdir=infra"
APP_ID=$($TF output -raw amplify_app_id)
BRANCH=$($TF output -raw amplify_branch)

# Vite bakes these values in at build time; they are IDs and URLs, not secrets
$TF output -raw frontend_env > frontend/.env

(
  cd frontend
  npm ci
  # Export the Terraform values so Vite gives them priority over local env files.
  set -a
  source ./.env
  set +a
  npm run build
)
rm -f frontend-dist.zip
(cd frontend/dist && zip -qr ../../frontend-dist.zip .)

read -r JOB_ID ZIP_URL < <(aws amplify create-deployment --app-id "$APP_ID" --branch-name "$BRANCH" \
  --query '[jobId,zipUploadUrl]' --output text)

curl -fsS -H "Content-Type: application/zip" --upload-file frontend-dist.zip "$ZIP_URL"
aws amplify start-deployment --app-id "$APP_ID" --branch-name "$BRANCH" --job-id "$JOB_ID" >/dev/null

rm -f frontend-dist.zip
echo "Deploying. When it finishes the app is at: $($TF output -raw frontend_url)"
