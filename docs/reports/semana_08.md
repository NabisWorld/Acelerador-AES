# Semana 8 — Síntese lógica do MiniSoC AES

## 1. Objetivos

Preparar um fluxo reproduzível de síntese lógica para o MiniSoC AES, elaborar as restrições temporais, mapear o RTL candidato da Semana 7 e estabelecer um baseline para orientar as próximas etapas de verificação e otimização.

O trabalho utiliza o RTL associado à tag `rtl-v1.0-rc1` (commit `f48a261`), sem alterações no código RTL rastreado. A síntese não implica encerramento das pendências funcionais e de CDC da Semana 7.

## 2. Atividades realizadas

### 2.1. Preparação do ambiente e organização

Foi preparado um fluxo Tcl para o Synopsys Design Compiler, com descoberta local dos recursos necessários, validação dos pré-requisitos, limite configurável de núcleos e diretórios independentes por execução.

| Arquivo | Finalidade |
|---|---|
| `syn/filelists/rtl.f` | Lista explícita das 20 fontes RTL utilizadas |
| `syn/scripts/setup.tcl` | Preparação e configuração genérica do ambiente |
| `syn/scripts/run_synthesis.tcl` | Análise, elaboração, link, síntese e exportação |
| `syn/scripts/generate_reports.tcl` | Geração e verificação dos relatórios |
| `syn/constraints/minisoc_top.sdc` | Restrições temporais preliminares |

O fluxo possui dois modos: elaboração sem mapeamento e síntese completa mediante autorização explícita. Foi adotado o limite padrão de quatro núcleos.

### 2.2. Elaboração e abstração de módulos

Foram analisadas as fontes RTL e elaborado o `minisoc_top`. O PLL mock e a memória compartilhada foram abstraídos por meio do mecanismo nativo de black boxes da ferramenta, preservando as interfaces do RTL original.

Os stubs alternativos não foram utilizados no fluxo final. Foram incluídas verificações para confirmar as instâncias esperadas, preservar sua proteção e detectar referências inesperadas.

A abstração da memória inclui sua implementação interna; portanto, a análise não cobre integralmente as interfaces temporais e a lógica interna desses blocos.

### 2.3. Restrições temporais

Foram definidos os clocks e os períodos nominais previstos para o projeto:

| Clock | Período nominal | Frequência nominal |
|---|---:|---:|
| `clk` | 0,5 ns | 2 GHz |
| `spi_sclk` | 40 ns | 25 MHz |
| `mem_clk` | 5 ns | 200 MHz |
| `sys_clk` (/1) | 0,5 ns | 2 GHz |

A parametrização do clock gerado `sys_clk` foi verificada para os divisores /1, /2, /4 e /8. O primeiro baseline utiliza /1. Essa verificação confirma a configuração do SDC, não a implementação física do PLL.

Foram adicionadas restrições preliminares para as entradas e saídas SPI, chip select, interface externa de memória e incertezas de clock. Os orçamentos de I/O e de incerteza são hipóteses de engenharia e dependem de validação das especificações externas.

### 2.4. CDC e reset

Foram identificados 46 registradores candidatos associados a estruturas de sincronização. A investigação contemplou o SPI, os transportes de comando e status, o controle de propriedade da memória e o top-level.

As restrições seletivas abrangem os sinais de requisição e confirmação do SPI e o primeiro estágio do sincronizador de confirmação do gate externo da memória. Foi estabelecida uma meta de atraso máximo para o barramento SPI de 40 bits, preservando sua análise temporal.

Os caminhos entre `clk` e `sys_clk` permanecem relacionados no modelo preliminar do clock gerado. Não foram aplicadas exclusões globais de CDC ou reset. A análise dos barramentos de dados e dos segundos estágios dos sincronizadores foi preservada.

O reset externo permanece sem orçamento síncrono arbitrário. A liberação do reset, a recuperação/remoção e a segurança da comutação dos clocks continuam sujeitas a revisão.

## 3. Execução da síntese e dificuldades encontradas

### 3.1. Preparação do ambiente e reprodução do fluxo

