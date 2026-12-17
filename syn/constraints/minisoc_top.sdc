# ============================================================
# Project: MiniSoC AES - Acelerador AES
# Week 8 - Logic Synthesis
# File: minisoc_top.sdc
# Top-level: minisoc_top
# Reference revision: f48a261
#
# Preliminary timing constraints.
# Time values are expressed in ns.
# Validate library time units before applying.
# ============================================================

# ------------------------------------------------------------
# 1. Clock configuration
# ------------------------------------------------------------

set CLK_PERIOD     0.500
set SPI_CLK_PERIOD 40.000
set MEM_CLK_PERIOD 5.000

# Default PLL scenario: divide by 1.
# Can be overridden by the synthesis script.

if {![info exists PLL_DIV]} {
    set PLL_DIV 1
}

if {$PLL_DIV ni {1 2 4 8}} {
    error "Invalid PLL divisor. Expected 1, 2, 4 or 8."
}

set SYS_CLK_PERIOD [expr {$CLK_PERIOD * $PLL_DIV}]

# ------------------------------------------------------------
# 2. Required clock objects
# ------------------------------------------------------------

set REF_CLK_PORT [get_ports clk]
set SPI_CLK_PORT [get_ports spi_sclk]
set MEM_CLK_PORT [get_ports mem_clk]

set PLL_CLK_IN  [get_pins u_pll/clk_i]
set PLL_CLK_OUT [get_pins u_pll/sys_clk_o]

foreach obj [list \
    $REF_CLK_PORT \
    $SPI_CLK_PORT \
    $MEM_CLK_PORT \
    $PLL_CLK_IN \
    $PLL_CLK_OUT] {

    if {[sizeof_collection $obj] != 1} {
        error "Required clock port or pin not found"
    }
}

# ------------------------------------------------------------
# 3. Primary clocks
# ------------------------------------------------------------

create_clock \
    -name clk \
    -period $CLK_PERIOD \
    -waveform [list 0.0 [expr {$CLK_PERIOD / 2.0}]] \
    $REF_CLK_PORT

create_clock \
    -name spi_sclk \
    -period $SPI_CLK_PERIOD \
    -waveform [list 0.0 [expr {$SPI_CLK_PERIOD / 2.0}]] \
    $SPI_CLK_PORT

create_clock \
    -name mem_clk \
    -period $MEM_CLK_PERIOD \
    -waveform [list 0.0 [expr {$MEM_CLK_PERIOD / 2.0}]] \
    $MEM_CLK_PORT

# ------------------------------------------------------------
# 4. Generated AES clock
# ------------------------------------------------------------

create_generated_clock \
    -name sys_clk \
    -source $PLL_CLK_IN \
    -master_clock clk \
    -divide_by $PLL_DIV \
    $PLL_CLK_OUT

# ------------------------------------------------------------
# 5. Clock uncertainty
# ------------------------------------------------------------

# Preliminary engineering assumptions.
# These values are not extracted from a physical PLL
# or from an approved clock-tree specification.

set REF_SETUP_UNCERTAINTY 0.050
set REF_HOLD_UNCERTAINTY  0.020

set SYS_SETUP_UNCERTAINTY 0.050
set SYS_HOLD_UNCERTAINTY  0.020

set SPI_SETUP_UNCERTAINTY 0.200
set SPI_HOLD_UNCERTAINTY  0.100

set MEM_SETUP_UNCERTAINTY 0.100
set MEM_HOLD_UNCERTAINTY  0.050

set_clock_uncertainty -setup \
    $REF_SETUP_UNCERTAINTY [get_clocks clk]

set_clock_uncertainty -hold \
    $REF_HOLD_UNCERTAINTY [get_clocks clk]

set_clock_uncertainty -setup \
    $SYS_SETUP_UNCERTAINTY [get_clocks sys_clk]

set_clock_uncertainty -hold \
    $SYS_HOLD_UNCERTAINTY [get_clocks sys_clk]

