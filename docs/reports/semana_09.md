# Semana 9 — Verificação formal de equivalência do MiniSoC AES

## 1. Objetivos

A atividade da Semana 9 teve como objetivo estabelecer um fluxo reproduzível de verificação formal entre o RTL candidato do MiniSoC AES e a implementação sintetizada no baseline da Semana 8, utilizando o Synopsys Formality.

Foram considerados os seguintes objetivos específicos:

- Preparar e automatizar a configuração e o carregamento dos designs.
- Preservar a correspondência com a revisão de RTL e com o baseline de síntese.
- Tratar o PLL mock e a memória compartilhada de forma consistente com a abstração adotada na síntese.
- Executar as etapas de casamento dos pontos de comparação (match) e prova de equivalência (verify).
- Investigar pontos não casados, não verificados ou não equivalentes, quando presentes.
- Demonstrar, por meio de uma alteração funcional intencional e isolada, a capacidade de detectar e diagnosticar uma não equivalência.
- Preservar as evidências, os arquivos originais e a reprodutibilidade do fluxo.

O trabalho utiliza o RTL associado à tag `rtl-v1.0-rc1` (commit `f48a261`), sem alterações no código RTL rastreado. Não se declara a finalização da versão funcional v1.0 nem o encerramento das pendências das semanas anteriores.

## 2. Fundamentação teórica

### 2.1. Verificação formal de equivalência

A síntese lógica transforma uma descrição RTL em uma implementação estrutural. Durante essa transformação, podem ocorrer otimizações booleanas, alterações de nomes, compartilhamento de lógica e eliminação de elementos redundantes. A equivalência formal permite avaliar se as transformações preservam o comportamento lógico modelado, sem depender exclusivamente de uma coleção de vetores de simulação.

O design de referência corresponde ao comportamento esperado, representado pelo RTL; o design de implementação corresponde à saída do processo de síntese. O Formality estabelece pontos correspondentes e verifica a equivalência de suas funções, respeitando os modelos e as premissas de configuração utilizados.

A prova não substitui a verificação da especificação: dois designs equivalentes podem preservar o mesmo erro existente no RTL original. A equivalência também não comprova, por si só, propriedades temporais, elétricas, de sincronização entre domínios ou de implementação física.

### 2.2. Match, verify e diagnosis

O fluxo divide-se em três mecanismos principais:

| Mecanismo | Finalidade |
|---|---|
| Match | Identificar a correspondência entre pontos de comparação da referência e da implementação, bem como entradas dos cones lógicos. |
| Verify | Provar ou refutar a equivalência dos pontos correspondentes, sob as premissas estabelecidas. |
| Diagnosis | Investigar possíveis regiões responsáveis pelas diferenças funcionais identificadas. |

O sucesso do match não implica equivalência. Um ponto pode ser corretamente identificado nos dois designs, mas apresentar uma função lógica diferente. Da mesma forma, uma diferença de nomes ou a eliminação de um elemento sem uso não implica necessariamente uma não equivalência.

Um resultado inconclusivo ou interrompido não deve ser confundido com uma não equivalência comprovada. A distinção entre pontos não casados, não equivalentes, abortados e não verificados é necessária para interpretar a cobertura da execução.

### 2.3. Guidance e abstração de módulos

As informações de guidance produzidas pela síntese auxiliam a ferramenta na interpretação das transformações aplicadas ao design. Sua função é apoiar a correspondência e a prova; o carregamento do guidance, isoladamente, não comprova a equivalência.

Uma black box representa um bloco cuja implementação interna é abstraída. A verificação considera suas interfaces e a lógica analisável ao redor do bloco, mas não prova o comportamento interno abstraído. As abstrações devem ser coerentes entre referência e implementação para não reduzir indevidamente o escopo da prova.

## 3. Preparação do ambiente e rastreabilidade

| Parâmetro | Identificação |
|---|---|
| Projeto | MiniSoC AES |
| Design de topo | `minisoc_top` |
| Revisão de referência | `rtl-v1.0-rc1` |
| Commit de referência | `f48a261bced435e63e392c585a5860dc6a33b9ae` |
| Identificador da execução de síntese | `preliminary_20261217_113353_2581448` |
| Design Compiler | X-2025.06-SP2 |
| Formality | X-2025.06-SP3 |
| Fontes RTL efetivas | 20 |
| Módulos intencionalmente abstraídos | 2 |

