# Pendências técnicas — RTL v1.0

**Projeto:** MiniSoC AES — Acelerador AES com interface SPI e baixo consumo  
**Etapa:** Semana 7 — Integração e verificação RTL  
**Referência:** análise consolidada de 15/12/2026, SpyGlass X-2025.06-SP2  
**Estado:** validação funcional aprovada nos cenários executados; fechamento CDC pendente.

## 1. Objetivo e baseline

Este documento acompanha as mensagens ainda abertas, suas causas prováveis, riscos, ações propostas e critérios de encerramento. Não constitui waiver, aprovação do instrutor ou signoff. As prioridades são propostas de engenharia, não exigências adicionais aprovadas do Block Guide.

| Análise | Erros | Warnings | Informações | Waivers |
|---|---:|---:|---:|---:|
| Lint RTL | 0 | 21 | 2 | 0 |
| CDC estrutural V2 (anterior) | 11 | 12 | 59 | 0 |
| CDC estrutural final | 10 | 11 | 58 | 0 |

**Total aberto: 42 mensagens** (10 erros CDC, 11 warnings CDC, 21 warnings lint). Uma mensagem pode agrupar múltiplos sinais; não são necessariamente 42 defeitos independentes.

O CDC final reportou 53.508 instâncias elaboradas, zero black boxes, quatro clocks/domínios, um reset declarado e nenhum registrador sem definição de clock. Foram identificados 21 cruzamentos (16 sincronizados e 5 não sincronizados). Não há `set_case_analysis`, `quasi_static`, `assume_path` ou `cdc_false_path` na configuração final. `sys_clk` foi declarado como domínio separado para diagnóstico conservador; não é fisicamente independente de `clk`. A relação de clocks gerados e os modos do PLL precisam ser tratados na etapa de constraints/timing.

## 2. Erros CDC — 10 mensagens

Todos os itens abaixo permanecem **abertos**. Referências de linha são do relatório final, podendo mudar com o RTL.

### CDC-01 — Reset_sync02 (2) | Alta

- `rtl/minisoc_spi/minisoc_spi.sv:200`: `rst_rx_n` → `rx_shift_q[0]`.
- Mesmo arquivo, linha 222: `ref_rst_n` → `rx_frame_q[0]`.
- Causa: reset originado no domínio `clk`, aplicado a registradores de `spi_sclk`.
- Risco: recuperação/remoção e liberação não sincronizada com a primeira borda serial; recepção incorreta após reset.
- Tratamento: discutir com o instrutor as condições de inicialização (CS inativo e intervalo seguro antes da primeira transação), ou arquitetura de reset compatível com clock serial parado. Não inserir dois FFs em SCLK indiscriminadamente: podem consumir as primeiras bordas úteis. Não exigir clocks extras ou modificar o protocolo sem aprovação.
- Encerramento: solução ou contrato temporal aprovado, análise recovery/removal, testes de primeira transação, reset durante frame e retomada, CDC reexecutado e justificativa formal se aplicável.

### CDC-02 — Ac_unsync01 (1) | Alta

- `rtl/minisoc_mem/minisoc_mem_ownership.sv:79`: `ref_rst_sync_q[1]` (clk) → latch `ext_gate_q` (mem_clk); relatório indica dois sinais de origem.
- Causa provável: controle assíncrono do latch transparente com `mem_clk` baixo.
- Risco: mudança próxima ao fechamento do latch, metastabilidade ou pulso indevido no clock efetivo; relógio externo parado alto impede o fechamento até retornar a zero.
- Tratamento: validar com instrutor a exigência proposta de manter `mem_clk` baixo durante a troca e estabilizar o pedido antes da retomada. Avaliar implementação de clock gating apropriada à tecnologia e protocolo de confirmação. Um sincronizador convencional pode impedir a abertura sem bordas preparatórias.
- Encerramento: contrato de interface aprovado ou RTL corrigido, prova de exclusão e estabilidade, testes com clock parado/retomada e análise física de gating e largura de pulso.

