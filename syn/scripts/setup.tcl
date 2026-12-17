# ============================================================
# Project: MiniSoC AES - Acelerador AES
# Week 8 - Logic Synthesis
# File: setup.tcl
# Tool: Synopsys Design Compiler
# ============================================================

# ------------------------------------------------------------
# 1. Design configuration
# ------------------------------------------------------------

set DESIGN_NAME minisoc_top

# ------------------------------------------------------------
# 2. Project paths
# ------------------------------------------------------------

set SCRIPT_DIR [file dirname [file normalize [info script]]]

set PROJECT_ROOT [file normalize \
    [file join $SCRIPT_DIR ../..]]

set RTL_DIR [file join $PROJECT_ROOT rtl]
set LIB_DIR [file join $PROJECT_ROOT libs]
set SYN_DIR [file join $PROJECT_ROOT syn]

set CONSTRAINT_DIR [file join $SYN_DIR constraints]
set FILELIST_DIR   [file join $SYN_DIR filelists]
set BLACKBOX_DIR   [file join $SYN_DIR blackboxes]
set RUNS_DIR       [file join $SYN_DIR runs]

# ------------------------------------------------------------
# 3. Directory validation
# ------------------------------------------------------------

foreach dir [list $RTL_DIR $LIB_DIR $SYN_DIR] {
    if {![file isdirectory $dir]} {
        error "Required project directory not found: $dir"
    }
}

# ------------------------------------------------------------
# 4. Technology library selection
# ------------------------------------------------------------

set TECH_LIBS [lsort [glob -nocomplain \
    -types f -directory $LIB_DIR *.db]]

if {[llength $TECH_LIBS] == 0} {
    error "No technology .db library found in libs/"
}

if {[llength $TECH_LIBS] > 1} {
    error "Multiple technology libraries found. Select the intended library explicitly."
}

set TECH_LIB [lindex $TECH_LIBS 0]

if {![file readable $TECH_LIB]} {
    error "Technology library is not readable"
}

# ------------------------------------------------------------
# 5. Design Compiler library configuration
# ------------------------------------------------------------

set_app_var target_library [list $TECH_LIB]

set_app_var link_library [list "*" $TECH_LIB]

set_app_var search_path [concat \
    [get_app_var search_path] \
    [list $RTL_DIR $LIB_DIR $BLACKBOX_DIR]]

# ------------------------------------------------------------
# Host resource configuration
# ------------------------------------------------------------

set MAX_CORES 4

if {[info exists ::env(SYN_MAX_CORES)]} {
    set MAX_CORES $::env(SYN_MAX_CORES)
}

if {$MAX_CORES ni {1 2 4}} {
    error "Invalid core count. Use 1, 2 or 4."
}

set_host_options -max_cores $MAX_CORES

puts "Maximum synthesis cores: $MAX_CORES"

# ------------------------------------------------------------
# Native black-box configuration
# ------------------------------------------------------------

set BLACKBOX_MODULES [list \
    minisoc_pll_mock \
    minisoc_memory]

set_app_var hdlin_elaborate_black_box \
    $BLACKBOX_MODULES

puts "Intentional black-box modules: $BLACKBOX_MODULES"

# ------------------------------------------------------------
# 6. Local execution directory
# ------------------------------------------------------------

set RUN_TAG [clock format [clock seconds] \
    -format "%Y%m%d_%H%M%S"]

set RUN_DIR [file join $RUNS_DIR \
    "preliminary_${RUN_TAG}_[pid]"]

set WORK_DIR   [file join $RUN_DIR work]
set REPORT_DIR [file join $RUN_DIR reports]
set OUTPUT_DIR [file join $RUN_DIR output]

if {[file exists $RUN_DIR]} {
    error "Synthesis run directory already exists"
}

foreach dir [list \
    $RUN_DIR \
    $WORK_DIR \
    $REPORT_DIR \
    $OUTPUT_DIR] {

    file mkdir $dir
}

# ------------------------------------------------------------
# 7. Working directory
# ------------------------------------------------------------

cd $RUN_DIR

# ------------------------------------------------------------
# 8. Configuration summary
# ------------------------------------------------------------

puts "============================================"
puts " MINISOC AES - SYNTHESIS SETUP"
puts "============================================"
puts "Design             : $DESIGN_NAME"
puts "Project root       : $PROJECT_ROOT"
puts "RTL directory      : $RTL_DIR"
puts "Technology library : Configured"
puts "Run type           : Preliminary"
puts "Run directory      : $RUN_DIR"
puts "Work directory     : $WORK_DIR"
puts "Report directory   : $REPORT_DIR"
puts "Output directory   : $OUTPUT_DIR"
puts "============================================"
puts "SETUP COMPLETED"
puts "============================================"

