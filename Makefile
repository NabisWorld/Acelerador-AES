# ==============================================================================
# Makefile - MiniSoC AES | Trilha RTL Design
# Semana 2: S-box, SubBytes e ShiftRows
# Semana 3: MixColumns, AddRoundKey e transformacoes inversas
# Semana 4: Key Expansion e Datapath AES-128
# Semana 5: SPI Front-End e PLL mock
# Semana 6: AES Engine e memoria compartilhada
# Semana 7: Integracao top-level, lint e CDC
# Semana 8: Sintese logica e baseline de PPA
# Use make help para consultar os comandos.
# ==============================================================================
.DEFAULT_GOAL := help

RTL_DIR := rtl
TB_DIR := tb
AES_DIR := $(RTL_DIR)/minisoc_aes
WEEK ?= 2
SBOX := $(AES_DIR)/minisoc_aes_sbox.sv
SUB := $(AES_DIR)/minisoc_aes_sub_bytes.sv
SHIFT := $(AES_DIR)/minisoc_aes_shift_rows.sv
TB_SBOX := $(TB_DIR)/minisoc_aes_sbox_tb.sv
TB_SUB := $(TB_DIR)/minisoc_aes_sub_bytes_tb.sv
TB_SHIFT := $(TB_DIR)/minisoc_aes_shift_rows_tb.sv
SBOX_REF := $(TB_DIR)/vectors/aes_sbox_ref.hex

ifneq ($(WEEK),2)
$(error WEEK=$(WEEK) invalida; use WEEK=2 para o fluxo basico)
endif

RTL_FILES := $(SBOX) $(SUB) $(SHIFT)
TB_FILES := $(TB_SBOX) $(TB_SUB) $(TB_SHIFT)

TIMESCALE := 1ns/1ps
VLOGAN_FLAGS := -full64 -sverilog -kdb +lint=all -timescale=$(TIMESCALE)
VCS_FLAGS := -full64 -timescale=$(TIMESCALE) -debug_access+all -kdb
VCS_VERIFY_FLAGS := -full64 -sverilog -timescale=$(TIMESCALE)

.PHONY: all check syntax compile run semana2 semana2-synopsys clean help
all: run

check:
	@command -v vlogan >/dev/null 2>&1 || { echo "ERRO: vlogan nao encontrado"; exit 1; }
	@command -v vcs >/dev/null 2>&1 || { echo "ERRO: vcs nao encontrado"; exit 1; }
	@set -e; for file in $(RTL_FILES) $(TB_FILES); do test -f "$$file" || { echo "ERRO: $$file nao encontrado"; exit 1; }; done
	@echo "==> Ambiente OK."

syntax: check
	$(call run_logged,semana2/analysis.log,vlogan $(VLOGAN_FLAGS) $(RTL_FILES) $(TB_FILES))

compile: syntax
	$(call run_logged,minisoc_aes_sbox_tb/compile.log,vcs $(VCS_FLAGS) -top minisoc_aes_sbox_tb -o simv_sbox_vcs)
	$(call run_logged,minisoc_aes_sub_bytes_tb/compile.log,vcs $(VCS_FLAGS) -top minisoc_aes_sub_bytes_tb -o simv_sub_bytes_vcs)
	$(call run_logged,minisoc_aes_shift_rows_tb/compile.log,vcs $(VCS_FLAGS) -top minisoc_aes_shift_rows_tb -o simv_shift_rows_vcs)

run: compile
	@test -f $(SBOX_REF) || { echo "ERRO: tabela de referencia ausente"; exit 1; }
	$(call run_checked_simulation,minisoc_aes_sbox_tb,minisoc_aes_sbox_tb,./simv_sbox_vcs)
	$(call run_checked_simulation,minisoc_aes_sub_bytes_tb,minisoc_aes_sub_bytes_tb,./simv_sub_bytes_vcs)
	$(call run_checked_simulation,minisoc_aes_shift_rows_tb,minisoc_aes_shift_rows_tb,./simv_shift_rows_vcs)
	@echo "==> Semana 2: execucoes concluidas; revise os resultados dos TBs."

semana2:
	@$(MAKE) WEEK=2 run
