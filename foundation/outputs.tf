output "registry_url" {
  description = "URL base do registry, alvo do docker login."
  value       = module.ecr.registry_url
}

output "repository_urls" {
  description = "URL de cada repositório, por serviço. Vai no image.repository dos values do GitOps."
  value       = module.ecr.repository_urls
}

output "ci_role_arn" {
  description = "Role da esteira dos microsserviços, publicada como variable AWS_ROLE_ARN no GitHub."
  value       = aws_iam_role.ci.arn
}

output "dns_name_servers" {
  description = "Servidores de nome da zona: viram 4 registros NS do nome solidarytech na Hostinger."
  value       = aws_route53_zone.project.name_servers
}
