# Queda total: o Collector manda esta métrica, sempre 1, a cada envio ao Datadog (ADR 0065).
resource "datadog_monitor" "queda_total" {
  name  = "[${var.environment}] Queda total: nenhuma métrica do cluster há 10 minutos"
  type  = "metric alert"
  query = "max(last_10m):max:otel.datadog_exporter.metrics.running{*} < 1"

  monitor_thresholds {
    critical = 1
  }

  # O alerta é a falta de dados. A janela é a da consulta, 10 min (ADR 0072).
  on_missing_data = "show_and_notify_no_data"

  # O padrão é true, que cancela a avaliação com a janela incompleta.
  require_full_window = false

  notification_preset_name = local.extras

  message = <<-EOT
    {{#is_no_data}}
    SEV1 · O cluster parou de mandar métricas ao Datadog há 10 minutos.

    Confira nesta ordem:
    1. O ambiente foi derrubado? Se o `IaC — Destroy` rodou, o destroy do stage `datadog` falhou e este monitor sobrou.
    2. O cluster responde? `kubectl get nodes`
    3. O Collector está de pé? `kubectl get pods -n observability -l app.kubernetes.io/name=opentelemetry-collector`
    4. Os serviços estão de pé? As métricas saem deles: `kubectl get pods -A`
    5. Tudo de pé: veja no log do Collector se o envio ao Datadog falha, por saída de rede ou por API key.

    ${local.abre.SEV1}
    ${local.workflow}(alerta="queda_total", severidade="SEV1", servico="cluster")
    {{/is_no_data}}
    {{#is_no_data_recovery}}
    O cluster voltou a mandar métricas ao Datadog.

    ${local.fecha}
    {{/is_no_data_recovery}}

    ${local.slack}
  EOT

  tags = [
    "project:${var.project}",
    "env:${var.environment}",
    "managed-by:terraform",
  ]
}
