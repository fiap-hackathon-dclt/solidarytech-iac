#!/usr/bin/env bash
# Libera o IP público de quem roda na allowlist do ALB do SolidaryTech (ADR 0053).
set -euo pipefail
export MSYS_NO_PATHCONV=1

LISTA="solidarytech-allowlist"
REGIAO="${AWS_REGION:-us-east-1}"

ajuda() {
  cat <<EOF
Uso: scripts/liberar-ip.sh <seu-nome> [--sim]

Libera o seu IP público na allowlist do ALB do SolidaryTech, para você
acessar a API, o Grafana e o Argo CD (ADR 0053).

  <seu-nome>  identifica a sua entrada na lista, sem acento nem espaço (ex.: vitor)
  -s, --sim   grava sem pedir confirmação

O que o script faz:
  1. confere o AWS CLI, o curl e a sua credencial da AWS
  2. descobre o seu IP público (checkip.amazonaws.com)
  3. encontra a prefix list $LISTA e mostra o que vai mudar
  4. depois da sua confirmação, acrescenta o seu IP

A liberação vale na hora e dura até o próximo destroy, que esvazia a lista.

Precisa de: AWS CLI v2, curl e uma credencial nesta conta da AWS.
Exemplo:    AWS_PROFILE=meu-perfil scripts/liberar-ip.sh vitor
EOF
}

passo() { printf '[%s/4] %s... ' "$1" "$2"; }
falha() { printf 'erro\n\n%s\n' "$1" >&2; exit 1; }
# No Git Bash do Windows, o AWS CLI termina as linhas com \r, que quebra comparações e contas.
aws_texto() { aws "$@" --output text | tr -d '\r'; }

nome=""
confirmado=false
for arg in "$@"; do
  case "$arg" in
    -h|--help) ajuda; exit 0 ;;
    -s|--sim)  confirmado=true ;;
    *)         nome="$arg" ;;
  esac
done
[[ -n "$nome" ]] || { ajuda; exit 1; }
if [[ ! "$nome" =~ ^[a-zA-Z0-9._-]{2,30}$ ]]; then
  echo "O nome \"$nome\" não serve: use de 2 a 30 letras sem acento, números, ponto ou hífen." >&2
  exit 1
fi

echo "Este script libera o seu IP público para acessar o ALB do SolidaryTech (API, Grafana e Argo CD)."
echo

passo 1 "Conferindo o AWS CLI, o curl e a sua credencial"
command -v aws >/dev/null || falha "O AWS CLI não foi encontrado. Instale a versão 2: https://aws.amazon.com/cli/"
command -v curl >/dev/null || falha "O curl não foi encontrado."
conta="$(aws_texto sts get-caller-identity --region "$REGIAO" --query Account 2>/dev/null)" \
  || falha "Não há credencial válida da AWS. Use AWS_PROFILE=<perfil> ou rode 'aws configure'."
echo "ok (perfil ${AWS_PROFILE:-padrão}, conta $conta)"

passo 2 "Descobrindo o seu IP público"
# O -f faz um erro HTTP falhar, em vez de a página de erro virar "IP".
ip="$(curl -fsS --max-time 10 https://checkip.amazonaws.com | tr -d '[:space:]')" \
  || falha "Não consegui falar com o checkip.amazonaws.com. Confira a sua conexão."
[[ "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || falha "O checkip não devolveu um IPv4: '$ip'."
echo "$ip"

ler_lista() {
  read -r versao maximo < <(aws_texto ec2 describe-managed-prefix-lists --region "$REGIAO" \
    --prefix-list-ids "$id" --query 'PrefixLists[0].[Version,MaxEntries]')
  entradas="$(aws_texto ec2 get-managed-prefix-list-entries --region "$REGIAO" \
    --prefix-list-id "$id" --query 'Entries[].Cidr' | tr '\t' '\n')"
  total="$(grep -c / <<<"$entradas" || true)"
}

passo 3 "Procurando a allowlist $LISTA"
id="$(aws_texto ec2 describe-managed-prefix-lists --region "$REGIAO" \
  --filters "Name=prefix-list-name,Values=$LISTA" \
  --query 'PrefixLists[0].PrefixListId')"
[[ "$id" == pl-* ]] || falha "A allowlist não existe na região $REGIAO. Ela é criada pelo stage foundation."
ler_lista
echo "$id ($total de $maximo entradas em uso)"

if grep -qx "$ip/32" <<<"$entradas"; then
  echo
  echo "Nada a mudar: o seu IP já está na lista e vale até o próximo destroy."
  exit 0
fi
if (( total >= maximo )); then
  echo
  echo "A lista está cheia. Ela é esvaziada a cada destroy; até lá, peça para removerem uma entrada." >&2
  exit 1
fi

descricao="$nome $(date +%Y-%m-%d)"
cat <<EOF

O que vai mudar na AWS:
  recurso:  prefix list $LISTA ($id), conta $conta, região $REGIAO
  mudança:  + $ip/32  "$descricao"
  efeito:   o security group do ALB passa a aceitar conexões do seu IP nas portas 80 e 443
  validade: até o próximo destroy, que esvazia a lista

EOF
if [[ "$confirmado" != true ]]; then
  read -r -p "Confirma? [s/N] " resposta
  [[ "$resposta" =~ ^[sS]$ ]] || { echo "Nada foi alterado."; exit 0; }
  echo
fi

passo 4 "Gravando a entrada"
# A AWS exige a versão lida da lista: se outra pessoa gravou junto, a gravação falha e o script relê.
for tentativa in 1 2; do
  if erro="$(aws ec2 modify-managed-prefix-list --region "$REGIAO" --prefix-list-id "$id" \
      --current-version "$versao" --add-entries "Cidr=$ip/32,Description=$descricao" 2>&1 >/dev/null)"; then
    echo "ok ($((total + 1)) de $maximo entradas em uso)"
    break
  fi
  [[ $tentativa -eq 1 ]] || falha "A AWS recusou a gravação: $erro"
  printf 'outra pessoa alterou a lista junto, relendo... '
  ler_lista
  if grep -qx "$ip/32" <<<"$entradas"; then echo "o seu IP já entrou"; break; fi
done

echo
echo "Pronto. Para testar: curl https://api.solidarytech.vitaolabs.com.br/ngos"
