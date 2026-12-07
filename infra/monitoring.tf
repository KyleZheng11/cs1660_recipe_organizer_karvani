# Alarms, a dashboard, and an SNS topic for notifications. The Lambdas publish custom
# metrics (namespace RecipeBox) as CloudWatch Embedded Metric Format log lines.

# ---------------------------------------------------------------- notifications
resource "aws_sns_topic" "alarms" {
  name = "${local.name}-alarms"
}

resource "aws_sns_topic_subscription" "email" {
  count     = var.alarm_email == "" ? 0 : 1
  topic_arn = aws_sns_topic.alarms.arn
  protocol  = "email"
  endpoint  = var.alarm_email
}

# ----------------------------------------------------------------------- alarms
resource "aws_cloudwatch_metric_alarm" "lambda_errors" {
  for_each = local.function_names

  alarm_name          = "${local.name}-${each.key}-errors"
  alarm_description   = "The ${each.key} Lambda returned an error"
  namespace           = "AWS/Lambda"
  metric_name         = "Errors"
  dimensions          = { FunctionName = each.value }
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alarms.arn]
}

resource "aws_cloudwatch_metric_alarm" "api_5xx" {
  alarm_name          = "${local.name}-api-5xx"
  alarm_description   = "API Gateway returned a 5xx response"
  namespace           = "AWS/ApiGateway"
  metric_name         = "5XXError"
  dimensions          = { ApiName = aws_api_gateway_rest_api.this.name, Stage = aws_api_gateway_stage.v1.stage_name }
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alarms.arn]
}

resource "aws_cloudwatch_metric_alarm" "events_failed" {
  alarm_name          = "${local.name}-eventbridge-failed-invocations"
  alarm_description   = "EventBridge could not deliver RecipeSaved to the categorizer"
  namespace           = "AWS/Events"
  metric_name         = "FailedInvocations"
  dimensions          = { RuleName = aws_cloudwatch_event_rule.recipe_saved.name }
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alarms.arn]
}

# Custom metric written by the categorizer Lambda
resource "aws_cloudwatch_metric_alarm" "categorization_failures" {
  alarm_name          = "${local.name}-categorization-failures"
  alarm_description   = "Bedrock categorization failed for a recipe (the recipe is marked FAILED)"
  namespace           = "RecipeBox"
  metric_name         = "CategorizationFailures"
  dimensions          = { Function = "categorizer" }
  statistic           = "Sum"
  period              = 900
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alarms.arn]
}

# Early warning for the Bedrock bill: tokens sent by the assistant in one day
resource "aws_cloudwatch_metric_alarm" "assistant_tokens" {
  alarm_name          = "${local.name}-assistant-daily-tokens"
  alarm_description   = "The assistant used a lot of Bedrock input tokens today"
  namespace           = "RecipeBox"
  metric_name         = "InputTokens"
  dimensions          = { Function = "assistant" }
  statistic           = "Sum"
  period              = 86400
  evaluation_periods  = 1
  threshold           = var.daily_assistant_token_alarm
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alarms.arn]
}

# -------------------------------------------------------------------- dashboard
locals {
  function_names = { for key, fn in aws_lambda_function.fn : key => fn.function_name }

  lambda_metrics = flatten([
    for key, fn in local.function_names : [
      ["AWS/Lambda", "Invocations", "FunctionName", fn, { label = "${key} invocations" }],
      ["AWS/Lambda", "Errors", "FunctionName", fn, { label = "${key} errors" }],
    ]
  ])
  duration_metrics = [
    for key, fn in local.function_names :
    ["AWS/Lambda", "Duration", "FunctionName", fn, { label = key, stat = "Average" }]
  ]
}

resource "aws_cloudwatch_dashboard" "main" {
  dashboard_name = local.name

  dashboard_body = jsonencode({
    widgets = [
      {
        type = "metric", x = 0, y = 0, width = 12, height = 6
        properties = {
          title  = "API requests and errors"
          region = var.region
          stat   = "Sum"
          period = 300
          metrics = [
            ["AWS/ApiGateway", "Count", "ApiName", aws_api_gateway_rest_api.this.name, "Stage", aws_api_gateway_stage.v1.stage_name, { label = "requests" }],
            ["AWS/ApiGateway", "4XXError", "ApiName", aws_api_gateway_rest_api.this.name, "Stage", aws_api_gateway_stage.v1.stage_name, { label = "4xx" }],
            ["AWS/ApiGateway", "5XXError", "ApiName", aws_api_gateway_rest_api.this.name, "Stage", aws_api_gateway_stage.v1.stage_name, { label = "5xx" }],
          ]
        }
      },
      {
        type = "metric", x = 12, y = 0, width = 12, height = 6
        properties = {
          title   = "Lambda invocations and errors"
          region  = var.region
          stat    = "Sum"
          period  = 300
          metrics = local.lambda_metrics
        }
      },
      {
        type = "metric", x = 0, y = 6, width = 12, height = 6
        properties = {
          title   = "Lambda duration (ms)"
          region  = var.region
          period  = 300
          metrics = local.duration_metrics
        }
      },
      {
        type = "metric", x = 12, y = 6, width = 12, height = 6
        properties = {
          title  = "Bedrock tokens"
          region = var.region
          stat   = "Sum"
          period = 3600
          metrics = [
            ["RecipeBox", "InputTokens", "Function", "categorizer", { label = "categorizer input" }],
            ["RecipeBox", "OutputTokens", "Function", "categorizer", { label = "categorizer output" }],
            ["RecipeBox", "InputTokens", "Function", "assistant", { label = "assistant input" }],
            ["RecipeBox", "OutputTokens", "Function", "assistant", { label = "assistant output" }],
          ]
        }
      },
      {
        type = "metric", x = 0, y = 12, width = 12, height = 6
        properties = {
          title  = "Categorization results"
          region = var.region
          stat   = "Sum"
          period = 300
          metrics = [
            ["RecipeBox", "CategorizationSuccesses", "Function", "categorizer", { label = "succeeded" }],
            ["RecipeBox", "CategorizationFailures", "Function", "categorizer", { label = "failed" }],
          ]
        }
      },
      {
        type = "metric", x = 12, y = 12, width = 12, height = 6
        properties = {
          title  = "EventBridge delivery"
          region = var.region
          stat   = "Sum"
          period = 300
          metrics = [
            ["AWS/Events", "TriggeredRules", "RuleName", aws_cloudwatch_event_rule.recipe_saved.name, { label = "triggered" }],
            ["AWS/Events", "FailedInvocations", "RuleName", aws_cloudwatch_event_rule.recipe_saved.name, { label = "failed" }],
          ]
        }
      },
    ]
  })
}
