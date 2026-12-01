# O caller dos microsserviços lê como ${{ vars.AWS_ROLE_ARN }}.
resource "github_actions_variable" "ci_role_arn" {
  repository    = var.microservices_repo
  variable_name = "AWS_ROLE_ARN"
  value         = aws_iam_role.ci.arn
}
