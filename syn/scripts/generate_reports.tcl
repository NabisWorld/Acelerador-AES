# ============================================================
# Project: MiniSoC AES - Acelerador AES
# Week 8 - Logic Synthesis
# File: generate_reports.tcl
# Tool: Synopsys Design Compiler
#
# Generates preliminary synthesis reports.
# Must be sourced after technology mapping.
# ============================================================

# ------------------------------------------------------------
# 1. Validate execution environment
# ------------------------------------------------------------

foreach required_var {
    DESIGN_NAME
    REPORT_DIR
    OUTPUT_DIR
    RUN_DIR
    PLL_DIV
    BLACKBOX_MODULES
    MAX_CORES
} {
    if {![info exists $required_var]} {
        error "Missing synthesis variable: $required_var"
    }
}

if {![file isdirectory $REPORT_DIR]} {
    error "Report directory not found."
}

if {[sizeof_collection \
    [get_designs -quiet $DESIGN_NAME]] != 1} {

    error "Expected design is not available."
}

current_design $DESIGN_NAME

puts "============================================"
puts " MINISOC AES - REPORT GENERATION"
puts "============================================"

# ------------------------------------------------------------
# 2. Report generation helper
# ------------------------------------------------------------

proc generate_report {filename command} {

    upvar 1 REPORT_DIR report_dir

    set report_file [file join $report_dir $filename]

    puts "Generating: $filename"

    if {[catch {
        redirect -file $report_file $command
    } message]} {

        puts "WARNING: Report generation failed: $filename"
        puts "Reason: $message"

        return 0
    }

    if {![file exists $report_file] ||
        [file size $report_file] == 0} {

        puts "WARNING: Empty or missing report: $filename"

        return 0
    }

    puts "Report generated: $filename"

    return 1
}

set REPORT_OK 0
set REPORT_FAIL 0
set FAILED_REPORTS [list]

# ------------------------------------------------------------
# 3. Main report definitions
# ------------------------------------------------------------

set REPORTS [list \
    [list design.rpt {
        report_design
    }] \
    [list units.rpt {
        report_units
    }] \
    [list area.rpt {
        report_area
    }] \
    [list area_hierarchy.rpt {
        report_area -hierarchy
    }] \
    [list references.rpt {
        report_reference -hierarchy
    }] \
    [list resources.rpt {
        report_resources -hierarchy
    }] \
    [list quality_of_results.rpt {
        report_qor
    }] \
    [list clocks.rpt {
        report_clock
    }] \
    [list constraints.rpt {
        report_constraint -all_violators
    }] \
    [list timing_setup.rpt {
        report_timing \
            -delay_type max \
            -max_paths 20 \
            -nworst 1
    }] \
    [list timing_hold.rpt {
        report_timing \
            -delay_type min \
            -max_paths 20 \
            -nworst 1
    }] \
    [list timing_check.rpt {
        check_timing
    }] \
    [list design_check.rpt {
        check_design
    }] \
    [list power.rpt {
        report_power
    }] \
    [list power_hierarchy.rpt {
        report_power -hierarchy
    }] \
]

# ------------------------------------------------------------
# 4. Generate main reports
# ------------------------------------------------------------

foreach report $REPORTS {

    lassign $report filename command

    if {[generate_report $filename $command]} {

        incr REPORT_OK

    } else {

        incr REPORT_FAIL
        lappend FAILED_REPORTS $filename
    }
}

# ------------------------------------------------------------
# 5. Timing reports by path group
# ------------------------------------------------------------

puts "============================================"
puts " TIMING REPORTS BY PATH GROUP"
puts "============================================"

foreach clock_name {
    clk
    sys_clk
    spi_sclk
    mem_clk
} {

    set clock_obj [get_clocks -quiet $clock_name]
    set path_group [get_path_groups -quiet $clock_name]

    if {[sizeof_collection $clock_obj] != 1} {

        puts "WARNING: Clock not found: $clock_name"

        continue
    }

    if {[sizeof_collection $path_group] != 1} {

        puts "WARNING: Path group not found: $clock_name"

        continue
    }

    foreach delay_type {max min} {

        if {$delay_type eq "max"} {
            set analysis_type setup
        } else {
            set analysis_type hold
        }

        set filename \
            "timing_${clock_name}_${analysis_type}.rpt"

        set command [list \
            report_timing \
            -group $clock_name \
            -delay_type $delay_type \
            -max_paths 10 \
            -nworst 1]

        if {[generate_report $filename $command]} {

            incr REPORT_OK

        } else {

            incr REPORT_FAIL
            lappend FAILED_REPORTS $filename
        }
    }
}


