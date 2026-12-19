# ============================================================
# MiniSoC AES - Formality Setup
# Week 9 - Formal Equivalence Verification
# ============================================================

# ------------------------------------------------------------
# 1. Project configuration
# ------------------------------------------------------------

set FM_TOP_DESIGN minisoc_top

set FM_PROJECT_ROOT [file normalize \
    [file join [file dirname [info script]] .. ..]]

set FM_RUN_DIR [file normalize [pwd]]

set FM_RUNS_ROOT [file normalize \
    [file join $FM_PROJECT_ROOT formal runs]]

set FM_RTL_COMMIT f48a261bced435e63e392c585a5860dc6a33b9ae

if {[file dirname $FM_RUN_DIR] ne $FM_RUNS_ROOT} {
    error "Formality must run inside a dedicated formal/runs directory"
}

# ------------------------------------------------------------
# 2. Utility procedures
# ------------------------------------------------------------

proc fm_require_file {path description} {
    if {![file isfile $path] ||
        ![file readable $path] ||
        [file size $path] == 0} {
        error "$description is missing, unreadable or empty"
    }
}

proc fm_read_file {path} {
    set fd [open $path r]
    set content [read $fd]
    close $fd
    return $content
}

# ------------------------------------------------------------
# 3. Baseline configuration
# ------------------------------------------------------------

if {![info exists ::env(FM_BASELINE_RUN)] ||
    $::env(FM_BASELINE_RUN) eq ""} {
    error "FM_BASELINE_RUN must be explicitly defined"
}

set FM_BASELINE_DIR [file normalize \
    $::env(FM_BASELINE_RUN)]

set FM_SYN_RUNS_ROOT [file normalize \
    [file join $FM_PROJECT_ROOT syn runs]]

if {[file dirname $FM_BASELINE_DIR] ne $FM_SYN_RUNS_ROOT} {
    error "Baseline must be located inside syn/runs"
}

set FM_RUN_INFO [file join \
    $FM_BASELINE_DIR run_info.txt]

set FM_RTL_FILELIST [file join \
    $FM_BASELINE_DIR effective_rtl.f]

set FM_VERSIONED_FILELIST [file join \
    $FM_PROJECT_ROOT syn filelists rtl.f]

set FM_NETLIST [file join \
    $FM_BASELINE_DIR output ${FM_TOP_DESIGN}_mapped.v]

set FM_SVF [file join \
    $FM_BASELINE_DIR output ${FM_TOP_DESIGN}.svf]

# ------------------------------------------------------------
# 4. Validate baseline artifacts
# ------------------------------------------------------------

fm_require_file $FM_RUN_INFO "Synthesis run information"
fm_require_file $FM_RTL_FILELIST "Effective RTL filelist"
fm_require_file $FM_VERSIONED_FILELIST "Versioned RTL filelist"
fm_require_file $FM_NETLIST "Mapped netlist"
fm_require_file $FM_SVF "SVF guidance"

# ------------------------------------------------------------
# 5. Recover the technology library
# ------------------------------------------------------------

set FM_TECH_LIB ""
set FM_TECH_LIB_COUNT 0

foreach line [split [fm_read_file $FM_RUN_INFO] "\n"] {
    if {[regexp {^Technology library: (.+)$} \
            [string trim $line] -> library_path]} {

        set FM_TECH_LIB [string trim $library_path]
        incr FM_TECH_LIB_COUNT
    }
}

if {$FM_TECH_LIB_COUNT != 1 || $FM_TECH_LIB eq ""} {
    error "Expected exactly one technology library in run_info.txt"
}

if {[file pathtype $FM_TECH_LIB] ne "absolute"} {
    set FM_TECH_LIB [file join \
        $FM_PROJECT_ROOT $FM_TECH_LIB]
}

set FM_TECH_LIB [file normalize $FM_TECH_LIB]

fm_require_file $FM_TECH_LIB "Technology library"

# ------------------------------------------------------------
# 6. Read and validate the effective RTL inventory
# ------------------------------------------------------------

set FM_RTL_FILES [list]

