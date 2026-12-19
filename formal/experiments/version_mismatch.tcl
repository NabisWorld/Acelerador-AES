# ============================================================
# MiniSoC AES - Intentional Non-Equivalence Experiment
# Week 9 - VERSION Register Mutation
# ============================================================

# ------------------------------------------------------------
# 1. Load and validate the original baseline
# ------------------------------------------------------------

set FM_SCRIPT_DIR [file normalize \
    [file join [file dirname [info script]] .. scripts]]

source [file join $FM_SCRIPT_DIR setup.tcl]

if {![string match "experiment_version_*" \
        [file tail $FM_RUN_DIR]]} {

    error "Experiment requires an isolated experiment directory"
}

if {![info exists ::env(FM_APPROVED_RUN)]} {
    error "FM_APPROVED_RUN must be defined"
}

set FM_APPROVED_RUN [file normalize \
    $::env(FM_APPROVED_RUN)]

if {[file dirname $FM_APPROVED_RUN] ne $FM_RUNS_ROOT} {
    error "Invalid approved verification directory"
}

set FM_APPROVED_HASHES [file join \
    $FM_APPROVED_RUN input_hashes.sha256]

set FM_APPROVED_REPORT [file join \
    $FM_APPROVED_RUN reports verify_execution.rpt]

fm_require_file $FM_APPROVED_HASHES "Approved baseline checksums"
fm_require_file $FM_APPROVED_REPORT "Approved verification report"

if {![regexp -line \
        {^[ \t]*Verification SUCCEEDED} \
        [fm_read_file $FM_APPROVED_REPORT]]} {

    error "Approved baseline verification was not successful"
}

if {[fm_read_file $FM_HASH_REPORT] ne
    [fm_read_file $FM_APPROVED_HASHES]} {

    error "Current baseline inputs differ from approved inputs"
}

puts "Approved baseline integrity: PASS"

# ------------------------------------------------------------
# 2. Create a single-bit RTL mutation
# ------------------------------------------------------------

set FM_ORIGINAL_SPI [file normalize \
    [file join $FM_PROJECT_ROOT rtl minisoc_spi \
        minisoc_spi.sv]]

set FM_MUTATED_SPI [file join \
    $FM_RUN_DIR minisoc_spi.sv]

set old_declaration {
localparam logic [31:0] VERSION_VALUE = 32'h0001_0000;
}

set new_declaration {
localparam logic [31:0] VERSION_VALUE = 32'h0001_0001;
}

set old_declaration [string trim $old_declaration]
set new_declaration [string trim $new_declaration]

set fd [open $FM_ORIGINAL_SPI rb]
set original_content [read $fd]
close $fd

set position [string first \
    $old_declaration $original_content]

if {$position < 0} {
    error "Original VERSION declaration not found"
}

if {[string first $old_declaration \
        $original_content \
        [expr {$position + [string length $old_declaration]}]] >= 0} {

    error "VERSION declaration is not unique"
}

set mutated_content [string replace \
    $original_content \
    $position \
    [expr {$position + [string length $old_declaration] - 1}] \
    $new_declaration]

if {[string length $original_content] !=
    [string length $mutated_content]} {

    error "Unexpected mutation size"
}

set fd [open $FM_MUTATED_SPI {WRONLY CREAT EXCL}]
fconfigure $fd -translation binary -encoding binary
puts -nonewline $fd $mutated_content
close $fd

puts "Original RTL: PRESERVED"
puts "Mutation: VERSION_VALUE bit 0"
puts "Original value: 0x00010000"
puts "Mutated value: 0x00010001"
puts "Experimental RTL copy: CREATED"

# ------------------------------------------------------------
# 3. Replace only the SPI source in the experimental inventory
# ------------------------------------------------------------

set rtl_index [lsearch -exact \
    $FM_RTL_FILES $FM_ORIGINAL_SPI]

if {$rtl_index < 0} {
    error "Original SPI source not found in RTL inventory"
}

