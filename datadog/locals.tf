locals {
  # Os limiares das ADRs 0078 e 0088: o nome, a consulta e a mensagem de cada monitor leem daqui.
  limites = {
    erros              = { aviso = 5, critico = 10 }    # E1, % das respostas
    latencia           = { aviso = 250, critico = 500 } # L1, ms
    fila_latencia      = { aviso = 1, critico = 3 }     # L2, s
    fila_envio         = { aviso = 1, critico = 5 }     # E2, falhas
    fila_processamento = { aviso = 25, critico = 80 }   # E3, falhas
    fila_pendentes     = { aviso = 50, critico = 150 }  # T1, doações
    ngo_pai            = { critico = 3 }                # pai do composto, % das respostas (ADR 0085)
  }

  # O nível de cada situação, como na ADR 0084. SEV1 e SEV2 tocam no PagerDuty (ADR 0094).
  niveis = {
    "erros/donation-service"     = { aviso = "SEV2", critico = "SEV1" }
    "erros/ngo-service"          = { aviso = "SEV4", critico = "SEV2" }
    "erros/volunteer-service"    = { aviso = "SEV4", critico = "SEV3" }
    "erros/analytics-service"    = { aviso = "SEV4", critico = "SEV3" }
    "latencia/donation-service"  = { aviso = "SEV4", critico = "SEV2" }
    "latencia/ngo-service"       = { aviso = "SEV4", critico = "SEV3" }
    "latencia/volunteer-service" = { aviso = "SEV4", critico = "SEV3" }
    "latencia/analytics-service" = { aviso = "SEV4", critico = "SEV3" }
    fila_latencia                = { aviso = "SEV4", critico = "SEV3" }
    fila_envio                   = { aviso = "SEV3", critico = "SEV2" }
    fila_processamento           = { aviso = "SEV4", critico = "SEV2" } # toca pelo composto (ADR 0085)
    fila_pendentes               = { aviso = "SEV4", critico = "SEV3" }
  }

  # janela em minutos, maior onde há pouco tráfego (ADR 0079).
  servicos = {
    donation-service = {
      janela  = 5
      afeta   = "o registro das doações, o caminho crítico"
      depende = "o banco `rds-${var.project}-donation`"
    }
    ngo-service = {
      janela  = 5
      afeta   = "a lista e o cadastro de ONGs, e o processamento de cada doação da fila"
      depende = "o banco `rds-${var.project}-ngo`"
    }
    analytics-service = {
      janela  = 10
      afeta   = "a consulta dos totais por causa e por ONG"
      depende = "a tabela `SolidaryTechAnalytics` do DynamoDB"
    }
    volunteer-service = {
      janela  = 10
      afeta   = "o cadastro de voluntários"
      depende = "a tabela `SolidaryTechVolunteers` do DynamoDB"
    }
  }

  tags = [
    "project:${var.project}",
    "env:${var.environment}",
    "managed-by:terraform",
  ]
}