Uma das dificuldades iniciais foi organizar um ambiente de síntese independente das execuções de simulação e análise estática, evitando dependências de caminhos absolutos, sobrescrita de resultados e inclusão acidental de arquivos privados no repositório.

Foram separados os scripts de configuração, a lista de fontes, as restrições e os relatórios. O fluxo passou a validar os pré-requisitos, criar diretórios independentes por execução e limitar o uso de recursos computacionais. A elaboração foi executada separadamente antes de autorizar o mapeamento completo.

### 3.2. Abstração do PLL e da memória compartilhada

O PLL disponível no RTL é um modelo funcional, e a memória compartilhada também é descrita comportamentalmente. Sintetizar esses blocos como lógica comum não seria equivalente a uma implementação com os blocos físicos definitivos.

Inicialmente foram preparadas interfaces alternativas de black boxes. Posteriormente foi validado o mecanismo nativo de abstração do Design Compiler, que permitiu preservar as fontes originais e dispensar a substituição por stubs. O fluxo passou a verificar a existência e a proteção das duas instâncias esperadas.

A dificuldade não está totalmente resolvida: a abstração da memória abrange também sua lógica interna de seleção de acesso e clock. Assim, parte da implementação deixa de ser analisada. É necessário discutir com o instrutor se a abstração deverá permanecer no módulo completo ou ser limitada ao armazenamento, mantendo a lógica de seleção analisável. A caracterização autorizada das interfaces do PLL e da memória será necessária nas fases posteriores.

### 3.3. Modelagem dos clocks e restrições temporais

A presença de quatro clocks, incluindo um clock gerado com divisor configurável, exigiu uma análise específica das relações entre os domínios. Não seria adequado simplesmente declarar todos os clocks assíncronos: isso poderia excluir caminhos que precisam permanecer sujeitos à análise temporal.

O `sys_clk` foi modelado como clock gerado a partir de `clk`, e as quatro configurações do divisor foram verificadas quanto à parametrização. Entretanto, a abstração do PLL impede a verificação completa da propagação do clock entre sua entrada e sua saída. A ferramenta continua sinalizando essa limitação.

Também não estavam consolidados os orçamentos temporais externos de SPI e memória. Foram adotadas restrições preliminares de entrada, saída e incerteza de clock, suficientes para iniciar o baseline, mas não para estabelecer uma interface definitivamente validada. A primeira captura SPI, os limites de transação associados ao chip select e os requisitos temporais da memória precisam ser refinados.

### 3.4. Restrições de CDC, reset e barramentos

A identificação dos sincronizadores exigiu separar sinais de controle, barramentos mantidos estáveis por handshake e caminhos que devem continuar temporizados. Uma exceção aplicada de forma indiscriminada poderia ocultar problemas de estabilidade dos dados ou de sincronização.

Foram adotados false paths seletivos para os primeiros estágios de sincronização identificados e uma restrição de atraso máximo para o barramento SPI. Não foram excluídos globalmente os barramentos de comando e status nem os caminhos de hold. A cobertura dessas restrições na implementação mapeada ainda precisa ser confirmada, incluindo a janela de estabilidade do barramento durante o handshake.

O reset externo não recebeu um atraso síncrono arbitrário nem uma exceção global. Permanecem pendentes a análise de recovery/removal, a liberação do reset quando o clock SPI está interrompido e a revisão dos mecanismos de reset entre domínios.

### 3.5. Primeira tentativa de síntese

A primeira execução completou o mapeamento, mas foi interrompida na verificação pós-compile. O verificador inicialmente tratava constantes lógicas internas da ferramenta como referências inesperadas, sem distingui-las de operadores genéricos ainda não mapeados.

A interrupção ocorreu antes da exportação final, e não foi identificada, nesse diagnóstico, uma necessidade de alterar o RTL. Entretanto, a inexistência de um checkpoint naquele ponto impediu o reaproveitamento imediato do estado mapeado.

### 3.6. Correções e segunda tentativa

Foram corrigidos tanto o script principal quanto o gerador de relatórios, separando black boxes intencionais, constantes internas conhecidas e operadores genéricos. O bloqueio de referências desconhecidas e de operadores genéricos remanescentes após o mapeamento foi preservado.

