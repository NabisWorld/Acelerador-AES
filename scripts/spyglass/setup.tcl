# MiniSoC AES - Semana 7
# Configuracao comum para analises SpyGlass.
# Validacao original: SpyGlass X-2025.06-SP2.

set SCRIPT_DIR [file dirname [file normalize [info script]]]
set ROOT [file normalize [file join $SCRIPT_DIR ../..]]

# Configuracoes de elaboracao.
set_option enableSV yes
set_option mthresh 40000

# Lista de arquivos RTL.
set RTL_FILES [list]

foreach DIR {
    minisoc_aes
    minisoc_spi
    minisoc_pll
    minisoc_mem
    minisoc_cdc
    minisoc_ctrl
} {
    foreach FILE [lsort [glob $ROOT/rtl/$DIR/*.sv]] {
        lappend RTL_FILES $FILE
    }
}

lappend RTL_FILES $ROOT/rtl/minisoc_top.sv

# Leitura e definicao do top-level.
read_file -type verilog $RTL_FILES

set_option top minisoc_top

# Restricoes utilizadas na analise consolidada.
read_file -type sgdc \
    [file join $SCRIPT_DIR constraints minisoc_top_final.sgdc]
