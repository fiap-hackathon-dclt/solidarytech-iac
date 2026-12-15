module "vpc" {
  source = "github.com/fiap-hackathon-dclt/terraform-aws-modules//vpc?ref=v1.3.0"

  name       = var.project
  cidr_block = var.vpc_cidr

  public_subnet_cidrs  = var.public_subnet_cidrs
  private_subnet_cidrs = var.private_subnet_cidrs

  # Um NAT só: o custo dobraria para proteger contra a queda de uma AZ.
  enable_nat_gateway = true
  single_nat_gateway = true

  # A subnet pública abriga o NAT e o ALB da exposição (ADR 0051); os dois têm IP público próprio.
  map_public_ip_on_launch = false

  # O LB Controller procura nesta tag onde criar o ALB público.
  public_subnet_tags = {
    "kubernetes.io/role/elb"                      = "1"
    "kubernetes.io/cluster/${local.cluster_name}" = "shared"
  }

  private_subnet_tags = {
    "kubernetes.io/role/internal-elb"             = "1"
    "kubernetes.io/cluster/${local.cluster_name}" = "shared"
    "karpenter.sh/discovery"                      = local.cluster_name
  }
}