set_clock_uncertainty -setup \
    $SPI_SETUP_UNCERTAINTY [get_clocks spi_sclk]

set_clock_uncertainty -hold \
    $SPI_HOLD_UNCERTAINTY [get_clocks spi_sclk]

set_clock_uncertainty -setup \
    $MEM_SETUP_UNCERTAINTY [get_clocks mem_clk]

set_clock_uncertainty -hold \
    $MEM_HOLD_UNCERTAINTY [get_clocks mem_clk]

# ------------------------------------------------------------
# 6. External interface timing
# ------------------------------------------------------------

# 6.1 SPI Mode 0
#
# MOSI is sampled on the rising edge of spi_sclk.
# MISO is updated on the falling edge of spi_sclk.
#
# The following I/O delays are preliminary engineering
# assumptions for the initial synthesis baseline.
#
# These values are not extracted from an approved
# external SPI controller or board timing specification.

set SPI_MOSI_DELAY_MAX  4.000
set SPI_MOSI_DELAY_MIN  0.500

set SPI_MISO_DELAY_MAX  4.000
set SPI_MISO_DELAY_MIN -1.000

# Required SPI timing objects.

set SPI_MOSI_PORT [get_ports spi_mosi]
set SPI_MISO_PORT [get_ports spi_miso]

foreach obj [list $SPI_MOSI_PORT $SPI_MISO_PORT] {
    if {[sizeof_collection $obj] != 1} {
        error "Required SPI timing port not found"
    }
}

# MOSI:
# External master launches data on the falling edge.
# Internal SPI registers capture data on the rising edge.

set_input_delay $SPI_MOSI_DELAY_MAX \
    -clock [get_clocks spi_sclk] \
    -clock_fall \
    -max \
    $SPI_MOSI_PORT

set_input_delay $SPI_MOSI_DELAY_MIN \
    -clock [get_clocks spi_sclk] \
    -clock_fall \
    -min \
    $SPI_MOSI_PORT

# MISO:
# Internal SPI registers launch data on the falling edge.
# External master captures data on the rising edge.
#
# Negative minimum output delay represents an assumed
# external receiver hold requirement.

set_output_delay $SPI_MISO_DELAY_MAX \
    -clock [get_clocks spi_sclk] \
    -max \
    $SPI_MISO_PORT

set_output_delay $SPI_MISO_DELAY_MIN \
    -clock [get_clocks spi_sclk] \
    -min \
    $SPI_MISO_PORT

# These constraints model regular SPI bit transfers.
# First-bit timing and transaction boundary requirements
# must be reviewed together with chip-select timing.

# 6.2 SPI chip select
#
# spi_cs_n is used both as a synchronous selection
# signal and as part of the local asynchronous reset.
#
# Preliminary assumption:
# The external controller changes chip select relative
# to the falling edge of spi_sclk.
#
# This is a baseline timing model, not a complete
# specification of SPI transaction boundaries.

set SPI_CS_DELAY_MAX 4.000
set SPI_CS_DELAY_MIN 0.500

set SPI_CS_PORT [get_ports spi_cs_n]

if {[sizeof_collection $SPI_CS_PORT] != 1} {
    error "Required SPI chip-select port not found"
}

set_input_delay $SPI_CS_DELAY_MAX \
    -clock [get_clocks spi_sclk] \
    -clock_fall \
    -max \
    $SPI_CS_PORT

set_input_delay $SPI_CS_DELAY_MIN \
    -clock [get_clocks spi_sclk] \
    -clock_fall \
    -min \
    $SPI_CS_PORT

# The synchronous selection path has been validated
# during preliminary elaboration.
#
# Transaction boundary timing, first-bit timing,
# reset pulse width and recovery/removal checks
# remain subject to further validation.
#
# No global false path is applied to chip select.

puts "SPI chip-select input delays configured."
puts "WARNING: SPI reset recovery/removal requires review."

# 6.3 External memory interface
#
# External interface is synchronous to mem_clk.
#
# Preliminary engineering timing budgets.
# These values are not based on an approved external
# device or board timing specification.

