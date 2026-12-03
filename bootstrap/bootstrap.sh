#!/usr/bin/env bash
# Bootstrap da SolidaryTech: o mínimo para o Terraform rodar pelo GitHub Actions.
# Idempotente: rodar de novo confere e corrige. Uso e detalhes no README.md ao lado.
set -euo pipefail

# Git Bash no Windows converte "/caminho" em "C:/Program Files/Git/caminho" antes de chegar ao aws.exe.
export MSYS_NO_PATHCONV=1

PROJECT="solidarytech"
GITHUB_ORG="fiap-hackathon-dclt"
IAC_REPO="solidarytech-iac"
GITOPS_REPO="solidarytech-gitops"
REGION="${AWS_REGION:-us-east-1}"
OIDC_HOST="token.actions.githubusercontent.com"
KMS_ALIAS="alias/${PROJECT}-iac-tfstate"
PLAN_ROLE="${PROJECT}-iac-plan"
APPLY_ROLE="${PROJECT}-iac-apply"
TOKEN_PARAM="/${PROJECT}/github/terraform-token"
ARGOCD_PARAM="/${PROJECT}/argocd/admin-password"
DEPLOY_KEY_PARAM="/${PROJECT}/github/gitops-deploy-key"
DEPLOY_KEY_TITLE="${PROJECT}-cd"
TAGS=(Project=SolidaryTech Environment=Production CostCenter=NGO-Core ManagedBy=bootstrap-script)

step() { printf '\n==> %s\n' "$*"; }
ok()   { printf '    %s\n' "$*"; }
die()  { printf '\nERRO: %s\n' "$*" >&2; exit 1; }
aws()  { command aws --region "$REGION" "$@"; }

IAM_TAGS=(); KMS_TAGS=(); S3_TAGSET=""
for t in "${TAGS[@]}"; do
  IAM_TAGS+=("Key=${t%%=*},Value=${t#*=}")
  KMS_TAGS+=("TagKey=${t%%=*},TagValue=${t#*=}")
  S3_TAGSET+="{Key=${t%%=*},Value=${t#*=}},"
done
S3_TAGSET="TagSet=[${S3_TAGSET%,}]"

# ---------------------------------------------------------------- 1. conferências
step "Conferindo ferramentas e acessos"
command -v aws >/dev/null || die "AWS CLI não encontrado"
command -v gh >/dev/null || die "GitHub CLI (gh) não encontrado"
command -v ssh-keygen >/dev/null || die "ssh-keygen não encontrado"
ACCOUNT=$(aws sts get-caller-identity --query Account --output text 2>/dev/null) \
  || die "sem credencial AWS válida: confira o AWS_PROFILE"
gh auth status >/dev/null 2>&1 || die "gh sem login: rode gh auth login"
gh repo view "${GITHUB_ORG}/${IAC_REPO}" >/dev/null 2>&1 || die "sem acesso a ${GITHUB_ORG}/${IAC_REPO}"
gh repo view "${GITHUB_ORG}/${GITOPS_REPO}" >/dev/null 2>&1 || die "sem acesso a ${GITHUB_ORG}/${GITOPS_REPO}"
# Organização nova nasce sem deploy keys (desafio 0020); desligar depois desativa as existentes.
[ "$(gh api "orgs/${GITHUB_ORG}" --jq .deploy_keys_enabled_for_repositories | tr -d '\r')" = "true" ] \
  || die "a org ${GITHUB_ORG} não permite deploy keys: um owner liga em Settings > Member privileges > Deploy keys"
# Repositório novo recebe a sub do token com os IDs da org e do repositório.
SUB_PREFIX=$(gh api "repos/${GITHUB_ORG}/${IAC_REPO}/actions/oidc/customization/sub" --jq '.sub_claim_prefix // empty' | tr -d '\r')
[ -n "$SUB_PREFIX" ] || die "não foi possível ler o prefixo da sub OIDC de ${GITHUB_ORG}/${IAC_REPO}"
BUCKET="${PROJECT}-iac-tfstate-${ACCOUNT}"
MASKED="****${ACCOUNT: -4}"
ok "conta ${MASKED}, região ${REGION}"

# ---------------------------------------------------------------- 2. chave KMS
step "Chave KMS do state"
KMS_ARN=$(aws kms describe-key --key-id "$KMS_ALIAS" --query KeyMetadata.Arn --output text 2>/dev/null || true)
if [ -z "$KMS_ARN" ]; then
  KMS_ARN=$(aws kms create-key --description "Terraform state - SolidaryTech" --tags "${KMS_TAGS[@]}" \
    --query KeyMetadata.Arn --output text)
  aws kms create-alias --alias-name "$KMS_ALIAS" --target-key-id "$KMS_ARN"
  ok "criada: ${KMS_ALIAS}"
