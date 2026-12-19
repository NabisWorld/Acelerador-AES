# ============================================================
# MiniSoC AES - Formality Report Generation
# Week 9 - Formal Equivalence Verification
# ============================================================

# ------------------------------------------------------------
# 1. Validate preparation state
# ------------------------------------------------------------

if {![info exists FM_PREPARATION_COMPLETED] ||
    !$FM_PREPARATION_COMPLETED} {
    error "Design preparation must be completed before reports"
}

set FM_REPORT_DIR [file join $FM_RUN_DIR reports]

file mkdir $FM_REPORT_DIR

set FM_REPORTS_WRITTEN [list]
set FM_BLACKBOX_SUMMARY_STATUS PENDING

# ------------------------------------------------------------
# 2. Report generation utility
# ------------------------------------------------------------

proc fm_write_report {filename command} {

    global FM_REPORT_DIR
    global FM_REPORTS_WRITTEN

    set path [file join $FM_REPORT_DIR $filename]

    if {[file exists $path]} {
        error "Report already exists: $filename"
    }

    if {[catch {
        redirect -file $path $command
    } message]} {
        error "Report generation failed: $filename: $message"
    }

    if {![file isfile $path] || ![file readable $path]} {
        error "Report unavailable: $filename"
    }

    lappend FM_REPORTS_WRITTEN $filename

    puts "Report saved: $filename"

    if {[file size $path] == 0} {
        puts "Information: report is empty"
    }

    return $path
}

# ------------------------------------------------------------
# 3. Interface verification report
# ------------------------------------------------------------

proc fm_report_interfaces {} {

    global FM_TOP_DESIGN
    global FM_BLACKBOX_MODULES

    set failures 0

    foreach module_name [concat \
            [list $FM_TOP_DESIGN] \
            $FM_BLACKBOX_MODULES] {

        if {![fm_compare_interface $module_name]} {
            incr failures
        }
    }

    puts ""
    puts "Interface failures: $failures"

    if {$failures != 0} {
        puts "INTERFACE CONSISTENCY: FAIL"
        error "Interface report contains mismatches"
    }

    puts "INTERFACE CONSISTENCY: PASS"
}

# ------------------------------------------------------------
# 4. Validate project black-box summary
# ------------------------------------------------------------

proc fm_validate_blackbox_summary {path} {

    global FM_BLACKBOX_MODULES

    set observed [dict create]
    set header_found 0
    set table_started 0

    set report_lines [split [fm_read_file $path] "\n"]

    while {[llength $report_lines] > 0 &&
           [string trim [lindex $report_lines end]] eq ""} {

        set report_lines [lrange $report_lines 0 end-1]
    }

    # Remove the standalone command success status, when present.
    if {[llength $report_lines] > 0 &&
        [string trim [lindex $report_lines end]] eq "1"} {

        set report_lines [lrange $report_lines 0 end-1]
    }

    foreach line $report_lines {

        set line [string trim $line]

        if {[regexp {^Design Name.*Mismatch} $line]} {
            set header_found 1
            continue
        }

        if {$header_found &&
            [regexp {^-+$} $line]} {

            set table_started 1
            continue
        }

        if {!$table_started || $line eq ""} {
            continue
        }

        if {![regexp \
            {^(\S+)\s+(\S+)\s+(\S+)\s+(\S+)\s+(\S+)\s+([YN])$} \
            $line -> name ref_type ref_count \
            impl_type impl_count mismatch]} {

            error "Unrecognized black-box summary row: $line"
        }

        if {[dict exists $observed $name]} {
            error "Duplicate black-box summary row: $name"
        }

        dict set observed $name \
            [list $ref_type $ref_count \
                  $impl_type $impl_count $mismatch]
    }

    if {!$header_found || !$table_started} {
        error "Black-box summary table not found"
    }

    if {[lsort [dict keys $observed]] ne
        [lsort $FM_BLACKBOX_MODULES]} {

        error "Unexpected project black-box inventory"
    }

    foreach module_name $FM_BLACKBOX_MODULES {

        set entry [dict get $observed $module_name]

        if {$entry ne {i 1 i 1 N}} {
            error "Black-box inconsistency: $module_name: $entry"
        }

        puts "Black-box summary PASS: $module_name"
    }

    return 1
}

# ------------------------------------------------------------
# 5. Generate preparation reports
# ------------------------------------------------------------

puts ""
puts "===== GENERATING FORMALITY REPORTS ====="

fm_write_report setup_status.rpt {
    report_setup_status -all
}

fm_write_report reference_hierarchy.rpt {
    report_design_hierarchy -r
}

fm_write_report implementation_hierarchy.rpt {
    report_design_hierarchy -i
}

fm_write_report reference_blackboxes.rpt {
    report_black_boxes -r -all
}

