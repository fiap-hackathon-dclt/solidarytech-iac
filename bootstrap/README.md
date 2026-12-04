# bootstrap

O mínimo para o Terraform rodar pelo GitHub Actions, criado por um script bash rodado **uma vez, na máquina de quem administra a conta**. O Terraform não consegue criar o próprio backend nem a role que a esteira assume para rodá-lo; isso nasce aqui. Também nasce aqui a deploy key do CD: registrá-la exige a permissão *Administration* do repositório, que o token do Terraform não tem ([ADR 0025](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0025-variables-pelo-terraform-segredos-na-aws.md)), e a chave privada não pode ir para o state.

Os segredos que uma pessoa digita, como o token do Terraform e a senha do Argo CD, **não passam pelo script**: eles são cadastrados no environment `production` do GitHub, e o `IaC — Foundation` os grava na AWS ([ADR 0040](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0040-segredo-digitado-entra-pelo-github.md)).

O porquê de ser um script, e não uma stage Terraform ou uma esteira, está na [ADR 0024](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0024-bootstrap-em-bash.md).

## O que o script cria

```
GitHub Actions (solidarytech-iac)
   │  pede um token OIDC ao GitHub
   ▼
Provedor OIDC do GitHub ─────────── conferido; criado só se a conta não tiver
   │  troca o token por credencial temporária
   ▼
solidarytech-iac-plan   ← pull requests, só leitura
solidarytech-iac-apply  ← push na main e environment production, admin
   │
   ▼
s3://solidarytech-iac-tfstate-<conta>  ← state, com KMS e lock nativo
```

| Recurso | Detalhe |
|---|---|
| Chave KMS `alias/solidarytech-iac-tfstate` | Criptografa o state e o token do GitHub. Rotação anual ligada |
| Bucket `solidarytech-iac-tfstate-<conta>` | Versionado, KMS com bucket key, acesso público bloqueado, só TLS, versões antigas expiram em 90 dias |
| Role `solidarytech-iac-plan` | `ReadOnlyAccess`, mais leitura do state, gravação **só do `.tflock`** e leitura do token. Assumível apenas em `pull_request` |
| Role `solidarytech-iac-apply` | `AdministratorAccess`. Assumível apenas em push na `main` e no environment `production` |
| Parâmetro SSM `/solidarytech/github/gitops-deploy-key` | A chave privada da deploy key que o CD usa para gravar a tag no `solidarytech-gitops` ([ADR 0035](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0035-cd-automatico-com-deploy-key-no-ssm.md)). Gerada pelo script, nunca digitada |
| Deploy key `solidarytech-cd` no `solidarytech-gitops` | A chave pública, com escrita só nesse repositório. Registrada com o login do `gh`: se a autorização do GitHub CLI for revogada na conta de quem rodou o script, o GitHub apaga a chave, e rodar o script de novo gera outra |
| 5 variables no `solidarytech-iac` | `AWS_REGION`, `TF_STATE_BUCKET`, `TF_STATE_KMS_KEY_ARN`, `AWS_IAC_PLAN_ROLE_ARN`, `AWS_IAC_APPLY_ROLE_ARN` |
| Environment `production` no `solidarytech-iac` | Declarado por todo job que muda produção, o que faz da aba *Deployments* o histórico dessas mudanças ([ADR 0042](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0042-environment-production-e-o-que-muda-producao.md)). Só a `main` pode usá-lo, sem aprovação ([ADR 0039](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0039-environment-production-sem-aprovacao.md)). Guarda os segredos que uma pessoa digita |

A condição `sub` das duas roles é exata e leva os IDs da org e do repositório: `repo:fiap-hackathon-dclt@<id>/solidarytech-iac@<id>:pull_request`. É o formato que o GitHub usa para repositórios criados depois de 15/07/2026. O script lê o prefixo pela API, sem número escrito no código, e para com erro se não conseguir ([desafio 0012](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/desafios/0012-sub-do-oidc-com-ids.md)):

```bash
gh api repos/fiap-hackathon-dclt/solidarytech-iac/actions/oidc/customization/sub --jq .sub_claim_prefix
```

Todos os recursos levam as tags `Project=SolidaryTech`, `Environment=Production`, `CostCenter=NGO-Core` e `ManagedBy=bootstrap-script`. O provedor OIDC é a exceção quando já existe: ele é compartilhado com outros projetos da conta, e o script não o altera.

