variable "region" {
  description = "Região AWS."
  type        = string
  default     = "us-east-1"
}

variable "project" {
  description = "Prefixo dos recursos: namespace do ECR, nome da role e do bucket de relatórios."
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

variable "services" {
  description = "Serviços com repositório ECR, um por pasta do repositório dos microsserviços."
  type        = list(string)
  default = [
    "ngo-service",
    "donation-service",
    "volunteer-service",
    "analytics-service",
  ]
}

variable "github_token_parameter" {
  description = "Parâmetro SecureString do SSM com o token do provider github."
  type        = string
  default     = "/solidarytech/github/terraform-token"
}