semana2-synopsys: semana2

# Limpeza restrita aos artefatos de simulacao da raiz.
# Nao remove libs/, syn/runs/, verification/ ou spyglass/.
clean:
	@echo "==> Removendo arquivos temporarios de simulacao..."
	rm -rf csrc simv simv.daidir simv_* \
		AN.DB ucli.key novas* verdiLog \
		DVEfiles .vlogan* vc_hdrs.h *.log
	@echo "==> Limpeza concluida."

help:
	@echo "MiniSoC AES - Trilha RTL Design"
	@echo "REGRESSOES SEMANAIS"
	@echo "  make regression (Golden Model e Semanas 2 a 7)"
	@echo "  make golden-check"
	@echo "  make semana2 (ou semana2-synopsys)"
	@echo "  make semana3-synopsys"
	@echo "  make semana4-synopsys"
	@echo "  make semana5-synopsys"
	@echo "  make semana6-synopsys"
	@echo "  make semana7-synopsys"
	@echo "TESTES INDIVIDUAIS"
	@echo "  make test-aes-engine | test-aes-control | test-memory"
	@echo "  make test-cdc-cmd | test-cdc-status | test-ownership | test-reset | test-top"
	@echo "ANALISE ESTATICA"
	@echo "  make lint-spyglass"
	@echo "  make cdc-spyglass"
	@echo "SINTESE LOGICA - SEMANA 8"
	@echo "  make syn-check"
	@echo "  make syn-elaborate"
	@echo "  make syn-compile SYN_PRECHECK_APPROVED=1"
	@echo "  make semana8-synopsys SYN_PRECHECK_APPROVED=1"
	@echo "  make syn-help"
	@echo "UTILITARIOS"
	@echo "  make WEEK=2 syntax"
	@echo "  make clean"
	@echo "  make help"

# ==============================================================================
# SEMANA 3 - TRANSFORMACOES AES
# ==============================================================================
SEMANA3_RTL := $(SBOX) $(SUB) $(SHIFT) \
    $(AES_DIR)/minisoc_aes_mix_columns.sv \
    $(AES_DIR)/minisoc_aes_add_round_key.sv \
    $(AES_DIR)/minisoc_aes_inv_sbox.sv \
    $(AES_DIR)/minisoc_aes_inv_sub_bytes.sv \
    $(AES_DIR)/minisoc_aes_inv_shift_rows.sv \
    $(AES_DIR)/minisoc_aes_inv_mix_columns.sv
SEMANA3_TB := $(TB_DIR)/minisoc_aes_mix_columns_tb.sv \
    $(TB_DIR)/minisoc_aes_add_round_key_tb.sv \
    $(TB_DIR)/minisoc_aes_inv_sub_bytes_tb.sv \
    $(TB_DIR)/minisoc_aes_inv_shift_rows_tb.sv \
    $(TB_DIR)/minisoc_aes_inv_mix_columns_tb.sv

# Verificacao compartilhada de ferramentas e fontes para semanas 3-5.
define check_vcs_sources
	@command -v vlogan >/dev/null 2>&1 || { echo "ERRO: vlogan nao encontrado"; exit 1; }
	@command -v vcs >/dev/null 2>&1 || { echo "ERRO: vcs nao encontrado"; exit 1; }
	@set -e; for file in $(1); do test -f "$$file" || { echo "ERRO: $$file nao encontrado"; exit 1; }; done
endef

