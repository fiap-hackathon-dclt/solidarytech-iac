variable "region" {
  description = "Região AWS do cluster."
  type        = string
  default     = "us-east-1"
}

variable "project" {
  description = "Prefixo dos recursos e dos parâmetros SSM."
  type        = string
  default     = "solidarytech"
}

# ── Versões dos charts ────────────────────────────────────────────────────────

variable "argocd_chart_version" {
  description = "Versão do chart argo-cd."
  type        = string
  default     = "10.20.4"
}

variable "argocd_apps_chart_version" {
  description = "Versão do chart argocd-apps, que cria a root application."
  type        = string
  default     = "2.0.10"
}

variable "external_secrets_chart_version" {
  description = "Versão do chart external-secrets. A partir da 0.17 a API é external-secrets.io/v1."
  type        = string
  default     = "2.15.0"
}

variable "keda_chart_version" {
  description = "Versão do chart keda."
  type        = string
  default     = "2.21.1"
}

variable "metrics_server_chart_version" {
  description = "Versão do chart metrics-server."
  type        = string
  default     = "3.14.0"
}

variable "karpenter_chart_version" {
  description = "Versão do chart do Karpenter. O EKS 1.37 exige a linha 1.15.x; a policy do módulo eks-karpenter acompanha a 1.15.3."
  type        = string
  default     = "1.15.3"
}

variable "aws_lb_controller_chart_version" {
  description = "Chart do AWS Load Balancer Controller. A partir da v3, a versão do chart é a do controller; a policy da role acompanha a 3.8.0 (desafio 0035)."
  type        = string
  default     = "3.8.0"
}

variable "external_dns_chart_version" {
  description = "Chart do external-dns (app 0.24.0)."
  type        = string
  default     = "1.24.0"
}

# ── GitOps ────────────────────────────────────────────────────────────────────

variable "gitops_repo_url" {
  description = "Repositório que o Argo CD observa. Público: sem credencial."
  type        = string
  default     = "https://github.com/fiap-hackathon-dclt/solidarytech-gitops.git"
}

variable "gitops_repo_revision" {
  description = "Branch que o Argo CD sincroniza."
  type        = string
  default     = "main"
}

variable "gitops_root_path" {
  description = "Pasta das Applications no repositório GitOps (app of apps)."
  type        = string
  default     = "applications"
}

# ── Karpenter ─────────────────────────────────────────────────────────────────

variable "karpenter_capacity_types" {
  description = "Capacidade dos nós que o Karpenter sobe. Só spot: a base on-demand é o node group fixo."
  type        = list(string)
  default     = ["spot"]
}

variable "karpenter_instance_categories" {
  description = "Famílias de instância que o Karpenter pode escolher."
  type        = list(string)
  default     = ["t", "m", "c"]
}

variable "karpenter_cpu_limit" {
  description = "Teto de vCPU somado dos nós do Karpenter: é o teto de custo."
  type        = number
  default     = 16
}
