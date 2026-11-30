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

A divisão em stages, isto é, quantos estados independentes e o que cada um contém, ainda vai ser decidida e registrada no [registro de decisões](https://github.com/fiap-hackathon-dclt/.github/tree/main/docs/decisoes). O ponto de partida é o modelo do ToggleMaster: `bootstrap`, `infra`, `addons`, `datadog` e `pagerduty`, separados pelo ciclo de vida dos recursos.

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

Bootstrap aplicado em 30/11/2026. Ainda sem código Terraform: a próxima etapa é a stage de fundação.
