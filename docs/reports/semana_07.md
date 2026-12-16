# Semana 7 — Integração do MiniSoC e verificação funcional

## 1. Objetivos

Integrar os módulos desenvolvidos nas semanas anteriores no `minisoc_top`, implementar os mecanismos de comunicação entre domínios de clock, controlar a sequência de reset dependente do PLL e garantir a transferência de propriedade da memória.

Validar o fluxo de operação ponta a ponta descrito no Block Guide, realizar análises estáticas de Lint e CDC e preparar a entrega do RTL v1.0.

## 2. Atividades realizadas

### 2.1. Comunicação entre domínios de clock (CDC)

Foram implementados os módulos `minisoc_cdc_cmd.sv` e `minisoc_cdc_status.sv`.

O primeiro transporta um pacote de 356 bits contendo chave, IV, contador, número de blocos, modo de operação e seleção de cifragem/decriptação. A transferência utiliza dados mantidos estáveis durante o handshake, com sinais de requisição e confirmação por toggle e sincronizadores de dois estágios.

O segundo reutiliza esse mecanismo para transmitir um pacote de status de 13 bits, incluindo BUSY, DONE, ERROR, BLOCKS_DONE e um identificador de época da operação. As atualizações intermediárias podem ser agrupadas, preservando o envio do status terminal e a coerência dos campos recebidos.

Durante a análise estrutural de CDC, foi identificada uma violação `Ac_glitch03` associada ao sinal `status_idle_o`, anteriormente produzido por lógica combinacional.

Como correção, o sinal passou a ser registrado no domínio `sys_clk`, antes de sua transferência para o domínio always-on. A alteração foi validada por simulação isolada, regressão do top-level e nova análise estrutural de CDC.

A estrutura de comunicação SPI desenvolvida anteriormente foi mantida.

### 2.2. Controle de clock e reset

Foi implementado o módulo `minisoc_reset_ctrl.sv` para manter o domínio operacional do AES em reset até a indicação de lock do PLL e liberar o reset de maneira sincronizada com `sys_clk`.

Foram integrados mecanismos de controle para impedir o desligamento normal do PLL enquanto uma operação ou transferência de propriedade estiver pendente.

A análise estática identificou ocorrências relacionadas à distribuição e sincronização dos sinais de reset, especialmente na interface SPI. Essas ocorrências foram documentadas para avaliação posterior, considerando que o clock serial pode permanecer interrompido entre transações.

### 2.3. Controle de propriedade da memória

Foi implementado o módulo `minisoc_mem_ownership.sv` para controlar o acesso à memória single-port de 1024 × 32 bits pelo domínio externo ou pelo AES.

A transferência de propriedade emprega uma estratégia break-before-make, composta pelas seguintes etapas:

1. Fechamento do clock do proprietário anterior.
2. Confirmação sincronizada do fechamento.
3. Seleção da nova rota de acesso.
4. Abertura do clock do novo proprietário.
5. Confirmação da transferência de propriedade.

Foram testadas a exclusão de acessos, a retenção dos dados, a troca de proprietário, o cancelamento de solicitações e situações de clock interrompido.

A análise funcional foi aprovada. Entretanto, permanecem violações estruturais associadas ao gate externo, à multiplexação de clocks e aos barramentos compartilhados.

A manutenção de `mem_clk` em nível baixo durante a transferência de propriedade constitui uma condição adicional proposta pela implementação atual e necessita de alinhamento com o instrutor.

### 2.4. Integração do top-level

O `minisoc_top.sv` integrou SPI, PLL mock, controle de reset, transportes CDC, controlador de memória e acelerador AES, mantendo os nomes, direções e larguras dos sinais externos definidos na seção 3 do Block Guide.

Foram implementadas a coordenação da aceitação de START, a captura das configurações, a disponibilização do status e a devolução da memória ao domínio externo.

Também foram implementados mecanismos para evitar a aceitação de operações simultâneas e preservar a disponibilidade do clock durante operações pendentes.

