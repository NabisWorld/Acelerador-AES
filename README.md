# Acelerador AES com Interface SPI e Baixo Consumo

Projeto desenvolvido no contexto da Residência em Microeletrônica — Polo UFCG, na trilha RTL Design.

O projeto tem como objetivo implementar um acelerador criptográfico em SystemVerilog, baseado no padrão AES-128, com interface SPI para configuração, controle e monitoramento, memória compartilhada e gerenciamento de clock e reset.

O desenvolvimento segue uma abordagem modular e incremental, envolvendo implementação RTL, verificação funcional, análise estática, síntese lógica, verificação de equivalência e futuras estratégias de baixo consumo.

**Estado atual — Semana 8:** o primeiro fluxo completo de síntese lógica foi executado com sucesso sobre o RTL candidato `rtl-v1.0-rc1` (commit `f48a261`). O baseline preliminar foi estabelecido, mas o fechamento temporal, a equivalência formal e a resolução das pendências de CDC ainda não foram demonstrados.

## 1. Objetivos

- Implementar cifragem e decifragem AES-128 com arquitetura iterativa.
- Integrar uma interface SPI para configuração e controle.
- Implementar processamento de múltiplos blocos com memória compartilhada.
- Implementar mecanismos de comunicação entre diferentes domínios de clock.
- Verificar funcionalmente os componentes e o sistema integrado.
- Desenvolver um fluxo reproduzível de síntese lógica e restrições temporais.
- Estabelecer um baseline de área, timing e potência (PPA) para orientar otimizações.
- Preparar a verificação de equivalência e a implementação de técnicas de baixo consumo.

## 2. Arquitetura

O MiniSoC AES é composto pelos seguintes blocos:

| Bloco | Responsabilidade |
|---|---|
| AES Engine | Processamento criptográfico e acesso à memória |
| SPI Front-End | Comunicação externa e banco de registradores |
| PLL Mock | Geração, divisão e habilitação do clock do AES |
| Memória compartilhada | Armazenamento de dados de entrada e resultados |
| CDC | Transferência de comandos e status entre domínios |
| Ownership | Controle da propriedade da memória |
| Reset Controller | Sequenciamento da inicialização interna |
| Top-level | Integração dos componentes |

O núcleo AES utiliza uma arquitetura iterativa, reutilizando os recursos do datapath durante as rodadas do algoritmo. A memória possui 1024 palavras de 32 bits, permitindo armazenar até 256 blocos AES de 128 bits. O processamento ocorre in-place.

A troca de ownership utiliza uma estratégia break-before-make, cujo comportamento funcional foi verificado nos cenários testados. A segurança física da comutação de clocks ainda possui pendências de análise. O PLL mock é um modelo funcional, não uma macro física caracterizada.

## 3. Características da implementação

| Característica | Configuração |
|---|---|
| Algoritmo | AES-128 |
| Chave | 128 bits |
| Bloco criptográfico | 128 bits |
| Interface SPI | Mode 0, MSB-first |
| Frame SPI | 40 bits |
| Frequência nominal máxima SPI | 25 MHz |
| Clock de referência nominal | 2 GHz |
| Clock externo de memória nominal | 200 MHz |
| Divisores do PLL mock | /1, /2, /4 e /8 |
| Memória | 1024 × 32 bits |
| Quantidade de blocos | 1 a 256 |
| Reset global | Ativo em nível baixo |

As frequências acima são requisitos ou valores nominais de configuração do projeto, não frequências máximas comprovadas por análise temporal ou implementação física.

### Modos de operação

| Modo | Estado |
|---|---|
| ECB | Implementado e testado |
| CBC | Implementado e testado |
| CTR | Implementado e testado |
| PCBC | Pendente |
| CFB | Pendente |
| OFB | Pendente |

## 4. Organização do repositório

