# Acelerador AES com Interface SPI e Baixo Consumo

Projeto desenvolvido no contexto da Residência em Microeletrônica — Polo UFCG, na trilha RTL Design.

O projeto tem como objetivo implementar um acelerador criptográfico em SystemVerilog, baseado no padrão AES-128, com interface SPI para configuração, controle e monitoramento, memória compartilhada e gerenciamento de clock e reset.

O desenvolvimento segue uma abordagem modular e incremental, envolvendo implementação RTL, verificação funcional, análise estática e preparação para síntese lógica e futuras estratégias de baixo consumo.

## 1. Objetivos

- Implementar cifragem e decifragem AES-128.
- Desenvolver uma arquitetura iterativa para processamento criptográfico.
- Integrar uma interface SPI para configuração e controle.
- Implementar processamento de múltiplos blocos com memória compartilhada.
- Implementar mecanismos de comunicação entre diferentes domínios de clock.
- Verificar funcionalmente os componentes e o sistema integrado.
- Preparar o projeto para síntese lógica e implementação de técnicas de baixo consumo.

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

O núcleo AES utiliza uma arquitetura iterativa, reutilizando os recursos do datapath durante as rodadas do algoritmo.

A memória possui 1024 palavras de 32 bits, permitindo armazenar até 256 blocos AES de 128 bits. O processamento ocorre in-place.

A troca de ownership utiliza uma estratégia break-before-make, cujo comportamento funcional foi verificado. A segurança física da comutação de clocks ainda possui pendências de análise.

## 3. Características da implementação

| Característica | Configuração |
|---|---|
| Algoritmo | AES-128 |
| Chave | 128 bits |
| Bloco criptográfico | 128 bits |
| Interface SPI | Mode 0, MSB-first |
| Frame SPI | 40 bits |
| Frequência máxima SPI | 25 MHz |
| Clock de referência | 2 GHz |
| Divisores do PLL mock | /1, /2, /4 e /8 |
| Memória | 1024 × 32 bits |
| Quantidade de blocos | 1 a 256 |
| Reset global | Ativo em nível baixo |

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
- `syn/`: estrutura destinada ao fluxo de síntese lógica.
- `Makefile`: automação das verificações.

Os arquivos gerados localmente pelas ferramentas EDA são mantidos fora do versionamento.

## 5. Andamento do projeto

| Semana | Atividade |
|---|---|
| 1 | Ambientação e fluxo inicial de ferramentas |
| 2 | S-box, SubBytes e ShiftRows |
| 3 | MixColumns, AddRoundKey e transformações inversas |
| 4 | Key Expansion e Datapath AES-128 |
| 5 | SPI Front-End e PLL mock |
| 6 | AES Engine, modos de operação e memória compartilhada |
| 7 | Integração do top-level, CDC e análise estática |
| 8 | Restrições temporais e síntese lógica |

**Status atual:** RTL integrado e funcionalmente validado nos cenários testados. As análises estáticas identificaram pendências que ainda necessitam de tratamento ou justificativa antes do fechamento definitivo do CDC.

## 6. Ferramentas

- SystemVerilog.
- Synopsys VCS.
- Synopsys Vlogan.
- Synopsys SpyGlass.
- Python — modelo de referência e vetores de teste.
- GNU Make.
- Git e GitHub.

As verificações consolidadas foram realizadas utilizando o ambiente institucional Synopsys X-2025.06-SP2.

## 7. Execução das verificações

Execute os comandos na raiz do repositório, com as ferramentas necessárias disponíveis no ambiente.

### Regressões semanais

```bash
make semana1
make semana2
make semana3-synopsys
make semana4-synopsys
make semana5-synopsys
make semana6-synopsys
make semana7-synopsys
```

### Testes individuais

```bash
make test-aes-engine
make test-memory
make test-cdc-cmd
make test-cdc-status
make test-ownership
make test-reset
make test-top
```

### Análise estática

```bash
make lint-spyglass
make cdc-spyglass
```

Os scripts de análise estática utilizam as restrições disponíveis em `scripts/spyglass/constraints/`.

A automação adicionada para as semanas 6 e 7 ainda necessita de validação no ambiente institucional. Os resultados apresentados a seguir foram obtidos por execuções anteriores das ferramentas.

### Ajuda

```bash
make help
```

## 8. Próximas etapas

- Consolidação da entrega RTL.
- Desenvolvimento das restrições temporais.
- Síntese lógica e análise de área, timing e potência.
- Tratamento das pendências técnicas identificadas.
- Implementação dos modos de operação restantes.
- Verificação de equivalência.
- Implementação e verificação das estratégias de baixo consumo.

O desenvolvimento permanece em andamento, conforme o cronograma da trilha RTL Design.