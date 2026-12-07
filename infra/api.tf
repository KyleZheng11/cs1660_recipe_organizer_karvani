# @note: the API. REST API with a Cognito user pool authorizer (week 9).
#
#   GET /health                      -> no authorizer
#   everything else                  -> must carry a valid Cognito ID token, else 401
#
# API Gateway verifies the token before any Lambda runs; the Lambda only reads the
# `sub` claim from the event. Every method is a Lambda proxy integration.

locals {
  # method + path => which function handles it, and whether it needs a token
  methods = {
    "GET /health"                   = { http_method = "GET", resource = "health", auth = false, target = "recipes-api" }
    "POST /recipes"                 = { http_method = "POST", resource = "recipes", auth = true, target = "recipes-api" }
    "GET /recipes"                  = { http_method = "GET", resource = "recipes", auth = true, target = "recipes-api" }
    "GET /recipes/{id}"             = { http_method = "GET", resource = "recipe", auth = true, target = "recipes-api" }
    "DELETE /recipes/{id}"          = { http_method = "DELETE", resource = "recipe", auth = true, target = "recipes-api" }
    "POST /recipes/{id}/categorize" = { http_method = "POST", resource = "categorize", auth = true, target = "recipes-api" }
    "POST /recipes/{id}/assistant"  = { http_method = "POST", resource = "assistant", auth = true, target = "assistant" }
  }
  api_targets = toset([for m in values(local.methods) : m.target])

  # resources that browsers send a CORS preflight (OPTIONS) request to
  cors_resources = toset(["recipes", "recipe", "categorize", "assistant"])

  resource_ids = {
    health     = aws_api_gateway_resource.health.id
    recipes    = aws_api_gateway_resource.recipes.id
    recipe     = aws_api_gateway_resource.recipe.id
    categorize = aws_api_gateway_resource.categorize.id
    assistant  = aws_api_gateway_resource.assistant.id
  }

}

resource "aws_api_gateway_rest_api" "this" {
  name        = local.name
  description = "RecipeBox API"

  endpoint_configuration {
    types = ["REGIONAL"]
  }
}

# ------------------------------------------------------------------- paths
resource "aws_api_gateway_resource" "health" {
  rest_api_id = aws_api_gateway_rest_api.this.id
  parent_id   = aws_api_gateway_rest_api.this.root_resource_id
  path_part   = "health"
}

resource "aws_api_gateway_resource" "recipes" {
  rest_api_id = aws_api_gateway_rest_api.this.id
  parent_id   = aws_api_gateway_rest_api.this.root_resource_id
  path_part   = "recipes"
}

resource "aws_api_gateway_resource" "recipe" {
  rest_api_id = aws_api_gateway_rest_api.this.id
  parent_id   = aws_api_gateway_resource.recipes.id
  path_part   = "{id}"
}

resource "aws_api_gateway_resource" "categorize" {
  rest_api_id = aws_api_gateway_rest_api.this.id
  parent_id   = aws_api_gateway_resource.recipe.id
  path_part   = "categorize"
}

resource "aws_api_gateway_resource" "assistant" {
  rest_api_id = aws_api_gateway_rest_api.this.id
  parent_id   = aws_api_gateway_resource.recipe.id
  path_part   = "assistant"
}

# ------------------------------------------------------------- authorizer
resource "aws_api_gateway_authorizer" "cognito" {
  name            = "cognito"
  rest_api_id     = aws_api_gateway_rest_api.this.id
  type            = "COGNITO_USER_POOLS"
  provider_arns   = [aws_cognito_user_pool.this.arn]
  identity_source = "method.request.header.Authorization"
}

# --------------------------------------------------------------- methods
resource "aws_api_gateway_method" "route" {
  for_each = local.methods

  rest_api_id   = aws_api_gateway_rest_api.this.id
  resource_id   = local.resource_ids[each.value.resource]
  http_method   = each.value.http_method
  authorization = each.value.auth ? "COGNITO_USER_POOLS" : "NONE"
  authorizer_id = each.value.auth ? aws_api_gateway_authorizer.cognito.id : null
}

# Lambda proxy: API Gateway passes the whole request to the function and returns what it returns.
# integration_http_method is always POST (it is how API Gateway invokes Lambda).
resource "aws_api_gateway_integration" "route" {
  for_each = local.methods

  rest_api_id             = aws_api_gateway_rest_api.this.id
  resource_id             = local.resource_ids[each.value.resource]
  http_method             = aws_api_gateway_method.route[each.key].http_method
  type                    = "AWS_PROXY"
  integration_http_method = "POST"
  uri                     = aws_lambda_function.fn[each.value.target].invoke_arn
}