fm_write_report implementation_blackboxes.rpt {
    report_black_boxes -i -all
}

fm_write_report reference_unresolved.rpt {
    report_black_boxes -r -unresolved
}

fm_write_report implementation_unresolved.rpt {
    report_black_boxes -i -unresolved
}

set FM_BLACKBOX_SUMMARY_REPORT \
    [fm_write_report blackbox_summary.rpt {
        report_black_boxes -summary
    }]

fm_write_report interfaces.rpt {
    fm_report_interfaces
}

fm_write_report guidance_summary.rpt {
    report_guidance -summary
}

fm_write_report constants.rpt {
    report_constants
}

fm_write_report cutpoints.rpt {
    report_cutpoints
}

fm_write_report dont_verify_points.rpt {
    report_dont_verify_points
}

fm_write_report dont_match_points.rpt {
    report_dont_match_points
}

# ------------------------------------------------------------
# 6. Automatic black-box summary verification
# ------------------------------------------------------------

puts ""
puts "===== BLACK-BOX SUMMARY VERIFICATION ====="

fm_validate_blackbox_summary \
    $FM_BLACKBOX_SUMMARY_REPORT

set FM_BLACKBOX_SUMMARY_STATUS PASS

# ------------------------------------------------------------
# 7. Report generation summary
# ------------------------------------------------------------

puts ""
puts "=============================================="
puts "       REPORT GENERATION SUMMARY"
puts "=============================================="
puts "Reports generated: [llength $FM_REPORTS_WRITTEN]"
puts "Black-box summary: $FM_BLACKBOX_SUMMARY_STATUS"
puts "Report directory: $FM_REPORT_DIR"
puts "Setup assumptions: REVIEW REQUIRED"
puts "=============================================="
puts "REPORT GENERATION: PASS"
puts "=============================================="

# ------------------------------------------------------------
# 8. Generate reports after matching
# ------------------------------------------------------------

proc fm_generate_match_reports {} {

    puts ""
    puts "===== GENERATING MATCH REPORTS ====="

    fm_write_report matched_points.rpt {
        report_matched_points
    }

    fm_write_report unmatched_points.rpt {
        report_unmatched_points
    }

    fm_write_report unmatched_reference_points.rpt {
        report_unmatched_points -reference
    }

    fm_write_report unmatched_implementation_points.rpt {
        report_unmatched_points -implementation
    }

    fm_write_report not_compared_points.rpt {
        report_not_compared_points
    }

    fm_write_report postmatch_guidance.rpt {
        report_guidance -summary
    }

    fm_write_report postmatch_constants.rpt {
        report_constants
    }

    fm_write_report postmatch_cutpoints.rpt {
        report_cutpoints
    }

    fm_write_report postmatch_dont_verify_points.rpt {
        report_dont_verify_points
    }

    fm_write_report postmatch_dont_match_points.rpt {
        report_dont_match_points
    }

    fm_write_report postmatch_setup_commands.rpt {
        report_setup_status -commands
    }

    fm_write_report postmatch_blackbox_summary.rpt {
        report_black_boxes -summary
    }

    puts "MATCH REPORT GENERATION: PASS"
}

# ------------------------------------------------------------
# 9. Generate reports after verification
# ------------------------------------------------------------

proc fm_generate_verify_reports {} {

    puts ""
    puts "===== GENERATING VERIFICATION REPORTS ====="

    foreach {filename command} {

        verification_status.rpt {
            report_status
        }

        passing_points.rpt {
            report_passing_points
        }

        failing_points.rpt {
            report_failing_points
        }

        aborted_points.rpt {
            report_aborted_points
        }

        unverified_points.rpt {
            report_unverified_points
        }

        postverify_not_compared_points.rpt {
            report_not_compared_points
        }

        postverify_unmatched_points.rpt {
            report_unmatched_points
        }

        postverify_guidance.rpt {
            report_guidance -summary
        }

        postverify_blackbox_summary.rpt {
            report_black_boxes -summary
        }

        postverify_constants.rpt {
            report_constants
        }

        postverify_cutpoints.rpt {
            report_cutpoints
        }

        postverify_dont_verify_points.rpt {
            report_dont_verify_points
        }

        postverify_dont_match_points.rpt {
            report_dont_match_points
        }

        postverify_setup_commands.rpt {
            report_setup_status -commands
        }

        postverify_unread_endpoints.rpt {
            report_unread_endpoints -all
        }

        postverify_undriven_reference.rpt {
            report_undriven_nets -reference
        }

        postverify_undriven_implementation.rpt {
            report_undriven_nets -implementation
        }

    } {
        fm_write_report $filename $command
    }

    puts "VERIFY REPORT GENERATION: PASS"
}