else
  aws kms tag-resource --key-id "$KMS_ARN" --tags "${KMS_TAGS[@]}"
  ok "já existia: ${KMS_ALIAS}"
fi
aws kms enable-key-rotation --key-id "$KMS_ARN"

# ---------------------------------------------------------------- 3. bucket do state
step "Bucket do state"
if aws s3api head-bucket --bucket "$BUCKET" >/dev/null 2>&1; then
  ok "já existia: s3://${BUCKET}"
else
  if [ "$REGION" = "us-east-1" ]; then
    aws s3api create-bucket --bucket "$BUCKET" >/dev/null
  else
    aws s3api create-bucket --bucket "$BUCKET" --create-bucket-configuration "LocationConstraint=${REGION}" >/dev/null
  fi
  ok "criado: s3://${BUCKET}"
fi
aws s3api put-public-access-block --bucket "$BUCKET" --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
aws s3api put-bucket-versioning --bucket "$BUCKET" --versioning-configuration Status=Enabled
aws s3api put-bucket-encryption --bucket "$BUCKET" --server-side-encryption-configuration \
  "{\"Rules\":[{\"ApplyServerSideEncryptionByDefault\":{\"SSEAlgorithm\":\"aws:kms\",\"KMSMasterKeyID\":\"${KMS_ARN}\"},\"BucketKeyEnabled\":true}]}"
aws s3api put-bucket-lifecycle-configuration --bucket "$BUCKET" --lifecycle-configuration \
  '{"Rules":[{"ID":"expirar-versoes-antigas","Status":"Enabled","Filter":{},"NoncurrentVersionExpiration":{"NoncurrentDays":90},"AbortIncompleteMultipartUpload":{"DaysAfterInitiation":7}}]}' >/dev/null
aws s3api put-bucket-policy --bucket "$BUCKET" --policy \
  "{\"Version\":\"2012-10-17\",\"Statement\":[{\"Sid\":\"SomenteTLS\",\"Effect\":\"Deny\",\"Principal\":\"*\",\"Action\":\"s3:*\",\"Resource\":[\"arn:aws:s3:::${BUCKET}\",\"arn:aws:s3:::${BUCKET}/*\"],\"Condition\":{\"Bool\":{\"aws:SecureTransport\":\"false\"}}}]}"
aws s3api put-bucket-tagging --bucket "$BUCKET" --tagging "$S3_TAGSET"
ok "versionado, KMS, sem acesso público, só TLS, versões antigas expiram em 90 dias"

# ---------------------------------------------------------------- 4. OIDC do GitHub
step "Provedor OIDC do GitHub"
OIDC_ARN="arn:aws:iam::${ACCOUNT}:oidc-provider/${OIDC_HOST}"
if aws iam get-open-id-connect-provider --open-id-connect-provider-arn "$OIDC_ARN" >/dev/null 2>&1; then
  OIDC_STATUS="já existia, não alterado: é compartilhado com outros projetos da conta"
else
  aws iam create-open-id-connect-provider --url "https://${OIDC_HOST}" --client-id-list sts.amazonaws.com \
    --thumbprint-list 6938fd4d98bab03faadb97b34396831e3780aea1 1c58a3a8518e8759bf075b76b750d4f2df264fcd \
    --tags "${IAM_TAGS[@]}" >/dev/null
  OIDC_STATUS="criado"
fi
ok "$OIDC_STATUS"

# ---------------------------------------------------------------- 5. roles da esteira de IaC
step "Roles da esteira de IaC"
trust_policy() {
  local subs="" s
  for s in "$@"; do subs+="\"${SUB_PREFIX}:${s}\","; done
  printf '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Federated":"%s"},"Action":"sts:AssumeRoleWithWebIdentity","Condition":{"StringEquals":{"%s:aud":"sts.amazonaws.com","%s:sub":[%s]}}}]}' \
    "$OIDC_ARN" "$OIDC_HOST" "$OIDC_HOST" "${subs%,}"
}

ensure_role() {
  local name=$1 description=$2 trust
  shift 2
  trust=$(trust_policy "$@")
  if aws iam get-role --role-name "$name" >/dev/null 2>&1; then
    aws iam update-assume-role-policy --role-name "$name" --policy-document "$trust"
    ok "${name}: já existia, trust reescrita"
  else
    aws iam create-role --role-name "$name" --description "$description" \
      --assume-role-policy-document "$trust" --tags "${IAM_TAGS[@]}" >/dev/null
    ok "${name}: criada"
  fi
  aws iam tag-role --role-name "$name" --tags "${IAM_TAGS[@]}"
}

