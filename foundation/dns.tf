# Zona só do subdomínio do projeto; a Hostinger delega para ela com 4 registros NS (ADR 0051).
resource "aws_route53_zone" "project" {
  name    = var.domain
  comment = "SolidaryTech: delegada a partir do vitaolabs.com.br na Hostinger"
}

# Curinga: api., grafana. e argocd. usam o mesmo certificado.
resource "aws_acm_certificate" "wildcard" {
  domain_name       = "*.${var.domain}"
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}

# Sem aws_acm_certificate_validation: o apply não espera a delegação; a AWS valida sozinha em até 72 h.
resource "aws_route53_record" "cert_validation" {
  for_each = {
    for o in aws_acm_certificate.wildcard.domain_validation_options : o.domain_name => o
  }

  zone_id = aws_route53_zone.project.zone_id
  name    = each.value.resource_record_name
  type    = each.value.resource_record_type
  records = [each.value.resource_record_value]
  ttl     = 300
}
