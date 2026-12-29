# O caller dos microsserviços lê como ${{ vars.AWS_ROLE_ARN }}.
resource "github_actions_variable" "ci_role_arn" {
  repository    = var.microservices_repo
  variable_name = "AWS_ROLE_ARN"
  value         = aws_iam_role.ci.arn
}

# O CD monta o image.repository com ela: <registry>/solidarytech/<serviço>.
resource "github_actions_variable" "ecr_registry" {
  repository    = var.microservices_repo
  variable_name = "ECR_REGISTRY"
  value         = module.ecr.registry_url
}

# As esteiras dos serviços gravam aqui os relatórios que vão para o DefectDojo.
resource "github_actions_variable" "reports_bucket" {
  repository    = var.microservices_repo
  variable_name = "REPORTS_BUCKET"
  value         = local.reports_bucket
}
