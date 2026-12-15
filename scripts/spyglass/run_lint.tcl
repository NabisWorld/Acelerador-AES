# MiniSoC AES - Semana 7
# Analise consolidada de lint RTL.

set SCRIPT_DIR [file dirname [file normalize [info script]]]

new_project minisoc_lint

source [file join $SCRIPT_DIR setup.tcl]

current_goal lint/lint_rtl

run_goal

exit -save
