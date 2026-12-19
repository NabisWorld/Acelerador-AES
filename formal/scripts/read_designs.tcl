# ============================================================
# MiniSoC AES - Formality Design Loading
# Week 9 - Formal Equivalence Verification
# ============================================================

# ------------------------------------------------------------
# 1. Validate setup configuration
# ------------------------------------------------------------

foreach var {
    FM_PROJECT_ROOT
    FM_RUN_DIR
    FM_TOP_DESIGN
    FM_BASELINE_DIR
    FM_RTL_FILES
    FM_NETLIST
    FM_SVF
    FM_TECH_LIB
    FM_BLACKBOX_MODULES
} {
    if {![info exists ::$var]} {
        error "Missing setup variable: $var"
    }
}

fm_require_file $FM_SVF "SVF guidance"
fm_require_file $FM_TECH_LIB "Technology library"

if {!$synopsys_auto_setup} {
    error "Synopsys auto setup must be enabled before SVF loading"
}

puts ""
puts "=============================================="
puts "       MINISOC AES - DESIGN LOADING"
puts "=============================================="

# ------------------------------------------------------------
# 2. Load synthesis guidance
# ------------------------------------------------------------

puts ""
puts "===== LOADING SVF GUIDANCE ====="

if {![set_svf $FM_SVF]} {
    error "Failed to load synthesis guidance"
}

set hdlin_unresolved_modules error

puts "SVF loading: PASS"
puts "Auto setup: $synopsys_auto_setup"
puts "Unresolved modules: $hdlin_unresolved_modules"

# ------------------------------------------------------------
# 3. Load technology library
# ------------------------------------------------------------

puts ""
puts "===== LOADING TECHNOLOGY LIBRARY ====="

if {![read_db -technology_library $FM_TECH_LIB]} {
    error "Failed to load technology library"
}

puts "Technology library loading: PASS"

# ------------------------------------------------------------
# Preliminary loading summary
# ------------------------------------------------------------

puts ""
puts "=============================================="
puts "       PRELIMINARY LOADING SUMMARY"
puts "=============================================="
puts "SVF guidance: LOADED"
puts "Technology library: LOADED"
puts "Reference RTL: NOT LOADED"
puts "Implementation netlist: NOT LOADED"
puts "Black boxes: NOT CONFIGURED"
puts "=============================================="
puts "PRELIMINARY LOADING: PASS"
puts "=============================================="

# ------------------------------------------------------------
# 4. Reference RTL configuration
# ------------------------------------------------------------

puts ""
puts "===== REFERENCE RTL CONFIGURATION ====="

set FM_REF_DESIGN "r:/WORK/$FM_TOP_DESIGN"

set FM_PLL_RTL [file normalize \
    [file join $FM_PROJECT_ROOT rtl minisoc_pll \
        minisoc_pll_mock.sv]]

set FM_MEMORY_RTL [file normalize \
    [file join $FM_PROJECT_ROOT rtl minisoc_mem \
        minisoc_memory.sv]]

foreach src [list $FM_PLL_RTL $FM_MEMORY_RTL] {

    if {[lsearch -exact $FM_RTL_FILES $src] < 0} {
        error "Expected black-box source not found in RTL inventory"
    }
}

set hdlin_unresolved_modules error
set hdlin_interface_only ""

# ------------------------------------------------------------
# 5. Load reference RTL
# ------------------------------------------------------------

puts ""
puts "===== LOADING REFERENCE RTL ====="

foreach src $FM_RTL_FILES {

    set FM_INTERFACE_MODULE ""

    if {$src eq $FM_PLL_RTL} {
        set FM_INTERFACE_MODULE minisoc_pll_mock
    }

    if {$src eq $FM_MEMORY_RTL} {
        set FM_INTERFACE_MODULE minisoc_memory
    }

    set hdlin_interface_only $FM_INTERFACE_MODULE

    puts "Reading RTL: [file tail $src]"

    if {$FM_INTERFACE_MODULE ne ""} {
        puts "Interface-only module: $FM_INTERFACE_MODULE"
    }

    set read_error [catch {
        read_sverilog -r -libname WORK $src
    } read_status]

    set hdlin_interface_only ""

    if {$read_error} {
        error "RTL reading failed: [file tail $src]: $read_status"
    }

    if {$read_status ne "1"} {
        error "Unexpected RTL reading status: [file tail $src]: $read_status"
    }
}

puts "Reference RTL reading: PASS"

# ------------------------------------------------------------
# 6. Elaborate reference design
# ------------------------------------------------------------

puts ""
puts "===== ELABORATING REFERENCE DESIGN ====="

if {![set_top $FM_REF_DESIGN]} {
    error "Reference design elaboration failed"
}