.PHONY: semana3-synopsys
semana3-synopsys:
	$(call check_vcs_sources,$(SEMANA3_RTL) $(SEMANA3_TB))
	$(call run_logged,semana3/analysis.log,vlogan $(VLOGAN_FLAGS) $(SEMANA3_RTL) $(SEMANA3_TB))
	$(call run_logged,minisoc_aes_mix_columns_tb/compile.log,vcs $(VCS_FLAGS) -top minisoc_aes_mix_columns_tb -o simv_mix_columns_vcs)
	$(call run_checked_simulation,minisoc_aes_mix_columns_tb,minisoc_aes_mix_columns_tb,./simv_mix_columns_vcs)
	$(call run_logged,minisoc_aes_add_round_key_tb/compile.log,vcs $(VCS_FLAGS) -top minisoc_aes_add_round_key_tb -o simv_add_round_key_vcs)
	$(call run_checked_simulation,minisoc_aes_add_round_key_tb,minisoc_aes_add_round_key_tb,./simv_add_round_key_vcs)
	$(call run_logged,minisoc_aes_inv_sub_bytes_tb/compile.log,vcs $(VCS_FLAGS) -top minisoc_aes_inv_sub_bytes_tb -o simv_inv_sub_bytes_vcs)
	$(call run_checked_simulation,minisoc_aes_inv_sub_bytes_tb,minisoc_aes_inv_sub_bytes_tb,./simv_inv_sub_bytes_vcs)
	$(call run_logged,minisoc_aes_inv_shift_rows_tb/compile.log,vcs $(VCS_FLAGS) -top minisoc_aes_inv_shift_rows_tb -o simv_inv_shift_rows_vcs)
	$(call run_checked_simulation,minisoc_aes_inv_shift_rows_tb,minisoc_aes_inv_shift_rows_tb,./simv_inv_shift_rows_vcs)
	$(call run_logged,minisoc_aes_inv_mix_columns_tb/compile.log,vcs $(VCS_FLAGS) -top minisoc_aes_inv_mix_columns_tb -o simv_inv_mix_columns_vcs)
	$(call run_checked_simulation,minisoc_aes_inv_mix_columns_tb,minisoc_aes_inv_mix_columns_tb,./simv_inv_mix_columns_vcs)
	@echo "==> Semana 3: execucoes concluidas; revise os resultados dos TBs."

# SEMANA 4 - KEY EXPANSION E DATAPATH
SEMANA4_RTL := $(SEMANA3_RTL) \
    $(AES_DIR)/minisoc_aes_key_exp.sv \
    $(AES_DIR)/minisoc_aes_dp.sv
SEMANA4_TB := $(TB_DIR)/minisoc_aes_key_exp_tb.sv $(TB_DIR)/minisoc_aes_dp_tb.sv
.PHONY: semana4-synopsys
semana4-synopsys:
	$(call check_vcs_sources,$(SEMANA4_RTL) $(SEMANA4_TB))
	$(call run_logged,semana4/analysis.log,vlogan $(VLOGAN_FLAGS) $(SEMANA4_RTL) $(SEMANA4_TB))
	$(call run_logged,minisoc_aes_key_exp_tb/compile.log,vcs $(VCS_FLAGS) -top minisoc_aes_key_exp_tb -o simv_key_exp_vcs)
	$(call run_checked_simulation,minisoc_aes_key_exp_tb,minisoc_aes_key_exp_tb,./simv_key_exp_vcs)
	$(call run_logged,minisoc_aes_dp_tb/compile.log,vcs $(VCS_FLAGS) -top minisoc_aes_dp_tb -o simv_dp_vcs)
	$(call run_checked_simulation,minisoc_aes_dp_tb,minisoc_aes_dp_tb,./simv_dp_vcs)
	@echo "==> Semana 4: execucoes concluidas; revise os resultados dos TBs."

# SEMANA 5 - SPI E PLL MOCK
SEMANA5_RTL := $(RTL_DIR)/minisoc_spi/minisoc_spi.sv $(RTL_DIR)/minisoc_pll/minisoc_pll_mock.sv
SEMANA5_TB := $(TB_DIR)/minisoc_spi_tb.sv $(TB_DIR)/minisoc_pll_mock_tb.sv $(TB_DIR)/minisoc_spi_pll_tb.sv
.PHONY: semana5-synopsys
semana5-synopsys:
	$(call check_vcs_sources,$(SEMANA5_RTL) $(SEMANA5_TB))
	$(call run_logged,semana5/analysis.log,vlogan $(VLOGAN_FLAGS) $(SEMANA5_RTL) $(SEMANA5_TB))
	$(call run_logged,minisoc_spi_tb/compile.log,vcs $(VCS_FLAGS) -top minisoc_spi_tb -o simv_spi_vcs)
	$(call run_checked_simulation,minisoc_spi_tb,minisoc_spi_tb,./simv_spi_vcs)
	$(call run_logged,minisoc_pll_mock_tb/compile.log,vcs $(VCS_FLAGS) -top minisoc_pll_mock_tb -o simv_pll_vcs)
	$(call run_checked_simulation,minisoc_pll_mock_tb,minisoc_pll_mock_tb,./simv_pll_vcs)
	$(call run_logged,minisoc_spi_pll_tb/compile.log,vcs $(VCS_FLAGS) -top minisoc_spi_pll_tb -o simv_spi_pll_vcs)
	$(call run_checked_simulation,minisoc_spi_pll_tb,minisoc_spi_pll_tb,./simv_spi_pll_vcs)
	@echo "==> Semana 5: execucoes concluidas; revise os resultados dos TBs."

