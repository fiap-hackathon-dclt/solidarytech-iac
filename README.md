# solidarytech-iac

Infraestrutura da **SolidaryTech** em Terraform. Tudo o que existe na AWS nasce daqui: nenhum recurso é criado pelo console. O que precisa existir antes do próprio Terraform, o backend e a role que a esteira assume, nasce do [script de bootstrap](bootstrap/).

Os módulos vêm do [`terraform-aws-modules`](https://github.com/fiap-hackathon-dclt/terraform-aws-modules), por tag. Este repositório decide **o quê** e **onde**; os módulos decidem **como**.

## O que vai ser provisionado

| Bloco | Recursos |
|---|---|
| **Bootstrap** (script) | Estado remoto em S3 com KMS, roles da esteira de IaC por OIDC, variables do GitHub para a esteira |
| **Fundação** | Repositórios ECR, role de CI dos microsserviços, variables do GitHub pelo provider `github`. Vida longa: não é destruída com o resto do ambiente |
| **Rede** | VPC, subnets, NAT e security groups |
| **Cluster** | Amazon EKS e os pré-requisitos dos seus controladores |
| **Dados** | PostgreSQL gerenciado para o `ngo-service` e o `donation-service`, tabela DynamoDB do `volunteer-service` |
| **Mensageria** | Fila SQS dos eventos de doação |
| **FinOps** | Tags obrigatórias, budgets e alertas de custo, ativação das tags de alocação de custo |
| **Disaster Recovery** | A estratégia escolhida para manter o processamento de doações diante da perda da região principal |
| **Operação** | Monitores, alertas e integrações de incidente, declarados como código |

## Stages

Cada stage é um diretório com state próprio, separado pelo ciclo de vida dos recursos. O modelo é o do ToggleMaster.

| Stage | State | Ciclo de vida |
|---|---|---|
| [`foundation/`](foundation/) | `solidarytech/foundation.tfstate` | Vida longa: **nunca é destruída**. As imagens no ECR e a role de CI sobrevivem ao ciclo de sobe e derruba do ambiente |

As demais stages entram conforme as frentes avançam, com a decisão registrada no [registro de decisões](https://github.com/fiap-hackathon-dclt/.github/tree/main/docs/decisoes).

### `foundation`

| Arquivo | O que cria |
|---|---|
| `ecr.tf` | `solidarytech/{ngo,donation,volunteer,analytics}-service`, `IMMUTABLE`, scan no push, sem tag expira em 7 dias, 30 imagens com tag por repositório |
| `ci-role.tf` | `solidarytech-ci-microservices`: assumida só pelo push na `main` do `solidarytech-microservices`; push nos 4 repositórios e envio de relatórios ao bucket de scans |
| `github.tf` | Variable `AWS_ROLE_ARN` no `solidarytech-microservices`, com o ARN da role acima |
| `providers.tf` | As tags obrigatórias em `default_tags`, e o provider `github` com o token lido do SSM |

## Esteira

```
PR para a main ──▶ iac-plan.yml  ──▶ terraform-plan  (role solidarytech-iac-plan, somente leitura)
                                       Validate ─┐
                                       Security ─┴─▶ Plan ─▶ comentário no PR
merge ──────────▶ iac-apply.yml ──▶ terraform-apply (role solidarytech-iac-apply)
                  só se o push tocar foundation/**
```

Os workflows vivem no [`reusable-workflows`](https://github.com/fiap-hackathon-dclt/reusable-workflows); aqui ficam só gatilho, concorrência e parâmetros. **Não há gate de aprovação no apply**: o gate é o PR. Quem aprova o merge já leu o plano.

O Trivy ignora os módulos baixados ([`trivy.yaml`](trivy.yaml)): achado no código do `terraform-aws-modules` se corrige lá. O [`.checkov.yaml`](.checkov.yaml) só ganha exceção com o achado na mão e a justificativa escrita ao lado. A única até aqui é a `CKV_TF_1`, que pede módulo por hash de commit: os módulos vêm por tag, e as tags do `terraform-aws-modules` são protegidas por ruleset contra mudança.

### Ruleset da `main`

O ruleset `protection-main` exige PR e os três checks do plan verdes, com a branch atualizada:

```
iac / Validate (foundation)
iac / Security
iac / Plan (foundation)
```

**Renomear o job `iac` do `iac-plan.yml` trava o merge de todos os PRs**, esperando checks que ninguém mais reporta. Uma stage nova no plan também precisa entrar na lista.

O ruleset foi criado pelo `gh api` com o login de um administrador, porque o token do Terraform não tem a permissão *Administration* ([ADR 0025](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0025-variables-pelo-terraform-segredos-na-aws.md)). Para conferir:

```bash
gh api repos/fiap-hackathon-dclt/solidarytech-iac/rulesets
```

## Tags obrigatórias

O enunciado exige estas três tags em **todos** os recursos de nuvem:

| Tag | Valor |
|---|---|
| `Project` | `SolidaryTech` |
| `Environment` | `Production` |
| `CostCenter` | `NGO-Core` |

A intenção é declará-las uma vez, no provider, para que cheguem a tudo o que o Terraform cria. O que os controladores do cluster criam depois (nós do Karpenter, volumes EBS, load balancers) precisa receber as mesmas tags pela configuração dos próprios controladores, porque o provider não alcança esses recursos.

## Regras

- **Nada no console.** Inclui o que costuma escapar: budgets, ativação de tags de custo no Billing, monitores do APM.
- **Nenhuma chave estática.** A esteira assume uma role na AWS por OIDC. O GitHub guarda só *variables*, como ARNs e nomes de bucket, que não são segredo; os segredos ficam no SSM Parameter Store e a esteira os busca na hora, depois de assumir a role ([ADR 0025](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0025-variables-pelo-terraform-segredos-na-aws.md)).
- **O ambiente é destruído quando não está em uso.** O crédito é limitado, então subir e derrubar tudo por esteira precisa ser rotina, não exceção.

## Estado

Bootstrap aplicado em 30/11/2026. Stage `foundation` e esteira de IaC escritas em 01/12/2026 ([ADR 0027](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0027-esteira-de-iac-e-stage-foundation.md)).
