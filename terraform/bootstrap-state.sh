#!/usr/bin/env bash
set -euo pipefail

bucket="${1:?Usage: bash terraform/bootstrap-state.sh <new-bucket-name>}"
region="us-east-1"

aws s3api create-bucket --bucket "$bucket" --region "$region"

aws s3api put-public-access-block --bucket "$bucket" --region "$region" \
  --public-access-block-configuration \
  'BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true'

aws s3api put-bucket-versioning --bucket "$bucket" --region "$region" \
  --versioning-configuration Status=Enabled