Foi executado um preflight para confirmar a disponibilidade do Formality, iniciar uma sessão interativa, verificar as opções suportadas e consultar a documentação dos comandos na versão instalada. A ferramenta foi iniciada com sucesso no ambiente autorizado.

A execução foi organizada em diretórios independentes, com proteção contra inclusão acidental dos resultados no Git. Foram verificadas a disponibilidade dos arquivos de entrada, a revisão do RTL, a lista efetiva de fontes utilizada na síntese e a integridade dos arquivos por checksums SHA-256. As execuções posteriores conservaram a mesma referência de síntese.

O controle de recursos foi configurado de forma progressiva: um núcleo para preparação, dois para a execução dedicada de match e quatro para a verificação completa e para o experimento. Foi adotado um limite de uma hora por comando de match/verify nas execuções completas. Esse limite não foi atingido na verificação concluída.

## 4. Desenvolvimento do fluxo de equivalência

### 4.1. Organização dos scripts

| Arquivo | Responsabilidade |
|---|---|
| `formal/scripts/setup.tcl` | Identificação do projeto e baseline, validação de entradas, revisão RTL, opções de execução e registro de integridade. |
| `formal/scripts/read_designs.tcl` | Carregamento das referências de execução, leitura e elaboração dos designs, configuração das abstrações e verificação das interfaces. |
| `formal/scripts/generate_reports.tcl` | Geração e organização dos relatórios de inspeção, match e verify; validação do resumo das abstrações. |
| `formal/scripts/run_formality.tcl` | Coordenação do fluxo nos modos prepare, match e verify, com registro de resultados e interrupção em erros de execução. |
| `formal/experiments/version_mismatch.tcl` | Preparação isolada da referência experimental e execução controlada da verificação de não equivalência. |

Os scripts foram desenvolvidos incrementalmente, com validação de cada estágio antes de avançar. O modo prepare valida e carrega os designs sem iniciar match ou verify; o modo match acrescenta a correspondência; o modo verify executa a comparação completa e registra o resultado para revisão.

A aprovação foi feita mediante inspeção dos relatórios das execuções reais. O fluxo registra estados intermediários de revisão quando ainda é necessário avaliar as premissas e os resultados. Um retorno bem-sucedido de um comando ou a geração de um relatório não é, isoladamente, condição suficiente para aprovação técnica.

### 4.2. Configuração e premissas

Foi habilitado o Synopsys Auto Setup para alinhar a interpretação utilizada pelo Formality com as informações da síntese. Módulos não resolvidos foram tratados como erro. As configurações efetivas de interpretação RTL, tratamento de sinais sem driver e saídas diretamente sem driver foram registradas e revisadas.

Não foram aplicados comandos manuais para forçar constantes, inserir cutpoints, excluir compare points da verificação, impor casamento artificial ou restringir entradas para obter aprovação. Os relatórios de setup pós-match e pós-verify não indicaram tais intervenções pelo usuário. Os inventários de sinais sem driver apresentaram zero ocorrências nos dois designs.

A equivalência é condicionada ao modelo lógico e às premissas efetivamente adotadas. Não foi executada uma prova adicional com todas as configurações alternativas do Auto Setup.

## 5. Tratamento do PLL mock e da memória

As duas black boxes intencionais são `minisoc_pll_mock`, instanciada em `u_pll`, e `minisoc_memory`, instanciada sob `u_mem_ownership/u_memory`. O controle de propriedade da memória externo ao módulo abstraído permaneceu no escopo da verificação.

Durante a preparação, a referência inicialmente apresentava módulos lidos apenas pela interface, enquanto a implementação apresentava módulos vazios. Embora as instâncias correspondessem, o resumo indicava diferenças entre os atributos de abstração. Uma tentativa de marcação explícita em ambos os lados não eliminou a diferença de classificação.

O fluxo foi ajustado para leitura por interface nos dois designs, restrita aos módulos esperados. O resumo final confirmou uma instância de cada módulo em cada lado, classificação consistente e ausência de mismatch. Não foram identificados módulos não resolvidos no inventário dos designs de trabalho.