### CDC-03 — Ac_unsync02 (4) | Alta, dependente de CDC-02/04/05

| Mensagem | Localização | Caminho reportado |
|---|---|---|
| 2A | `minisoc_aes_top.sv:397` | `ram_rdata_q[31:0]` (mem_clk) → `block_in_q[127:0]` (sys_clk) |
| 3A | `minisoc_memory.sv:88` | `block_out_q[127:0]` (sys_clk) → `mem[1023:0][31:0]` (mem_clk); múltiplas origens |
| 44 | `minisoc_memory.sv:90` | `mem_i_addr[9:0]` (mem_clk) → `ram_rdata_q[31:0]` (sys_clk); múltiplas origens |
| 26 | `minisoc_top.sv:34` | `ram_rdata_q[31:0]` (sys_clk) → `mem_o_data[31:0]` (mem_clk) |

- Causa provável: ferramenta considera caminhos alternativos do porto único multiplexado, sem demonstrar exclusão temporal entre proprietários.
- Risco: captura de dados/endereço de outro domínio, leitura de dado antigo ou corrupção de memória se a exclusão falhar.
- Tratamento: comprovar que clock, endereço, dado e WE correspondem ao mesmo proprietário em cada acesso; verificar que somente o proprietário atual consome a saída registrada e que a rota permanece estável durante o acesso. Avaliar cenários estáticos externo/AES como complemento à análise dinâmica, não como substituto.
- Encerramento: evidências de exclusão mútua e coerência, testes de transferência/cancelamento/reset e justificativa aprovada ou correção dos caminhos realmente inseguros. Não sincronizar cada bit dos barramentos de forma independente.

### CDC-04 — Clock_glitch05 (2) | Alta

- `rtl/minisoc_mem/minisoc_memory.sv:69`: `aes_gate_q` e `route_aes_q` convergem com clocks de domínios diferentes em `ram_clk` (mensagens 8C e 8D).
- Causa provável: seleção dinâmica de clocks efetivos por MUX; a ferramenta não demonstra a sequência break-before-make.
- Risco: pulsos espúrios, estreitos ou acessos adicionais, inclusive durante reset.
- Tratamento: verificar FSM de ownership, confirmação sincronizada de fechamento, mudança de rota com ambos os clocks efetivos baixos, abertura posterior e manutenção do PLL até a devolução. Avaliar células apropriadas de gating/MUX e timing físico. O reset pode interromper pulsos; não presumir segurança fora da operação nominal.
- Encerramento: invariantes verificadas, restrições de interface aprovadas, checagem de clock gating/minimum pulse width e nova análise CDC/timing, com justificativa validada se necessária.

### CDC-05 — Clock_info05 (1) | Média (dependente de CDC-04)

- `rtl/minisoc_mem/minisoc_memory.sv:69`: dois clocks convergem em `ram_clk`, sem `set_case_analysis` de `route_aes_q` (56).
- Causa: ownership é dinâmico; configuração final preserva os dois caminhos.
- Risco: modelagem ambígua do clock da memória e cobertura insuficiente se somente um proprietário for analisado.
- Tratamento: preservar análise dinâmica; complementar com cenários estáticos externo e AES, além da modelagem de clocks gerados e exclusividade aplicável. Não fixar a rota apenas para eliminar a mensagem.
- Encerramento: cobertura dos dois proprietários e das transições, constraints revisadas e justificativa aceita.

## 3. Warnings CDC — 11 mensagens

### CDC-06 — Ac_conv01 (2) | Alta