# ------------------------------------------------------------
# 6. Black-box inventory
# ------------------------------------------------------------

set BB_REPORT [file join \
    $REPORT_DIR intentional_blackboxes.rpt]

set BB_FILE [open $BB_REPORT w]

puts $BB_FILE "INTENTIONAL BLACK-BOX INVENTORY"
puts $BB_FILE "===================================="

puts $BB_FILE "Method: Native DC elaboration"

puts $BB_FILE \
    "Configuration: hdlin_elaborate_black_box"

puts $BB_FILE \
    "Expected modules: $BLACKBOX_MODULES"

# Identify all recognized black-box objects.

set all_blackboxes [get_cells -hierarchical \
    -quiet -filter {is_black_box == true}]

set total_blackboxes \
    [sizeof_collection $all_blackboxes]

set intentional_count 0
set constant_count 0
set unexpected_count 0

set BB_OK 1

puts $BB_FILE ""
puts $BB_FILE "BLACK-BOX OBJECT CLASSIFICATION"
puts $BB_FILE "------------------------------------"

foreach_in_collection instance $all_blackboxes {

    set actual_ref [get_attribute \
        $instance ref_name]

    set instance_name [get_object_name $instance]

    if {$actual_ref in $BLACKBOX_MODULES} {

        incr intentional_count

    } elseif {$actual_ref in {**logic_0** **logic_1**}} {

        incr constant_count

        puts $BB_FILE \
            "Internal constant: $actual_ref"

        puts $BB_FILE \
            "Constant instance: $instance_name"

    } else {

        incr unexpected_count

        puts $BB_FILE \
            "WARNING: Unexpected black box: $actual_ref"

        puts $BB_FILE \
            "Unexpected instance: $instance_name"

        set BB_OK 0
    }
}

puts $BB_FILE ""
puts $BB_FILE "Total detected objects: $total_blackboxes"

puts $BB_FILE \
    "Intentional black boxes: $intentional_count"

puts $BB_FILE \
    "Expected intentional black boxes: [llength $BLACKBOX_MODULES]"

puts $BB_FILE \
    "Internal constant objects: $constant_count"

puts $BB_FILE \
    "Unexpected black boxes: $unexpected_count"

if {$intentional_count != [llength $BLACKBOX_MODULES]} {

    puts $BB_FILE \
        "WARNING: Unexpected intentional black-box count"

    set BB_OK 0
}

foreach ref_name $BLACKBOX_MODULES {

    set instances [get_cells -hierarchical \
        -quiet -filter "ref_name == $ref_name"]

    set instance_count \
        [sizeof_collection $instances]

    puts $BB_FILE ""
    puts $BB_FILE "------------------------------------"
    puts $BB_FILE "Reference: $ref_name"
    puts $BB_FILE "Instances: $instance_count"

    if {$instance_count != 1} {

        puts $BB_FILE \
            "WARNING: Unexpected instance count"

        set BB_OK 0
    }

    foreach_in_collection instance $instances {

        set instance_name \
            [get_object_name $instance]

        set bb_status \
            [get_attribute $instance is_black_box]

        set logical_bb \
            [get_attribute $instance is_logical_black_box]

        set physical_bb \
            [get_attribute $instance is_physical_black_box]

        set dt_status \
            [get_attribute $instance dont_touch]

        puts $BB_FILE ""
        puts $BB_FILE "Instance: $instance_name"
        puts $BB_FILE "is_black_box: $bb_status"
        puts $BB_FILE "is_logical_black_box: $logical_bb"
        puts $BB_FILE "is_physical_black_box: $physical_bb"
        puts $BB_FILE "dont_touch: $dt_status"

        if {![string is true -strict $bb_status] ||
            ![string is true -strict $dt_status]} {

            puts $BB_FILE \
                "WARNING: Invalid black-box configuration"

            set BB_OK 0
        }
    }

    puts $BB_FILE ""
    puts $BB_FILE "Internal timing: Not characterized"
    puts $BB_FILE "Physical area: Not characterized"
    puts $BB_FILE "Internal power: Not characterized"
}

puts $BB_FILE ""
puts $BB_FILE "===================================="