| Interface verificada | Referência (objetos de porta) | Implementação (objetos de porta) | Ausentes/extras | Direções divergentes |
|---|---:|---:|---:|---:|
| `minisoc_top` | 82 | 82 | 0 | 0 |
| `minisoc_pll_mock` | 7 | 7 | 0 | 0 |
| `minisoc_memory` | 153 | 153 | 0 | 0 |

A comparação considerou nomes e direção dos objetos de porta em nível de bit. As três interfaces foram aprovadas.

A abstração não comprova a funcionalidade interna da memória e do PLL. A necessidade de refinar a fronteira de abstração e validar a lógica interna permanece em acompanhamento.

## 6. Execução e análise do match

### 6.1. Resultado

| Indicador | Resultado |
|---|---:|
| Compare points casados por nome | 4.077 |
| Compare points casados por assinatura | 0 |
| Compare points casados por topologia | 0 |
| Entradas primárias e saídas de black boxes casadas | 115 |
| Compare points não casados (referência/implementação) | 0/0 |
| Entradas primárias e saídas de black boxes não casadas | 0/0 |
| Unread points não casados (referência/implementação) | 1/0 |
| Retorno do match | 1 |

O match estabeleceu a correspondência dos 4.077 compare points. O ponto sem leitor foi investigado separadamente, pois sua classificação não é equivalente à de um compare point funcional não casado.

### 6.2. Investigação do ponto sem leitor

O relatório de endpoints identificou `u_spi/rx_shift_q[39]` como sinal sem leitor na referência. A inspeção de `rtl/minisoc_spi/minisoc_spi.sv` mostrou que o registrador de recepção utiliza os bits de 38 a 0 para formar o próximo valor e capturar o frame, enquanto somente os bits de 7 a 0 são utilizados na identificação do cabeçalho NOP.

O bit 39 não possui consumidor na lógica observada. Sua eliminação é compatível com otimização de lógica sem uso, sem perda funcional demonstrada no escopo de equivalência. Não foi necessário modificar o RTL, forçar o casamento ou excluir pontos da verificação.

### 6.3. Avaliação do guidance

Dos 142 comandos de guidance processados, 134 foram aceitos e oito foram rejeitados, todos na categoria de uniquificação. Nenhum ficou pendente ou não processado.

Também foi emitido um aviso sobre a ausência de informações específicas de mapeamento hierárquico. A geração dessas informações constitui uma possível melhoria para futuras sínteses. Não houve nova síntese para eliminar os avisos.

A prova posterior foi concluída com sucesso, de modo que as rejeições observadas não impediram a demonstração da equivalência do baseline. Essa conclusão não implica que o mesmo comportamento será obtido em todas as versões futuras do RTL.

## 7. Execução e análise do verify

### 7.1. Resultado do baseline

| Indicador | Resultado |
|---|---:|
| Compare points avaliados | 4.077 |
| Pontos equivalentes | 4.077 |
| Pontos não equivalentes | 0 |
| Pontos abortados | 0 |
| Pontos não verificados | 0 |
| Compare points não casados | 0 |
| Retorno do verify | 1 |
| Resultado | Equivalência comprovada |

A execução reportou `Verification SUCCEEDED`. A cobertura corresponde a 100% dos compare points estabelecidos para o modelo de verificação adotado, não a 100% de todos os possíveis requisitos funcionais do projeto.

A distribuição dos pontos aprovados foi de 3.949 pontos sequenciais do tipo DFF, um latch, 33 portas e 94 pinos de black boxes.

### 7.2. Verificação do latch de controle da memória

O latch identificado no baseline da Semana 8, associado a `u_mem_ownership/ext_gate_q_reg`, foi localizado no relatório dos pontos aprovados. O Formality comprovou sua equivalência lógica entre referência e implementação.

A prova confirma a preservação funcional do elemento modelado. Não valida, isoladamente, a segurança do gating de clock, a fase de comutação, o tratamento de metastabilidade ou as situações de interrupção do clock externo. Essas análises permanecem pendentes.

### 7.3. Preservação das evidências

O fluxo gerou 14 relatórios no modo prepare, 27 no modo match e 45 no modo verify, conforme os resumos de execução. Foram revisados os inventários das abstrações, as interfaces, os pontos casados, os pontos aprovados, as exclusões, os sinais sem driver e as ocorrências de guidance.