foreach line [split [fm_read_file $FM_RTL_FILELIST] "\n"] {

    set src [string trim $line]

    if {$src eq ""} {
        continue
    }

    if {[file pathtype $src] ne "absolute"} {
        set src [file join $FM_PROJECT_ROOT $src]
    }

    set src [file normalize $src]

    fm_require_file $src "RTL source"

    if {[lsearch -exact $FM_RTL_FILES $src] >= 0} {
        error "Duplicate RTL source in effective filelist"
    }

    lappend FM_RTL_FILES $src
}

if {[llength $FM_RTL_FILES] != 20} {
    error "RTL inventory differs from the selected baseline"
}

# ------------------------------------------------------------
# 7. Validate RTL revision
# ------------------------------------------------------------

set FM_PROJECT_PREFIX "${FM_PROJECT_ROOT}/"

foreach src $FM_RTL_FILES {

    if {[string first $FM_PROJECT_PREFIX $src] != 0} {
        error "RTL source is outside the project directory"
    }

    set relative_path [string range $src \
        [string length $FM_PROJECT_PREFIX] end]

    set expected_blob [string trim [exec git \
        -C $FM_PROJECT_ROOT rev-parse --verify \
        "${FM_RTL_COMMIT}:${relative_path}"]]

    set current_blob [string trim [exec git \
        -C $FM_PROJECT_ROOT hash-object \
        --no-filters -- $src]]

    if {$expected_blob ne $current_blob} {
        error "RTL revision mismatch: $relative_path"
    }
}

# ------------------------------------------------------------
# 8. Intentional black-box inventory
# ------------------------------------------------------------

set FM_BLACKBOX_MODULES [list \
    minisoc_pll_mock \
    minisoc_memory]

# Actual black-box creation is performed by read_designs.tcl.

# ------------------------------------------------------------
# 9. Computational resources
# ------------------------------------------------------------

set FM_MAX_CORES 1

if {[info exists ::env(FM_MAX_CORES)]} {
    set FM_MAX_CORES $::env(FM_MAX_CORES)
}

if {[lsearch -exact {1 2 4} $FM_MAX_CORES] < 0} {
    error "FM_MAX_CORES must be 1, 2 or 4"
}

if {![set_host_options -max_cores $FM_MAX_CORES]} {
    error "Failed to configure Formality host options"
}

# ------------------------------------------------------------
# 10. Formality initial verification configuration
# ------------------------------------------------------------

set synopsys_auto_setup true
set hdlin_unresolved_modules error

# SVF loading is performed by read_designs.tcl.
# Black-box elaboration is configured separately.

# ------------------------------------------------------------
# 11. Record current input checksums
# ------------------------------------------------------------

set FM_INPUT_FILES [concat \
    [list \
        $FM_RUN_INFO \
        $FM_RTL_FILELIST \
        $FM_VERSIONED_FILELIST \
        $FM_NETLIST \
        $FM_SVF \
        $FM_TECH_LIB] \
    $FM_RTL_FILES]

set FM_HASHES [exec sha256sum -- {*}$FM_INPUT_FILES]

set FM_HASH_REPORT [file join \
    $FM_RUN_DIR input_hashes.sha256]

set fd [open $FM_HASH_REPORT {WRONLY CREAT EXCL}]
puts $fd $FM_HASHES
close $fd

# ------------------------------------------------------------
# 12. Setup summary
# ------------------------------------------------------------

puts ""
puts "=============================================="
puts "       MINISOC AES - FORMALITY SETUP"
puts "=============================================="
puts "Top design: $FM_TOP_DESIGN"
puts "Baseline: [file tail $FM_BASELINE_DIR]"
puts "RTL revision: $FM_RTL_COMMIT"
puts "RTL sources: [llength $FM_RTL_FILES]"
puts "RTL revision check: PASS"
puts "Mapped netlist: AVAILABLE"
puts "SVF guidance: AVAILABLE"
puts "Technology library: AVAILABLE"
puts "Maximum cores: $FM_MAX_CORES"
puts "Auto setup: $synopsys_auto_setup"
puts "Unresolved modules: $hdlin_unresolved_modules"
puts "Expected black boxes: $FM_BLACKBOX_MODULES"
puts "Input checksums: SAVED"
puts "=============================================="
puts "FORMALITY SETUP: PASS"
puts "=============================================="
