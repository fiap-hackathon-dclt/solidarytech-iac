provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project     = "SolidaryTech"
      Environment = "Production"
      CostCenter  = "NGO-Core"
      ManagedBy   = "terraform"
      Stack       = "addons"
    }
  }
}

# O token do ECR público só é emitido em us-east-1, qualquer que seja a região do cluster.
provider "aws" {
  alias  = "us_east_1"
  region = "us-east-1"
}

locals {
  ssm_prefix = "/${var.project}/iac"
}

data "aws_ssm_parameter" "cluster_name" {
  name = "${local.ssm_prefix}/cluster-name"
}

data "aws_eks_cluster" "this" {
  name = nonsensitive(data.aws_ssm_parameter.cluster_name.value)
}

# Pull autenticado do chart do Karpenter: a cota anônima do ECR público é por IP, dividida entre os runners.
data "aws_ecrpublic_authorization_token" "token" {
  provider = aws.us_east_1
}

provider "helm" {
  registries = [{
    url      = "oci://public.ecr.aws"
    username = data.aws_ecrpublic_authorization_token.token.user_name
    password = data.aws_ecrpublic_authorization_token.token.password
  }]

  kubernetes = {
    host                   = data.aws_eks_cluster.this.endpoint
    cluster_ca_certificate = base64decode(data.aws_eks_cluster.this.certificate_authority[0].data)
    exec = {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args        = ["eks", "get-token", "--cluster-name", data.aws_eks_cluster.this.name, "--region", var.region]
    }
  }
}
