locals {
  tags = {
    Project     = "SolidaryTech"
    Environment = "Production"
    CostCenter  = "NGO-Core"
    ManagedBy   = "terraform"
    Stack       = "foundation"
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = local.tags
  }
}

# A região do DR: só o que declara este provider nasce em Ohio.
provider "aws" {
  alias  = "ohio"
  region = var.dr_region

  default_tags {
    tags = local.tags
  }
}

# Token criado à mão e gravado no SSM pelo bootstrap (ADR 0025).
data "aws_ssm_parameter" "github_token" {
  name = var.github_token_parameter
}

provider "github" {
  owner = var.github_org
  token = data.aws_ssm_parameter.github_token.value
}
