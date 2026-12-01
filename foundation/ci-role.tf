data "aws_caller_identity" "current" {}

# Provider OIDC compartilhado da conta: lido, nunca gerenciado aqui.
data "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"
}

locals {
  ci_role_name = "${var.project}-ci-microservices"

  # Criado depois, na stage infra (ADR 0019); o nome é previsível.
  reports_bucket = "${var.project}-scan-reports-${data.aws_caller_identity.current.account_id}"
}

data "aws_iam_policy_document" "ci_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [data.aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    # Só o push na main publica imagem e envia relatório. A sub traz os IDs (desafio 0012).
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["${var.microservices_oidc_sub_prefix}:ref:refs/heads/main"]
    }
  }
}

data "aws_iam_policy_document" "ci" {
  statement {
    sid       = "LoginNoRegistry"
    effect    = "Allow"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid    = "PushNosRepositorios"
    effect = "Allow"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:InitiateLayerUpload",
      "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload",
      "ecr:PutImage",
      "ecr:BatchGetImage",
      "ecr:GetDownloadUrlForLayer",
      "ecr:DescribeImages",
      "ecr:DescribeRepositories",
    ]
    resources = values(module.ecr.repository_arns)
  }

  statement {
    sid       = "RelatoriosDeScan"
    effect    = "Allow"
    actions   = ["s3:PutObject"]
    resources = ["arn:aws:s3:::${local.reports_bucket}/${var.microservices_repo}/*"]
  }
}

resource "aws_iam_role" "ci" {
  name               = local.ci_role_name
  description        = "OIDC role for ${var.microservices_repo} CI: ECR push and scan reports"
  assume_role_policy = data.aws_iam_policy_document.ci_assume.json
}

resource "aws_iam_role_policy" "ci" {
  name   = "ecr-push-e-relatorios"
  role   = aws_iam_role.ci.id
  policy = data.aws_iam_policy_document.ci.json
}