A sessão da verificação aprovada foi armazenada no ambiente de execução. A integridade das entradas foi confirmada novamente após a conclusão do experimento.

## 8. Exercício de não equivalência

### 8.1. Definição e isolamento da alteração

Para demonstrar a capacidade de detecção de diferenças funcionais, foi desenvolvida uma execução experimental independente do baseline aprovado. A alteração selecionada foi o bit menos significativo da constante `VERSION_VALUE` do módulo `minisoc_spi`, associada ao registrador de identificação de versão no endereço `0x0D`.

| Elemento | Baseline | Experimento |
|---|---|---|
| Constante | `VERSION_VALUE` | `VERSION_VALUE` |
| Valor | `32'h0001_0000` | `32'h0001_0001` |
| Bit modificado | — | 0 |

A alteração foi aplicada exclusivamente a uma cópia da fonte RTL mantida no diretório experimental. A referência passou a utilizar essa cópia, enquanto os demais arquivos, a implementação e o guidance permaneceram originais. Não foi realizada nova síntese.

O script experimental verifica a correspondência com a execução previamente aprovada, registra a alteração introduzida e calcula os checksums das entradas experimentais. O RTL versionado permanece intacto.

### 8.2. Resultado comparativo

| Indicador | Baseline | Experimento |
|---|---:|---:|
| Compare points casados por nome | 4.077 | 4.077 |
| Entradas primárias e saídas de black boxes casadas | 115 | 115 |
| Compare points não casados | 0 | 0 |
| Pontos sem leitor não casados na referência | 1 | 1 |
| Pontos equivalentes | 4.077 | 4.076 |
| Pontos não equivalentes | 0 | 1 |
| Pontos abortados | 0 | 0 |
| Pontos não verificados | 0 | 0 |
| Retorno do match | 1 | 1 |
| Retorno do verify | 1 | 0 |
| Resultado da verificação | PASS | FAIL esperado |

O Formality detectou a diferença funcional no ponto `u_spi/read_data_q_reg_0_`, classificado como DFF. O ponto foi corretamente casado entre os designs, mas suas funções se mostraram não equivalentes.

Esse resultado demonstra que o match pode ser bem-sucedido mesmo quando há uma diferença funcional, e que o verify é necessário para estabelecê-la.

A mudança no valor de versão afeta a lógica de leitura de registradores que alimenta esse ponto. A relação é coerente com a única alteração introduzida e com a localização observada. O experimento não constitui um teste exaustivo de todos os tipos de defeitos possíveis.

### 8.3. Diagnóstico da causa

A primeira investigação utilizou `analyze_points -failing -effort low`, que terminou sem identificar resultados adicionais. Isso não invalidou a não equivalência já detectada.

Uma tentativa de emitir o relatório de candidatos sem executar o diagnóstico específico produziu o erro FM-038. Após consultar a documentação da ferramenta, foi utilizado o comando `diagnose -r -all -effort_level medium`. A opção de investigação da referência foi selecionada porque a alteração havia sido introduzida no RTL, e não na implementação original.

O diagnóstico identificou um erro na referência, quatro candidatos internos e uma região correspondente na implementação, com retorno bem-sucedido. Os candidatos da referência pertenciam à lógica interna do módulo SPI, em uma estrutura identificada pela ferramenta com nomenclatura de multiplexação.

A existência de quatro candidatos não significa a existência de quatro erros. Eles representam possíveis localizações responsáveis pela única diferença detectada. A associação individual de cada primitiva à expressão RTL não foi demonstrada. A causa conhecida continua sendo a alteração controlada de `VERSION_VALUE[0]`, corroborada pelo ponto não equivalente e pelo diagnóstico.

Os relatórios de análise inicial, candidatos e regiões correspondentes foram preservados no ambiente autorizado. Não foi necessário aumentar o esforço de diagnóstico ou inspecionar individualmente todos os cones lógicos.

### 8.4. Consistência das entradas experimentais

Foi observado o aviso FM-622 de diferença de checksum entre a referência experimental e a informação original de guidance. A diferença foi identificada exclusivamente na fonte SPI alterada. Esse aviso é compatível com a metodologia do experimento, que intencionalmente compara a referência modificada com o baseline original.

