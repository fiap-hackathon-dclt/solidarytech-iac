# Os dados que não estão no PostgreSQL: globais, na Virgínia e em Ohio, e fora do destroy (ADR 0125).
module "dynamodb_volunteers" {
  source = "github.com/fiap-hackathon-dclt/terraform-aws-modules//dynamodb?ref=v1.5.0"

  name     = "SolidaryTechVolunteers"
  hash_key = "volunteer_id"

  attributes = [
    { name = "volunteer_id", type = "S" },
    { name = "ngo_id", type = "N" },
  ]

  # A lista de uma ONG lê só os inscritos dela, e não a tabela inteira (desafio 0043).
  global_secondary_indexes = [
    { name = "ngo_id-index", hash_key = "ngo_id" },
  ]

  replica_regions             = [var.dr_region]
  deletion_protection_enabled = true

  # A cópia em Ohio repete na hora uma exclusão por engano; isto recria os dados de qualquer momento dos últimos 35 dias, em outra tabela.
  point_in_time_recovery_enabled = true
}

module "dynamodb_analytics" {
  source = "github.com/fiap-hackathon-dclt/terraform-aws-modules//dynamodb?ref=v1.5.0"

  name      = "SolidaryTechAnalytics"
  hash_key  = "PK"
  range_key = "SK"

  attributes = [
    { name = "PK", type = "S" },
    { name = "SK", type = "S" },
  ]

  # Os marcadores de doação expiram sozinhos (ADR 0016).
  ttl_enabled        = true
  ttl_attribute_name = "expira_em"

  replica_regions             = [var.dr_region]
  deletion_protection_enabled = true

  point_in_time_recovery_enabled = true
}
