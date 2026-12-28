# L2: quanto o analytics-service leva para processar uma doação da fila.
resource "datadog_monitor" "fila_latencia" {
  name  = "[${var.environment}] Fila de doações: latência p95 do processamento (aviso ${local.limites.fila_latencia.aviso} s, crítico ${local.limites.fila_latencia.critico} s)"
  type  = "query alert"
  query = "percentile(last_5m):p95:trace.Consumer{service:analytics-service,env:${var.environment}} > ${local.limites.fila_latencia.critico}"

  monitor_thresholds {
    warning  = local.limites.fila_latencia.aviso
    critical = local.limites.fila_latencia.critico
  }

  on_missing_data     = "show_no_data"
  require_full_window = false
  evaluation_delay    = 60

  notification_preset_name = local.extras

  message = <<-EOT
    {{#is_alert}}${local.niveis.fila_latencia.critico} · Processar uma doação da fila leva mais de ${local.limites.fila_latencia.critico} s (p95).{{/is_alert}}
    {{#is_warning}}${local.niveis.fila_latencia.aviso} · Processar uma doação da fila leva mais de ${local.limites.fila_latencia.aviso} s (p95). O crítico é ${local.limites.fila_latencia.critico} s.{{/is_warning}}
    {{#is_recovery}}O processamento da fila voltou ao normal.{{/is_recovery}}
    {{^is_recovery}}
    Quem doa não percebe, mas os totais atrasam. Com 3 s, a consulta ao `ngo-service` desiste, e a lentidão vira falha.

    Confira nesta ordem:
    1. No APM, os traces lentos de `process ${var.project}-donations`: que span toma o tempo?
    2. O `ngo-service` está lento? Ele tem monitor de latência próprio.
    3. O DynamoDB está recusando ou atrasando gravações na tabela `SolidaryTechAnalytics`?
    {{/is_recovery}}

    ${local.slack}
    ${local.chama.fila_latencia}
  EOT

  tags = concat(local.tags, ["service:analytics-service", "signal:latency"])
}

# E2: a doação foi salva, e a resposta foi 201, mas o SQS recusou o envio.
resource "datadog_monitor" "fila_envio" {
  name  = "[${var.environment}] Fila de doações: falhas no envio (aviso ${local.limites.fila_envio.aviso}, crítico ${local.limites.fila_envio.critico})"
  type  = "query alert"
  query = "sum(last_5m):sum:trace.Producer.errors{service:donation-service,env:${var.environment}}.as_count() >= ${local.limites.fila_envio.critico}"

  monitor_thresholds {
    warning  = local.limites.fila_envio.aviso
    critical = local.limites.fila_envio.critico
  }

  # Sem falha não há dado: com "default", isso vale zero e o monitor fica verde.
  on_missing_data     = "default"
  require_full_window = false
  evaluation_delay    = 60

  notification_preset_name = local.extras

  message = <<-EOT
    {{#is_alert}}${local.niveis.fila_envio.critico} · O SQS recusou ${local.limites.fila_envio.critico} ou mais envios nos últimos 5 minutos.{{/is_alert}}
    {{#is_warning}}${local.niveis.fila_envio.aviso} · O SQS recusou ${local.limites.fila_envio.aviso} ou mais envios nos últimos 5 minutos. O crítico é ${local.limites.fila_envio.critico}.{{/is_warning}}
    {{#is_recovery}}O envio das doações à fila voltou ao normal.{{/is_recovery}}
    {{^is_recovery}}
    A doação foi salva, e quem doou não viu erro, mas ela não entra nos totais: o código não reenvia.

    Confira nesta ordem:
    1. No APM, os traces com erro de `send ${var.project}-donations`: a mensagem do SQS diz o motivo.
    2. Acesso negado? Confira a permissão do `donation-service` na fila.
    3. Tempo esgotado? Confira a saída de rede do cluster.
    {{/is_recovery}}

    ${local.slack}
    ${local.chama.fila_envio}
    ${local.analisa.fila_envio}
  EOT

  tags = concat(local.tags, ["service:donation-service", "signal:errors"])
}

# E3: a mensagem volta para a fila a cada 30 s e, depois de 5 falhas, vai para a DLQ.
resource "datadog_monitor" "fila_processamento" {
  name = "[${var.environment}] Fila de doações: falhas no processamento (aviso ${local.limites.fila_processamento.aviso}, crítico ${local.limites.fila_processamento.critico})"
  type = "query alert"

  # O zero dá um valor ao monitor num dia sem falha. Sem ele, o composto ficaria sem estado (desafio 0045).
  query = <<-EOT
    sum(last_5m):(
      sum:trace.Consumer.errors{service:analytics-service,env:${var.environment}}.as_count()
      + 0 * sum:trace.Consumer.hits{service:analytics-service,env:${var.environment}}.as_count()
    ) >= ${local.limites.fila_processamento.critico}
  EOT

  monitor_thresholds {
    warning  = local.limites.fila_processamento.aviso
    critical = local.limites.fila_processamento.critico
  }

  on_missing_data     = "default"
  require_full_window = false
  evaluation_delay    = 60

  notification_preset_name = local.extras

  message = <<-EOT
    {{#is_alert}}${local.niveis.fila_processamento.critico} · O processamento das doações falhou ${local.limites.fila_processamento.critico} vezes ou mais em 5 minutos.{{/is_alert}}
    {{#is_warning}}${local.niveis.fila_processamento.aviso} · O processamento das doações falhou ${local.limites.fila_processamento.aviso} vezes ou mais em 5 minutos. O crítico é ${local.limites.fila_processamento.critico}.{{/is_warning}}
    {{#is_recovery}}O processamento das doações voltou ao normal.{{/is_recovery}}
    {{^is_recovery}}
    Cada doação é tentada 5 vezes, a cada 30 s. Depois disso, vai para a DLQ e fica fora dos totais.

    Confira nesta ordem:
    1. O `ngo-service` está de pé? Sem ele, nenhuma doação é processada.
    2. No APM, os traces com erro de `process ${var.project}-donations`.
    3. Há doações na fila `${var.project}-donations-dlq`? Corrigida a causa, elas precisam voltar à fila principal.
    {{/is_recovery}}

    ${local.slack}
  EOT

  tags = concat(local.tags, ["service:analytics-service", "signal:errors"])
}

# T1: hits conta também o que falhou. Sem descontar os envios recusados, dispararia junto com o E2.
resource "datadog_monitor" "fila_pendentes" {
  name = "[${var.environment}] Fila de doações: publicadas e não processadas (aviso ${local.limites.fila_pendentes.aviso}, crítico ${local.limites.fila_pendentes.critico})"
  type = "query alert"

  query = <<-EOT
    sum(last_5m):(
      sum:trace.Producer.hits{service:donation-service,env:${var.environment}}.as_count()
      - sum:trace.Producer.errors{service:donation-service,env:${var.environment}}.as_count()
      - sum:trace.Consumer.hits{service:analytics-service,env:${var.environment}}.as_count()
    ) > ${local.limites.fila_pendentes.critico}
  EOT

  monitor_thresholds {
    warning  = local.limites.fila_pendentes.aviso
    critical = local.limites.fila_pendentes.critico
  }

  on_missing_data     = "default"
  require_full_window = false
  evaluation_delay    = 60

  notification_preset_name = local.extras

  message = <<-EOT
    {{#is_alert}}${local.niveis.fila_pendentes.critico} · Mais de ${local.limites.fila_pendentes.critico} doações dos últimos 5 minutos não foram processadas.{{/is_alert}}
    {{#is_warning}}${local.niveis.fila_pendentes.aviso} · Mais de ${local.limites.fila_pendentes.aviso} doações dos últimos 5 minutos não foram processadas. O crítico é ${local.limites.fila_pendentes.critico}.{{/is_warning}}
    {{#is_recovery}}A fila voltou a ser processada.{{/is_recovery}}
    {{^is_recovery}}
    As doações estão salvas e esperam na fila por até 4 dias. Os totais por causa e por ONG ficam atrasados.

    Confira nesta ordem:
    1. O `analytics-service` está de pé? `kubectl get pods -n solidarytech`
    2. De pé, mas sem ler a fila? Procure "erro ao ler a fila" no log dele.
    3. Nenhum dos dois? Veja no SQS quantas mensagens esperam em `${var.project}-donations`.
    {{/is_recovery}}

    ${local.slack}
    ${local.chama.fila_pendentes}
  EOT

  tags = concat(local.tags, ["service:analytics-service", "signal:traffic"])
}
