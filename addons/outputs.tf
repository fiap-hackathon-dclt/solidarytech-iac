output "argocd_namespace" {
  description = "Namespace do Argo CD. Acesso: kubectl port-forward svc/argocd-server -n argocd 8080:443."
  value       = helm_release.argocd.namespace
}

output "argocd_admin_password_parameter" {
  description = "Parâmetro SSM com a senha do usuário admin do Argo CD."
  value       = data.aws_ssm_parameter.argocd_admin_password.name
}
