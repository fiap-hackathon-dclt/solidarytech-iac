# Relatórios dos scanners (ADR 0019): a esteira grava, o S3 avisa a fila, o KEDA dispara o importador.
locals {
  # O nome é previsível: a role de CI da foundation já tem permissão nele.
  reports_bucket = "${var.project}-scan-reports-${local.account_id}"
}

data "aws_iam_policy_document" "reports_queue" {
  statement {
    sid       = "S3AvisaObjetoNovo"
    effect    = "Allow"
    actions   = ["sqs:SendMessage"]
    resources = ["arn:aws:sqs:${var.region}:${local.account_id}:${var.project}-scan-reports"]

    principals {
      type        = "Service"
      identifiers = ["s3.amazonaws.com"]
    }

    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = ["arn:aws:s3:::${local.reports_bucket}"]
    }
  }
}

module "sqs_reports" {
  source = "github.com/fiap-hackathon-dclt/terraform-aws-modules//sqs?ref=v1.3.0"

  name   = "${var.project}-scan-reports"
  policy = data.aws_iam_policy_document.reports_queue.json

  # Maior que o activeDeadlineSeconds do importador, no gitops: senão o aviso reaparece no meio da importação.
  visibility_timeout_seconds = 600

  receive_wait_time_seconds = 20
  create_dlq                = true
  max_receive_count         = 5
}

module "s3_reports" {
  source = "github.com/fiap-hackathon-dclt/terraform-aws-modules//s3?ref=v1.3.0"

  bucket_name   = local.reports_bucket
  force_destroy = true

  expiration_days = var.reports_retention_days

  notification_queues = [
    { queue_arn = module.sqs_reports.queue_arn, filter_suffix = ".json" },
  ]

  # O S3 testa a fila ao configurar a notificação: a policy da fila precisa existir antes.
  depends_on = [module.sqs_reports]
}

# ── Permissões ────────────────────────────────────────────────────────────────

# O importador lê o aviso e o relatório, e apaga o aviso depois que o DefectDojo aceita (ADR 0113).
data "aws_iam_policy_document" "defectdojo_importer" {
  statement {
    sid       = "ConsomeAvisos"
    actions   = ["sqs:ReceiveMessage", "sqs:DeleteMessage"]
    resources = [module.sqs_reports.queue_arn]
  }

  statement {
    sid       = "BaixaRelatorios"
    actions   = ["s3:GetObject"]
    resources = ["${module.s3_reports.bucket_arn}/*"]
  }
}

module "irsa_defectdojo_importer" {
  source = "github.com/fiap-hackathon-dclt/terraform-aws-modules//iam-irsa?ref=v1.3.0"

  name              = "role-eks-${var.project}-defectdojo-importer"
  oidc_provider_arn = module.eks.oidc_provider_arn
  oidc_provider_url = module.eks.oidc_provider_url

  namespace        = "defectdojo"
  service_accounts = ["defectdojo-importer"]

  inline_policies = { app = data.aws_iam_policy_document.defectdojo_importer.json }

  create_ssm_parameter = true
  ssm_parameter_name   = "${local.ssm_prefix}/irsa/defectdojo-importer-role-arn"
}

# O CronJob que reescaneia as imagens em produção só baixa imagem (ADR 0115).
data "aws_iam_policy_document" "defectdojo_scanner" {
  # O login no registry não aceita recurso específico.
  statement {
    sid       = "LoginNoRegistry"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid       = "BaixaImagens"
    actions   = ["ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer"]
    resources = ["arn:aws:ecr:${var.region}:${local.account_id}:repository/${var.project}/*"]
  }
}

module "irsa_defectdojo_scanner" {
  source = "github.com/fiap-hackathon-dclt/terraform-aws-modules//iam-irsa?ref=v1.3.0"

  name              = "role-eks-${var.project}-defectdojo-scanner"
  oidc_provider_arn = module.eks.oidc_provider_arn
  oidc_provider_url = module.eks.oidc_provider_url

  namespace        = "defectdojo"
  service_accounts = ["defectdojo-scanner"]

  inline_policies = { app = data.aws_iam_policy_document.defectdojo_scanner.json }

  create_ssm_parameter = true
  ssm_parameter_name   = "${local.ssm_prefix}/irsa/defectdojo-scanner-role-arn"
}