- `minisoc_cdc_status.sv:245`, `tracking_q`: convergência de três sincronizadores, incluindo ACK do transporte de status e REQ do comando (86).
- `minisoc_top.sv:357`, `dispatch_epoch_q`: quatro sincronizadores, incluindo `aes_gate_sync_q[0]` e `ack_meta_q` (82).
- Risco: observação de eventos correlacionados em ciclos distintos; despacho ou tracking incorreto.
- Tratamento: revisar dependências, invariantes de handshake e epoch, testar atrasos independentes, backpressure e cancelamento. O relatório não enumera todas as origens nestas mensagens resumidas; consultar CSV original.
- Encerramento: demonstrar que qualquer ordem legal de chegada não provoca operação duplicada/perdida ou corrigir a lógica.

### CDC-07 — Ac_conv02 (3) | Alta

- `minisoc_cdc_status.sv:270`, `status_idle`: ACK do transporte de status e `dispatch_epoch_sync_q[0]` (7D).
- `minisoc_top.sv:318`, `operation_complete`: ACK de comando e `status_idle_sync_q[0]` (76).
- `minisoc_top.sv:357`, `dispatch_epoch_q`: três sincronizadores incluindo gate AES e ACK de comando (7A).
- Risco: conclusão prematura, bloqueio ou autorização incoerente de despacho. Gray encoding check desabilitado no relatório; não pressupor que codificação Gray seja solução para sinais de controle independentes.
- Tratamento: revisar estados registrados, terminal_seen, status_active_seen, cmd_pending e epoch; testar ordens de chegada e clocks parados. Consultar CSV para origens completas.
- Encerramento: comprovar que a lógica tolera latência variável dos sincronizadores, ou corrigir e repetir regressão.

### CDC-08 — Ac_conv03 (1) | Alta

- `minisoc_top.sv:357`, `dispatch_epoch_q`: quatro sincronizadores de domínios diferentes, incluindo feedback dos gates externo/AES (8B).
- Risco: decisões baseadas em estados de diferentes instantes.
- Tratamento/encerramento: demonstrar que despacho depende de concessão estável e conclusão do handoff, mesmo com atrasos independentes; revisar junto com CDC-06/07 e ownership.

### CDC-09 — Clock_check07 (1) | Média

- `minisoc_top.sv:150`: propagação de `clk` interrompida em `sys_clk` declarado em outro domínio (2).
- Causa: modelagem conservadora de quatro domínios para diagnóstico estrutural.
- Tratamento: representar relação de clocks gerados do PLL e divisores /1, /2, /4, /8 na etapa apropriada, com constraints revisadas. Não presumir independência física.
- Encerramento: modelagem consistente, cobertura dos modos e revisão dos resultados de CDC/STA.

### CDC-10 — Reset_sync04 (4) | Alta

| Mensagem | Localização | Sincronizadores reportados |
|---|---|---|
| 5A | `minisoc_cdc_status.sv:143` | reset de origem do status e do transporte, sys_clk |
| 59 | `minisoc_cdc_status.sv:161` | reset de destino do status e do transporte, clk |
| 57 | `minisoc_mem_ownership.sv:108` | `aes_gate_sync_q[0]` e `ext_gate_sync_q[0]`, clk |
| 58 | `minisoc_top.sv:173` | `status_idle_sync_q[0]` e `u_spi.req_meta_q`, clk |

- Risco: liberação em ciclos distintos e reconvergência de controles durante inicialização.
- Tratamento: revisar topologia real dos resets e dependências de inicialização; compartilhar reset sincronizado quando apropriado sem quebrar bootstrap e clocks parados. Nem todo par apontado implica necessariamente um defeito funcional.
- Encerramento: comprovar sequência segura de reset, incluindo transferências pendentes e relógios bloqueados, ou corrigir e repetir análises.

## 4. Warnings de lint — 21 mensagens

### LINT-01 — AsyncResetOtherUse (12) | Média/alta conforme caminho

Uso de sinais identificados como reset também em controle, enable ou gating. Os avisos precisam ser avaliados individualmente quanto a RDC, temporização e inicialização; não são automaticamente apenas estilo.

