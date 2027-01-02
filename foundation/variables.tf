variable "region" {
  description = "Região AWS."
  type        = string
  default     = "us-east-1"
}

variable "dr_region" {
  description = "Região do DR: recebe o que precisa estar pronto antes de uma queda da Virgínia."
  type        = string
  default     = "us-east-2"
}

variable "project" {
  description = "Prefixo dos recursos: namespace do ECR, nome da role e do bucket do Thanos."
  type        = string
  default     = "solidarytech"
}

variable "github_org" {
  description = "Organização do GitHub dona dos repositórios."
  type        = string
  default     = "fiap-hackathon-dclt"
}

variable "microservices_repo" {
  description = "Repositório dos microsserviços, cuja esteira publica no ECR."
  type        = string
  default     = "solidarytech-microservices"
}

variable "microservices_oidc_sub_prefix" {
  description = "Prefixo da sub OIDC do repositório dos microsserviços, com os IDs. Obter com: gh api repos/<org>/<repo>/actions/oidc/customization/sub --jq .sub_claim_prefix"
  type        = string
  default     = "repo:fiap-hackathon-dclt@360785148/solidarytech-microservices@1470513803"

  validation {
    condition     = can(regex("^repo:${var.github_org}@[0-9]+/${var.microservices_repo}@[0-9]+$", var.microservices_oidc_sub_prefix))
    error_message = "O prefixo precisa ser o do repositório dos microsserviços, no formato repo:<org>@<id>/<repo>@<id>."
  }
}

variable "services" {
  description = "Serviços com repositório ECR, um por pasta do repositório dos microsserviços."
  type        = list(string)
  default = [
    "ngo-service",
    "donation-service",
    "volunteer-service",
    "analytics-service",
    "aiops-service",
  ]
}

variable "github_token_parameter" {
  description = "Parâmetro SecureString do SSM com o token do provider github."
  type        = string
  default     = "/solidarytech/github/terraform-token"
}

variable "gitops_deploy_key_parameter" {
  description = "Parâmetro SecureString do SSM com a chave privada da deploy key do repositório GitOps, gerado pelo bootstrap."
  type        = string
  default     = "/solidarytech/github/gitops-deploy-key"
}

variable "domain" {
  description = "Subdomínio do projeto, delegado a partir do vitaolabs.com.br (ADR 0051)."
  type        = string
  default     = "solidarytech.vitaolabs.com.br"
}

variable "hosts" {
  description = "Hosts expostos sob o domínio, um certificado para cada (ADR 0051)."
  type        = set(string)
  default     = ["api", "grafana", "argocd"]
}

variable "credito_baixo_usd" {
  description = "Saldo de crédito, em dólares, a partir do qual o aviso no Slack chama o canal. A folga cobre o gasto do dia, que a AWS mostra com atraso."
  type        = number
  default     = 20
}
