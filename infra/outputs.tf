output "cluster_name" {
  description = "Nome do cluster. Para o kubectl: aws eks update-kubeconfig --name <valor>."
  value       = module.eks.cluster_name
}

output "ssm_prefix" {
  description = "Prefixo dos parâmetros SSM com os identificadores desta stage."
  value       = local.ssm_prefix
}

output "donations_queue_url" {
  description = "URL da fila de doações."
  value       = module.sqs_donations.queue_url
}

output "service_role_arns" {
  description = "Role IRSA de cada serviço, para a anotação da service account."
  value       = { for k, m in module.irsa_service : k => m.role_arn }
}
