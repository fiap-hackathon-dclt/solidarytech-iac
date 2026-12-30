# E1: respostas 5xx sobre o total. O as_count() soma a janela inteira antes de dividir.
resource "datadog_monitor" "erros" {
  for_each = local.servicos

  name = "[${var.environment}] ${each.key}: taxa de erro (aviso ${local.limites.erros.aviso}%, crítico ${local.limites.erros.critico}%)"
  type = "query alert"

  query = <<-EOT
    sum(last_${each.value.janela}m):(
      sum:trace.http.server.request.errors{service:${each.key},env:${var.environment}} by {service}.as_count()
      / sum:trace.http.server.request.hits{service:${each.key},env:${var.environment}} by {service}.as_count()
    ) * 100 > ${local.limites.erros.critico}
  EOT

  # O crítico só termina no limite do aviso: descer por SEV2 abria outro incidente na volta (desafio 0056).
  monitor_thresholds {
    warning           = local.limites.erros.aviso
    critical          = local.limites.erros.critico
    critical_recovery = local.limites.erros.aviso
  }

  # Sem requisição, a taxa vale zero. A queda do cluster tem monitor próprio (ADR 0080).
  on_missing_data     = "default"
  require_full_window = false
  evaluation_delay    = 60
  # Só funciona com o by {service} da consulta (ADR 0079).
  new_group_delay = 300

  # O nome já diz o serviço.
  include_tags = false

  notification_preset_name = local.extras

  message = <<-EOT
    {{#is_alert}}${local.niveis["erros/${each.key}"].critico} · Mais de ${local.limites.erros.critico}% das respostas do `${each.key}` são erro 5xx.{{/is_alert}}
    {{#is_warning}}${local.niveis["erros/${each.key}"].aviso} · Mais de ${local.limites.erros.aviso}% das respostas do `${each.key}` são erro 5xx. O crítico é ${local.limites.erros.critico}%.{{/is_warning}}
    {{#is_recovery}}A taxa de erro do `${each.key}` voltou ao normal.{{/is_recovery}}
    {{^is_recovery}}
    Afeta ${each.value.afeta}.

    Confira nesta ordem:
    1. No APM, os traces com erro do `${each.key}`: o span que falhou traz a mensagem.
    2. A dependência, ${each.value.depende}, responde? Acesso negado aponta para a permissão do serviço.
    3. Saiu versão nova há pouco? Compare a tag `version` dos traces.
    {{/is_recovery}}

    ${local.slack}
    ${local.chama["erros/${each.key}"]}
    ${local.analisa["erros/${each.key}"]}
  EOT

  tags = concat(local.tags, ["service:${each.key}", "signal:errors"])
}

# L1: o tempo que 95% das respostas não passam. A métrica vem em segundos.
resource "datadog_monitor" "latencia" {
  for_each = local.servicos

  name  = "[${var.environment}] ${each.key}: latência p95 (aviso ${local.limites.latencia.aviso} ms, crítico ${local.limites.latencia.critico} ms)"
  type  = "query alert"
  query = "percentile(last_${each.value.janela}m):p95:trace.http.server.request{service:${each.key},env:${var.environment}} by {service} > ${local.limites.latencia.critico / 1000}"

  monitor_thresholds {
    warning  = local.limites.latencia.aviso / 1000
    critical = local.limites.latencia.critico / 1000
  }

  # Sem requisição não há tempo a medir: fica cinza e não chama (ADR 0080).
  on_missing_data     = "show_no_data"
  require_full_window = false
  evaluation_delay    = 60
  new_group_delay     = 300

  # O nome já diz o serviço.
  include_tags = false

  notification_preset_name = local.extras

  message = <<-EOT
    {{#is_alert}}${local.niveis["latencia/${each.key}"].critico} · O p95 do `${each.key}` passou de ${local.limites.latencia.critico} ms.{{/is_alert}}
    {{#is_warning}}${local.niveis["latencia/${each.key}"].aviso} · O p95 do `${each.key}` passou de ${local.limites.latencia.aviso} ms. O crítico é ${local.limites.latencia.critico} ms.{{/is_warning}}
    {{#is_recovery}}O p95 do `${each.key}` voltou ao normal.{{/is_recovery}}
    {{^is_recovery}}
    Afeta ${each.value.afeta}.

    Confira nesta ordem:
    1. No APM, os traces mais lentos do `${each.key}`: que span toma o tempo?
    2. É a dependência, ${each.value.depende}? Veja a carga dela.
    3. É o próprio serviço? Veja se o pod está no limite de CPU.
    {{/is_recovery}}

    ${local.slack}
    ${local.chama["latencia/${each.key}"]}
    ${local.analisa["latencia/${each.key}"]}
  EOT

  tags = concat(local.tags, ["service:${each.key}", "signal:latency"])
}