**Fica fora do script, de propósito:** os repositórios ECR, a role de CI dos microsserviços e o bucket de relatórios. Eles vivem no Terraform.

## Como rodar

Pré-requisitos: AWS CLI v2 com credencial de administrador da conta, `gh` com login numa conta que administre o `solidarytech-iac` e o `solidarytech-gitops`, e `ssh-keygen`.

```bash
cd bootstrap
AWS_PROFILE=<perfil> ./bootstrap.sh
```

Ao terminar, o script imprime o que existe e os **próximos passos**, com os valores já preenchidos. Na primeira execução, o passo pendente são os segredos que você digita, no environment `production` do `solidarytech-iac`, seguido de *Run workflow* no `IaC — Foundation`:

| Secret | O que é |
|---|---|
| `TERRAFORM_GITHUB_TOKEN` | Um *fine-grained personal access token* da organização `fiap-hackathon-dclt`, nos repositórios `solidarytech-microservices`, `solidarytech-iac` e `solidarytech-gitops`, com **só** a permissão *Variables: Read and write*. Ele expira, e quando vencer o `plan` quebra: anote a data |
| `ARGOCD_ADMIN_PASSWORD` | A senha do `admin` do Argo CD. A stage `addons` falha sem ela |

O nome não pode começar com `GITHUB_`: o GitHub recusa secrets com esse prefixo.

A região padrão é `us-east-1`; outra região vai em `AWS_REGION`.

## Rodar de novo

O script é idempotente. Só a criação é condicional; as configurações são reaplicadas a cada execução. Rodar de novo corrige o que alguém tiver mudado na mão.

A deploy key só é gerada de novo quando falta uma das metades, a pública no GitHub ou a privada no SSM. Para trocá-la de propósito, por exemplo depois de um vazamento:

```bash
ROTATE_DEPLOY_KEY=1 AWS_PROFILE=<perfil> ./bootstrap.sh
```

A chave pública antiga é apagada do GitHub antes de a nova ser registrada.

## Windows

No Git Bash, um argumento que começa com `/` é convertido em caminho do Windows antes de chegar ao `aws.exe`: o parâmetro `/solidarytech/github/terraform-token` seria gravado como `C:/Program Files/Git/solidarytech/...`, sem erro nenhum. O script exporta `MSYS_NO_PATHCONV=1` logo no início para impedir isso; no Linux e no Mac a variável não faz nada.

O efeito colateral aparece na deploy key: o arquivo temporário do `mktemp` fica em `/tmp/...`, caminho que o `aws.exe` e o `gh.exe` não encontram (`No such file or directory`). O script converte o caminho com `cygpath -m`, que só existe no Git Bash; nos outros sistemas, usa o caminho como está.

## Custo

Cerca de **US$ 1 por mês**, da chave KMS. O state no S3 custa centavos, e o parâmetro SSM do nível padrão é gratuito.

## Para remover

O bootstrap é de vida longa e não tem script de remoção. Se for preciso, na ordem:

```bash
aws iam detach-role-policy --role-name solidarytech-iac-apply --policy-arn arn:aws:iam::aws:policy/AdministratorAccess
aws iam delete-role --role-name solidarytech-iac-apply
aws iam delete-role-policy --role-name solidarytech-iac-plan --policy-name state-e-token
aws iam detach-role-policy --role-name solidarytech-iac-plan --policy-arn arn:aws:iam::aws:policy/ReadOnlyAccess
aws iam delete-role --role-name solidarytech-iac-plan
aws ssm delete-parameter --name /solidarytech/github/terraform-token
gh repo deploy-key list --repo fiap-hackathon-dclt/solidarytech-gitops   # anote o ID da solidarytech-cd
gh repo deploy-key delete <id> --repo fiap-hackathon-dclt/solidarytech-gitops
aws ssm delete-parameter --name /solidarytech/github/gitops-deploy-key
# esvaziar o bucket, incluindo todas as versões, antes de apagá-lo
aws s3api delete-bucket --bucket solidarytech-iac-tfstate-<conta>
KEY_ID=$(aws kms describe-key --key-id alias/solidarytech-iac-tfstate --query KeyMetadata.KeyId --output text)
aws kms delete-alias --alias-name alias/solidarytech-iac-tfstate
aws kms schedule-key-deletion --key-id "$KEY_ID" --pending-window-in-days 30
```

O provedor OIDC não entra na lista: outros projetos da conta dependem dele.
