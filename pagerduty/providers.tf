provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project     = "SolidaryTech"
      Environment = "Production"
      CostCenter  = "NGO-Core"
      ManagedBy   = "terraform"
      Stack       = "pagerduty"
    }
  }
}

data "aws_caller_identity" "current" {}

# ephemeral: o token pode tudo na conta e fica fora do state e do plan (ADR 0095).
ephemeral "aws_ssm_parameter" "token" {
  arn = "arn:aws:ssm:${var.region}:${data.aws_caller_identity.current.account_id}:parameter/${var.project}/pagerduty/token"
}

provider "pagerduty" {
  token = ephemeral.aws_ssm_parameter.token.value
}
