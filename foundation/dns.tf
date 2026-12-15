# Zona só do subdomínio do projeto; a Cloudflare delega para ela com 4 registros NS (ADR 0052).
resource "aws_route53_zone" "project" {
  name    = var.domain
  comment = "SolidaryTech: delegada a partir do vitaolabs.com.br na Cloudflare"
}

# Um certificado por host, sem curinga: um host novo não recria os que o ALB já usa (desafio 0033).
resource "aws_acm_certificate" "host" {
  for_each = var.hosts

  domain_name       = "${each.key}.${var.domain}"
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}

# Sem aws_acm_certificate_validation: o apply não espera a delegação; a AWS valida sozinha em até 72 h.
resource "aws_route53_record" "cert_validation" {
  for_each = {
    for host, cert in aws_acm_certificate.host : host => one(cert.domain_validation_options)
  }

  zone_id = aws_route53_zone.project.zone_id
  name    = each.value.resource_record_name
  type    = each.value.resource_record_type
  records = [each.value.resource_record_value]
  ttl     = 300
}
