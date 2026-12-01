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
  source = "github.com/fiap-hackathon-dclt/terraform-aws-modules//sqs?ref=v1.0.0"

  name   = "${var.project}-scan-reports"
  policy = data.aws_iam_policy_document.reports_queue.json

  receive_wait_time_seconds = 20
  create_dlq                = true
  max_receive_count         = 5
}

module "s3_reports" {
  source = "github.com/fiap-hackathon-dclt/terraform-aws-modules//s3?ref=feat/s3"

  bucket_name   = local.reports_bucket
  force_destroy = true

  expiration_days = var.reports_retention_days

  notification_queues = [
    { queue_arn = module.sqs_reports.queue_arn, filter_suffix = ".json" },
  ]

  # O S3 testa a fila ao configurar a notificação: a policy da fila precisa existir antes.
  depends_on = [module.sqs_reports]
}