if {$BB_OK} {

    puts $BB_FILE "BLACK-BOX VERIFICATION: PASS"

    incr REPORT_OK

} else {

    puts $BB_FILE "BLACK-BOX VERIFICATION: FAIL"

    incr REPORT_FAIL

    lappend FAILED_REPORTS \
        intentional_blackboxes.rpt
}

close $BB_FILE


# ------------------------------------------------------------
# 7. Sequential element inventory
# ------------------------------------------------------------

set SEQ_REPORT [file join \
    $REPORT_DIR sequential_elements.rpt]

set SEQ_FILE [open $SEQ_REPORT w]

puts $SEQ_FILE "SEQUENTIAL ELEMENT INVENTORY"
puts $SEQ_FILE "===================================="

if {[catch {

    set registers [all_registers -cells]

    puts $SEQ_FILE \
        "Total register cells: [sizeof_collection $registers]"

    set latches [all_registers -level_sensitive -cells]

    puts $SEQ_FILE \
        "Level-sensitive cells: [sizeof_collection $latches]"

    puts $SEQ_FILE ""
    puts $SEQ_FILE "Level-sensitive cell instances:"

    foreach_in_collection latch $latches {

        puts $SEQ_FILE [get_object_name $latch]
    }

} message]} {

    puts $SEQ_FILE \
        "WARNING: Sequential inventory incomplete."

    puts $SEQ_FILE $message

    puts "WARNING: Review sequential element inventory."
}

close $SEQ_FILE

# ------------------------------------------------------------
# 8. Preliminary synthesis summary
# ------------------------------------------------------------

set SUMMARY_FILE [open \
    [file join $REPORT_DIR synthesis_summary.txt] w]

puts $SUMMARY_FILE "===================================="
puts $SUMMARY_FILE " MINISOC AES - PRELIMINARY SYNTHESIS"
puts $SUMMARY_FILE "===================================="

puts $SUMMARY_FILE "Maximum cores: $MAX_CORES"

puts $SUMMARY_FILE \
    "Black-box method: Native DC elaboration"

puts $SUMMARY_FILE \
    "Black-box modules: $BLACKBOX_MODULES"

puts $SUMMARY_FILE \
    "Original RTL sources used without stub substitution"

puts $SUMMARY_FILE "Run directory: $RUN_DIR"
puts $SUMMARY_FILE "Reports: $REPORT_DIR"
puts $SUMMARY_FILE "Outputs: $OUTPUT_DIR"

puts $SUMMARY_FILE ""
puts $SUMMARY_FILE "Reports generated: $REPORT_OK"
puts $SUMMARY_FILE "Report failures: $REPORT_FAIL"

if {$REPORT_FAIL > 0} {

    puts $SUMMARY_FILE ""
    puts $SUMMARY_FILE "Failed reports:"

    foreach filename $FAILED_REPORTS {

        puts $SUMMARY_FILE "  $filename"
    }
}

puts $SUMMARY_FILE ""
puts $SUMMARY_FILE "KNOWN LIMITATIONS"
puts $SUMMARY_FILE "------------------------------------"

puts $SUMMARY_FILE "Preliminary RTL synthesis."

puts $SUMMARY_FILE \
    "PLL and shared memory intentionally abstracted."

puts $SUMMARY_FILE \
    "Physical macro area and power are not characterized."

puts $SUMMARY_FILE \
    "Macro interface timing requires further modeling."

puts $SUMMARY_FILE \
    "External I/O timing budgets remain pending."

puts $SUMMARY_FILE \
    "CDC timing exceptions require further review."

puts $SUMMARY_FILE \
    "Power estimates depend on switching activity assumptions."

puts $SUMMARY_FILE \
    "Week 7 CDC and lint issues remain under review."

puts $SUMMARY_FILE \
    "Single available technology corner."

puts $SUMMARY_FILE \
    "Timing closure has not been established."

puts $SUMMARY_FILE ""
puts $SUMMARY_FILE "===================================="

close $SUMMARY_FILE

# ------------------------------------------------------------
# 9. Final report generation status
# ------------------------------------------------------------

puts "============================================"
puts " REPORT GENERATION FINISHED"
puts "============================================"
puts "Reports generated: $REPORT_OK"
puts "Report failures: $REPORT_FAIL"
puts "Report directory: $REPORT_DIR"

if {$REPORT_FAIL > 0} {

    puts "WARNING: Some reports require investigation."

    foreach filename $FAILED_REPORTS {

        puts "Failed report: $filename"
    }

    error "Report generation incomplete."
}

puts "============================================"