set MEM_INPUT_DELAY_MAX  1.000
set MEM_INPUT_DELAY_MIN  0.100

set MEM_OUTPUT_DELAY_MAX  1.000
set MEM_OUTPUT_DELAY_MIN -0.200

set MEM_INPUTS [get_ports {mem_i_data* mem_i_addr* mem_i_wr_en}]
set MEM_OUTPUTS [get_ports {mem_o_data*}]

if {[sizeof_collection $MEM_INPUTS] != 43} {
    error "Expected 43 external memory input bits"
}

if {[sizeof_collection $MEM_OUTPUTS] != 32} {
    error "Expected 32 external memory output bits"
}

set_input_delay $MEM_INPUT_DELAY_MAX \
    -clock [get_clocks mem_clk] \
    -max $MEM_INPUTS

set_input_delay $MEM_INPUT_DELAY_MIN \
    -clock [get_clocks mem_clk] \
    -min $MEM_INPUTS

set_output_delay $MEM_OUTPUT_DELAY_MAX \
    -clock [get_clocks mem_clk] \
    -max $MEM_OUTPUTS

set_output_delay $MEM_OUTPUT_DELAY_MIN \
    -clock [get_clocks mem_clk] \
    -min $MEM_OUTPUTS

# External timing constraints do not characterize
# the internal SRAM timing arcs.
#
# Paths ending at or starting from the memory
# black box may remain unconstrained.

puts "External memory I/O delays configured."
puts "WARNING: Memory internal timing is not characterized."

# 6.4 Interface timing status

puts "SPI MOSI input delays configured."
puts "SPI MISO output delays configured."
puts "WARNING: SPI I/O timing budgets are preliminary."
puts "WARNING: Memory I/O timing budgets are preliminary."

# ------------------------------------------------------------
# 7. Clock relationships and CDC
# ------------------------------------------------------------

# clk and sys_clk are treated as related clocks
# in the preliminary generated-clock model.
#
# spi_sclk and mem_clk have no guaranteed phase
# relationship with the reference/system clocks.
#
# No global asynchronous clock groups are applied.
# CDC exceptions are restricted to confirmed paths.

# ------------------------------------------------------------
# 7.1 SPI handshake synchronizers
# ------------------------------------------------------------

set SPI_REQ_SRC [get_cells -quiet u_spi/req_toggle_q_reg]
set SPI_REQ_DST [get_cells -quiet u_spi/req_meta_q_reg]

set SPI_ACK_SRC [get_cells -quiet u_spi/ack_toggle_q_reg]
set SPI_ACK_DST [get_cells -quiet u_spi/ack_meta_q_reg]

foreach obj [list \
    $SPI_REQ_SRC \
    $SPI_REQ_DST \
    $SPI_ACK_SRC \
    $SPI_ACK_DST] {

    if {[sizeof_collection $obj] != 1} {
        error "Required SPI CDC register not found"
    }
}

# Exclude only asynchronous transfers into the
# first synchronization stage.

set_false_path \
    -from $SPI_REQ_SRC \
    -to $SPI_REQ_DST

set_false_path \
    -from $SPI_ACK_SRC \
    -to $SPI_ACK_DST

# ------------------------------------------------------------
# 7.2 SPI bundled-data transfer
# ------------------------------------------------------------

# Preliminary implementation target:
# one destination clock period (0.500 ns).
#
# This is not a complete proof of bundled-data
# timing safety or handshake correctness.

set SPI_CDC_DATA_MAX 0.500

set SPI_DATA_SRC [get_cells -hierarchical -quiet \
    -filter {full_name =~ "u_spi/rx_frame_q_reg*"}]

set SPI_DATA_DST [get_cells -hierarchical -quiet \
    -filter {full_name =~ "u_spi/frame_sys_q_reg*"}]

if {[sizeof_collection $SPI_DATA_SRC] != 40} {
    error "Expected 40 SPI CDC source registers"
}

