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
  description = "Servidores de nome da zona: viram 4 registros NS do nome solidarytech na Cloudflare."
  value       = aws_route53_zone.project.name_servers
}

output "allowlist_prefix_list_id" {
  description = "Prefix list da allowlist: o ID vai no values do chart base do gitops (ADR 0053)."
  value       = aws_ec2_managed_prefix_list.allowlist.id
}

output "thanos_bucket_name" {
  description = "Bucket do histórico do Thanos: vai na configuração de object storage do gitops (ADR 0056)."
  value       = module.s3_thanos.bucket_id
}

output "allowlist_ohio_prefix_list_id" {
  description = "Prefix list da allowlist de Ohio: o ID vai no arquivo de Ohio do gitops (ADR 0128)."
  value       = aws_ec2_managed_prefix_list.allowlist_ohio.id
}