A implementação atual contempla os modos ECB, CBC e CTR. Os modos PCBC, CFB e OFB permanecem como limitações conhecidas do RTL v1.0, conforme o cronograma do projeto.

## 3. Verificação funcional

As simulações foram realizadas no Synopsys VCS X-2025.06-SP2, utilizando testbenches autoverificáveis.

| Testbench | Casos aprovados | Checks aprovados | Falhas |
|---|---:|---:|---:|
| `minisoc_cdc_cmd_tb.sv` | 12/12 | 927 | 0 |
| `minisoc_cdc_status_tb.sv` | 18/18 | 26.052 | 0 |
| `minisoc_mem_ownership_tb.sv` | 18/18 | 48.150 | 0 |
| `minisoc_top_tb.sv` | 20/20 | 2.229.270 | 0 |
| **Total** | **68/68** | **2.304.399** | **0** |

A regressão adicional de `minisoc_memory` apresentou 10 casos e 2.081 checks aprovados, totalizando 78 casos e 2.306.480 checks quando incluída na contabilização.

O controlador de reset também foi aprovado funcionalmente, mas sua quantidade de checks não foi incluída no total por não estar disponível no registro consolidado.

Os valores correspondem às últimas execuções registradas de cada testbench e não a uma única execução automatizada de regressão.

### 3.1. Verificação do CDC de comandos e status

O CDC de comandos foi avaliado em diferentes frequências de clock, incluindo cenários de backpressure, integridade dos dados, comandos consecutivos, interrupção do clock de destino e reset durante transferências.

O teste apresentou 58 comandos aceitos, 57 entregues e um cancelamento intencional provocado por reset.

Após a correção do `status_idle_o`, o CDC de status apresentou:

- 18 casos aprovados.
- 26.052 checks aprovados.
- 498 atualizações aceitas.
- 497 atualizações entregues.
- Uma atualização intencionalmente cancelada por reset.
- Nenhuma atualização pendente ao final da simulação.

Os cancelamentos correspondem a cenários previstos pelos testbenches e não representam falhas de transferência.

### 3.2. Verificação integrada

O teste integrado contemplou o fluxo de 14 passos do Block Guide, incluindo escrita na memória, configuração via SPI, habilitação do PLL, espera pelo lock, transferência de propriedade, START, acompanhamento de DONE/ERROR e leitura dos resultados.

Foram exercitados ECB, CBC e CTR em cifragem e decriptação, as quatro configurações do divisor do PLL, operações com até 256 blocos, configurações inválidas e cenários de reset e desligamento do PLL.

Após a correção do CDC de status, a regressão integrada apresentou:

| Indicador | Resultado |
|---|---:|
| Casos executados | 20 |
| Casos aprovados | 20 |
| Checks aprovados | 2.229.270 |
| Checks com falha | 0 |
| Frames SPI | 494 |
| Escritas externas | 2.145 |
| Leituras externas | 2.147 |
| Operações AES iniciadas | 16 |
| Escritas AES | 2.108 |

O resultado foi PASS, mantendo os mesmos indicadores da regressão anterior à correção.

Esses resultados representam verificação funcional nos cenários testados, não cobertura formal ou certificação de CDC/RDC.

## 4. Análise estática — SpyGlass

As análises estáticas foram realizadas utilizando o Synopsys SpyGlass X-2025.06-SP2, com os objetivos `lint/lint_rtl`, `cdc/cdc_setup_check` e `cdc/cdc_verify_struct`.

### 4.1. RTL Lint

A primeira execução reportou 31 mensagens, sendo dois erros, 26 warnings e três mensagens informativas.

Os erros `SYNTH_5273` e `ErrorAnalyzeBBox` estavam associados ao limite de análise de memória definido por `mthresh`. A memória de 32.768 bits excedia o limite inicial de 4.096 bits e era tratada como black box.

O parâmetro foi ajustado para 40.000, permitindo a análise da memória sem alterar sua capacidade ou estrutura RTL.

