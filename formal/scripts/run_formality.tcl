# ============================================================
# MiniSoC AES - Formality Main Flow
# Week 9 - Formal Equivalence Verification
# ============================================================

# ------------------------------------------------------------
# 1. Main script configuration
# ------------------------------------------------------------

set FM_SCRIPT_DIR [file dirname \
    [file normalize [info script]]]

set FM_FLOW_MODE prepare

if {[info exists ::env(FM_FLOW_MODE)]} {
    set FM_FLOW_MODE $::env(FM_FLOW_MODE)
}

if {$FM_FLOW_MODE ni {prepare match verify}} {
    error "FM_FLOW_MODE must be prepare, match or verify"
}

set FM_FLOW_STATUS IN_PROGRESS
set FM_CURRENT_STAGE INITIALIZATION
set FM_PREPARATION_COMPLETED 0

puts ""
puts "=============================================="
puts "       MINISOC AES - FORMALITY FLOW"
puts "=============================================="
puts "Execution mode: $FM_FLOW_MODE"
puts "=============================================="

# ------------------------------------------------------------
# 2. Validate required scripts
# ------------------------------------------------------------

set FM_SETUP_SCRIPT [file join \
    $FM_SCRIPT_DIR setup.tcl]

set FM_READ_DESIGNS_SCRIPT [file join \
    $FM_SCRIPT_DIR read_designs.tcl]

foreach script [list \
    $FM_SETUP_SCRIPT \
    $FM_READ_DESIGNS_SCRIPT] {

    if {![file isfile $script] ||
        ![file readable $script] ||
        [file size $script] == 0} {

        error "Required Formality script unavailable: $script"
    }
}

# ------------------------------------------------------------
# 3. Execute environment setup
# ------------------------------------------------------------

set FM_CURRENT_STAGE SETUP

puts ""
puts "===== STAGE 1 - ENVIRONMENT SETUP ====="

if {[catch {
    source $FM_SETUP_SCRIPT
} message]} {

    set FM_FLOW_STATUS FAIL

    puts stderr "FORMALITY FLOW: FAIL"
    puts stderr "Failed stage: $FM_CURRENT_STAGE"
    puts stderr "Reason: $message"

    error $message
}

# ------------------------------------------------------------
# 4. Execute design preparation
# ------------------------------------------------------------

set FM_CURRENT_STAGE DESIGN_PREPARATION

puts ""
puts "===== STAGE 2 - DESIGN PREPARATION ====="

if {[catch {
    source $FM_READ_DESIGNS_SCRIPT
} message]} {

    set FM_FLOW_STATUS FAIL

    puts stderr "FORMALITY FLOW: FAIL"
    puts stderr "Failed stage: $FM_CURRENT_STAGE"
    puts stderr "Reason: $message"

    error $message
}

# ------------------------------------------------------------
# 5. Validate interface verification result
# ------------------------------------------------------------

set FM_CURRENT_STAGE INTERFACE_VALIDATION

if {![info exists FM_INTERFACE_FAILURES]} {
    set FM_FLOW_STATUS FAIL
    error "Interface verification result unavailable"
}

if {$FM_INTERFACE_FAILURES != 0} {
    set FM_FLOW_STATUS FAIL
    error "Interface consistency verification failed"
}

set FM_PREPARATION_COMPLETED 1
set FM_FLOW_STATUS PREPARED
set FM_CURRENT_STAGE PREPARATION_COMPLETED

# ------------------------------------------------------------
# 6. Match and verify stages
# ------------------------------------------------------------

# Match is executed in match and verify modes.
# Verify is executed only after successful matching.

# ------------------------------------------------------------
# 7. Generate preparation reports
# ------------------------------------------------------------

set FM_CURRENT_STAGE REPORT_GENERATION

puts ""
puts "===== STAGE 3 - REPORT GENERATION ====="

if {[catch {
    source [file join $FM_SCRIPT_DIR generate_reports.tcl]
} message]} {

    set FM_FLOW_STATUS FAIL

    puts stderr "FORMALITY FLOW: FAIL"
    puts stderr "Failed stage: $FM_CURRENT_STAGE"
    puts stderr "Reason: $message"

    error $message
}

set FM_FLOW_STATUS PREPARED
set FM_CURRENT_STAGE PREPARATION_COMPLETED

# ------------------------------------------------------------
# 8. Execute matching when requested
# ------------------------------------------------------------

set FM_MATCH_STATUS "NOT EXECUTED"
set FM_MATCH_RETURN "NOT AVAILABLE"

