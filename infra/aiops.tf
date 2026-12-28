# O caminho do alerta até o auxiliar de diagnóstico (ADR 0100): SNS recebe, SQS guarda, KEDA liga o serviço.

locals {
  aiops_alerts = "${var.project}-aiops-alerts"
}

# Chave própria: quem publica precisa usá-la, e a dos segredos não pode ser aberta a mais ninguém.
resource "aws_kms_key" "aiops" {
  description             = "Alertas que acordam o aiops-service"
  enable_key_rotation     = true
  deletion_window_in_days = 7
}

resource "aws_sns_topic" "aiops_alerts" {
  name              = local.aiops_alerts
  kms_master_key_id = aws_kms_key.aiops.key_id
}

data "aws_iam_policy_document" "aiops_queue" {
  statement {
    sid       = "SoOTopicoDeAlertas"
    effect    = "Allow"
    actions   = ["sqs:SendMessage"]
    resources = ["arn:aws:sqs:${var.region}:${local.account_id}:${local.aiops_alerts}"]

    principals {
      type        = "Service"
      identifiers = ["sns.amazonaws.com"]
    }

    # ARN pelo nome: o módulo da fila decide no plan se cria a policy, antes de o tópico existir.
    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = ["arn:aws:sns:${var.region}:${local.account_id}:${local.aiops_alerts}"]
    }
  }
}

module "sqs_aiops" {
  source = "github.com/fiap-hackathon-dclt/terraform-aws-modules//sqs?ref=v1.3.0"

  name   = local.aiops_alerts
  policy = data.aws_iam_policy_document.aiops_queue.json

  # O dobro do limite de 5 min da análise (ADR 0099): menos que isso, o alerta reaparece no meio dela.
  visibility_timeout_seconds = 600
  # Alerta parado há mais de 1 h não vale mais uma análise.
  message_retention_seconds = 3600
  receive_wait_time_seconds = 20

  # Cada tentativa gasta tokens.
  create_dlq        = true
  max_receive_count = 3
}

resource "aws_sns_topic_subscription" "aiops" {
  topic_arn = aws_sns_topic.aiops_alerts.arn
  protocol  = "sqs"
  endpoint  = module.sqs_aiops.queue_arn

  # O alerta chega puro, sem o envelope do SNS.
  raw_message_delivery = true
}

# ── Permissões ────────────────────────────────────────────────────────────────

# A tabela nasce no foundation (ADR 0102); aqui só é lida pelo nome.
data "aws_dynamodb_table" "aiops" {
  name = "SolidaryTechAIOps"
}

data "aws_iam_policy_document" "aiops_service" {
  statement {
    sid       = "ConsomeAlertas"
    actions   = ["sqs:ReceiveMessage", "sqs:DeleteMessage"]
    resources = [module.sqs_aiops.queue_arn]
  }

  statement {
    sid       = "MemoriaDoServico"
    actions   = ["dynamodb:GetItem", "dynamodb:Query", "dynamodb:PutItem", "dynamodb:UpdateItem"]
    resources = [data.aws_dynamodb_table.aiops.arn]
  }

  # Para o que o código lê, estas duas ações não aceitam limite por recurso; as duas só leem.
  statement {
    sid       = "VeOQueMudouEAsMedidas"
    actions   = ["cloudtrail:LookupEvents", "cloudwatch:GetMetricData"]
    resources = ["*"]
  }

  statement {
    sid       = "VeOEstadoDosBancos"
    actions   = ["rds:DescribeDBInstances"]
    resources = [for banco in module.rds : banco.db_instance_arn]
  }
}

module "irsa_aiops_service" {
  source = "github.com/fiap-hackathon-dclt/terraform-aws-modules//iam-irsa?ref=v1.3.0"

  name              = "role-eks-${var.project}-aiops-service"
  oidc_provider_arn = module.eks.oidc_provider_arn
  oidc_provider_url = module.eks.oidc_provider_url

  # Fora do namespace das aplicações: este serviço vai ler o cluster.
  namespace        = "aiops"
  service_accounts = ["aiops-service"]

  inline_policies = { app = data.aws_iam_policy_document.aiops_service.json }

  create_ssm_parameter = true
  ssm_parameter_name   = "${local.ssm_prefix}/irsa/aiops-service-role-arn"
}

data "aws_iam_policy_document" "grafana" {
  statement {
    sid       = "PublicaAlertaGrave"
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.aiops_alerts.arn]
  }

  # Sem as duas, o SNS recusa a publicação num tópico cifrado.
  statement {
    sid       = "UsaAChaveDoTopico"
    actions   = ["kms:GenerateDataKey*", "kms:Decrypt"]
    resources = [aws_kms_key.aiops.arn]
  }
}

module "irsa_grafana" {
  source = "github.com/fiap-hackathon-dclt/terraform-aws-modules//iam-irsa?ref=v1.3.0"

  name              = "role-eks-${var.project}-grafana"
  oidc_provider_arn = module.eks.oidc_provider_arn
  oidc_provider_url = module.eks.oidc_provider_url

  namespace        = "observability"
  service_accounts = ["kube-prometheus-stack-grafana"]

  inline_policies = { sns = data.aws_iam_policy_document.grafana.json }

  create_ssm_parameter = true
  ssm_parameter_name   = "${local.ssm_prefix}/irsa/grafana-role-arn"
}
