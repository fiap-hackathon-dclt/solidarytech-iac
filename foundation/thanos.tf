# O histórico do Thanos (ADRs 0050 e 0056): no foundation, que nunca é destruído.
module "s3_thanos" {
  source = "github.com/fiap-hackathon-dclt/terraform-aws-modules//s3?ref=v1.3.0"

  bucket_name = "${var.project}-thanos-${data.aws_caller_identity.current.account_id}"
}
