# As chaves nascem na stage pagerduty. Como o endereço do Slack, entram no state (ADR 0095).
data "aws_secretsmanager_secret_version" "pagerduty" {
  secret_id = "${var.project}/pagerduty/integration"
}

# Escondida numa variável do Datadog, a chave não aparece no texto dos webhooks.
resource "datadog_webhook_custom_variable" "pagerduty" {
  name      = "PAGERDUTY_KEY"
  value     = jsondecode(data.aws_secretsmanager_secret_version.pagerduty.secret_string).datadog
  is_secret = true
}

# Abre o incidente. Um webhook por nível, para o nível aparecer no título (ADR 0094).
resource "datadog_webhook" "pagerduty_abre" {
  for_each = { SEV1 = "critical", SEV2 = "error" }

  name      = "pagerduty-${lower(each.key)}"
  url       = "https://events.pagerduty.com/v2/enqueue"
  encode_as = "json"

  # Sem o gráfico: na queda total ele não existe, e o PagerDuty recusa um pedido com imagem vazia.
  payload = jsonencode({
    routing_key  = "$PAGERDUTY_KEY"
    event_action = "trigger"
    dedup_key    = "$ALERT_CYCLE_KEY"
    client       = "Datadog"
    client_url   = "$LINK"
    payload = {
      summary        = "${each.key} · $EVENT_TITLE"
      source         = "Datadog"
      severity       = each.value
      custom_details = { mensagem = "$TEXT_ONLY_MSG" }
    }
  })
}

# Fecha o incidente. O dedup_key é o mesmo da abertura, e é por ele que o PagerDuty sabe qual fechar.
resource "datadog_webhook" "pagerduty_fecha" {
  name      = "pagerduty-fecha"
  url       = "https://events.pagerduty.com/v2/enqueue"
  encode_as = "json"

  payload = jsonencode({
    routing_key  = "$PAGERDUTY_KEY"
    event_action = "resolve"
    dedup_key    = "$ALERT_CYCLE_KEY"
  })
}

locals {
  abre  = { for nivel, w in datadog_webhook.pagerduty_abre : nivel => "@webhook-${w.name}" }
  fecha = "@webhook-${datadog_webhook.pagerduty_fecha.name}"

  # O fim de cada mensagem sai da tabela de níveis: SEV1 e SEV2 abrem, e a volta ao normal fecha.
  chama = { for monitor, n in local.niveis : monitor => join("\n", [
    for estado, nivel in { alert = n.critico, warning = n.aviso, recovery = n.critico } :
    "{{#is_${estado}}}${estado == "recovery" ? local.fecha : local.abre[nivel]} {{/is_${estado}}}"
    if contains(keys(local.abre), nivel)
  ]) }
}