# Resource-based policy on each function: API Gateway may invoke it.
resource "aws_lambda_permission" "apigw" {
  for_each = local.api_targets

  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.fn[each.key].function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.this.execution_arn}/*/*"
}

# ------------------------------------------------------------------ CORS
# The frontend is served from a different origin, so browsers first send an OPTIONS
# "preflight" request without a token. A mock integration answers it directly.
resource "aws_api_gateway_method" "options" {
  for_each = local.cors_resources

  rest_api_id   = aws_api_gateway_rest_api.this.id
  resource_id   = local.resource_ids[each.key]
  http_method   = "OPTIONS"
  authorization = "NONE"
}

resource "aws_api_gateway_integration" "options" {
  for_each = local.cors_resources

  rest_api_id = aws_api_gateway_rest_api.this.id
  resource_id = local.resource_ids[each.key]
  http_method = aws_api_gateway_method.options[each.key].http_method
  type        = "MOCK"

  request_templates = {
    "application/json" = jsonencode({ statusCode = 200 })
  }
}

resource "aws_api_gateway_method_response" "options" {
  for_each = local.cors_resources

  rest_api_id = aws_api_gateway_rest_api.this.id
  resource_id = local.resource_ids[each.key]
  http_method = aws_api_gateway_method.options[each.key].http_method
  status_code = "200"

  response_parameters = {
    "method.response.header.Access-Control-Allow-Origin"  = true
    "method.response.header.Access-Control-Allow-Headers" = true
    "method.response.header.Access-Control-Allow-Methods" = true
  }
}

resource "aws_api_gateway_integration_response" "options" {
  for_each = local.cors_resources

  rest_api_id = aws_api_gateway_rest_api.this.id
  resource_id = local.resource_ids[each.key]
  http_method = aws_api_gateway_method.options[each.key].http_method
  status_code = aws_api_gateway_method_response.options[each.key].status_code

  response_parameters = {
    "method.response.header.Access-Control-Allow-Origin"  = "'*'"
    "method.response.header.Access-Control-Allow-Headers" = "'authorization,content-type'"
    "method.response.header.Access-Control-Allow-Methods" = "'GET,POST,DELETE,OPTIONS'"
  }

  depends_on = [aws_api_gateway_integration.options]
}

# Errors that API Gateway itself creates (a 401 for a missing token, throttling 429s) bypass
# the Lambda, so they need the CORS header too or the browser hides the real status code.
resource "aws_api_gateway_gateway_response" "default_4xx" {
  rest_api_id   = aws_api_gateway_rest_api.this.id
  response_type = "DEFAULT_4XX"

  response_parameters = {
    "gatewayresponse.header.Access-Control-Allow-Origin"  = "'*'"
    "gatewayresponse.header.Access-Control-Allow-Headers" = "'authorization,content-type'"
  }
}

resource "aws_api_gateway_gateway_response" "default_5xx" {
  rest_api_id   = aws_api_gateway_rest_api.this.id
  response_type = "DEFAULT_5XX"

  response_parameters = {
    "gatewayresponse.header.Access-Control-Allow-Origin"  = "'*'"
    "gatewayresponse.header.Access-Control-Allow-Headers" = "'authorization,content-type'"
  }
}

# ------------------------------------------------------- deployment + stage
resource "aws_api_gateway_deployment" "this" {
  rest_api_id = aws_api_gateway_rest_api.this.id

  # a new deployment whenever the API definition changes
  triggers = {
    redeployment = sha1(jsonencode([
      local.methods,
      local.cors_resources,
      [for r in [aws_api_gateway_resource.health, aws_api_gateway_resource.recipes, aws_api_gateway_resource.recipe, aws_api_gateway_resource.categorize, aws_api_gateway_resource.assistant] : r.id],
      aws_api_gateway_authorizer.cognito.id,
      [for i in aws_api_gateway_integration.route : i.uri],
      aws_api_gateway_gateway_response.default_4xx.response_parameters,
      aws_api_gateway_gateway_response.default_5xx.response_parameters,
    ]))
  }

  lifecycle {
    create_before_destroy = true
  }

  depends_on = [
    aws_api_gateway_integration.route,
    aws_api_gateway_integration_response.options,
    aws_api_gateway_gateway_response.default_4xx,
    aws_api_gateway_gateway_response.default_5xx,
  ]
}

resource "aws_api_gateway_stage" "v1" {
  rest_api_id   = aws_api_gateway_rest_api.this.id
  deployment_id = aws_api_gateway_deployment.this.id
  stage_name    = "v1"
}

# protects the Bedrock bill from loops and floods
resource "aws_api_gateway_method_settings" "all" {
  rest_api_id = aws_api_gateway_rest_api.this.id
  stage_name  = aws_api_gateway_stage.v1.stage_name
  method_path = "*/*"

  settings {
    throttling_burst_limit = 20
    throttling_rate_limit  = 10
  }
}