| ID do relatório | Origem indicada (arquivo:linha) | Destino/uso reportado |
|---|---|---|
| F | `minisoc_aes_dp.sv:121` | `release_sync_q[3]` → enable de `u_cdc_cmd.cmd_loaded_q` |
| 10 | `minisoc_cdc_cmd.sv:81` | `rst_n` → D de `ext_gate_q` |
| 11 | `minisoc_cdc_cmd.sv:142` | reset de origem do transporte de status → enable de `src_data_q` |
| 17 | `minisoc_cdc_cmd.sv:142` | reset de origem do comando → enable de `src_data_q` |
| 12 | `minisoc_cdc_cmd.sv:170` | reset de destino do transporte de status → enable de `status_out_q` |
| 18 | `minisoc_cdc_cmd.sv:170` | reset de destino do comando → enable de `u_aes.error_q` |
| 13 | `minisoc_cdc_status.sv:220` | reset de origem do status → enable de `src_data_q` do transporte |
| 14 | `minisoc_cdc_status.sv:319` | reset de destino do status → enable de `cmd_loaded_q` do transporte |
| 15 | `minisoc_mem_ownership.sv:88` | reset AES → enable de `ram_rdata_q` |
| 16 | `minisoc_mem_ownership.sv:101` | reset de referência → D de `ext_gate_q` |
| 19 | `minisoc_pll_mock.sv:40` | `ref_reset_q[1]` → CLR de `gate_en_q` |
| 1A | `minisoc_top.sv:237` | `sys_link_reset_q[1]` → enable de `cmd_loaded_q` |

- Tratamento: revisar cada uso e separar reset de sinais ready/enable quando necessário; priorizar gating da memória/PLL e reconvergência de resets.
- Encerramento: evidência de segurança durante assert/deassert, revisão de timing e justificativa individual ou correção com regressão.

### LINT-02 — SepStateNextLogic (7) | Baixa (estilo)

| Arquivo:linha | Sinal |
|---|---|
| `minisoc_aes_dp.sv:130` | `state_fsm_q` |
| `minisoc_aes_dp.sv:152` | `round_idx_q` |
| `minisoc_aes_key_exp.sv:97` | `round_idx_q` |
| `minisoc_aes_top.sv:313` | `state_fsm_q` |
| `minisoc_aes_top.sv:410` | `word_idx_q` |
| `minisoc_mem_ownership.sv:124` | `state_q` |
| `minisoc_pll_mock.sv:90` | `state_q` |

- Causa: lógica de estado e próximo estado em um único bloco sequencial; alguns contadores são classificados como FSM pela ferramenta.
- Tratamento: verificar padrões de codificação exigidos; separar lógica combinacional/sequencial somente se requerido ou se houver ganho concreto. Evitar regressão por refatoração puramente estética.
- Encerramento: estilo aceito pelo instrutor ou refatoração validada por lint e testes.

### LINT-03 — W287b (2) | Baixa

- `minisoc_aes_top.sv:147` e `:168`: portas de saída `busy_o` não conectadas.
- Causa: saídas intencionalmente não utilizadas na integração atual.
- Tratamento: confirmar que o controle existente não depende dessas saídas; documentar a desconexão intencional.
- Encerramento: justificativa aceita ou integração das portas se necessária, com regressão.

## 5. Histórico de correções e evidências

- `Ac_glitch03`: registro de `status_idle_o` em `minisoc_cdc_status.sv`, no domínio `sys_clk`. A análise consolidada passou de uma ocorrência para zero. A correção acrescenta latência de registro; não constitui prova de segurança de todas as convergências.
- `Ac_coherency06`: três ocorrências no V2, nenhuma no final. Apareceram duas novas mensagens de convergência (`Ac_conv01` em `tracking_q`, `Ac_conv02` em `status_idle`), já contabilizadas acima. Não foram classificadas como resolvidas.
- `Clock_converge01`: eliminado no cenário diagnóstico AES /1 V4 mediante `clock_sense` aplicado ao pino do gate; resultado dependente do cenário, não correção geral do MUX dinâmico.
- Lint consolidado: mesmos 21 warnings, zero erros.

