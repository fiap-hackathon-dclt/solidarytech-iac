output "argocd_namespace" {
  description = "Namespace do Argo CD."
  value       = helm_release.argocd.namespace
}

output "argocd_admin_password_parameter" {
  description = "Parâmetro SSM com a senha do usuário admin do Argo CD."
  value       = data.aws_ssm_parameter.argocd_admin_password.name
}
