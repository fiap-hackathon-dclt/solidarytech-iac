# O que o DefectDojo não pode perder no destroy: o disco do banco e as senhas gravadas nele (ADR 0111).
locals {
  # Os nomes que o chart procura e o tamanho de cada valor. A senha do admin é digitada no GitHub (ADR 0114).
  defectdojo_credentials = {
    DD_SECRET_KEY                = 128
    DD_CREDENTIAL_AES_256_KEY    = 128
    METRICS_HTTP_AUTH_PASSWORD   = 32
    postgresql-postgres-password = 32
    postgresql-password          = 32
    valkey-password              = 32
  }
}

resource "aws_ebs_volume" "defectdojo" {
  #checkov:skip=CKV_AWS_189:cifrado com a chave da AWS; uma própria exigiria permissão nova no driver de disco

  availability_zone = var.defectdojo_zone
  size              = 10
  type              = "gp3"
  encrypted         = true

  tags = { Name = "${var.project}-defectdojo-postgres" }

  # Trocar a zona criaria outro disco, vazio: aqui o plan falha antes.
  lifecycle {
    prevent_destroy = true
  }
}

# ephemeral: as senhas só existem durante a execução, fora do state e do plan (ADR 0069).
ephemeral "random_password" "defectdojo" {
  for_each = local.defectdojo_credentials

  length  = each.value
  special = false
}

resource "aws_secretsmanager_secret" "defectdojo" {
  #checkov:skip=CKV_AWS_149:cifrado com a chave da AWS, como os outros segredos que não são de banco

  name        = "${var.project}/defectdojo/credentials"
  description = "Senhas e chaves do DefectDojo"

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_secretsmanager_secret_version" "defectdojo" {
  secret_id        = aws_secretsmanager_secret.defectdojo.id
  secret_string_wo = jsonencode({ for name, password in ephemeral.random_password.defectdojo : name => password.result })

  # Outra versão geraria senhas novas, e o banco no disco continuaria com as antigas: aqui o plan falha antes.
  secret_string_wo_version = 1

  lifecycle {
    prevent_destroy = true
  }
}