puts "Reference elaboration: PASS"

# ------------------------------------------------------------
# 7. Reference black-box inventory
# ------------------------------------------------------------

puts ""
puts "===== REFERENCE BLACK BOXES - ALL ====="

report_black_boxes -r -all

puts ""
puts "===== REFERENCE BLACK BOXES - INTERFACE ONLY ====="

report_black_boxes -r -interface_only

puts ""
puts "===== REFERENCE BLACK BOXES - UNRESOLVED ====="

report_black_boxes -r -unresolved

# ------------------------------------------------------------
# Reference loading summary
# ------------------------------------------------------------

puts ""
puts "=============================================="
puts "       REFERENCE LOADING SUMMARY"
puts "=============================================="
puts "Reference design: $FM_REF_DESIGN"
puts "RTL sources: [llength $FM_RTL_FILES]"
puts "Reference RTL reading: PASS"
puts "Reference elaboration: PASS"
puts "Expected black boxes: $FM_BLACKBOX_MODULES"
puts "Black-box inventory: GENERATED"
puts "Black-box verification: PENDING REVIEW"
puts "Implementation netlist: NOT LOADED"
puts "=============================================="
puts "REFERENCE LOADING: PASS"
puts "=============================================="

# ------------------------------------------------------------
# 8. Implementation configuration
# ------------------------------------------------------------

puts ""
puts "===== IMPLEMENTATION CONFIGURATION ====="

set FM_IMPL_DESIGN "i:/WORK/$FM_TOP_DESIGN"

fm_require_file $FM_NETLIST "Implementation netlist"

set hdlin_interface_only ""
set hdlin_unresolved_modules error

# ------------------------------------------------------------
# 9. Load implementation netlist
# ------------------------------------------------------------

puts ""
puts "===== LOADING IMPLEMENTATION NETLIST ====="

# Select only the two intentional black-box modules.
set FM_IMPL_BB_PATTERN {minisoc_[mp]*[ky]}
set FM_IMPL_BB_MATCHES [list]

