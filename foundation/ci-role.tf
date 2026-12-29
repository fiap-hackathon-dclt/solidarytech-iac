data "aws_caller_identity" "current" {}

# Provider OIDC compartilhado da conta: lido, nunca gerenciado aqui.
data "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"
}

locals {
  ci_role_name = "${var.project}-ci-microservices"

  # Criado depois, na stage infra (ADR 0019); o nome é previsível.
  reports_bucket = "${var.project}-scan-reports-${data.aws_caller_identity.current.account_id}"

  # Gerado pelo bootstrap (ADR 0035).
  deploy_key_parameter_arn = "arn:aws:ssm:${var.region}:${data.aws_caller_identity.current.account_id}:parameter${var.gitops_deploy_key_parameter}"
}

# Chave do state, criada pelo bootstrap; também cifra os parâmetros dele no SSM.
data "aws_kms_alias" "state" {
  name = "alias/${var.project}-iac-tfstate"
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

    # O nome do bucket fica livre depois do destroy: só vale se ele for desta conta.
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }

  statement {
    sid       = "DeployKeyDoGitops"
    effect    = "Allow"
    actions   = ["ssm:GetParameter"]
    resources = [local.deploy_key_parameter_arn]
  }

  # Pela condição, a chave do state decifra só este parâmetro.
  statement {
    sid       = "DecifrarSoADeployKey"
    effect    = "Allow"
    actions   = ["kms:Decrypt"]
    resources = [data.aws_kms_alias.state.target_key_arn]

    condition {
      test     = "StringEquals"
      variable = "kms:EncryptionContext:PARAMETER_ARN"
      values   = [local.deploy_key_parameter_arn]
    }
  }
}

resource "aws_iam_role" "ci" {
  name               = local.ci_role_name
  description        = "OIDC role for ${var.microservices_repo} CI and CD: ECR push, scan reports and GitOps deploy key"
  assume_role_policy = data.aws_iam_policy_document.ci_assume.json
}

resource "aws_iam_role_policy" "ci" {
  name   = "ci-e-cd"
  role   = aws_iam_role.ci.id
  policy = data.aws_iam_policy_document.ci.json
}
