# Estabilização da Verificação Funcional — Fase B

## 1. Identificação

- Projeto: Acelerador AES — MiniSoC AES.
- Data: 23/12/2026.
- Branch: stabilization/v1.0.
- Commit de origem: e570917.

## 2. Correções implementadas

- Remoção das referências à Semana 1 no Makefile.
- Correção das dependências de compilação.
- Inclusão do testbench de controle do AES.
- Validação automática dos resultados das simulações.
- Padronização das dependências Python.
- Validação da reprodutibilidade dos vetores.
- Implementação da regressão funcional consolidada.

## 3. Resultados

| Verificação | Resultado |
|---|---|
| Validação automática das simulações | 3/3 |
| Golden Model | PASS |
| Semana 2 | 3/3 |
| Semana 3 | 5/5 |
| Semana 4 | 2/2 |
| Semana 5 | 3/3 |
| Semana 6 | 3/3 |
| Semana 7 | 5/5 |
| Regressão funcional | 21/21 |
| Reprodutibilidade dos vetores | 55/55 |
| Código de saída | 0 |

## 4. Avisos conhecidos

Foram identificados 72 avisos Lint-[NS] em 12 testbenches.

As ocorrências correspondem a esperas temporais,
bordas de clock e esperas por múltiplos ciclos.

Classificação: não bloqueantes para a regressão funcional.

Não foram identificadas ocorrências dessa categoria no RTL.

## 5. Evidências

Identificador da execução:

20261223_005201_399953232

Log:

verification/make/20261223_005201_399953232/regression.log

SHA-256:

d45d7bc3d8fd9110af737a8dd3bc2113fa09b4591e422b05f5587fd34ec6cab5

Os resultados brutos permanecem protegidos pelo .gitignore.

## 6. Preservação das baselines

- RTL sem alterações em relação ao commit de origem.
- Tag rtl-v1.0-rc1 preservada.
- Tag synthesis-v1.0-rc1 preservada.
- Baselines anteriores de síntese e equivalência preservadas.

## 7. Pendências remanescentes

- 21 avisos de lint RTL do SpyGlass.
- 10 erros de CDC.
- 11 avisos de CDC.

Essas ocorrências serão tratadas nas próximas fases.

## 8. Parecer técnico

Regressão funcional aprovada.

A aprovação está limitada aos cenários verificados e
não representa sign-off estrutural ou temporal do RTL.
