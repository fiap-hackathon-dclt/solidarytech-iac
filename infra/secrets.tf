# Chave própria dos segredos da aplicação: deixa trilha de acesso por chave.
resource "aws_kms_key" "app_secrets" {
  description             = "Segredos da aplicacao ${var.project}"
  enable_key_rotation     = true
  deletion_window_in_days = 7
}

resource "aws_kms_alias" "app_secrets" {
  name          = "alias/${var.project}-app-secrets"
  target_key_id = aws_kms_key.app_secrets.key_id
}

# Só letras e números: a senha entra na DATABASE_URL sem precisar de escape.
resource "random_password" "rds" {
  for_each = local.databases

  length  = 32
  special = false
}

module "rds_secret" {
  source   = "github.com/fiap-hackathon-dclt/terraform-aws-modules//secrets-manager?ref=v1.0.0"
  for_each = local.databases

  name        = "${var.project}/rds/${each.key}"
  description = "Credenciais do PostgreSQL do ${each.key}-service"
  kms_key_arn = aws_kms_key.app_secrets.arn

  secret_key_value = {
    host         = module.rds[each.key].db_instance_address
    port         = "5432"
    database     = each.value.db_name
    username     = each.value.username
    password     = random_password.rds[each.key].result
    DATABASE_URL = "postgres://${each.value.username}:${random_password.rds[each.key].result}@${module.rds[each.key].db_instance_address}:5432/${each.value.db_name}?sslmode=require"
  }

  # Sem janela de recuperação: um apply logo depois do destroy recria o segredo com o mesmo nome.
  recovery_window_in_days = 0
}
