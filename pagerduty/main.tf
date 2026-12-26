data "pagerduty_users" "conta" {}

# 5 min entre um toque e outro, e até 10 toques: o primeiro e mais 9 voltas (ADR 0094).
resource "pagerduty_escalation_policy" "plantao" {
  name      = "SolidaryTech: plantão"
  num_loops = 9

  rule {
    escalation_delay_in_minutes = 5

    # A conta tem uma pessoa só. Com duas, o one() dá erro, e alguém decide quem fica de plantão.
    target {
      type = "user_reference"
      id   = one(data.pagerduty_users.conta.users).id
    }
  }
}

# Assumido e não resolvido, volta a tocar em 30 min. Com 4 h, fecha sozinho.
resource "pagerduty_service" "solidarytech" {
  name                    = "SolidaryTech"
  description             = "Falhas de SEV1 e SEV2 da plataforma de doações."
  escalation_policy       = pagerduty_escalation_policy.plantao.id
  acknowledgement_timeout = 1800
  auto_resolve_timeout    = 14400
}

# Uma chave por ferramenta: o incidente mostra quem o abriu, e trocar uma não mexe na outra.
resource "pagerduty_service_integration" "origem" {
  for_each = {
    datadog = "Datadog"
    grafana = "Grafana"
  }

  name    = each.value
  type    = "events_api_v2_inbound_integration"
  service = pagerduty_service.solidarytech.id
}

# Lido pela stage datadog e, no cluster, pelo Grafana.
module "integration_secret" {
  source = "github.com/fiap-hackathon-dclt/terraform-aws-modules//secrets-manager?ref=v1.3.0"

  name             = "${var.project}/pagerduty/integration"
  description      = "Chaves que abrem e fecham incidentes no PagerDuty"
  secret_key_value = { for tool, i in pagerduty_service_integration.origem : tool => i.integration_key }

  # Sem janela de recuperação: recriar a stage reaproveita o nome.
  recovery_window_in_days = 0
}
