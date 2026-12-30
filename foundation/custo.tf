# Diz no canal #custo quanto crédito da AWS resta (ADR 0119): no foundation, fala também com o ambiente destruído.
locals {
  custo_name = "${var.project}-aviso-de-custo"

  # Digitado no GitHub e gravado pelo iac-foundation.yml (ADR 0040).
  custo_webhook_parameter     = "/${var.project}/slack/webhook-custo"
  custo_webhook_parameter_arn = "arn:aws:ssm:${var.region}:${data.aws_caller_identity.current.account_id}:parameter${local.custo_webhook_parameter}"
}

data "archive_file" "custo" {
  type        = "zip"
  source_file = "${path.module}/custo/aviso.py"
  output_path = "${path.module}/.terraform/${local.custo_name}.zip"
}

resource "aws_lambda_function" "custo" {
  #checkov:skip=CKV_AWS_117:fora da VPC, que é destruída com o ambiente
  #checkov:skip=CKV_AWS_115:a cota da conta é de 10 execuções, e não sobra para reservar
  #checkov:skip=CKV_AWS_116:uma falha passageira se repõe na mensagem seguinte, em até 15 horas
  #checkov:skip=CKV_AWS_50:um código de três consultas não precisa de trace
  #checkov:skip=CKV_AWS_173:as variáveis não guardam segredo
  #checkov:skip=CKV_AWS_272:só a esteira publica, a partir da main
  function_name = local.custo_name
  description   = "Saldo do crédito da AWS no Slack, três vezes por dia"
  role          = aws_iam_role.custo.arn

  runtime          = "python3.13"
  architectures    = ["arm64"]
  handler          = "aviso.handler"
  filename         = data.archive_file.custo.output_path
  source_code_hash = data.archive_file.custo.output_base64sha256
  timeout          = 120
  memory_size      = 256

  environment {
    variables = {
      WEBHOOK_PARAMETER = local.custo_webhook_parameter
      CREDITO_BAIXO_USD = var.credito_baixo_usd
    }
  }

  # Sem o grupo antes, a Lambda criaria um sem prazo para apagar os logs.
  depends_on = [aws_cloudwatch_log_group.custo]
}

resource "aws_cloudwatch_log_group" "custo" {
  #checkov:skip=CKV_AWS_158:o log não tem segredo, e uma chave própria custa US$ 1 por mês
  name              = "/aws/lambda/${local.custo_name}"
  retention_in_days = 14
}

data "aws_iam_policy_document" "custo_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "custo" {
  # Só leitura; estas três ações não aceitam limitar o recurso.
  statement {
    sid       = "LerCreditoGastoECluster"
    actions   = ["freetier:GetAccountPlanState", "ce:GetCostAndUsage", "eks:ListClusters"]
    resources = ["*"]
  }

  statement {
    sid       = "LerSoOWebhookDoCusto"
    actions   = ["ssm:GetParameter"]
    resources = [local.custo_webhook_parameter_arn]
  }

  # Pela condição, a chave do state decifra só este parâmetro.
  statement {
    sid       = "DecifrarSoOWebhookDoCusto"
    actions   = ["kms:Decrypt"]
    resources = [data.aws_kms_alias.state.target_key_arn]

    condition {
      test     = "StringEquals"
      variable = "kms:EncryptionContext:PARAMETER_ARN"
      values   = [local.custo_webhook_parameter_arn]
    }
  }

  statement {
    sid       = "GravarOsLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.custo.arn}:*"]
  }
}

resource "aws_iam_role" "custo" {
  name               = local.custo_name
  description        = "Lambda that posts the remaining AWS credit to Slack"
  assume_role_policy = data.aws_iam_policy_document.custo_assume.json
}

resource "aws_iam_role_policy" "custo" {
  name   = "aviso-de-custo"
  role   = aws_iam_role.custo.id
  policy = data.aws_iam_policy_document.custo.json
}

# O agendamento não aceita tag; o grupo dele aceita.
resource "aws_scheduler_schedule_group" "custo" {
  name = local.custo_name
}

resource "aws_scheduler_schedule" "custo" {
  #checkov:skip=CKV_AWS_297:o agendamento só guarda o horário
  name       = local.custo_name
  group_name = aws_scheduler_schedule_group.custo.name

  schedule_expression          = "cron(0 9,15,18 * * ? *)"
  schedule_expression_timezone = "America/Sao_Paulo"

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = aws_lambda_function.custo.arn
    role_arn = aws_iam_role.custo_schedule.arn
  }
}

data "aws_iam_policy_document" "custo_schedule_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["scheduler.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [aws_scheduler_schedule_group.custo.arn]
    }
  }
}

data "aws_iam_policy_document" "custo_schedule" {
  statement {
    actions   = ["lambda:InvokeFunction"]
    resources = [aws_lambda_function.custo.arn]
  }
}

resource "aws_iam_role" "custo_schedule" {
  name               = "${local.custo_name}-agenda"
  description        = "EventBridge Scheduler role that invokes the cost notice Lambda"
  assume_role_policy = data.aws_iam_policy_document.custo_schedule_assume.json
}

resource "aws_iam_role_policy" "custo_schedule" {
  name   = "chamar-a-lambda"
  role   = aws_iam_role.custo_schedule.id
  policy = data.aws_iam_policy_document.custo_schedule.json
}
