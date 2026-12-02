resource "helm_release" "metrics_server" {
  name       = "metrics-server"
  namespace  = "kube-system"
  repository = "https://kubernetes-sigs.github.io/metrics-server"
  chart      = "metrics-server"
  version    = var.metrics_server_chart_version

  wait    = true
  timeout = 600
}

# O nome da namespace e da service account estão presos à trust da role IRSA criada na infra.
resource "helm_release" "external_secrets" {
  name             = "external-secrets"
  namespace        = "external-secrets"
  create_namespace = true
  repository       = "https://charts.external-secrets.io"
  chart            = "external-secrets"
  version          = var.external_secrets_chart_version

  wait    = true
  timeout = 600

  values = [yamlencode({
    installCRDs = true
    serviceAccount = {
      name        = "external-secrets"
      annotations = { "eks.amazonaws.com/role-arn" = local.infra["irsa/external-secrets-role-arn"] }
    }
  })]
}

# O ponto de leitura único dos segredos solidarytech/* no Secrets Manager.
resource "helm_release" "cluster_secret_store" {
  name      = "cluster-secret-store"
  namespace = helm_release.external_secrets.namespace
  chart     = "${path.module}/charts/cluster-secret-store"

  values = [yamlencode({
    region             = var.region
    serviceAccountName = "external-secrets"
    namespace          = helm_release.external_secrets.namespace
  })]
}

resource "helm_release" "keda" {
  name             = "keda"
  namespace        = "keda"
  create_namespace = true
  repository       = "https://kedacore.github.io/charts"
  chart            = "keda"
  version          = var.keda_chart_version

  wait    = true
  timeout = 600

  values = [yamlencode({
    serviceAccount = {
      operator = {
        name        = "keda-operator"
        annotations = { "eks.amazonaws.com/role-arn" = local.infra["irsa/keda-role-arn"] }
      }
    }
  })]

  depends_on = [helm_release.metrics_server]
}
