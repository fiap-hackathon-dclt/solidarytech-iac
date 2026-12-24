variable "region" {
  description = "Região AWS do segredo com a conta do Datadog."
  type        = string
  default     = "us-east-1"
}

variable "project" {
  description = "Prefixo do segredo e valor da tag project nos monitores."
  type        = string
  default     = "solidarytech"
}

variable "environment" {
  description = "Ambiente, igual à tag env que os serviços mandam ao Datadog."
  type        = string
  default     = "prod"
}
