# RecipeBox infrastructure. One root module, one file per concern (like the course labs):
#
#   cognito.tf      users and login                 s3.tf          recipe documents
#   ecr.tf          container image repository     dynamodb.tf    recipe index
#   lambda.tf       3 Lambda functions + IAM        eventbridge.tf RecipeSaved event
#   api.tf          REST API + Cognito authorizer   amplify.tf      frontend hosting
#   monitoring.tf   alarms, dashboard, SNS          github-oidc.tf CI role for GitHub Actions
#
#   Browser --> API Gateway (Cognito authorizer) --> recipes-api Lambda --> S3 + DynamoDB
#                                                \-> assistant Lambda   --> Bedrock
#   recipes-api --> EventBridge (RecipeSaved) --> categorizer Lambda --> Bedrock, DynamoDB, S3
#
# One image in ECR, three Lambdas: each overrides CMD via image_config.command (week 11).

data "aws_caller_identity" "current" {}

locals {
  name      = "recipebox-${var.pitt_id}"
  image_uri = "${aws_ecr_repository.backend.repository_url}:${var.image_tag}"

  functions = {
    "recipes-api" = { handler = "app.recipes_api.handler", timeout = 10 }
    "categorizer" = { handler = "app.categorizer.handler", timeout = 60 }
    "assistant"   = { handler = "app.assistant.handler", timeout = 25 } # API Gateway cuts off at 30s
  }

  # IAM resource ARNs used by more than one policy
  table_arn = aws_dynamodb_table.recipes.arn
  index_arns = [
    "${aws_dynamodb_table.recipes.arn}/index/by-cuisine",
    "${aws_dynamodb_table.recipes.arn}/index/by-difficulty",
    "${aws_dynamodb_table.recipes.arn}/index/by-time",
  ]
  recipe_objects_arn = "${aws_s3_bucket.recipes.arn}/users/*"
}
