# A chave com que o aiops-service lê os traces (ADR 0105).

# Sem scopes, ela poderia tudo o que o dono da conta pode.
resource "datadog_application_key" "aiops_traces" {
  name   = "aiops-service-le-traces"
  scopes = ["apm_read"]
}

# Lido no cluster, só pelo aiops-service. Como a chave só lê, o valor pode ficar no state.
module "aiops_traces_secret" {
  source = "github.com/fiap-hackathon-dclt/terraform-aws-modules//secrets-manager?ref=v1.3.0"

  name             = "${var.project}/datadog/aiops"
  description      = "Application key do Datadog que so le traces"
  secret_key_value = { DD_APP_KEY = datadog_application_key.aiops_traces.key }

  # Sem janela de recuperação: o ambiente do dia seguinte reaproveita o nome.
  recovery_window_in_days = 0
}