Também foram realizados ajustes nas atribuições sequenciais do top-level e nas conexões de saídas não utilizadas do AES Engine.

A execução consolidada apresentou:

| Indicador | Inicial | Final |
|---|---:|---:|
| Erros | 2 | 0 |
| Warnings | 26 | 21 |
| Informações | 3 | 2 |
| Total | 31 | 23 |
| Waivers | 0 | 0 |

Os warnings remanescentes foram classificados em três grupos:

| Regra | Quantidade |
|---|---:|
| `AsyncResetOtherUse` | 12 |
| `SepStateNextLogic` | 7 |
| `W287b` | 2 |

As mensagens estão relacionadas ao uso auxiliar de sinais de reset, à organização das FSMs e a duas portas `busy_o` intencionalmente desconectadas.

As ocorrências foram registradas para tratamento ou justificativa técnica.

### 4.2. Configuração de CDC e investigação dos clocks

Foram realizadas análises incrementais de configuração dos domínios de clock, incluindo cenários dinâmicos e configurações estáticas de ownership externo e AES.

Durante essa investigação, foram identificadas mensagens associadas à convergência dos clocks no multiplexador da memória e à interpretação de sinais de habilitação como clocks derivados.

A utilização de `clock_sense` permitiu ajustar a interpretação do sinal de habilitação do gate AES pelo SpyGlass.

O cenário diagnóstico com ownership AES e divisor /1 apresentou zero erros e zero warnings de setup.

Esse resultado está restrito ao cenário estático analisado e não representa aprovação da troca dinâmica de ownership.

Para a análise estrutural consolidada, foi utilizada uma modelagem conservadora de quatro domínios:

| Clock | Frequência considerada |
|---|---:|
| `clk` | 2 GHz |
| `spi_sclk` | 25 MHz |
| `mem_clk` | 200 MHz |
| `sys_clk` | 2 GHz |

O `sys_clk` foi tratado como um domínio separado para permitir a investigação dos cruzamentos de comando e status. Sua relação física com o clock de referência deverá ser refinada nas etapas seguintes.

### 4.3. CDC estrutural consolidado

A análise estrutural V2 apresentou inicialmente 11 erros, 12 warnings e 59 mensagens informativas.

Após o registro do `status_idle_o`, foi executada uma nova análise, mantendo a configuração de clocks e resets.

| Indicador | CDC V2 | CDC final |
|---|---:|---:|
| Erros | 11 | 10 |
| Warnings | 12 | 11 |
| Informações | 59 | 58 |
| Total de mensagens | 82 | 79 |
| Domínios de clock | 4 | 4 |
| Cruzamentos sincronizados | 16 | 16 |
| Cruzamentos não sincronizados | 5 | 5 |
| Black boxes | 0 | 0 |
| Registradores sem clock definido | 0 | 0 |
| Waivers | 0 | 0 |

A violação `Ac_glitch03` foi eliminada.

Também deixaram de ser reportadas três ocorrências `Ac_coherency06`, enquanto duas novas mensagens de convergência foram identificadas. Essas novas ocorrências permanecem em avaliação.

### 4.4. Violações remanescentes

Os dez erros de CDC foram distribuídos nos seguintes grupos:

| Regra | Quantidade | Descrição |
|---|---:|---|
| `Reset_sync02` | 2 | Reset do SPI gerado em outro domínio |
| `Ac_unsync01` | 1 | Controle assíncrono do gate externo |
| `Ac_unsync02` | 4 | Cruzamentos dos barramentos da memória |
| `Clock_glitch05` | 2 | Convergência assíncrona na lógica de clock |
| `Clock_info05` | 1 | Multiplexador de clocks com seleção dinâmica |

Os onze warnings de CDC foram classificados da seguinte forma:

| Regra | Quantidade |
|---|---:|
| `Ac_conv01` | 2 |
| `Ac_conv02` | 3 |
| `Ac_conv03` | 1 |
| `Clock_check07` | 1 |
| `Reset_sync04` | 4 |

