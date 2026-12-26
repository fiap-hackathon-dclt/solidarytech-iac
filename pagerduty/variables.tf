variable "region" {
  description = "Região AWS do token e do segredo com as chaves."
  type        = string
  default     = "us-east-1"
}

variable "project" {
  description = "Prefixo do parâmetro do token e do segredo com as chaves."
  type        = string
  default     = "solidarytech"
}
