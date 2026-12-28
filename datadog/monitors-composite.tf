# Pai: responde se o ngo-service deu erro há pouco. Não avisa ninguém, só alimenta o composto (ADR 0085).
resource "datadog_monitor" "ngo_pai" {
  name = "[${var.environment}] ngo-service: teve erro há pouco (não avisa ninguém)"
  type = "query alert"

  # Sem by {service}: se o ngo-service sumisse, o grupo sumiria junto, e o composto não teria o que avaliar.
  # O zero no fim dá um valor ao pai mesmo que o ngo-service não suba no dia (desafio 0045).
  query = <<-EOT
    sum(last_10m):(
      sum:trace.http.server.request.errors{service:ngo-service,env:${var.environment}}.as_count()
      / sum:trace.http.server.request.hits{service:ngo-service,env:${var.environment}}.as_count()
    ) * 100 + 0 * sum:trace.Consumer.hits{service:analytics-service,env:${var.environment}}.as_count() > ${local.limites.ngo_pai.critico}
  EOT

  # Mais sensível que o E1: precisa entrar antes do filho e sair depois dele.
  monitor_thresholds {
    critical = local.limites.ngo_pai.critico
  }

  # Verde sem dado. Cinza, o composto pararia no último estado.
  on_missing_data     = "resolve"
  require_full_window = false
  evaluation_delay    = 60

  message = "Só alimenta o monitor composto das falhas no processamento. Quem avisa do erro no `ngo-service` é o monitor de taxa de erro dele."

  tags = concat(local.tags, ["service:ngo-service", "signal:errors"])
}

# Filho: a fila falha, e a culpa não é do ngo-service.
resource "datadog_monitor" "fila_processamento_filho" {
  name  = "[${var.environment}] Fila de doações: falhas no processamento, sem erro no ngo-service"
  type  = "composite"
  query = "${datadog_monitor.fila_processamento.id} && !${datadog_monitor.ngo_pai.id}"

  notification_preset_name = local.extras

  message = <<-EOT
    {{#is_alert}}${local.niveis.fila_processamento.critico} · O processamento das doações falhou ${local.limites.fila_processamento.critico} vezes ou mais em 5 minutos, e o `ngo-service` não registra erro.{{/is_alert}}
    {{#is_warning}}${local.niveis.fila_processamento.aviso} · O processamento das doações falhou ${local.limites.fila_processamento.aviso} vezes ou mais em 5 minutos, e o `ngo-service` não registra erro. O crítico é ${local.limites.fila_processamento.critico}.{{/is_warning}}
    {{#is_recovery}}O processamento das doações voltou ao normal, ou o `ngo-service` passou a dar erro, e o alerta dele assumiu.{{/is_recovery}}
    {{^is_recovery}}
    Cada doação é tentada 5 vezes, a cada 30 s. Depois disso, vai para a DLQ e fica fora dos totais.

    Confira nesta ordem:
    1. O `ngo-service` tem pod de pé? Sem pod, ele não responde nem registra erro: `kubectl get pods -n solidarytech`
    2. No APM, os traces com erro de `process ${var.project}-donations`: a consulta ao `ngo-service` passou de 3 s, ou o DynamoDB recusou a gravação?
    3. Há doações na fila `${var.project}-donations-dlq`? Corrigida a causa, elas precisam voltar à fila principal.
    {{/is_recovery}}

    ${local.chama.fila_processamento}
    ${local.analisa.fila_processamento}
  EOT

  tags = concat(local.tags, ["service:analytics-service", "signal:errors"])
}
