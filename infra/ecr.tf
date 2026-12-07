# The image repository for the backend Lambdas. Create it first with
# `terraform apply -target=aws_ecr_repository.backend`, push an image, then apply everything
# else (Lambda container functions need an image to exist before they can be created).

resource "aws_ecr_repository" "backend" {
  name                 = local.name
  image_tag_mutability = "MUTABLE"
  force_delete         = true # dev: so terraform destroy works

  image_scanning_configuration {
    scan_on_push = true
  }
}