# Validate the pattern against the module declarations
# in the Design Compiler generated netlist.
foreach {declaration module_name} \
    [regexp -all -inline -line \
        {^[ \t]*module[ \t]+([^ \t\r\n(#;]+)} \
        [fm_read_file $FM_NETLIST]] {

    set module_name [string trimleft $module_name "\\"]

    if {[string match $FM_IMPL_BB_PATTERN $module_name]} {
        lappend FM_IMPL_BB_MATCHES $module_name
    }
}

if {[llength $FM_IMPL_BB_MATCHES] !=
        [llength $FM_BLACKBOX_MODULES] ||
    [lsort $FM_IMPL_BB_MATCHES] ne
        [lsort $FM_BLACKBOX_MODULES]} {
    error "Implementation black-box pattern mismatch"
}

puts "Implementation interface-only modules: $FM_IMPL_BB_MATCHES"

set hdlin_interface_only $FM_IMPL_BB_PATTERN

set read_error [catch {
    read_verilog -i -netlist -libname WORK $FM_NETLIST
} read_status]

set hdlin_interface_only ""

if {$read_error} {
    error "Implementation netlist reading failed: $read_status"
}

if {$read_status ne "1"} {
    error "Unexpected implementation reading status: $read_status"
}

puts "Implementation netlist reading: PASS"

# ------------------------------------------------------------
# 10. Elaborate implementation design
# ------------------------------------------------------------

puts ""
puts "===== ELABORATING IMPLEMENTATION DESIGN ====="

if {![set_top $FM_IMPL_DESIGN]} {
    error "Implementation design elaboration failed"
}

puts "Implementation elaboration: PASS"

# ------------------------------------------------------------
# 11. Implementation black-box inventory
# ------------------------------------------------------------

puts ""
puts "===== IMPLEMENTATION BLACK BOXES - ALL ====="

report_black_boxes -i -all

puts ""
puts "===== IMPLEMENTATION BLACK BOXES - EMPTY ====="

report_black_boxes -i -empty

puts ""
puts "===== IMPLEMENTATION BLACK BOXES - UNRESOLVED ====="

report_black_boxes -i -unresolved

# ------------------------------------------------------------
# 12. Comparative black-box summary
# ------------------------------------------------------------

puts ""
puts "===== REFERENCE AND IMPLEMENTATION BLACK BOXES ====="

report_black_boxes -summary

# ------------------------------------------------------------
# 13. Design loading summary
# ------------------------------------------------------------

puts ""
puts "=============================================="
puts "          DESIGN LOADING SUMMARY"
puts "=============================================="
puts "Reference design: $FM_REF_DESIGN"
puts "Implementation design: $FM_IMPL_DESIGN"
puts "Reference RTL reading: PASS"
puts "Reference elaboration: PASS"
puts "Implementation netlist reading: PASS"
puts "Implementation elaboration: PASS"
puts "Expected black boxes: $FM_BLACKBOX_MODULES"
puts "Black-box consistency: PENDING REVIEW"
puts "Match: NOT EXECUTED"
puts "Verify: NOT EXECUTED"
puts "=============================================="
puts "DESIGN LOADING: PASS"
puts "=============================================="

# ------------------------------------------------------------
# 14. Interface consistency verification
# ------------------------------------------------------------

proc fm_interface_port_map design {

    set ports [get_ports "${design}/*"]
    set count [sizeof_collection $ports]

    if {$count == 0} {
        error "No port objects found: $design"
    }

    set port_map [dict create]

    foreach_in_collection port $ports {

        set name [get_attribute  -objects $port -name name]

        set direction [get_attribute  -objects $port -name direction]

        if {$name eq "" || $direction eq ""} {
            error "Invalid port attribute in $design"
        }

        if {[dict exists $port_map $name]} {
            error "Duplicate port name in $design: $name"
        }

        dict set port_map $name $direction
    }

    if {[dict size $port_map] != $count} {
        error "Port inventory size mismatch: $design"
    }

    return $port_map
}

proc fm_compare_interface module_name {

    set ref_design "r:/WORK/$module_name"
    set impl_design "i:/WORK/$module_name"

    set ref_ports [fm_interface_port_map $ref_design]
    set impl_ports [fm_interface_port_map $impl_design]

    set missing_ports [list]
    set extra_ports [list]
    set direction_mismatches [list]

    foreach name [lsort [dict keys $ref_ports]] {

        if {![dict exists $impl_ports $name]} {

            lappend missing_ports $name

        } elseif {[dict get $ref_ports $name] ne
                  [dict get $impl_ports $name]} {

            lappend direction_mismatches $name
        }
    }

    foreach name [lsort [dict keys $impl_ports]] {

        if {![dict exists $ref_ports $name]} {
            lappend extra_ports $name
        }
    }

    puts ""
    puts "=============================================="
    puts "Interface: $module_name"
    puts "=============================================="
    puts "Reference port objects: [dict size $ref_ports]"
    puts "Implementation port objects: [dict size $impl_ports]"
    puts "Missing port objects: [llength $missing_ports]"
    puts "Extra port objects: [llength $extra_ports]"
    puts "Direction mismatches: [llength $direction_mismatches]"

    foreach name $missing_ports {
        puts "Missing: $name"
    }

    foreach name $extra_ports {
        puts "Extra: $name"
    }

    foreach name $direction_mismatches {
        puts "Direction mismatch: $name"
        puts "  Reference: [dict get $ref_ports $name]"
        puts "  Implementation: [dict get $impl_ports $name]"
    }

    if {[llength $missing_ports] == 0 &&
        [llength $extra_ports] == 0 &&
        [llength $direction_mismatches] == 0} {

        puts "INTERFACE VERIFICATION: PASS"
        return 1

    } else {

        puts "INTERFACE VERIFICATION: FAIL"
        return 0
    }
}


set FM_INTERFACE_FAILURES 0

foreach module_name [concat  [list $FM_TOP_DESIGN]  $FM_BLACKBOX_MODULES] {

    if {![fm_compare_interface $module_name]} {
        incr FM_INTERFACE_FAILURES
    }
}

puts ""
puts "=============================================="
puts "      INTERFACE VERIFICATION SUMMARY"
puts "=============================================="
puts "Interfaces checked: [expr {1 + [llength $FM_BLACKBOX_MODULES]}]"
puts "Interface failures: $FM_INTERFACE_FAILURES"

if {$FM_INTERFACE_FAILURES != 0} {
    puts "INTERFACE CONSISTENCY: FAIL"
    error "Interface consistency verification failed"
}

puts "INTERFACE CONSISTENCY: PASS"
puts "=============================================="

# ------------------------------------------------------------
# 15. Final design preparation summary
# ------------------------------------------------------------

puts ""
puts "=============================================="
puts "       FINAL DESIGN PREPARATION SUMMARY"
puts "=============================================="
puts "Reference RTL: LOADED"
puts "Implementation netlist: LOADED"
puts "Technology library: LOADED"
puts "SVF guidance: LOADED"
puts "Interface consistency: PASS"
puts "Black-box inventory: GENERATED"
puts "Match: NOT EXECUTED"
puts "Verify: NOT EXECUTED"
puts "=============================================="
puts "DESIGN PREPARATION: PASS"
puts "=============================================="
