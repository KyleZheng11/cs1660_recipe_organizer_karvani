# Users and login. SRP sign-in, no client secret (the app runs in a browser).

resource "aws_cognito_user_pool" "this" {
  name                     = "recipebox-dev"
  username_attributes      = ["email"]
  auto_verified_attributes = ["email"]

  username_configuration {
    case_sensitive = false
  }

  admin_create_user_config {
    allow_admin_create_user_only = false # allow self register
  }

  account_recovery_setting {
    recovery_mechanism {
      name     = "verified_email"
      priority = 1
    }
  }
  # Cognito uses its default password policy
}

# implemented custom authentication using SRP and React forms with Amplify

resource "aws_cognito_user_pool_client" "web" {
  name                          = "recipebox-dev-web"
  user_pool_id                  = aws_cognito_user_pool.this.id
  generate_secret               = false
  prevent_user_existence_errors = "ENABLED"
  enable_token_revocation       = true # invalidate tokens so they can no longer be used to obtain new access and ID tokens
  explicit_auth_flows = [
    "ALLOW_USER_SRP_AUTH",      
    "ALLOW_REFRESH_TOKEN_AUTH",
  ]
}
