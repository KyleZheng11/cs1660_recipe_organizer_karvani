# Amplify Hosting for the React app. This is a manual-deployment app (no Git connection,
# so no GitHub token to manage): scripts/deploy-frontend.sh builds the app and uploads it.

resource "aws_amplify_app" "web" {
  name     = local.name
  platform = "WEB"
}

resource "aws_amplify_branch" "main" {
  app_id      = aws_amplify_app.web.id
  branch_name = "main"
  stage       = "PRODUCTION"
}
