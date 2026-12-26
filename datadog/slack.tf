# O recurso do webhook não aceita ephemeral: aqui, o endereço entra no state.
data "aws_secretsmanager_secret_version" "slack" {
  secret_id = "${var.project}/slack/webhook"
}

# Cada mudança de estado de um monitor vira uma mensagem no canal (ADR 0093).
resource "datadog_webhook" "slack" {
  name      = "slack-alertas"
  url       = jsondecode(data.aws_secretsmanager_secret_version.slack.secret_string).url
  encode_as = "json"

  payload = jsonencode({
    text         = "*<$LINK|$EVENT_TITLE>*\n$TEXT_ONLY_MSG\n$SNAPSHOT"
    unfurl_links = false
  })
}

locals {
  slack = "@webhook-${datadog_webhook.slack.name}"

  # Com mais de 5 links na mensagem, o Slack não mostra o gráfico (desafio 0049).
  extras = "show_only_snapshot"
}
