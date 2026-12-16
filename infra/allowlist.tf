# A allowlist nasce no foundation (ADR 0053); aqui só o ID, achado pelo nome.
data "aws_ec2_managed_prefix_list" "allowlist" {
  name = "${var.project}-allowlist"
}

# O IP do NAT do dia, para o gerador de tráfego chamar a API pela URL pública (ADRs 0054 e 0055).
resource "aws_ec2_managed_prefix_list_entry" "nat" {
  prefix_list_id = data.aws_ec2_managed_prefix_list.allowlist.id
  # one() falha no plan se houver mais de um NAT; sensitive() tira o IP do diff, mas o ID ainda o mostra (desafio 0037).
  cidr        = sensitive("${one(module.vpc.nat_public_ips)}/32")
  description = "infra: NAT do trafego sintetico"
}
