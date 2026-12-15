# MiniSoC AES - Semana 7
# Analise estrutural de CDC.
#
# Modelagem conservadora de quatro dominios:
# clk, spi_sclk, mem_clk e sys_clk.
#
# Esta configuracao nao representa signoff definitivo.
# As violacoes remanescentes devem ser documentadas
# e tratadas ou justificadas posteriormente.

set SCRIPT_DIR [file dirname [file normalize [info script]]]

new_project minisoc_cdc

source [file join $SCRIPT_DIR setup.tcl]

current_goal cdc/cdc_verify_struct

run_goal

exit -save
