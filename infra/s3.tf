# Recipe documents: users/<sub>/recipes/<recipeId>.json
# Private bucket. The browser never touches S3; only the Lambdas do, through IAM roles.

resource "aws_s3_bucket" "recipes" {
  bucket        = "${local.name}-recipes-${data.aws_caller_identity.current.account_id}"
  force_destroy = true # dev: let terraform destroy empty it
}

resource "aws_s3_bucket_public_access_block" "recipes" {
  bucket                  = aws_s3_bucket.recipes.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "recipes" {
  bucket = aws_s3_bucket.recipes.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}