| Teste | Casos aprovados | Checks aprovados | Falhas |
|---|---:|---:|---:|
| CDC Status após registro | 18/18 | 26.052 | 0 |
| Top-level após registro | 20/20 | 2.229.270 | 0 |

CDC Status: 498 snapshots aceitos, 497 entregues, um cancelado intencionalmente por reset e zero pendentes. Top-level: 494 frames SPI, 2.145 escritas externas, 2.147 leituras externas, 16 starts AES e 2.108 escritas AES; mesmo resultado da regressão anterior. Simulações RTL não demonstram ausência de metastabilidade ou glitches físicos.

## 6. Questões para alinhamento com o instrutor

- [ ] Reset SPI: qual intervalo/condição de inicialização é permitido antes da primeira transação de 40 bits? Há autorização para alterar a arquitetura sem introduzir clocks adicionais?
- [ ] Ownership: é permitido exigir `mem_clk` baixo durante o handoff e estabilidade antes da retomada? A seção 7.2 exige AES ocioso e ausência de operação externa em andamento, mas não explicita clock mantido baixo.
- [ ] Memória e PLL: quais células/macros e constraints devem representar o gating/MUX e o PLL mock nas etapas de síntese e timing?
- [ ] CDC: quais evidências serão necessárias para aceitar justificativas dos caminhos mutuamente exclusivos e das convergências de controle?
- [ ] Confirmar tratamento dos warnings de reset, estilo FSM e saídas desconectadas.

## 7. Plano de retomada e critério de fechamento

1. Resolver contratos de reset SPI e ownership com o instrutor (CDC-01, CDC-02, CDC-04).
2. Verificar exclusão mútua, integridade de barramentos e seleção de clocks (CDC-03, CDC-05).
3. Revisar convergências de comando/status/epoch e inicialização (CDC-06, CDC-07, CDC-08, CDC-10, LINT-01).
4. Consolidar modelagem de clocks e constraints (CDC-09), sem ocultar caminhos ativos.
5. Tratar warnings de estilo e portas (LINT-02/03) conforme padrão exigido.
6. Para cada alteração funcional, executar TB afetado e regressão integrada; repetir lint e CDC após consolidar RTL. Preservar resultados antes/depois.
7. Encerrar cada ID somente com correção verificada ou justificativa técnica aprovada. Registrar responsável, decisão, commit e evidência de fechamento. Não aplicar waivers genéricos.

A tag `rtl-v1.0` não deve ser interpretada como signoff CDC enquanto os erros não forem corrigidos ou suas justificativas aceitas conforme o critério de entrega. Também deve ser documentada separadamente a limitação da primeira versão aos modos AES implementados (ECB, CBC, CTR; PCBC, CFB e OFB previstos para etapa posterior).

## 8. Referências e reprodutibilidade

- Block Guide MiniSoC AES v1.0.0: seções 3, 4.2, 4.3, 5, 7, 9 e 11.
- Relatórios originais locais: `spyglass/semana7_final/minisoc_semana7_final/consolidated_reports/`.
  - `minisoc_top_lint_lint_rtl/moresimple.rpt` (15/12/2026, 14:57:44).
  - `minisoc_top_cdc_cdc_verify_struct/moresimple.rpt` e `CDC-report.rpt` (15/12/2026, 14:59:16).
- Configuração selecionada para reprodução: `scripts/spyglass/constraints/minisoc_top_final.sgdc`.
- Scripts preparados: `scripts/spyglass/setup.tcl`, `run_lint.tcl`, `run_cdc.tcl`. A execução automatizada ainda não foi validada; as análises de referência foram realizadas manualmente em `sg_shell`.
- Os relatórios brutos e bancos internos permanecem no servidor. Este documento é uma consolidação técnica, sem dados de licença ou caminhos absolutos institucionais. Preservar relatórios revisados e autorizados caso exigidos na entrega.