Também foi acrescentado um checkpoint imediatamente após o compile, antes das verificações finais. Esse checkpoint destina-se a diagnóstico e não substitui uma netlist aprovada ou a sequência de geração dos arquivos de suporte à equivalência.

A segunda tentativa completou todos os estágios, incluindo as verificações estruturais, a exportação dos resultados e a geração dos relatórios. O fluxo encerrou com código de saída zero. A representação das constantes na netlist exportada e a resolução das referências deverão ser confirmadas nas verificações seguintes.

### 3.7. Avisos estruturais e limites da análise

As verificações do Design Compiler apresentaram avisos associados às conexões diretas das permutações ShiftRows e InvShiftRows. Essas operações são realizadas por reorganização de bits e bytes, de modo que conexões diretas são compatíveis com a arquitetura prevista.

A distribuição de sinais de alto fanout também exigiu atenção. O mapeamento reduziu os avisos dessa categoria, mas a distribuição de clock ainda necessita de avaliação nas etapas físicas. Não se considera a ausência de determinados avisos após a otimização como prova de que todas as pendências estruturais anteriores foram resolvidas.

O inventário sequencial identificou o latch intencional do controle do clock externo da memória, sem identificar latches não intencionais. A presença desse latch é esperada; sua segurança durante a troca de propriedade, contudo, continua dependente da análise de CDC e clock gating.

## 4. Avaliação do baseline e limitações

| Critério | Resultado |
|---|---|
| Análise, elaboração e link | Concluídos |
| Aplicação do SDC | Concluída com ressalvas |
| Mapeamento tecnológico | Concluído |
| Verificação de referências inesperadas | Aprovada pelo verificador implementado |
| Inventário de latches | Nenhum latch não intencional identificado |
| Exportação dos entregáveis | Concluída |
| Geração dos relatórios | Concluída sem falhas reportadas |
| Fechamento temporal | Não estabelecido |
| Equivalência RTL × netlist | Pendente |

### 4.1. Desempenho temporal

A principal limitação do baseline é o não atendimento das metas temporais nos domínios `clk` e `sys_clk`. A investigação interna orientou duas frentes de trabalho: o caminho de atualização do estado do AES e a lógica de controle do número de blocos no top-level.

A arquitetura iterativa do AES reúne operações combinacionais de uma rodada antes de atualizar o estado. Substituição de bytes, mistura de colunas, adição de chave e seleção do caminho de processamento são candidatos à investigação. Não foi concluída a identificação da operação dominante no atraso, e nenhuma alteração microarquitetural foi implementada.

A lógica de configuração e visibilidade do número de blocos também precisa ser revisada, preservando o comportamento dos registradores e o protocolo SPI. Reduzir apenas a frequência operacional do AES não resolve necessariamente os problemas do clock de referência.

Os demais grupos temporais exigem revisão de margens e cobertura. O atendimento de caminhos analisados não comprova a segurança dos cruzamentos assíncronos, a cobertura integral de I/O ou a ausência de problemas na comutação de clocks.

### 4.2. Área e potência

A análise de área foi realizada globalmente e por hierarquia. A avaliação interna permite direcionar estudos futuros de compartilhamento de recursos, implementação das S-boxes e organização do datapath. Não foi realizada uma otimização comparativa dessas alternativas, nem uma decomposição completa de todos os submódulos.

A análise de potência utilizou atividade de chaveamento estimada, sem anotação representativa de operações do acelerador. Os avisos de cobertura de atividade indicam que entradas, elementos sequenciais e saídas de blocos abstraídos precisam de melhor modelagem. A estimativa não representa consumo medido nem caracteriza integralmente PLL e memória.

O baseline não inclui implementação física, extração de parasitas ou análise em múltiplas condições operacionais. Portanto, não constitui uma estimativa definitiva da área, potência ou frequência do circuito físico.

Os dados quantitativos derivados da biblioteca tecnológica, os relatórios originais e os arquivos mapeados permanecem exclusivamente no ambiente autorizado.

