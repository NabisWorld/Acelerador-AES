# Semana 7 — Integração do MiniSoC e verificação funcional

## 1. Objetivos

Integrar os módulos desenvolvidos nas semanas anteriores no `minisoc_top`, implementar os mecanismos de comunicação entre domínios de clock, controlar a sequência de reset dependente do PLL e garantir a transferência de propriedade da memória. Validar o fluxo de operação ponta a ponta descrito no Block Guide e iniciar as análises estáticas de Lint e CDC para preparar a entrega do RTL v1.0.

## 2. Atividades realizadas

### 2.1. Comunicação entre domínios de clock (CDC)

Foram implementados os módulos `minisoc_cdc_cmd.sv` e `minisoc_cdc_status.sv`. O primeiro transporta um pacote de 356 bits contendo chave, IV, contador, número de blocos, modo de operação e seleção de cifragem/decriptação. A transferência utiliza dados mantidos estáveis durante o handshake, com sinais de requisição e confirmação por toggle e sincronizadores de dois estágios.

O segundo reutiliza esse mecanismo para transmitir um pacote de status de 13 bits, incluindo BUSY, DONE, ERROR, BLOCKS_DONE e um identificador de época da operação. As atualizações intermediárias podem ser agrupadas, preservando o envio do status terminal e a coerência dos campos recebidos. A estrutura SPI implementada anteriormente foi mantida.

### 2.2. Controle de clock e reset

Foi implementado o módulo `minisoc_reset_ctrl.sv` para manter o domínio operacional do AES em reset até a indicação de lock do PLL e liberar o reset de maneira sincronizada com `sys_clk`. Foram integrados mecanismos de controle para impedir o desligamento normal do PLL enquanto uma operação ou transferência de propriedade estiver pendente. A segurança física dos cruzamentos e da lógica de clock/reset ainda depende das análises estáticas.

### 2.3. Controle de propriedade da memória

Foi implementado o módulo `minisoc_mem_ownership.sv` para controlar o acesso à memória single-port de 1024 × 32 bits pelo domínio externo ou pelo AES. A transferência de propriedade emprega uma sequência de fechamento do clock do proprietário anterior, seleção da rota e abertura do clock do novo proprietário, evitando a habilitação simultânea no modelo RTL. Foram testadas a exclusão de acessos, a retenção dos dados, a troca de proprietário e situações de clock interrompido. A validação estática da lógica de clock gating e multiplexação permanece pendente.

### 2.4. Integração do top-level

O `minisoc_top.sv` integrou SPI, PLL mock, controle de reset, transportes CDC, controlador de memória e acelerador AES, mantendo a interface externa prevista para o MiniSoC. Foram implementadas a coordenação da aceitação de START, a captura das configurações, a disponibilização do status e a devolução da memória ao domínio externo. A compatibilidade formal de todas as interfaces com o Block Guide ainda deve ser conferida no fechamento da entrega.

## 3. Verificação funcional

As simulações foram realizadas no Synopsys VCS X-2025.06-SP2, utilizando testbenches autoverificáveis.

| Testbench | Casos aprovados | Checks aprovados | Falhas |
|---|---:|---:|---:|
| `minisoc_cdc_cmd_tb.sv` | 12/12 | 927 | 0 |
| `minisoc_cdc_status_tb.sv` | 18/18 | 25.794 | 0 |
| `minisoc_mem_ownership_tb.sv` | 18/18 | 48.150 | 0 |
| `minisoc_top_tb.sv` | 20/20 | 2.229.270 | 0 |
| **Total** | **68/68** | **2.304.141** | **0** |

A regressão adicional de `minisoc_memory` apresentou 10 casos e 2.081 checks aprovados, totalizando 78 casos e 2.306.222 checks quando incluída na contabilização. O controlador de reset também foi aprovado funcionalmente; sua contagem de checks não foi incluída por não estar disponível no registro consolidado.

O teste integrado contemplou o fluxo de 14 passos do Block Guide, incluindo escrita na memória, configuração via SPI, habilitação do PLL, espera pelo lock, transferência de propriedade, START, acompanhamento de DONE/ERROR e leitura dos resultados. Foram exercitados ECB, CBC e CTR em cifragem e decriptação, as quatro configurações do divisor do PLL, operações com até 256 blocos, configurações inválidas e cenários de reset e desligamento do PLL. O resultado da simulação integrada foi PASS, com 20 casos aprovados e nenhuma falha nos checks executados. Esses resultados representam verificação funcional, não cobertura formal ou certificação de CDC/RDC.

## 4. Análise estática — SpyGlass

Foi iniciada a análise `lint/lint_rtl` do `minisoc_top` utilizando o Synopsys SpyGlass X-2025.06-SP2. A primeira execução carregou 20 arquivos RTL e enumerou 292 regras, reportando 31 mensagens: dois erros, 26 avisos e três mensagens informativas, sem waivers aplicados.

Os erros `SYNTH_5273` e `ErrorAnalyzeBBox` estão associados à configuração `mthresh`: a memória de 32.768 bits excede o limite de 4.096 bits da execução e foi tratada como black box. A correção proposta é aumentar o limite de análise e repetir o Lint, sem alterar a capacidade da memória. Essa correção ainda não foi executada ou validada.

Os avisos foram agrupados em uso de reset assíncrono em outras funções (12), organização das FSMs (7), atribuições sequenciais sobrepostas (3 + 2) e sinais não utilizados (2). A avaliação individual dessas ocorrências e sua eventual correção ou justificativa permanecem pendentes. Os relatórios brutos permanecem no servidor, sujeitos às regras de licenciamento e confidencialidade do programa.

## 5. Problemas encontrados e decisões

Durante a integração, foram necessários ajustes no testbench SPI para respeitar o encerramento das transações e na arquitetura de controle de propriedade para permitir acesso externo pelo clock de memória. A verificação funcional integrada foi aprovada após esses ajustes. A execução de Lint evidenciou uma limitação de configuração que impediu a análise interna da memória, além de avisos que exigem avaliação técnica. Optou-se por preservar a versão funcionalmente validada e adiar alterações de RTL até identificar quais ocorrências efetivamente exigem correção.

## 6. Próximos passos

- Ajustar `mthresh` e repetir a análise de Lint, confirmando a resolução da black box e investigando novas mensagens, caso existam.
- Revisar os avisos relevantes e corrigir ou justificar as ocorrências conforme a metodologia do projeto.
- Configurar clocks, resets e relações entre domínios no SpyGlass; executar a análise estrutural de CDC do MiniSoC completo e avaliar RDC e estruturas de clock gating/multiplexação.
- Executar regressões funcionais após alterações de RTL e consolidar os resultados estáticos e funcionais.
- Atualizar Makefile, README e documentação de integração; conferir as interfaces com o Block Guide e organizar os scripts e relatórios cuja distribuição seja autorizada.
- Criar a tag `rtl-v1.0` e realizar a entrega ao parceiro de verificação após atender aos critérios de fechamento.

## 7. Conclusão

A Semana 7 estabeleceu uma versão integrada e funcional do acelerador AES, com os mecanismos de comunicação entre domínios, controle de reset e transferência de propriedade da memória implementados e testados. O fluxo ponta a ponta foi aprovado nas simulações realizadas. A análise estática foi iniciada, mas ainda não concluída; por isso, o RTL não é apresentado como aprovado para sign-off nem como entrega final v1.0. O próximo esforço será dedicado à resolução e análise das ocorrências de Lint, à verificação CDC/RDC e à consolidação da entrega.
