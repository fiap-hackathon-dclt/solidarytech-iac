# Para mudar a tela: edite no Datadog, exporte e troque o arquivo. Sem o export, o apply ou o destroy da noite desfaz (ADR 0109).
resource "datadog_dashboard_json" "donation_service" {
  dashboard = file("${path.module}/dashboards/donation-service.json")
}
