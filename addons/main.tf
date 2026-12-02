# Identificadores que a stage infra exporta no SSM.
data "aws_ssm_parameter" "infra" {
  for_each = toset([
    "irsa/external-secrets-role-arn",
    "irsa/keda-role-arn",
    "karpenter/controller-role-arn",
    "karpenter/node-role-name",
    "karpenter/interruption-queue-name",
  ])

  name = "${local.ssm_prefix}/${each.key}"
}

locals {
  cluster_name = data.aws_eks_cluster.this.name
  infra        = { for k, p in data.aws_ssm_parameter.infra : k => nonsensitive(p.value) }
}
