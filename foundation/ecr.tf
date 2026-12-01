module "ecr" {
  source = "github.com/fiap-hackathon-dclt/terraform-aws-modules//ecr?ref=v1.0.0"

  namespace        = var.project
  repository_names = var.services

  image_tag_mutability = "IMMUTABLE"
  scan_on_push         = true

  untagged_image_expiration_days = 7
  max_tagged_images              = 30
}
