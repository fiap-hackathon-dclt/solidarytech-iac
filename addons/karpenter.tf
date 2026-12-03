resource "helm_release" "karpenter" {
  name       = "karpenter"
  namespace  = "kube-system"
  repository = "oci://public.ecr.aws/karpenter"
  chart      = "karpenter"
  version    = var.karpenter_chart_version

  wait    = true
  timeout = 600

  values = [yamlencode({
    settings = {
      clusterName       = local.cluster_name
      interruptionQueue = local.infra["karpenter/interruption-queue-name"]
    }
    serviceAccount = {
      name        = "karpenter"
      annotations = { "eks.amazonaws.com/role-arn" = local.infra["karpenter/controller-role-arn"] }
    }
    replicas = 1
    # No node group fixo: o controller não pode rodar num nó que ele mesmo pode remover.
    nodeSelector = {
      "kubernetes.io/os" = "linux"
      role               = "baseline"
    }
  })]
}

resource "helm_release" "karpenter_resources" {
  name      = "karpenter-resources"
  namespace = "kube-system"
  chart     = "${path.module}/charts/karpenter-resources"

  values = [yamlencode({
    clusterName        = local.cluster_name
    nodeRole           = local.infra["karpenter/node-role-name"]
    capacityTypes      = var.karpenter_capacity_types
    instanceCategories = var.karpenter_instance_categories
    cpuLimit           = var.karpenter_cpu_limit
    tags = {
      Project     = "SolidaryTech"
      Environment = "Production"
      CostCenter  = "NGO-Core"
    }
  })]

  depends_on = [helm_release.karpenter]
}
