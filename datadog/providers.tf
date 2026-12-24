# Só para ler o segredo: este stage não cria nada na AWS.
provider "aws" {
  region = var.region
}

# ephemeral: o valor existe só durante a execução, fora do state e do plan (ADR 0069).
ephemeral "aws_secretsmanager_secret_version" "datadog" {
  secret_id = "${var.project}/datadog/account"
}

locals {
  account = jsondecode(ephemeral.aws_secretsmanager_secret_version.datadog.secret_string)
}

provider "datadog" {
  api_key = local.account.DD_API_KEY
  app_key = local.account.DD_APP_KEY
  api_url = "https://api.${local.account.DD_SITE}/"
}
