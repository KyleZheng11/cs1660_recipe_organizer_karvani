# ------------------------------------------------------------------ IAM
# One execution role per function, each scoped to exactly what it does (week 7 and 11).
# We write the log permissions ourselves, scoped to each function's own log group,
# instead of attaching AWSLambdaBasicExecutionRole (which allows logs on "*").

data "aws_iam_policy_document" "lambda_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "fn" {
  for_each           = local.functions
  name               = "${local.name}-${each.key}-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

data "aws_iam_policy_document" "logs" {
  for_each = local.functions

  statement {
    sid       = "WriteOwnLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.fn[each.key].arn}:*"]
  }
}

resource "aws_iam_role_policy" "logs" {
  for_each = local.functions
  name     = "logs"
  role     = aws_iam_role.fn[each.key].id
  policy   = data.aws_iam_policy_document.logs[each.key].json
}

data "aws_iam_policy_document" "recipes_api" {
  statement {
    sid       = "ReadWriteOwnTableAndIndexes"
    actions   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem", "dynamodb:DeleteItem", "dynamodb:Query"]
    resources = concat([local.table_arn], local.index_arns)
  }

  statement {
    sid       = "ReadWriteRecipeDocuments"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = [local.recipe_objects_arn]
  }

  statement {
    sid       = "PublishRecipeSaved"
    actions   = ["events:PutEvents"]
    resources = [aws_cloudwatch_event_bus.recipes.arn]
  }
}

data "aws_iam_policy_document" "categorizer" {
  statement {
    sid       = "InvokeChosenModel"
    actions   = ["bedrock:InvokeModel"]
    resources = var.bedrock_resource_arns
  }

  statement {
    sid       = "ReadWriteRecipeDocuments"
    actions   = ["s3:GetObject", "s3:PutObject"]
    resources = [local.recipe_objects_arn]
  }

  statement {
    sid       = "UpdateRecipeIndex"
    actions   = ["dynamodb:GetItem", "dynamodb:UpdateItem"]
    resources = [local.table_arn]
  }
}

data "aws_iam_policy_document" "assistant" {
  statement {
    sid       = "InvokeChosenModel"
    actions   = ["bedrock:InvokeModel"]
    resources = var.bedrock_resource_arns
  }

  statement {
    sid       = "ReadRecipeDocuments"
    actions   = ["s3:GetObject"]
    resources = [local.recipe_objects_arn]
  }

  statement {
    sid       = "CheckRecipeAndCountMessages"
    actions   = ["dynamodb:GetItem", "dynamodb:UpdateItem"]
    resources = [local.table_arn]
  }
}

resource "aws_iam_role_policy" "recipes_api" {
  name   = "recipes-api"
  role   = aws_iam_role.fn["recipes-api"].id
  policy = data.aws_iam_policy_document.recipes_api.json
}

resource "aws_iam_role_policy" "categorizer" {
  name   = "categorizer"
  role   = aws_iam_role.fn["categorizer"].id
  policy = data.aws_iam_policy_document.categorizer.json
}

resource "aws_iam_role_policy" "assistant" {
  name   = "assistant"
  role   = aws_iam_role.fn["assistant"].id
  policy = data.aws_iam_policy_document.assistant.json
}

# ------------------------------------------------------------------ functions

# create the log groups ourselves so they get a retention period instead of "never expire"
resource "aws_cloudwatch_log_group" "fn" {
  for_each          = local.functions
  name              = "/aws/lambda/${local.name}-${each.key}"
  retention_in_days = 7
}

resource "aws_lambda_function" "fn" {
  for_each      = local.functions
  function_name = "${local.name}-${each.key}"
  role          = aws_iam_role.fn[each.key].arn
  package_type  = "Image"
  image_uri     = local.image_uri
  architectures = [var.architecture] # must match the architecture the image was built for
  memory_size   = 512
  timeout       = each.value.timeout

  # No runtime or handler here: the image's base layer is the runtime, and each
  # function picks its handler by overriding CMD (week 11).
  image_config {
    command = [each.value.handler]
  }

  environment {
    variables = {
      TABLE_NAME          = aws_dynamodb_table.recipes.name
      BUCKET_NAME         = aws_s3_bucket.recipes.bucket
      EVENT_BUS_NAME      = aws_cloudwatch_event_bus.recipes.name
      BEDROCK_MODEL_ID    = var.bedrock_model_id
      DAILY_ASSISTANT_CAP = tostring(var.daily_assistant_cap)
    }
  }

  depends_on = [
    aws_cloudwatch_log_group.fn,
    aws_iam_role_policy.logs,
  ]

  # GitHub Actions updates the code with update-function-code, so Terraform must not undo it
  lifecycle {
    ignore_changes = [image_uri]
  }
}