if {$FM_FLOW_MODE in {match verify}} {

    if {$FM_FLOW_MODE eq "verify"} {
        set verification_timeout_limit "1:0:0"
        puts "Verification timeout limit: $verification_timeout_limit"
    }

    set FM_CURRENT_STAGE MATCH

    puts ""
    puts "===== STAGE 4 - MATCH EXECUTION ====="

    report_host_options

    set FM_MATCH_LOG [file join         $FM_REPORT_DIR match_execution.rpt]

    if {[file exists $FM_MATCH_LOG]} {
        error "Match execution report already exists"
    }

    if {[catch {
        redirect -tee -file $FM_MATCH_LOG {
            set ::FM_MATCH_RETURN [match]
        }
    } message]} {

        set FM_FLOW_STATUS FAIL
        set FM_MATCH_STATUS ERROR

        puts stderr "FORMALITY FLOW: FAIL"
        puts stderr "Failed stage: $FM_CURRENT_STAGE"
        puts stderr "Reason: $message"

        error $message
    }

    if {![file isfile $FM_MATCH_LOG] ||
        ![file readable $FM_MATCH_LOG]} {

        error "Match execution report unavailable"
    }

    lappend FM_REPORTS_WRITTEN match_execution.rpt

    set FM_MATCH_STATUS EXECUTED

    set FM_CURRENT_STAGE MATCH_REPORTS

    if {[catch {
        fm_generate_match_reports
    } message]} {

        set FM_FLOW_STATUS FAIL

        puts stderr "FORMALITY FLOW: FAIL"
        puts stderr "Failed stage: $FM_CURRENT_STAGE"
        puts stderr "Reason: $message"

        error $message
    }

    set FM_FLOW_STATUS MATCH_REVIEW_REQUIRED
    set FM_CURRENT_STAGE MATCH_COMPLETED
}

# ------------------------------------------------------------
# 9. Execute verification when requested
# ------------------------------------------------------------

set FM_VERIFY_STATUS "NOT EXECUTED"
set FM_VERIFY_RETURN "NOT AVAILABLE"

if {$FM_FLOW_MODE eq "verify"} {

    if {$FM_MATCH_RETURN ne "1"} {
        set FM_FLOW_STATUS MATCH_REVIEW_REQUIRED
        error "Verify blocked: matching did not return success"
    }

    set FM_CURRENT_STAGE VERIFY

    puts ""
    puts "===== STAGE 5 - VERIFY EXECUTION ====="

    report_host_options

    puts "Verification timeout: $verification_timeout_limit"

    set FM_VERIFY_LOG [file join         $FM_REPORT_DIR verify_execution.rpt]

    if {[file exists $FM_VERIFY_LOG]} {
        error "Verification execution report already exists"
    }

    if {[catch {
        redirect -tee -file $FM_VERIFY_LOG {
            set ::FM_VERIFY_RETURN [verify]
        }
    } message]} {

        set FM_FLOW_STATUS FAIL
        set FM_VERIFY_STATUS ERROR

        puts stderr "FORMALITY FLOW: FAIL"
        puts stderr "Failed stage: $FM_CURRENT_STAGE"
        puts stderr "Reason: $message"

        error $message
    }

    if {![file isfile $FM_VERIFY_LOG] ||
        ![file readable $FM_VERIFY_LOG]} {

        error "Verification execution report unavailable"
    }

    lappend FM_REPORTS_WRITTEN verify_execution.rpt

    set FM_VERIFY_STATUS EXECUTED

    set FM_CURRENT_STAGE VERIFY_REPORTS

    if {[catch {
        fm_generate_verify_reports
    } message]} {

        set FM_FLOW_STATUS FAIL

        puts stderr "FORMALITY FLOW: FAIL"
        puts stderr "Failed stage: $FM_CURRENT_STAGE"
        puts stderr "Reason: $message"

        error $message
    }

    set FM_FLOW_STATUS VERIFY_REVIEW_REQUIRED
    set FM_CURRENT_STAGE VERIFY_COMPLETED
}

# ------------------------------------------------------------
# 10. Final flow summary
# ------------------------------------------------------------

puts ""
puts "=============================================="
puts "          FORMALITY FLOW SUMMARY"
puts "=============================================="
puts "Top design: $FM_TOP_DESIGN"
puts "RTL revision: $FM_RTL_COMMIT"
puts "Baseline: [file tail $FM_BASELINE_DIR]"
puts "Execution mode: $FM_FLOW_MODE"
puts "Maximum cores: $FM_MAX_CORES"
puts "Environment setup: PASS"
puts "Design loading: PASS"
puts "Interface verification: PASS"
puts "Black-box inventory: GENERATED"
puts "Black-box summary: $FM_BLACKBOX_SUMMARY_STATUS"
puts "Reports generated: [llength $FM_REPORTS_WRITTEN]"
puts "Setup assumptions: REVIEW REQUIRED"
puts "Match: $FM_MATCH_STATUS"
puts "Match return value: $FM_MATCH_RETURN"
puts "Verify: $FM_VERIFY_STATUS"
puts "Verify return value: $FM_VERIFY_RETURN"
puts "Flow status: $FM_FLOW_STATUS"
puts "=============================================="
if {$FM_FLOW_MODE eq "prepare"} {

    puts "PREPARATION FLOW: PASS"

} elseif {$FM_FLOW_MODE eq "match"} {

    puts "MATCH EXECUTION: $FM_MATCH_STATUS"
    puts "MATCH RESULT: REVIEW REQUIRED"

} else {

    puts "VERIFY EXECUTION: $FM_VERIFY_STATUS"
    puts "EQUIVALENCE RESULT: REVIEW REQUIRED"
}
puts "=============================================="
