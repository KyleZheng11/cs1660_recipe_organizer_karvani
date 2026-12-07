output "api_url" {
  description = "Base URL of the API (includes the /v1 stage)"
  value       = aws_api_gateway_stage.v1.invoke_url
}

output "frontend_url" {
  description = "Where the deployed frontend is served (after scripts/deploy-frontend.sh)"
  value       = "https://${aws_amplify_branch.main.branch_name}.${aws_amplify_app.web.default_domain}"
}

output "frontend_env" {
  description = "Written to frontend/.env by scripts/deploy-frontend.sh"
  value       = <<-EOT
    VITE_COGNITO_USER_POOL_ID=${aws_cognito_user_pool.this.id}
    VITE_COGNITO_CLIENT_ID=${aws_cognito_user_pool_client.web.id}
    VITE_RECIPE_API_URL=${aws_api_gateway_stage.v1.invoke_url}
  EOT
}

output "user_pool_id" {
  value = aws_cognito_user_pool.this.id
}

output "user_pool_client_id" {
  value = aws_cognito_user_pool_client.web.id
}

output "amplify_app_id" {
  value = aws_amplify_app.web.id
}

output "amplify_branch" {
  value = aws_amplify_branch.main.branch_name
}

output "ecr_repository_url" {
  description = "Set as the ECR_REPOSITORY GitHub variable"
  value       = aws_ecr_repository.backend.repository_url
}

output "ci_role_arn" {
  description = "Set as the AWS_ROLE_ARN GitHub variable"
  value       = aws_iam_role.github.arn
}

output "name_prefix" {
  description = "Set as the NAME_PREFIX GitHub variable"
  value       = local.name
}

output "recipes_bucket" {
  value = aws_s3_bucket.recipes.bucket
}

output "table_name" {
  value = aws_dynamodb_table.recipes.name
}

output "lambda_function_names" {
  value = { for key, fn in aws_lambda_function.fn : key => fn.function_name }
}

output "log_groups" {
  description = "Lambda log groups"
  value       = { for key, group in aws_cloudwatch_log_group.fn : key => group.name }
}

output "dashboard_name" {
  value = aws_cloudwatch_dashboard.main.dashboard_name
}