- `rtl/`: módulos SystemVerilog.
- `tb/`: testbenches e vetores de referência.
- `docs/architecture/`: documentação de microarquitetura.
- `docs/reports/`: relatórios semanais e pendências técnicas.
- `docs/spec/`: convenções e informações de especificação.
- `scripts/spyglass/`: scripts e restrições para análise estática.
- `syn/filelists/`: lista explícita das fontes RTL para síntese.
- `syn/constraints/`: restrições temporais do projeto.
- `syn/scripts/`: configuração, execução e geração de relatórios de síntese.
- `Makefile`: automação das verificações e do fluxo de síntese.
- `.gitignore`: regras de proteção de arquivos locais e artefatos gerados.

Os recursos tecnológicos e os resultados gerados pelas ferramentas EDA são mantidos fora do versionamento. Os diretórios locais necessários à execução não são distribuídos com o repositório.

## 5. Andamento do projeto

| Semana | Atividade | Estado |
|---|---|---|
| 1 | Ambientação e fluxo inicial de ferramentas | Realizada |
| 2 | S-box, SubBytes e ShiftRows | Realizada |
| 3 | MixColumns, AddRoundKey e transformações inversas | Realizada |
| 4 | Key Expansion e Datapath AES-128 | Realizada |
| 5 | SPI Front-End e PLL mock | Realizada |
| 6 | AES Engine, modos de operação e memória compartilhada | Realizada nos modos implementados |
| 7 | Integração do top-level, CDC e análise estática | RTL candidato; pendências estruturais abertas |
| 8 | Restrições temporais e síntese lógica | Baseline preliminar estabelecido; correções temporais pendentes |
| 9 | Verificação de equivalência formal | Pendente |
| 10 | Implementação dos modos restantes | Pendente |
| 11–12 | Estratégias de baixo consumo | Pendente |
| 13 | Comparação dos baselines | Pendente |

O RTL integrado foi validado funcionalmente nos cenários registrados nos relatórios anteriores. A síntese da Semana 8 preservou o RTL rastreado da versão candidata. A aprovação funcional nos cenários testados não substitui a análise de CDC, a equivalência formal ou o fechamento temporal.

## 6. Ferramentas

- SystemVerilog.
- Synopsys VCS e Vlogan — compilação e simulação.
- Synopsys SpyGlass — lint e análise estrutural de CDC.
- Synopsys Design Compiler — elaboração, restrições temporais e síntese lógica.
- Python — modelo de referência e vetores de teste.
- GNU Make, Bash, GNU time, Git e GitHub — automação e versionamento.

As verificações consolidadas foram realizadas no ambiente institucional Synopsys X-2025.06-SP2. A execução depende de ferramentas, licenças e recursos locais autorizados, não fornecidos neste repositório.

## 7. Execução das verificações

Execute os comandos na raiz do repositório, com as ferramentas necessárias disponíveis no ambiente.

### 7.1. Regressões semanais

```bash
make semana2
make semana3-synopsys
make semana4-synopsys
make semana5-synopsys
make semana6-synopsys
make semana7-synopsys
```

### 7.2. Testes individuais

```bash
make test-aes-engine
make test-aes-control
make test-memory
make test-cdc-cmd
make test-cdc-status
make test-ownership
make test-reset
make test-top
```

### 7.3. Análise estática

```bash
make lint-spyglass
make cdc-spyglass
```

Os scripts de análise estática utilizam as restrições disponíveis em `scripts/spyglass/constraints/`. A regressão funcional consolidada das Semanas 2 a 7 foi executada e aprovada em 23/12/2026.

### 7.4. Ajuda

```bash
make help
make syn-help
```

## 8. Semana 8 — Síntese lógica

### 8.1. Organização do fluxo