## 5. Pendências, plano de correção e próximos passos

### 5.1. Pendências herdadas da Semana 7

A síntese não substitui a verificação estrutural de CDC e lint realizada no SpyGlass. Permanecem em acompanhamento os problemas registrados em [Pendências técnicas do RTL v1.0](pendencias_rtl_v1.0.md):

| Pendência | Risco ou limitação | Tratamento necessário |
|---|---|---|
| Reset SPI entre domínios | Liberação inadequada quando o clock serial está interrompido | Revisar sincronização e protocolo de reset; repetir CDC/RDC e testes de reset |
| Controle do gate externo | Comando assíncrono e dependência da fase baixa do clock | Revisar o handshake e a condição de clock interrompido, incluindo nível alto |
| Barramentos compartilhados da memória | Estabilidade e coerência dos dados na troca de propriedade | Validar exclusão de acessos, janela de estabilidade e cruzamentos |
| Multiplexação e convergência de clocks | Possibilidade de transições indevidas durante a comutação | Revisar a lógica de gating e o mecanismo break-before-make |
| Convergência de sinais e resets; avisos de lint | Possíveis problemas de coerência ou organização estrutural | Investigar ocorrências, justificar ou corrigir e repetir as análises |

Nenhuma dessas pendências foi encerrada somente pela conclusão da síntese. Alterações no RTL deverão ser acompanhadas de regressão funcional e nova análise estática.

### 5.2. Atividades que ficaram fora do escopo executado

- Otimização da microarquitetura AES e da lógica de controle para fechamento temporal.
- Síntese e avaliação temporal completas para os divisores /2, /4 e /8; apenas a parametrização foi validada para esses cenários.
- Caracterização das interfaces e da implementação física do PLL e da memória.
- Refinamento definitivo dos orçamentos externos de I/O, das exceções CDC e da liberação do reset.
- Estimativa de potência baseada em atividade representativa de simulação (por exemplo, SAIF, em ambiente autorizado).
- Equivalência formal entre RTL e netlist, implementação física e análise pós-layout.
- Implementação dos modos PCBC, CFB e OFB, prevista para a evolução posterior do RTL.
- Reexecução completa das regressões anteriores e do fluxo de síntese pelo Makefile consolidado.

O RTL candidato foi preservado para manter a referência do baseline. Essas atividades não são apresentadas como executadas nem como critérios já atendidos.

### 5.3. Plano de correção proposto

| ID | Prioridade | Ação proposta | Evidência esperada para encerramento |
|---|---|---|---|
| OPT-01 | Muito alta | Investigar a lógica de realimentação do datapath e avaliar divisão das operações da rodada, se necessária | Melhoria temporal e regressão AES preservada, com avaliação de latência e throughput |
| OPT-02 | Muito alta | Revisar a lógica de atualização de `blocks_visible_q` e a configuração do número de blocos | Melhoria temporal sem alterar o protocolo ou a semântica dos registradores |
| OPT-03 | Alta | Avaliar os divisores do PLL separadamente, mantendo a análise do clock de referência | Relatórios temporais por cenário e definição de frequência operacional validada |
| OPT-04 | Alta | Investigar implementações alternativas de S-boxes e operações da rodada | Comparação de PPA e preservação da funcionalidade |
| OPT-05 | Média | Avaliar compartilhamento de recursos entre operações | Comparação de área, latência e throughput |
| OPT-06 | Média | Refinar atividade de chaveamento com estímulos representativos | Cobertura de atividade documentada e estimativa de potência revisada |
| OPT-07 | Alta | Revisar CDC, reset, I/O e gating de clock | Exceções justificadas, análise de estabilidade e novas verificações estáticas e funcionais |
| OPT-08 | Alta | Refinar a abstração e modelagem autorizada das interfaces de PLL e memória | Cobertura temporal e estrutural ampliada |

As prioridades são propostas de engenharia e não constituem aprovação do instrutor. Não se recomenda relaxar restrições ou adicionar exceções apenas para ocultar violações. Os resultados deverão ser comparados internamente com o baseline preservado.

### 5.4. Continuidade nas próximas fases

