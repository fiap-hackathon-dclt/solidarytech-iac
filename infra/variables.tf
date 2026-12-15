variable "region" {
  description = "Região AWS. Parâmetro desde o início para a mesma composição subir na região de DR (ADR 0003)."
  type        = string
  default     = "us-east-1"
}

variable "project" {
  description = "Prefixo dos recursos."
  type        = string
  default     = "solidarytech"
}

# ── Rede ──────────────────────────────────────────────────────────────────────

variable "vpc_cidr" {
  description = "CIDR da VPC. A faixa 10.20.0.0/16 fica reservada para a região de DR."
  type        = string
  default     = "10.10.0.0/16"
}

variable "public_subnet_cidrs" {
  description = "Subnets públicas, uma por AZ. Abrigam o NAT e o ALB da exposição."
  type        = list(string)
  default     = ["10.10.0.0/24", "10.10.1.0/24"]
}

variable "private_subnet_cidrs" {
  description = "Subnets privadas, uma por AZ. Nós, pods e bancos."
  type        = list(string)
  default     = ["10.10.16.0/20", "10.10.32.0/20"]
}

# ── Cluster ───────────────────────────────────────────────────────────────────

variable "cluster_version" {
  description = "Versão do Kubernetes. A 1.37 exige o Karpenter 1.15.x na stage addons."
  type        = string
  default     = "1.37"
}

variable "admin_iam_arns" {
  description = "Usuários IAM com acesso de admin ao cluster, além da role da esteira, que o cria."
  type        = list(string)
  default = [
    "arn:aws:iam::762103020993:user/vitor.aws",
    "arn:aws:iam::762103020993:user/quebradas",
  ]
}

variable "node_instance_types" {
  description = "Tipos equivalentes do node group fixo (2 vCPU, 8 GB). Mais tipos, mais chance de achar capacidade."
  type        = list(string)
  default     = ["t3.large", "t3a.large", "m5.large", "m5a.large", "m6i.large"]
}

variable "node_desired_size" {
  description = "Nós desejados no node group fixo."
  type        = number
  default     = 2
}

variable "node_min_size" {
  description = "Mínimo de nós do node group fixo."
  type        = number
  default     = 2
}

variable "node_max_size" {
  description = "Máximo de nós do node group fixo. Acima do desejado para o ASG repor um nó sem ficar abaixo da capacidade."
  type        = number
  default     = 3
}

# ── Dados ─────────────────────────────────────────────────────────────────────

variable "rds_engine_version" {
  description = "Versão exata do PostgreSQL, a mesma do docker-compose local. Só com a major, o RDS usa a minor padrão, e não a mais nova (desafio 0016)."
  type        = string
  default     = "18.7"
}

variable "rds_instance_class" {
  description = "Classe das instâncias RDS."
  type        = string
  default     = "db.t4g.micro"
}

variable "rds_allocated_storage" {
  description = "Disco de cada instância RDS, em GB."
  type        = number
  default     = 20
}

variable "reports_retention_days" {
  description = "Dias até apagar os relatórios dos scanners."
  type        = number
  default     = 30
}

# ── Exposição ─────────────────────────────────────────────────────────────────

variable "domain" {
  description = "Zona do projeto, criada no foundation. Os hosts expostos ficam abaixo dela."
  type        = string
  default     = "solidarytech.vitaolabs.com.br"
}

# ── Pods ──────────────────────────────────────────────────────────────────────

variable "app_namespace" {
  description = "Namespace dos microsserviços. Precisa bater com o solidarytech-gitops."
  type        = string
  default     = "solidarytech"
}

variable "iac_plan_role_name" {
  description = "Role de plan criada pelo bootstrap, que precisa ler os segredos ao reler o state."
  type        = string
  default     = "solidarytech-iac-plan"
}
