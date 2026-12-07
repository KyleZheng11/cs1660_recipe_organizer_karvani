variable "region" {
  type    = string
  default = "us-east-1"
}

variable "pitt_id" {
  description = "Your Pitt username (lowercase letters + digits, e.g. dpm79). Used in resource names and tags."
  type        = string

  validation {
    condition     = can(regex("^[a-z]{2,4}[0-9]{1,4}$", var.pitt_id))
    error_message = "pitt_id must be lowercase letters followed by digits (e.g. abc123)."
  }
}

variable "image_tag" {
  description = "Tag of an image already in ECR (the commit SHA that CI or you pushed)"
  type        = string
}

variable "architecture" {
  description = "x86_64 or arm64. Must match the machine that built the image. CI builds x86_64."
  type        = string
  default     = "x86_64"

  validation {
    condition     = contains(["x86_64", "arm64"], var.architecture)
    error_message = "architecture must be x86_64 or arm64."
  }
}

variable "bedrock_model_id" {
  description = "The Bedrock model you confirmed works, e.g. us.amazon.nova-lite-v1:0"
  type        = string
  default     = "us.amazon.nova-2-lite-v1:0"
}

variable "bedrock_resource_arns" {
  description = "Exact ARNs the Lambdas may invoke (inference profile and/or foundation model)"
  type        = list(string)

  default = [
    "arn:aws:bedrock:us-east-1:654655255354:inference-profile/us.amazon.nova-2-lite-v1:0",
    "arn:aws:bedrock:us-east-1::foundation-model/amazon.nova-2-lite-v1:0",
    "arn:aws:bedrock:us-east-2::foundation-model/amazon.nova-2-lite-v1:0",
    "arn:aws:bedrock:us-west-2::foundation-model/amazon.nova-2-lite-v1:0"
  ]
}

variable "daily_assistant_cap" {
  description = "Assistant messages allowed per user per day. Above this the API returns 429."
  type        = number
  default     = 30
}

variable "github_repo" {
  description = "Name of your GitHub repo inside the pitt-itcc org (no owner prefix)"
  type        = string
  default     = "cs1660_recipe_organizer_karvani"
}

variable "github_repo_id" {
  description = "Numeric GitHub repo ID: gh api repos/pitt-itcc/<repo> --jq '.id'"
  type        = string
  default     = "1444533283"
}

variable "create_oidc_provider" {
  description = "Leave false: the course AWS account already has a GitHub OIDC provider"
  type        = bool
  default     = false
}

variable "alarm_email" {
  description = "Optional email for CloudWatch alarm notifications (AWS sends a confirmation link)"
  type        = string
  default     = ""
}

variable "daily_assistant_token_alarm" {
  description = "Alarm when the assistant uses more input tokens than this in a day"
  type        = number
  default     = 200000
}