O total de comandos de guidance aceitos e rejeitados permaneceu igual ao do baseline. Não foram introduzidas exclusões ou restrições artificiais para provocar a falha.

Foram inicialmente produzidos os 45 relatórios do fluxo de verificação, seguidos de relatórios específicos de diagnóstico. As sessões original e experimental foram preservadas. Na tentativa final de salvar a sessão experimental, a ferramenta recusou a sobrescrita de um arquivo já existente (FM-042). A inspeção posterior confirmou a existência de um arquivo não vazio, com data de modificação posterior à execução do diagnóstico. Não foi testada sua restauração, portanto não se declara comprovada a recuperação de todos os dados da sessão. Os relatórios de diagnóstico estão preservados separadamente.

## 09. Dificuldades encontradas e tratamentos adotados

| ID | Ocorrência | Tratamento e situação |
|---|---|---|
| S9-SET-01 | Necessidade de organizar entradas, validar revisão e proteger execuções | Fluxo de setup com validação e registro de integridade; preparação aprovada. |
| S9-BB-01 | Classificações diferentes das black boxes entre RTL e implementação | Leitura consistente por interface; resumo sem mismatch e interfaces aprovadas. |
| S9-RPT-01 | Parser do resumo de black boxes interpretou o retorno de comando 1 como uma linha do inventário | Parser ajustado para lidar com o retorno sem aceitar linhas desconhecidas; geração e validação aprovadas. |
| S9-MATCH-01 | Um unread point na referência | Identificado como `rx_shift_q[39]`, sem consumidor; justificativa registrada. |
| S9-SVF-01 | Oito comandos de uniquificação rejeitados | Investigados no contexto da prova concluída; não impediram a equivalência. |
| S9-SVF-02 | Ausência de informação de mapeamento hierárquico | Melhoria de fluxo futuro; não foi necessário repetir a síntese para esta atividade. |
| S9-EXP-01 | Divergência de checksum no experimento (FM-622) | Esperada pela alteração de uma fonte RTL; baseline original conservado. |
| S9-DIAG-01 | Análise inicial sem candidatos | Empregado mecanismo específico de diagnóstico; resultado concluído. |
| S9-DIAG-02 | Relatório de candidatos sem diagnóstico prévio (FM-038) | Executado o diagnóstico apropriado na referência e salvos os novos relatórios. |
| S9-SES-01 | Arquivo de sessão experimental existente (FM-042) | Sem sobrescrita; existência e tamanho confirmados; restauração não testada. |
| S9-OPS-01 | Comandos de revisão executados fora do repositório e erro de digitação no caminho | Retorno à raiz correta; revisão repetida com resultados aprovados. |
| S9-OPS-02 | Arquivo vazio acidental identificado no Git | Inspecionado e removido; lista final restrita às alterações esperadas. |

Os avisos associados às abstrações esperadas não foram tratados como falhas de equivalência. Ocorrências de leitura de dependências do ambiente foram registradas nas evidências internas, sem impedir a preparação dos designs. A aprovação não implica validação de características externas ao modelo lógico.

## 10. Integridade, organização e confidencialidade

A revisão final confirmou:

- Checksum das entradas do baseline: aprovado.
- Checksum das entradas experimentais: aprovado.
- Preservação do RTL original e dos scripts de síntese: nenhuma alteração identificada na comparação com o HEAD.
- Preservação da implementação original e do guidance.
- Existência das sessões armazenadas e dos relatórios de diagnóstico.
- Proteção dos diretórios de execução e de recursos privados pelo Git.
- Ausência de arquivos rastreados nos diretórios protegidos inspecionados.

A entrega pública deve conter somente fontes próprias, scripts de automação genéricos revisados e documentação sanitizada. Todos os recursos restritos, suas identificações e características, configurações locais, artefatos derivados e relatórios brutos permanecem exclusivamente no ambiente autorizado. Este documento registra os resultados metodológicos e os indicadores agregados da equivalência, sem divulgar informações específicas desses recursos.

O reforço do `.gitignore` foi realizado e verificado. Essa proteção não substitui a inspeção do conteúdo dos scripts e da lista de arquivos em staging. Uma revisão manual de confidencialidade antecederá a publicação. Nenhum commit ou push da Semana 9 foi confirmado até a conclusão da revisão prática.

## 11. Atividades não realizadas e pendências

