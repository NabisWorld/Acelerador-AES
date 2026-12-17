# ============================================================
# Project: MiniSoC AES - Acelerador AES
# Week 8 - Logic Synthesis
# File: run_synthesis.tcl
# Tool: Synopsys Design Compiler X-2025.06-SP2
# Reference revision: f48a261
#
# Native black-box elaboration methodology.
#
# Execution modes:
#   elaborate - RTL elaboration and preliminary checks
#   compile   - Technology mapping and report generation
# ============================================================

set MAIN_SCRIPT_DIR [file dirname \
    [file normalize [info script]]]

# ------------------------------------------------------------
# 1. Black-box verification procedure
# ------------------------------------------------------------

proc verify_blackboxes {expected_modules protect} {

    set blackboxes [get_cells -hierarchical \
        -quiet -filter {is_black_box == true}]

    set intentional_count 0
    set constant_count 0
    set generic_count 0
    set unexpected_refs [list]

    # --------------------------------------------------------
    # Classify detected black-box objects.
    # --------------------------------------------------------

    foreach_in_collection cell $blackboxes {

        set ref_name [get_attribute $cell ref_name]

        # Expected intentional black boxes.

        if {$ref_name in $expected_modules} {

            incr intentional_count
            continue
        }

# Internal DC constant references are classified
# separately from unmapped generic operators.

if {$ref_name in {**logic_0** **logic_1**}} {

    incr constant_count

    if {!$protect} {
        puts "Internal constant reference: $ref_name"
        puts "Instance: [get_object_name $cell]"
    }

    continue
}

# Generic operators are allowed only before mapping.

if {$protect && [regexp \
    {^\*(SELECT_OP|ADD_UNS_OP|SUB_UNS_OP|MULT_UNS_OP|EQ_UNS_OP|NE_UNS_OP|LT_UNS_OP|LEQ_UNS_OP)_[0-9._]+$} \
    $ref_name]} {

    incr generic_count
    continue
}

        # Unexpected references require investigation.

        lappend unexpected_refs $ref_name
    }

    set unexpected_refs [lsort -unique $unexpected_refs]

    # --------------------------------------------------------
    # Classification summary.
    # --------------------------------------------------------

    puts "============================================"
    puts " BLACK-BOX CLASSIFICATION"
    puts "============================================"

    puts "Total black-box objects: [sizeof_collection $blackboxes]"

    puts "Intentional black boxes: $intentional_count"

    puts "Internal constant objects: $constant_count"

    puts "Allowed generic operators: $generic_count"

    puts "Unexpected references: [llength $unexpected_refs]"

    if {[llength $unexpected_refs] > 0} {

        foreach ref_name $unexpected_refs {

            puts "Unexpected reference: $ref_name"
        }

        error "Unexpected black-box references detected."
    }

    if {$intentional_count != [llength $expected_modules]} {

        error "Unexpected intentional black-box count."
    }

    # --------------------------------------------------------
    # Verify each intentional black box.
    # --------------------------------------------------------

    foreach ref_name $expected_modules {

        set instances [get_cells -hierarchical \
            -quiet -filter "ref_name == $ref_name"]

        if {[sizeof_collection $instances] != 1} {

            error "Expected one instance of $ref_name."
        }

        set bb_status [get_attribute \
            $instances is_black_box]

        if {![string is true -strict $bb_status]} {

            error "Module is not a recognized black box: $ref_name"
        }

        puts "Black-box reference: $ref_name"

        puts "Instance: [get_object_name $instances]"

        puts "is_black_box: $bb_status"

        # Apply protection before compilation.

        if {$protect} {

            set_dont_touch $instances true

            set ref_design \
                [get_designs -quiet $ref_name]

            if {[sizeof_collection $ref_design] == 1} {

                set_dont_touch $ref_design true
            }
        }

        set dt_status [get_attribute \
            $instances dont_touch]

        puts "dont_touch: $dt_status"

        if {![string is true -strict $dt_status]} {

            error "Black box is not protected: $ref_name"
        }
    }

    puts "============================================"
    puts "Black-box verification: PASS"
    puts "============================================"
}

