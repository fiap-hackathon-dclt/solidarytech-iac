# Sem a ativação, a tag fica no recurso, mas não aparece no relatório de custo.
resource "aws_ce_cost_allocation_tag" "obrigatorias" {
  for_each = toset(["Project", "Environment", "CostCenter"])

  tag_key = each.key
  status  = "Active"
}
