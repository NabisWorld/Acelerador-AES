
# ============================================================
# Project: MiniSoC AES - Acelerador AES
# Week 8 - Logic Synthesis
# File: rtl.f
# Top-level: minisoc_top
# Reference revision: f48a261
# Paths relative to the project root
# ============================================================

# ------------------------------------------------------------
# 1. AES - Basic transformations
# ------------------------------------------------------------

rtl/minisoc_aes/minisoc_aes_sbox.sv
rtl/minisoc_aes/minisoc_aes_inv_sbox.sv

rtl/minisoc_aes/minisoc_aes_sub_bytes.sv
rtl/minisoc_aes/minisoc_aes_inv_sub_bytes.sv

rtl/minisoc_aes/minisoc_aes_shift_rows.sv
rtl/minisoc_aes/minisoc_aes_inv_shift_rows.sv

rtl/minisoc_aes/minisoc_aes_mix_columns.sv
rtl/minisoc_aes/minisoc_aes_inv_mix_columns.sv

rtl/minisoc_aes/minisoc_aes_add_round_key.sv

# ------------------------------------------------------------
# 2. AES - Key expansion and datapath
# ------------------------------------------------------------

rtl/minisoc_aes/minisoc_aes_key_exp.sv
rtl/minisoc_aes/minisoc_aes_dp.sv

# ------------------------------------------------------------
# 3. AES Engine
# ------------------------------------------------------------

rtl/minisoc_aes/minisoc_aes_top.sv

# ------------------------------------------------------------
# 4. SPI interface
# ------------------------------------------------------------

rtl/minisoc_spi/minisoc_spi.sv

# ------------------------------------------------------------
# 5. PLL functional model
# ------------------------------------------------------------

rtl/minisoc_pll/minisoc_pll_mock.sv

# ------------------------------------------------------------
# 6. Clock domain crossing
# ------------------------------------------------------------

rtl/minisoc_cdc/minisoc_cdc_cmd.sv
rtl/minisoc_cdc/minisoc_cdc_status.sv

# ------------------------------------------------------------
# 7. Reset controller
# ------------------------------------------------------------

rtl/minisoc_ctrl/minisoc_reset_ctrl.sv

# ------------------------------------------------------------
# 8. Shared memory and ownership controller
# ------------------------------------------------------------

rtl/minisoc_mem/minisoc_memory.sv
rtl/minisoc_mem/minisoc_mem_ownership.sv

# ------------------------------------------------------------
# 9. MiniSoC integration
# ------------------------------------------------------------

rtl/minisoc_top.sv

