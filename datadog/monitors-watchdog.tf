# Deploy com defeito: o Datadog compara cada versão nova com as anteriores (ADR 0089).
resource "datadog_monitor" "deploy_com_defeito" {
  name  = "[${var.environment}] Deploy com defeito (IA do Datadog)"
  type  = "event-v2 alert"
  query = "events(\"tags:deployment_analysis env:${var.environment}\").rollup(\"count\").by(\"service\").last(\"1h\") > 0"

  monitor_thresholds {
    critical = 0
  }

  # Sem evento há 1 hora, a contagem vale zero e o monitor volta ao verde.
  on_missing_data = "default"

  notification_preset_name = local.extras

  message = <<-EOT
    {{#is_alert}}SEV4 · A versão nova do `{{service.name}}` parece ter defeito: {{event.title}}{{/is_alert}}
    {{#is_recovery}}Faz 1 hora que o Datadog não aponta defeito na versão do `{{service.name}}`.{{/is_recovery}}
    {{^is_recovery}}
    Este aviso não chama ninguém. Se a falha for grave, os monitores de erro e de latência chamam.

    Confira nesta ordem:
    1. No APM, a página do serviço, em Deployments: que erro é novo, e em que rota?
    2. O defeito veio da versão? Volte a tag da imagem no gitops, por PR.
    {{/is_recovery}}

    ${local.slack}
  EOT

  tags = concat(local.tags, ["signal:deploy"])
}

# Anomalia: erro, latência ou log fora do normal, sem limite escrito por nós (ADR 0089).
resource "datadog_monitor" "anomalia" {
  name  = "[${var.environment}] Comportamento fora do normal (IA do Datadog)"
  type  = "event-v2 alert"
  query = "events(\"source:watchdog story_category:(apm OR logs) env:${var.environment}\").rollup(\"count\").by(\"service\").last(\"1h\") > 0"

  monitor_thresholds {
    critical = 0
  }

  on_missing_data = "default"

  notification_preset_name = local.extras

  message = <<-EOT
    {{#is_alert}}SEV4 · O `{{service.name}}` saiu do comportamento normal: {{event.title}}{{/is_alert}}
    {{#is_recovery}}Faz 1 hora que o Datadog não vê nada fora do normal no `{{service.name}}`.{{/is_recovery}}
    {{^is_recovery}}
    Este aviso não chama ninguém. Se a falha for grave, os monitores de erro e de latência chamam.

    Confira nesta ordem:
    1. No Watchdog, o achado: que rota ou que log mudou, e a que horas?
    2. Houve deploy ou mudança de infraestrutura nessa hora?
    3. Já passou? Confira o motivo mesmo assim: pode ser o começo de uma falha maior.
    {{/is_recovery}}

    ${local.slack}
  EOT

  tags = concat(local.tags, ["signal:anomaly"])
}
