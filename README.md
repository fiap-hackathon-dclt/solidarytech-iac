# solidarytech-iac

Infraestrutura da **SolidaryTech** em Terraform. Tudo o que existe na AWS nasce daqui: nenhum recurso é criado pelo console. O que precisa existir antes do próprio Terraform, o backend e a role que a esteira assume, nasce do [script de bootstrap](bootstrap/).

Os módulos vêm do [`terraform-aws-modules`](https://github.com/fiap-hackathon-dclt/terraform-aws-modules), por tag. Este repositório decide **o quê** e **onde**; os módulos decidem **como**.

## O que vai ser provisionado

| Bloco | Recursos |
|---|---|
| **Bootstrap** (script) | Estado remoto em S3 com KMS, roles da esteira de IaC por OIDC, variables do GitHub para a esteira, deploy key do CD no repositório GitOps |
| **Fundação** | Repositórios ECR, role de CI dos microsserviços, as tabelas DynamoDB globais, com cópia em Ohio, variables do GitHub pelo provider `github`. Vida longa: não é destruída com o resto do ambiente |
| **Rede** | VPC, subnets, NAT e security groups |
| **Cluster** | Amazon EKS e os pré-requisitos dos seus controladores |
| **Dados** | PostgreSQL gerenciado para o `ngo-service` e o `donation-service`. As tabelas DynamoDB do `volunteer-service` e do `analytics-service` ficam na fundação |
| **Mensageria** | Fila SQS dos eventos de doação |
| **FinOps** | Tags obrigatórias, budgets e alertas de custo, ativação das tags de alocação de custo |
| **Disaster Recovery** | A estratégia escolhida para manter o processamento de doações diante da perda da região principal |
| **Operação** | Monitores, alertas e integrações de incidente, declarados como código |

## Stages

Cada stage é um diretório com state próprio, separado pelo ciclo de vida dos recursos. O modelo é o do ToggleMaster.

| Stage | State | Ciclo de vida |
|---|---|---|
| [`foundation/`](foundation/) | `solidarytech/foundation.tfstate` | Vida longa: **nunca é destruída**. As imagens no ECR, a role de CI, os voluntários e os totais de doação sobrevivem ao ciclo de sobe e derruba do ambiente |
| [`infra/`](infra/) | `solidarytech/infra.tfstate` | **Sobe e desce**: destruída quando o ambiente não está em uso. Os dados dos bancos não sobrevivem ao destroy |
| [`addons/`](addons/) | `solidarytech/addons.tfstate` | **Sobe e desce junto com a `infra`**: aplicada logo depois dela, e destruída antes |
| [`datadog/`](datadog/) | `solidarytech/datadog.tfstate` | **Sobe e desce com o ambiente**: aplicada ao lado da `addons` e destruída primeiro. Uma mudança só nela é aplicada pelo `IaC — Observability`, sem rodar o resto |
| [`pagerduty/`](pagerduty/) | `solidarytech/pagerduty.tfstate` | Vida longa: **nunca é destruída**. O histórico de incidentes sobrevive ao ciclo de sobe e derruba. Aplicada pelo `IaC — Observability`, antes da `datadog` |

### `foundation`

| Arquivo | O que cria |
|---|---|
| `ecr.tf` | `solidarytech/{ngo,donation,volunteer,analytics,aiops}-service`, `IMMUTABLE`, scan no push, sem tag expira em 7 dias, 30 imagens com tag por repositório |
| `ci-role.tf` | `solidarytech-ci-microservices`: assumida só pelo push na `main` do `solidarytech-microservices`; push nos 5 repositórios e leitura da deploy key do GitOps no SSM. O `kms:Decrypt` vale só para esse parâmetro, pelo contexto de criptografia `PARAMETER_ARN` ([ADR 0035](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0035-cd-automatico-com-deploy-key-no-ssm.md)) |
| `github.tf` | Variables `AWS_ROLE_ARN` e `ECR_REGISTRY` no `solidarytech-microservices`: o ARN da role acima e o endereço do registry, com que o CD monta a imagem |
| `dns.tf` | A zona `solidarytech.vitaolabs.com.br` no Route 53, delegada pela Cloudflare, e um certificado do ACM por host (`api`, `grafana`, `argocd`), validado por DNS ([ADRs 0051](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0051-exposicao-com-dominio-e-allowlist.md) e [0052](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0052-dns-do-dominio-na-cloudflare.md)). E o registro SOA da zona, para o "não existe" do DNS durar 1 min, e não 15. Apagar o bloco dele não desfaz a mudança: para voltar, mude o `ttl` ([ADR 0086](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0086-carencia-na-sonda-e-nao-existe-mais-curto-no-dns.md)). Com a Virgínia fora, a recuperação acelerada devolve a edição dos registros em até 60 min, a meta da AWS. Apagar a linha dela também não desliga: para isso, ponha `false` ([ADR 0127](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0127-uma-pessoa-ativa-ohio-pelo-botao.md)) |
| `allowlist.tf` | A prefix list `solidarytech-allowlist`, com até 20 entradas, que o Terraform cria sem gerir as entradas ([ADR 0053](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0053-allowlist-em-prefix-list-liberada-por-script.md)) |
| `thanos.tf` | O bucket `solidarytech-thanos-<conta>` do histórico de métricas, que sobrevive ao destroy. Sem versionamento nem cópia em Ohio: as métricas ficaram fora do DR ([ADR 0123](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0123-replica-do-banco-em-ohio-com-rpo-de-1-min-e-rto-de-1-h.md)). Os envios em partes abandonados por um destroy no meio somem em 7 dias ([ADR 0056](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0056-thanos-sem-disco-antes-do-slo.md)) |
| `dynamodb.tf` | As tabelas `SolidaryTechVolunteers` (índice `ngo_id-index`) e `SolidaryTechAnalytics` (TTL em `expira_em`), globais: a AWS copia cada gravação entre a Virgínia e Ohio. Com proteção contra exclusão nas duas regiões e recuperação dos últimos 35 dias na Virgínia, numa tabela nova ([ADR 0125](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0125-tabelas-do-dynamodb-globais.md)) |
| `aiops.tf` | A tabela `SolidaryTechAIOps`, a memória do auxiliar de diagnóstico: o que já foi analisado, o gasto e cada passo da investigação. Cada linha leva o próprio prazo, em `expira_em` ([ADR 0102](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0102-a-ia-grava-cada-passo-e-o-portal-vem-depois.md)) |
| `custo.tf` e `custo/aviso.py` | A Lambda que diz no canal `#custo`, às 8h, quanto crédito da AWS resta, o gasto por dia e se há cluster no ar. Abaixo de US$ 20 (`credito_baixo_usd`), chama o canal inteiro. Só lê e avisa: não desliga nada ([ADR 0119](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0119-aviso-diario-do-credito-da-aws-no-slack.md)) |
| `tags-de-custo.tf` | Ativa `Project`, `Environment` e `CostCenter` no faturamento. Sem isso, o relatório de custo ignora as tags. Numa conta nova, a AWS leva até 24 h para conhecer as tags: se o apply falhar nelas, rode o `IaC — Foundation` de novo no dia seguinte |
| `spot.tf` | A role de serviço do EC2 Spot. Sem ela, o Karpenter não cria nó spot numa conta nova |
| `ohio.tf` | O que fica sempre pronto em Ohio (`us-east-2`) para o DR: o bucket `solidarytech-iac-tfstate-ohio-<conta>` e a chave do state, os repositórios dos 4 serviços com a cópia automática de cada imagem nova, os certificados de `api` e `argocd` e a allowlist ([ADR 0124](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0124-o-mesmo-terraform-nas-duas-regioes.md)). A IA e o Grafana não sobem lá ([ADR 0123](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0123-replica-do-banco-em-ohio-com-rpo-de-1-min-e-rto-de-1-h.md)) |
| `providers.tf` | As tags obrigatórias em `default_tags`, o provider `aws.ohio` e o provider `github` com o token lido do SSM |

### `infra`

| Arquivo | O que cria |
|---|---|
| `network.tf` | VPC `10.10.0.0/16` em 2 AZs: subnets públicas /24, só para o NAT e o ALB, e privadas /20. **Um NAT só** |
| `cluster.tf` | EKS 1.37 com endpoint público e privado, node group fixo de 2× t3.large on-demand (até 3), admins por access entry, a parte AWS do Karpenter e o add-on do driver EBS CSI, com a role IRSA dele, para o disco do Thanos Receive ([ADR 0057](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0057-thanos-receive-com-disco-e-desligamento-antes-do-destroy.md)). Os discos que o driver cria ficam fora do state |
| `dns.tf` | Só a leitura da zona `solidarytech.vitaolabs.com.br`, criada no `foundation`, para a policy do external-dns e os identificadores do SSM ([ADR 0051](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0051-exposicao-com-dominio-e-allowlist.md)) |
| `allowlist.tf` | A entrada do IP do NAT na allowlist do `foundation`, para o gerador de tráfego chamar a API pela URL pública ([ADRs 0054](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0054-trafego-sintetico-com-k6-no-fargate.md) e [0055](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0055-trafego-sintetico-com-k6-num-pod-no-cluster.md)). O IP do NAT aparece no log da esteira pelo ID da entrada, exceção aceita ([desafio 0037](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/desafios/0037-id-da-entrada-vaza-o-ip-do-nat.md)) |
| `data.tf` | PostgreSQL 18 numa instância `db.t4g.micro` por serviço (`ngo`, `donation`); a fila `solidarytech-donations` com DLQ após 5 tentativas. As tabelas do DynamoDB só são lidas: nascem no `foundation` ([ADR 0125](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0125-tabelas-do-dynamodb-globais.md)) |
| `aiops.tf` | O caminho que acorda o auxiliar de diagnóstico: o tópico SNS `solidarytech-aiops-alerts`, com chave KMS própria, entrega na fila de mesmo nome, com DLQ após 3 tentativas. A mensagem some por 10 min enquanto é analisada e vence em 1 h. E duas roles IRSA: a do Grafana só publica no tópico, e a do `aiops-service` lê a fila, usa a tabela do `foundation` ([ADR 0100](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0100-o-alerta-acorda-a-ia-por-sns-sqs-e-keda.md)) e só consulta o CloudTrail, as medidas do CloudWatch e o estado dos dois bancos ([ADR 0107](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0107-a-ia-le-a-aws-pela-role-do-pod.md)) |
| `secrets.tf` | As senhas dos bancos, geradas aqui e guardadas no Secrets Manager com a `DATABASE_URL` pronta, numa chave KMS própria |
| `iam.tf` | Uma role IRSA por serviço, só com as chamadas que o código faz; as roles do KEDA, do External Secrets, do AWS Load Balancer Controller e do external-dns (esta só na zona do projeto); uma role por peça do Thanos no bucket de métricas, cada uma só com o que faz: o Receive lê e grava, o Store Gateway só lê, e o Compactor também apaga ([ADR 0056](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0056-thanos-sem-disco-antes-do-slo.md)); e a leitura dos segredos pela role de plan |
| `ssm.tf` | Os identificadores em `/solidarytech/iac/`, lidos pela stage `addons` e pelo GitOps |

**Custo ligada:** cerca de US$ 0,35/h, medido na API de preços da AWS (EKS US$ 0,10, NAT US$ 0,045, nós US$ 0,166, bancos US$ 0,032).

### `addons`

A base da plataforma, instalada por Terraform (`helm_release`), porque precisa dos ARNs e dos nomes que a `infra` exporta no SSM. O resto, como os serviços e a observabilidade, entra pelo Argo CD.

| Arquivo | O que instala |
|---|---|
| `argocd.tf` | Argo CD, com a senha fixa do `admin` lida do SSM, exposto no ALB compartilhado, e a *root application* apontando para `applications/` no `solidarytech-gitops` (app of apps) |
| `exposure.tf` | AWS Load Balancer Controller e external-dns, com as roles IRSA da `infra` ([ADR 0051](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0051-exposicao-com-dominio-e-allowlist.md)) |
| `platform.tf` | metrics-server; External Secrets com o `ClusterSecretStore` `aws-secrets-manager`; KEDA com a role IRSA da `infra` |
| `karpenter.tf` | Karpenter 1.15.3 no node group fixo, e o `NodePool` e o `EC2NodeClass`: **só spot**, famílias t/m/c, até **16 vCPU** somados, com as tags obrigatórias nos nós |
| `charts/` | Os dois charts locais: o `ClusterSecretStore` (API `external-secrets.io/v1`) e o `NodePool` com o `EC2NodeClass` |

**Acessar o Argo CD:** depois de [liberar o seu IP](#liberar-o-seu-ip), abra <https://argocd.solidarytech.vitaolabs.com.br>, no mesmo ALB da API. O CLI usa `argocd login argocd.solidarytech.vitaolabs.com.br --grpc-web`. Sem liberar o IP, o túnel continua funcionando, agora em HTTP, porque o TLS termina no ALB:

```bash
aws eks update-kubeconfig --name eks-solidarytech --region us-east-1
kubectl port-forward svc/argocd-server -n argocd 8080:80   # depois abra http://localhost:8080
aws ssm get-parameter --name /solidarytech/argocd/admin-password --with-decryption --query Parameter.Value --output text
```

Entre com o usuário `admin` e a senha do SSM. A senha fica fora de qualquer stage destruída: você a cadastra no environment `production` (`ARGOCD_ADMIN_PASSWORD`), e o `IaC — Foundation` a grava no SSM ([Segredos que você digita](#segredos-que-você-digita)).

**Custo:** zero próprio enquanto tudo couber no node group fixo. O Karpenter só sobe nós spot extras se um pod não couber, até o teto de 16 vCPU.

### `datadog`

O que existe dentro do Datadog, como código. Uma conta nova se remonta sozinha ([ADR 0044](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0044-conta-do-datadog-trocavel.md)), depois de um único passo à mão: liberar a Application key para criar workflows ([como fazer](#actions-api-access)).

| Arquivo | O que faz |
|---|---|
| `monitors.tf` | O monitor de queda total: avisa quando o cluster passa 10 minutos sem mandar métricas ([ADRs 0065](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0065-stage-datadog-e-monitor-de-queda-total.md) e [0072](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0072-monitor-de-queda-total-avisa-pela-falta-de-dados.md)) |
| `monitors-services.tf` | Taxa de erro e latência p95 de cada um dos 4 serviços: 8 monitores ([ADR 0074](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0074-doze-monitores-por-servico-e-pelo-caminho-da-doacao.md)) |
| `monitors-queue.tf` | O caminho da doação pela fila: falhas no envio, falhas e latência do processamento, e doações publicadas e não processadas: 4 monitores (ADR 0074) |
| `monitors-composite.tf` | Um incidente por falha: o filho confere o pai antes de tocar. São 2 monitores: o composto, que só dispara pelas falhas no processamento se o `ngo-service` não deu erro, e o pai dele, que não avisa ninguém ([ADR 0085](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0085-um-incidente-por-falha.md)) |
| `monitors-watchdog.tf` | A IA do Datadog, em 2 monitores que avisam sem chamar: um escuta as versões que ela marca como defeituosas, e o outro, o que foge do normal em erro, latência e logs ([ADR 0089](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0089-ia-do-datadog-vigia-deploys-e-logs.md)) |
| `slack.tf` | O webhook que leva as mensagens ao canal `#alertas` do Slack, e o texto que chega lá. O endereço vem do Secrets Manager e fica no state, porque o recurso não aceita `ephemeral` ([ADR 0093](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0093-datadog-chega-ao-slack-por-webhook.md)) |
| `pagerduty.tf` | Três webhooks: dois abrem o incidente no PagerDuty, um por nível, e o terceiro fecha. É daqui que sai o trecho da mensagem que chama cada um ([ADR 0095](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0095-datadog-abre-e-fecha-incidente-por-webhook.md)) |
| `aiops.tf` | O workflow que leva cada alerta SEV1 e SEV2 ao tópico que liga o `aiops-service`, e a role que o Datadog assume na AWS para publicar só nele ([ADR 0104](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0104-datadog-acorda-a-ia-por-um-workflow.md)) |
| `aiops-traces.tf` | A chave com que o `aiops-service` lê os traces, e só isso. O valor vai para o Secrets Manager, em `solidarytech/datadog/aiops`, e fica no state ([ADR 0105](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0105-a-ia-le-os-traces-pela-api-do-datadog.md)) |
| `dashboards.tf` | O dashboard para acompanhar um incidente no `donation-service`, em 12 painéis: quebrou, desde quando, onde, por quê e se espalhou. A tela está em `dashboards/donation-service.json` ([ADR 0109](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0109-dashboard-de-incidente-no-datadog.md)) |
| `locals.tf` | Os limiares, a janela de cada serviço, o nível de cada alerta e as tags comuns. Mude só aqui, com uma exceção: o que é do `donation-service` se repete no dashboard, os limiares, os níveis e a janela ([ADRs 0078](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0078-limiares-dos-doze-monitores.md), [0079](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0079-janela-maior-com-pouco-trafego-e-carencia-na-subida.md) e [0088](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0088-trafego-sintetico-sobe-para-5-por-segundo.md)) |
| `providers.tf` | Lê a conta no Secrets Manager com `ephemeral`: as keys não vão para o state nem para o plan ([ADR 0069](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0069-terraform-do-datadog-le-as-keys-da-aws.md)) |

**Quem toca:** o nível de cada alerta, de SEV1 a SEV4, está na [ADR 0084](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0084-severidade-por-impacto-e-urgencia.md). SEV1 e SEV2 abrem um incidente no PagerDuty, que faz o celular tocar, e a volta ao normal o fecha. Aqui são 7 situações, em 6 monitores ([ADR 0094](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0094-pagerduty-recebe-so-o-que-toca.md)), as mesmas que acordam o `aiops-service`. No canal `#alertas` do Slack chega tudo, de qualquer nível, quando dispara e quando volta. Só os dois monitores do alerta composto não escrevem lá: a falha que ele acusa já chega pelo monitor de falhas no processamento.

**Mudar um monitor:** abra o PR com o ambiente ligado. O plan lê a conta e valida a consulta no Datadog, e isso só funciona enquanto a `infra` existe ([ADR 0071](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0071-plan-do-datadog-com-a-permissao-que-ja-existe.md)).

**Mudar o dashboard:** edite na tela do Datadog, exporte o JSON e troque o arquivo por PR, no mesmo dia. O Destroy do fim do dia apaga o dashboard, e a subida seguinte o recria do Git, com outro link. Qualquer apply da stage durante o dia também desfaz o que não foi exportado. Antes do commit:

- Apague o `pause_auto_refresh` do export. No ToggleMaster, ele fez todo plan acusar uma mudança que não existia
- Confira se não há e-mail no arquivo: `grep -nE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' datadog/dashboards/*.json`

**Não ligue a notificação de mudanças na tela do dashboard.** Ela guarda o e-mail de quem recebe, e o plan de qualquer PR publicaria a diferença num comentário público.

### `pagerduty`

Quem é chamado quando dispara um alerta de SEV1 ou SEV2, e de quanto em quanto tempo o celular toca. Fica fora do destroy porque os incidentes de um serviço apagado somem do relatório do PagerDuty ([ADR 0092](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0092-pagerduty-em-stage-propria-fora-do-destroy.md)).

| Arquivo | O que faz |
|---|---|
| `main.tf` | A política de plantão, que toca a cada 5 min, no máximo 10 vezes. O serviço, que volta a tocar em 30 min se ninguém resolver e fecha o incidente sozinho em 4 h ([ADR 0094](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0094-pagerduty-recebe-so-o-que-toca.md)). E duas chaves que abrem e fecham incidentes, uma para o Datadog e outra para o Grafana, guardadas no Secrets Manager em `solidarytech/pagerduty/integration` ([ADR 0095](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0095-datadog-abre-e-fecha-incidente-por-webhook.md)) |
| `providers.tf` | As tags obrigatórias em `default_tags`, e o provider `pagerduty`, que lê o token no SSM com `ephemeral`: ele não vai para o state nem para o plan |

**Quem usa as chaves:** o Datadog, pela stage `datadog`. O Grafana ainda não usa a dele.

**A `datadog` depende desta stage:** sem o segredo das chaves, ela não é aplicada, e o ambiente sobe sem monitores.

**Quem está de plantão:** a única pessoa da conta. O Terraform a encontra sozinho, e nenhum e-mail entra no Git. Se a conta ganhar uma segunda pessoa, o plan para com erro até alguém escolher.

**As chaves ficam também no state,** porque o PagerDuty as devolve ao Terraform. Com elas dá para abrir e fechar incidentes, e nada mais.

## Esteira

```
PR para a main ──▶ iac-plan.yml ──▶ terraform-plan (role solidarytech-iac-plan, só leitura)
                                      Validate ─┐
                                      Security ─┴─▶ Plan (as 5 stages) ─▶ comentário no PR
merge ─▶ iac-foundation.yml   secrets → foundation, no push em foundation/** ou pelo botão (vida longa)
merge ─▶ iac-observability.yml secrets → pagerduty → datadog, no push em pagerduty/** ou datadog/**, ou pelo botão (a cada trial do Datadog)
merge ─▶ iac-apply.yml        cadeia infra → addons e datadog, no push em infra/** ou addons/**, ou pelo botão
botão ─▶ iac-destroy.yml      cadeia ao contrário: digitar DESTROY (nunca roda sozinho)
```

É o desenho do ToggleMaster: um workflow por **ciclo de vida**, e não por stage. A cadeia que sobe e desce junta (`infra`, `addons` e `datadog`) fica num workflow só, encadeada com `needs:`. A `addons` e a `datadog` rodam juntas, depois da `infra`, para a chave que o `aiops-service` usa existir antes de o Argo CD pedir ([ADR 0106](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0106-datadog-ao-lado-da-addons.md)). A `foundation`, que nunca é destruída, fica num workflow próprio, como o `iac-bootstrap.yml` de lá. O filtro de caminho do GitHub vale para o workflow inteiro: no mesmo workflow, um merge só na `foundation` recriaria a cadeia derrubada.

A `datadog` é a única stage aplicada por dois workflows ([ADR 0070](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0070-stage-datadog-no-apply-e-no-observability.md)): pelo `IaC — Apply`, quando o ambiente sobe, e pelo `IaC — Observability`, quando um monitor ou o dashboard muda, ou a conta troca.

A `pagerduty` também tem vida longa, mas não ganhou um workflow próprio: entra no `IaC — Observability`, antes da `datadog`, para a chave nascer antes de quem vai usá-la ([ADR 0092](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0092-pagerduty-em-stage-propria-fora-do-destroy.md)). Se ela falhar, a `datadog` é aplicada do mesmo jeito.

Os workflows vivem no [`reusable-workflows`](https://github.com/fiap-hackathon-dclt/reusable-workflows); aqui ficam só gatilho, concorrência e parâmetros. **Não há gate de aprovação no apply**: o gate é o PR. Quem aprova o merge já leu o plano.

**Subir e derrubar o ambiente:**
- **Subir:** Actions → `IaC — Apply (infra → addons e datadog)` → *Run workflow*.
- **Derrubar:** Actions → `IaC — Destroy (datadog → addons → infra)` → digite `DESTROY`. Sem aprovação ([ADR 0039](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0039-environment-production-sem-aprovacao.md)). Antes do destroy, o workflow apaga as Applications do Argo CD, os nós do Karpenter e os load balancers. Apagar as Applications desliga o Thanos Receive com calma: ele fecha e envia ao S3 o bloco aberto, e o PVC sai junto com o disco ([ADR 0057](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0057-thanos-receive-com-disco-e-desligamento-antes-do-destroy.md)). Depois do destroy, dois jobs limpam o que sobra fora do Terraform: um esvazia a allowlist, e o outro apaga os discos que o driver EBS CSI criou e que ficaram soltos (tag `ebs.csi.aws.com/cluster-name`, só os desanexados). O log deste último diz "Nenhum disco órfão" quando o caminho normal funcionou.
- **Só o botão derruba** ([ADR 0110](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0110-destroy-so-pelo-botao.md)): não há destroy agendado, e um ambiente esquecido fica no ar, e na conta, até alguém rodar o Destroy. Com o ambiente já derrubado, ele termina sem nada a fazer: um job confere antes se o cluster existe, e a `addons`, que lê o cluster na configuração dos providers, é pulada.
- **Se só a `datadog` falhar no destroy,** a AWS é destruída do mesmo jeito, mas os monitores sobram e a execução termina em vermelho. Quando o Datadog responder, rode o Destroy de novo pelo botão.
- **Os plans da `addons`, da `datadog` e da `pagerduty` não reprovam o PR** (`required: false`): com o ambiente derrubado, não há cluster para ler nem permissão para ler a conta do Datadog e as chaves do PagerDuty.
- O apply e o destroy da cadeia dividem o mesmo grupo de concorrência e nunca rodam juntos. O job `datadog` tem uma fila própria, `iac-datadog`, dividida entre o Apply, o Observability e o Destroy.
- **Atenção:** com o ambiente derrubado, um merge que toque `infra/**`, `addons/**` ou o `iac-apply.yml` sobe tudo de novo.

O Trivy e o Checkov avaliam também o código dos módulos baixados, com os valores desta stage: a biblioteca não tem esteira própria ([desafio 0015](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/desafios/0015-codigo-dos-modulos-sem-scan.md)). O [`.checkov.yaml`](.checkov.yaml) só ganha exceção com o achado na mão e a justificativa escrita ao lado. A primeira foi a `CKV_TF_1`, que pede módulo por hash de commit: os módulos vêm por tag, e as tags do `terraform-aws-modules` são protegidas por ruleset contra mudança.

### Environment `production`

Todo job que **muda produção** declara o environment `production`: o apply de cada stage, o destroy e os jobs `secrets` ([ADR 0042](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0042-environment-production-e-o-que-muda-producao.md)). Com isso:

- **A aba *Deployments* do repositório é o histórico das mudanças em produção:** cada apply e cada destroy, com quem disparou, quando, o commit e o link da execução
- **Os secrets do environment só são lidos a partir da `main`:** a regra de branch barra o job de qualquer outra branch
- **Uma trava nova**, como um tempo de espera antes do destroy ou um aprovador, entra no environment, sem mexer nos workflows. Hoje não há nenhuma ([ADR 0039](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0039-environment-production-sem-aprovacao.md))

O plan dos PRs não declara o environment: ele só lê. O CD dos microsserviços também não, porque a role de CI aceita só a `main` sem environment.

### Ruleset da `main`

O ruleset `protection-main` exige PR e os nove checks do plan verdes, com a branch atualizada:

```
iac / Validate (foundation)
iac / Validate (infra)
iac / Validate (addons)
iac / Validate (datadog)
iac / Security
iac / Plan (foundation)
iac / Plan (infra)
iac / Plan (addons)
iac / Plan (datadog)
```

O `Plan (addons)` e o `Plan (datadog)` ficam verdes mesmo quando o plan falha com o ambiente derrubado: o passo tem `continue-on-error`, e o resumo marca ⚠️.

**Renomear o job `iac` do `iac-plan.yml` trava o merge de todos os PRs**, esperando checks que ninguém mais reporta. Uma stage nova no plan também precisa entrar na lista, mas só depois do merge dela: antes, os outros PRs esperariam por checks que ainda não existem.

O ruleset foi criado pelo `gh api` com o login de um administrador, porque o token do Terraform não tem a permissão *Administration* ([ADR 0025](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0025-variables-pelo-terraform-segredos-na-aws.md)). Para conferir:

```bash
gh api repos/fiap-hackathon-dclt/solidarytech-iac/rulesets
```

## Segredos que você digita

Todo segredo que uma pessoa precisa digitar entra por um lugar só: os secrets do environment `production` deste repositório. Um job `secrets` os grava na AWS, e quem consome lê de lá ([ADR 0040](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0040-segredo-digitado-entra-pelo-github.md)). Os que a máquina gera, como as senhas do RDS e as chaves de integração do PagerDuty, nascem no Terraform e ninguém digita.

A divisão é por tema: a plataforma AWS fica no `IaC — Foundation`; as ferramentas de observabilidade, cuja conta troca a cada trial, no `IaC — Observability` ([ADR 0041](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0041-workflow-proprio-para-a-observabilidade.md)).

| No GitHub (environment `production`) | Vai para | Gravado por | Quem lê |
|---|---|---|---|
| Secret `TERRAFORM_GITHUB_TOKEN` | SSM `/solidarytech/github/terraform-token` | `IaC — Foundation` | O provider `github` da `foundation` |
| Secret `ARGOCD_ADMIN_PASSWORD` | SSM `/solidarytech/argocd/admin-password` | `IaC — Foundation` | A stage `addons` |
| Secret `SLACK_WEBHOOK_CUSTO_URL`, o endereço do canal `#custo` | SSM `/solidarytech/slack/webhook-custo` | `IaC — Foundation` | A Lambda `solidarytech-aviso-de-custo` |
| Secrets `DATADOG_API_KEY` e `DATADOG_APP_KEY`, e variable `DATADOG_SITE` | Secrets Manager `solidarytech/datadog/account`, os três juntos | `IaC — Observability` | O Collector, pelo External Secrets, sem a Application key; e a stage `datadog`, com as duas |
| Secret `GRAFANA_ADMIN_PASSWORD` | Secrets Manager `solidarytech/grafana/admin`, com o usuário `admin` | `IaC — Observability` | O Grafana, pelo External Secrets |
| Secret `SLACK_WEBHOOK_URL` | Secrets Manager `solidarytech/slack/webhook` | `IaC — Observability` | A stage `datadog`; e o Grafana, pelo External Secrets |
| Secret `PAGERDUTY_TOKEN` | SSM `/solidarytech/pagerduty/token` | `IaC — Observability` | A stage `pagerduty` |
| Secret `OPENAI_API_KEY` | Secrets Manager `solidarytech/openai/api-key` | `IaC — Observability` | O `aiops-service`, pelo External Secrets |

**Para trocar um valor:** atualize o secret em *Settings → Environments → production* e rode o workflow que o grava, em Actions → *Run workflow*. Num trial novo do Datadog, é o `IaC — Observability`, com o ambiente desligado: assim, o destroy já apagou os monitores da conta antiga ([ADR 0070](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0070-stage-datadog-no-apply-e-no-observability.md)).

- Secret vazio não apaga nada: o job avisa e mantém o valor atual
- As duas keys do Datadog são validadas no site informado antes de serem gravadas: se uma não passa, a conta na AWS fica como está
- O token do PagerDuty também é testado antes. Se não passa, o job só avisa e segue: o PagerDuty fora do ar não pode segurar os monitores
- O Datadog fora do ar não trava o apply da `foundation`, que está em outro workflow, nem para a `addons`, que roda ao lado. Mas, sem a chave dos traces, o `aiops-service` não sobe até a `datadog` ser aplicada
- O nome de um secret não pode começar com `GITHUB_`: o GitHub recusa

<a id="actions-api-access"></a>
**A cada conta nova do Datadog:** antes de aplicar, libere a Application key em *Organization Settings → Application Keys → a chave → Actions API Access → Enable*. Por padrão, uma key não cria workflow nem conexão. Sem esse passo, a `datadog` falha, e a maioria dos monitores não nasce.

## Liberar o seu IP

A API, o Grafana e o Argo CD só respondem a IPs liberados ([ADR 0053](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0053-allowlist-em-prefix-list-liberada-por-script.md)). Antes de testar, rode na sua máquina:

```bash
AWS_PROFILE=<seu-perfil> scripts/liberar-ip.sh <seu-nome>
```

O script descobre o seu IP público, mostra o que vai mudar na AWS e, depois da sua confirmação, acrescenta o IP à prefix list `solidarytech-allowlist`. A liberação vale na hora e dura até o próximo destroy, que esvazia a lista. Você precisa do AWS CLI v2, do `curl` e de uma credencial nesta conta da AWS. A ajuda completa está em `scripts/liberar-ip.sh --help`.

A lista também tem uma entrada que ninguém precisa gravar: a do IP do NAT, `infra: NAT do trafego sintetico`. O `infra` a grava no apply, para o gerador de tráfego do gitops, e a remove no destroy. Ela ocupa 1 das 20 vagas.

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
- **Nenhuma chave estática.** A esteira assume uma role na AWS por OIDC. Os identificadores, como ARNs e nomes de bucket, são *variables* gravadas pelo Terraform ([ADR 0025](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0025-variables-pelo-terraform-segredos-na-aws.md)). Os segredos ficam na AWS, e a esteira os busca na hora, depois de assumir a role. A única exceção são os segredos que uma pessoa digita, cadastrados no environment `production` e copiados para a AWS pela esteira ([ADR 0040](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0040-segredo-digitado-entra-pelo-github.md)).
- **O ambiente é destruído quando não está em uso.** O crédito é limitado, então subir e derrubar tudo por esteira precisa ser rotina, não exceção.

## Estado

Bootstrap aplicado em 30/11/2026. Stage `foundation` e esteira de IaC escritas em 01/12/2026 ([ADR 0027](https://github.com/fiap-hackathon-dclt/.github/blob/main/docs/decisoes/0027-esteira-de-iac-e-stage-foundation.md)), com a `foundation` aplicada no mesmo dia. Stage `infra` escrita em 01/12/2026. Stage `datadog` escrita em 24/12/2026, com o monitor de queda total, e completada em 25/12/2026 com os 12 monitores dos golden signals e o composto da fila. Stage `pagerduty` escrita em 26/12/2026.
