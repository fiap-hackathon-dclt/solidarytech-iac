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

# As tabelas nascem no foundation (ADR 0125); aqui só são lidas pelo nome, na região em que a stage roda.
data "aws_dynamodb_table" "volunteers" {
  name = "SolidaryTechVolunteers"
}

data "aws_dynamodb_table" "analytics" {
  name = "SolidaryTechAnalytics"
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
