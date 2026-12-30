# O caminho do alerta grave até o aiops-service (ADR 0100): o monitor chama o workflow, e ele publica no tópico.

data "aws_caller_identity" "current" {}

locals {
  # Pelo nome, sem ler da infra: o destroy desta stage não pode depender de o tópico ainda existir.
  aiops_topic = "arn:aws:sns:${var.region}:${data.aws_caller_identity.current.account_id}:${var.project}-aiops-alerts"
  aiops_role  = "role-${var.project}-datadog-workflow"

  # O nome pelo qual os monitores chamam o workflow.
  aiops_handle = "aiops-alerta-grave"
}

# ── A entrada do Datadog na AWS ───────────────────────────────────────────────

# O Datadog assume a role abaixo: não há chave da AWS guardada nele.
resource "datadog_action_connection" "aws" {
  name = "aws-aiops"
  tags = local.tags

  aws {
    assume_role {
      account_id = data.aws_caller_identity.current.account_id
      role       = local.aiops_role
    }
  }
}

data "aws_iam_policy_document" "aiops_trust" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "AWS"
      identifiers = [datadog_action_connection.aws.aws.assume_role.principal_id]
    }

    # A conta AWS do Datadog atende todos os clientes: é o external_id que separa a nossa conexão.
    condition {
      test     = "StringEquals"
      variable = "sts:ExternalId"
      values   = [datadog_action_connection.aws.aws.assume_role.external_id]
    }
  }
}

data "aws_iam_policy_document" "aiops_publish" {
  statement {
    sid       = "PublicaAlertaGrave"
    actions   = ["sns:Publish"]
    resources = [local.aiops_topic]
  }

  # O tópico é cifrado. A condição limita a permissão à chave usada nele, sem ler o ARN dela.
  statement {
    sid       = "UsaAChaveDoTopico"
    actions   = ["kms:GenerateDataKey*", "kms:Decrypt"]
    resources = ["arn:aws:kms:${var.region}:${data.aws_caller_identity.current.account_id}:key/*"]

    condition {
      test     = "StringEquals"
      variable = "kms:EncryptionContext:aws:sns:topicArn"
      values   = [local.aiops_topic]
    }
  }
}

resource "aws_iam_role" "aiops" {
  name               = local.aiops_role
  assume_role_policy = data.aws_iam_policy_document.aiops_trust.json
}

resource "aws_iam_role_policy" "aiops" {
  name   = "publica-alerta"
  role   = aws_iam_role.aiops.name
  policy = data.aws_iam_policy_document.aiops_publish.json
}

# ── O workflow ────────────────────────────────────────────────────────────────

resource "datadog_workflow_automation" "aiops" {
  name        = local.aiops_handle
  description = "Publica o alerta SEV1 ou SEV2 no tópico que liga o aiops-service."
  published   = true
  tags        = local.tags

  spec_json = jsonencode({
    handle = local.aiops_handle

    inputSchema = {
      parameters = [for nome in ["alerta", "severidade", "servico"] : { name = nome, type = "STRING" }]
    }

    triggers = [{ monitorTrigger = {}, startStepNames = ["Publica_no_topico"] }]

    steps = [{
      name            = "Publica_no_topico"
      actionId        = "com.datadoghq.aws.sns.publish"
      connectionLabel = "AWS"
      parameters = [
        { name = "region", value = var.region },
        { name = "topicArn", value = local.aiops_topic },
        # O contrato com o aiops-service (alerta.py), o mesmo do Grafana: mudou aqui, muda lá.
        # Só ${ }: num texto que já tem um, o Datadog deixa os {{ }} sem preencher (desafio 0052).
        { name = "message", value = jsonencode({
          alerta     = "$${ Trigger.alerta }"
          titulo     = "$${ Source.monitor.name }"
          estado     = "firing"
          severidade = "$${ Trigger.severidade }"
          servico    = "$${ Trigger.servico }"
          # A hora do aviso, e não a deste passo. Se ela faltar, vale a atual: uma data inválida pararia o passo.
          inicio = "$${ new Date(Source.monitor.event.date_happened * 1000 || Date.now()).toISOString() }"
        }) },
      ]
    }]

    connectionEnvs = [{
      env         = "default"
      connections = [{ label = "AWS", connectionId = datadog_action_connection.aws.id }]
    }]
  })

  # Sem a permissão pronta, o primeiro alerta seria recusado.
  depends_on = [aws_iam_role_policy.aiops]
}

# ── Quem chama ────────────────────────────────────────────────────────────────

locals {
  workflow = "@workflow-${datadog_workflow_automation.aiops.name}"

  # O serviço de cada alerta da fila. Nos outros, ele está no nome.
  servico_da_fila = { fila_envio = "donation-service", fila_processamento = "analytics-service" }

  # SEV1 e SEV2 acordam a IA, e só na abertura: a volta ao normal não tem o que analisar (ADR 0098).
  analisa = { for monitor, n in local.niveis : monitor => join("\n", [
    for estado, nivel in { alert = n.critico, warning = n.aviso } :
    "{{#is_${estado}}}${local.workflow}(alerta=\"${monitor}\", severidade=\"${nivel}\", servico=\"${try(split("/", monitor)[1], local.servico_da_fila[monitor])}\") {{/is_${estado}}}"
    if contains(keys(local.abre), nivel)
  ]) }
}
