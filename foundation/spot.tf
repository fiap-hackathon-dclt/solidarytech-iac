# O Karpenter não cria esta role, e sem ela nenhum nó spot nasce numa conta nova.
resource "aws_iam_service_linked_role" "spot" {
  aws_service_name = "spot.amazonaws.com"
}