ensure_role "$PLAN_ROLE" "Terraform plan in pull requests of ${IAC_REPO}" "pull_request"
aws iam attach-role-policy --role-name "$PLAN_ROLE" --policy-arn arn:aws:iam::aws:policy/ReadOnlyAccess
aws iam put-role-policy --role-name "$PLAN_ROLE" --policy-name state-e-token --policy-document \
  "{\"Version\":\"2012-10-17\",\"Statement\":[
    {\"Sid\":\"ListarState\",\"Effect\":\"Allow\",\"Action\":\"s3:ListBucket\",\"Resource\":\"arn:aws:s3:::${BUCKET}\"},
    {\"Sid\":\"LerState\",\"Effect\":\"Allow\",\"Action\":\"s3:GetObject\",\"Resource\":\"arn:aws:s3:::${BUCKET}/*\"},
    {\"Sid\":\"GravarSoOLock\",\"Effect\":\"Allow\",\"Action\":[\"s3:PutObject\",\"s3:DeleteObject\"],\"Resource\":\"arn:aws:s3:::${BUCKET}/*.tflock\"},
    {\"Sid\":\"ChaveDoState\",\"Effect\":\"Allow\",\"Action\":[\"kms:Decrypt\",\"kms:Encrypt\",\"kms:GenerateDataKey\"],\"Resource\":\"${KMS_ARN}\"},
    {\"Sid\":\"TokenDoGitHub\",\"Effect\":\"Allow\",\"Action\":\"ssm:GetParameter\",\"Resource\":\"arn:aws:ssm:${REGION}:${ACCOUNT}:parameter${TOKEN_PARAM}\"}]}"

ensure_role "$APPLY_ROLE" "Terraform apply and destroy from main of ${IAC_REPO}" \
  "ref:refs/heads/main" "environment:production"
aws iam attach-role-policy --role-name "$APPLY_ROLE" --policy-arn arn:aws:iam::aws:policy/AdministratorAccess

PLAN_ARN=$(aws iam get-role --role-name "$PLAN_ROLE" --query Role.Arn --output text)
APPLY_ARN=$(aws iam get-role --role-name "$APPLY_ROLE" --query Role.Arn --output text)

# ---------------------------------------------------------------- 6. token do GitHub
step "Token do GitHub para o provider do Terraform"
if [ -n "${GITHUB_TERRAFORM_TOKEN:-}" ]; then
  aws ssm put-parameter --name "$TOKEN_PARAM" --type SecureString --key-id "$KMS_ARN" \
    --value "$GITHUB_TERRAFORM_TOKEN" --overwrite >/dev/null
  aws ssm add-tags-to-resource --resource-type Parameter --resource-id "$TOKEN_PARAM" --tags "${IAM_TAGS[@]}"
  TOKEN_STATUS="gravado"
elif aws ssm get-parameter --name "$TOKEN_PARAM" >/dev/null 2>&1; then
  TOKEN_STATUS="já existia"
else
  TOKEN_STATUS="pendente"
fi
ok "$TOKEN_STATUS"

# ---------------------------------------------------------------- 6b. senha do Argo CD
step "Senha do admin do Argo CD, lida pela stage addons"
if [ -n "${ARGOCD_ADMIN_PASSWORD:-}" ]; then
  aws ssm put-parameter --name "$ARGOCD_PARAM" --type SecureString --key-id "$KMS_ARN" \
    --value "$ARGOCD_ADMIN_PASSWORD" --overwrite >/dev/null
  aws ssm add-tags-to-resource --resource-type Parameter --resource-id "$ARGOCD_PARAM" --tags "${IAM_TAGS[@]}"
  ARGOCD_STATUS="gravada"
elif aws ssm get-parameter --name "$ARGOCD_PARAM" >/dev/null 2>&1; then
  ARGOCD_STATUS="já existia"
else
  ARGOCD_STATUS="pendente"
fi
ok "$ARGOCD_STATUS"

# ---------------------------------------------------------------- 6c. deploy key do GitOps
step "Deploy key do ${GITOPS_REPO}, usada pelo CD"
KEY_ID=$(gh api "repos/${GITHUB_ORG}/${GITOPS_REPO}/keys" \
  --jq ".[] | select(.title == \"${DEPLOY_KEY_TITLE}\") | .id" | tr -d '\r')
if [ -n "$KEY_ID" ] && [ -z "${ROTATE_DEPLOY_KEY:-}" ] \
   && aws ssm get-parameter --name "$DEPLOY_KEY_PARAM" >/dev/null 2>&1; then
  DEPLOY_KEY_STATUS="já existia"
else
  [ -z "$KEY_ID" ] || gh api -X DELETE "repos/${GITHUB_ORG}/${GITOPS_REPO}/keys/${KEY_ID}"
  KEY_DIR=$(mktemp -d)
  trap 'rm -rf "$KEY_DIR"' EXIT
  ssh-keygen -q -t ed25519 -N "" -C "$DEPLOY_KEY_TITLE" -f "${KEY_DIR}/key"
  # aws.exe e gh.exe não leem o /tmp do Git Bash; o cygpath só existe lá.
  KEY_FILE=$(cygpath -m "${KEY_DIR}/key" 2>/dev/null || printf '%s' "${KEY_DIR}/key")
  aws ssm put-parameter --name "$DEPLOY_KEY_PARAM" --type SecureString --key-id "$KMS_ARN" \
    --value "file://${KEY_FILE}" --overwrite >/dev/null
  aws ssm add-tags-to-resource --resource-type Parameter --resource-id "$DEPLOY_KEY_PARAM" --tags "${IAM_TAGS[@]}"
  gh repo deploy-key add "${KEY_FILE}.pub" --allow-write --title "$DEPLOY_KEY_TITLE" \
    --repo "${GITHUB_ORG}/${GITOPS_REPO}" >/dev/null
  rm -rf "$KEY_DIR"
  DEPLOY_KEY_STATUS="gerada e registrada"
fi
ok "$DEPLOY_KEY_STATUS"

# ---------------------------------------------------------------- 7. variables no GitHub
step "Variables do ${GITHUB_ORG}/${IAC_REPO}"
set_var() {
  gh variable set "$1" --repo "${GITHUB_ORG}/${IAC_REPO}" --body "$2" >/dev/null
  ok "$1"
}
set_var AWS_REGION "$REGION"
set_var TF_STATE_BUCKET "$BUCKET"
set_var TF_STATE_KMS_KEY_ARN "$KMS_ARN"
set_var AWS_IAC_PLAN_ROLE_ARN "$PLAN_ARN"
set_var AWS_IAC_APPLY_ROLE_ARN "$APPLY_ARN"

# ---------------------------------------------------------------- 8. resumo
LINE="=================================================================="
printf '\n%s\n Bootstrap concluído: conta %s, região %s\n%s\n' "$LINE" "$MASKED" "$REGION" "$LINE"
cat <<EOF
 Criado ou conferido (todos com as tags Project, Environment e CostCenter):
   state    s3://${BUCKET}
            KMS ${KMS_ALIAS}, versionado, lock nativo do Terraform
   oidc     ${OIDC_HOST}
            ${OIDC_STATUS}
   roles    ${PLAN_ROLE}   <- pull requests do ${IAC_REPO}, só leitura
            ${APPLY_ROLE}  <- push na main e environment production
            sub     ${SUB_PREFIX}:<contexto>
   github   5 variables em ${GITHUB_ORG}/${IAC_REPO}
            deploy key ${DEPLOY_KEY_TITLE}, com escrita, em ${GITHUB_ORG}/${GITOPS_REPO}

 PRÓXIMOS PASSOS
EOF

if [ "$TOKEN_STATUS" = "pendente" ]; then
  cat <<EOF
 1. [PENDENTE] Token do GitHub para o provider do Terraform
    a) Crie um token fine-grained em
       https://github.com/settings/personal-access-tokens/new
       Resource owner:  ${GITHUB_ORG}
       Repositórios:    solidarytech-microservices, solidarytech-iac, solidarytech-gitops
       Permissão:       Variables -> Read and write   (só esta)
       Expiração:       até o fim do hackathon. Anote a data: o plan quebra quando ela vencer
    b) Grave na AWS rodando o script de novo:
       GITHUB_TERRAFORM_TOKEN=<token> ./bootstrap.sh
EOF
else
  printf ' 1. [OK] Token do GitHub no SSM: %s\n' "$TOKEN_PARAM"
fi

if [ "$ARGOCD_STATUS" = "pendente" ]; then
  cat <<EOF
 1b. [PENDENTE] Senha do admin do Argo CD (a stage addons falha sem ela)
     ARGOCD_ADMIN_PASSWORD=<senha> ./bootstrap.sh
EOF
else
  printf ' 1b. [OK] Senha do Argo CD no SSM: %s\n' "$ARGOCD_PARAM"
fi

printf ' 1c. [OK] Deploy key do GitOps (%s), privada no SSM: %s\n' "$DEPLOY_KEY_STATUS" "$DEPLOY_KEY_PARAM"

cat <<EOF

 2. Para rodar o Terraform da sua máquina, dentro de uma stage:
    terraform init \\
      -backend-config="bucket=${BUCKET}" \\
      -backend-config="region=${REGION}" \\
      -backend-config="kms_key_id=${KMS_ARN}" \\
      -backend-config="use_lockfile=true" \\
      -backend-config="key=<stage>/terraform.tfstate"

 3. A esteira do ${IAC_REPO} encontra tudo nas variables acima.
    O environment "production" é criado quando a esteira for adaptada.
${LINE}
EOF
