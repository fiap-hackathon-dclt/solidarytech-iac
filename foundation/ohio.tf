# O que fica sempre pronto em Ohio, para o ambiente subir lá sem depender da Virgínia (ADR 0124).

# State de Ohio: bucket e chave próprios, na região dele.
resource "aws_kms_key" "state_ohio" {
  provider = aws.ohio

  description             = "Terraform state - SolidaryTech"
  enable_key_rotation     = true
  deletion_window_in_days = 30

  # Sem esta chave, o state de Ohio fica ilegível.
  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_kms_alias" "state_ohio" {
  provider = aws.ohio

  name          = "alias/${var.project}-iac-tfstate"
  target_key_id = aws_kms_key.state_ohio.key_id
}

module "s3_state_ohio" {
  source    = "github.com/fiap-hackathon-dclt/terraform-aws-modules//s3?ref=v1.3.0"
  providers = { aws = aws.ohio }

  # Nome de bucket é único no mundo: não dá para repetir o da Virgínia.
  bucket_name = "${var.project}-iac-tfstate-ohio-${data.aws_caller_identity.current.account_id}"
  kms_key_arn = aws_kms_key.state_ohio.arn

  versioning_enabled                 = true
  noncurrent_version_expiration_days = 90
}

# A IA não roda em Ohio (ADR 0123).
locals {
  dr_services = [for s in var.services : s if s != "aiops-service"]
}

# Criados antes da cópia: a AWS não replica imutabilidade nem limpeza de imagens.
module "ecr_ohio" {
  source    = "github.com/fiap-hackathon-dclt/terraform-aws-modules//ecr?ref=v1.0.0"
  providers = { aws = aws.ohio }

  namespace        = var.project
  repository_names = local.dr_services

  image_tag_mutability = "IMMUTABLE"
  scan_on_push         = true

  untagged_image_expiration_days = 7
  max_tagged_images              = 30
}

# Uma configuração só por conta e região: outro projeto que replicar o ECR entra aqui.
resource "aws_ecr_replication_configuration" "ohio" {
  replication_configuration {
    rule {
      destination {
        region      = var.dr_region
        registry_id = data.aws_caller_identity.current.account_id
      }

      dynamic "repository_filter" {
        for_each = local.dr_services
        content {
          filter      = "${var.project}/${repository_filter.value}"
          filter_type = "PREFIX_MATCH"
        }
      }
    }
  }

  depends_on = [module.ecr_ohio]
}

# Sem o do Grafana, que não roda em Ohio. O registro de validação da Virgínia vale para qualquer região.
resource "aws_acm_certificate" "host_ohio" {
  provider = aws.ohio
  for_each = setsubtract(var.hosts, ["grafana"])

  domain_name       = "${each.key}.${var.domain}"
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_ec2_managed_prefix_list" "allowlist_ohio" {
  provider = aws.ohio

  name           = "${var.project}-allowlist"
  address_family = "IPv4"
  max_entries    = 20

  # Os IPs entram pelo script; o Terraform não remove o que ele acrescentou.
  lifecycle {
    ignore_changes = [entry]
  }
}