As 42 mensagens remanescentes de lint e CDC foram organizadas no documento [Pendências técnicas do RTL v1.0](pendencias_rtl_v1.0.md), incluindo suas causas prováveis, riscos, prioridades propostas e possíveis estratégias de tratamento.

Não foram aplicados waivers nem restrições destinadas exclusivamente a ocultar as violações da análise consolidada.

## 5. Problemas encontrados e decisões

Durante o desenvolvimento e a integração, foram identificados problemas relacionados à configuração das ferramentas, à organização do RTL e à segurança das estruturas de comunicação entre domínios.

Os principais problemas tratados foram:

- Limitação de análise da memória pelo parâmetro `mthresh`.
- Atribuições sequenciais sobrepostas no top-level.
- Sinalização de saídas não utilizadas no AES Engine.
- Interpretação de sinais de habilitação durante a propagação dos clocks no SpyGlass.
- Glitch estrutural associado ao sinal `status_idle_o`.

Permanecem em discussão as condições de liberação do reset SPI e a segurança da comutação dos clocks da memória.

Optou-se por preservar a arquitetura funcionalmente validada até que as condições adicionais de integração sejam discutidas com o instrutor, evitando alterações que possam comprometer o protocolo definido pelo Block Guide.

Essas decisões não representam encerramento ou aprovação das violações remanescentes.

## 6. Organização e reprodutibilidade

Foram preparados scripts Tcl e arquivos SGDC para reprodução das análises realizadas, organizados em `scripts/spyglass/`.

O `.gitignore` foi revisado para evitar o versionamento de bancos internos, executáveis e diretórios temporários das ferramentas EDA.

O Makefile e o README foram revisados para contemplar as verificações das semanas 6 e 7 e documentar o estado atual do projeto.

A execução automatizada dos novos alvos e scripts ainda necessita de validação no ambiente institucional.

Os relatórios originais das ferramentas permanecem preservados no servidor. O versionamento de cópias revisadas depende da confirmação das regras de confidencialidade e distribuição do programa.

## 7. Limitações conhecidas

- Modos PCBC, CFB e OFB previstos para a Semana 10.
- Violações de CDC relacionadas ao reset SPI.
- Segurança física do gate externo e da troca de ownership.
- Cruzamentos dos barramentos da memória compartilhada.
- Convergência de sinais sincronizados e múltiplos sincronizadores de reset.
- Modelagem definitiva dos clocks para análise temporal.
- Ausência de validação física da lógica de clock gating e multiplexação.

O PLL utilizado nesta etapa é um modelo RTL de integração, não uma macro física.

## 8. Próximos passos

- Validar as justificativas das violações remanescentes com o instrutor.
- Alinhar as condições de operação do reset SPI e da transferência de propriedade da memória.
- Validar os novos comandos de automação.
- Organizar os relatórios autorizados para versionamento.
- Consolidar a entrega do RTL v1.0 ao verificador parceiro.
- Desenvolver as restrições temporais e o fluxo de síntese da Semana 8.
- Tratar as pendências técnicas conforme a prioridade e as orientações recebidas.

## 9. Conclusão

A Semana 7 estabeleceu uma versão integrada e funcional do acelerador AES, incluindo os mecanismos de comunicação entre domínios, controle de reset e transferência de propriedade da memória.

O fluxo ponta a ponta foi aprovado nas simulações realizadas, com 20 casos e 2.229.270 checks aprovados.

As análises estáticas permitiram eliminar os erros de lint e corrigir uma violação estrutural de CDC relacionada ao controle de status.

O RTL encontra-se funcionalmente validado nos cenários testados e constitui um candidato à versão v1.0. Entretanto, permanecem dez erros e onze warnings de CDC, além de 21 warnings de lint, registrados para tratamento ou justificativa.

O fechamento definitivo da entrega depende da revisão das pendências, da validação das condições adicionais de integração e do atendimento aos critérios de aceite estabelecidos pelo cronograma do projeto.