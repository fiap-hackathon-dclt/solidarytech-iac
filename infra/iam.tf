# Uma role por serviço, só com as chamadas que o código faz. O ngo-service não fala com a AWS.

data "aws_iam_policy_document" "donation" {
  statement {
    sid       = "PublicaDoacao"
    actions   = ["sqs:SendMessage"]
    resources = [module.sqs_donations.queue_arn]
  }
}

data "aws_iam_policy_document" "analytics" {
  statement {
    sid       = "ConsomeDoacoes"
    actions   = ["sqs:ReceiveMessage", "sqs:DeleteMessage"]
    resources = [module.sqs_donations.queue_arn]
  }

  # A TransactWriteItems exige a permissão de cada operação dentro dela (Put e Update).
  statement {
    sid       = "SomaTotais"
    actions   = ["dynamodb:PutItem", "dynamodb:UpdateItem", "dynamodb:Query"]
    resources = [module.dynamodb_analytics.table_arn]
  }
}

data "aws_iam_policy_document" "volunteer" {
  statement {
    sid       = "CadastraEListaVoluntarios"
    actions   = ["dynamodb:PutItem", "dynamodb:Scan"]
    resources = [module.dynamodb_volunteers.table_arn]
  }
}

locals {
  service_policies = {
    donation-service  = data.aws_iam_policy_document.donation.json
    analytics-service = data.aws_iam_policy_document.analytics.json
    volunteer-service = data.aws_iam_policy_document.volunteer.json
  }
}

module "irsa_service" {
  source   = "github.com/fiap-hackathon-dclt/terraform-aws-modules//iam-irsa?ref=v1.3.0"
  for_each = local.service_policies

  name              = "role-eks-${var.project}-${each.key}"
  oidc_provider_arn = module.eks.oidc_provider_arn
  oidc_provider_url = module.eks.oidc_provider_url

  namespace        = var.app_namespace
  service_accounts = [each.key]

  inline_policies = { app = each.value }

  create_ssm_parameter = true
  ssm_parameter_name   = "${local.ssm_prefix}/irsa/${each.key}-role-arn"
}

# ── Plataforma ────────────────────────────────────────────────────────────────

# KEDA só lê o tamanho das filas (ADR 0020).
data "aws_iam_policy_document" "keda" {
  statement {
    sid       = "TamanhoDasFilas"
    actions   = ["sqs:GetQueueAttributes"]
    resources = [module.sqs_donations.queue_arn, module.sqs_reports.queue_arn]
  }
}

module "irsa_keda" {
  source = "github.com/fiap-hackathon-dclt/terraform-aws-modules//iam-irsa?ref=v1.3.0"

  name              = "role-eks-${var.project}-keda"
  oidc_provider_arn = module.eks.oidc_provider_arn
  oidc_provider_url = module.eks.oidc_provider_url

  namespace        = "keda"
  service_accounts = ["keda-operator"]

  inline_policies = { sqs = data.aws_iam_policy_document.keda.json }

  create_ssm_parameter = true
  ssm_parameter_name   = "${local.ssm_prefix}/irsa/keda-role-arn"
}

data "aws_iam_policy_document" "external_secrets" {
  statement {
    sid = "LeSegredosDoProjeto"
    actions = [
      "secretsmanager:GetSecretValue",
      "secretsmanager:DescribeSecret",
      "secretsmanager:ListSecretVersionIds",
    ]
    resources = ["arn:aws:secretsmanager:${var.region}:${local.account_id}:secret:${var.project}/*"]
  }

  statement {
    sid       = "DecifraComAChaveDosSegredos"
    actions   = ["kms:Decrypt", "kms:DescribeKey"]
    resources = [aws_kms_key.app_secrets.arn]
  }
}

module "irsa_external_secrets" {
  source = "github.com/fiap-hackathon-dclt/terraform-aws-modules//iam-irsa?ref=v1.3.0"

  name              = "role-eks-${var.project}-external-secrets"
  oidc_provider_arn = module.eks.oidc_provider_arn
  oidc_provider_url = module.eks.oidc_provider_url

  namespace        = "external-secrets"
  service_accounts = ["external-secrets"]

  inline_policies = { secretsmanager = data.aws_iam_policy_document.external_secrets.json }

  create_ssm_parameter = true
  ssm_parameter_name   = "${local.ssm_prefix}/irsa/external-secrets-role-arn"
}

# Policy oficial da v3.8.0 do controller, mantida no módulo (desafio 0035).
module "lb_controller" {
  source = "github.com/fiap-hackathon-dclt/terraform-aws-modules//eks-aws-lb-controller?ref=v1.3.0"

  cluster_name      = module.eks.cluster_name
  oidc_provider_arn = module.eks.oidc_provider_arn
  oidc_provider_url = module.eks.oidc_provider_url
  vpc_id            = module.vpc.vpc_id
  role_name         = "role-eks-${var.project}-aws-lb-controller"
}

# O external-dns só escreve na zona do projeto; listar zonas não aceita recurso específico.
data "aws_iam_policy_document" "external_dns" {
  statement {
    sid       = "RegistrosDaZonaDoProjeto"
    actions   = ["route53:ChangeResourceRecordSets", "route53:ListResourceRecordSets", "route53:ListTagsForResources"]
    resources = [data.aws_route53_zone.project.arn]
  }

  statement {
    sid       = "DescobreAZona"
    actions   = ["route53:ListHostedZones"]
    resources = ["*"]
  }
}

module "irsa_external_dns" {
  source = "github.com/fiap-hackathon-dclt/terraform-aws-modules//iam-irsa?ref=v1.3.0"

  name              = "role-eks-${var.project}-external-dns"
  oidc_provider_arn = module.eks.oidc_provider_arn
  oidc_provider_url = module.eks.oidc_provider_url

  namespace        = "external-dns"
  service_accounts = ["external-dns"]

  inline_policies = { route53 = data.aws_iam_policy_document.external_dns.json }

  create_ssm_parameter = true
  ssm_parameter_name   = "${local.ssm_prefix}/irsa/external-dns-role-arn"
}

# ── Esteira ───────────────────────────────────────────────────────────────────

# O plan relê o valor dos segredos que esta stage criou. A senha já está no state, que essa role lê.
# E o plan da addons baixa o chart do Karpenter do ECR público, que exige um token de serviço.
data "aws_iam_policy_document" "plan_reads" {
  source_policy_documents = [data.aws_iam_policy_document.external_secrets.json]

  # Sem condição: o ECR público não manda o sts:AWSServiceName, e a condição negava o token (desafio 0019).
  statement {
    sid       = "TokenDoEcrPublico"
    actions   = ["sts:GetServiceBearerToken"]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "plan_reads_secrets" {
  name   = "le-segredos-da-infra"
  role   = var.iac_plan_role_name
  policy = data.aws_iam_policy_document.plan_reads.json
}
