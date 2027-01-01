module "eks" {
  source = "github.com/fiap-hackathon-dclt/terraform-aws-modules//eks?ref=v1.4.0"

  cluster_name    = local.cluster_name
  cluster_version = var.cluster_version

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnet_ids

  # Público porque a esteira e o kubectl local precisam alcançar o cluster, sem VPN. O acesso exige IAM.
  endpoint_private_access = true
  endpoint_public_access  = true

  enable_irsa    = true
  create_kms_key = true

  # O disco do Thanos Receive (ADR 0057): o módulo instala o add-on com a role IRSA dele.
  enable_ebs_csi_driver = true

  bootstrap_cluster_creator_admin_permissions = true

  node_groups = {
    baseline = {
      instance_types = var.node_instance_types
      capacity_type  = "ON_DEMAND"
      desired_size   = var.node_desired_size
      min_size       = var.node_min_size
      max_size       = var.node_max_size
      labels         = { role = "baseline" }
    }
  }

  cluster_addons = {
    coredns    = {}
    kube-proxy = {}
    # Prefixos /28: mais pods por nó. Nasce antes dos nós; depois, o limite ficaria em 29 (desafio 0055).
    vpc-cni = {
      before_compute = true
      configuration_values = jsonencode({
        env = {
          ENABLE_PREFIX_DELEGATION = "true"
          WARM_PREFIX_TARGET       = "1"
        }
      })
    }
  }

  access_entries = merge(
    {
      for user in var.admin_iam_users : user => {
        principal_arn = "arn:aws:iam::${local.account_id}:user/${user}"
        policy_associations = {
          admin = {
            policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
          }
        }
      }
    },
    {
      # O plan da addons lê o estado dos releases do Helm, que fica em Secrets: leitura só, com Secrets.
      iac-plan = {
        principal_arn = "arn:aws:iam::${local.account_id}:role/${var.iac_plan_role_name}"
        policy_associations = {
          view = {
            policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSAdminViewPolicy"
          }
        }
      }
    },
  )
}

# A parte AWS do Karpenter. O controller é instalado na stage addons, na linha 1.15.x.
module "karpenter" {
  source = "github.com/fiap-hackathon-dclt/terraform-aws-modules//eks-karpenter?ref=v1.3.0"

  cluster_name      = module.eks.cluster_name
  oidc_provider_arn = module.eks.oidc_provider_arn
  oidc_provider_url = module.eks.oidc_provider_url
  region            = var.region

  create_ssm_parameters = true
  ssm_parameter_prefix  = "${local.ssm_prefix}/karpenter"
}
