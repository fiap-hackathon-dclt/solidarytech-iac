# Senha fixa, gravada à mão no SSM e fora de qualquer stage destruída (ADR 0025).
data "aws_ssm_parameter" "argocd_admin_password" {
  name = "/${var.project}/argocd/admin-password"
}

# O bcrypt sorteia um salt a cada chamada; guardado aqui, o hash só muda quando a senha muda.
resource "terraform_data" "argocd_admin_bcrypt" {
  input            = bcrypt(data.aws_ssm_parameter.argocd_admin_password.value)
  triggers_replace = sha256(data.aws_ssm_parameter.argocd_admin_password.value)

  lifecycle {
    ignore_changes = [input]
  }
}

resource "helm_release" "argocd" {
  name             = "argocd"
  namespace        = "argocd"
  create_namespace = true
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  version          = var.argocd_chart_version

  wait    = true
  timeout = 900

  values = [yamlencode({
    configs = {
      secret = {
        # Data fixa: com ela variando, o Argo CD derrubaria as sessões a cada apply.
        argocdServerAdminPasswordMtime = "2026-01-01T00:00:00Z"
      }
    }
  })]

  set_sensitive = [{
    name  = "configs.secret.argocdServerAdminPassword"
    value = terraform_data.argocd_admin_bcrypt.output
  }]
}

# App of apps: tudo o que estiver em applications/ no repositório GitOps entra no cluster.
resource "helm_release" "argocd_apps" {
  name       = "argocd-apps"
  namespace  = helm_release.argocd.namespace
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argocd-apps"
  version    = var.argocd_apps_chart_version

  values = [yamlencode({
    applications = {
      root = {
        namespace = helm_release.argocd.namespace
        project   = "default"
        source = {
          repoURL        = var.gitops_repo_url
          targetRevision = var.gitops_repo_revision
          path           = var.gitops_root_path
        }
        destination = {
          server    = "https://kubernetes.default.svc"
          namespace = helm_release.argocd.namespace
        }
        syncPolicy = {
          automated   = { prune = true, selfHeal = true }
          syncOptions = ["CreateNamespace=true"]
        }
      }
    }
  })]
}