| Arquivo | Finalidade |
|---|---|
| `syn/filelists/rtl.f` | Lista explícita das fontes RTL |
| `syn/scripts/setup.tcl` | Configuração genérica do ambiente e recursos locais |
| `syn/scripts/run_synthesis.tcl` | Análise, elaboração, link, verificações, síntese e exportação |
| `syn/scripts/generate_reports.tcl` | Geração e verificação dos relatórios |
| `syn/constraints/minisoc_top.sdc` | Clocks, restrições de I/O e exceções temporais preliminares |

O fluxo utiliza o mecanismo nativo de abstração do Design Compiler para preservar as interfaces do PLL mock e da memória compartilhada como black boxes intencionais. Os arquivos RTL originais são utilizados sem substituição por stubs.

A abstração da memória inclui sua lógica interna de seleção de acesso e clock; portanto, esses elementos não são integralmente analisados pelo baseline. A estratégia definitiva deverá ser revisada nas próximas fases.

### 8.2. Restrições temporais

| Clock | Período nominal | Frequência nominal |
|---|---|---|
| `clk` | 0,5 ns | 2 GHz |
| `spi_sclk` | 40 ns | 25 MHz |
| `mem_clk` | 5 ns | 200 MHz |
| `sys_clk` (/1) | 0,5 ns | 2 GHz |

O `sys_clk` é modelado como clock gerado a partir de `clk`, com divisor configurável. A parametrização dos quatro divisores foi verificada, mas o baseline completo foi executado somente com divisor /1.

Foram adotadas restrições preliminares de I/O, incerteza de clock, false paths seletivos para estágios de sincronização e atraso máximo para o barramento SPI. Não foram aplicadas exclusões globais indiscriminadas de CDC ou reset. A cobertura das exceções, os orçamentos externos e a propagação física dos clocks permanecem sujeitos a revisão.

### 8.3. Execução local

Pré-requisitos: Design Compiler disponível no ambiente, licença válida, Bash, GNU Make, GNU time e uma biblioteca tecnológica compatível, legível e disponibilizada localmente pelo responsável autorizado. Os scripts não distribuem nem obtêm esses recursos automaticamente.

```bash
make syn-check
make syn-elaborate
```

Após revisar os resultados da elaboração e as restrições temporais, autorize explicitamente o mapeamento:

```bash
make syn-compile SYN_PRECHECK_APPROVED=1
```

O alvo semanal é uma alternativa ao comando anterior, não uma etapa adicional obrigatória:

```bash
make semana8-synopsys SYN_PRECHECK_APPROVED=1
```

| Parâmetro | Padrão | Valores aceitos |
|---|---|---|
| `SYN_MAX_CORES` | 4 | 1, 2 ou 4 |
| `PLL_DIV` | 1 | 1, 2, 4 ou 8 |
| `SYN_PRECHECK_APPROVED` | 0 | 1 para autorizar o compile |

A autorização é manual e não comprova que uma elaboração anterior foi revisada. Cada execução cria diretórios locais independentes para preservar os resultados anteriores.

O fluxo Tcl completo foi executado com sucesso. O Makefile consolidado passou pela verificação de pré-requisitos, pelo teste de bloqueio de síntese sem autorização e pelo dry-run da elaboração. A regressão funcional das Semanas 2 a 7 foi posteriormente aprovada. O fluxo completo de síntese pelo Makefile não foi revalidado nesta fase.

### 8.4. Resultados e dificuldades

A primeira tentativa completou o mapeamento, mas foi interrompida pela classificação inadequada de constantes internas no verificador de black boxes. Os scripts de execução e geração de relatórios foram corrigidos, preservando o bloqueio de referências inesperadas, e foi acrescentado um checkpoint de diagnóstico pós-compile.

A segunda tentativa completou o fluxo e a exportação dos resultados, sem erros de execução. As black boxes esperadas foram preservadas e não foram identificados latches não intencionais no inventário apresentado. A representação das constantes exportadas e a resolução das referências ainda deverão ser verificadas.

