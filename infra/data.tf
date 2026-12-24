locals {
  # Um banco por serviço: o módulo rds cria o banco inicial, sem Job dentro da VPC.
  databases = {
    ngo      = { db_name = "ngo_db", username = "ngo_user" }
    donation = { db_name = "donation_db", username = "donation_user" }
  }
}

module "rds" {
  source   = "github.com/fiap-hackathon-dclt/terraform-aws-modules//rds?ref=v1.3.0"
  for_each = local.databases

  name                = "rds-${var.project}-${each.key}"
  security_group_name = "rds-sg-${var.project}-${each.key}"

  engine            = "postgres"
  engine_version    = var.rds_engine_version
  instance_class    = var.rds_instance_class
  allocated_storage = var.rds_allocated_storage
  storage_type      = "gp3"

  # Versão só por PR: com a automática ligada, uma minor da AWS faria o plan tentar voltar à fixada.
  auto_minor_version_upgrade = false
  # A troca de versão vale no apply, sem esperar a janela de manutenção.
  apply_immediately = true

  db_name  = each.value.db_name
  username = each.value.username

  # Senha gerada aqui e guardada no Secrets Manager (secrets.tf), sem a rotação do RDS.
  manage_master_user_password = false
  password                    = random_password.rds[each.key].result

  vpc_id              = module.vpc.vpc_id
  subnet_ids          = module.vpc.private_subnet_ids
  allowed_cidr_blocks = [var.vpc_cidr]

  # Ambiente que sobe e desce: o destroy apaga os dados. A frente de DR revê.
  multi_az                = false
  backup_retention_period = 7
  deletion_protection     = false
  skip_final_snapshot     = true
}

module "dynamodb_volunteers" {
  source = "github.com/fiap-hackathon-dclt/terraform-aws-modules//dynamodb?ref=v1.3.0"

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

  # PITR fica para a frente de DR.
  point_in_time_recovery_enabled = false
}

module "dynamodb_analytics" {
  source = "github.com/fiap-hackathon-dclt/terraform-aws-modules//dynamodb?ref=v1.3.0"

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

  point_in_time_recovery_enabled = false
}

module "sqs_donations" {
  source = "github.com/fiap-hackathon-dclt/terraform-aws-modules//sqs?ref=v1.3.0"

  name = "${var.project}-donations"

  # 30 s de invisibilidade: o pior lote do analytics-service (ADR 0017).
  visibility_timeout_seconds = 30
  receive_wait_time_seconds  = 20

  create_dlq        = true
  max_receive_count = 5
}
