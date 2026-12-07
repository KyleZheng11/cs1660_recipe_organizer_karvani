# recipes-api publishes "RecipeSaved"; this rule hands it to the categorizer (week 11).
# Custom bus instead of the default one, so only our own events flow through it.

resource "aws_cloudwatch_event_bus" "recipes" {
  name = local.name
}

resource "aws_cloudwatch_event_rule" "recipe_saved" {
  name           = "${local.name}-recipe-saved"
  description    = "A recipe was saved or needs re-categorizing"
  event_bus_name = aws_cloudwatch_event_bus.recipes.name

  event_pattern = jsonencode({
    source        = ["recipebox.recipes-api"]
    "detail-type" = ["RecipeSaved"]
  })
}

resource "aws_cloudwatch_event_target" "categorizer" {
  rule           = aws_cloudwatch_event_rule.recipe_saved.name
  event_bus_name = aws_cloudwatch_event_bus.recipes.name
  arn            = aws_lambda_function.fn["categorizer"].arn

  retry_policy {
    maximum_retry_attempts       = 2
    maximum_event_age_in_seconds = 3600
  }
}

# Resource-based policy on the function: EventBridge may invoke it.
resource "aws_lambda_permission" "events_invoke_categorizer" {
  statement_id  = "AllowEventBridgeInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.fn["categorizer"].function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.recipe_saved.arn
}
