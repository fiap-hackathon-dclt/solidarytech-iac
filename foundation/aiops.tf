# A memória do auxiliar de diagnóstico (ADR 0102): no foundation, que nunca é destruído.
module "dynamodb_aiops" {
  source = "github.com/fiap-hackathon-dclt/terraform-aws-modules//dynamodb?ref=v1.3.0"

  name      = "SolidaryTechAIOps"
  hash_key  = "PK"
  range_key = "SK"

  attributes = [
    { name = "PK", type = "S" },
    { name = "SK", type = "S" },
  ]

  # O prazo de cada linha é gravado pelo serviço; linha sem ele nunca é apagada.
  ttl_enabled        = true
  ttl_attribute_name = "expira_em"

  # Perder este histórico não afeta nenhuma doação.
  point_in_time_recovery_enabled = false
}