set FM_RTL_FILES [lreplace \
    $FM_RTL_FILES $rtl_index $rtl_index $FM_MUTATED_SPI]

set input_index [lsearch -exact \
    $FM_INPUT_FILES $FM_ORIGINAL_SPI]

if {$input_index < 0} {
    error "Original SPI source not found in input inventory"
}

set FM_EXPERIMENT_INPUT_FILES [lreplace \
    $FM_INPUT_FILES $input_index $input_index $FM_MUTATED_SPI]

set fd [open [file join \
    $FM_RUN_DIR effective_experiment_rtl.f] {WRONLY CREAT EXCL}]

puts $fd [join $FM_RTL_FILES "\n"]
close $fd

set fd [open [file join \
    $FM_RUN_DIR experiment_input_hashes.sha256] {WRONLY CREAT EXCL}]

puts $fd [exec sha256sum -- {*}$FM_EXPERIMENT_INPUT_FILES]
close $fd

set fd [open [file join \
    $FM_RUN_DIR mutation_info.txt] {WRONLY CREAT EXCL}]

puts $fd "Experiment: VERSION register mismatch"
puts $fd "Mutated module: minisoc_spi"
puts $fd "Original value: 0x00010000"
puts $fd "Experimental value: 0x00010001"
puts $fd "Mutation: VERSION_VALUE bit 0"
puts $fd "Original RTL source: $FM_ORIGINAL_SPI"
puts $fd "Experimental RTL source: $FM_MUTATED_SPI"
puts $fd "Implementation netlist: ORIGINAL"
puts $fd "SVF guidance: ORIGINAL"

close $fd

# ------------------------------------------------------------
# 4. Prepare experimental designs and reports
# ------------------------------------------------------------

source [file join $FM_SCRIPT_DIR read_designs.tcl]

set FM_PREPARATION_COMPLETED 1

source [file join $FM_SCRIPT_DIR generate_reports.tcl]

# ------------------------------------------------------------
# 5. Execute matching
# ------------------------------------------------------------

set verification_timeout_limit "1:0:0"

puts ""
puts "===== EXPERIMENT MATCH ====="

report_host_options

set FM_MATCH_LOG [file join \
    $FM_REPORT_DIR match_execution.rpt]

redirect -tee -file $FM_MATCH_LOG {
    set ::FM_MATCH_RETURN [match]
}

lappend FM_REPORTS_WRITTEN match_execution.rpt

fm_generate_match_reports

if {$FM_MATCH_RETURN ne "1"} {
    error "Experiment matching requires investigation"
}

# ------------------------------------------------------------
# 6. Execute experimental equivalence verification
# ------------------------------------------------------------

puts ""
puts "===== EXPERIMENT VERIFY ====="

set FM_VERIFY_LOG [file join \
    $FM_REPORT_DIR verify_execution.rpt]

redirect -tee -file $FM_VERIFY_LOG {
    set ::FM_VERIFY_RETURN [verify]
}

lappend FM_REPORTS_WRITTEN verify_execution.rpt

fm_generate_verify_reports

# ------------------------------------------------------------
# 7. Recheck preservation of original inputs
# ------------------------------------------------------------

exec sha256sum -c --quiet $FM_APPROVED_HASHES

puts "Original baseline integrity after experiment: PASS"

# ------------------------------------------------------------
# 8. Experiment summary
# ------------------------------------------------------------

puts ""
puts "=============================================="
puts "        NON-EQUIVALENCE EXPERIMENT"
puts "=============================================="
puts "Mutation: VERSION_VALUE bit 0"
puts "Original value: 0x00010000"
puts "Experimental value: 0x00010001"
puts "Original baseline: PRESERVED"
puts "Match return value: $FM_MATCH_RETURN"
puts "Verify return value: $FM_VERIFY_RETURN"
puts "Reports generated: [llength $FM_REPORTS_WRITTEN]"
puts "Expected verification result: FAILED"
puts "Experiment result: REVIEW REQUIRED"
puts "=============================================="