# ------------------------------------------------------------
# 2. Main synthesis procedure
# ------------------------------------------------------------

proc run_synthesis {MAIN_SCRIPT_DIR} {

    # --------------------------------------------------------
    # 3. Execution mode
    # --------------------------------------------------------

    set SYN_MODE elaborate

    if {[info exists ::env(SYN_MODE)]} {

        set SYN_MODE $::env(SYN_MODE)
    }

    if {$SYN_MODE ni {elaborate compile}} {

        error "Invalid SYN_MODE. Use elaborate or compile."
    }

    # Compilation requires explicit precheck approval.

    if {$SYN_MODE eq "compile"} {

        if {![info exists ::env(SYN_PRECHECK_APPROVED)] ||
            $::env(SYN_PRECHECK_APPROVED) ne "1"} {

            error "Review elaboration results before compilation."
        }
    }

    # --------------------------------------------------------
    # 4. PLL divider configuration
    # --------------------------------------------------------

    set PLL_DIV 1

    if {[info exists ::env(PLL_DIV)]} {

        set PLL_DIV $::env(PLL_DIV)
    }

    if {$PLL_DIV ni {1 2 4 8}} {

        error "Invalid PLL_DIV. Use 1, 2, 4 or 8."
    }

    # --------------------------------------------------------
    # 5. Load project setup
    # --------------------------------------------------------

    source [file join $MAIN_SCRIPT_DIR setup.tcl]

    puts "Execution mode: $SYN_MODE"

    puts "PLL divisor: /$PLL_DIV"

    # Validate native black-box configuration.

    set configured_blackboxes \
        [get_app_var hdlin_elaborate_black_box]

    if {[lsort $configured_blackboxes] ne \
        [lsort $BLACKBOX_MODULES]} {

        error "Unexpected native black-box configuration."
    }

    # --------------------------------------------------------
    # 6. Define work library
    # --------------------------------------------------------

    define_design_lib WORK -path $WORK_DIR

    # --------------------------------------------------------
    # 7. Identify input files
    # --------------------------------------------------------

    set RTL_FILELIST [file join \
        $FILELIST_DIR rtl.f]

    set SDC_FILE [file join \
        $CONSTRAINT_DIR minisoc_top.sdc]

    foreach required_file [list \
        $RTL_FILELIST \
        $SDC_FILE] {

        if {![file readable $required_file]} {

            error "Required file not found: $required_file"
        }
    }

    # --------------------------------------------------------
    # 8. Read original RTL filelist
    # --------------------------------------------------------

    set RTL_FILES [list]

    set FILE_HANDLE [open $RTL_FILELIST r]

    while {[gets $FILE_HANDLE line] >= 0} {

        set line [string trim $line]

        # Ignore comments and empty lines.

        if {$line eq "" || [string match "#*" $line]} {

            continue
        }

        # Accept only SystemVerilog files from rtl/.

        if {![string match "rtl/*.sv" $line]} {

            close $FILE_HANDLE

            error "Unexpected RTL filelist entry: $line"
        }

        set SOURCE_FILE [file normalize \
            [file join $PROJECT_ROOT $line]]

        # Prevent unintended source locations.

        if {![string match "${RTL_DIR}/*" $SOURCE_FILE]} {

            close $FILE_HANDLE

            error "Source outside RTL directory."
        }

        # Verify source availability.

        if {![file isfile $SOURCE_FILE] ||
            ![file readable $SOURCE_FILE]} {

            close $FILE_HANDLE

            error "RTL source not found: $SOURCE_FILE"
        }

        # Prevent duplicate sources.

        if {$SOURCE_FILE in $RTL_FILES} {

            close $FILE_HANDLE

            error "Duplicate RTL source: $SOURCE_FILE"
        }

        lappend RTL_FILES $SOURCE_FILE
    }

    close $FILE_HANDLE

    # --------------------------------------------------------
    # 9. Validate source inventory
    # --------------------------------------------------------

    if {[llength $RTL_FILES] != 20} {

        error "Expected 20 original RTL sources."
    }

    foreach required_source {

        minisoc_pll/minisoc_pll_mock.sv
        minisoc_mem/minisoc_memory.sv
        minisoc_top.sv

    } {

        set expected_file [file normalize \
            [file join $RTL_DIR $required_source]]

        if {$expected_file ni $RTL_FILES} {

            error "Required RTL source missing: $required_source"
        }
    }

    puts "Original RTL sources: [llength $RTL_FILES]"

    puts "Native black boxes: $BLACKBOX_MODULES"

    # --------------------------------------------------------
    # 10. Save effective source inventory
    # --------------------------------------------------------

    set EFFECTIVE_LIST [open \
        [file join $RUN_DIR effective_rtl.f] w]

    foreach source_file $RTL_FILES {

        puts $EFFECTIVE_LIST $source_file
    }

    close $EFFECTIVE_LIST

    # --------------------------------------------------------
    # 11. Record synthesis configuration
    # --------------------------------------------------------

    set RUN_INFO [open \
        [file join $RUN_DIR run_info.txt] w]

    puts $RUN_INFO "Design: $DESIGN_NAME"

    puts $RUN_INFO "Reference revision: f48a261"

    puts $RUN_INFO "Execution mode: $SYN_MODE"

    puts $RUN_INFO "PLL divisor: $PLL_DIV"

    puts $RUN_INFO "Maximum cores: $MAX_CORES"

    puts $RUN_INFO "Technology library: $TECH_LIB"

    puts $RUN_INFO "RTL sources: [llength $RTL_FILES]"

    puts $RUN_INFO "Black-box method: Native elaboration"

    puts $RUN_INFO "Black-box modules: $BLACKBOX_MODULES"

    # Record actual Git commit.

    if {![catch {
        exec git -C $PROJECT_ROOT rev-parse HEAD
    } GIT_COMMIT]} {

        puts $RUN_INFO "Actual Git commit: $GIT_COMMIT"

    } else {

        puts $RUN_INFO "Actual Git commit: unavailable"
    }

    # Record RTL working-tree status.

    if {![catch {
        exec git -C $PROJECT_ROOT status --porcelain -- rtl/
    } RTL_STATUS]} {

        if {$RTL_STATUS eq ""} {

            puts $RUN_INFO "RTL working tree: clean"

        } else {

            puts $RUN_INFO "RTL working tree: modified"

            puts $RUN_INFO $RTL_STATUS
        }
    }

    close $RUN_INFO

    # --------------------------------------------------------
    # 12. Enable SVF recording
    # --------------------------------------------------------

    set SVF_FILE [file join \
        $OUTPUT_DIR "${DESIGN_NAME}.svf"]

    if {$SYN_MODE eq "compile"} {

        set_svf $SVF_FILE

        puts "SVF recording enabled."
    }

    # --------------------------------------------------------
    # 13. Analyze SystemVerilog sources
    # --------------------------------------------------------

    puts "============================================"
    puts " STAGE 1 - ANALYZE"
    puts "============================================"

    if {![analyze -format sverilog \
        -library WORK $RTL_FILES]} {

        error "SystemVerilog analysis failed."
    }

    # --------------------------------------------------------
    # 14. Elaborate top-level design
    # --------------------------------------------------------

    puts "============================================"
    puts " STAGE 2 - ELABORATE"
    puts "============================================"

    elaborate $DESIGN_NAME -library WORK

    if {[sizeof_collection \
        [get_designs -quiet $DESIGN_NAME]] != 1} {

        error "Top-level elaboration failed."
    }

    current_design $DESIGN_NAME

    # --------------------------------------------------------
    # 15. Link design
    # --------------------------------------------------------

    puts "============================================"
    puts " STAGE 3 - LINK"
    puts "============================================"

    if {![link]} {

        error "Design linking failed."
    }

    # --------------------------------------------------------
    # 16. Verify and protect native black boxes
    # --------------------------------------------------------

    puts "============================================"
    puts " STAGE 4 - BLACK-BOX VERIFICATION"
    puts "============================================"

    redirect -tee -file \
        [file join $REPORT_DIR \
        blackboxes_precompile.rpt] {

        verify_blackboxes $BLACKBOX_MODULES 1

        report_reference -hierarchy
    }

    # --------------------------------------------------------
    # 17. Structural checks
    # --------------------------------------------------------

    puts "============================================"
    puts " STAGE 5 - CHECK DESIGN"
    puts "============================================"

    set PRECHECK_OK 0

    redirect -tee -file \
        [file join $REPORT_DIR \
        check_design_precompile.rpt] {

        set PRECHECK_OK [check_design]
    }

    if {!$PRECHECK_OK} {

        error "Pre-compilation check_design failed."
    }

    # --------------------------------------------------------
    # 18. Confirm library and design units
    # --------------------------------------------------------

    redirect -tee -file \
        [file join $REPORT_DIR units.rpt] {

        report_units
    }

    # --------------------------------------------------------
    # 19. Apply preliminary SDC
    # --------------------------------------------------------

    puts "============================================"
    puts " STAGE 6 - TIMING CONSTRAINTS"
    puts "============================================"

    source $SDC_FILE

    # Verify required clocks.

    foreach clock_name {

        clk
        spi_sclk
        mem_clk
        sys_clk

    } {

        if {[sizeof_collection \
            [get_clocks -quiet $clock_name]] != 1} {

            error "Required clock not found: $clock_name"
        }
    }

    # Report configured clocks.

    redirect -tee -file \
        [file join $REPORT_DIR clocks_precompile.rpt] {

        report_clock
    }

    # Preliminary timing checks.

    redirect -tee -file \
        [file join $REPORT_DIR \
        check_timing_precompile.rpt] {

        check_timing
    }

    # --------------------------------------------------------
    # 20. Save elaborated design
    # --------------------------------------------------------

    write_file \
        -format ddc \
        -hierarchy \
        -output [file join \
            $OUTPUT_DIR "${DESIGN_NAME}_elaborated.ddc"]

    # --------------------------------------------------------
    # 21. Elaboration-only mode
    # --------------------------------------------------------

    if {$SYN_MODE eq "elaborate"} {

        puts "============================================"
        puts " ELABORATION STAGE COMPLETED"
        puts " Technology mapping was not executed."
        puts " Review structural and timing reports."
        puts " Results: $RUN_DIR"
        puts "============================================"

        return
    }

    # --------------------------------------------------------
    # 22. Technology mapping
    # --------------------------------------------------------

    puts "============================================"
    puts " STAGE 7 - TECHNOLOGY MAPPING"
    puts "============================================"

    set COMPILE_OK [compile \
        -map_effort medium \
        -area_effort medium]

    if {!$COMPILE_OK} {

        error "Technology mapping failed."
    }

# --------------------------------------------------------
# Save a diagnostic checkpoint before post-compile checks.
# This checkpoint is not an approved synthesis deliverable.
# --------------------------------------------------------

set POSTCOMPILE_CHECKPOINT [file join \
    $OUTPUT_DIR "${DESIGN_NAME}_postcompile_checkpoint.ddc"]

write_file -format ddc \
    -hierarchy \
    -output $POSTCOMPILE_CHECKPOINT

if {![file exists $POSTCOMPILE_CHECKPOINT] ||
    [file size $POSTCOMPILE_CHECKPOINT] == 0} {

    error "Post-compile checkpoint was not generated."
}

puts "Post-compile checkpoint saved."
puts "Checkpoint: $POSTCOMPILE_CHECKPOINT"

    # --------------------------------------------------------
    # 23. Post-compilation black-box verification
    # --------------------------------------------------------

    puts "============================================"
    puts " STAGE 8 - POST-COMPILE CHECKS"
    puts "============================================"

    redirect -tee -file \
        [file join $REPORT_DIR \
        blackboxes_postcompile.rpt] {

        verify_blackboxes $BLACKBOX_MODULES 0

        report_reference -hierarchy
    }

    # --------------------------------------------------------
    # 24. Post-compilation design checks
    # --------------------------------------------------------

    set POSTCHECK_OK 0

    redirect -tee -file \
        [file join $REPORT_DIR \
        check_design_postcompile.rpt] {

        set POSTCHECK_OK [check_design]
    }

    if {!$POSTCHECK_OK} {

        error "Post-compilation check_design failed."
    }

    redirect -file \
        [file join $REPORT_DIR \
        check_timing_postcompile.rpt] {

        check_timing
    }

    # --------------------------------------------------------
    # 25. Export mapped design
    # --------------------------------------------------------

    puts "============================================"
    puts " STAGE 9 - EXPORT RESULTS"
    puts "============================================"

    change_names -rules verilog -hierarchy

    # Mapped Verilog netlist.

    write_file \
        -format verilog \
        -hierarchy \
        -output [file join \
            $OUTPUT_DIR "${DESIGN_NAME}_mapped.v"]

    # Synopsys design database.

    write_file \
        -format ddc \
        -hierarchy \
        -output [file join \
            $OUTPUT_DIR "${DESIGN_NAME}_mapped.ddc"]

    # Post-synthesis timing constraints.

    write_sdc [file join \
        $OUTPUT_DIR "${DESIGN_NAME}_mapped.sdc"]

    # Finalize SVF recording.

    set_svf -off

    # --------------------------------------------------------
    # 26. Verify output files
    # --------------------------------------------------------

    foreach filename [list \
        "${DESIGN_NAME}_mapped.v" \
        "${DESIGN_NAME}_mapped.ddc" \
        "${DESIGN_NAME}_mapped.sdc" \
        "${DESIGN_NAME}.svf"] {

        set output_file [file join \
            $OUTPUT_DIR $filename]

        if {![file isfile $output_file] ||
            [file size $output_file] == 0} {

            error "Missing or empty synthesis output: $filename"
        }
    }

    # --------------------------------------------------------
    # 27. Generate synthesis reports
    # --------------------------------------------------------

    set REPORT_SCRIPT [file join \
        $MAIN_SCRIPT_DIR generate_reports.tcl]

    if {![file readable $REPORT_SCRIPT]} {

        error "Report generation script not found."
    }

    source $REPORT_SCRIPT

    # --------------------------------------------------------
    # 28. Final summary
    # --------------------------------------------------------

    puts "============================================"
    puts " PRELIMINARY SYNTHESIS FLOW COMPLETED"
    puts "============================================"

    puts "Design: $DESIGN_NAME"

    puts "PLL divisor: /$PLL_DIV"

    puts "Maximum cores: $MAX_CORES"

    puts "Black-box method: Native elaboration"

    puts "Results: $OUTPUT_DIR"

    puts "Reports: $REPORT_DIR"

    puts "Timing closure: not established"

    puts "Physical macro characterization: pending"

    puts "============================================"
}

# ------------------------------------------------------------
# 29. Execute flow with error handling
# ------------------------------------------------------------

if {[catch {
    run_synthesis $MAIN_SCRIPT_DIR
} ERROR_MESSAGE ERROR_OPTIONS]} {

    puts stderr "============================================"
    puts stderr " SYNTHESIS FLOW FAILED"
    puts stderr "============================================"

    puts stderr $ERROR_MESSAGE

    if {[dict exists $ERROR_OPTIONS -errorinfo]} {

        puts stderr [dict get \
            $ERROR_OPTIONS -errorinfo]
    }

    catch {set_svf -off}

    exit 1
}

exit 0