if {[sizeof_collection $SPI_DATA_DST] != 40} {
    error "Expected 40 SPI CDC destination registers"
}

set_max_delay $SPI_CDC_DATA_MAX \
    -ignore_clock_latency \
    -from $SPI_DATA_SRC \
    -to $SPI_DATA_DST

# Preliminary minimum-delay analysis reported
# a hold slack of -0.020 ns before technology mapping.
#
# Conventional hold analysis between asynchronous
# clocks does not fully represent the handshake.
#
# Review mapped delays and data stability before
# claiming CDC timing closure.

# ------------------------------------------------------------
# 7.3 Memory ownership synchronizer
# ------------------------------------------------------------

set MEM_GATE_SRC [get_cells -quiet \
    u_mem_ownership/ext_gate_q_reg]

set MEM_GATE_DST [get_cells -quiet \
    {u_mem_ownership/ext_gate_sync_q_reg[0]}]

foreach obj [list $MEM_GATE_SRC $MEM_GATE_DST] {
    if {[sizeof_collection $obj] != 1} {
        error "Required memory ownership CDC register not found"
    }
}

set_false_path \
    -from $MEM_GATE_SRC \
    -to $MEM_GATE_DST

# The reverse control path from clk to the external
# clock-gating latch remains under timing review.

# ------------------------------------------------------------
# 7.4 Remaining CDC paths
# ------------------------------------------------------------

# Preserve timing analysis of:
#
# - CDC command transfer (356 bits)
# - CDC status transfer (13 bits)
# - Related clk/sys_clk paths
# - Second synchronizer stages
# - Memory ownership control paths
#
# Remaining Week 7 CDC issues are not waived by
# the synthesis constraints.

puts "Three selective CDC false paths configured."
puts "SPI bundled-data maximum delay configured."
puts "WARNING: CDC timing closure requires further validation."

# ------------------------------------------------------------
# 8. Reset timing
# ------------------------------------------------------------

# rst_n is an asynchronous active-low external reset.
#
# No arbitrary clock-relative input delay is assigned.
# No global false path is applied to reset.
#
# Preliminary fanout analysis identified 27 endpoints:
#
# - 24 asynchronous clear pins
# - 1 memory clock-gating latch data input
# - 2 memory write-enable inputs
#
# Recovery/removal and memory control timing must
# be reviewed after technology mapping.
#
# SPI reset release remains a known Week 7 issue.
#
# A residual TIM-216 warning for rst_n is expected.
# Unconstrained reset paths remain a documented
# limitation of the preliminary baseline.

puts "WARNING: Asynchronous reset timing requires review."

# ------------------------------------------------------------
# 9. Black-box limitations
# ------------------------------------------------------------

# PLL and memory are intentionally abstracted.
#
# Physical PLL latency, jitter and internal timing
# are not characterized.
#
# SRAM access timing and internal clock/data mux
# timing are not characterized.
#
# Timing coverage must be checked after elaboration
# and after technology mapping.

# ------------------------------------------------------------
# 10. Timing configuration summary
# ------------------------------------------------------------

puts "============================================"
puts " MINISOC AES - PRELIMINARY CONSTRAINTS"
puts "============================================"
puts "Reference clock : $CLK_PERIOD ns"
puts "SPI clock       : $SPI_CLK_PERIOD ns"
puts "Memory clock    : $MEM_CLK_PERIOD ns"
puts "PLL divisor     : /$PLL_DIV"
puts "System clock    : $SYS_CLK_PERIOD ns"
puts "SPI MOSI/MISO   : Preliminary constraints applied"
puts "SPI chip select : Preliminary constraints applied"
puts "Memory I/O      : Pending"
puts "CDC exceptions  : Pending review"
puts "SPI CDC data    : Maximum delay 0.500 ns"
puts "Reset timing    : Pending detailed validation"
puts "PLL/SRAM timing : Uncharacterized black boxes"
puts "============================================"
puts "PRELIMINARY SDC LOADED"
puts "============================================"

