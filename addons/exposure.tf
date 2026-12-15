# A role IRSA nasce na infra, presa a kube-system/aws-load-balancer-controller (ADR 0051).
resource "helm_release" "aws_lb_controller" {
  name       = "aws-load-balancer-controller"
  namespace  = "kube-system"
  repository = "https://aws.github.io/eks-charts"
  chart      = "aws-load-balancer-controller"
  version    = var.aws_lb_controller_chart_version

  wait    = true
  timeout = 600

  values = [yamlencode({
    clusterName = local.cluster_name
    region      = var.region
    vpcId       = local.infra["vpc-id"]

    serviceAccount = {
      name        = "aws-load-balancer-controller"
      annotations = { "eks.amazonaws.com/role-arn" = local.infra["irsa/aws-lb-controller-role-arn"] }
    }

    # Só Ingress: sem o webhook de Service, outros charts não esperam o controller ficar pronto.
    enableServiceMutatorWebhook = false

    # A exposição usa Ingress (ADR 0051); a Gateway API vem ligada por padrão na v3.
    controllerConfig = { featureGates = { ALBGatewayAPI = false, NLBGatewayAPI = false } }
  })]
}

# Grava no Route 53 os hosts dos Ingress; a role só escreve na zona do projeto.
resource "helm_release" "external_dns" {
  name             = "external-dns"
  namespace        = "external-dns"
  create_namespace = true
  repository       = "https://kubernetes-sigs.github.io/external-dns"
  chart            = "external-dns"
  version          = var.external_dns_chart_version

  wait    = true
  timeout = 600

  values = [yamlencode({
    provider = { name = "aws" }
    sources  = ["ingress"]

    # sync apaga o registro quando o Ingress some; o TXT de dono protege o que não é dele.
    policy     = "sync"
    registry   = "txt"
    txtOwnerId = local.cluster_name

    domainFilters = [local.infra["dns-domain"]]
    extraArgs     = ["--zone-id-filter=${local.infra["dns-zone-id"]}"]

    serviceAccount = {
      name        = "external-dns"
      annotations = { "eks.amazonaws.com/role-arn" = local.infra["irsa/external-dns-role-arn"] }
    }
  })]
}