# ==============================================================================
# SEMANAS 6 E 7 - VERIFICACAO FUNCIONAL
# ==============================================================================
SEMANA6_AES_RTL := $(sort $(wildcard $(AES_DIR)/*.sv))
SEMANA6_MEM_RTL := $(RTL_DIR)/minisoc_mem/minisoc_memory.sv
ifndef VERIFY_RUN_ID
VERIFY_RUN_ID := $(shell date +%Y%m%d_%H%M%S_%N)
endif

export VERIFY_RUN_ID
VERIFY_DIR := verification/make/$(VERIFY_RUN_ID)

# Mensagens finais esperadas dos testbenches.
PASS_minisoc_aes_sbox_tb := PASS: Todas as 256 entradas da S-box foram verificadas!
PASS_minisoc_aes_sub_bytes_tb := PASS: SubBytes da rodada 10!
PASS_minisoc_aes_shift_rows_tb := PASS: ShiftRows da rodada 10!
PASS_minisoc_aes_mix_columns_tb := PASS: Todos os testes do MixColumns!
PASS_minisoc_aes_add_round_key_tb := PASS: Todos os testes do AddRoundKey!
PASS_minisoc_aes_inv_sub_bytes_tb := PASS: Todos os testes do InvSubBytes!
PASS_minisoc_aes_inv_shift_rows_tb := PASS: Todos os testes do InvShiftRows!
PASS_minisoc_aes_inv_mix_columns_tb := PASS: Todos os testes do InvMixColumns!
PASS_minisoc_aes_key_exp_tb := PASS: Key Expansion AES-128 - todos os testes!
PASS_minisoc_aes_dp_tb := PASS: Datapath AES-128 - todos os testes!
PASS_minisoc_spi_tb := PASS: minisoc_spi_tb - todas as verificacoes passaram
PASS_minisoc_pll_mock_tb := PASS: minisoc_pll_mock_tb - todas as verificacoes passaram
PASS_minisoc_spi_pll_tb := PASS: minisoc_spi_pll_tb - todas as verificacoes passaram
PASS_minisoc_aes_top_tb := AES ENGINE VERIFICATION: PASS
PASS_minisoc_aes_top_control_tb := AES ENGINE CONTROL VERIFICATION: PASS
PASS_minisoc_memory_tb := PASS: minisoc_memory_tb - todas as verificacoes passaram
PASS_minisoc_cdc_cmd_tb := CDC COMMAND VERIFICATION: PASS
PASS_minisoc_cdc_status_tb := CDC STATUS VERIFICATION: PASS
PASS_minisoc_mem_ownership_tb := MEMORY OWNERSHIP VERIFICATION: PASS
PASS_minisoc_reset_ctrl_tb := RESET CONTROL VERIFICATION: PASS
PASS_minisoc_top_tb := MINISOC TOP VERIFICATION: PASS

# Argumentos: caminho relativo do log, comando.
define run_logged
	@mkdir -p "$(dir $(VERIFY_DIR)/$(1))"
	@bash -o pipefail -c 'log="$$1"; shift; "$$@" 2>&1 | tee "$$log"' _ "$(VERIFY_DIR)/$(1)" $(2)
endef

# Argumentos: diretorio do teste, top do TB, executavel.
define run_checked_simulation
	@test -n "$(PASS_$(2))" || { echo "ERRO: criterio ausente para $(2)"; exit 1; }
	$(call run_logged,$(1)/simulation.log,$(3))
	@grep -Fxq -- "$(PASS_$(2))" "$(VERIFY_DIR)/$(1)/simulation.log" || { echo "FAIL: Mensagem final ausente para $(2)"; exit 1; }
	@echo "PASS: $(2) - resultado validado"
endef

CDC_DIR := $(RTL_DIR)/minisoc_cdc
CTRL_DIR := $(RTL_DIR)/minisoc_ctrl
MEM_DIR := $(RTL_DIR)/minisoc_mem
SEMANA7_RTL := $(SEMANA6_AES_RTL) \
    $(sort $(wildcard $(RTL_DIR)/minisoc_spi/*.sv)) \
    $(sort $(wildcard $(RTL_DIR)/minisoc_pll/*.sv)) \
    $(sort $(wildcard $(MEM_DIR)/*.sv)) \
    $(sort $(wildcard $(CDC_DIR)/*.sv)) \
    $(sort $(wildcard $(CTRL_DIR)/*.sv)) \
    $(RTL_DIR)/minisoc_top.sv

# Argumentos: diretorio, top do TB, arquivos RTL.
define run_verification
	@command -v vcs >/dev/null 2>&1 || { echo "ERRO: vcs nao encontrado"; exit 1; }
	@set -e; for file in $(3) $(TB_DIR)/$(2).sv; do test -f "$$file" || { echo "ERRO: $$file nao encontrado"; exit 1; }; done
	@mkdir -p $(VERIFY_DIR)/$(1)
	vcs $(VCS_VERIFY_FLAGS) -top $(2) $(3) $(TB_DIR)/$(2).sv \
		-Mdir=$(VERIFY_DIR)/$(1)/csrc -o $(VERIFY_DIR)/$(1)/simv \
		-l $(VERIFY_DIR)/$(1)/compile.log
	$(call run_checked_simulation,$(1),$(2),./$(VERIFY_DIR)/$(1)/simv)
endef

.PHONY: test-aes-engine test-aes-control test-memory semana6-synopsys
.PHONY: test-cdc-cmd test-cdc-status test-ownership test-reset test-top semana7-synopsys

test-aes-engine:
	$(call run_verification,aes,minisoc_aes_top_tb,$(SEMANA6_AES_RTL) $(SEMANA6_MEM_RTL))

test-aes-control:
	$(call run_verification,aes_control,minisoc_aes_top_control_tb,$(SEMANA6_AES_RTL) $(SEMANA6_MEM_RTL))

test-memory:
	$(call run_verification,memory,minisoc_memory_tb,$(SEMANA6_MEM_RTL))
semana6-synopsys:
	@$(MAKE) test-aes-engine
	@$(MAKE) test-aes-control
	@$(MAKE) test-memory
	@echo "==> Semana 6: execucoes concluidas; revise os resultados dos TBs."

test-cdc-cmd:
	$(call run_verification,cdc_cmd,minisoc_cdc_cmd_tb,$(CDC_DIR)/minisoc_cdc_cmd.sv)
test-cdc-status:
	$(call run_verification,cdc_status,minisoc_cdc_status_tb,$(CDC_DIR)/minisoc_cdc_cmd.sv $(CDC_DIR)/minisoc_cdc_status.sv)
test-ownership:
	$(call run_verification,ownership,minisoc_mem_ownership_tb,$(MEM_DIR)/minisoc_memory.sv $(MEM_DIR)/minisoc_mem_ownership.sv)
test-reset:
	$(call run_verification,reset,minisoc_reset_ctrl_tb,$(CTRL_DIR)/minisoc_reset_ctrl.sv $(RTL_DIR)/minisoc_pll/minisoc_pll_mock.sv)
test-top:
	$(call run_verification,top,minisoc_top_tb,$(SEMANA7_RTL))
semana7-synopsys:
	@$(MAKE) test-cdc-cmd
	@$(MAKE) test-cdc-status
	@$(MAKE) test-ownership
	@$(MAKE) test-reset
	@$(MAKE) test-top
	@echo "==> Semana 7: execucoes concluidas; revise os resultados dos TBs."


# GOLDEN MODEL - VALIDACAO E REPRODUCAO
PYTHON ?= python3

.PHONY: golden-check
golden-check:
	@command -v "$(PYTHON)" >/dev/null 2>&1 || { echo "ERRO: Python nao encontrado"; exit 1; }
	@$(PYTHON) -B -c 'import Crypto; import sys; from pathlib import Path; expected = Path("requirements.txt").read_text().strip(); actual = "pycryptodome==" + Crypto.__version__; sys.exit("ERRO: Dependencia ou ambiente invalido") if actual != expected or not __debug__ else print("PASS: " + actual)'
	$(call run_logged,golden/model.log,$(PYTHON) -B scripts/test_golden_model.py)
	@grep -Fxq "GOLDEN MODEL VALIDATION: PASS" "$(VERIFY_DIR)/golden/model.log"
	$(call run_logged,golden/vectors.log,$(PYTHON) -B scripts/generate_aes_vectors.py --output-dir "$(VERIFY_DIR)/golden/vectors")
	@grep -Fxq "VECTOR EXPORT: PASS" "$(VERIFY_DIR)/golden/vectors.log"
	@set -e; base=tb/vectors; generated="$(VERIFY_DIR)/golden/vectors"; cmp "$$base/manifest.txt" "$$generated/manifest.txt"; count=1; while IFS= read -r case_name; do for file in config.hex input.hex expected.hex; do cmp "$$base/$$case_name/$$file" "$$generated/$$case_name/$$file"; count=$$((count + 1)); done; done < "$$generated/manifest.txt"; test "$$count" -eq 55; echo "PASS: $$count/55 arquivos identicos" > "$(VERIFY_DIR)/golden/reproducibility.log"; cat "$(VERIFY_DIR)/golden/reproducibility.log"
	@echo "PASS: GOLDEN MODEL E VETORES"

# REGRESSAO FUNCIONAL COMPLETA - SEMANAS 2 A 7
.PHONY: regression
regression:
	@echo "===== REGRESSION: $(VERIFY_RUN_ID) ====="
	@$(MAKE) golden-check
	@$(MAKE) semana2-synopsys
	@$(MAKE) semana3-synopsys
	@$(MAKE) semana4-synopsys
	@$(MAKE) semana5-synopsys
	@$(MAKE) semana6-synopsys
	@$(MAKE) semana7-synopsys
	@echo "PASS: REGRESSAO FUNCIONAL COMPLETA"
	@echo "Resultados: $(VERIFY_DIR)"

# SPYGLASS - LINT E CDC ESTRUTURAL
SPYGLASS_SCRIPTS := $(CURDIR)/scripts/spyglass
SPYGLASS_RUN_DIR := $(CURDIR)/spyglass/make_runs
SPYGLASS_MEM_LIMIT := 8388608
.PHONY: lint-spyglass cdc-spyglass
lint-spyglass:
	@command -v sg_shell >/dev/null 2>&1 || { echo "ERRO: sg_shell nao encontrado"; exit 1; }
	@mkdir -p "$(SPYGLASS_RUN_DIR)/lint"
	cd "$(SPYGLASS_RUN_DIR)/lint" && ulimit -v $(SPYGLASS_MEM_LIMIT) && sg_shell -tcl "$(SPYGLASS_SCRIPTS)/run_lint.tcl"
cdc-spyglass:
	@command -v sg_shell >/dev/null 2>&1 || { echo "ERRO: sg_shell nao encontrado"; exit 1; }
	@mkdir -p "$(SPYGLASS_RUN_DIR)/cdc"
	cd "$(SPYGLASS_RUN_DIR)/cdc" && ulimit -v $(SPYGLASS_MEM_LIMIT) && sg_shell -tcl "$(SPYGLASS_SCRIPTS)/run_cdc.tcl"

# ==============================================================================
# SEMANA 8 - SINTESE LOGICA
# ==============================================================================
SYN_DIR := $(CURDIR)/syn
SYN_SCRIPT := $(SYN_DIR)/scripts/run_synthesis.tcl
SYN_RUNS_DIR := $(SYN_DIR)/runs
DC_SHELL ?= dc_shell
SYN_MAX_CORES ?= 4
PLL_DIV ?= 1
SYN_PRECHECK_APPROVED ?= 0
.PHONY: syn-check syn-elaborate syn-compile semana8-synopsys syn-help _syn-run

syn-check:
	@command -v "$(DC_SHELL)" >/dev/null 2>&1 || { echo "ERRO: Design Compiler nao encontrado"; exit 1; }
	@command -v bash >/dev/null 2>&1 && test -x /usr/bin/time || { echo "ERRO: bash ou GNU time ausente"; exit 1; }
	@set -e; for file in "$(SYN_SCRIPT)" "$(SYN_DIR)/scripts/setup.tcl" "$(SYN_DIR)/scripts/generate_reports.tcl" "$(SYN_DIR)/filelists/rtl.f" "$(SYN_DIR)/constraints/minisoc_top.sdc"; do test -r "$$file" || { echo "ERRO: arquivo requerido ausente"; exit 1; }; done
	@bash -c 'shopt -s nullglob; files=("$(CURDIR)"/libs/*.db); [[ $${#files[@]} -eq 1 && -f "$${files[0]}" && -r "$${files[0]}" ]] || { echo "ERRO: disponibilize exatamente uma biblioteca local legivel"; exit 1; }'
	@case "$(SYN_MAX_CORES)" in 1|2|4) ;; *) echo "ERRO: Use SYN_MAX_CORES=1, 2 ou 4"; exit 1 ;; esac
	@case "$(PLL_DIV)" in 1|2|4|8) ;; *) echo "ERRO: Use PLL_DIV=1, 2, 4 ou 8"; exit 1 ;; esac
	@echo "==> Requisitos basicos de sintese verificados."

syn-elaborate:
	@$(MAKE) --no-print-directory _syn-run SYN_MODE=elaborate SYN_PRECHECK_APPROVED=0

syn-compile:
	@if [ "$(SYN_PRECHECK_APPROVED)" != "1" ]; then \
		echo "ERRO: Sintese completa nao autorizada."; \
		echo "Execute e revise primeiro make syn-elaborate."; \
		echo "Depois use make syn-compile SYN_PRECHECK_APPROVED=1."; exit 1; fi
	@$(MAKE) --no-print-directory _syn-run SYN_MODE=compile

# A autorizacao e conferida novamente no alvo interno e no script Tcl.
_syn-run:
	@case "$(SYN_MODE)" in elaborate) ;; compile) test "$(SYN_PRECHECK_APPROVED)" = 1 || { echo "ERRO: Sintese nao autorizada"; exit 1; } ;; *) echo "ERRO: SYN_MODE invalido"; exit 1 ;; esac
	@$(MAKE) --no-print-directory syn-check
	@mkdir -p "$(SYN_RUNS_DIR)"
	@bash -c 'set -e; set -o pipefail; umask 077; \
		launch_dir=$$(mktemp -d "$(SYN_RUNS_DIR)/launch_XXXXXXXX"); \
		echo "==> Diretorio de execucao: $$launch_dir"; \
		cd "$$launch_dir"; \
		export SYN_MODE="$(SYN_MODE)"; \
		export SYN_MAX_CORES="$(SYN_MAX_CORES)"; \
		export PLL_DIV="$(PLL_DIV)"; \
		export SYN_PRECHECK_APPROVED="$(SYN_PRECHECK_APPROVED)"; \
		/usr/bin/time -v "$(DC_SHELL)" -f "$(SYN_SCRIPT)" 2>&1 | tee "$$launch_dir/synthesis.log"'

semana8-synopsys: syn-compile
syn-help:
	@echo "Semana 8 - Sintese logica"
	@echo "  make syn-check"
	@echo "  make syn-elaborate"
	@echo "  make syn-compile SYN_PRECHECK_APPROVED=1"
	@echo "  make semana8-synopsys SYN_PRECHECK_APPROVED=1"
	@echo "  SYN_MAX_CORES=1|2|4 (padrao: 4)"
	@echo "  PLL_DIV=1|2|4|8 (padrao: 1)"
	@echo "Resultados locais: syn/runs/"
	@echo "Bibliotecas locais: libs/"
	@echo "Arquivos proprietarios nao devem ser versionados."
