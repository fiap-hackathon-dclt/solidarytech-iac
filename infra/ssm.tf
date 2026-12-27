# Identificadores lidos pela stage addons e pelo GitOps. Nada aqui é segredo: tipo String.
locals {
  ssm_exports = {
    "cluster-name"                    = { value = module.eks.cluster_name, description = "Nome do cluster EKS. Lido pelo eks-cleanup do destroy e pela stage addons." }
    "cluster-endpoint"                = { value = module.eks.cluster_endpoint, description = "Endpoint do control plane." }
    "oidc-provider-arn"               = { value = module.eks.oidc_provider_arn, description = "ARN do OIDC provider do cluster, para novas roles IRSA." }
    "oidc-provider-url"               = { value = module.eks.oidc_provider_url, description = "URL do issuer OIDC do cluster." }
    "vpc-id"                          = { value = module.vpc.vpc_id, description = "VPC do cluster." }
    "app-namespace"                   = { value = var.app_namespace, description = "Namespace dos microsserviços, preso à trust das roles IRSA." }
    "donations-queue-url"             = { value = module.sqs_donations.queue_url, description = "Fila de doações: produzida pelo donation-service, consumida pelo analytics-service." }
    "donations-dlq-url"               = { value = module.sqs_donations.dlq_url, description = "DLQ da fila de doações." }
    "volunteers-table"                = { value = module.dynamodb_volunteers.table_name, description = "Tabela do volunteer-service." }
    "analytics-table"                 = { value = module.dynamodb_analytics.table_name, description = "Tabela do analytics-service." }
    "reports-bucket"                  = { value = module.s3_reports.bucket_id, description = "Bucket dos relatórios dos scanners (ADR 0019)." }
    "reports-queue-url"               = { value = module.sqs_reports.queue_url, description = "Fila avisada a cada relatório novo." }
    "aiops-topic-arn"                 = { value = aws_sns_topic.aiops_alerts.arn, description = "Tópico em que o Grafana e o Datadog publicam os alertas graves (ADR 0100)." }
    "aiops-queue-url"                 = { value = module.sqs_aiops.queue_url, description = "Fila que o KEDA vigia para ligar o aiops-service." }
    "rds-ngo-secret-name"             = { value = module.rds_secret["ngo"].secret_name, description = "Segredo com a DATABASE_URL do ngo-service." }
    "rds-donation-secret-name"        = { value = module.rds_secret["donation"].secret_name, description = "Segredo com a DATABASE_URL do donation-service." }
    "irsa/aws-lb-controller-role-arn" = { value = module.lb_controller.role_arn, description = "Role IRSA do AWS Load Balancer Controller." }
    "dns-domain"                      = { value = var.domain, description = "Zona do projeto: filtro do external-dns." }
    "dns-zone-id"                     = { value = data.aws_route53_zone.project.zone_id, description = "ID da zona do projeto: filtro do external-dns." }
  }
}

resource "aws_ssm_parameter" "exports" {
  for_each = local.ssm_exports

  name        = "${local.ssm_prefix}/${each.key}"
  description = each.value.description
  type        = "String"
  value       = each.value.value
}