**Semana 9 — Equivalência formal:** utilizar o RTL candidato, a netlist e os arquivos de suporte preservados; manter tratamento consistente das black boxes; verificar a resolução das referências e constantes; investigar eventuais divergências antes de declarar equivalência. O resultado de síntese não garante aprovação formal.

**Semana 10 — Evolução do RTL:** implementar os modos PCBC, CFB e OFB previstos, ampliar o golden model e os testes conforme necessário e repetir verificações funcionais, lint, CDC e síntese após as alterações. O baseline atual deve permanecer como referência, sem ser sobrescrito.

**Semanas 11 e 12 — Baixo consumo:** desenvolver e validar a intenção de potência conforme o cronograma e as especificações aprovadas. Revisar a coordenação de clocks, resets e estados de operação, incluindo as pendências de gating e propriedade da memória, antes de considerar os mecanismos de baixo consumo validados.

**Semana 13 — Comparação de resultados:** comparar internamente os baselines das versões, utilizando condições equivalentes e registrando diferenças de configuração, cobertura e funcionalidade. A comparação deverá considerar área, timing, potência estimada e os impactos de eventuais mudanças de latência e throughput.

A distribuição temporal das otimizações e a modelagem física definitiva dependem de alinhamento com o instrutor. A prioridade imediata é preservar a referência para equivalência formal e não introduzir mudanças sem controle de versão e validação.

## 6. Organização e reprodutibilidade

O Makefile foi atualizado para incluir os alvos `syn-check`, `syn-elaborate`, `syn-compile`, `semana8-synopsys` e `syn-help`, preservando a organização das atividades anteriores.

Exemplo de utilização em ambiente autorizado, com as ferramentas e os recursos locais devidamente configurados:

```bash
make syn-check
make syn-elaborate
# Revisar os resultados da elaboracao antes de autorizar o mapeamento.
make syn-compile SYN_PRECHECK_APPROVED=1
```

Os parâmetros `SYN_MAX_CORES` e `PLL_DIV` permitem selecionar os recursos computacionais e o divisor do clock gerado. A autorização é explícita e não substitui a revisão dos resultados.

O fluxo Tcl completo foi executado com sucesso. O novo Makefile foi avaliado por verificação dos pré-requisitos, bloqueio de síntese não autorizada e dry-run da elaboração. A execução integral por meio do novo Makefile e a repetição das regressões anteriores ainda não foram demonstradas. A revisão final dos alvos e da formatação do arquivo também permanece sem confirmação registrada.

## 7. Confidencialidade e entregáveis

O repositório destina-se ao versionamento de fontes próprias, scripts genéricos, restrições do projeto e documentação sanitizada. Recursos tecnológicos, configurações privadas, netlists mapeadas, checkpoints, arquivos de suporte à equivalência e relatórios brutos não devem ser incluídos no Git.

Os resultados necessários à entrega técnica e à etapa seguinte foram gerados e permanecem armazenados localmente. A distribuição desses arquivos deve respeitar as regras de acesso e confidencialidade do programa.

A proteção do `.gitignore` foi reforçada. A inclusão de arquivos no repositório deve ser explícita, precedida pela revisão de conteúdo e do staging.

## 8. Critérios de aceitação e conclusão

A execução bem-sucedida, os scripts, as restrições preliminares, os entregáveis locais e a ausência de latches não intencionais identificados constituem evidências de atendimento às atividades de síntese. A meta temporal não foi atendida; o plano de correção está documentado, mas sua execução e a aceitação final dependem da avaliação do instrutor.

A Semana 8 estabeleceu um fluxo de síntese lógica e um baseline preliminar do MiniSoC AES. A execução foi concluída sem falhas e não foram identificados latches não intencionais no inventário apresentado. As metas temporais ainda não foram atingidas, e foi definido um plano de investigação e correção.

A próxima etapa é a verificação de equivalência entre o RTL candidato e o design mapeado, mantendo consistência na abstração dos blocos e preservando a rastreabilidade dos resultados. O baseline não representa fechamento temporal, validação física ou aprovação definitiva do CDC.
