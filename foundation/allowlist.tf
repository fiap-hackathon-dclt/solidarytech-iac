# A allowlist do ALB: as entradas vêm do scripts/liberar-ip.sh e saem a cada destroy (ADR 0053).
resource "aws_ec2_managed_prefix_list" "allowlist" {
  name           = "${var.project}-allowlist"
  address_family = "IPv4"
  max_entries    = 20

  # Os IPs entram pelo script; o Terraform não remove o que ele acrescentou.
  lifecycle {
    ignore_changes = [entry]
  }
}
