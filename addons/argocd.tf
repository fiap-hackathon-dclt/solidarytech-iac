# Senha fixa, gravada à mão no SSM e fora de qualquer stage destruída (ADR 0025).
data "aws_ssm_parameter" "argocd_admin_password" {
  name = "/${var.project}/argocd/admin-password"
}

# A allowlist nasce no foundation (ADR 0053); aqui só o ID, achado pelo nome.
data "aws_ec2_managed_prefix_list" "allowlist" {
  name = "${var.project}-allowlist"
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
    # Os links do Argo CD e o host do Ingress saem daqui.
    global = { domain = "argocd.${local.infra["dns-domain"]}" }

    configs = {
      # O ALB termina o TLS; atrás dele, o Argo CD fala HTTP (ADR 0051, E7).
      params = { "server.insecure" = true }
      secret = {
        # Data fixa: com ela variando, o Argo CD derrubaria as sessões a cada apply.
        argocdServerAdminPasswordMtime = "2026-01-01T00:00:00Z"
      }
    }

    server = {
      ingress = {
        enabled          = true
        ingressClassName = "alb"
        annotations = {
          "alb.ingress.kubernetes.io/group.name"                  = "solidarytech"
          "alb.ingress.kubernetes.io/group.order"                 = "50"
          "alb.ingress.kubernetes.io/scheme"                      = "internet-facing"
          "alb.ingress.kubernetes.io/target-type"                 = "ip"
          "alb.ingress.kubernetes.io/listen-ports"                = "[{\"HTTP\": 80}, {\"HTTPS\": 443}]"
          "alb.ingress.kubernetes.io/ssl-redirect"                = "443"
          "alb.ingress.kubernetes.io/security-group-prefix-lists" = data.aws_ec2_managed_prefix_list.allowlist.id
          "alb.ingress.kubernetes.io/healthcheck-path"            = "/healthz"
        }
      }
      # Painel do Argo Rollouts dentro do Argo CD: o avulso não tem login.
      volumes = [{
        name = "extensions"
        image = {
          reference  = "ghcr.io/argoproj-labs/rollout-extension:v0.4.5@sha256:f476ff9686da980733c95e6d87e18d9c4957ed7d6f6a92ca77f03906c7d92f01"
          pullPolicy = "IfNotPresent"
        }
      }]
      volumeMounts = [{
        name      = "extensions"
        mountPath = "/tmp/extensions"
      }]
    }
  })]

  set_sensitive = [{
    name  = "configs.secret.argocdServerAdminPassword"
    value = terraform_data.argocd_admin_bcrypt.output
  }]

  # O Ingress passa pelo webhook do LB Controller: sem ele pronto, o apply da manhã falharia.
  depends_on = [helm_release.aws_lb_controller]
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