### 11.1. Limitações e pendências específicas da Semana 9

| Atividade | Situação |
|---|---|
| Verificação interna do PLL e da memória abstraídos | Fora do escopo da prova realizada. |
| Equivalência com uma versão final diferente de `rtl-v1.0-rc1` | Não realizada; será necessária nova verificação após mudanças. |
| Prova com configurações alternativas de interpretação e abstração | Não executada. |
| Nova síntese com melhoria de guidance hierárquico | Não realizada; proposta para futuras execuções. |
| Investigação individual de cada candidato interno do diagnóstico | Não realizada; localização e causa controlada suficientes para o exercício. |
| Experimentos adicionais com defeitos de controle, datapath ou reset | Não realizados; apenas uma alteração de bit foi avaliada. |
| Restauração das sessões armazenadas | Não testada. |
| Integração e execução completa do fluxo formal por Makefile | Não demonstrada nesta etapa; o fluxo Tcl foi executado diretamente. |
| Revisão final de publicação da documentação e dos scripts | Pendente na data da revisão prática. |

### 11.2. Pendências herdadas e atividades futuras

| Pendência | Continuidade necessária |
|---|---|
| CDC e reset do SPI | Revisar a liberação do reset, incluindo situações com clock SPI interrompido, e repetir análises estáticas e testes. |
| CDC de comando/status e propriedade da memória | Investigar estabilidade de barramentos, sincronização do controle e transferência de propriedade. |
| Gating de clock e controle externo | Revisar a segurança de comutação, a dependência da fase do clock e as condições de clock interrompido. |
| Fechamento temporal | Investigar os caminhos críticos do datapath AES e da lógica de controle, sem reduzir artificialmente a cobertura. O baseline continua preliminar. |
| Otimização microarquitetural | Avaliar alternativas para a rodada AES, S-boxes e atualização dos registradores de controle, considerando latência e throughput. |
| Modelagem das interfaces e cenários operacionais | Refinar as interfaces abstraídas, requisitos externos, divisores do PLL e restrições de reset/CDC. |
| Evolução funcional do AES | Implementar e validar os modos PCBC, CFB e OFB previstos nas atividades posteriores. |
| Regressão funcional, lint e CDC completos | Reexecutar após alterações no RTL; a equivalência não encerra as pendências registradas anteriormente. |
| Baixo consumo, implementação física e comparação de resultados | Desenvolver nas etapas posteriores conforme planejamento e especificações aprovadas. |
| Verificação por parceiro/instrutor | Não realizada nesta etapa; avaliação externa e aceite final permanecem pendentes. |

Não foram realizadas mudanças funcionais no RTL original para obter a aprovação do Formality. A prioridade foi comprovar a equivalência do baseline existente, preservando-o como referência para comparações futuras.

## 12. Conclusão

A Semana 9 estabeleceu um fluxo reproduzível de verificação formal de equivalência para o MiniSoC AES. A comparação entre o RTL candidato e a implementação da síntese foi concluída com 4.077 pontos equivalentes, nenhum ponto funcional não casado, nenhum ponto não equivalente, nenhum ponto abortado e nenhum ponto não verificado. O único ponto sem leitor na referência foi investigado e justificado.

O exercício de diagnóstico demonstrou a detecção de uma alteração funcional de um bit no registrador de versão SPI. O Formality apontou um único registrador não equivalente e identificou possíveis regiões responsáveis pela diferença, mantendo a integridade dos arquivos originais.

Foram desenvolvidos scripts de preparação, carregamento, geração de relatórios, execução e experimentação, com controle de rastreabilidade e revisão das premissas. A documentação registra as dificuldades encontradas, suas resoluções ou justificativas, as limitações da cobertura e as atividades pendentes.

A equivalência lógica do baseline está comprovada dentro do modelo adotado. O resultado não implica fechamento temporal, ausência de defeitos funcionais do RTL, validação interna dos blocos abstraídos ou encerramento das pendências de CDC. Alterações futuras deverão ser acompanhadas de novas regressões, síntese e verificação de equivalência, preservando este baseline para comparação.

A etapa prática foi concluída. As próximas ações são a revisão de confidencialidade dos arquivos versionáveis, a documentação de execução, a atualização do README e a entrega controlada no repositório.
