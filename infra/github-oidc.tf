# Keyless AWS access for GitHub Actions (week-08/github-oidc, same pattern as assignment 3).
# The workflow assumes this role with an OIDC token; no access keys are stored in GitHub.

locals {
  github_owner    = "KyleZheng11"
  github_owner_id = "108999604"
}

# An AWS account can have only one GitHub OIDC provider: look up the existing one by default.
resource "aws_iam_openid_connect_provider" "github" {
  count          = var.create_oidc_provider ? 1 : 0
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

data "aws_iam_openid_connect_provider" "github" {
  count = var.create_oidc_provider ? 0 : 1
  url   = "https://token.actions.githubusercontent.com"
}

locals { # use the existing OIDC or create a new one 
  provider_arn = var.create_oidc_provider ? aws_iam_openid_connect_provider.github[0].arn : data.aws_iam_openid_connect_provider.github[0].arn
  function_arns = [
    for fn in ["recipes-api", "categorizer", "assistant"] :
    "arn:aws:lambda:${var.region}:${data.aws_caller_identity.current.account_id}:function:${local.name}-${fn}"
  ]
}

# Trust policy: only workflow runs on the main branch of THIS repo can assume the role.
data "aws_iam_policy_document" "github_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.provider_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${local.github_owner}@${local.github_owner_id}/${var.github_repo}@${var.github_repo_id}:ref:refs/heads/main"]
    }
  }
}

resource "aws_iam_role" "github" {
  name               = "${local.name}-github-actions"
  assume_role_policy = data.aws_iam_policy_document.github_trust.json
}

data "aws_iam_policy_document" "github_permissions" {
  # Logging in to ECR is not tied to a specific repo, so it must use "*".
  statement {
    sid       = "EcrLogin"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid = "PushAndPullBackendImage"
    actions = [
      "ecr:BatchCheckLayerAvailability", "ecr:InitiateLayerUpload", "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload", "ecr:PutImage", "ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer",
    ]
    resources = [aws_ecr_repository.backend.arn]
  }

  # everytime there's a push, there's a new image, automate workflow to update the image the lambdas' use 
  statement {
    sid       = "UpdateBackendFunctions"
    actions   = ["lambda:GetFunction", "lambda:UpdateFunctionCode"]
    resources = local.function_arns
  }
}

resource "aws_iam_role_policy" "github" {
  name   = "ci"
  role   = aws_iam_role.github.id
  policy = data.aws_iam_policy_document.github_permissions.json
}
