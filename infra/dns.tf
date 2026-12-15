# A zona nasce no foundation, que nunca é destruído (ADR 0051); aqui só é lida pelo nome.
data "aws_route53_zone" "project" {
  name         = var.domain
  private_zone = false
}