| Aspecto | Situação |
|---|---|
| Síntese lógica e exportação | Concluídas |
| Restrições temporais | Preliminares |
| Latches não intencionais | Não identificados no inventário |
| Fechamento temporal | Não estabelecido; plano de correção documentado |
| Área e potência | Baseline preliminar, mantido em ambiente autorizado |
| Equivalência formal | Pendente |

O resultado de síntese não comprova que todas as metas temporais foram atingidas nem que a implementação está fisicamente validada.

Para a metodologia, dificuldades, decisões, critérios de aceitação e plano de correção, consulte o [relatório da Semana 8](docs/reports/semana_08.md).

## 9. Limitações conhecidas e plano de continuidade

| Pendência | Tratamento necessário |
|---|---|
| Caminhos temporais do datapath AES | Investigar a lógica de realimentação e avaliar alternativas de microarquitetura sem comprometer funcionalidade, latência e throughput |
| Lógica de controle do número de blocos | Revisar a lógica combinacional e preservar o protocolo SPI |
| Cenários do PLL | Avaliar temporalmente os divisores restantes sem desconsiderar o clock de referência |
| Reset SPI e CDC | Revisar sincronização, estabilidade dos dados e liberação do reset com clock interrompido |
| Ownership e clock gating | Investigar a troca dinâmica de propriedade e a segurança da comutação de clocks |
| PLL e memória abstraídos | Refinar a modelagem autorizada das interfaces e a cobertura estrutural |
| Restrições externas | Confirmar orçamentos de I/O, incertezas e exceções temporais |
| Estimativa de potência | Refinar a atividade de chaveamento com estímulos representativos |
| Modos PCBC, CFB e OFB | Implementar e ampliar o modelo de referência e os testes |
| Automação e equivalência | Validar integralmente os novos alvos e comparar RTL e netlist |

As pendências de lint e CDC da Semana 7 permanecem abertas. Consulte [Pendências técnicas do RTL v1.0](docs/reports/pendencias_rtl_v1.0.md) e o [relatório da Semana 7](docs/reports/semana_07.md).

Nenhuma otimização deve ser considerada concluída sem novas evidências de verificação funcional, análise estática e avaliação temporal apropriada. A distribuição das correções entre as próximas fases depende de alinhamento com o instrutor.

## 10. Confidencialidade e versionamento

O repositório é destinado a fontes próprias do projeto, scripts genéricos, restrições e documentação sanitizada. O PDK e qualquer conteúdo tecnológico proprietário não devem ser copiados, incorporados ou publicados no GitHub.

| Diretório local | Conteúdo mantido fora do Git |
|---|---|
| `libs/` | Recursos tecnológicos autorizados |
| `syn/runs/` | Artefatos e resultados de síntese |
| `syn/private/` | Configurações privadas |
| `syn/blackboxes/` | Stubs alternativos não utilizados no fluxo validado |
| `docs/internal/` | Documentação técnica interna |

Netlists mapeadas, checkpoints, bancos internos das ferramentas, arquivos de suporte à equivalência, logs, relatórios brutos e métricas derivadas da tecnologia permanecem no ambiente autorizado. A entrega técnica desses materiais deve respeitar as regras de acesso e distribuição do programa.

O `.gitignore` constitui uma proteção preventiva, não uma garantia de confidencialidade. Antes de cada publicação, é necessário revisar o conteúdo dos arquivos candidatos, selecionar explicitamente os arquivos e inspecionar o staging. Não utilizar inclusão indiscriminada nem forçar a inclusão de arquivos ignorados.

## Estabilização da verificação funcional

- Golden Model: PASS.
- Reprodutibilidade dos vetores: 55/55.
- Regressão funcional: 21/21 testbenches aprovados.
- Avisos Lint-[NS]: analisados e não bloqueantes.

Comandos disponíveis:

    make golden-check
    make regression

Consulte o [relatório de estabilização funcional](docs/reports/estabilizacao_verificacao_v1.0.md).
