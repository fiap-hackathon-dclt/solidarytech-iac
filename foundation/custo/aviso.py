import json
import logging
import os
from datetime import datetime, timedelta, timezone
from urllib.request import Request, urlopen

import boto3
from botocore.config import Config

log = logging.getLogger()

# Fuso fixo: o Brasil não tem horário de verão, e a Lambda pode vir sem a lista de fusos.
BRASILIA = timezone(timedelta(hours=-3))
# Com o ambiente destruído, o dia custa ~US$ 0,10: abaixo disto, não entra na média.
DIA_LIGADO_USD = 1
DESTROY = "https://github.com/fiap-hackathon-dclt/solidarytech-iac/actions/workflows/iac-destroy.yml"
# O padrão do boto3 espera 60 s: a Lambda seria encerrada antes de conseguir avisar.
DESISTE_CEDO = Config(connect_timeout=3, read_timeout=8, retries={"total_max_attempts": 2})


def handler(evento, contexto):
    enviar(montar(tentar(saldo), tentar(gasto_por_dia), tentar(ambiente_ligado), float(os.environ["CREDITO_BAIXO_USD"])))


def tentar(consulta):
    """Devolve o valor e o motivo da falha: uma consulta que falha não leva as outras junto."""
    try:
        return consulta(), None
    except Exception as erro:
        log.exception("Falhou a consulta: %s", consulta.__name__)
        # Num tempo esgotado, o boto3 deixa o response vazio.
        codigo = (getattr(erro, "response", None) or {}).get("Error", {}).get("Code")
        return None, codigo or type(erro).__name__


def aws(servico, **opcoes):
    return boto3.client(servico, config=DESISTE_CEDO, **opcoes)


def saldo():
    # Esta API só existe em us-east-1.
    conta = aws("freetier", region_name="us-east-1").get_account_plan_state()
    return float(conta["accountPlanRemainingCredits"]["amount"])


def gasto_por_dia():
    """Os últimos 7 dias, sem hoje: a AWS leva até um dia para fechar a conta."""
    hoje = datetime.now(BRASILIA).date()
    dias = aws("ce", region_name="us-east-1").get_cost_and_usage(
        TimePeriod={"Start": str(hoje - timedelta(days=7)), "End": str(hoje)},
        Granularity="DAILY",
        Metrics=["UnblendedCost"],
        # Só o uso: somando o crédito, todo dia daria zero.
        Filter={"Dimensions": {"Key": "RECORD_TYPE", "Values": ["Usage"]}},
    )["ResultsByTime"]
    return [float(dia["Total"]["UnblendedCost"]["Amount"]) for dia in dias]


def ambiente_ligado():
    return bool(aws("eks").list_clusters()["clusters"])


def montar(credito, gastos, ligado, credito_baixo):
    return "\n".join([*linhas_do_credito(*credito, credito_baixo), *linhas_do_gasto(*gastos, credito[0]), linha_do_ambiente(*ligado)])


def linhas_do_credito(credito, falha, credito_baixo):
    if falha:
        return [f"<!channel> :warning: Não consegui ler o crédito da AWS ({falha}). Confira no console."]
    linha = f"*Crédito da AWS: {dolar(credito)}*"
    if credito < credito_baixo:
        linha = f"<!channel> :rotating_light: {linha}. Está acabando: o que passar dele vai para o cartão."
    return [linha]


def linhas_do_gasto(gastos, falha, credito):
    if falha:
        return [f"Não consegui ler o gasto por dia ({falha})."]
    linhas = [f"Gasto de ontem, até agora: {dolar(gastos[-1])}"]
    # Ontem fica fora da média: de manhã, a AWS ainda pode não ter somado tudo.
    ligados = [gasto for gasto in gastos[:-1] if gasto >= DIA_LIGADO_USD]
    if ligados:
        media = sum(ligados) / len(ligados)
        linhas.append(f"Dia com o ambiente ligado: {dolar(media)}, em média")
        if credito is not None:
            linhas.append(f"Dias assim que ainda cabem no crédito: {int(credito / media)}")
    return linhas


def linha_do_ambiente(ligado, falha):
    if falha:
        return f"Não consegui ver se há cluster no ar ({falha})."
    if ligado:
        return f":bulb: O ambiente está *ligado*. Se ninguém está usando, <{DESTROY}|rode o Destroy>."
    # Só o cluster é consultado: um destroy pela metade pode ter deixado o resto de pé.
    return "Nenhum cluster no ar."


def dolar(valor):
    return f"US$ {valor:.2f}".replace(".", ",")


def enviar(texto):
    url = aws("ssm").get_parameter(Name=os.environ["WEBHOOK_PARAMETER"], WithDecryption=True)["Parameter"]["Value"]
    pedido = Request(url, json.dumps({"text": texto}).encode(), {"Content-Type": "application/json"})
    with urlopen(pedido, timeout=10):
        pass
